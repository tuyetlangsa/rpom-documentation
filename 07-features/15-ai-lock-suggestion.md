# 15. AI Lock Suggestion (Gợi ý khoá món do thiếu nguyên liệu)

**Feature code:** AI_LOCK_SUGGESTION
**Area:** I — AI Operations (revenue optimization layer on top of Inventory + Kitchen)
**Status:** Implemented — OR (operations-research) layer complete and tested; LLM advisor is a stub (`NullLockSuggestionAdvisor`); config rows not yet seeded (feature ships disabled by default). See §7.

---

## 15.1. Overview

**Problem this solves:** when a scarce ingredient will run out before the next restock, the
un-managed outcome is that whichever dishes happen to sell first eat the ingredient, and
whatever is left over decides which dishes go dark — with no regard for which dishes actually
earn the restaurant the most. This feature adds a decision layer that computes, ahead of time,
which dishes should be locked (marked out-of-stock) so the remaining stock is steered toward the
highest-value dishes instead of being consumed first-come-first-served.

**What this feature explicitly does NOT do:**
- It does not change `SendOrder`'s behavior of rejecting a whole cart when one line lacks stock —
  that is accepted, unchanged business logic (see `docs/07-features/05-ordering-table-ops.md`).
- It does not make `GetMenu` ingredient-aware — `GetMenu` still shows all active menu items
  regardless of ingredient stock (only `Item.IsStockable` items reflect their own stock; recipe
  items with `HasRecipe=true` are not filtered by BOM availability there). This is also accepted,
  unchanged behavior.
- It never locks anything by itself. It produces a *suggestion*; a human on the KDS approves or
  rejects it before any dish actually goes off-sale.

Rejected purposes (documented to prevent regression — see design spec §1):
- "Fix the menu showing dishes that will fail at send time" — not the goal; that's intended UX.
- "Relieve kitchen staff of judgement" — staff keep final say; the feature informs, not replaces, it.

**Design spec:** `docs/06-design-history/specs/2026-07-31-ai-lock-suggestion-design.md` (v2,
supersedes the original `2026-07-31-ai-lock-suggestion-spec.md`) — read it for the full research
rationale. This doc describes what the merged code actually does.

---

## 15.2. Architecture — OR computes, LLM holds veto power

Research behind the split (arXiv 2601.00121, arXiv 2602.12631, AIM-Bench — cited in the design
spec §2.1) found that an LLM asked to do end-to-end inventory optimization pays a
"hallucination tax," while a pipeline where an algorithm computes the plan and an LLM *reviews*
it with contextual/world knowledge beats either layer alone. RPOM's implementation:

| Layer | Component | Does | Never does |
|---|---|---|---|
| **OR (code)** | `Engine/DemandForecaster.cs`, `Engine/ScarcityDetector.cs`, `Engine/StockAllocator.cs` | Forecast, scarcity detection, optimal fractional-knapsack allocation, gain computation — all pure functions, no DB | Read Owner context, judge business priorities |
| **LLM** | `ILockSuggestionAdvisor` (interface only today — see §15.7) | Verify OR's assumptions via 6 read-only tools, apply Owner free-text context, ACCEPT / MODIFY / REJECT with reasons | Recompute the OR's arithmetic |
| **Human (KDS)** | `ApproveLockSuggestion` / `RejectLockSuggestion` | Final approve (all or a subset) / dismiss | — |

### 15.2.1. The pipeline (`RunLockSuggestionPipeline.cs`)

One MediatR command, `RunLockSuggestionPipeline.Command(bool Force)`, run by a Quartz job every
60 seconds (self-gated on config) and by `POST /api/erp/ai-lock-suggestions/run-now` (`Force=true`,
skips only the interval self-gate). Sequence, with outcome codes returned by the handler:

```
Gate 0  enabled?                     → "DISABLED"           (RunLockSuggestionPipeline.cs:38-39)
        interval elapsed / Force?    → "THROTTLED"           (RunLockSuggestionPipeline.cs:41-48)
OR cheap part:
        horizon = HorizonResolver.DefaultUntil(now)          (RunLockSuggestionPipeline.cs:59)
        forecast = DemandForecaster.Forecast(...)            (RunLockSuggestionPipeline.cs:68)
        no forecast (no sales history in horizon) → "NO_SCARCITY" (RunLockSuggestionPipeline.cs:69)
        scarce = ScarcityDetector.Detect(...)                (RunLockSuggestionPipeline.cs:78)
        no scarcity → "NO_SCARCITY"                          (RunLockSuggestionPipeline.cs:79)
OR expensive part (per scarce ingredient):
        alloc = StockAllocator.Allocate(...)                 (RunLockSuggestionPipeline.cs:91)
        no lock candidates anywhere → "NO_SCARCITY"           (RunLockSuggestionPipeline.cs:95)
Gate 1  dedup/supersede against open PENDING/READY suggestions covering the same ingredients
        all covered & unchanged → "DEDUPED"                  (RunLockSuggestionPipeline.cs:110-119)
Gate 2  totalGain < min_gain_amount → "BELOW_GAIN"            (RunLockSuggestionPipeline.cs:123-125)
        advisor.AdviseAsync(orPlan) — may return null         (RunLockSuggestionPipeline.cs:134)
        persist LockSuggestion(Status=READY) → "CREATED"      (RunLockSuggestionPipeline.cs:140-204)
```

Note: the design spec's data model describes a `PENDING → READY` lifecycle (OR computes, sits
PENDING awaiting the LLM; LLM attaches verdict, becomes READY). In the actual code the OR and LLM
steps run synchronously in one pipeline call, so a suggestion is persisted directly with
`Status = LockSuggestionStatus.Ready` (`RunLockSuggestionPipeline.cs:142`) — `PENDING` is defined
in `LockSuggestionStatus.cs:11` but never assigned by any handler today.

### 15.2.2. The three OR units (pure functions, no DB, unit-tested)

- **`DemandForecaster.Forecast`** (`src/Rpom.Application/Ai/LockSuggestions/Engine/DemandForecaster.cs:13-55`)
  — per-dish demand over `[from, until)`: average quantity sold at the same (weekday, hour) across
  history, falling back to the overall hour-of-day average when there's no same-weekday sample.
  Walks hour-aligned slots weighted by how much of each slot falls inside the horizon
  (`DemandForecaster.cs:38-51`), so a horizon starting mid-hour (e.g. 18:30) doesn't over-count the
  18:00 slot. A dish with zero history in the horizon hours is simply absent from the result — the
  engine never invents demand.
- **`ScarcityDetector.Detect`** (`src/Rpom.Application/Ai/LockSuggestions/Engine/ScarcityDetector.cs:17-40`)
  — `required(material) = Σ forecast(dish) × bomQty`; `usable = CurrentQty − (LowStockThreshold ?? 0)`
  (`ScarcityDetector.cs:35`); scarce when `required > usable`. A material absent from
  `ItemStock` is treated as zero stock, never as unlimited (`ScarcityDetector.cs:32-34`).
- **`StockAllocator.Allocate`** (`src/Rpom.Application/Ai/LockSuggestions/Engine/StockAllocator.cs:17-61`)
  — fractional knapsack: serve dishes in descending value density (`price / qtyPerServing`,
  `StockAllocator.cs:34`) until the usable ingredient runs out; dishes that get zero allocation
  become lock candidates. Gain = optimal-allocation revenue − no-action revenue (stock consumed
  pro-rata by natural demand, `StockAllocator.cs:46-47`), deliberately conservative — it ignores
  `SendOrder`'s whole-cart rejection cascade, so it understates the true benefit of locking early.

---

## 15.3. The three gates

| Gate | Checks | Skips when | Config code |
|---|---|---|---|
| **Gate 0** | Feature enabled + interval elapsed since `last_run_at` | Disabled, or ran too recently (unless `Force=true` from run-now) | `ai_lock_suggestion.enabled`, `ai_lock_suggestion.check_interval_minutes` |
| **Gate 1** | Dedup/supersede — subtract ingredients already covered by an open (`PENDING`/`READY`) suggestion whose gain hasn't materially changed | The new run's ingredient set is empty after subtracting unchanged, already-covered ones | `ai_lock_suggestion.supersede_change_percent` (default logic: replace if `\|Δgain\| / oldGain > pct`) |
| **Gate 2** | Is the projected gain worth waking the LLM at all | `totalGain < min_gain_amount` | `ai_lock_suggestion.min_gain_amount` |

Gate 1 sits between the OR's cheap steps (forecast + scarcity) and its expensive step
(allocation) so a covered-and-unchanged ingredient never pays for the knapsack solve
(`RunLockSuggestionPipeline.cs:98-120` — note allocation for a material actually runs *before*
the dedup filter in code order, at line 84-94, but the *decision* to include a material's gain in
`totalGain`/persistence happens after Gate 1 filters `perMaterial`). Gate 2 is where most runs end
in practice — LLM cost stays near zero.

---

## 15.4. Data model

Three new tables plus the reused semantic-layer table — **no separate benchmark table**. The
per-line `InOrRecommendation` / `InLlmRecommendation` flags on `LockSuggestionItem` ARE the
benchmark data: comparing the two columns across suggestions is how OR-alone vs OR→LLM gain and
divergence rate get measured (design spec §14).

### `LockSuggestion` (`src/Rpom.Domain/Ai/LockSuggestion.cs:12-44`)

| Field | Notes |
|---|---|
| `Status` | `PENDING\|READY\|APPROVED\|REJECTED\|EXPIRED\|SUPERSEDED` (`LockSuggestionStatus.cs`) — code only ever creates `READY` directly |
| `SupersededById` | Self-FK; set when a newer suggestion replaces this one before review |
| `HorizonUntil`, `HorizonSource` (`CONTEXT\|DEFAULT`), `HorizonBasis` | Default horizon = next 06:00 (`HorizonResolver.DefaultUntil`); `CONTEXT` would come from the LLM parsing `AiRestaurantContext`, not implemented today since the advisor is a stub |
| `OrProjectedGain` | The OR's own gain figure, always populated |
| `LlmVerdict` | `ACCEPT\|MODIFY\|REJECT\|null` — **null means the LLM never ran/responded**, distinct from an explicit REJECT (`LlmVerdict.cs:4-5`) |
| `LlmProjectedGain`, `LlmReasoning` | Null when `LlmVerdict` is null |
| `IsBelowOrBaseline` | Safety-valve flag: true when `LlmProjectedGain < OrProjectedGain × safety_ratio` |
| `AiConversationId`, `AiModel`, `AiLatencyMs`, `AiTokenCount` | Full-trace linkage (§15.5) |
| `ExpiresAt` | End of the shift the suggestion was raised in |

### `LockSuggestionIngredient` (`src/Rpom.Domain/Ai/LockSuggestionIngredient.cs`)

One row per at-risk material: `IngredientId`, `UsableQty`, `RequiredQty`, `ShortfallQty`. Gate 1's
dedup query reads this table (`RunLockSuggestionPipeline.cs:102-109`).

### `LockSuggestionItem` (`src/Rpom.Domain/Ai/LockSuggestionItem.cs`)

One row per candidate dish, competing for one `PrimaryIngredientId`: `ValueDensity`,
`ProjectedConsumption`, `RevenueShare` (the OR's numbers), plus:
- `InOrRecommendation` (bool) — true for every OR-produced candidate row
- `InLlmRecommendation` (bool) — true if the LLM kept it (or, with no LLM, defaults to the OR
  plan: `RunLockSuggestionPipeline.cs:176`)
- `AiReason` — the LLM's per-item justification; null when there's no LLM verdict
- `IsApproved` — the staff's final per-item decision, set at approve/reject time

`✓✓` (OR and LLM agree) / `✓✗` (LLM removed) / `✗✓` (LLM added, from `LlmAdded` ids validated
against the catalog — hallucination guard at `RunLockSuggestionPipeline.cs:180-193`) is exactly
the divergence signal the design's research comparison needs.

### `AiRestaurantContext` (`src/Rpom.Domain/Ai/AiRestaurantContext.cs`)

Single active free-text row (`Content`, `UpdatedByStaffId`, `UpdatedAt`, `IsActive`) the LLM would
read for Owner priorities and restock rhythm. Managed via `GetRestaurantContext` /
`UpdateRestaurantContext` (`src/Rpom.Application/Ai/RestaurantContext/`).

### AI call trace (reused, not new)

`AiConversation` / `AiMessage` / `AiToolCallLog` (`src/Rpom.Domain/Ai/AiConversation.cs`,
`AiMessage.cs`, `AiToolCallLog.cs`) are pre-existing entities from the AI Operations Assistant
groundwork, reused here rather than adding new tables. `GetLockSuggestionTrace` reads them; since
the advisor is currently a stub, `AiConversationId` is null on every suggestion produced today, so
the trace endpoint returns the header with an empty message list (`GetLockSuggestionTrace.cs:69-76`)
— that is documented as the expected, non-error state (`GetLockSuggestionTrace.cs:9-13`).

---

## 15.5. API endpoints

| Method | Route | Permission | Handler |
|---|---|---|---|
| `GET` | `/api/kitchen/lock-suggestions/pending` | `ai_lock_suggestion:view` | `GetPendingLockSuggestions` |
| `POST` | `/api/kitchen/lock-suggestions/{id}/approve` (`{itemIds?: int[]}`) | `ai_lock_suggestion:review` | `ApproveLockSuggestion` |
| `POST` | `/api/kitchen/lock-suggestions/{id}/reject` | `ai_lock_suggestion:review` | `RejectLockSuggestion` |
| `POST` | `/api/erp/ai-lock-suggestions/run-now` | `ai_lock_suggestion:manage` | `RunLockSuggestionPipeline` (`Force=true`) |
| `GET` | `/api/erp/ai-lock-suggestions/{id}/trace` | `ai_lock_suggestion:manage` | `GetLockSuggestionTrace` |
| `GET` | `/api/erp/ai-context` | `master_data:view` | `GetRestaurantContext` |
| `PUT` | `/api/erp/ai-context` | `master_data:manage` | `UpdateRestaurantContext` |

**Source:** `src/Rpom.Api/Endpoints/Kitchen/LockSuggestions/GetPendingLockSuggestionsEndpoint.cs:12-18`,
`ApproveLockSuggestionEndpoint.cs:13-20`, `RejectLockSuggestionEndpoint.cs:12-18`,
`src/Rpom.Api/Endpoints/Erp/Ai/RunLockSuggestionNowEndpoint.cs:13-19`,
`GetLockSuggestionTraceEndpoint.cs:13-20`, `GetAiContextEndpoint.cs:13-19`,
`UpdateAiContextEndpoint.cs:14-21`.

Approval is intentionally KDS-only, not ERP: `ApproveLockSuggestion` locks each approved line via
`LockItemArea` (never a direct `ItemAreaLock` insert), which is the same domain command Kitchen
staff use for the manual F5 toggle — so `ai_lock_suggestion:review` sits with Kitchen staff, and
Manager/Owner hold `:view` + `:manage` for oversight and the manual run/trace tools.

### 15.5.1. Approve flow (`ApproveLockSuggestion.cs`)

- `ItemIds` null/empty ⇒ approve every line the LLM recommended (`InLlmRecommendation`); a subset
  list approves only those specific items (`ApproveLockSuggestion.cs:46-48`).
- Each approved line goes through `LockItemArea.Command(AllServingAreas: true,
  LockContainingSetMenus: true, Note: "AI: <reason>")` (`ApproveLockSuggestion.cs:53-58`) — never a
  direct table write.
- A dish already off-sale via an ingredient lock (`Item.LockedByIngredient`,
  `src/Rpom.Application/Kitchen/LockItemArea/LockItemArea.cs:74`) is **treated as success, not
  failure** — the goal (stop selling it) is already met, so the line is marked approved with the
  note appended `"đã khoá sẵn do nguyên liệu"` (`ApproveLockSuggestion.cs:65-71`). Any other
  `LockItemArea` failure aborts the whole batch — no partial approval.
- Lines not in the approved set are explicitly marked `IsApproved = false`
  (`ApproveLockSuggestion.cs:78`); the suggestion moves to `APPROVED`, stamped with
  `ReviewedAt`/`ReviewedByStaffId`.

### 15.5.2. Reject flow (`RejectLockSuggestion.cs`)

Outright rejection — every line marked `IsApproved = false`, no `LockItemArea` call at all, status
→ `REJECTED`. Same not-found / not-ready / expired guards as approve.

---

## 15.6. Configuration — `config_values`, hot-reloaded

| Code | Type | Fallback used in code | Role |
|---|---|---|---|
| `ai_lock_suggestion.enabled` | BOOL | `false` | Gate 0 (`RunLockSuggestionPipeline.cs:38`) |
| `ai_lock_suggestion.check_interval_minutes` | NUMBER | `15` | Gate 0 self-throttle (`RunLockSuggestionPipeline.cs:44-45`) |
| `ai_lock_suggestion.min_gain_amount` | NUMBER | `100000` (VND) | Gate 2 (`RunLockSuggestionPipeline.cs:123-124`) |
| `ai_lock_suggestion.supersede_change_percent` | NUMBER | `25` | Gate 1 supersede threshold (`RunLockSuggestionPipeline.cs:99-100`) |
| `ai_lock_suggestion.safety_ratio` | NUMBER | `0.8` | Safety-valve threshold for `IsBelowOrBaseline` (`RunLockSuggestionPipeline.cs:136-137,150`) |
| `ai_lock_suggestion.last_run_at` | TEXT | — | Run-state bookkeeping; written via `config.SetAsync` every non-throttled tick (`RunLockSuggestionPipeline.cs:50`) |

**Source:** `src/Rpom.Application/Configuration/ConfigCodes.cs:97-102`.

The Quartz job fires every 60 seconds regardless (`ConfigureLockSuggestionJob.cs:9-16`); the
pipeline reads config fresh from the DB on every tick (`IConfigValueService` has no cache layer —
`IConfigValueService.cs:6-7`), so changing any of these values takes effect on the next tick with
no restart.

**Seeded by `ConfigValueSeeder.cs:118-123`** as part of the essential layer, so a fresh database
comes up with the feature enabled at a 15-minute cadence. Confirmed live on 2026-07-31: after an
application start against the dev database, all six rows were present with the defaults above.

The code-level fallbacks in the table are defensive only — they apply when a row is genuinely
missing, which the seeder prevents. Note that `GetBoolAsync`'s fallback for `enabled` is `false`
(`RunLockSuggestionPipeline.cs:38`): a database that somehow lacks the row fails closed rather than
running unattended. `IConfigValueService.SetAsync` no-ops on a missing code by design
(`IConfigValueService.cs:17-19` — "new configs must be added via ConfigCodes catalog + seeder +
migration cycle"), so the ERP config screen edits existing rows and never creates them.

`POST /api/erp/ai-lock-suggestions/run-now` exists for demos so a presenter does not have to wait
for the clock tick or hope scarcity happens on stage — but it still respects Gate 0, so it is
inert until the config rows above exist and `enabled=true`.

---

## 15.7. Current state: LLM advisor not implemented

`ILockSuggestionAdvisor` (`src/Rpom.Application/Ai/LockSuggestions/RunLockSuggestionPipeline/RunLockSuggestionPipeline.cs:252-255`)
is registered against `NullLockSuggestionAdvisor`
(`src/Rpom.Infrastructure/Ai/NullLockSuggestionAdvisor.cs`), which unconditionally returns `null`
and logs that no advisor is configured (`NullLockSuggestionAdvisor.cs:15-21`). Per the contract,
`null` is the defined "LLM unavailable" case (`RunLockSuggestionPipeline.cs:251`), so this is not a
crash path — it is the pipeline's designed degraded mode:

- Every suggestion ships with `LlmVerdict = null`, i.e. **"chưa qua AI"**.
- `InLlmRecommendation` defaults to the OR's own candidate set
  (`RunLockSuggestionPipeline.cs:176`: `llmKept?.Contains(c.ItemId) ?? true`), so `ApproveLockSuggestion`'s
  default "approve everything the LLM recommended" behaves as "approve everything the OR
  recommended" until a real advisor exists.
- `HorizonSource` stays `DEFAULT` (next 06:00) on every suggestion — the `CONTEXT`-derived horizon
  path (parsing `AiRestaurantContext` for a stated restock time) is only reachable through the LLM
  step, which never runs.
- No Azure OpenAI (or any LLM provider) credentials are configured anywhere in this repo — grepping
  for API keys/endpoints under this feature's config/appsettings turns up nothing beyond the
  `ai_lock_suggestion.*` config codes described in §15.6, which are gain/threshold numbers, not
  credentials.

Building the real advisor means implementing `ILockSuggestionAdvisor.AdviseAsync` against an LLM
provider, wiring the 6 read-only tools from the design spec §4
(`getCurrentSituation`, `getRestaurantContext`, `getUpcomingReservations`, `getIngredientHistory`,
`getDishDetails`, `getAlternativeDishes`), and populating `AiConversation`/`AiMessage`/`AiToolCallLog`
per call — none of that exists yet.

---

## 15.8. Known operational constraint — forecast is hour-of-day shaped

Verified live on 2026-07-31: `DemandForecaster` only produces a forecast for hours that have
matching sales history (same weekday+hour, or failing that, same hour-of-day). The demo seed data
(`DemoOperationsSeeder`) writes ticket history clustered at **07:00–13:00 UTC (14:00–20:00
Vietnam — the real meal-service window)**. A pipeline run at **17:57 UTC (00:57 Vietnam)** computes
a horizon of roughly 18:00→05:00 UTC the next day, none of which overlaps the seeded history hours,
so `DemandForecaster.Forecast` returns an empty dictionary and the pipeline correctly reports
`NO_SCARCITY` (`RunLockSuggestionPipeline.cs:68-69`) — **despite** beef demand independently
computed at roughly 157 units/day against only ~22 usable units. This is the engine's "no history ⇒
stay silent, never invent demand" rule working as designed
(`DemandForecaster.cs:9`), not a defect — but it means:

- A demo run outside the seeded meal-service hours will show nothing, even with real scarcity
  present in the data.
- Demos should run during the seeded Vietnamese meal hours, or the ticket history should be seeded
  to cover whatever hours the demo will run in.

---

## 15.9. Testing

All tests live under `tests/Rpom.Application.Tests/Ai/`:

| File | Count | Covers |
|---|---|---|
| `Engine/DemandForecasterTests.cs` | 7 | Weekday/hour matching, hour-of-day fallback, slot-weighting at horizon boundaries, no-history absence |
| `Engine/HorizonResolverTests.cs` | 3 | Default-until-next-06:00 resolution, both sides of midnight |
| `Engine/ScarcityDetectorTests.cs` | 5 | Required-vs-usable math, `?? 0` threshold floor, missing-stock-row-as-zero |
| `Engine/StockAllocatorTests.cs` | 7 | Fractional knapsack ordering, sufficiency stop (no over-locking), gain=0 when uniform value/no scarcity, negative-usableQty floor |
| `RunLockSuggestionPipelineTests.cs` | 11 | All three gates, outcome codes (`DISABLED`/`THROTTLED`/`NO_SCARCITY`/`DEDUPED`/`BELOW_GAIN`/`CREATED`), supersede math |
| `ApproveLockSuggestionTests.cs` | 6 | Approve subset vs full, `LockItemArea` delegation, already-ingredient-locked success path, reject flow |
| `RestaurantContextTests.cs` | 7 | `GetRestaurantContext`/`UpdateRestaurantContext` (4) + `GetLockSuggestionTrace` (3: no-conversation empty list, not-found, ordered messages/tool calls) |

(22 engine unit tests total across the four `Engine/` files — pure functions, no DB.)

---

## 15.10. Out of scope / deferred (per design spec §12)

- Holidays, weather — Owner writes them into `AiRestaurantContext` free text instead.
- Free internet browsing for the LLM agent (injection surface on an action-taking agent).
- Stale-approve merge logic — the race where staff approve a suggestion seconds before a superseding
  one lands is accepted as-is; whatever staff approved executes.
- Auto-lock without human approval — human-in-the-loop via KDS is the design, not a placeholder.
- Unlock suggestions — this feature is lock-only.
- A trace-browsing UI — `GetLockSuggestionTrace` is a single read endpoint; a UI is a later phase.
