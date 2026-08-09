# 16. AI Operations Assistant — Vertical Spine 1.1 (Sales + Generative Visualization)

**Feature code:** AI_OPS_ASSISTANT (sub-project 1 of 5)
**Area:** I — AI Operations
**Status:** Implemented — the vertical spine only (sub-project 1.1 per the build decomposition).
One data tool (`getSalesByPeriod`), the `presentReport` generative-visualization mechanism, chat
endpoint, and a minimal FE chat window. Everything else in the full V1 spec (RAG, remaining tool
clusters, proactive triggers, streaming, chat sidebar) is deferred — see §16.7.

---

## 16.1. Overview

**What this slice proves:** the full loop — user question → Azure OpenAI tool-calling agent →
grounded data tool call → model asks the UI to render a chart via a second tool call → backend
resolves the chart's data against the real tool result → FE renders it — works end-to-end in this
codebase, on the sales domain.

This is sub-project **1** of the five-sub-project decomposition recorded in the design addendum
`docs/superpowers/specs/2026-08-02-ai-assistant-azure-visualization-design.md` §3, which itself
amends the original scope in `docs/04-specs/AI_Operations_Assistant.md` (the V1 spec — 10 tools,
RAG, chat sidebar, 2 proactive triggers, Anthropic Claude). Two decisions in that addendum apply
to this slice:

- **Decision A — LLM provider is Azure OpenAI**, not Anthropic. The V1 spec's `Anthropic.SDK`
  reference was never implemented against; this slice reuses the Azure OpenAI (Foundry) chat-
  completions pattern already proven by the AI Lock Suggestion feature
  (`docs/07-features/15-ai-lock-suggestion.md`) — same `api-version=2025-01-01-preview`, same
  `api-key` header, same three config codes.
- **Decision B — Generative visualization ("Cách 1")**. The AI decides *what* to visualize (via a
  `presentReport` tool call); the frontend decides *how* to render it. Data is never invented by
  the model — it always originates from a prior data-tool call and is injected server-side by
  `dataRef`.

---

## 16.2. Architecture

### 16.2.1. Visualization contract

`AiVisualization` and its nested records are the schema both the agent (backend) and the FE
renderer agree on
(`src/Rpom.Application/Abstraction/Ai/AiVisualization.cs:9-21`):

```csharp
public sealed record AiVisualization(
    string Kind,                                   // "chart" | "table" | "kpi"
    string Title,
    string? ChartType,                             // "line" | "bar" | "pie" | "area" (kind=chart)
    string? XField,                                // category axis field (kind=chart)
    IReadOnlyList<AiSeries>? Series,               // kind=chart
    IReadOnlyList<AiColumn>? Columns,              // kind=table
    IReadOnlyList<AiMetric>? Metrics,              // kind=kpi
    IReadOnlyList<Dictionary<string, object?>>? Data); // resolved rows (never emitted by the model)
```

`Data` is populated only by the backend (§16.2.4) — the model itself never emits raw numeric
arrays, both to keep grounding (it cannot mistype a figure it never re-types) and to save tokens.

### 16.2.2. `IAgentService` — the agent contract

`src/Rpom.Application/Abstraction/Ai/IAgentService.cs:8-16`:

```csharp
public interface IAgentService
{
    Task<AgentTurnResult> RunAsync(long? conversationId, string userMessage, CancellationToken ct);
}

public sealed record AgentTurnResult(
    long ConversationId,
    string Narrative,
    IReadOnlyList<AiVisualization> Visualizations);
```

One call = one full turn: optionally continues an existing `AiConversation`, drives the tool-
calling loop to completion, and returns the final narrative plus any visualizations the model
asked to render. Non-streaming in 1.1 (the design addendum's SSE protocol — `text`/`visualization`/
`status`/`done` events — is deferred; see §16.7).

### 16.2.3. `AzureChatCompletionClient` — reusable Azure REST client

`src/Rpom.Infrastructure/Ai/Chat/AzureChatCompletionClient.cs:15-43` generalizes the request/
response shape verified in `LockSuggestionAdvisor.cs` into a reusable, stateless caller:

- `POST {endpoint}/openai/deployments/{deployment}/chat/completions?api-version=2025-01-01-preview`
  (`AzureChatCompletionClient.cs:17,33`), header `api-key` (`AzureChatCompletionClient.cs:37`).
- Config read fresh from the config table every call — `ConfigCodes.AzureOpenAiEndpoint` /
  `AzureOpenAiApiKey` / `AzureOpenAiDeployment`
  (`AzureChatCompletionClient.cs:27-29`; codes defined at
  `src/Rpom.Application/Configuration/ConfigCodes.cs:106-108`).
- Returns `null` when any of the three config values is missing
  (`AzureChatCompletionClient.cs:30-31`) — the defined "Azure not configured" case, not an error.
- Accepts an optional tool list and forces `tool_choice: "auto"` whenever tools are supplied
  (`AzureChatCompletionClient.cs:34`).
- DTOs (`ChatMessage`, `ChatToolCall`, `ChatTool`, …) mirror the OpenAI/Azure chat-completions
  function-calling shape (`AzureChatCompletionClient.cs:46-91`).

Registered as a typed `HttpClient` in DI: `services.AddHttpClient<Ai.Chat.AzureChatCompletionClient>();`
(`src/Rpom.Infrastructure/DependencyInjection.cs:140`).

### 16.2.4. `AgentService` — the bounded tool loop

`src/Rpom.Infrastructure/Ai/Chat/AgentService.cs:13-169`, registered as
`services.AddScoped<IAgentService, AgentService>();`
(`src/Rpom.Infrastructure/DependencyInjection.cs:141`).

- **Loads or creates** the `AiConversation` (`AgentService.cs:22`, `LoadOrCreateConversationAsync`
  at `AgentService.cs:143-157`) — an existing conversation ID that isn't found silently falls back
  to creating a new one rather than erroring.
- Seeds the message list with the Vietnamese `SystemPrompt` (`AssistantTools.SystemPrompt`) and the
  user's message, and persists the user turn as an `AiMessage` immediately (`AgentService.cs:25-30`).
- **Bounded loop**, `MaxRounds = 6` (`AgentService.cs:17,37`): each round calls
  `AzureChatCompletionClient.CompleteAsync` with the tool defs; if the model returns
  `finish_reason: "tool_calls"`, every call is dispatched (`DispatchToolAsync`,
  `AgentService.cs:69-101`) and its result appended as a `role: "tool"` message before looping
  again; otherwise the model's content is taken as the final narrative and the loop breaks
  (`AgentService.cs:57-58`).
- If `CompleteAsync` returns `null` (Azure not configured), the turn short-circuits with the
  narrative `"AI chưa được cấu hình (Azure OpenAI)."` and no visualizations
  (`AgentService.cs:40-41`) — the documented degraded-mode fallback.
- **Tool dispatch** (`AgentService.cs:76-100`):
  - `getSalesByPeriod` — parses `fromDate`/`toDate`, sends `RevenueReport.Query` via MediatR
    (`AgentService.cs:81`), shapes a `{ total, bills, avgPerBill, daily }` payload from
    `RevenueReport.Response` (`TotalRevenue`, `BillCount`, `AverageBill`, `RevenueTrend` —
    `src/Rpom.Application/Reports/RevenueReport/RevenueReport.cs:15-59`), caches it under a fresh
    `resultId` (`r1`, `r2`, …) in the per-turn `toolResults` dictionary, and returns
    `{ resultId, data }` to the model (`AgentService.cs:82-91`).
  - `presentReport` — does **not** touch the DB. It calls `BuildVisualizations` (§16.2.5) and
    returns a trivial `{"ok":true}` tool result (`AgentService.cs:94-97`).
  - Unknown tool name → `{"error":"unknown tool"}` (`AgentService.cs:100`) — the model is not given
    a way to invoke anything else in 1.1.
- After the loop, persists the assistant's final message, bumps `MessageCount`/`UpdatedAt`, and
  saves (`AgentService.cs:61-64`).

### 16.2.5. `dataRef` resolution — grounding mechanism

`BuildVisualizations` (`AgentService.cs:104-124`) parses the `presentReport` tool-call arguments
into `AiVisualization` records, and `ResolveDataRef` (`AgentService.cs:126-141`) resolves each
visualization's `dataRef` (e.g. `"r1.daily"`) against the per-turn `toolResults` cache:

- Splits on the first `.` — the first segment is the `resultId`, the optional second segment is a
  property path one level into that cached JSON (`AgentService.cs:130-134`).
- The resolved node must be a JSON array; each row's properties are converted to a
  `Dictionary<string, object?>`, numbers coerced to `decimal` (`AgentService.cs:135-139`).
- Any miss (unknown `resultId`, wrong shape, non-array node) resolves to `null` rather than
  throwing — a bad `dataRef` degrades to "no data for this chart," not a 500.

This is unit-tested end-to-end (arguments → resolved rows) in
`tests/Rpom.Application.Tests/Ai/AgentVisualizationTests.cs:9-25`, which feeds a cached `r1` result
and a `presentReport`-shaped argument blob through `AgentService.BuildVisualizations` and asserts
the injected `Data` matches the cached `daily` array.

### 16.2.6. Tool definitions + system prompt

`src/Rpom.Infrastructure/Ai/Chat/AssistantTools.cs:9-27` — exactly two tools in 1.1:

| Tool | Purpose | Schema |
|---|---|---|
| `getSalesByPeriod` | Data tool — revenue total/bills/avg + daily array for charting | `{ fromDate, toDate }` (ISO `yyyy-MM-dd`), both required (`AssistantTools.cs:13`) |
| `presentReport` | Presentation tool — fetches nothing, asks the UI to render | `{ visualizations: [{ kind, title, chartType?, xField?, series?, dataRef? }] }` (`AssistantTools.cs:16`) |

The Vietnamese `SystemPrompt` (`AssistantTools.cs:19-27`) instructs the model to: always ground
numbers in tool output, call `presentReport` with a `dataRef` rather than copying arrays into
arguments, prefer `"line"` for time series, and explicitly say the sales-only scope is not
extended to other domains in 1.1.

---

## 16.3. `POST /api/ai/chat` — endpoint contract

`src/Rpom.Api/Endpoints/Erp/Ai/SendChatMessageEndpoint.cs:8-24`:

- Route: `POST api/ai/chat`
- Permission: `Permissions.AiAsk` = `"ai:ask"`
  (`src/Rpom.Application/Access/Permissions.cs:103`)
- Tag: `"Ai"` (aggregate-style tag per `RequireAuthorization` convention)
- CQRS command: `SendChatMessage.Command(ConversationId, Message)` →
  `SendChatMessage.Response(ConversationId, Narrative, Visualizations)`
  (`src/Rpom.Application/Ai/Chat/SendChatMessage.cs:9-12`). The handler is a thin pass-through to
  `IAgentService.RunAsync` (`SendChatMessage.cs:14-20`).

**Request:**

```json
{ "conversationId": 42, "message": "Doanh thu 7 ngày qua thế nào?" }
```

`conversationId` is nullable — omit or `null` to start a new conversation.

**Response** (`SendChatMessageEndpoint.Request`/`SendChatMessage.Response` JSON shape):

```json
{
  "conversationId": 42,
  "narrative": "Doanh thu 7 ngày qua đạt 8.4 triệu, trung bình ~1.2 triệu/ngày...",
  "visualizations": [
    {
      "kind": "chart",
      "title": "Doanh thu 7 ngày",
      "chartType": "line",
      "xField": "day",
      "series": [{ "name": "Doanh thu", "field": "revenue" }],
      "columns": null,
      "metrics": null,
      "data": [{ "day": "2026-07-27", "revenue": 1200000 }, ...]
    }
  ]
}
```

Non-streaming: the whole turn (tool round-trips included) completes before the HTTP response is
sent. SSE streaming is deferred (§16.7).

---

## 16.4. Frontend

- **Types + client**: `types/api/ai.ts:1-14` (`ChatVisualization`, `SendChatResponse`) and
  `lib/api/ai.ts:6-9` (`aiApi.chat(message, conversationId?)` — plain `http.post` against
  `/api/ai/chat`, no SSE).
- **`VisualizationRenderer`** (`components/ai/VisualizationRenderer.tsx:15-49`): only handles
  `kind === "chart" && chartType === "line"` today, rendered via the existing Syncfusion
  `ChartComponent`/`SeriesDirective` already used elsewhere in the reports module (no new charting
  library). Any other `kind`/`chartType` falls back to a placeholder line, `"[kind] chưa hỗ trợ ở
  bản này"` (`VisualizationRenderer.tsx:16-21`).
- **`AiChatPanel`** (`components/ai/AiChatPanel.tsx:14-64`): local turn list (`user`/`ai`), calls
  `aiApi.chat` on send, tracks `conversationId` returned by the first response so subsequent turns
  continue the same conversation (`AiChatPanel.tsx:26-31`), renders each turn's visualizations
  inline below its bubble. No streaming — the whole bubble appears once the response returns; a
  simple "AI đang trả lời…" busy indicator covers the wait (`AiChatPanel.tsx:49`).
- **`WinAiAssistant`** (`components/windows/WinAiAssistant.tsx:5-11`): thin window wrapper around
  `AiChatPanel`, registered as a desktop window — import + registry entry in
  `components/desktop/DesktopShell.tsx:33,57`, and a subsystem entry in `data/subsystems.ts:32`
  (`{ id: "ai", label: "Trợ lý AI", ..., win: "WinAiAssistant" }`). This is a regular desktop window
  today, not the V1 spec's floating sidebar icon — see §16.7.

---

## 16.5. Testing

`tests/Rpom.Application.Tests/Ai/AgentVisualizationTests.cs` — 1 test, `ResolveDataRef_
InjectsRowsFromCachedToolResult`, covering the `dataRef` resolution path (§16.2.5) that is the
core grounding guarantee of the generative-visualization mechanism. Pure unit test, no DB, no
Azure call — exercises `AgentService.BuildVisualizations` directly with a hand-built tool-result
cache.

No test yet covers the full `AgentService.RunAsync` loop end-to-end (would require mocking
`AzureChatCompletionClient`/`ISender`) or the endpoint/permission wiring — acceptable for this
spine slice; see §16.7 for what a future iteration should add.

---

## 16.6. Configuration

Reuses the three Azure OpenAI config codes already seeded for AI Lock Suggestion (no new codes
added for this slice):

| Code | Read by |
|---|---|
| `azure_openai.endpoint` | `AzureChatCompletionClient.cs:27` |
| `azure_openai.api_key` | `AzureChatCompletionClient.cs:28` |
| `azure_openai.deployment` | `AzureChatCompletionClient.cs:29` |

If any is missing, every `/api/ai/chat` call succeeds at the HTTP layer but returns the fixed
narrative `"AI chưa được cấu hình (Azure OpenAI)."` with an empty `visualizations` array — this is
the intended degraded mode (§16.2.4), not an error response.

---

## 16.7. Deferred (out of scope for 1.1)

Per the design addendum's sub-project decomposition
(`docs/superpowers/specs/2026-08-02-ai-assistant-azure-visualization-design.md` §3):

**→ Sub-project 1.2** — Stock cluster tools (`getStockLevel`, `getIngredientConsumption`,
`predictStockoutTime`), Schedule/Staff cluster (`getScheduleForPeriod`, `getCashVariance`), and
their tool-level RBAC gating. The rest of the Sales cluster from the V1 spec
(`getTopSellers`, `compareSalesPeriods`, `analyzeItemPerformance`) is also not yet built — 1.1
implements only `getSalesByPeriod`.

**→ Sub-project 1.3 / later in 1's own scope** — SSE streaming (`text`/`visualization`/`status`/
`done` events; 1.1 is a single blocking JSON response), the chat sidebar/floating button entry
point described in the V1 spec §9 (1.1 ships as a regular desktop window instead), additional
chart kinds (`bar`, `pie`, `table`, `kpi` — `VisualizationRenderer` only implements `line` today),
and per-tool RBAC gating beyond the single endpoint-level `ai:ask` permission (every tool currently
runs for anyone who can call the endpoint, with no per-tool permission check inside
`AgentService.DispatchToolAsync`).

**→ Sub-project 2** — the remaining tool clusters listed above.

**→ Sub-project 3 (RAG)** — `explainConcept` tool, pgvector retrieval, daily reindex cron. Not
started; no `RagDocumentChunk` reads happen in this slice's code path.

**→ Sub-project 4 (proactive triggers)** — low-stock cron + end-of-day summary cron,
`AiNotification` endpoints. Not started.

**→ Sub-project 5 (eval)** — the 30-question evaluation harness from the V1 spec §10. Not run
against this slice.

Also not carried over from the V1 spec in this slice: conversation memory beyond a single
`AiConversation` row per session (persisted, but no UI to list/resume past conversations), source
citation in the FE (`AiChatPanel` shows the narrative + charts but no "Nguồn: getSalesByPeriod"
line), and the multi-turn empty-state suggested-questions UI.

---

## 16.8. Relationship to AI Lock Suggestion

This slice and `docs/07-features/15-ai-lock-suggestion.md` are **separate features that share
infrastructure, not a dependency chain**:

- Both use the same Azure OpenAI chat-completions REST shape — `AzureChatCompletionClient` here
  generalizes the pattern `LockSuggestionAdvisor` proved.
- Both reuse the pre-existing `AiConversation`/`AiMessage` entities (Lock Suggestion adds
  `AiToolCallLog` on top for its trace endpoint; this slice does not write `AiToolCallLog` rows).
- Lock Suggestion's own LLM advisor (`ILockSuggestionAdvisor`) is still the stub
  `NullLockSuggestionAdvisor` as of this writing (§15.7 of that doc) — this slice does not change
  that; the two advisors are independent call sites and neither implementation was reused for the
  other beyond the shared REST client shape.

---

## 16.9. Sub-project 1.2 — revenue tool expansion + rich visualizations + floating dock

**Status:** Implemented, on top of 1.1. Scope: the rest of the Sales cluster from the V1 spec
(`getTopSellers`, `compareSalesPeriods`, `analyzeItemPerformance`), the `bar`/`pie`/`table`/`kpi`
render kinds `VisualizationRenderer` left unimplemented in 1.1 (§16.7), and the floating
sidebar/dock entry point in place of the 1.1 desktop window. Stock/Schedule/Staff tool clusters
(sub-project 2), RAG (3), proactive triggers (4), and the eval harness (5) are still not started —
see the updated deferred list in §16.9.6. SSE streaming, deferred as "later in 1's own scope" in
1.1's §16.7, is now **permanently out of scope** — the product does not need it.

### 16.9.1. Three new data tools

`src/Rpom.Infrastructure/Ai/Chat/AssistantTools.cs:9-26` — tool set grows from 2 to 5:

| Tool | Purpose | Wraps | Schema (`AssistantTools.cs`) |
|---|---|---|---|
| `getSalesByPeriod` | Revenue total/bills/avg + daily array (unchanged from 1.1) | `RevenueReport.Query` | line 13 |
| `getTopSellers` | Ranked items by revenue or quantity, with % of total | `TopSellerReport.Query` | line 16 |
| `compareSalesPeriods` | Two periods side by side + `changePct` | `RevenueReport.Query` × 2 | line 19 |
| `analyzeItemPerformance` | Per-item quantity/revenue/discount/bill count | `ItemReport.Query` | line 22 |
| `presentReport` | Presentation-only, extended schema (§16.9.2) | — | line 25 |

Dispatch lives in `AgentService.DispatchToolAsync`
(`src/Rpom.Infrastructure/Ai/Chat/AgentService.cs:71-144`), one branch per tool, each caching its
payload under a fresh `resultId` exactly like 1.1's `getSalesByPeriod` branch did:

- `getTopSellers` (`AgentService.cs:96-107`) sends `TopSellerReport.Query(filter, topN, by)` and
  shapes `{ items: [{ rank, itemName, quantity, revenue, pct }] }` from `TopSellerReport.Response`
  (`Rank`, `ItemName`, `TotalQuantity`, `TotalRevenue`, `PercentageOfTotal` —
  `src/Rpom.Application/Reports/TopSellerReport/TopSellerReport.cs:14-17`). `topN` defaults to 10,
  `by` defaults to `"revenue"` (`AgentService.cs:100-101`).
- `analyzeItemPerformance` (`AgentService.cs:109-118`) sends `ItemReport.Query(filter)` and shapes
  `{ items: [{ itemName, uom, quantity, revenue, discount, bills }] }` from `ItemReport.Response`
  (`ItemCode`... `UomCode`, `TotalQuantity`, `TotalRevenue`, `TotalDiscount`, `BillCount` —
  `src/Rpom.Application/Reports/ItemReport/ItemReport.cs:13-17`).
- `compareSalesPeriods` (`AgentService.cs:120-135`) calls `RevenueReport.Query` **twice** — once for
  period A (`fromA`/`toA`), once for period B (`fromB`/`toB`) — and computes
  `changePct = (revenueA - revenueB) / revenueB * 100` (0 when `revenueB` is 0,
  `AgentService.cs:124-125`). Payload is `{ periodA: {...}, periodB: {...}, changePct }`.

All three follow the same caching pattern as 1.1's `getSalesByPeriod`: `toolResults[$"r{++rid}"] =
JsonSerializer.SerializeToElement(payload)`, then return `{ resultId, data }` to the model — no new
grounding mechanism was needed, `ResolveDataRef` (§16.2.5) already handles arbitrary tool payloads.

### 16.9.2. Extended `presentReport` schema + system prompt

`AssistantTools.cs:23-25` extends the `presentReport` tool definition:

- `kind` enum is now `["chart","table","kpi"]` (was implicitly chart-only in 1.1's looser schema).
- `chartType` enum is now `["line","bar","pie","area"]` (1.1 only rendered `line`; the schema itself
  didn't constrain the value).
- New fields: `columns` (`{ field, header, format? }[]`, for `kind: "table"`), `metrics`
  (`{ label, value, unit? }[]`, for `kind: "kpi"`), and `inlineData` (`object[]`) — an escape hatch
  for `kind: "kpi"` results that are small enough (e.g. a two-period comparison) that the model can
  supply them directly instead of pointing a `dataRef` at a cached tool result.

The Vietnamese `SystemPrompt` (`AssistantTools.cs:28-41`) now routes explicitly: rule 2 maps each
question shape to a tool (doanh thu → `getSalesByPeriod`, món bán chạy → `getTopSellers`, so sánh 2
kỳ → `compareSalesPeriods`, hiệu suất từng món → `analyzeItemPerformance`); rule 3 maps
visualization intent to `kind`/`chartType` — time series → `chart`/`line`, ranking → `chart`/`bar`,
share-of-total → `chart`/`pie`, multi-column detail list → `table` (+ `columns`), a few summary
numbers → `kpi` (+ `metrics` + `inlineData`).

### 16.9.3. `BuildVisualizations` — parsing the new shapes

`AgentService.BuildVisualizations` (`AgentService.cs:147-183`) now parses `columns` and `metrics`
into `AiColumn`/`AiMetric` lists (`AgentService.cs:165-171`) alongside the existing `series`
parsing, filling the `AiVisualization.Columns`/`Metrics` slots that were part of the contract since
1.1 (`src/Rpom.Application/Abstraction/Ai/AiVisualization.cs:9-21`, see §16.2.1) but always came
back `null` because nothing populated them.

Data resolution now tries `dataRef` first, falling back to `inlineData` via a new `RowsFrom` helper
(`AgentService.cs:173-174,185-190`) when no `dataRef` is present — same row-shaping logic as
`ResolveDataRef` (numbers coerced to `decimal`, everything else to string), just against the raw
`inlineData` array instead of a cached tool result.

Covered by 2 new unit tests in `tests/Rpom.Application.Tests/Ai/AgentVisualizationTests.cs`
(3 tests total in the file, all passing):
- `BuildVisualizations_Table_ParsesColumnsAndData` (`AgentVisualizationTests.cs:27-44`) — asserts
  `Columns` count/format and resolved `Data` count from a `dataRef`-backed table viz.
- `BuildVisualizations_Kpi_ParsesMetricsFromInlineData` (`AgentVisualizationTests.cs:46-59`) —
  asserts `Metrics` are parsed for a `kpi` viz with no `dataRef` at all.

### 16.9.4. Frontend — all five visualization kinds render

- `types/api/ai.ts:1-10` (`ChatVisualization`) gains `columns` and `metrics`, matching the backend
  contract.
- `components/ai/VisualizationRenderer.tsx:15-111` now branches on `kind`/`chartType` before
  falling through to line-only rendering:
  - `kind === "kpi"` (`VisualizationRenderer.tsx:16-30`) renders a metric-card grid.
  - `kind === "table"` (`VisualizationRenderer.tsx:32-58`) renders an HTML table from `columns` +
    `data`, with `formatCell` (`VisualizationRenderer.tsx:113-122`) applying `money`/`percent`/
    `number` formatting per column.
  - `kind === "chart" && chartType === "pie"` (`VisualizationRenderer.tsx:60-78`) renders a
    Syncfusion `AccumulationChartComponent`/`PieSeries`.
  - `kind === "chart"` with `chartType` in `{line, bar, area}` (`VisualizationRenderer.tsx:80-108`,
    `CARTESIAN` map at line 11) renders the existing `ChartComponent`, now genuinely switching
    series type (`ColumnSeries` for `bar`, `AreaSeries` for `area`) instead of hardcoding `Line`.
  - Anything else still falls back to the unsupported-kind placeholder (line 110).
- `components/ai/AiChatPanel.tsx:14` gains a `suggestions?: string[]` prop — when the turn list is
  empty, it renders clickable suggested-question buttons (`AiChatPanel.tsx:40-53`) that populate the
  input box.

### 16.9.5. Floating dock replaces the desktop window as the entry point

`components/ai/AiAssistantDock.tsx` (new file) is a self-contained floating-action-button +
slide-out panel: a fixed 🤖 button (`AiAssistantDock.tsx:18-25`) toggles a fixed bottom-right panel
(`AiAssistantDock.tsx:27-37`) that hosts `AiChatPanel` with four hardcoded suggested questions
(`AiAssistantDock.tsx:6-11`). Mounted once, globally, in
`components/desktop/DesktopShell.tsx:219` (alongside `Taskbar`/`StartMenu`, outside the per-window
render loop) — so it floats over every desktop screen, not just when the AI window is open.

The 1.1 desktop window (`WinAiAssistant`, `components/windows/WinAiAssistant.tsx`) still exists and
is still registered in the window registry (`DesktopShell.tsx:33,58`), but
`data/subsystems.ts:32`'s `ai` entry now sets `showOnDesktop: false` — it no longer appears as a
desktop icon or Start-menu launch target. The dock is the sole entry point in 1.2; the window
component itself was not deleted (no user-visible way to open it via the desktop UI, but the code
path still works if launched programmatically).

### 16.9.6. Deferred (updated)

Supersedes the 1.1 list in §16.7 for the items resolved below; everything else in §16.7 not
mentioned here is still deferred as stated there.

- **Resolved in 1.2**: the rest of the Sales cluster (`getTopSellers`, `compareSalesPeriods`,
  `analyzeItemPerformance`); `bar`/`pie`/`table`/`kpi` rendering; the floating sidebar/dock entry
  point.
- **SSE streaming** — reclassified from "later in 1's own scope" to **permanently out of scope**;
  1.1/1.2 both ship a single blocking JSON response and the product does not need incremental
  streaming.
- **Still deferred, unchanged**: source citation in the FE narrative (no "Nguồn: getSalesByPeriod"
  line yet); the remaining tool clusters — Stock (`getStockLevel`, `getIngredientConsumption`,
  `predictStockoutTime`) and Schedule/Staff (`getScheduleForPeriod`, `getCashVariance`) — and their
  tool-level RBAC gating (sub-project 2, per-tool permission check inside
  `AgentService.DispatchToolAsync` still does not exist beyond the single endpoint-level `ai:ask`
  permission); RAG / `explainConcept` (sub-project 3); proactive triggers — low-stock and
  end-of-day-summary crons, `AiNotification` endpoints (sub-project 4); the 30-question evaluation
  harness (sub-project 5).
