# AI Lock Suggestion — Design Spec (v2, OR→LLM)

**Date:** 2026-07-31
**Status:** Approved design — supersedes `2026-07-31-ai-lock-suggestion-spec.md` entirely
**Feature code:** AI_LOCK_SUGGESTION

This is a ground-up redesign settled in a brainstorming session on 2026-07-31. The v1 spec's
architecture ("AI does everything, no rule-based pre-filter") is dropped; see §2 for why.

---

## 1. Purpose

**Revenue optimization under ingredient scarcity** — purpose B of three candidates considered, chosen
explicitly by the owner of this project:

> When an ingredient will run short, the un-managed outcome is that low-value dishes eat it first and
> the high-value dishes go dark. Locking the right dishes early steers the remaining stock toward the
> dishes that earn the most, and toward whatever the Owner says matters more than money.

The existing mechanics are **correct and unchanged**: `SendOrder` rejecting the whole cart below the
threshold is intended behavior, and `GetMenu` not reading ingredient stock is intended behavior. This
feature adds a decision layer on top; it does not fix or work around either.

Explicitly rejected purposes (they shaped v1 and are documented to prevent regression):
- ~~"Fix the menu showing dishes that will fail at send time"~~ — that behavior is accepted business logic.
- ~~"Relieve kitchen staff of judgement"~~ — staff keep final say; this feature informs it.

## 2. Architecture: OR computes, LLM holds veto power

### 2.1 Why not "AI does everything" (v1's design)

Research settled this (all verified 2026-07-31):

- **"Ask, Clarify, Optimize"** (arXiv 2601.00121): LLMs as end-to-end optimizers pay a
  **"hallucination tax"** — inability to do grounded stochastic reasoning. Decoupling semantic
  reasoning from math cut inventory costs **32.1%** vs GPT-4o end-to-end.
- **"AI Agents for Inventory Control: Human-LLM-OR Complementarity"** (arXiv 2602.12631), 1,320
  instances: OR alone 0.445 · LLM alone 0.494 · **OR→LLM 0.538 (best, +21% over OR)** · LLM→OR 0.501.
  In OR→LLM the algorithm's recommendation is **advisory input**; the LLM **retains authority to
  override** based on contextual reasoning. The LLM's distinctive contribution: detecting demand
  shifts, product world-knowledge, unexpected events — exactly what an Owner's free-text priorities
  look like.
- **AIM-Bench** (arXiv 2508.11416) documents LLM inventory-decision biases: anchoring, recency bias,
  over-conservatism, and sensitivity to prompt phrasing. §2.3's safety valve exists because of this.
- Commercial POS (Toast, Rezku, MarketMan) all do threshold-mechanical auto-86; none applies AI to
  the *allocation* decision. The gap is the capstone's contribution.

### 2.2 Division of labor

| Layer | Does | Never does |
|---|---|---|
| **OR (code)** | Demand forecast, scarcity detection, optimal allocation, gain computation | Read Owner context, judge business priorities |
| **LLM** | Verify OR's assumptions via tools, apply Owner context, **accept / modify / reject** with reasons | Arithmetic the OR already did; run when there is nothing to decide |
| **Human (KDS)** | Final approve / partial approve / dismiss | — |

Each layer catches the previous one's failure mode: the safety valve catches the LLM drifting; the
kitchen catches both.

### 2.3 Safety valve

The LLM may modify the OR's lock set freely, but the result is checked *after*:

```
if revenue(LLM plan) < revenue(OR plan) × safety_ratio (default 0.8):
    keep the LLM plan, but flag IsBelowOrBaseline
    KDS shows both sides: "AI diverged from the algorithm (−25% projected):
    kept signature dish per Owner context"
```

The veto is never taken away (it is where the +21% lives); it is made visible.

## 3. Pipeline

```
Quartz tick (fixed 60s)
  │  reads config_values EVERY tick — no restart needed to change anything
  │  skip unless: enabled AND now − last_run_at ≥ check_interval_minutes
  ▼
GATE 0  feature enabled?                              [1 config read]
  ▼
OR — cheap part
  1. Horizon: parse from AiRestaurantContext ("beef arrives Mon/Thu");
     fallback = end of current shift cycle (next 06:00, from Shifts table).
     Record HorizonSource = CONTEXT | DEFAULT and HorizonBasis text.
  2. Forecast per-dish demand to horizon (hour-of-day × day-of-week history)
  3. Scarcity: required > usable, where usable = CurrentQty − (LowStockThreshold ?? 0)
     → at-risk ingredient set, e.g. {beef, chicken}
  ▼
GATE 1  dedup — subtract ingredients already covered by an open (PENDING/READY)
        suggestion; empty remainder → stop. Placed here because it needs the
        at-risk set (OR steps 2-3) but spares the expensive steps 4-5.
  ▼
OR — expensive part (only for surviving ingredients)
  4. Optimal allocation: fractional knapsack by value density = price per unit
     of scarce ingredient per serving. Unallocated dishes = lock candidates.
     Multi-ingredient dishes: per-ingredient independent solve, union the lock sets
     (documented approximation; the exact problem is NP-hard).
  5. Gain = revenue(optimal locks) − revenue(no action, stock consumed pro-rata
     by natural demand). Conservative: ignores the whole-cart rejection cascade,
     so it understates the true gain — errs toward silence.
  ▼
GATE 2  gain < min_gain_amount → stop silently.  ← most runs end here; LLM cost ≈ 0
  ▼
LLM — receives OR's full recommendation AS ADVISORY INPUT, verifies via tools (§4),
      returns ACCEPT / MODIFY / REJECT + per-dish reasons (§5)
  ▼
SAFETY VALVE (§2.3)
  ▼
KDS banner → approve / partial approve / dismiss
  ▼
LockItemArea.Command per approved item via MediatR
```

### 3.1 Locks go through `LockItemArea` — never direct inserts

Any table this feature does not own is written only through its handler or endpoint. `LockItemArea`
resolves serving areas, stamps `LockedByStaffId`, writes audit, bumps `MENU` + `FLOOR_PLAN` versions
— skip it and Order/Cashier screens keep selling a locked dish. A dish already ingredient-locked
(`Item.LockedByIngredient`, `LockItemArea.cs:70-75`) counts as **done, not an error**: mark the line
approved with note "đã khoá sẵn do nguyên liệu" and continue. Any other failure aborts the batch
(standard transaction pipeline).

### 3.2 Supersede rule

An open suggestion is **replaced** when circumstances genuinely change:

```
replace when |new gain − old gain| / old gain > supersede_change_percent (default 25%)
```

Symmetric on purpose: a 30-guest reservation appearing (+86%) and a 5kg restock (−79%) both
supersede; gain → 0 retracts the banner outright; a ±1% wobble from forecast noise does not. The old
row keeps its data with `Status = SUPERSEDED` and `SupersededById` set — the chain "18:00 lock 2 →
18:30 group booked → lock 4" is evidence the feature tracks reality.

**Accepted race (owner's decision):** if staff approve a stale banner in the seconds before the KDS
polls the replacement, the system executes exactly what they approved. No merge logic.

### 3.3 Expiry

`ExpiresAt` = end of the shift the suggestion was raised in. Expired rows are marked `EXPIRED` and
kept — "nobody reviewed it in time" is itself a finding.

## 4. LLM tools (6)

Read-only. The LLM is not re-deriving the OR's numbers; it is verifying assumptions and seeing what
the OR is blind to. Every call is logged to `AiToolCallLog` (§7).

| Tool | Answers | Why the OR can't |
|---|---|---|
| `getCurrentSituation()` | time, shift, hours left, **today's sales pace vs same weekday baseline**, committed PENDING demand | OR knows historical averages, not that today is running +40% |
| `getRestaurantContext()` | Owner's free-text priorities, restock rhythm | Unschematizable |
| `getUpcomingReservations(hours)` | parties booked: when, how many, which area | **Known future demand** — not a statistic. A 30-guest 19:00 booking can flip the decision |
| `getIngredientHistory(id, days)` | raw hour-of-day / day-of-week consumption + sample_days | Lets the LLM sanity-check the forecast instead of trusting it |
| `getDishDetails(itemIds)` | price, BOM qty, value density, **set-menu membership**, current lock state | Locking one dish can break a selling set menu — OR doesn't model it |
| `getAlternativeDishes(ingredientId)` | substitutes NOT using the scarce ingredient | "How painful is this lock?" |

**No internet access.** This agent takes business actions; free browsing is a prompt-injection
surface. Weather and holidays are **out of V1** (owner's decision) — the Owner writes "Tết 15-20/2,
closed" into the semantic layer when it matters. Reservation data verified present
(`Reservation.GuestCount`, `TargetTime`); set-menu links verified (`SetMenuDetail`).

## 5. LLM contract

System prompt (Vietnamese) receives OR's recommendation as advisory input plus the restaurant
context, and must return:

```json
{
  "verdict": "ACCEPT | MODIFY | REJECT",
  "itemsToLock": [
    { "itemId": 1, "keep": true|false, "reason": "1-2 câu tiếng Việt" }
  ],
  "addedItems":   [ { "itemId": 9, "reason": "..." } ],
  "reasoning": "tổng hợp, tiếng Việt — nêu rõ đã kiểm chứng gì qua tool nào"
}
```

Hard rules in the prompt:
1. OR's numbers are the arithmetic ground truth — do not recompute them; challenge their *inputs*
   (via tools) if something looks off.
2. Owner context can override the ranking, never silently: name the dish and the instruction.
3. `REJECT` is legitimate ("today's pace is normal, the spike was a one-off catering order") — an
   empty lock list with a reason.
4. Reference tool evidence in `reasoning` — a claim with no tool behind it is a guess.

Handler-side validation: any `itemId` not in OR's candidate list or the catalog is dropped (LLM
hallucination guard); malformed JSON → one retry → fall back to OR's plan labeled **"chưa qua AI"**
(`LlmVerdict = null`). LLM timeout → same fallback. The feature never goes dark because the LLM did.

## 6. Data model

Four tables — three new + semantic layer. The v1 `LockSuggestionBenchmark` is **dropped**: its five
recorded problems (deferred §11 of v1) are all resolved by the two-flag design below, and the
research benchmark (OR-alone vs OR→LLM) reads directly from these columns.

```
LockSuggestion
├── Id, Status (PENDING|READY|APPROVED|REJECTED|EXPIRED|SUPERSEDED)
├── SupersededById → LockSuggestion
├── HorizonUntil, HorizonSource (CONTEXT|DEFAULT), HorizonBasis (text)
├── OrProjectedGain (decimal)
├── LlmVerdict (ACCEPT|MODIFY|REJECT|null=LLM unavailable)
├── LlmProjectedGain (decimal?), LlmReasoning (text?)
├── IsBelowOrBaseline (bool)          -- safety-valve flag
├── AiConversationId → AiConversation -- full trace (§7)
├── AiModel, AiLatencyMs, AiTokenCount
└── CreatedAt, ExpiresAt, ReviewedAt, ReviewedByStaffId

LockSuggestionIngredient              -- one suggestion spans many ingredients;
├── LockSuggestionId, IngredientId    -- GATE 1 dedup queries this table
└── UsableQty, RequiredQty, ShortfallQty

LockSuggestionItem
├── LockSuggestionId, ItemId, PrimaryIngredientId
├── ValueDensity, ProjectedConsumption, RevenueShare   -- OR's numbers
├── InOrRecommendation (bool)         -- ✓✓ agree · ✓✗ LLM removed · ✗✓ LLM added
├── InLlmRecommendation (bool)        -- the benchmark IS these two columns
├── AiReason (text)                   -- mandatory when the flags differ
├── IsApproved (bool?), SortOrder

AiRestaurantContext                   -- semantic layer (unchanged from v1)
├── Id, Content (text), UpdatedByStaffId, UpdatedAt, IsActive
```

Facts the semantic layer carries, distinguished on purpose:
- **Facts** ("beef arrives Mon/Thu") → OR consumes them via horizon parsing
- **Values** ("night shift must always have Phở", "never lock signatures") → LLM consumes them to
  bend the allocation

## 7. AI call trace (owner requirement)

Every LLM invocation is fully recorded, reusing the **existing, unbuilt** AI entities — no new
tables:

```
AiConversation   1 job invocation = 1 conversation
  │              OwnerStaffId → made NULLABLE (system-initiated; entity has no data yet)
  │              Title = "Lock suggestion — Thịt bò 2026-07-31 18:00"
  └─ AiMessage   SYSTEM (prompt + context) → USER (OR recommendation)
     │           → TOOL_CALL (per tool result) → ASSISTANT (verdict), SequenceNumber, TokenCount
     └─ AiToolCallLog  ToolName, InputJson, OutputJson, Status, ErrorMessage, LatencyMs
```

Purpose, in order: defense evidence ("here is what the AI saw, called, and why it overrode the
algorithm" — irreproducible if not captured live), diagnosis of phrasing-sensitivity (AIM-Bench),
the *why* behind an `InOr≠InLlm` row, cost tracking. V1 exposes one read endpoint; a browsing UI is
V2. The future AI Operations Assistant shares this same infrastructure.

## 8. Configuration — all in `config_values`, hot-reloaded

Quartz fires every 60s (appsettings, effectively never changed); the job reads config each tick and
self-gates on `last_run_at`. Changing any value takes effect on the next tick, **no restart** —
`ConfigValueService.GetAsync` reads the DB directly (verified: no cache layer).

| Code | Type | Default | Role |
|---|---|---|---|
| `ai_lock_suggestion.enabled` | BOOL | true | Gate 0 |
| `ai_lock_suggestion.check_interval_minutes` | NUMBER | 15 | demo: set to 1 |
| `ai_lock_suggestion.min_gain_amount` | NUMBER | 100000 | Gate 2 (VND). 100k ≈ 2-3 dishes of demo-menu revenue — low enough to fire in demos, high enough to ignore noise; tune from the sensitivity table |
| `ai_lock_suggestion.supersede_change_percent` | NUMBER | 25 | §3.2 |
| `ai_lock_suggestion.safety_ratio` | NUMBER | 0.8 | §2.3 |
| `ai_lock_suggestion.last_run_at` | TEXT | — | run state (accepted impurity: state in the config table, not worth a table) |

Every tunable from this design is here, not hardcoded — for demos (lower `min_gain_amount` to make
the feature fire easily) and for the report (sensitivity table across thresholds).

**Demo timing matters — the forecast is hour-of-day shaped.** Verified live on 2026-07-31: with the
demo ticket history sitting at 07:00-13:00 UTC (14:00-20:00 Vietnam — the real meal service) and the
job running at 17:57 UTC (00:57 Vietnam), the horizon covered hours 18→05 and matched no history at
all, so the pipeline correctly returned `NO_SCARCITY` despite beef demand of ~157/day against 22
usable. That is the "no history ⇒ stay silent" rule working, not a fault — but it means a demo run
outside the seeded service hours will show nothing. Demo during Vietnamese meal hours, or seed ticket
history into the hours you intend to present in.

**`POST /api/erp/ai-lock-suggestions/run-now`** — same pipeline, manually triggered. Demos must not
wait for a clock tick or hope scarcity happens on stage.

## 9. Endpoints & permissions

| Method | Route | Permission |
|---|---|---|
| GET | `/api/kitchen/lock-suggestions/pending` | `ai_lock_suggestion:view` |
| POST | `/api/kitchen/lock-suggestions/{id}/approve` (`{itemIds?}`) | `ai_lock_suggestion:review` |
| POST | `/api/kitchen/lock-suggestions/{id}/reject` | `ai_lock_suggestion:review` |
| POST | `/api/erp/ai-lock-suggestions/run-now` | `ai_lock_suggestion:manage` |
| GET | `/api/erp/ai-lock-suggestions/{id}/trace` | `ai_lock_suggestion:manage` |
| GET/PUT | `/api/erp/ai-context` | `master_data:view` / `manage` |

Approval is KDS-only: `LockItemArea` requires the signed-in station (`KitchenStation.NotSelected`
otherwise), so `ai_lock_suggestion:review` goes to Kitchen staff; Manager/Owner hold `:view` +
`:manage`.

## 10. Error handling

| Scenario | Behavior |
|---|---|
| LLM timeout / API error / bad JSON ×2 | OR plan ships labeled "chưa qua AI" |
| LLM hallucinates item ids | Drop invalid, keep valid |
| LLM plan < 0.8 × OR | Flag, show both sides, still ship |
| No DEDUCT history | **Silence** — never predict from nothing (current DB state: bom_lines = item_stocks = stock_movements = 0; the feature must be quiet, not crash) |
| Dish without price / ingredient without BOM | Excluded from ranking, logged |
| Ambiguous/empty context | Horizon falls back to DEFAULT, recorded as such |
| Job at 05:59 (horizon ≈ 1 min) | Gain ≈ 0 → Gate 2 stops it naturally |

## 11. Testing

- **OR layer = pure functions, no DB**: ranking order, scarcity math (`?? 0` floor), allocation
  stops at sufficiency (no over-locking), gain = 0 when no scarcity / uniform value, horizon
  parsing + fallback.
- **Gates**: disabled → nothing; dedup {beef covered, chicken passes}; supersede +86% / −79% / −1%.
- **LLM layer with mocked `IAiService`**: hallucinated ids dropped, timeout → "chưa qua AI",
  below-baseline flag set, InOr/InLlm recorded per line.
- **Integration (Testcontainers)**: approve → LockItemArea → MENU+FLOOR_PLAN bumped;
  ingredient-locked dish counts as done; **empty database stays silent** (that is today's state).
- **Replay fixtures**: recorded scenarios (stock + history + context) with pinned OR outputs, so a
  formula change that shifts results is caught.

## 12. Out of scope V1

| Item | Why |
|---|---|
| Holidays (API or table) | Owner decision; free APIs lack lunar dates anyway (Nager.Date has no Tết — verified); semantic layer covers it |
| Weather | External dependency; not demoable on stage |
| Free internet browsing for the agent | Injection surface on an action-taking agent |
| Stale-approve merge logic | Owner accepts the race (§3.2) |
| Auto-lock without human approval | Human-in-loop is the design |
| Unlock suggestions | Lock-only per original decision |
| Trace-browsing UI | One read endpoint in V1 |

## 13. Prerequisite — blocking

The OR layer reads `bom_lines`, `item_stocks`, `stock_movements` (DEDUCT history). **All three are
empty today; 232 items claim HasRecipe with zero BOM lines.** Until seeded — through the APIs
(`POST /api/items/{id}/bom`, `POST /api/stock-movements`), never raw inserts — every run ends at
Gate 1 with nothing at risk. Build the data first, verify `getIngredientStatus`-equivalent queries
return real numbers, then build the engine.

## 14. Success criteria

No invented thresholds (a real 4% gain must not be reported as failure against a made-up 10%).
V1 measures and reports:

- OR-alone vs OR→LLM projected-gain gap, and divergence rate (`InOr ≠ InLlm` share) — the research
  comparison, reproducing the setup of arXiv 2602.12631 at capstone scale
- Staff agreement rate = approve / (approve + reject)
- Share of suggestions that shipped "chưa qua AI" (LLM availability)
- LLM latency (< 5s UX bound) and monthly token cost
- A negative result honestly measured ("the LLM never beat the OR baseline") is a valid finding
