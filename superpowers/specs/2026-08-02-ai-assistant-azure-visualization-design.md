# AI Operations Assistant — Azure Provider + Generative Visualization (Design Addendum)

**Date:** 2026-08-02
**Status:** Approved design (brainstorm session 2026-08-02)
**Amends:** `docs/04-specs/AI_Operations_Assistant.md` (V1 spec, 2026-07-03)
**Feature code:** AI_OPS_ASSISTANT

This addendum does **not** re-design the AI Operations Assistant. The V1 spec already fixed
the architecture (tool-using agent, ~10 read-only tools, RAG over docs, chat sidebar, 2 proactive
triggers, permission matrix, 30-question eval). This document records only the two decisions made
in the 2026-08-02 brainstorm that **diverge from that spec**, plus how the full build is decomposed
into sub-projects.

---

## 1. Decision A — LLM provider is Azure OpenAI (not Anthropic)

The V1 spec (§4) records **Anthropic Claude** as the finalized provider (Spike Sprint 2,
`Anthropic.SDK` referenced in `Rpom.Infrastructure.csproj`). Since then, the **AI Lock Suggestion**
feature (2026-07-31, the only AI feature actually built) was implemented against **Azure OpenAI
(Foundry) chat-completions** — see `Rpom.Infrastructure/Ai/LockSuggestionAdvisor.cs`. Config already
exists: `ConfigCodes.AzureOpenAiEndpoint`, `AzureOpenAiApiKey`, `AzureOpenAiDeployment`, read from the
config table at call time.

**Decision:** the Assistant uses **Azure OpenAI** — the provider already integrated and proven in
this codebase. Rationale: one provider across all AI features; no second SDK/credential to manage;
`LockSuggestionAdvisor` already proves Azure chat-completions **with tool calling** works here.

**Implication:**
- Generalize the proven pattern in `LockSuggestionAdvisor` (hand-rolled REST against
  `api-version=2025-01-01-preview`, which is verified working against the Foundry resource) into a
  **reusable** `IChatService` / `IAgentService` that supports: message history, tool (function)
  definitions, `tool_choice`, streaming, and a multi-step tool-calling loop.
- Config source stays the config table (same three codes). No new infra.
- Embedding model for RAG (sub-project #3) is decided in that sub-project's spec (Azure embeddings
  deployment vs OpenAI `text-embedding-3-small` — deferred, out of scope here).
- Update `AI_Operations_Assistant.md` §4 "LLM provider" row and §11 spike note to Azure OpenAI when
  the spec is next revised. `Anthropic.SDK` may be removed once no code references it.

---

## 2. Decision B — Generative Visualization (AI returns charts, not only text)

The V1 spec's ten tools all **return data** and the UI (§9) describes **text answers with source
citation** — there is **no mechanism for the AI to return a chart or a rendered report**. The
2026-08-02 brainstorm added this capability. This is genuinely new design.

Chosen approach (of three considered — "server picks a default chart" and "structured final JSON"
were the alternatives): **"presentation tool"**. The AI decides *what* to visualize; the frontend
decides *how* to render; data always originates from a data tool (grounded, never invented).

### 2.1 Mechanism

`presentReport` is a **tool** in the tool set — but unlike data tools it fetches nothing. It is a
one-way signal to the UI: "render these visualizations." The model calls it (with schema-validated
arguments) instead of writing JSON inside free text, so the payload is always well-formed.

Turn flow (concrete example — user asks *"Doanh thu 7 ngày qua thế nào?"*):

```
1. Model → data tool   getSalesByPeriod(from, to)
       BE executes report handler, returns { resultId: "r_88", daily: [{day,revenue}, …] }
2. Model → presentReport({ visualizations: [
       { kind:"chart", chartType:"line", title:"Doanh thu 7 ngày",
         xField:"day", series:[{name:"Doanh thu", field:"revenue"}],
         dataRef:"r_88.daily" } ] })
       BE resolves dataRef → injects the real array → emits a `visualization` SSE event → returns
       a trivial tool result ("ok") to the model.
3. Model → streams the final narrative as normal assistant text (SSE `text` events).
```

- **Narrative comes from the model's normal assistant text** (streamed token-by-token), NOT from a
  `presentReport` argument. `presentReport` carries only the visualization specs. This keeps
  streaming UX simple and separates "the words" from "the pictures."
- When the model calls `presentReport`, the agent loop resolves + forwards the specs, returns a
  minimal ok result, and lets the model continue to its final text.

### 2.2 Visualization contract

A stable schema both BE (what the model emits) and FE (the renderer) agree on:

```
Visualization {
  kind:      "chart" | "table" | "kpi"
  title:     string
  # kind = "chart"
  chartType?: "line" | "bar" | "pie" | "area"
  xField?:    string                       # category axis field name
  series?:    [{ name: string, field: string }]
  # kind = "table"
  columns?:   [{ field: string, header: string, format?: "money"|"number"|"percent"|"date" }]
  # kind = "kpi"
  metrics?:   [{ label: string, value: string, unit?: string }]
  # data
  dataRef?:   string                       # path into a prior tool result, e.g. "r_88.daily"
  inlineData?: object[]                     # fallback for tiny/derived data
}
```

Chart-type guidance lives in the system prompt: time series → `line`, ranking → `bar`, composition
→ `pie`, single numbers → `kpi`, row detail → `table`.

### 2.3 Data-by-reference

BE keeps a **per-turn map** of tool results (`resultId` → data). `dataRef` is a dotted path into
that map. Before emitting the `visualization` event, BE resolves the path and injects the real
`data`. Benefits: the model never re-emits large arrays (token cost) and can never mistype a number
(grounding). `inlineData` is only for small derived series the model computes itself.

### 2.4 Backend needs (beyond the V1 spec)

- `presentReport` tool definition + a handler that resolves `dataRef` and emits SSE `visualization`
  events (it does not touch the DB).
- Per-turn tool-result cache keyed by `resultId`.
- SSE event protocol on `POST /api/ai/chat`: `text` (narrative token deltas), `visualization` (one
  resolved spec), `status` (optional "calling tool X"), `done`.
- Data tools return a stable `resultId` + chart-ready arrays (the report handlers already produce
  these shapes — `breakdown`, `revenueTrend`, `TopSellerRow[]`, `CategoryReportRow[]`, …).

### 2.5 Frontend needs (beyond the V1 spec)

- Chat panel renders a **stream of blocks**: markdown text + visualization blocks, in arrival order.
- A generic `<VisualizationRenderer spec>` that maps `kind`/`chartType` onto the **existing Syncfusion
  components already used in the report tabs** (line/bar/pie chart, grid/table, KPI card). No new
  charting library.
- SSE client that handles `text`, `visualization`, `status`, `done` events.

### 2.6 What this amends in the V1 spec

- **§5 Tools:** add `presentReport` as tool #11 (presentation, not data; read-only; permission
  `ai:ask`).
- **§9 UI:** the chat panel renders visualizations inline, not only text + citations.

---

## 3. Build decomposition (full Assistant, in dependency order)

The full Assistant (~37–44 man-days per spec) is built as five sub-projects. **Each gets its own
spec → plan → implementation cycle.** This addendum covers only the cross-cutting decisions above;
each sub-project spec fills in its own detail.

| # | Sub-project | Scope |
|---|---|---|
| **1** | **Vertical spine (start here)** | Azure `IChatService`/`IAgentService` + tool-calling loop · `POST /api/ai/chat` + conversation persistence (entities exist) · system prompt · **Sales cluster tools** (`getSalesByPeriod`, `getTopSellers`, `compareSalesPeriods`, `analyzeItemPerformance`) · **`presentReport` + visualization contract (Decision B)** · **FE chat sidebar + `VisualizationRenderer` + SSE** · RBAC gating on tools |
| **2** | Remaining tool clusters | Stock (`getStockLevel`, `getIngredientConsumption`, `predictStockoutTime`), Schedule/Staff (`getScheduleForPeriod`, `getCashVariance`) + their permissions |
| **3** | RAG layer | embedding service · pgvector retrieval · daily reindex cron · `explainConcept` tool |
| **4** | Proactive triggers | low-stock cron + end-of-day summary cron · `AiNotification` endpoints · FE notification display |
| **5** | Eval + tuning | 30-question harness · scoring · prompt/tool tuning to hit the spec's quality bar |

**Why #1 first:** it proves the entire loop end-to-end (question → tool calls → grounded answer →
rendered chart) and front-loads the two riskiest, never-before-built pieces (Azure agent loop +
generative visualization). Sub-projects 2–5 extend a working spine.

Dependencies: `1 → 2` (more tools on the same loop); `1 → 3` (RAG is another tool + infra);
`1,3 → 4` (triggers reuse tools + narrative); `1 → 5` (eval needs the endpoint).

---

## 4. Deferred to sub-project specs (not decided here)

- Conversation memory: in-session vs persisted (spec says in-session v1; entities support persist).
- Streaming granularity (token-level vs message-level) — v1 may start message-level and add tokens.
- Embedding provider for RAG (Azure vs OpenAI) — decided in sub-project #3.
- Exact SSE framing, agent-loop max-steps / cost guard, and tool-result cache lifetime — in #1's spec.

---

## 5. Sign-off

Provider = Azure OpenAI and Generative Visualization (Cách 1) approved in the 2026-08-02 brainstorm
by the project owner (Long). Next step: write the **sub-project #1** spec + implementation plan.
