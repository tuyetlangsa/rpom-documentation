# Reservation time gating — design

**Date**: 2026-08-16
**Repos**: `Rpom-backend`, `Operations-Management-System-FE`
**Screen**: Operations FE → Đặt bàn → left column (`ReservationSchedulerPanel`)

---

## Addendum — 2026-08-16, after first release

The shift picker was removed. What follows below describes the design as first built; it shipped,
then the screen showed `Ca Đêm 22:00–06:00` greyed with **"Ca đã kết thúc"** at 16:00 — for a shift
that had not yet started. That is not the documented overnight limitation; it is a false statement,
and the shift picker made it unavoidable.

**Why the picker had to go.** `Reservation` stores only `TargetTime` — there is no `ShiftId` on the
entity or the table, and `CreateReservation.Command` does not accept one. The shift was never
business data, only a route to a list of marks. Worse, asking per shift forced the client to decide
which calendar day a mark belonged to, and an overnight shift makes that undecidable without
knowing the shift: `01:00` of the Ca Đêm *starting* on the 16th is the 17th.

**What replaced it.** `GET api/cashier/reservation-slots?date=` pools marks from every active shift,
resolves each to a real instant, and returns those landing on the requested date — sorted and
de-duplicated. An overnight shift lends its tail to the following day. Shifts stay the source and
stop being the answer. The screen became date → time.

Consequences for the sections below:

| Below | Now |
|---|---|
| Shift disabled with a reason | No shifts on screen at all |
| `lastSlotOfShift`, `shiftBlockReason`, `ShiftLike` | Deleted |
| `timeSlotGapMinutes` in `reservation-settings` | Dropped — the client never steps time itself |
| "Overnight shifts are out of scope" | **No longer true.** Overnight shifts work, because the day of each mark is decided server-side |
| `buildTargetTimeIso` needs a rollover | Correct unchanged — marks arrive pre-dated, so the pre-existing 23-hour error is gone without touching the write path |

Still true below: the date rule, the slot rule (`min_advance_minutes` only), `serverNow` clock
anchoring, the 30s re-check, never moving a lapsed selection, and the fallback when settings fail.
Marks are additionally bucketed into Rạng sáng / Sáng / Chiều / Tối, since a full day is 48 marks
rather than one shift's 16.

## Problem

The reservation panel offers date, shift and time slot without ever consulting the clock. A
cashier can pick yesterday, pick a shift that ended hours ago, or pick a slot that
`CreateReservation` is certain to reject. The rule already exists on the server —
`CreateReservation.cs:77-78` fails the command when `TargetTime < now + reservation.min_advance_minutes`
(currently 120) — so the only thing missing is that the UI keeps offering what the server will refuse.

The defaults are wrong for the same reason. `pickDefaultShift` (`ReservationPage.tsx:396`) selects
whichever shift contains the current time, and `pickDefaultSlot` (`:407`) selects the first slot
`>= now`. Neither knows about the minimum advance, so the screen can open with a pre-selected value
it would itself reject.

## Decisions

| Question | Decision |
|---|---|
| A shift whose slots have all lapsed | Show it, disabled, with a reason. Never hide it. |
| Which config gates a slot | `min_advance_minutes` only. `pre_buffer` / `grace` govern which *table* is free at a time, which the table panel already handles. |
| Overnight shifts | Out of scope. The restaurant does not run `Ca Đêm`. |
| Re-evaluation over time | Every 30s, computed locally. The selected slot is never silently changed. |
| Where the config reaches the UI | A narrow cashier-scoped endpoint. |

### Overnight shifts, explicitly

`Ca Đêm` (22:00–06:00, `is_next_day = true`) is `is_active = true` in the database but is not
operated. `GetShiftReservationSlots` rolls its slots over midnight, so the list runs
`22:00 … 23:30, 00:00 … 05:30`, while `buildTargetTimeIso` (`reservationService.ts:95`) stamps every
slot on the selected calendar date. An after-midnight slot therefore resolves ~23 hours into the
past and is already unbookable today.

This design does not fix that. It treats every slot as same-day, which makes the after-midnight
slots read as past and renders them disabled — the correct outcome for a shift nobody books, reached
for the wrong reason. **If `Ca Đêm` is ever operated, this must be revisited**: the gating maths and
`buildTargetTimeIso` both need the next-day rollover, or the gate will hide tomorrow evening's slots.

## Backend

One use case, following the per-usecase CQRS layout:

```
src/Rpom.Application/Reservation/GetReservationSettings/GetReservationSettings.cs
src/Rpom.Api/Endpoints/Cashier/Reservations/GetReservationSettingsEndpoint.cs
```

```csharp
public sealed record Query : IQuery<Response>;

public sealed record Response(
    int MinAdvanceMinutes,     // reservation.min_advance_minutes, default 120
    int TimeSlotGapMinutes,    // reservation.time_slot_gap_minutes, default 30
    DateTime ServerNow);       // UTC
```

- `GET api/cashier/reservation-settings`
- `RequireAuthorization(Permissions.ReservationView)` — the Cashier template already carries it
  (`RolePermissionDefaults.cs:42`), so no permission is added and no existing account needs a grant.
- The handler reads `IConfigValueService` and `IDateTimeProvider`. It touches no business tables.
- It lives under `Reservation/`, not `Lookups/`: this is a booking rule, not a catalogue.

`/api/configs` is deliberately not reused — it requires `config:view` (Manager/Owner) and returns
every row including API keys and SMTP passwords. `GetPosSettings` (`api/cashier/pos-settings`) set
this precedent of a narrow, POS-facing projection of the config table.

`GetShiftReservationSlots` is left alone. Both endpoints read `ReservationTimeSlotGapMinutes`, which
is a shared constant rather than duplicated logic.

**No new enforcement.** `CreateReservation` remains the only place the rule is applied; this endpoint
merely publishes the number so the UI can agree with it. One rule, one enforcement point.

### Why `ServerNow`

The browser compares against the terminal's clock while the server validates against its own UTC. A
POS whose clock drifts by minutes will either offer slots the server rejects or hide slots the
server would accept. The client computes `offsetMs = ServerNow - Date.now()` once and adds it to
every subsequent reading, so the 30s tick stays local and free while remaining anchored to the
server.

## Frontend

### Pure module

```
src/pages/ReservationPage/reservationAvailability.ts
src/pages/ReservationPage/reservationAvailability.test.ts
```

```ts
/** The subset of lookupService.ShiftItem the rules need. Times are "HH:mm:ss". */
type ShiftLike = { beginTime: string; endTime: string }

export function slotInstant(dateIso: string, hhmm: string): Date
export function lastSlotOfShift(shift: ShiftLike, gapMinutes: number): string
export function isDateBookable(dateIso: string, now: Date): boolean
export function slotBlockReason(dateIso, hhmm, now, minAdvance): string | null
export function shiftBlockReason(dateIso, shift, gapMinutes, now, minAdvance): string | null
```

`isNextDay` is absent from `ShiftLike` on purpose: nothing here reads it, which is the same statement
as "overnight shifts are out of scope", made where it cannot be overlooked.

The two `…BlockReason` functions return the reason rather than a boolean, because a disabled control
has to say why. Two reasons are distinguished:

- `Ca đã kết thúc` — the shift's `endTime` is already past.
- `Cần đặt trước 2 giờ` — the shift has not ended but its last slot falls inside the advance window.

The advance reason renders the configured number, not a hardcoded one: whole hours when
`minAdvance % 60 == 0` (`Cần đặt trước 2 giờ`), otherwise minutes (`Cần đặt trước 90 phút`). A
message that says "2 giờ" while the config says 90 is worse than no message.

`lastSlotOfShift` returns the largest `begin + k × gap` that is still `< end`: for 06:00–14:00 at a
30-minute gap that is `13:30`, not `14:00`. Deriving it locally is what makes the shift-level rule
exact — comparing against `endTime` instead would leave a shift enabled at 21:45 whose last slot
(21:30) is already unbookable, which is the dead-end state this design rejects.

The module header records the overnight-shift limitation so the next reader knows it is deliberate.

### Container and panel

`ReservationSchedulerPanel` stays presentational. `ReservationPage` computes and passes down:

```ts
disabledShifts: Map<number, string>   // shiftId → reason
disabledSlots:  Map<string, string>   // "HH:mm" → reason
```

The panel renders `disabled` plus the reason. No business rule reaches the rendering layer.

### Changes in `ReservationPage.tsx`

1. `<input type="date">` gets `min={todayIso()}`, **and** `handleDateChange` guards the value —
   typing into a date field bypasses `min` in some browsers.
2. `pickDefaultShift` (`:396`) — the current shift if it is bookable, otherwise the next bookable one.
3. `pickDefaultSlot` (`:407`) — the first bookable slot; none selected when the shift has none.

Without 2 and 3 the screen opens on a value its own gate is disabling.

### Fetching the settings

`ReservationPage` fetches `reservation-settings` once, in the same mount effect that already loads
shifts (`:145`), and stores `minAdvanceMinutes`, `timeSlotGapMinutes` and `offsetMs` in state. It is
not re-fetched on date or shift changes — these values change only when the owner edits configuration,
and a stale gap for the length of one session is harmless.

### The 30s tick

`setInterval(30_000)` increments a `nowTick` state to force a re-render; every predicate recomputes
from the pure module. No network traffic.

When the **selected** slot lapses, the selection is kept, an inline warning appears under the slot
list, and the create button is disabled. Auto-advancing the time under a cashier who is mid-way
through reading a phone number back to a guest is the kind of bug nobody catches until a guest
arrives at the wrong hour.

### Untouched

`ReservationTimeGate.tsx` and `reservationTimeFrames.ts` are dead code — nothing imports them, and
they hardcode a 10:00–22:00 window unrelated to shifts. Removing them is a separate decision.

## Error handling

**`reservation-settings` fails** — do not block the screen. Fall back to the same defaults the
backend uses (`minAdvance = 120`, `gap = 30`, `offset = 0`), notify once, keep gating. `CreateReservation`
is still the real gate, so the worst case is a UI slightly too permissive or too strict; blocking the
page would also cost the cashier the reservation list.

**No bookable slot all day** — for example 23:00 with only `MORN` and `AFTER` configured, every shift
disabled. The panel shows *"Hôm nay không còn khung giờ nào đặt được — chọn ngày khác"*. Without it a
wall of grey buttons reads as a broken screen.

**Clock offset is not capped.** `ServerNow` is authoritative at any magnitude. Only a failed fetch
falls back to `offset = 0`.

**Time zone** — `slotInstant` and `buildTargetTimeIso` both build a local `Date` before conversion,
so the two agree. Unchanged.

## Testing

**Frontend** — `reservationAvailability.test.ts` follows `cookSuggestion.test.ts`: a plain tsx script
with a local `assert`, run via a new `test:reservation-availability` script. Every case passes a
fixed `now`, so results do not depend on when the suite runs.

| Case | Expected |
|---|---|
| Yesterday | `isDateBookable` false |
| Today, tomorrow | true |
| 13:00, shift 06–14, gap 30 (last slot 13:30) | blocked, advance reason |
| 13:00, shift 14–22 (last slot 21:30) | open |
| 13:00, slot 14:30 | blocked |
| 13:00, slot 15:00 — exactly the boundary | **open** (`>=`, not `>`) |
| Tomorrow, every slot | open |
| Shift ended before now | blocked, `Ca đã kết thúc` |
| `lastSlotOfShift` 06–14 gap 30 | `13:30` |
| `lastSlotOfShift` 06–14 gap 45 | `13:30` (uneven division) |

**Backend** — no test for `GetReservationSettings`: it reads two config values and returns them, so a
test would restate the handler. The rule itself belongs to `CreateReservation`; check
`tests/Rpom.Application.Tests/Reservation/CreateReservationTests.cs` for min-advance coverage during
implementation and add it if missing.

**Manual** — sign in as `cashier02`, open Đặt bàn, confirm lapsed shifts are greyed with a reason,
switch to tomorrow and confirm every shift returns, then create one valid reservation to prove the
existing flow still works.
