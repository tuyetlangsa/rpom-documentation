# AI Lock Suggestion — Spec

**Date:** 2026-07-31
**Status:** Design spec — not yet implemented
**Owner:** RPOM team
**Feature code:** AI_LOCK_SUGGESTION

---

## 1. Overview

AI Lock Suggestion is a proactive feature that monitors ingredient stock levels, predicts which ingredients will run out during the current shift, and uses an AI agent (Azure OpenAI GPT-4o, function calling) to recommend which menu items to lock. The AI analyzes inventory data, sales history, BOM relationships, and restaurant context to make informed, explainable recommendations.

**Key characteristics:**
- **AI-driven analysis** — AI does everything from prediction to recommendation (no rule-based pre-filter)
- **Restaurant context-aware** — Owner writes a free-text "restaurant context prompt" that the AI uses for decision-making
- **Suggest-only** — AI recommends, human approves (no auto-lock)
- **Benchmarkable** — 3-way comparison: AI vs Rule-based vs Human decisions
- **Hybrid architecture** — Standalone feature, designed to integrate into the future AI Operations Assistant

---

## 2. Existing System Context

### 2.1 Current Lock Mechanism (Manual)

| Entity | Scope | Trigger |
|---|---|---|
| `IngredientLock` | Global (all areas) | Kitchen staff manually locks ingredient via KDS |
| `ItemAreaLock` | Per (Item, Area) | Manual F5 toggle or cascade from IngredientLock |

**Current flow:** Kitchen staff notices low stock → manually toggles lock on KDS. No AI involvement, no prediction, no reasoning.

### 2.2 Current Stock Tracking

| Entity | Role |
|---|---|
| `ItemStock` | Materialized cache: CurrentQty, ReservedQty, LastMovementAt |
| `StockMovement` | Append-only ledger: STOCK_IN, ADJUST_IN, ADJUST_OUT, DEDUCT, RETURN_IN |
| `BomLine` | Recipe: SellableItemId → MaterialItemId + Quantity |
| `Item.LowStockThreshold` | Hard block threshold (StockAvailabilityService blocks orders below this) |

### 2.3 AI Infrastructure (Exists, Unbuilt)

Domain entities exist (`AiConversation`, `AiMessage`, `AiNotification`, `AiToolCallLog`, `RagDocumentChunk`) with EF Core configurations and pgvector index. Anthropic SDK NuGet is referenced (to be replaced with Azure.AI.OpenAI). Zero application/service/API code exists.

---

## 3. Architecture

```
┌─────────────────────────────────────────────────────────┐
│                    KDS UI Layer                          │
│  Lock Suggestion Banner (compact + expand detail)        │
│  [Approve] [Reject]                                      │
└────────────────────────┬────────────────────────────────┘
                         │
                         ▼
┌─────────────────────────────────────────────────────────┐
│              Lock Suggestion API Layer                    │
│  GET  /api/kitchen/lock-suggestions/pending              │
│  POST /api/kitchen/lock-suggestions/{id}/approve         │
│  POST /api/kitchen/lock-suggestions/{id}/reject          │
│  GET  /api/erp/lock-suggestions/benchmark                │
│  GET  /api/erp/ai-context                                │
│  PUT  /api/erp/ai-context                                │
└────────────────────────┬────────────────────────────────┘
                         │
                         ▼
┌─────────────────────────────────────────────────────────┐
│           Lock Suggestion Engine (Application)           │
│                                                          │
│  ┌──────────────────┐    ┌──────────────────┐           │
│  │ Background Job    │    │  AI Agent        │           │
│  │ (Quartz, 15 min) │───▶│  (Azure OpenAI)  │           │
│  │ Gather all data   │    │  tool-calling    │           │
│  └──────────────────┘    └──────┬───────────┘           │
│                                 │ tool calls             │
│        ┌────────────────────────┼────────────────┐      │
│        ▼                        ▼                ▼      │
│  ┌──────────┐  ┌──────────────┐  ┌──────────────┐      │
│  │ Stock    │  │ Sales        │  │ Context      │      │
│  │ Tools    │  │ Tools        │  │ Tools        │      │
│  └──────────┘  └──────────────┘  └──────────────┘      │
└─────────────────────────────────────────────────────────┘
                         │
                         ▼
┌─────────────────────────────────────────────────────────┐
│  Persisted Results                                       │
│  ┌───────────────┐  ┌──────────────┐  ┌──────────────┐ │
│  │ LockSuggestion│  │LockSuggestion│  │ BenchmarkLog │ │
│  │ (header)      │  │ Item (lines) │  │ (AI vs Rule) │ │
│  └───────────────┘  └──────────────┘  └──────────────┘ │
└─────────────────────────────────────────────────────────┘
```

---

## 4. Restaurant Context (Semantic Layer)

### 4.1 Concept

Owner writes a free-text description of their restaurant — scale, service style, priorities, processes, special rules. This text is injected into the AI system prompt as additional context.

### 4.2 Entity

```
AiRestaurantContext
├── Id (PK, int)
├── Content (text)              // free-text, Owner writes
├── UpdatedByStaffId (int?, FK → StaffAccount)
├── UpdatedAt (datetime)
└── IsActive (bool)             // soft delete
```

### 4.3 Example Content

```
Nhà hàng Việt Nam quy mô trung bình, 120 chỗ ngồi, phục vụ full-service.
Khách chính: dân văn phòng ăn trưa (T2-T6), gia đình ăn tối và cuối tuần.
Món signature: Phở bò, Bò lúc lắc, Cơm tấm.

Khi thiếu nguyên liệu:
- Ưu tiên giữ món bán chạy nhất (phục vụ được nhiều khách)
- Cuối tuần ưu tiên popularity hơn revenue
- Không khóa món signature trừ khi thực sự hết nguyên liệu
- Nếu nguyên liệu chỉ thiếu 1 chút, gợi ý giảm portion thay vì khóa

Nguyên liệu quan trọng nhất: Thịt bò, Gạo, Rau tươi.
```

### 4.4 Usage

The content is injected into the AI system prompt:

```
Bạn là trợ lý AI cho nhà hàng.

[Restaurant Context - do Owner cung cấp]:
{AiRestaurantContext.Content}

Khi nguyên liệu sắp hết, hãy dùng tools để phân tích và đề xuất khóa món.
Luôn tôn trọng ưu tiên mà Owner đã mô tả ở trên.
```

---

## 5. AI Agent

### 5.1 LLM Provider

**Azure OpenAI GPT-4o** via `Azure.AI.OpenAI` NuGet package. Function calling pattern with structured JSON responses.

**Abstraction layer:** `IAiService` interface → `AzureOpenAiService` implementation. Enables provider swap and unit testing with mocks.

```csharp
public interface IAiService
{
    Task<AiChatResponse> ChatAsync(
        string systemPrompt,
        IList<AiChatMessage> messages,
        IList<AiToolDefinition> tools,
        CancellationToken ct = default);
}

public class AzureOpenAiService : IAiService { ... }
```

**Configuration:**
```
azure_openai.endpoint   = "https://your-resource.openai.azure.com"
azure_openai.api_key    = "..."
azure_openai.deployment = "gpt-4o"
```

### 5.2 Tools (7 tools)

All tools are read-only. Each returns enriched data (raw + context) for AI reasoning.

#### Tool 1: `getIngredientStatus(ingredientId?)`

Get current stock status for ingredients. Returns items with CurrentQty, LowStockThreshold, consumption rates (7-day average), and predicted stockout time.

```yaml
returns:
  ingredients: [{
    item_id, item_name, base_unit,
    current_qty, low_threshold,
    consumption_rate_per_hour,
    consumption_rate_per_day,
    predicted_stockout_at,
    days_remaining,
    affected_dishes_count
  }]
```

#### Tool 2: `getAffectedItems(ingredientId)`

Get all sellable items that use a specific ingredient via BOM recipe.

```yaml
returns:
  ingredient: { id, name, current_qty, unit }
  affected_items: [{
    item_id, item_name,
    bom_qty_per_serving,
    servings_remaining,
    is_already_locked: bool
  }]
```

#### Tool 3: `getItemRevenue(items: number[], days: number)`

Get revenue breakdown for specific items over a period.

```yaml
returns:
  items: [{
    item_id, item_name,
    total_revenue, order_count,
    revenue_share_pct, avg_revenue_per_day
  }]
  total_revenue_across_items: number
```

#### Tool 4: `getItemPopularity(items: number[], days: number)`

Get order quantity for specific items over a period.

```yaml
returns:
  items: [{
    item_id, item_name,
    total_qty_sold,
    popularity_share_pct, avg_qty_per_day
  }]
  total_qty_across_items: number
```

#### Tool 5: `getConsumptionImpact(ingredientId, items: number[])`

Calculate how much of an ingredient each dish consumes per serving.

```yaml
returns:
  ingredient: { id, name, current_qty, unit }
  items: [{
    item_id, item_name,
    bom_qty_per_serving,
    consumption_impact_score,
    servings_remaining
  }]
```

#### Tool 6: `getCurrentContext()`

Get current operational context — time, day, shift, recent order volume.

```yaml
returns:
  current_time: datetime
  day_of_week: string
  active_shift: { id, name, begin, end }
  is_peak_hour: bool
  orders_last_2_hours: int
```

#### Tool 7: `getRestaurantContext()`

Get restaurant context configuration written by Owner.

```yaml
returns:
  content: string    // free-text from AiRestaurantContext
  updated_at: datetime
```

### 5.3 AI System Prompt

```
Bạn là trợ lý AI quản lý tồn kho cho nhà hàng Việt Nam.

Nhiệm vụ: Khi nguyên liệu có nguy cơ hết trong ca làm việc hiện tại,
hãy phân tích và đề xuất khóa món nào để tối ưu doanh thu.

Quy tắc:
1. Dùng tools để lấy dữ liệu thực tế — KHÔNG đoán mò
2. Luôn chỉ rõ nguyên liệu nào gây ra vấn đề
3. Ưu tiên giữ món có doanh thu cao / bán chạy (tùy context)
4. Giải thích lý do bằng tiếng Việt, ngắn gọn, thuyết phục
5. Tính toán số phần còn bán được từ stock còn lại
6. Tôn trọng ưu tiên Owner đã mô tả trong restaurant context

Trả về JSON:
{
  "itemsToLock": [
    {
      "itemId": number,
      "reason": "string (1-2 câu, tiếng Việt)"
    }
  ],
  "reasoning": "string (tổng hợp, tiếng Việt)"
}
```

### 5.4 AI Call Flow

```
1. Background job gathers raw data:
   - All stockable materials (CurrentQty, Threshold, 7d consumption)
   - All BOM relationships
   - Sales data 30d (revenue + qty per item)
   - Current context (time, day, shift, recent orders)
   - Restaurant context prompt

2. Compose message with all data → send to AI

3. AI analyzes:
   - Which ingredients at risk? (predicted stockout ≤ shift remaining)
   - Which items affected? (via BOM)
   - Which items to lock? (revenue ranking + consumption impact + context)

4. AI returns { itemsToLock, reasoning }

5. Persist suggestion + trigger KDS notification
```

---

## 6. Background Job

### 6.1 Trigger Logic

**Quartz job**, runs every 15 minutes (configurable).

```
StockAlertJob:
  1. Gather ALL raw data (no filtering, no judgment)
     - All stockable materials: CurrentQty, Threshold, 7d DEDUCT history
     - All BOM relationships
     - Sales data 30d
     - Current context (time, day, shift)
     - Restaurant context

  2. Pass ALL data to AI Agent

  3. AI analyzes and returns suggestion

  4. Persist LockSuggestion + LockSuggestionItems
     - Also run rule-based algorithm → persist as benchmark baseline

  5. Status → READY (KDS can poll)
```

### 6.2 Why AI Does Everything (No Rule-Based Pre-Filter)

The AI receives raw data and makes ALL decisions:
- Which ingredients are at risk? (AI considers consumption rate + context)
- Which items to lock? (AI considers revenue + popularity + consumption impact + restaurant context)
- Why? (AI explains reasoning)

Rule-based algorithm runs ONLY as a benchmark baseline (not for filtering).

### 6.3 Configuration

| ConfigCode | Default | Description |
|---|---|---|
| `ai_lock_suggestion.enabled` | `true` | Enable/disable feature |
| `ai_lock_suggestion.check_interval_minutes` | `15` | Background job frequency |

---

## 7. Data Model

### 7.1 LockSuggestion (Header)

```
LockSuggestion
├── Id (PK, long)
├── TriggerIngredientId (int, FK → Item)    // primary ingredient at risk
├── Status (string)                          // PENDING | READY | APPROVED | REJECTED | EXPIRED
├── AiReasoning (text?)                      // AI explanation (markdown, Vietnamese)
├── AiModelUsed (string?)                    // model identifier
├── AiLatencyMs (int?)                       // response time
├── AiTokenCount (int?)                      // cost tracking
├── CreatedAt (datetime)
├── ReviewedAt (datetime?)
├── ReviewedByStaffId (int?, FK → StaffAccount)
└── ExpiresAt (datetime)                     // end of the raising shift; EXPIRED rows are kept
```

### 7.2 LockSuggestionItem (Lines)

```
LockSuggestionItem
├── Id (PK, long)
├── LockSuggestionId (long, FK)
├── ItemId (int, FK → Item)                  // item suggested for lock
├── PrimaryIngredientId (int, FK → Item)     // ingredient causing it
├── IngredientCurrentQty (decimal)
├── IngredientThreshold (decimal)
├── IngredientPredictedStockoutHours (decimal)
├── RevenueShare30d (decimal)                // benchmark data
├── PopularityShare30d (decimal)             // benchmark data
├── ConsumptionImpactScore (decimal)         // benchmark data
├── AiReason (text)                          // 1-2 sentence reason
├── IsApproved (bool?)                       // null=not reviewed, true=locked, false=skipped
└── SortOrder (int)                          // priority ranking
```

### 7.3 LockSuggestionBenchmark

```
LockSuggestionBenchmark
├── Id (PK, long)
├── LockSuggestionId (long, FK)
├── BenchmarkType (string)                   // AI | RULE_BASED | HUMAN
├── ItemsToLock (json)                       // list of item IDs
├── Scoring (json)                           // detailed scores
├── Reasoning (text?)
└── CreatedAt (datetime)
```

### 7.4 AiRestaurantContext

```
AiRestaurantContext
├── Id (PK, int)
├── Content (text)                           // free-text description
├── UpdatedByStaffId (int?, FK → StaffAccount)
├── UpdatedAt (datetime)
└── IsActive (bool)
```

---

## 8. KDS UI

### 8.1 Compact Banner

```
┌──────────────────────────────────────────────────────────┐
│  ⚠️ AI đề xuất khóa 2 món                     [Chi tiết] │
│                                                           │
│  Nguyên liệu sắp hết: Thịt bò (~11h nữa hết)           │
│                                                           │
│  🔒 Lẩu bò     300g/phần │ Rev 5% │ "Dùng nhiều bò nhất"│
│  🔒 Bò kho      200g/phần │ Rev 8% │ "Ít bán cuối tuần"  │
│                                                           │
│  💡 "Khóa 2 món tiết kiệm 1.2kg, đủ cho Phở bò và     │
│     Bò lúc lắc đến hết ca tối."                          │
│                                                           │
│  [✓ Áp dụng]  [✗ Bỏ qua]                                │
└──────────────────────────────────────────────────────────┘
```

### 8.2 Expanded Detail

```
┌──────────────────────────────────────────────────────────┐
│  📊 Phân tích chi tiết                                    │
│                                                           │
│  Nguyên liệu: Thịt bò                                    │
│  ├── Tồn kho: 3.2kg | Threshold: 5kg                    │
│  ├── Tiêu hao TB: 4.5kg/ngày                            │
│  ├── Dự kiến hết: ~11h nữa (có tính giờ cao điểm)      │
│  └── Ảnh hưởng: 5 món trong menu                        │
│                                                           │
│  Xếp hạng theo doanh thu 30 ngày:                        │
│  1. Phở bò       — 25% revenue  │ 900 phần │ GIỮ ✓     │
│  2. Bò lúc lắc   — 20% revenue  │ 600 phần │ GIỮ ✓     │
│  3. Bò né        — 12% revenue  │ 400 phần │ GIỮ ✓     │
│  4. Bò kho       — 8% revenue   │ 240 phần │ KHÓA 🔒   │
│  5. Lẩu bò       — 5% revenue   │ 90 phần  │ KHÓA 🔒   │
│                                                           │
│  💡 AI: "Khóa Bò kho + Lẩu bò tiết kiệm 1.2kg bò.     │
│     Đủ cho Phở bò (~2kg) và Bò lúc lắc (~1.2kg)        │
│     đến hết ca tối. Thứ 6 đông khách, ưu tiên món       │
│     bán chạy."                                           │
│                                                           │
│  [✓ Áp dụng]  [✗ Bỏ qua]                                │
└──────────────────────────────────────────────────────────┘
```

---

## 9. Approval Workflow

### 9.1 Actions

| Action | API | Effect |
|---|---|---|
| Approve all | `POST /api/kitchen/lock-suggestions/{id}/approve` | Sends `LockItemArea.Command` per item via MediatR |
| Approve selected | `POST /api/kitchen/lock-suggestions/{id}/approve` + `{ itemIds }` | Locks only selected items |
| Reject | `POST /api/kitchen/lock-suggestions/{id}/reject` | Status → REJECTED, no locks applied |

**Any table this feature does not own is written only through its own handler or HTTP endpoint — never a direct insert.** This feature owns `LockSuggestion`, `LockSuggestionItem`, `LockSuggestionBenchmark` and `AiRestaurantContext`; everything else (`ItemAreaLock`, `BomLine`, `StockMovement`, `ItemStock`) goes through its API. Concretely: **locks go through `LockItemArea`, never by inserting `ItemAreaLock` rows directly.** That
handler resolves which areas serve the item, stamps `LockedByStaffId`, and bumps the `MENU` and
`FLOOR_PLAN` version scopes — without the bump the Order and Cashier screens keep offering a dish
that is already locked.

**Approval happens on the KDS only.** `LockItemArea` reads the kitchen station from the signed-in
user (`ICurrentStaff.KitchenStationId`) and fails with `KitchenStation.NotSelected` when absent, so
an ERP user with no station cannot approve. Consequently `ai_lock_suggestion:review` is granted to
**Kitchen staff** (who work on the KDS); Manager and Owner may hold `:view` for oversight. Widening
this later means extending `LockItemArea` to accept an explicit station — a change to a handler that
is already in production use.

### 9.2 Expiration

Suggestions expire at **the end of the shift they were raised in**, not on a fixed 1-hour timer — a
wall-clock timeout contradicts the shift-based prediction this feature is built on, and during a busy
evening service a suggestion would vanish while the ingredient still runs out.

Expired suggestions are **marked `EXPIRED` and kept**, never deleted: "nobody got to this in time" is
itself a benchmark signal, and discarding it hides the cases where the feature failed to land.

---

## 10. API Endpoints

| Method | Route | Permission | Description |
|---|---|---|---|
| `GET` | `/api/kitchen/lock-suggestions/pending` | `ai_lock_suggestion:view` | List pending suggestions |
| `POST` | `/api/kitchen/lock-suggestions/{id}/approve` | `ai_lock_suggestion:review` | Approve (all or selected) |
| `POST` | `/api/kitchen/lock-suggestions/{id}/reject` | `ai_lock_suggestion:review` | Reject suggestion |
| `GET` | `/api/erp/lock-suggestions/benchmark` | `report:revenue` | Benchmark report |
| `GET` | `/api/erp/ai-context` | `master_data:view` | Read restaurant context |
| `PUT` | `/api/erp/ai-context` | `master_data:manage` | Update restaurant context |

### New Permissions

| Code | Group | Assigned To |
|---|---|---|
| `ai_lock_suggestion:view` | KDS | Kitchen staff, Manager, Owner |
| `ai_lock_suggestion:review` | KDS | Kitchen staff (approval requires a selected kitchen station) |

---

## 11. Benchmark System

### 11.1 3-Way Comparison

Every time the AI generates a suggestion, a rule-based algorithm also runs as baseline:

```
AI suggestion generated
    │
    ├── AI result → stored in LockSuggestion + Items
    │
    ├── Rule-based result → simple algorithm:
    │   "Lock lowest revenue share item first until
    │    predicted_stockout > shift_end"
    │   → Stored in LockSuggestionBenchmark (type=RULE_BASED)
    │
    └── Human result → when staff approves/rejects:
        → Stored in LockSuggestionBenchmark (type=HUMAN)
```

### 11.2 Metrics

| Metric | Calculation | Expectation |
|---|---|---|
| Revenue preserved | Total revenue share of KEPT items | AI > Rule |
| Staff agreement rate | % of AI suggestions approved | > 70% |
| AI vs Rule divergence | % where AI differs from rule | Shows AI value-add |
| Response time | AI latency | < 5s |
| LLM cost | Token count × rate | Track monthly |

### 11.3 Benchmark Report (ERP)

```
┌─────────────────────────────────────────────────┐
│  📊 AI Lock Suggestion Benchmark                 │
│                                                  │
│  Total suggestions: 24                           │
│  Staff approved: 18 (75%)                        │
│  AI vs Rule agreement: 14/24 (58%)              │
│  AI vs Rule divergence: 10/24 (42%)             │
│                                                  │
│  Revenue preserved (AI avg):    92%              │
│  Revenue preserved (Rule avg):  78%              │
│  → AI better than Rule: +14% revenue             │
│                                                  │
│  Avg AI latency: 3.2s                           │
│  Total LLM cost: $2.40 (24 calls)               │
└─────────────────────────────────────────────────┘
```

---

## 12. Error Handling & Fallback

| Scenario | Handling |
|---|---|
| AI timeout (> 30s) | Fallback rule-based: lock lowest revenue share first |
| AI returns invalid JSON | Log error, fallback rule-based |
| LLM API error | Retry once, then fallback rule-based |
| Tool call failure | AI handles internally (skips tool, uses remaining data) |
| No low-stock ingredients | Job silently skips, no suggestion created |

---

## 13. Configuration Summary

| ConfigCode | Default | Description |
|---|---|---|
| `ai_lock_suggestion.enabled` | `true` | Enable/disable feature |
| `ai_lock_suggestion.check_interval_minutes` | `15` | Background job frequency |

Restaurant context is stored in `AiRestaurantContext` table (not ConfigValue).

---

## 14. Entity Summary

| Entity | New/Existing | Purpose |
|---|---|---|
| `AiRestaurantContext` | **NEW** | Owner's free-text restaurant description |
| `LockSuggestion` | **NEW** | AI suggestion header |
| `LockSuggestionItem` | **NEW** | Individual items in a suggestion |
| `LockSuggestionBenchmark` | **NEW** | Benchmark data (AI vs Rule vs Human) |
| `ItemStock` | Existing | Current stock levels |
| `BomLine` | Existing | Recipe relationships |
| `ItemAreaLock` | Existing | Lock applied on approve |
| `IngredientLock` | Existing | Not used (this feature uses ItemAreaLock directly) |

---

## 15. Integration with AI Operations Assistant

This feature is designed to integrate into the future AI Operations Assistant:

- Uses same LLM provider (Azure OpenAI GPT-4o via `IAiService`)
- Uses same tool-calling pattern
- Tool definitions follow the AI spec's format
- `AiToolCallLog` entity (already exists) can log tool invocations
- `AiNotification` entity (already exists, type LOW_STOCK) can receive proactive alerts
- Restaurant context can be shared with the chat sidebar

When the full AI Operations Assistant is built, this feature's tools become part of the tool registry.

---

## 16. Out of Scope (V1)

| Item | Reason |
|---|---|
| Auto-lock (no human approval) | Risk of incorrect locks; human-in-loop is safer |
| Unlock suggestions | User chose "suggest lock only" |
| Cron-based trigger (periodic) | Replaced by shift-based prediction |
| Voice input | Not applicable |
| Multi-language | Vietnamese only for capstone |
| Predictive ML models | Uses rule-based consumption rate, not trained models |
| Cross-restaurant context | Single-tenant capstone |

---

## 17. Success Criteria

No numeric threshold is fixed up front: the feature has never run, so any "AI must beat rules by X%"
would be invented. A target set that way is worse than none — a real 4% gain would get reported as a
failure against a made-up 10%.

**V1 measures and reports; the thresholds get set once real numbers exist.**

| Criterion | Measurement | Target |
|---|---|---|
| Staff agreement rate | approve / (approve + reject) | Report — revisit after ~30 suggestions |
| AI vs Rule revenue preserved | benchmark report, both arms | Report the gap and its direction |
| AI vs Rule divergence | % of suggestions where the two differ | Report — near 0% means the AI adds nothing |
| Response time | AI latency logging | < 5s (a hard UX bound, not a guess) |
| LLM cost | token count × rate | Track monthly; alert on trend |
| Demo readiness | working demo with benchmark comparison | Pass/fail |

A negative result is still a valid capstone outcome, as long as it is measured honestly: "the AI
matched the rule-based baseline" is a finding, not a failure to hide.
