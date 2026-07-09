# TODO: AI Operations Assistant Implementation

**Source spec:** `docs/04-specs/AI_Operations_Assistant.md`
**Current state:** Entity/persistence layer DONE. Everything else NOT YET.
**Generated:** 2026-07-04

---

## Priority A -- Build Order (dependencies)

These items must be implemented in order because each depends on the previous.

### A1. AI Abstractions (Application layer)

Define the **service interfaces** in `Rpom.Application/Abstraction/Ai/`:

| Interface | Purpose |
|---|---|
| `IChatService` | Orchestrate multi-turn conversation: receive user message, maintain history, call LLM |
| `IAgentService` | Tool-calling agent: plan tool calls, execute, return interpreted result |
| `IToolExecutor` | Interface for individual tool executors (discoverable via DI) |
| `IVectorService` / `IRagService` | Embed query, retrieve relevant chunks from pgvector |
| `IEmbeddingService` | Call embedding API (OpenAI text-embedding-3-small) to produce vectors |
| `IProactiveTriggerService` | Run low-stock / EOD-summary triggers as background jobs |

### A2. Infrastructure Service Implementations

Create `Rpom.Infrastructure/Ai/` folder with implementations:

| Implementation | Implements | Notes |
|---|---|---|
| `ChatService` | `IChatService` | SSE streaming via Anthropic.SDK, conversation history management |
| `AgentService` | `IAgentService` | Tool planner: parse LLM tool_use blocks, dispatch to executors |
| `ToolExecutorRegistry` | -- | Scan/register all `IToolExecutor` instances |
| `getSalesByPeriodTool` | `IToolExecutor` | 3 tools in Sales cluster |
| `getTopSellersTool` | `IToolExecutor` | |
| `compareSalesPeriodsTool` | `IToolExecutor` | |
| `getStockLevelTool` | `IToolExecutor` | 3 tools in Stock cluster |
| `getIngredientConsumptionTool` | `IToolExecutor` | |
| `predictStockoutTimeTool` | `IToolExecutor` | |
| `getScheduleForPeriodTool` | `IToolExecutor` | 2 tools in Schedule cluster |
| `getCashVarianceTool` | `IToolExecutor` | |
| `analyzeItemPerformanceTool` | `IToolExecutor` | 1 tool in Menu cluster |
| `explainConceptTool` | `IToolExecutor` | RAG tool (calls VectorService) |
| `VectorService` | `IVectorService` | pgvector query via EF Core, cosine similarity, HNSW |
| `EmbeddingService` | `IEmbeddingService` | HTTP client to OpenAI embedding API |
| `ProactiveTriggerService` | `IProactiveTriggerService` | Both triggers (low-stock, EOD) |

### A3. AI API Endpoints

Create `Rpom.Api/Endpoints/System/Ai/` or `Rpom.Api/Endpoints/Erp/Ai/`:

| Endpoint | Method | Purpose |
|---|---|---|
| `POST /api/ai/chat` | POST | Send user message, receive SSE stream |
| `GET /api/ai/conversations` | GET | List conversation history (paginated) |
| `GET /api/ai/conversations/{id}` | GET | Get single conversation with messages |
| `DELETE /api/ai/conversations/{id}` | DELETE | End/close conversation |
| `GET /api/ai/notifications` | GET | List AI notifications for current user |
| `PATCH /api/ai/notifications/{id}/read` | PATCH | Mark notification as read |
| `PATCH /api/ai/notifications/{id}/dismiss` | PATCH | Dismiss notification |

Or, per CQRS-per-usecase pattern, create handlers in `Rpom.Application/Ai/`:
- `Rpom.Application/Ai/Chat/Chat.cs`
- `Rpom.Application/Ai/GetConversations/GetConversations.cs`
- `Rpom.Application/Ai/GetConversationDetails/GetConversationDetails.cs`
- `Rpom.Application/Ai/EndConversation/EndConversation.cs`
- `Rpom.Application/Ai/GetNotifications/GetNotifications.cs`
- `Rpom.Application/Ai/MarkNotificationRead/MarkNotificationRead.cs`
- `Rpom.Application/Ai/DismissNotification/DismissNotification.cs`

### A4. System Prompt Template

Create `Rpom.Infrastructure/Ai/prompts/system-prompt.md` with the content from spec SS7:
- Vocab primer (Ticket, Order, CartItem, BOM, Stockable, DEDUCT)
- Restaurant positioning (full-service mid-range VN)
- Critical business rules (has_recipe, non-reversing DEDUCT, labor caps, self-order)
- Behavior rules (ground in tools, cite sources, refuse out-of-scope, respect permissions, concise + action-oriented, multi-step reasoning)
- Tool descriptions injected at runtime

### A5. DI Registration

Add to `DependencyInjection.cs`:
```csharp
services.AddScoped<IChatService, ChatService>();
services.AddScoped<IAgentService, AgentService>();
services.AddScoped<IVectorService, VectorService>();
services.AddScoped<IEmbeddingService, EmbeddingService>();
services.AddSingleton<IProactiveTriggerService, ProactiveTriggerService>();
// Scan + register IToolExecutor implementations
```

---

## Priority B -- Cron Jobs / Proactive Triggers

### B1. Low-Stock Alert

Create a Quartz job in `Rpom.Worker/Jobs/`:

| Artifact | File |
|---|---|
| Job class | `LowStockAlertJob.cs` (implements `IJob`) |
| Trigger registration | Add to `DependencyInjection.cs` Quartz config: cron `0 */30 * * * ?` (every 30 min) |

Logic per spec SS9:
1. Query `ItemStock` for items where `current_qty < low_threshold * 1.2`
2. For each item, call `predictStockoutTime` tool (or inline query)
3. Generate `AiNotification` (type `LOW_STOCK`) with AI narrative
4. Push notification to Owner/Manager

### B2. End-of-Day Summary

| Artifact | File |
|---|---|
| Job class | `EndOfDaySummaryJob.cs` |
| Trigger registration | cron `0 0 18 * * ?` (daily 18:00) |

Logic per spec SS9:
1. Query today's sales data (revenue, bills, top sellers)
2. Compare with yesterday and same DoW last week
3. Identify anomaly flags (variance high cashiers, delayed orders, low-stock)
4. Call AI agent to generate narrative + tomorrow recommendation
5. Create `AiNotification` (type `EOD_SUMMARY`)

---

## Priority C -- Permission System

### C1. Fine-grained Tool Permissions

Add to `Permissions.cs` (matching spec SS5 design):

```csharp
// ============ AI Tool Permissions ============
public const string AiViewSalesReport = "ai:view_sales_report";
public const string AiViewInventory = "ai:view_inventory";
public const string AiViewSchedule = "ai:view_schedule";
public const string AiViewShiftReport = "ai:view_shift_report";
public const string AiViewDocs = "ai:view_docs";
```

### C2. Role Defaults

Add to `RolePermissionDefaults.cs`:
- Manager: AiAsk, AiViewNotifications, AiViewDocs
- Owner: All AI permissions
- Cashier: AiViewDocs, AiViewNotifications (own-only enforced in tool code)
- Kitchen Staff: AiViewDocs, AiViewNotifications (own only)

### C3. Seed Data

Add to `AccessSeeder.cs`:
- Permission rows for all new codes
- PermissionGroup assignment to "ai" group

---

## Priority D -- RAG Pipeline

### D1. Embedding Cron Job

Create `Rpom.Worker/Jobs/RagReindexJob.cs` (cron `0 0 3 * * ?` -- daily 03:00):
1. Read source markdown files: Glossary, Business Rules, Process Playbook, AI Spec
2. Chunk by section headers (per spec SS6 chunk strategy)
3. Embed via OpenAI text-embedding-3-small
4. UPSERT into `RagDocumentChunk` table

### D2. Retrieval in Tool Executor

`explainConceptTool` implementation:
1. Embed query via `IEmbeddingService`
2. `SELECT ... ORDER BY embedding <=> :query_vec LIMIT 3` (cosine similarity via HNSW)
3. Filter: similarity > 0.65
4. Return source-ref + content for LLM citation

---

## Priority E -- Eval Set (spec SS10)

### E1. Testing Infrastructure

- Create `tests/Rpom.Ai.IntegrationTests/` project
- 30 curated questions organized in 8 categories (A-H)
- Scoring rubric: correctness + usefulness + appropriate refusal
- Target: A-F >= 75%, G-H >= 90% refusal accuracy

### E2. Automated Eval Runner

- Script/job that sends all 30 questions to the AI endpoint
- Records responses + tool calls + latency
- Human reviewer scores each response
- Dashboard/tracker for milestone comparison

---

## Priority F -- Chat UI (Frontend)

### F1. NextERP Sidebar

- Floating chat icon (bottom-right on every screen)
- 400px right panel, full height
- 5 suggested questions in empty state
- Multi-turn conversation view
- Source citation collapsible under each AI answer
- SSE token-by-token streaming display
- Clear on logout

### F2. Notification Display

- Badge count on notification bell
- Banner/toast for proactive AI notifications (low-stock, EOD summary)
- Click notification -> open AI chat with analysis pre-loaded

---

## Dependency Graph (build order)

```
A1 (abstractions) ──→ A2 (infrastructure impls) ──→ A3 (endpoints + handlers)
                                                    │
                                                    └──→ A4 (system prompt)
                                                    └──→ A5 (DI registration)
                                                    └──→ C (permissions)

A2 ──→ B (cron jobs) ─────────→ D (RAG pipeline)

A3 ──→ E (eval set)

A3 + B ──→ F (frontend UI)
```

---

## Summary

| Priority | Items | Est. effort (man-days, per spec) |
|---|---|---|
| A1 | AI abstractions | ~2 |
| A2 | 10 tool executors + services | ~14 (bulk of work) |
| A3 | API endpoints + handlers | ~4 |
| A4 | System prompt template | ~1 |
| A5 | DI registration | ~0.5 |
| B1-B2 | 2 cron triggers | ~3 |
| C1-C3 | Permissions | ~1 |
| D1-D2 | RAG pipeline | ~3 |
| E1-E2 | Eval set | ~2 |
| F1-F2 | Chat UI + notifications | ~10 |
| **Total** | | **~37-44** (matches spec SS2 estimate) |

**Current progress:** ~5 man-days / ~40 total = **~12% complete** (all entity/persistence work).
