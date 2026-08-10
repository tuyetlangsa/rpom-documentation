# 4.4 Algorithms

## 4.4.1 Cook-Sequencing Suggestion Algorithm (ATC — Apparent Tardiness Cost)

### 4.4.1.1 Class Diagram

> **[INSERT FIGURE — `class-diagram.svg`]**
>
> *Figure 4.4.1.1 Class Diagram*

### 4.4.1.2 Sequence Diagram

> **[INSERT FIGURE — `sequence-diagram.svg`]**
>
> *Figure 4.4.1.2 Sequence Diagram*

### 4.4.1.3 Summary

This algorithm ranks the dishes that are currently waiting at one kitchen station and tells the
cook which dish is the best one to start next. It is **advisory**: the Kitchen Display System (KDS)
board keeps its original first-in-first-out (FIFO) ordering, and the algorithm only adds a
"Cook next" strip on top of it. The cook always makes the final decision.

**Input**

- The queue of PENDING dishes of the caller's kitchen station (single dishes and set-menu components)
- For every dish: the time it was sent to the kitchen, its promised preparation budget, and its
  manual priority flags (rushed by the cashier, pinned by the cook)
- The historical cook time of every menu item, learned from previously finished dishes
- Tuning parameters read from the system configuration table

**Output**

- An ordered list of at most *N* suggestions (default 5), each carrying its rank, its priority
  index, the estimated cook time, the remaining time until its due moment, and a set of
  display badges (`RUSHED`, `PINNED`, `LATE`, `NEAR_DUE`, `QUICK`)

### 4.4.1.4 Defined Problem

Before this feature, the KDS displayed dishes strictly in the order they arrived, with two manual
overrides (pin and rush). Pure FIFO is easy to understand but it is blind to two facts that
matter in a real kitchen:

- Dishes do **not** cost the same amount of time. One slow dish placed first can delay every fast
  dish behind it.
- Dishes do **not** have the same deadline. A dish sent later can be closer to being late than a
  dish sent earlier, because each menu item carries its own preparation budget.

The station therefore has to answer, repeatedly and under time pressure: *given everything that is
waiting right now, which dish should be started next so that the fewest guests wait longer than
promised?*

Formally, one kitchen station is a **single-machine scheduling problem**: the dishes are jobs, the
cook is the machine, cooking is non-preemptive (a dish that is started is finished), and the
objective is to minimise **weighted tardiness** — the total amount of time by which dishes miss
their promised moment, with urgent dishes counting more. Weighted tardiness on a single machine is
NP-hard, so the system uses a ranking heuristic rather than an exact optimiser: the ranking must be
recomputed every few seconds on a tablet, so an exact solver is not an option.

### 4.4.1.5 Attribute Definition

**Per-dish attributes**

| Symbol | Meaning | Source in the system |
|---|---|---|
| `r` | Release time — the moment the dish was sent to the kitchen | `OrderItem.SentAt` (a set-menu component inherits the `SentAt` of its parent line) |
| `p` | Processing time — how long the dish actually takes to cook | Median of `ReadyAt − StartCookAt` over the historical window for that `ItemId`; falls back to `Item.PrepMinutes`, then to a global default |
| `d` | Due date — the moment the dish should be ready | `SentAt + Item.PrepMinutes` |
| `t` | Current time | System clock at the moment the ranking runs |
| `dueIn` | Remaining time until the deadline | `d − t` |
| `slack` | Spare time still available before the dish becomes late | `dueIn − p`; a negative value means the dish can no longer be finished on time |
| `w` | Priority weight | `OrderItem.IsRushed` (cashier pushed the dish) and `KitchenOrderPin` (cook pinned the order) |

**Queue-level attributes**

| Symbol | Meaning |
|---|---|
| `p̄` | Average processing time of the dishes currently waiting at the station; it is the scale that makes the urgency term dimensionless |
| `K` | Look-ahead parameter — how far ahead of a deadline the algorithm starts treating a dish as urgent |
| `N` | Number of suggestions shown in the strip |

**Filtering rules that define what is a candidate**

A dish enters the ranking only if it belongs to the caller's station, is still `PENDING`, belongs to
an order in `SENT` or `PROCESSING` state on a ticket that is still `OPEN`, and is not a refund line.
Both plain order lines and set-menu components are candidates, so a station that only cooks one
component of a set still receives a suggestion for it.

### 4.4.1.6 Considered Solutions and Selection Rationale

Three candidate rules were designed and compared before one was implemented. Each was specified
with three decision factors so that they could be judged on equal terms.

**Option 1 — EDD / Slack (optimises punctuality).** Sort by the earliest due date, break ties by the
smallest slack or the smallest critical ratio `(d − t) / p`, and let the manual flags override
everything. It is the easiest rule to explain, it needs almost no historical data, and on a single
machine it provably minimises the maximum lateness. Its weakness is that it ignores how long a
dish takes: a slow dish whose deadline is near will still be started ahead of three quick dishes
that could all have been finished inside the same window, and when everything arrives at once EDD
degenerates into FIFO.

**Option 2 — Batching + SPT (optimises throughput).** Group waiting dishes of the same menu item
into one batch, prefer the shortest cook time inside and between batches, and add an anti-starvation
ceiling so that a dish waiting too long is pulled forward. This produces the highest number of
finished dishes per hour and matches how a kitchen really works (grilling five identical portions
together). Its weakness is fairness: a slow or unique dish can be postponed repeatedly, so one
table waits far longer than the rest, and the rule depends entirely on the quality of the
historical cook-time data.

**Option 3 — ATC composite (balances both).** Combine both concerns into a single index per dish:
the weighted-shortest-processing-time term `w / p` favours important and fast dishes, and an
exponential urgency term raises the index as the slack shrinks. This is the Apparent Tardiness Cost
rule of Vepsalainen and Morton (1987), one of the strongest known construction heuristics for
weighted tardiness.

**Comparison**

| Criterion | Option 1 — EDD / Slack | Option 2 — Batching + SPT | Option 3 — ATC composite |
|---|---|---|---|
| Main objective | Punctuality | Throughput | Balance of both, plus priority |
| Sorts by | `d` | Batch size, then `p` | Composite index `I(t)` |
| Factor 1 | Due date `d` | Same `ItemId` grouping | Priority weight `w` |
| Factor 2 | Slack / critical ratio | Cook time `p` | Cook time `p` |
| Factor 3 | Manual override + late flag | Anti-starvation ceiling | Urgency from `d` |
| Historical data needed | Low | High | High |
| Explainability | Highest | Medium | Lowest |
| Main risk | Fast dishes stuck behind slow ones | Individual tables starved | Mis-tuned `K`, noisy `p` |

**Decision.** Option 3 (ATC) was selected, for four reasons:

1. **It contains the other two.** When deadlines are far away the exponential term is flat and the
   index degenerates to `w / p`, i.e. the throughput behaviour of Option 2. When deadlines get
   close the exponential term dominates and the index behaves like Option 1. The rule therefore
   switches mode by itself instead of forcing a permanent choice between punctuality and throughput.
2. **The required data already exists.** `SentAt`, `StartCookAt`, `ReadyAt` and `PrepMinutes` are
   already recorded for every dish, so the historical estimate of `p` — the part that makes the
   suggestion data-driven rather than a fixed rule — needs no new data capture.
3. **It is cheap enough for real time.** Scoring is one pass over the queue, `O(n)`, followed by a
   sort, `O(n log n)`, on a queue of at most a few dozen dishes.
4. **The measured result was the best of the four policies tested** (Section 4.4.1.11).

**What was deliberately dropped.** Batching (Option 2) was not implemented in this version: merging
identical dishes into one batch changes the effective cook time, which would invalidate the
replay-based measurement used to prove the algorithm's benefit, and it introduces a starvation risk
that needs its own safeguard. It is kept as a layer that can be added on top of ATC later. The pure
EDD rule was kept only as a comparison baseline in the offline replay.

**What was deliberately kept unchanged.** Two integration strategies were considered: reordering the
KDS board itself, or adding a separate suggestion strip. The second was chosen. Reordering the board
would have meant rewriting four existing sort functions on the server and the client and would have
made the board's contents move under the cook's finger on every poll. The additive strip changes no
existing ordering code, keeps the untouched FIFO board available as a comparison baseline, and
preserves the rule that the human makes the final decision.

### 4.4.1.7 Solution

**Step 1 — Resolve the station and the feature switch.**
The station is taken from the calling staff account, not from the request, so one cook can never
receive another station's queue. If no station is selected, or the station is inactive, the request
fails. If the `kitchen.atc.enabled` switch is off, the endpoint returns an empty suggestion list and
the KDS behaves exactly as it did before the feature existed.

**Step 2 — Collect the candidate queue.**
Two reads are performed against the same filters: PENDING order lines of this station, and PENDING
set-menu components of this station. Refund lines are excluded — a refund is never cooked. The two
result sets are concatenated into one queue. If the queue is empty the algorithm stops here.

**Step 3 — Load the priority overrides.**
The set of orders pinned by the cook at this station is loaded once and turned into a lookup set, so
that marking a candidate as pinned costs constant time.

**Step 4 — Estimate the cook time `p` of every distinct menu item.**
For each item the estimator takes the observed durations `ReadyAt − StartCookAt` of dishes finished
inside the history window, discards non-positive values and values above an outlier cap, and takes
the **median** — the median is used instead of the mean because a single forgotten dish would drag
the mean far off. If the item has fewer observations than the minimum-sample threshold, the
estimator falls back to the manually configured `Item.PrepMinutes`, and if that is missing, to a
global default. The value is finally floored at one minute so that it can never be zero in a
division. The whole sample map is computed once and cached with a time-to-live, because the KDS
polls every few seconds and recomputing medians per request would be wasteful.

> **[INSERT FIGURE — histogram of the observed cook times of one menu item, with the median and the
> outlier cap marked, to illustrate why the median is used instead of the mean.]**

**Step 5 — Compute the priority index of every dish.**
Let `p̄` be the average of `p` over the queue (floored at 1). For each dish `j`:

```
dueIn_j   = (SentAt_j + PrepMinutes_j) − t
slack_j   = dueIn_j − p_j
urgency_j = exp( − max(slack_j, 0) / (K · p̄) )
I_j(t)    = (w_j / p_j) · urgency_j
```

> **[INSERT FIGURE — the formula above, typeset as an equation image for print quality.]**

The two terms have a clear reading:

- `w_j / p_j` is the **value-per-minute** of cooking this dish. A short dish returns a finished
  plate sooner, so it earns a higher index.
- `urgency_j` is the **deadline pressure**. While a dish still has spare time the exponential
  discounts its index; as the slack approaches zero the term rises towards 1; once the slack is
  negative it is clamped at 1, so a dish that is already doomed to be late stops escalating and no
  longer blocks dishes that can still be saved. `K` controls how far ahead the pressure starts to
  build: a small `K` means the algorithm only reacts near the deadline, a large `K` makes it
  deadline-driven much earlier.

In this version `w_j = 1` for every dish, because rush and pin are applied as hard ordering
overrides in Step 6 rather than as numeric weights — a cashier who rushes a dish expects it at the
top of the list, not merely higher in it.

> **[INSERT FIGURE — the urgency curve `exp(−slack / (K·p̄))` plotted against slack for two or three
> values of `K`, showing the flat region far from the deadline and the rise near it.]**

**Step 6 — Order the queue and cut it to the Top-N.**
The candidates are ordered by, in this precedence:

1. rushed dishes first,
2. then pinned dishes,
3. then the index `I_j(t)`, descending,
4. then `SentAt`, ascending — so that two dishes with an identical index fall back to FIFO, which
   keeps the result deterministic and defensible to the staff.

The first `N` entries are returned.

**Step 7 — Attach explanations and return.**
Each suggestion is numbered from 1 and receives display badges derived from its own numbers:
`RUSHED` and `PINNED` from the override flags, `LATE` when the dish is already past its deadline,
`NEAR_DUE` when its slack is below the near-due threshold, and `QUICK` when its estimated cook time
is below the quick threshold. These badges are display-only and never influence the ranking; their
purpose is to let the cook see *why* a dish is being suggested, which is what makes the strip
trustworthy in daily use.

> **[INSERT FIGURE — screenshot of the "Cook next" strip on the KDS, with the badges visible.]**

### 4.4.1.8 Worked Example

At the hot station, at `t = 12:30`, five dishes are waiting. No dish is rushed or pinned, so the
comparison isolates the core of the rule. `K = 1`, and `p̄ = (15 + 8 + 3 + 6 + 2) / 5 = 6.8`.

| Dish | Sent (`r`) | Cook `p` | Budget | Due `d` | `dueIn` | `slack` | `1/p` | `urgency` | **Index** |
|---|---|---|---|---|---|---|---|---|---|
| M1 Hotpot | 12:20 | 15 | 30 | 12:50 | 20 | 5 | 0.067 | 0.479 | 0.032 |
| M2 Pho | 12:22 | 8 | 12 | 12:34 | 4 | −4 | 0.125 | 1.000 | 0.125 |
| M3 Spring rolls | 12:24 | 3 | 10 | 12:34 | 4 | 1 | 0.333 | 0.863 | **0.288** |
| M4 Fried rice | 12:26 | 6 | 15 | 12:41 | 11 | 5 | 0.167 | 0.479 | 0.080 |
| M5 Sour soup | 12:28 | 2 | 8 | 12:36 | 6 | 4 | 0.500 | 0.555 | 0.278 |

The resulting cook order is **M3 → M5 → M2 → M4 → M1**. Simulating the three policies on the same
queue gives:

| Policy | Cook order | Total tardiness | On time | Worst lateness |
|---|---|---|---|---|
| FIFO (previous behaviour) | M1 M2 M3 M4 M5 | 90 min | 1 / 5 | 28 min |
| EDD | M2 M3 M5 M4 M1 | 40 min | 0 / 5 | 14 min |
| **ATC** | M3 M5 M2 M4 M1 | **31 min** | **2 / 5** | 14 min |

The behaviour is easy to read: ATC clears the two quick dishes that are close to their deadline
first, so they finish with no lateness at all, and it leaves the hotpot — which still has a 20-minute
budget — for last. FIFO starts with the 15-minute hotpot and pushes every later dish past its
deadline.

> **[INSERT FIGURE — a Gantt chart of the same five dishes under FIFO and under ATC, with each
> dish's deadline marked, so the difference is visible at a glance.]**

### 4.4.1.9 Special Cases

- **A menu item with no cooking history.** New items have no samples, so the median cannot be
  computed. The estimator falls back to the configured `Item.PrepMinutes` and then to a global
  default, and the result is floored at one minute — without the floor a zero would make the
  `1 / p` term divide by zero.
- **A dish that is already late.** The slack is negative and the urgency term is clamped at 1, so
  the dish reaches the maximum urgency but does not grow beyond it. This is deliberate: a dish that
  is already twenty minutes late must not permanently outrank a dish that can still be delivered
  on time.
- **Rushed and pinned dishes.** These are absolute overrides applied before the index, so an urgent
  request from the floor always appears at the top of the strip regardless of its computed score.
- **Set-menu components.** A component has no send time of its own, so it inherits `SentAt` and the
  rush flag from its parent line, while its own preparation budget and late flag are used. Its
  quantity is multiplied by the parent quantity, so two identical sets correctly appear as twice
  the work.
- **An empty queue or a disabled feature.** The endpoint returns an empty list rather than an error;
  the strip simply does not appear and the FIFO board is unaffected.
- **Ties.** Dishes with an identical index fall back to send order, which keeps the output stable
  between two consecutive polls and prevents the strip from reshuffling itself in front of the cook.

### 4.4.1.10 Configuration Parameters

Every tunable value is stored in the configuration table and can be changed without redeploying.

| Configuration code | Default | Effect |
|---|---|---|
| `kitchen.atc.enabled` | true | Master switch; when off, the strip disappears and the KDS reverts to plain FIFO |
| `kitchen.atc.k` | 2.0 | Look-ahead `K`; larger values make the algorithm deadline-driven earlier |
| `kitchen.atc.top_n` | 5 | Number of suggestions displayed |
| `kitchen.atc.estimator.min_samples` | 5 | Minimum observations before the historical median replaces the configured prep time |
| `kitchen.atc.estimator.window_days` | 30 | Length of the history window, clamped to 1–90 days |
| `kitchen.atc.estimator.outlier_cap_minutes` | 240 | Observations above this are discarded as noise |
| `kitchen.atc.estimator.refresh_minutes` | 10 | Cache lifetime of the sample map |
| `kitchen.late_threshold_minutes` | 15 | Default preparation budget when an item has none |
| `kitchen.atc.near_due_minutes` | 5 | Slack below which the `NEAR_DUE` badge is shown |
| `kitchen.atc.quick_minutes` | 4 | Cook time below which the `QUICK` badge is shown |

### 4.4.1.11 Effectiveness Validation

Because the ranking only changes the *order* in which dishes are cooked, its effect can be measured
exactly by replaying one recorded shift under different policies: the same dishes arrive at the same
times and take the same time to cook, so any difference in the result is attributable to the
ordering rule alone. The replay drives its ATC decisions through the same scoring component that the
running system uses, so the measurement reflects production behaviour rather than a re-implementation
of it.

A representative single-station lunch rush of twelve dishes was replayed under four policies:

| Policy | Total tardiness | On time | Worst lateness |
|---|---|---|---|
| FIFO (previous behaviour) | 120.0 min | 1 / 12 | 17.0 min |
| SPT | 74.0 min | 7 / 12 | 40.0 min |
| EDD | 102.0 min | 1 / 12 | 15.0 min |
| **ATC (selected)** | **71.0 min** | 6 / 12 | 40.0 min |

ATC reduced total tardiness by about 41 % against the FIFO baseline and finished ahead of both of
the single-objective rules it was built from. The comparison also shows the trade-off honestly:
EDD achieves the smallest worst-case lateness because it protects the single most endangered dish,
while ATC and SPT accept one long delay in exchange for a much smaller total. That is the intended
behaviour for a restaurant, where the number of guests served on time matters more than the fate of
the one dish that was already unsaveable.

> **[INSERT FIGURE — bar chart of total tardiness and on-time count for the four policies.]**

### 4.4.1.12 Improvement

- **Batching layer.** Once ATC has selected the next dish, other waiting dishes of the same menu
  item could be pulled along into the same batch. This is the largest remaining efficiency gain, but
  it changes the effective cook time and therefore needs its own measurement model rather than being
  treated as free.
- **Weighted priorities.** `w` is currently 1 for every dish. Guest count, ticket value, or the age
  of a reservation could be turned into real weights once there is evidence about which of them
  staff actually consider urgent.
- **Context-aware cook-time estimates.** `p` is currently a median per menu item. Splitting the
  history by station and by time of day would capture the fact that the same dish is slower during
  a rush.
- **Automatic tuning of `K`.** `K` is set by hand. Replaying recorded shifts across a range of `K`
  values would let the system propose the value that minimises tardiness for a specific restaurant.
- **Multi-station coursing.** Dishes of one table that are cooked at different stations could be
  synchronised so that they become ready together, which is a different objective from tardiness
  and would require the stations to coordinate rather than each optimising its own queue.
