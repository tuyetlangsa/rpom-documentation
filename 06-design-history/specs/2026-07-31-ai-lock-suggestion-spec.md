> **⛔ SUPERSEDED (2026-07-31)** — replaced in full by
> [`2026-07-31-ai-lock-suggestion-design.md`](2026-07-31-ai-lock-suggestion-design.md) (v2, OR→LLM).
> The architecture below ("AI does everything, no rule-based pre-filter") was dropped after research
> review; do not implement from this file. Kept for design history only.

# AI Lock Suggestion — Spec

**Date:** 2026-07-31
**Status:** Design spec — not yet implemented
**Owner:** RPOM team
**Feature code:** AI_LOCK_SUGGESTION

---

## 1. Overview

AI Lock Suggestion is a proactive feature that monitors ingredient stock levels, predicts which ingredients will run out during the current shift, and uses an AI agent (Azure OpenAI GPT-4o, function calling) to recommend which menu items to lock. The AI analyzes inventory data, sales history, BOM relationships, and restaurant context to make informed, explainable recommendations.

**The gap this closes.** Ingredient stock never reaches the menu. A cooked dish carries no stock of
its own, so `GetMenu` reports it available however little beef is left; the shortage only surfaces
when the waiter presses *send*, and then `SendOrder` rejects the **whole cart** — the five unrelated
dishes on it included. Guest and waiter have already done the work by that point.

The kitchen does get a warning — an amber "Sắp hết" badge on the KDS ingredient panel — but it fires
at `CurrentQty <= threshold`, which is the same line that blocks orders, and only for whoever happens
to be looking at that panel. Noticing it and deciding which dishes to lock is today's manual step.

`ItemAreaLock` is the one stock-related signal `GetMenu` does read. Locking a dish *before* the floor
is reached is therefore the only way to keep it off the menu rather than failing at send time — and
turning that late badge into an early, reasoned decision is what this feature automates.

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
| `Item.LowStockThreshold` | **Safety floor, enforced only at send time.** `SendOrder` refuses the *entire* cart — not just the offending dish — when any BOM material's available quantity falls below it (`SendOrder.cs:130-143`). It is `?? 0` when unset, so an ingredient with no threshold simply blocks at zero. Usable stock is `CurrentQty − (LowStockThreshold ?? 0)`. |
| KDS ingredient panel | **Passive warning.** Kitchen staff see an amber "Sắp hết" badge when `CurrentQty <= threshold` (`kitchenService.ts:2051`, `IngredientPanel.tsx:138`). This is the existing manual trigger: someone notices the badge and decides to lock. It warns only whoever is looking at that panel, and it appears at the point orders are *already* being blocked. |
| Stock reports | **Filter.** `GetStockDashboard.cs:71` and `GetStockableItems.cs:72` filter on `CurrentQty <= threshold` for `?lowStock=true`; `StockAlertReport.cs:48` classifies rows `LOW` / `OK` / `NEGATIVE`. Reporting only — nothing acts on it. |
| `GetMenu` availability | **Does not use the threshold at all.** A dish reads as unavailable only when its *own* `CurrentQty − ReservedQty <= 0` (`GetMenu.cs:198`), and 262 of 288 sellable dishes are non-stockable, so they always read available no matter what their ingredients look like. The only stock-related signal that reaches the menu is `ItemAreaLock` (`GetMenu.cs:204`). |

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

Return **current stock and observed consumption history**. The tool reports what happened; it does
**not** say when anything will run out.

**Predicting the stockout is the AI's job, not the tool's.** A coded stock-walk would make the
prediction an algorithm and reduce the model to explaining a number it did not produce — and the
whole claim under test is that an AI reasoning over history predicts better than a formula. So the
tool aggregates history (retrieval) and stops there; the AI reads the pattern, applies today's day
and shift, and states its own answer.

**Two levels of detail.** Called with no argument it returns one summary line per stockable material
— every material, nothing filtered out, because deciding what is at risk is the AI's call (§6.2).
Called with an `ingredientId` it adds the full breakdowns for that one material, which are too large
to send for all ~29 on every run.

```yaml
returns:
  ingredients: [{
    item_id, item_name, base_unit,

    # ── present state (facts) ──────────────────────────────
    current_qty,
    low_threshold,
    block_floor,                  # low_threshold ?? 0 — where SendOrder starts rejecting
    usable_qty,                   # current_qty − block_floor: what can still be sold
    affected_dishes_count,

    # ── observed history (facts, aggregated from DEDUCT rows) ──
    consumption_last_7_days: [    # SUMMARY level
      { date, day_of_week, qty_consumed }
    ],

    # ── DETAIL level only (when ingredientId was passed) ──
    consumption_by_hour_of_day: [ # 24 entries — how demand moves across a day
      { hour, avg_qty_consumed, sample_days }
    ],
    consumption_by_day_of_week: [ # 7 entries — weekday vs weekend
      { day_of_week, avg_qty_consumed, sample_days }
    ],
    history_days_available: int   # 0 when nothing has ever been deducted
  }]
```

**Why the history is served this way.** `StockMovement` rows of type `DEDUCT` carry a timestamp, so
grouping them by hour-of-day and by weekday is plain retrieval — a `GROUP BY`, not a forecast. That
gives the AI the two patterns it needs to reason with: lunch burns several times what 15:00 does, and
Saturday does not look like Tuesday. What it does with them is its own inference.

**`usable_qty` is the quantity that matters, not `current_qty`.** Once available stock falls under
`block_floor`, `SendOrder` rejects the *entire* cart (§2.2). That is the deadline worth predicting,
and it arrives before running out whenever a threshold is set. Only 3 of the seeded materials
currently have one, so for the rest `block_floor` is 0 and the deadline is genuinely "runs out" — the
tool states the floor explicitly rather than letting the AI assume a threshold exists.

**Thin or missing history.** `sample_days` is reported per bucket so the AI can see which hours rest
on one or two observations and discount them. When `history_days_available` is 0 the AI must say it
cannot predict yet rather than invent a time — §5.3 makes that an explicit rule.

#### Tool 2: `getAffectedItems(ingredientId)`

Get all sellable items that use a specific ingredient via BOM recipe.

```yaml
returns:
  ingredient: { id, name, current_qty, unit }
  affected_items: [{
    item_id, item_name,
    bom_qty_per_serving,
    servings_remaining,          # floor(usable_qty / bom_qty_per_serving) — see note
    is_already_locked: bool      # true when an ingredient lock already covers it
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
    servings_remaining           # floor(usable_qty / bom_qty_per_serving)
  }]
```

**`servings_remaining` is computed from usable stock, never from `current_qty`.** The last
`LowStockThreshold` units cannot be sold, so counting them overstates what is left — 3.2kg of beef
against a 2.0kg threshold at 0.3kg per portion is 4 portions, not 10. A model told "10 portions left"
would conclude there is room to spare while the block is about two hours away.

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

### 5.2b When a Dish Should Be Locked

The tools supply facts; this section defines the decision the AI is being asked to make. It is the
part a reviewer should argue with, so it is written in numbers rather than adjectives.

**Trigger — consider locking only when the shift is genuinely at risk.**
An ingredient qualifies when its projected consumption over the *remaining* shift would take it below
`block_floor`. Low stock on its own is not a trigger: stock that lasts past closing needs no lock, and
stock that looks healthy can still be at risk on a busy Saturday evening.

**How much to lock — the minimum that removes the risk.**

```
projected consumption of the dishes still UNLOCKED, to end of shift  ≤  usable_qty
```

Once that holds, stop. Every further lock is revenue given away for a shortage that is already
solved — the spec previously said nothing about when to stop, which let a suggestion lock the whole
menu and still call itself correct.

**Which dishes — ranked by ingredient saved per unit of revenue given up.**

```
score = projected_ingredient_consumed_this_shift / revenue_share
```

Lock the highest score first. Ranking on revenue alone is wrong: a dish that uses the ingredient as a
garnish costs its full revenue and saves almost nothing.

```
Beef usable: 1.2 kg      Projected demand to end of shift: 2.8 kg     Shortfall: 1.6 kg

Dish          uses     revenue    score
Lẩu bò        0.90kg      5%      0.180   ← lock  (running total saved 0.90)
Bò kho        0.70kg      8%      0.088   ← lock  (running total saved 1.60 ✓ sufficient — STOP)
Bò né         0.45kg     12%      0.038
Bò lúc lắc    0.50kg     20%      0.025
Phở bò        0.25kg     25%      0.010
```

Two dishes locked, 13% of revenue given up, the 57% carried by the top three protected.

**Owner context overrides the ranking, not the sufficiency rule.** If the Owner writes "never lock
signature dishes", the AI skips them and locks further down the list — but it must still reach
sufficiency, and if it cannot without them it says so rather than quietly locking a signature dish.

**Three cases the ranking does not cover:**

| Situation | What the AI does |
|---|---|
| Already **below** `block_floor` | Urgent. Lock **every** dish using it — they already fail at send time, so locking only corrects the menu, which is the point (§1). No trade-off to weigh. |
| Locking everything is still not enough | Say so plainly: the ingredient will run out regardless and needs restocking. Still lock the low-value dishes to buy time, but never report the shortage as solved. |
| History too thin to predict | Lock nothing and say why. A false lock removes a selling dish for no reason; a miss costs one rejected cart. |

### 5.3 AI System Prompt

```
Bạn là trợ lý AI quản lý tồn kho cho nhà hàng Việt Nam.

Nhiệm vụ: Khi nguyên liệu có nguy cơ hết trong ca làm việc hiện tại,
hãy phân tích và đề xuất khóa món nào để tối ưu doanh thu.

Quy tắc:
1. Dùng tools để lấy dữ liệu thực tế — KHÔNG đoán mò
2. TỰ DỰ ĐOÁN thời điểm cạn, dựa trên lịch sử tiêu thụ mà tool trả về:
   - So sánh giờ hiện tại với consumption_by_hour_of_day (giờ cao điểm
     tiêu thụ gấp nhiều lần giờ vắng)
   - So sánh thứ hôm nay với consumption_by_day_of_week
   - Mốc cần dự đoán là lúc chạm block_floor (dùng usable_qty).
     block_floor = low_threshold nếu có, ngược lại = 0.
     Dưới mốc này SendOrder từ chối CẢ giỏ hàng, không riêng món đó
   - Nêu rõ CÁCH TÍNH trong reasoning để người đọc kiểm chứng được
3. Nếu history_days_available = 0 hoặc sample_days quá thấp:
   nói thẳng "chưa đủ dữ liệu để dự đoán", KHÔNG bịa ra thời điểm
4. CHỈ đề xuất khóa khi dự báo tiêu thụ tới hết ca vượt quá usable_qty.
   Không nguyên liệu nào đáng lo → itemsToLock rỗng (đa số ca là vậy)
5. CHỌN MÓN theo tỉ lệ, KHÔNG theo doanh thu đơn thuần:
   score = lượng nguyên liệu món đó tiêu thụ tới hết ca / % doanh thu
   Khóa món score cao nhất trước (tốn nhiều nguyên liệu, bán ít tiền).
   Món chỉ dùng nguyên liệu làm topping → score thấp → đừng khóa
6. DỪNG ngay khi: tiêu thụ dự báo của các món CÒN LẠI ≤ usable_qty.
   Khóa thêm nữa là mất doanh thu vô ích
7. Tính số phần còn bán được từ usable_qty, KHÔNG phải current_qty
8. Tôn trọng ưu tiên Owner trong restaurant context. Nếu ưu tiên đó
   khiến không đủ nguyên liệu → nói rõ, ĐỪNG lặng lẽ khóa món Owner cấm
9. Trường hợp đặc biệt:
   - Đã dưới block_floor → khóa HẾT món dùng nguyên liệu đó (khẩn cấp)
   - Khóa hết vẫn không đủ → nói thẳng "cần nhập hàng gấp",
     ĐỪNG báo là đã xử lý xong
10. Giải thích lý do bằng tiếng Việt, ngắn gọn, thuyết phục

Trả về JSON:
{
  "atRiskIngredients": [
    {
      "ingredientId": number,
      "predictedStockoutAt": "ISO datetime | null",
      "hoursRemaining": number | null,
      "basis": "string — căn cứ dự đoán, vd 'tối T7 ~1.0kg/h,
                còn 1.2kg dùng được → ~1.2h nữa chạm ngưỡng'"
    }
  ],
  "itemsToLock": [
    {
      "itemId": number,
      "primaryIngredientId": number,
      "reason": "string (1-2 câu, tiếng Việt)"
    }
  ],
  "sufficiency": {
    "usableQty": number,
    "projectedDemandIfNoLock": number,
    "projectedDemandAfterLock": number,
    "isSufficient": boolean,
    "note": "string — nếu isSufficient=false thì nói rõ vì sao"
  },
  "reasoning": "string (tổng hợp, tiếng Việt)"
}
```

**`sufficiency` is how a reviewer checks the suggestion did its job.** A lock set that leaves
`projectedDemandAfterLock > usableQty` has not solved the shortage, and saying so is required — the
kitchen needs to know it must also restock, not just that two dishes went off the menu.

**The prediction lives in the model's answer, not in a tool result.** `atRiskIngredients` is what the
AI concluded, and `basis` is the working it showed — both are persisted, so a suggestion can always be
audited after the fact: what did it think would happen, and why. `LockSuggestionItem
.IngredientPredictedStockoutHours` (§7.2) stores the AI's `hoursRemaining`, not a computed figure.

**An empty `itemsToLock` is a valid, expected answer** — most runs return one. Nothing is persisted
and no banner is raised.

### 5.4 AI Call Flow

**The agent pulls data through tools; the job does not pre-load a dump.** Only a small opening
message is composed, and the model decides what else it needs.

```
1. Job composes a SHORT opening message — no bulk data:
   "Kiểm tra nguyên liệu sắp hết trong ca hiện tại và đề xuất khóa món."

2. Tool-calling loop (max 8 round-trips, then give up → rule-based fallback):
   AI → getCurrentContext()        // which shift, how many hours left
   AI → getRestaurantContext()     // Owner's priorities
   AI → getIngredientStatus()      // stock + consumption history, ALL materials
   AI → getIngredientStatus(id)    // hour-of-day + weekday history for the
                                   // few it wants to look at closely
   AI → getAffectedItems(id)       // only for the ingredients it judged at risk
   AI → getItemRevenue / getItemPopularity / getConsumptionImpact
       // only for the items that surfaced

3. AI REASONS — this step runs in the model, not in code:
   reads the hour-of-day and weekday patterns, applies today's day and the
   hours left in the shift, and works out which ingredients reach their
   threshold before the shift ends

4. AI returns { atRiskIngredients, itemsToLock, reasoning }
   — empty itemsToLock on a normal run, which is most runs

5. Persist suggestion + trigger KDS notification (only when non-empty)
```

**Why tool-calling rather than one prompt with everything.** Sending the full catalogue every run
(~291 items, every BOM line, 30 days of sales ≈ 25-30k tokens) at 96 runs a day is roughly 86M input
tokens a month — two orders of magnitude past a capstone budget, and most of it irrelevant to the two
or three ingredients actually at risk. Tool-calling fetches only what the model asks for, and it is
the same pattern the future AI Operations Assistant needs (§15).

**Every tool call is logged to `AiToolCallLog`** — that table already exists and gives a replayable
trace of what the model looked at before deciding.

---

## 6. Background Job

### 6.1 Trigger Logic

**Quartz job**, runs every 15 minutes (configurable).

```
StockAlertJob:
  1. Two operational checks only — NOT a judgement about stock:
     a. feature disabled                          → skip
     b. an unreviewed suggestion (PENDING/READY)   → skip
        already covers an overlapping ingredient

     Nothing here inspects a quantity or decides what is "at risk".
     Whether any ingredient is in trouble is the AI's call (§6.2).

  2. Start the tool-calling loop (§5.4) — the AI pulls what it needs

  3. AI returns suggestion

  4. Persist LockSuggestion + LockSuggestionItems
     - Also run the rule-based algorithm → persist as benchmark baseline

  5. Status → READY (KDS can poll)
```

**The job never rules stock out.** It wakes the agent on every tick and the agent looks for itself,
because "is this ingredient in trouble?" is precisely the judgement this feature exists to test. A
code-side filter would answer that question before the AI ever saw it, and the AI could then only
ever agree with the filter.

An all-clear run is cheap by construction: the agent calls `getCurrentContext` and
`getIngredientStatus`, sees nothing crossing its threshold before the shift ends, and returns an
empty `itemsToLock` — no suggestion persisted, no banner raised. Two small tool results, no catalogue
dump.

**Deduplication (step 1b) matches on the ingredient set, not the header.** An unreviewed
`PENDING`/`READY` suggestion blocks a new one when the ingredients now at risk **overlap** the
distinct `PrimaryIngredientId` values already covered by it. Comparing only `TriggerIngredientId`
would let a beef+prawn shortage raise a second banner as soon as prawn overtook beef in urgency.

Without this, a 15-minute job re-raises the same shortage all through service while the kitchen is
too busy to review — the banners pile up and staff stop reading any of them.

An ingredient that is at risk **and not** covered by any open suggestion does raise a new one: that
is a genuinely new problem, not a repeat.

### 6.2 Why AI Does Everything (No Rule-Based Pre-Filter)

Every **judgement** belongs to the AI:
- Which ingredients are actually at risk? (consumption rate + how much shift is left + context)
- Which items to lock? (revenue + popularity + consumption impact + restaurant context)
- Why? (the AI writes the reasoning)

The rule-based algorithm runs **only as a benchmark baseline**, never to filter what the AI sees.

**The job decides nothing about stock.** Its only skips are "feature switched off" and "an unreviewed
suggestion already covers this ingredient" (§6.1) — neither reads a quantity. Deciding that an
ingredient is or is not at risk stays with the AI, on every single run.

The tools do compute arithmetic the model would get wrong on its own — an hour-by-hour stock walk, a
revenue share. Computing a number is not the same as ruling an ingredient out: the AI is handed every
stockable material each run and reaches its own conclusion about which ones matter.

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
├── TriggerIngredientId (int, FK → Item)    // MOST URGENT ingredient — headline + dedup key only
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

**One suggestion may span several ingredients.** If beef and prawn both run low in the same run, the
AI raises a single suggestion covering both — splitting it would hand the kitchen two banners for one
decision. `TriggerIngredientId` therefore holds only the **most urgent** ingredient (earliest
`predictedStockoutAt` as judged by the AI), and exists for two narrow purposes: the banner headline ("Nguyên liệu sắp
hết: Thịt bò") and the dedup key in §6.1.

The authoritative set is `DISTINCT LockSuggestionItem.PrimaryIngredientId` — every consumer that
needs "which ingredients does this suggestion concern" must read that, never the header field.

### 7.2 LockSuggestionItem (Lines)

```
LockSuggestionItem
├── Id (PK, long)
├── LockSuggestionId (long, FK)
├── ItemId (int, FK → Item)                  // item suggested for lock
├── PrimaryIngredientId (int, FK → Item)     // ingredient causing it
├── IngredientCurrentQty (decimal)
├── IngredientThreshold (decimal)
├── IngredientPredictedStockoutHours (decimal?)   // the AI's own prediction, not a computed value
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

**A dish already locked by an ingredient lock counts as done, not as an error.** `LockItemArea`
rejects such an item with `Item.LockedByIngredient` (`LockItemArea.cs:70-75`), because
`LockIngredient` writes `ItemAreaLock` rows with `IsIngredientLock = true`. This collides with the
feature constantly: the AI raises a suggestion about beef running low, the kitchen — reasonably —
locks the ingredient itself, and the approval then arrives on dishes that are already locked.

Approval therefore treats that specific failure as **success for that line** (`IsApproved = true`,
note "đã khoá sẵn do nguyên liệu") and carries on with the remaining items. The goal was for the dish
to stop being sold; it already has. Any other failure still aborts and surfaces the error.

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

> **⏸ Deferred — this section is not settled and must not be built from as written.**
> The benchmark is purely observational: it never feeds the suggestion, so parking it blocks nothing.
> Open problems to resolve before implementing it:
> 1. The rule-based arm ("lock lowest revenue share first") is a greedy optimiser for the very metric
>    used to score it ("revenue share of kept items"), so it wins by construction and the AI can only
>    tie or lose — whatever the AI is actually good at, this does not measure it.
> 2. The human arm is not independent: staff can only approve a subset of what the AI proposed, so
>    HUMAN ⊆ AI always. It is a filter on the AI, not a third opinion.
> 3. `BenchmarkType = 'AI'` is allowed by the constraint but never written — the AI's decision lives in
>    `LockSuggestion` + `LockSuggestionItem`, so a comparison has to read two different shapes.
> 4. Nothing records the outcome (did the ingredient run out anyway? was there leftover?), so the table
>    cannot answer who was right. It is a decision log, not a benchmark.
> 5. The HUMAN row is written inside the approval transaction, which lets an evaluation-only concern
>    roll back an operational action.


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

| Metric | Calculation | What it tells us |
|---|---|---|
| Revenue preserved | Total revenue share of KEPT items | Compare the AI and rule arms; report the gap and its sign |
| Staff agreement rate | approve / (approve + reject) | How much the kitchen trusts the suggestion |
| AI vs Rule divergence | % where AI differs from rule | Near 0% means the AI is adding nothing over the baseline |
| Response time | AI latency | Must stay under 5s — a UX bound, not a prediction |
| LLM cost | Token count × rate | Watch the trend; tool-calling keeps it bounded (§5.4) |

No pass/fail threshold is set here — see §17 for why.

### 11.3 Benchmark Report (ERP)

> **Illustrative layout only — every number below is invented.** Nothing here has been measured;
> do not quote these figures as results.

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
| `IngredientLock` | Existing | Not written by this feature, but it **blocks** it: dishes already locked via `LockIngredient` carry `ItemAreaLock.IsIngredientLock = true`, which `LockItemArea` refuses to re-lock. Approval treats that as already-done (§9.1). |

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
| Event-driven trigger (fire the moment stock crosses the threshold) | V1 polls on a Quartz schedule (§6.1); reacting to each `StockMovement` is more responsive but needs debouncing to avoid a burst of suggestions during service |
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
