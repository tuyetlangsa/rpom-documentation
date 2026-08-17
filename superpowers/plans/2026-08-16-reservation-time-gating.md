# Reservation Time Gating Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Stop the reservation panel from offering dates, shifts and time slots that `CreateReservation` will reject.

**Architecture:** A new cashier-scoped endpoint publishes `min_advance_minutes`, `time_slot_gap_minutes` and the server clock. A pure TypeScript module turns those into per-shift and per-slot block reasons. `ReservationPage` computes two reason maps and passes them to the presentational panel, recomputing every 30s from a server-anchored clock. No new rule is enforced on the server — `CreateReservation.cs:77-78` stays the single enforcement point.

**Tech Stack:** .NET 10 + MediatR + FluentValidation (backend), React 19 + Vite 8 + TypeScript (Operations FE). Frontend unit tests are plain `tsx` scripts with a local `assert`, matching `src/pages/KitchenPage/cookSuggestion.test.ts`.

**Spec:** `docs/superpowers/specs/2026-08-16-reservation-time-gating-design.md`

---

## File Structure

| File | Responsibility |
|---|---|
| `Rpom-backend/src/Rpom.Application/Reservation/GetReservationSettings/GetReservationSettings.cs` | Read two config rows + the clock, return them |
| `Rpom-backend/src/Rpom.Api/Endpoints/Cashier/Reservations/GetReservationSettingsEndpoint.cs` | Expose it at `GET api/cashier/reservation-settings` |
| `Operations-Management-System-FE/src/pages/ReservationPage/reservationAvailability.ts` | Every gating rule, pure, no React |
| `Operations-Management-System-FE/src/pages/ReservationPage/reservationAvailability.test.ts` | Its tests |
| `Operations-Management-System-FE/src/services/reservationService.ts` | Add the settings call |
| `Operations-Management-System-FE/src/pages/ReservationPage/ReservationPage.tsx` | Fetch settings, hold the clock offset, tick, build the reason maps, fix the defaults |
| `Operations-Management-System-FE/src/pages/ReservationPage/components/ReservationSchedulerPanel.tsx` | Render disabled states, reasons, empty state |
| `Operations-Management-System-FE/package.json` | Test script |

Two repos are touched. All backend paths are relative to `Rpom-backend/`, all frontend paths to `Operations-Management-System-FE/`.

---

### Task 1: Pure module — time helpers and shift maths

**Files:**
- Create: `src/pages/ReservationPage/reservationAvailability.ts`
- Create: `src/pages/ReservationPage/reservationAvailability.test.ts`
- Modify: `package.json`

- [ ] **Step 1: Write the failing test**

Create `src/pages/ReservationPage/reservationAvailability.test.ts`:

```ts
import {
  isDateBookable,
  lastSlotOfShift,
  toMinutes,
  todayIso,
} from './reservationAvailability'

function assert(condition: boolean, message: string): void {
  if (!condition) throw new Error(message)
}

// 16 Aug 2026 is a Sunday. Local time throughout — the panel builds local Dates.
const NOW = new Date(2026, 7, 16, 13, 0, 0, 0)

// toMinutes accepts both "HH:mm" and the "HH:mm:ss" the API returns
assert(toMinutes('14:30') === 870, 'HH:mm')
assert(toMinutes('14:30:00') === 870, 'HH:mm:ss')
assert(toMinutes('00:00') === 0, 'midnight')

// todayIso formats the local date, not UTC
assert(todayIso(NOW) === '2026-08-16', 'todayIso')

// isDateBookable: today and later only
assert(isDateBookable('2026-08-15', NOW) === false, 'yesterday is not bookable')
assert(isDateBookable('2026-08-16', NOW) === true, 'today is bookable')
assert(isDateBookable('2026-08-17', NOW) === true, 'tomorrow is bookable')

// lastSlotOfShift: the largest begin + k*gap still strictly below end
assert(
  lastSlotOfShift({ beginTime: '06:00:00', endTime: '14:00:00' }, 30) === '13:30',
  'even division stops one gap short of end',
)
assert(
  lastSlotOfShift({ beginTime: '06:00:00', endTime: '14:00:00' }, 45) === '13:30',
  'uneven division',
)
assert(
  lastSlotOfShift({ beginTime: '14:00:00', endTime: '22:00:00' }, 30) === '21:30',
  'afternoon shift',
)
assert(
  lastSlotOfShift({ beginTime: '06:00:00', endTime: '14:00:00' }, 600) === '06:00',
  'gap wider than the shift leaves only the opening slot',
)
// Overnight shifts are out of scope; the function must still not throw.
assert(
  lastSlotOfShift({ beginTime: '22:00:00', endTime: '06:00:00' }, 30) === '22:00',
  'end <= begin degrades to the opening slot',
)

console.log('reservationAvailability.test.ts: all assertions passed')
```

- [ ] **Step 2: Run test to verify it fails**

Run: `npm run test:reservation-availability`

This fails first because the script does not exist yet. Add it to `package.json` under `"scripts"`, after the existing `test:kitchen-item-action` line:

```json
    "test:reservation-availability": "npx tsx src/pages/ReservationPage/reservationAvailability.test.ts"
```

Run it again.
Expected: FAIL — `Cannot find module './reservationAvailability'`.

- [ ] **Step 3: Write minimal implementation**

Create `src/pages/ReservationPage/reservationAvailability.ts`:

```ts
/**
 * Reservation gating rules — pure, no React, no network.
 *
 * Overnight shifts are deliberately NOT handled. Every slot is resolved on the selected
 * calendar date, so the after-midnight slots of a 22:00–06:00 shift read as past. The
 * restaurant does not operate Ca Đêm; if that changes, this module and
 * `buildTargetTimeIso` in reservationService.ts both need the next-day rollover.
 */

/** The subset of lookupService.ShiftItem the rules need. Times are "HH:mm" or "HH:mm:ss". */
export type ShiftLike = { beginTime: string; endTime: string }

/** Minutes since midnight. Accepts "HH:mm" and "HH:mm:ss". */
export function toMinutes(time: string): number {
  const [h, m] = time.split(':').map(Number)
  return h * 60 + m
}

function formatMinutes(total: number): string {
  const h = Math.floor(total / 60)
  const m = total % 60
  return `${String(h).padStart(2, '0')}:${String(m).padStart(2, '0')}`
}

/** Local calendar date of `now` as YYYY-MM-DD. */
export function todayIso(now: Date): string {
  const pad = (n: number) => String(n).padStart(2, '0')
  return `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())}`
}

/** ISO date strings sort lexicographically, so a string compare is the whole rule. */
export function isDateBookable(dateIso: string, now: Date): boolean {
  return dateIso >= todayIso(now)
}

/**
 * The last slot the backend generates for this shift: slots run begin, begin+gap, … and stop
 * strictly before end, so an 06:00–14:00 shift at a 30-minute gap ends at 13:30, not 14:00.
 */
export function lastSlotOfShift(shift: ShiftLike, gapMinutes: number): string {
  const begin = toMinutes(shift.beginTime)
  const end = toMinutes(shift.endTime)
  const total = end - begin
  if (total <= 0 || gapMinutes <= 0) return formatMinutes(begin)
  return formatMinutes(begin + (Math.ceil(total / gapMinutes) - 1) * gapMinutes)
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `npm run test:reservation-availability`
Expected: PASS — `reservationAvailability.test.ts: all assertions passed`

- [ ] **Step 5: Commit**

```bash
git add src/pages/ReservationPage/reservationAvailability.ts \
        src/pages/ReservationPage/reservationAvailability.test.ts \
        package.json
git commit -m "feat(reservation): add pure time helpers for slot gating"
```

---

### Task 2: Pure module — block reasons

**Files:**
- Modify: `src/pages/ReservationPage/reservationAvailability.ts`
- Modify: `src/pages/ReservationPage/reservationAvailability.test.ts`

- [ ] **Step 1: Write the failing test**

Append to `src/pages/ReservationPage/reservationAvailability.test.ts`, **above** the final `console.log` line, and add the three new names to the existing import block at the top:

```ts
// --- block reasons -----------------------------------------------------------

const MORN = { beginTime: '06:00:00', endTime: '14:00:00' }
const AFTER = { beginTime: '14:00:00', endTime: '22:00:00' }

// formatAdvance prints the configured number, never a hardcoded one
assert(formatAdvance(120) === '2 giờ', '120 -> 2 giờ')
assert(formatAdvance(60) === '1 giờ', '60 -> 1 giờ')
assert(formatAdvance(90) === '90 phút', '90 -> 90 phút')

// At 13:00 with a 2-hour advance, the earliest bookable instant is 15:00.
assert(slotBlockReason('2026-08-16', '14:30', NOW, 120) !== null, '14:30 is too soon')
assert(slotBlockReason('2026-08-16', '15:00', NOW, 120) === null, '15:00 is exactly the boundary')
assert(slotBlockReason('2026-08-16', '15:30', NOW, 120) === null, '15:30 is fine')
assert(
  slotBlockReason('2026-08-16', '14:30', NOW, 120) === 'Cần đặt trước 2 giờ',
  'the slot reason names the configured advance',
)

// Tomorrow every slot clears the window
assert(slotBlockReason('2026-08-17', '06:00', NOW, 120) === null, 'tomorrow 06:00 is fine')

// minAdvance = 0 turns the rule off, mirroring CreateReservation
assert(slotBlockReason('2026-08-16', '13:00', NOW, 0) === null, 'advance 0 disables the rule')

// MORN's last slot is 13:30, already inside the window, so the shift is blocked
assert(
  shiftBlockReason('2026-08-16', MORN, 30, NOW, 120) === 'Cần đặt trước 2 giờ',
  'a shift whose last slot lapsed is blocked, not hidden',
)
// AFTER's last slot is 21:30, comfortably clear
assert(shiftBlockReason('2026-08-16', AFTER, 30, NOW, 120) === null, 'afternoon shift is open')

// A shift that already ended says so, rather than blaming the advance window
const LATE = new Date(2026, 7, 16, 23, 0, 0, 0)
assert(
  shiftBlockReason('2026-08-16', MORN, 30, LATE, 120) === 'Ca đã kết thúc',
  'an ended shift reports that it ended',
)

// Tomorrow, both shifts are open again
assert(shiftBlockReason('2026-08-17', MORN, 30, NOW, 120) === null, 'tomorrow reopens MORN')
assert(shiftBlockReason('2026-08-17', AFTER, 30, NOW, 120) === null, 'tomorrow reopens AFTER')
```

Update the import at the top of the file to:

```ts
import {
  formatAdvance,
  isDateBookable,
  lastSlotOfShift,
  shiftBlockReason,
  slotBlockReason,
  toMinutes,
  todayIso,
} from './reservationAvailability'
```

- [ ] **Step 2: Run test to verify it fails**

Run: `npm run test:reservation-availability`
Expected: FAIL — `formatAdvance is not a function` (or a tsx type error naming the missing exports).

- [ ] **Step 3: Write minimal implementation**

Append to `src/pages/ReservationPage/reservationAvailability.ts`:

```ts
/** The real instant a slot represents. Same-day only — see the module header. */
export function slotInstant(dateIso: string, hhmm: string): Date {
  const [year, month, day] = dateIso.split('-').map(Number)
  const [hour, minute] = hhmm.split(':').map(Number)
  return new Date(year, month - 1, day, hour, minute, 0, 0)
}

/** "2 giờ" for whole hours, "90 phút" otherwise — the message must match the config. */
export function formatAdvance(minutes: number): string {
  return minutes % 60 === 0 ? `${minutes / 60} giờ` : `${minutes} phút`
}

/** Why this slot cannot be booked, or null when it can. */
export function slotBlockReason(
  dateIso: string,
  hhmm: string,
  now: Date,
  minAdvanceMinutes: number,
): string | null {
  // CreateReservation skips the check entirely at 0; the UI must agree.
  if (minAdvanceMinutes <= 0) return null
  const earliest = new Date(now.getTime() + minAdvanceMinutes * 60_000)
  return slotInstant(dateIso, hhmm) < earliest
    ? `Cần đặt trước ${formatAdvance(minAdvanceMinutes)}`
    : null
}

/**
 * Why this shift cannot be booked, or null when it can. A shift is bookable when its LAST slot
 * is — comparing against endTime instead would leave a shift enabled with nothing selectable
 * inside it.
 */
export function shiftBlockReason(
  dateIso: string,
  shift: ShiftLike,
  gapMinutes: number,
  now: Date,
  minAdvanceMinutes: number,
): string | null {
  // Checked first so a long-past shift reports the plain truth instead of the advance window.
  if (slotInstant(dateIso, shift.endTime) <= now) return 'Ca đã kết thúc'
  return slotBlockReason(dateIso, lastSlotOfShift(shift, gapMinutes), now, minAdvanceMinutes)
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `npm run test:reservation-availability`
Expected: PASS — `reservationAvailability.test.ts: all assertions passed`

- [ ] **Step 5: Commit**

```bash
git add src/pages/ReservationPage/reservationAvailability.ts \
        src/pages/ReservationPage/reservationAvailability.test.ts
git commit -m "feat(reservation): derive block reasons for shifts and slots"
```

---

### Task 3: Backend — reservation settings endpoint

**Files:**
- Create: `src/Rpom.Application/Reservation/GetReservationSettings/GetReservationSettings.cs`
- Create: `src/Rpom.Api/Endpoints/Cashier/Reservations/GetReservationSettingsEndpoint.cs`

No unit test: the handler reads two config values and the clock, so a test would restate it. The rule it publishes is already covered by `tests/Rpom.Application.Tests/Reservation/CreateReservationTests.cs:187` (`TargetWithinMinAdvance_Fails`, asserting `Reservation.TooSoon`). Verification is the live call in Step 4.

- [ ] **Step 1: Write the use case**

Create `src/Rpom.Application/Reservation/GetReservationSettings/GetReservationSettings.cs`:

```csharp
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Configuration;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Application.Configuration;
using Rpom.Domain.Common;

namespace Rpom.Application.Reservation.GetReservationSettings;

/// <summary>
///     The booking rules the reservation screen needs to stop offering slots CreateReservation
///     will reject. Publishes the numbers only — CreateReservation remains the single place the
///     minimum advance is enforced.
///
///     Deliberately not GET /api/configs: that needs config:view (Manager/Owner) and returns every
///     row, including azure_openai.api_key and email.smtp_password.
/// </summary>
public static class GetReservationSettings
{
    public sealed record Query : IQuery<Response>;

    /// <param name="ServerNow">
    ///     UTC. A POS terminal with a drifting clock would otherwise gate against the wrong time —
    ///     the client subtracts its own clock from this once and applies the offset thereafter.
    /// </param>
    public sealed record Response(int MinAdvanceMinutes, int TimeSlotGapMinutes, DateTime ServerNow);

    internal sealed class Handler(IConfigValueService config, IDateTimeProvider clock)
        : IQueryHandler<Query, Response>
    {
        public async Task<Result<Response>> Handle(Query request, CancellationToken ct)
        {
            // Fallbacks mirror CreateReservation.cs and GetShiftReservationSlots.cs exactly; a
            // different default here would make the UI disagree with the server.
            int minAdvance = await config.GetIntAsync(ConfigCodes.ReservationMinAdvanceMinutes, 120, ct);
            int gap = await config.GetIntAsync(ConfigCodes.ReservationTimeSlotGapMinutes, 30, ct);

            return Result.Success(new Response(minAdvance, gap, clock.UtcNow));
        }
    }
}
```

- [ ] **Step 2: Write the endpoint**

Create `src/Rpom.Api/Endpoints/Cashier/Reservations/GetReservationSettingsEndpoint.cs`:

```csharp
using MediatR;
using Rpom.Api.Results;
using Rpom.Application.Access;
using Rpom.Application.Reservation.GetReservationSettings;
using Rpom.Domain.Common;

namespace Rpom.Api.Endpoints.Cashier.Reservations;

internal sealed class GetReservationSettingsEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapGet("api/cashier/reservation-settings",
                async (ISender sender, CancellationToken ct) =>
                {
                    Result<GetReservationSettings.Response> result =
                        await sender.Send(new GetReservationSettings.Query(), ct);
                    return result.MatchOk();
                })
            // Cashier already carries reservation:view, so no account needs a new grant.
            .RequireAuthorization(Permissions.ReservationView)
            .WithTags("Reservations")
            .WithName("GetReservationSettings")
            .Produces<ApiResult<GetReservationSettings.Response>>(StatusCodes.Status200OK)
            .WithSummary("Booking rules the reservation screen needs. Scoped so cashiers never read the full config table.");
    }
}
```

- [ ] **Step 3: Build**

Run: `dotnet build`
Expected: `0 Error(s)`.

- [ ] **Step 4: Verify live**

```bash
docker compose up -d --build api && sleep 35
API=http://localhost:5080
T=$(curl -s -X POST $API/api/auth/login -H 'Content-Type: application/json' \
  -d '{"username":"cashier02","password":"123"}' \
  | python3 -c "import sys,json;print(json.load(sys.stdin)['data']['accessToken'])")
curl -s "$API/api/cashier/reservation-settings" -H "Authorization: Bearer $T"
```

Expected: `{"isSuccess":true,"data":{"minAdvanceMinutes":120,"timeSlotGapMinutes":30,"serverNow":"..."}}`

Then confirm the permission actually gates it:

```bash
T2=$(curl -s -X POST $API/api/auth/login -H 'Content-Type: application/json' \
  -d '{"username":"kitchen01","password":"123"}' \
  | python3 -c "import sys,json;print(json.load(sys.stdin)['data']['accessToken'])")
curl -s -o /dev/null -w '%{http_code}\n' "$API/api/cashier/reservation-settings" -H "Authorization: Bearer $T2"
```

Expected: `403` — kitchen staff hold no `reservation:view`.

- [ ] **Step 5: Commit**

```bash
git add src/Rpom.Application/Reservation/GetReservationSettings/ \
        src/Rpom.Api/Endpoints/Cashier/Reservations/GetReservationSettingsEndpoint.cs
git commit -m "feat(reservation): publish booking rules to the cashier screen"
```

---

### Task 4: Frontend service call

**Files:**
- Modify: `src/services/reservationService.ts`

- [ ] **Step 1: Add the type and the call**

Append to `src/services/reservationService.ts`:

```ts
// ─── Booking rules ───────────────────────────────────────────────────────────
// GET /api/cashier/reservation-settings

export interface ReservationSettings {
  minAdvanceMinutes: number
  timeSlotGapMinutes: number
  /** Server UTC at the moment of the call, used to correct a drifting terminal clock. */
  serverNow: string
}

export function getReservationSettings(): Promise<BaseResponse<ReservationSettings>> {
  return api.get<ReservationSettings>('/api/cashier/reservation-settings')
}
```

- [ ] **Step 2: Verify it compiles**

Run: `npm run build`
Expected: `✓ built in …`, no TypeScript errors.

- [ ] **Step 3: Commit**

```bash
git add src/services/reservationService.ts
git commit -m "feat(reservation): read booking rules from the cashier endpoint"
```

---

### Task 5: Wire the rules into ReservationPage

**Files:**
- Modify: `src/pages/ReservationPage/ReservationPage.tsx`

- [ ] **Step 1: Add imports**

At the top of `ReservationPage.tsx`, alongside the existing imports, add:

```ts
import { useRef } from 'react'
import {
  isDateBookable,
  shiftBlockReason,
  slotBlockReason,
  toMinutes as toMinutesOf,
} from './reservationAvailability'
import type { ReservationSettings } from '@/services/reservationService'
```

`useRef` joins the existing `react` import if one is already present rather than duplicating the line. `toMinutes` is aliased because the file already declares a local `toMinutes` at `:413`; that local one is now redundant and is removed in Step 5.

- [ ] **Step 2: Add state for the settings and the clock**

Immediately after the `const [slotsLoading, setSlotsLoading] = useState(false)` line (`:53`), insert:

```ts
  // Booking rules + a clock anchored to the server. The terminal's own clock may drift, and
  // gating against a drifted clock offers slots the server rejects.
  const [settings, setSettings] = useState<Pick<ReservationSettings, 'minAdvanceMinutes' | 'timeSlotGapMinutes'>>({
    minAdvanceMinutes: 120,
    timeSlotGapMinutes: 30,
  })
  const clockOffsetRef = useRef(0)
  const [nowTick, setNowTick] = useState(0)

  // Re-derived every tick so lapsed shifts and slots grey out while the page stays open.
  const now = useMemo(
    () => new Date(Date.now() + clockOffsetRef.current),
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [nowTick],
  )
```

- [ ] **Step 3: Fetch the settings and start the tick**

Insert this effect directly above the existing bootstrap effect (the one at `:145` that begins `if (homeCounterId == null || !canViewReservation || !canViewFloorPlan) return`):

```ts
  // Fetched once: these change only when the owner edits configuration, and a stale gap for the
  // length of one session is harmless. A failure keeps the backend defaults rather than blocking
  // the screen — CreateReservation is still the real gate.
  useEffect(() => {
    void (async () => {
      const res = await reservationService.getReservationSettings()
      if (!res.isSuccess || !res.data) {
        notify.apiError(res)
        return
      }
      setSettings({
        minAdvanceMinutes: res.data.minAdvanceMinutes,
        timeSlotGapMinutes: res.data.timeSlotGapMinutes,
      })
      clockOffsetRef.current = new Date(res.data.serverNow).getTime() - Date.now()
      setNowTick((n) => n + 1)
    })()
  }, [])

  useEffect(() => {
    const id = setInterval(() => setNowTick((n) => n + 1), 30_000)
    return () => clearInterval(id)
  }, [])
```

- [ ] **Step 4: Build the two reason maps**

Insert directly above the `return (` of the component's JSX (just before the markup that renders `ReservationSchedulerPanel`):

```ts
  const disabledShifts = useMemo(() => {
    const map = new Map<number, string>()
    for (const shift of shifts) {
      const reason = shiftBlockReason(
        date, shift, settings.timeSlotGapMinutes, now, settings.minAdvanceMinutes,
      )
      if (reason) map.set(shift.id, reason)
    }
    return map
  }, [shifts, date, settings, now])

  const disabledSlots = useMemo(() => {
    const map = new Map<string, string>()
    for (const slot of slots) {
      const reason = slotBlockReason(date, slot, now, settings.minAdvanceMinutes)
      if (reason) map.set(slot, reason)
    }
    return map
  }, [slots, date, settings, now])

  const activeTime = session?.time ?? form.time
  // The selection is never moved out from under the cashier; it is flagged instead.
  const selectedSlotBlocked = activeTime ? disabledSlots.get(activeTime) ?? null : null
```

- [ ] **Step 5: Fix the defaults and the date guard**

Replace `pickDefaultShift` (`:396-404`), `pickDefaultSlot` (`:406-411`) and the now-unused local `toMinutes` (`:413-416`) with:

```ts
/** The shift covering now when it is still bookable, otherwise the next bookable one. */
function pickDefaultShift(
  shifts: ShiftItem[],
  dateIso: string,
  gapMinutes: number,
  now: Date,
  minAdvance: number,
): ShiftItem | null {
  const bookable = shifts.filter(
    (s) => shiftBlockReason(dateIso, s, gapMinutes, now, minAdvance) === null,
  )
  if (bookable.length === 0) return null
  const nowMinutes = now.getHours() * 60 + now.getMinutes()
  const current = bookable.find((s) => {
    const begin = toMinutesOf(s.beginTime)
    const end = toMinutesOf(s.endTime)
    return nowMinutes >= begin && nowMinutes < end
  })
  return current ?? bookable[0]
}

/** The first slot that is actually bookable; empty string when the shift has none left. */
function pickDefaultSlot(
  slots: string[],
  dateIso: string,
  now: Date,
  minAdvance: number,
): string {
  return slots.find((s) => slotBlockReason(dateIso, s, now, minAdvance) === null) ?? ''
}
```

Update `loadSlots` (`:123-140`) so an empty result leaves the previous selection alone:

```ts
      const list = res.data.slots
      setSlots(list)
      if (list.length === 0) return
      const time = pickDefaultSlot(list, forDate, now, settings.minAdvanceMinutes)
      if (!time) return // nothing bookable left — the panel shows its empty state
      await applyTime(forDate, time, showSpinner)
```

and add `now` and `settings` to that `useCallback`'s dependency array.

Update the bootstrap effect's shift pick (`:158-160`):

```ts
      const shift = pickDefaultShift(
        res.data, todayIso(), settings.timeSlotGapMinutes, now, settings.minAdvanceMinutes,
      )
      if (shift === null) return
      setSelectedShiftId(shift.id)
      await loadSlots(shift.id, todayIso(), true)
```

Guard `handleDateChange` (`:195`) — typing into a date input bypasses `min` in some browsers:

```ts
  function handleDateChange(nextDate: string) {
    if (!isDateBookable(nextDate, now)) return
    setDate(nextDate)
    if (slots.length === 0) {
      setForm((prev) => ({ ...prev, date: nextDate }))
      return
    }
    const time = slots.includes(form.time) ? form.time : pickDefaultSlot(slots, nextDate, now, settings.minAdvanceMinutes)
    void applyTime(nextDate, time, false)
  }
```

- [ ] **Step 6: Pass the new props down**

In the JSX, extend the `ReservationSchedulerPanel` call (`:327`) and the `CreateReservationForm` call that follows it:

```tsx
        <ReservationSchedulerPanel
          date={date}
          minDate={todayIso()}
          onDateChange={handleDateChange}
          shifts={shifts}
          shiftsLoading={shiftsLoading}
          selectedShiftId={selectedShiftId}
          onSelectShift={handleSelectShift}
          disabledShifts={disabledShifts}
          slots={slots}
          slotsLoading={slotsLoading}
          selectedTime={activeTime}
          onSelectSlot={(time) => void handleSelectSlot(time)}
          disabledSlots={disabledSlots}
          selectedSlotBlocked={selectedSlotBlocked}
        />
```

and on `CreateReservationForm`, change `canCreate={canCreateReservation}` to:

```tsx
          canCreate={canCreateReservation && selectedSlotBlocked === null}
```

- [ ] **Step 7: Build**

Run: `npm run build`
Expected: `✓ built in …`, no TypeScript errors. The panel still ignores the new props at this point — that is Task 6.

- [ ] **Step 8: Commit**

```bash
git add src/pages/ReservationPage/ReservationPage.tsx
git commit -m "feat(reservation): gate the scheduler on the server clock"
```

---

### Task 6: Render the disabled states

**Files:**
- Modify: `src/pages/ReservationPage/components/ReservationSchedulerPanel.tsx`

- [ ] **Step 1: Extend the props**

In the component signature, add the five new props:

```ts
export function ReservationSchedulerPanel({
  date,
  minDate,
  onDateChange,
  shifts,
  shiftsLoading,
  selectedShiftId,
  onSelectShift,
  disabledShifts,
  slots,
  slotsLoading,
  selectedTime,
  onSelectSlot,
  disabledSlots,
  selectedSlotBlocked,
}: {
  date: string
  minDate: string
  onDateChange: (date: string) => void
  shifts: ShiftItem[]
  shiftsLoading: boolean
  selectedShiftId: number | null
  onSelectShift: (shiftId: number) => void
  disabledShifts: Map<number, string>
  slots: string[]
  slotsLoading: boolean
  selectedTime: string
  onSelectSlot: (time: string) => void
  disabledSlots: Map<string, string>
  selectedSlotBlocked: string | null
}) {
```

- [ ] **Step 2: Stop the date input going backwards**

On the `<input type="date">`, add `min={minDate}`.

- [ ] **Step 3: Grey out lapsed shifts**

Replace the shift `<button>` (the block starting `key={shift.id}`) with:

```tsx
                const blocked = disabledShifts.get(shift.id) ?? null
                return (
                  <button
                    key={shift.id}
                    type="button"
                    disabled={blocked !== null}
                    title={blocked ?? undefined}
                    onClick={() => onSelectShift(shift.id)}
                    className={`flex w-full items-center justify-between rounded-xl border px-3 py-2 text-left transition-colors ${
                      blocked !== null
                        ? 'cursor-not-allowed border-[#e3e3ea] bg-[#f5f5f7] text-[#a0a0ab]'
                        : active
                          ? 'border-[#142588] bg-[#142588]/5'
                          : 'border-[#c6c5d4] bg-white hover:border-[#142588]/40'
                    }`}
                  >
                    <span className="min-w-0 flex-1">
                      <span className={`block truncate text-sm font-semibold ${blocked !== null ? 'text-[#a0a0ab]' : 'text-[#071e27]'}`}>
                        {shift.name}
                      </span>
                      {blocked !== null && (
                        <span className="block truncate text-[11px] font-medium text-[#a0a0ab]">{blocked}</span>
                      )}
                    </span>
                    <span className={`ml-2 shrink-0 text-xs font-semibold ${blocked !== null ? 'text-[#a0a0ab]' : 'text-[#142588]'}`}>
                      {hhmm(shift.beginTime)}–{hhmm(shift.endTime)}
                    </span>
                  </button>
                )
```

- [ ] **Step 4: Grey out lapsed slots and add the empty state**

Replace the slot `<button>` (the block starting `key={slot}`) with:

```tsx
                const blocked = disabledSlots.get(slot) ?? null
                return (
                  <button
                    key={slot}
                    type="button"
                    disabled={blocked !== null}
                    title={blocked ?? undefined}
                    onClick={() => onSelectSlot(slot)}
                    className={`rounded-lg border py-1.5 text-sm font-semibold tabular-nums transition-colors ${
                      blocked !== null
                        ? 'cursor-not-allowed border-[#e3e3ea] bg-[#f5f5f7] text-[#a0a0ab]'
                        : active
                          ? 'border-[#142588] bg-[#142588] text-white'
                          : 'border-[#c6c5d4] text-[#454652] hover:border-[#142588]/40'
                    }`}
                  >
                    {slot}
                  </button>
                )
```

Directly below the closing `</div>` of that slot grid, add the warning and the all-blocked notice:

```tsx
              {selectedSlotBlocked !== null && (
                <p className="mt-2 rounded-lg bg-[#fdecec] px-2 py-1.5 text-[11px] font-medium text-[#b42318]">
                  Mốc {selectedTime} không còn đặt được ({selectedSlotBlocked}). Chọn mốc khác để tiếp tục.
                </p>
              )}
              {slots.length > 0 && disabledSlots.size === slots.length && (
                <p className="mt-2 text-center text-[11px] text-[#767683]">
                  Ca này không còn mốc giờ nào đặt được — chọn ca hoặc ngày khác.
                </p>
              )}
```

- [ ] **Step 5: Build**

Run: `npm run build`
Expected: `✓ built in …`, no TypeScript errors.

- [ ] **Step 6: Commit**

```bash
git add src/pages/ReservationPage/components/ReservationSchedulerPanel.tsx
git commit -m "feat(reservation): grey out shifts and slots that lapsed"
```

---

### Task 7: Verify against the running system and update the feature doc

**Files:**
- Modify: `../docs/07-features/11-reservation.md`

- [ ] **Step 1: Run every check**

```bash
cd ../Rpom-backend && docker compose up -d && sleep 35
cd ../Operations-Management-System-FE && npm run test:reservation-availability && npm run build
npm run dev
```

- [ ] **Step 2: Walk the screen**

Sign in at `http://localhost:5173` as `cashier02` / `123`, open Đặt bàn, and confirm:

| Check | Expected |
|---|---|
| Date input | Cannot be set earlier than today |
| Today, a shift that already ended | Greyed, reads `Ca đã kết thúc` |
| Today, the shift ending within 2 hours | Greyed, reads `Cần đặt trước 2 giờ` |
| Today, remaining slots | Anything before `now + 2h` greyed, the rest clickable |
| Switch to tomorrow | Every shift clickable again |
| Create one reservation for a valid slot | Succeeds — the existing flow is untouched |

- [ ] **Step 3: Update the feature doc**

Per CLAUDE.md section 21.1, add to `docs/07-features/11-reservation.md` a subsection recording that the scheduler gates date, shift and slot on `reservation.min_advance_minutes`; that `GET api/cashier/reservation-settings` publishes the rule plus `serverNow` for clock correction; that the rules live in `reservationAvailability.ts` and are re-evaluated every 30s; and that overnight shifts are explicitly unsupported.

- [ ] **Step 4: Commit the doc**

```bash
cd .. && git add docs/07-features/11-reservation.md
git commit -m "docs: record reservation scheduler time gating"
```

- [ ] **Step 5: Push both repos**

```bash
cd Rpom-backend && git push origin Long
cd ../Operations-Management-System-FE && git push origin Long
```
