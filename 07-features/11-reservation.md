# Reservation

> **Source-code verified 2026-08-15.** Every claim traces to a specific file:line.

## 1. Overview

Reservation is the phone-booking module for the RPOM system. Customers call the restaurant,
and a staff member (Cashier or Order Staff) records a booking for one or more tables at a
future time.

**Key characteristics:**
- **Anonymous customer** — no customer master profile; only plain-text name and phone per
  reservation (Glossary §9).
- **Multi-table booking** — a single reservation can hold multiple tables for a large party.
  Source: `Reservation.cs` line 10-11: "Books one or more tables (all in one counter)."
- **Counter-scoped** — all tables in one reservation must belong to the same counter, matching
  Ticket's denormalised counter scope. Source: `Reservation.cs` line 23: "Denormalized owning
  counter — all booked tables share it. Mirrors Ticket.CounterId."
- **Non-blocking hold** — a reservation does not lock a table. Walk-in tickets on a reserved
  table are allowed, with a warning. Source: `Reservation.cs` line 12-13: "Hold is derived at
  read time ... No placeholder ticket."
- **No cron for no-show** — past-window non-arrival is detected lazily when reading the
  reservation list (BR-R8).

**Entry point:** The Reservation module is accessed from a dedicated button on the Cashier
main screen (floor plan). It is a separate module, not embedded in the ticket flow.
Source: design spec D1.

---

## 2. State Machine

```
                        Create (UC-R1)
                    ┌──────────────────────────────┐
                    │                              │
                    ▼                              │
              ┌─────────┐                         │
              │ BOOKED  │                         │
              └────┬────┘                         │
                   │                              │
         ┌────────┼────────┐                     │
         │        │        │                      │
         ▼        ▼        ▼                      │
    ┌────────┐ ┌────────┐ ┌────────────┐         │
    │ARRIVED │ │CANCELLED│ │NOT_ARRIVED│          │
    └────────┘ └────────┘ └────────────┘         │
                                                  │
    (All three are terminal states)               │
```

Source: `ReservationStatus.cs` lines 7-9, 12-13.

### Transitions

| From | To | Trigger | Valid when | Side effects |
|---|---|---|---|---|
| (new) | BOOKED | CreateReservation handler | TargetTime >= now + min_advance; no table overlap | Inserts Reservation + N ReservationTable rows. AuditLog CREATE. Bump FLOOR_PLAN. |
| BOOKED | ARRIVED | SeatReservation handler | now <= TargetTime + grace_period; CashDrawerSession open; table locks held | Opens N independent Tickets (one per seated table, linked via Ticket.ReservationId). Sets tables OCCUPIED. AuditLog SEAT. Bump FLOOR_PLAN. |
| BOOKED | CANCELLED | CancelReservation handler | CancellationReason must be active | Stores CancelledAt + CancellationReasonId + optional note. AuditLog CANCEL. Bump FLOOR_PLAN. |
| BOOKED | NOT_ARRIVED | GetReservationList lazy-expire (BR-R8) | now > TargetTime + grace_period (detected on read) | Sets Status + UpdatedAt. AuditLog NOT_ARRIVED. No version bump on the list read itself (version is bumped via SaveChanges if rows are flipped). |

Source: `CancelReservation.cs` lines 37-79, `SeatReservation.cs` lines 60-192,
`GetReservationList.cs` lines 59-86.

### Derived UI phase (not stored)

Only for BOOKED rows. Computed at read time by `ReservationWindow.Phase()`:

```
PENDING   → now < window_start       (chua toi gio giu ban)
HOLDING   → now ∈ window             (dang trong cua so giu ban — highlight)
EXPIRED   → now > window_end         (qua gio; next poll will flip to NOT_ARRIVED)
```

Source: `ReservationWindow.cs` lines 27-32.

---

## 3. Entity Map

### 3.1 Reservation

File: `Rpom-backend/src/Rpom.Domain/Reservation/Reservation.cs`

| Field | Type | Notes |
|---|---|---|
| `Id` | long | PK, auto-increment |
| `Code` | string(30) | Business code, auto-generated as `R-{yyyy}-{Id}`. Unique index. |
| `CounterId` | int | Denormalized owning counter. FK to Counter (Restrict). All tables in the reservation share this counter. |
| `CustomerName` | string(200) | Plain text, no customer master lookup. |
| `CustomerPhone` | string(20) | Plain text. Indexed for lookup. |
| `GuestCount` | short | Min 1. Default 1. |
| `Note` | string(500)? | Free-text remark. |
| `TargetTime` | DateTime (UTC) | When the customer is expected. Drives the hold window. |
| `Status` | string(20) | One of `BOOKED`, `ARRIVED`, `CANCELLED`, `NOT_ARRIVED`. Default `BOOKED`. Check constraint enforces values. |
| `ArrivedAt` | DateTime? | Set when status transitions to ARRIVED. |
| `CancelledAt` | DateTime? | Set when status transitions to CANCELLED. |
| `CancellationReasonId` | int? | FK to CancellationReason (Restrict). |
| `CancellationNote` | string(500)? | Free-text note for cancellation. |
| `CreatedByStaffId` | int | FK to StaffAccount (Restrict). Staff who took the booking call. |
| `Version` | int | Optimistic concurrency token. EF IsConcurrencyToken. Default 0. |
| `CreatedAt` | DateTime | Default `now()`. |
| `UpdatedAt` | DateTime | Poll cursor for reservation list refresh. Default `now()`. |

**Navigation:**
- `Counter` (virtual) — FK CounterId
- `CancellationReason` (virtual, nullable) — FK CancellationReasonId
- `CreatedByStaff` (virtual) — FK CreatedByStaffId
- `ReservationTables` (virtual ICollection\<ReservationTable\>) — junction rows

**Indices:**
- `ix_reservation_code` — unique on `Code`
- `ix_reservation_counter_status_target_time` — composite on `(CounterId, Status, TargetTime)`
- `ix_reservation_updated_at` — on `UpdatedAt` (poll cursor)
- `ix_reservation_created_by_staff_id` — on `CreatedByStaffId`
- `ix_reservation_phone` — on `CustomerPhone`

Source: `ReservationConfiguration.cs` lines 12-57.

### 3.2 ReservationTable (Junction)

File: `Rpom-backend/src/Rpom.Domain/Reservation/ReservationTable.cs`

| Field | Type | Notes |
|---|---|---|
| `ReservationId` | long | FK to Reservation (Cascade delete). Part of composite PK. |
| `TableId` | int | FK to Table (Restrict). Part of composite PK. |
| `CreatedAt` | DateTime | Default `now()`. |

**PK:** `(ReservationId, TableId)` — a table appears at most once per reservation.

**Purpose:** Source of truth for:
- BR-R1 overlap checking (does a new booking conflict on any table?)
- UC-R5 floor plan projection (which tables are reserved at a given time?)
- Floor plan "da dat" badge (rendered in `GetFloorPlan` as `UpcomingReservation`)

Source: `ReservationTable.cs` lines 6-9; `ReservationTableConfiguration.cs` lines 11-19.

### 3.3 ReservationStatus (Constants)

File: `Rpom-backend/src/Rpom.Domain/Reservation/ReservationStatus.cs`

| Constant | Value | Meaning |
|---|---|---|
| `Booked` | `"BOOKED"` | Created, awaiting customer arrival |
| `Arrived` | `"ARRIVED"` | Customer seated, ticket(s) opened |
| `Cancelled` | `"CANCELLED"` | Customer cancelled by phone |
| `NotArrived` | `"NOT_ARRIVED"` | No-show (set lazily on read of the list) |

Source: `ReservationStatus.cs` lines 17-24.

### 3.4 ReservationErrors

File: `Rpom-backend/src/Rpom.Domain/Reservation/ReservationErrors.cs`

| Error Code | HTTP Status | Meaning |
|---|---|---|
| `Reservation.NotFound` | 404 | Reservation does not exist |
| `Reservation.NotBooked` | 409 | Reservation is not in BOOKED status |
| `Reservation.NoTables` | 400 | Must select at least one table |
| `Reservation.TablesCrossCounter` | 409 | All tables in a reservation must belong to the same counter |
| `Reservation.TableOverlap` | 409 | Table already has another BOOKED reservation with overlapping hold window |
| `Reservation.WindowExpired` | 409 | Past the hold window — handle as walk-in |
| `Reservation.SeatTablesCrossCounter` | 409 | Selected tables do not belong to the reservation's counter |
| `Reservation.TooSoon` | 409 | Target time is too close to now (below minimum advance) |

### 3.5 Ticket (modified by reservation)

File: `Rpom-backend/src/Rpom.Domain/Sales/Ticket.cs`

One column added for reservation: `ReservationId bigint NULL` FK to Reservation (Restrict).
- Set at seat time to link the ticket to the originating reservation.
- 1 reservation → N tickets (one per table actually seated).
- Source: migration `20260627083531_AddReservationRedesign.cs` lines 61-66.

### 3.6 CancellationReason (shared)

File: `Rpom-backend/src/Rpom.Domain/Sales/CancellationReason.cs`
File: `Rpom-backend/src/Rpom.Domain/Sales/CancellationReasonErrors.cs`

Shared lookup used by OrderItem (dish cancel), Ticket (ticket cancel), and Reservation
(booking cancel). Codes include: `CUS_CHANGE_MIND`, `OUT_OF_STOCK`, `WRONG_DISH`,
`FOREIGN_OBJECT`, `QUALITY`, `OTHER`.

Errors: `CancellationReason.NotFound` (404), `CancellationReason.CodeDuplicate` (409),
`CancellationReason.InUse` (409).

Source: `CancellationReason.cs` lines 5-21.

---

## 4. Hold Window — Derived Mathematics

The hold window is **never stored** — it is derived at every read time from three inputs:
`TargetTime`, `pre_buffer_minutes` config, and `grace_period_minutes` config.

File: `Rpom-backend/src/Rpom.Application/Reservation/ReservationWindow.cs`

### Formula

```
window_start = TargetTime - preBufferMinutes
window_end   = TargetTime + graceMinutes
```

### Functions

| Function | Signature | Purpose |
|---|---|---|
| `Compute` | `(target, preBuffer, grace) → (DateTime Start, DateTime End)` | Pure window computation |
| `IsHeld` | `(target, preBuffer, grace, now) → bool` | Is `now` inside the hold window? Used by floor plan `UpcomingReservation` rendering |
| `Overlaps` | `(targetA, targetB, preBuffer, grace) → bool` | Do **interval overlaps** exist between two reservations' windows? Used by Create (UC-R1) and Projection (UC-R5) | 
| `Phase` | `(target, preBuffer, grace, now) → "PENDING" | "HOLDING" | "EXPIRED"` | Tri-state UI phase for BOOKED rows. Used by GetReservationList (UC-R2) |

Source: `ReservationWindow.cs` lines 9-32.

### Config Keys

| Config Code | Type | Default | Purpose |
|---|---|---|---|
| `reservation.pre_buffer_minutes` | int | 30 | Minutes before TargetTime when the hold window starts |
| `reservation.grace_period_minutes` | int | 30 | Minutes after TargetTime when the hold window ends |
| `reservation.min_advance_minutes` | int | 120 | Minimum minutes in the future a reservation can be made. 0 = disabled (allows even past times). |
| `reservation.time_slot_gap_minutes` | int | 30 | Minutes between time-slot marks generated from a shift's Begin/End. Used by `GetShiftReservationSlots` (§5.7). |

Source: `ConfigCodes.cs` lines 18-24.

### Scheduler time gating (Operations FE)

The reservation scheduler refuses to offer what `CreateReservation` would reject. Design:
`docs/superpowers/specs/2026-08-16-reservation-time-gating-design.md`.

**The scheduler has no shift picker.** A reservation stores only `TargetTime` — there is no
`ShiftId` on the entity or the table — so the shift was never business data, only a way to reach a
list of marks. Asking per shift also forced the client to decide which calendar day a mark fell on,
which an overnight shift makes ambiguous: `01:00` of the Ca Đêm that *starts* on the 16th is the
17th. The screen guessed, and labelled Ca Đêm "đã kết thúc" at 16:00 on a day it had not yet begun.

| Control | Rule |
|---|---|
| Date | Today or later. `min` on the input **and** a guard in `handleDateChange`, because typing into a date field bypasses `min` in some browsers. |
| Time | `GET api/cashier/reservation-slots?date=` returns every mark bookable on that date. A mark is selectable when `slotInstant >= now + min_advance_minutes`; blocked ones stay visible, greyed, with the reason. `min_advance = 0` disables the rule, mirroring `CreateReservation`. |

`GetReservationSlotsForDate` pools marks from every active shift, resolves each to a real instant,
and keeps those landing on the requested date — so an overnight shift contributes its tail
(`00:00–05:30`) to the following day and its head (`22:00–23:30`) to its own. Shifts remain the
source; they are not part of the answer. Marks come back sorted and de-duplicated, so two shifts
meeting at 14:00 do not offer it twice.

Because marks arrive pre-dated, `buildTargetTimeIso(date, time)` is correct without change — the
pre-existing 23-hour error on after-midnight marks disappears without touching the write path.

`GET api/cashier/reservation-settings` (`Permissions.ReservationView`) publishes `minAdvanceMinutes`
and `serverNow`. It enforces nothing — `CreateReservation.cs:77-78` remains the single enforcement
point. `/api/configs` is not reused because it needs `config:view` and returns every row including
API keys. `serverNow` exists because a POS terminal with a drifting clock would gate against the
wrong time; the client applies the offset to a locally-ticking clock. The slot gap is not published:
the client never steps time itself.

Rules live in `Operations-Management-System-FE/src/pages/ReservationPage/reservationAvailability.ts`
(pure, unit-tested via `npm run test:reservation-availability`). `ReservationPage` builds a
`disabledSlots` reason map and re-derives it every 30s; `ReservationSchedulerPanel` only renders it,
bucketing marks into Rạng sáng / Sáng / Chiều / Tối so a full 48-mark day stays scannable. A
selection that lapses is never moved — it is flagged and the create button is disabled.

`GET api/lookups/shifts/{shiftId}/reservation-slots` still exists and still works; the reservation
screen no longer calls it.

---

## 5. Use Cases (UCs)

### 5.1 UC-R1 — Create Reservation

**Actor:** Cashier / Order Staff
**Permission:** `reservation:create`
**Endpoint:** `POST /api/reservations`

**Flow:**
1. Staff opens SC-B from the Reservation List. Picks a **target time** (mandatory; date + time).
2. System computes the projected floor plan at that time (via UC-R5): each table is FREE or
   RESERVED-overlap. Overlapping reservations are overlaid on the plan.
3. Staff ticks one or more tables. Tables flagged as `isReservedOverlap` are not selectable
   (their hold window overlaps with an existing BOOKED reservation — interval overlap test).
4. Staff enters customer name, phone, guest count, optional note.
5. On Save, the handler validates:
   - At least one table (`ReservationErrors.NoTables`)
   - All tables exist and are active (`TableErrors.NotFound`)
   - All tables belong to the same counter (`ReservationErrors.TablesCrossCounter`)
   - TargetTime is not too close to now per `reservation.min_advance_minutes`
     (`ReservationErrors.TooSoon`)
   - No per-table hold-window overlap with any existing BOOKED reservation
     (`ReservationErrors.TableOverlap`)
6. Inserts `Reservation` (Status=BOOKED, denormalized CounterId) + one `ReservationTable`
   per table. Code auto-generated as `R-YYYY-{Id}`. AuditLog CREATE. Bump FLOOR_PLAN.

Source: `CreateReservation.cs` lines 55-133.

### 5.2 UC-R2 — View Reservation List

**Actor:** Cashier / Order Staff
**Permission:** `reservation:view`
**Endpoint:** `GET /api/reservations?counterId={int}&date={YYYY-MM-DD}&status={optional}`

**Flow:**
1. Query filtered by counter + day (default today), optionally by status.
2. **Lazy-expire (BR-R8):** Before returning, handler finds all BOOKED reservations in scope
   where `now > TargetTime + graceMinutes`. These are flipped to NOT_ARRIVED in the same
   transaction (Status + UpdatedAt, AuditLog NOT_ARRIVED).
3. Loads table assignments for all rows via ReservationTable in one query.
4. Returns items sorted by TargetTime ascending. Each BOOKED item has a derived `phase`
   (PENDING / HOLDING / EXPIRED) computed by `ReservationWindow.Phase()`.
5. Items are optionally filtered by status parameter (after lazy-expire, so the filter
   catches freshly expired rows).

Source: `GetReservationList.cs` lines 37-117.

### 5.3 UC-R3 — Seat from Reservation

**Actor:** Cashier / Order Staff
**Permission:** `reservation:seat`
**Endpoint:** `POST /api/reservations/{reservationId}/seat`

**Flow:**
1. From SC-C (detail), staff taps Seat. Only enabled when Status=BOOKED and now <= window_end.
2. SC-D shows the **realtime** floor plan (not the projected one). The reservation's booked
   tables are pre-ticked. Staff may deselect or add other free tables in the same counter.
3. Staff must first acquire pessimistic locks on all selected tables (via
   `POST /api/cashier/tables/{tableId}/lock`).
4. On Confirm, the handler:
   - Validates reservation exists and is BOOKED (`ReservationErrors.NotFound/NotBooked`)
   - Validates now <= TargetTime + grace (`ReservationErrors.WindowExpired`)
   - Validates table locks are held (via `ITableOperationGuard.EnsureHeldAsync`)
   - Validates all tables exist and belong to the same counter as the reservation
     (`TableErrors.NotFound`, `ReservationErrors.SeatTablesCrossCounter`)
   - Validates an open CashDrawerSession exists for the counter
     (`TicketErrors.NoOpenCashDrawer`)
   - Opens one independent Ticket per selected table, each with:
     - `ReservationId` set to the reservation's Id
     - `ServiceChargePercent` / `ServiceChargeVatPercent` snapshotted from the table's Area
     - `Status = OPEN`, `WaiterStaffId = currentStaff`
     - Tables marked OCCUPIED
   - Sets reservation Status=ARRIVED, ArrivedAt=now, UpdatedAt=now
   - AuditLog SEAT for reservation + OPEN for each ticket
   - Bump FLOOR_PLAN

Source: `SeatReservation.cs` lines 59-193.

### 5.4 UC-R4 — Cancel Reservation

**Actor:** Cashier / Order Staff
**Permission:** `reservation:cancel`
**Endpoint:** `POST /api/reservations/{reservationId}/cancel`

**Flow:**
1. From SC-C (detail), only when Status=BOOKED. Staff selects CancellationReason (required)
   and optional note.
2. Handler validates:
   - Reservation exists (`ReservationErrors.NotFound`)
   - Status is BOOKED (`ReservationErrors.NotBooked`)
   - CancellationReason exists and is active (`CancellationReasonErrors.NotFound`)
3. Sets Status=CANCELLED, CancelledAt=now, CancellationReasonId, CancellationNote.
   Optimistic `Version` protects against concurrent seat/cancel.
4. AuditLog CANCEL. Bump FLOOR_PLAN.
5. Returns 204 No Content.

Source: `CancelReservation.cs` lines 37-79.

### 5.5 UC-R5 — Floor Plan Projected to Time

**Actor:** Cashier / Order Staff
**Permission:** `reservation:create`
**Endpoint:** `GET /api/reservations/projection?counterId={int}&targetTime={ISO-8601}`

**Flow:**
1. Sub-flow of UC-R1 (Create). Called when staff picks a target time on SC-B.
2. Validates counter exists (`CounterErrors.NotFound`).
3. Loads all active tables of the counter, and all BOOKED reservations of the counter.
4. For each table, computes `isReservedOverlap` = true iff any BOOKED reservation's hold
   window `[r.TargetTime - pre, r.TargetTime + grace]` overlaps with the new target time's
   window (interval overlap test via `ReservationWindow.Overlaps`).
5. Returns table projections (with `isReservedOverlap` flag) + the list of overlapping
   reservations (with customer info and tableIds).
6. Read-only — no writes.

Source: `GetReservationFloorPlanProjection.cs` lines 37-79.

### 5.6 UC-R6 — Get All Reservations (cross-counter)

**Actor:** Cashier / Order Staff / Manager
**Permission:** `reservation:view`
**Endpoint:** `GET /api/reservations/all?counterId={int?}&date={YYYY-MM-DD}&status={optional}`

**Purpose:** Day-filtered, time-sorted reservation list like UC-R2, but `CounterId` is **optional** —
omit it to list reservations across all counters. Also includes `Note` (which UC-R2 does not return).

**Flow:**
1. If `counterId` is provided, filter to that counter; otherwise return all counters.
2. Query filtered by day (required), optionally by status.
3. **Lazy-expire (BR-R8):** Same as UC-R2 — BOOKED reservations past `window_end` are flipped
   to NOT_ARRIVED in the same transaction before returning.
4. Loads table assignments for all rows via ReservationTable in one query.
5. Returns items sorted by TargetTime ascending. Each BOOKED item has a derived `phase`
   (PENDING / HOLDING / EXPIRED).

**Response fields (per item):**

| Field | Type | Notes |
|---|---|---|
| `ReservationId` | long | PK |
| `Code` | string | Business code `R-{yyyy}-{Id}` |
| `CustomerName` | string | |
| `CustomerPhone` | string | |
| `GuestCount` | short | |
| `TargetTime` | DateTime | UTC |
| `Status` | string | One of `BOOKED`, `ARRIVED`, `CANCELLED`, `NOT_ARRIVED` |
| `Phase` | string? | Derived: `PENDING`, `HOLDING`, `EXPIRED` (BOOKED only) |
| `Note` | string? | Free-text remark (not in UC-R2) |
| `TableIds` | int[] | Booked table IDs |

Source: `GetAllReservations.cs` lines 22-46; `GetAllReservationsEndpoint.cs` lines 9-24.

### 5.7 UC-R7 — Get Shift Reservation Slots (Lookup)

**Actor:** Any authenticated user
**Permission:** authenticated (no specific permission)
**Endpoint:** `GET /api/lookups/shifts/{shiftId:int}/reservation-slots`

**Purpose:** Generates a list of time-slot marks (`"HH:mm"` strings) from a shift's `BeginTime`
and `EndTime`, stepped by `reservation.time_slot_gap_minutes` config. Used by the FE
`ReservationSchedulerPanel` to populate the time-slot column when creating a reservation.

**Flow:**
1. Load the shift by `ShiftId` → `BeginTime`, `EndTime`, `IsNextDay`. If not found, return `ShiftErrors.NotFound`.
2. Read `reservation.time_slot_gap_minutes` config (default 30). If ≤ 0, return `Reservation.TimeSlotGapInvalid`.
3. Compute total duration: if `IsNextDay` or `EndTime ≤ BeginTime`, wrap past midnight.
4. Generate slots from `BeginTime`, each step `+gap`, keeping only marks `< EndTime`. Roll past midnight if needed.
5. Return `ShiftId`, `BeginTime`, `EndTime`, `IsNextDay`, `GapMinutes`, and `Slots` (list of `"HH:mm"`).

**Algorithm detail:**
```
offset = 0
while offset < total_duration:
    at = BeginTime + offset
    if at >= 24h: at -= 24h   // rollover for overnight shifts
    slots.add(format(at, "HH:mm"))
    offset += gap_minutes
```
Source: `GetShiftReservationSlots.cs` lines 15-67; `GetShiftReservationSlotsEndpoint.cs` lines 8-26.

---

## 6. Permissions

| Permission Code | Endpoint | Granted to |
|---|---|---|
| `reservation:view` | GET /api/reservations | Cashier, Order Staff, Manager |
| `reservation:create` | POST /api/reservations, GET /api/reservations/projection | Cashier, Order Staff, Manager |
| `reservation:seat` | POST /api/reservations/{id}/seat | Cashier, Order Staff, Manager |
| `reservation:cancel` | POST /api/reservations/{id}/cancel | Cashier, Order Staff, Manager |

Source: `Permissions.cs` lines 35-38.

---

## 7. API Endpoints

All endpoints are under the Cashier persona and tagged `"Reservations"`.

File: `Rpom-backend/src/Rpom.Api/Endpoints/Cashier/Reservations/`

| Method | Route | Handler | Use Case |
|---|---|---|---|
| GET | `/api/reservations?counterId&date&status` | `GetReservationList` | UC-R2 |
| GET | `/api/reservations/projection?counterId&targetTime` | `GetReservationFloorPlanProjection` | UC-R5 |
| POST | `/api/reservations` | `CreateReservation` | UC-R1 |
| POST | `/api/reservations/{reservationId}/seat` | `SeatReservation` | UC-R3 |
| POST | `/api/reservations/{reservationId}/cancel` | `CancelReservation` | UC-R4 |
| GET | `/api/reservations/all?counterId&date&status` | `GetAllReservations` | UC-R6 |

Source: Individual endpoint files in the Reservations directory.

### Lookups (System)

| Method | Route | Handler | Purpose |
|---|---|---|---|
| GET | `/api/lookups/shifts/{shiftId:int}/reservation-slots` | `GetShiftReservationSlots` | UC-R7 — time-slot marks from shift Begin/End |

Source: `GetShiftReservationSlotsEndpoint.cs` lines 8-26.

### Additional related endpoints

| Method | Route | Handler | Purpose |
|---|---|---|---|
| POST | `/api/cashier/tables/{tableId}/lock` | `AcquireTableLock` | Pessimistic lock before seat |
| DELETE | `/api/cashier/tables/{tableId}/lock` | `ReleaseTableLock` | Release lock after seat or abandon |
| GET | `/api/cashier/floor-plan?counterId` | `GetFloorPlan` | Realtime floor plan (includes `upcomingReservation` for HOLDING tables) |

---

## 8. Business Rules

| BR | Rule | Source |
|---|---|---|
| **BR-R1** | Interval overlap: for each table, two BOOKED reservations must not have overlapping hold windows. The test is interval overlap `[t1 - pre, t1 + grace] ∩ [t2 - pre, t2 + grace]`, not point-in-time comparison. | `ReservationWindow.Overlaps()` (line 19-23); `CreateReservation.cs` lines 86-94; `GetReservationFloorPlanProjection.cs` lines 63-64 |
| **BR-R2** | Walk-in on a HOLDING table is always allowed. OpenTicket shows a warning but does not block. The hold is display-only. | design spec D2; `Reservation.cs` line 13 |
| **BR-R3** | A table is "held" iff exists a BOOKED reservation on it and now ∈ hold window. Computed at read time. No placeholder ticket, no stored status. | `ReservationWindow.IsHeld()` (line 12-15) |
| **BR-R5** | Seat opens one Ticket per actual selected table, sets Ticket.ReservationId, reservation → ARRIVED + ArrivedAt, tables → Occupied. | `SeatReservation.cs` lines 130-155, 174-176 |
| **BR-R6** | All tables in a reservation must share the same CounterId. | `CreateReservation.cs` lines 71-73; `ReservationErrors.TablesCrossCounter` |
| **BR-R7** | Seat allowed only when Status=BOOKED and now ≤ window_end. Past window → Seat hidden. | `SeatReservation.cs` lines 73-82; `ReservationErrors.WindowExpired` |
| **BR-R8** | Lazy-expire: loading the Reservation List sets all in-scope BOOKED with now > window_end to NOT_ARRIVED. No cron. | `GetReservationList.cs` lines 59-86 |
| **BR-CR1** | CANCELLED requires a CancellationReason (active) and AuditLog. | `CancelReservation.cs` lines 50-55, 64-74 |

---

## 9. Concurrency & Versioning

| Operation | Mechanism | Scope Bumped | File (line) |
|---|---|---|---|
| Create (UC-R1) | Optimistic (single INSERT, no contention) | FLOOR_PLAN | `CreateReservation.cs:130` |
| Seat (UC-R3) | Pessimistic lock via `ITableOperationGuard` on each selected table | FLOOR_PLAN | `SeatReservation.cs:188` |
| Cancel (UC-R4) | Optimistic `Version` int (EF IsConcurrencyToken) | FLOOR_PLAN | `CancelReservation.cs:76` |
| Lazy-expire (BR-R8) | Set-based UPDATE of expired BOOKED rows; idempotent | FLOOR_PLAN | (bumped via SaveChanges in `GetReservationList.cs:85`) |

**Design rationale per operation:**
- **Seat uses pessimistic locks** because it is a multi-step check-act across reservation,
  tickets, and tables — a classic multi-table write that optimistic concurrency cannot protect.
  Source: design spec §7.
- **Cancel uses optimistic Version** because it is a single-row edit. The `Version` column
  (IsConcurrencyToken) prevents concurrent Cancel + Seat from silently double-processing.
  Source: `Reservation.cs` line 45.
- **Lazy-expire** is an idempotent set-based UPDATE. It only flips rows still BOOKED past
  window_end, so re-execution is harmless.

---

## 10. AuditLog Actions

| Action | When | Actor | Summary pattern |
|---|---|---|---|
| `CREATE` | UC-R1 — reservation created | Creator staff | "Reservation created: {Code} on {N} table(s) @ {TargetTime}" |
| `SEAT` | UC-R3 — reservation seated | Seating staff | "Reservation {Code} seated on {N} table(s)." |
| `CANCEL` | UC-R4 — reservation cancelled | Cancelling staff | "Reservation {Code} cancelled." |
| `NOT_ARRIVED` | BR-R8 — lazy-expire on list read | Reader staff | "Reservation {Code} auto-expired (no-show) past window." |

No AuditLog for read-only queries (UC-R2 response, UC-R5 projection).

Source: `CreateReservation.cs` lines 119-128, `SeatReservation.cs` lines 162-185,
`CancelReservation.cs` lines 64-74, `GetReservationList.cs` lines 73-83.

---

## 11. Test Coverage

48 unit tests across 5 test files (directory:
`tests/Rpom.Application.Tests/Reservation/`):

| Test File | Focus |
|---|---|
| `CreateReservationTests.cs` | Validation, overlap detection, cross-counter rejection, code generation |
| `SeatReservationTests.cs` | Window validation, table lock enforcement, ticket creation, cross-counter rejection |
| `CancelReservationTests.cs` | Status validation, reason validation, optimistic concurrency |
| `GetReservationListTests.cs` | Filtering, lazy-expire, phase computation |
| `ReservationWindowTests.cs` | Pure hold-window math: compute, isHeld, overlaps, phase |

---

## 12. Screen Flow

```
CASHIER MAIN (Floor Plan realtime)
   [Table 01] [Table 02] [Table 03] ...
   table with HOLDING reservation → shaded + badge "da dat HH:MM"
                              ┌─────────────┐
                              │ DAT BAN      │  ← module entry button
                              └──────┬───────┘
                                     ▼
┌─────────────────────────────────────────────────────────────────┐
│  SC-A · RESERVATION LIST (GET /api/reservations)                  │
│  Filter: [Today ▾] [Status: All ▾]              [+ New booking]   │
│  ● 18:30 Long · 0901… · 6 guests · Ban 03,04     [HOLDING]       │
│  ○ 19:00 Mai  · 0938… · 2 guests · Ban 07        [PENDING]       │
│  ✗ 12:00 Hung · …     · 4 guests · Ban 02        [NOT_ARRIVED]   │
└──────────┬──────────────────────────────────┬────────────────────┘
           │ [+ New]                           │ (select BOOKED row)
           ▼                                   ▼
┌──────────────────────────────┐   ┌────────────────────────────────┐
│ SC-B · CREATE RESERVATION     │   │ SC-C · RESERVATION DETAIL        │
│ 1) Pick target time FIRST     │   │  Long · 0901… · 6 guests         │
│ 2) Projected floor plan       │   │  Target 18:30 · Ban 03,04        │
│    (GET /api/reservations/     │   │  Status: HOLDING                 │
│     projection)                │   │  ───────────────────────         │
│    ⚠ tables = disabled         │   │  [ Seat ]   [ Cancel ]           │
│ 3) Tick tables + enter info    │   │  (Seat hidden if NOT_ARRIVED     │
│ 4) POST /api/reservations      │   │   or past window)                │
└──────────────────────────────┘   └──────────────┬──────────────────┘
                                                   │ [Seat]
                                                   ▼
                                    ┌────────────────────────────────┐
                                    │ SC-D · SEAT                     │
                                    │ Floor plan REALTIME:            │
                                    │  ☑Ban03 ☑Ban04                  │
                                    │  (auto-ticked, editable)        │
                                    │  → LOCK each table first        │
                                    │  → POST .../seat                │
                                    │  → N independent Tickets        │
                                    │  → Reservation → ARRIVED        │
                                    └────────────────────────────────┘
```

Source: design spec §3 (screen flow diagram with detailed annotations).

---

## 13. Design Decisions

### 13.1 Why the hold window is derived (not stored)

The hold window `[TargetTime - preBuffer, TargetTime + grace]` is never persisted as columns
or as a status on the table. Instead, it is computed at read time by `ReservationWindow` methods.

**Rationale:**
- The window depends on runtime-configurable values (`reservation.pre_buffer_minutes`,
  `reservation.grace_period_minutes`). If the restaurant changes these settings, every
  existing reservation's window should reflect the new values. A stored window would be stale.
- A "held" state is inherently time-dependent. Storing it would require a background cron
  job to flip it on/off at window boundaries, adding complexity and failure points.
- The computation is trivial (`target.AddMinutes(-pre)` and `target.AddMinutes(grace)`) and
  happens at every render anyway (floor plan, reservation list, projection).
- Result: zero write amplification for a read-derived state.

Source: `ReservationWindow.cs` lines 9-32; design spec D2.

### 13.2 Why the hold is non-blocking (walk-in always allowed)

A HOLDING reservation does not prevent staff from opening a walk-in ticket on the table.
The floor plan shows a badge "da dat HH:MM" and the OpenTicket flow shows a warning,
but both actions proceed.

**Rationale:**
- A seated party may be about to leave. Rigidly blocking the table would cause a situation
  where the table sits empty because the booked party has not yet arrived, yet walk-in
  customers cannot be seated.
- The reservation only books a table + party size in advance; it does not represent a
  guaranteed revenue commitment (no deposit in v1).
- The warning is sufficient for staff to make a judgment call (e.g., seat the walk-in at
  a different table if possible, or inform them of a limited time).
- Result: operational flexibility at the cost of a rare overbooking scenario, which is
  acceptable for a casual-dining POS (no deposit, no guaranteed seating).

Source: design spec D2; `Reservation.cs` line 13; frontend guide §1 item 1.

### 13.3 Why NOT_ARRIVED is set lazily (no cron)

No-show detection does not use a background Quartz job. Instead, `GetReservationList`
handler performs the flip on read.

**Rationale:**
- Eliminates a background job with its own failure modes (missed trigger, crash between
  flip and notification).
- The only consumer of the NOT_ARRIVED state is the reservation list screen — the same
  screen that triggers the lazy-expire. There is no downstream process that urgently needs
  to know about no-shows (no auto-cancel, no penalty, no deposit to forfeit in v1).
- If the list is never read, no-shows remain BOOKED, which is harmless (seat is still
  rejected by `WindowExpired` check). The stale BOOKED status is self-correcting on the
  next list read.
- The flip is idempotent: each read re-checks `now > TargetTime + grace` and sets
  NOT_ARRIVED only for rows still BOOKED. Duplicate reads do not cause errors.

Source: `GetReservationList.cs` lines 59-86; design spec D7, D8.

### 13.4 Why 1 reservation opens N tickets (one per table)

When a multi-table reservation is seated, each table gets its own independent Ticket.
The cashier may later merge bills via the existing Merge Tickets feature, but this is
not automatic.

**Rationale:**
- Each table may have a different guest and different order. Opening one combined ticket
  for all tables would force item-level attribution to individual tables, adding complexity
  to the Ticket data model.
- Per-table tickets match the existing operational flow: a ticket is scoped to a single
  table, and the floor plan shows occupancy per-table.
- Customers at different tables may want separate bills (e.g., a business dinner with
  individual payments). Independent tickets make this natural.
- Merge Tickets already exists as a cashier feature (UC-08) for parties that want a
  single bill.

Source: `SeatReservation.cs` lines 130-154; design spec D4, D5.

### 13.5 Why seat-time tables may differ from booked tables

The Seat screen (SC-D) shows the realtime floor plan with booked tables pre-ticked,
but the cashier can add, remove, or change tables. The actual seated tables are recorded
via `Ticket.ReservationId`, not through `ReservationTable`.

**Rationale:**
- Between booking time and arrival, table availability may change (e.g., a booked table
  became occupied by a walk-in; another table freed up).
- The original `ReservationTable` rows represent **booking intent** and remain in the DB
  for overlap/projection/audit purposes. They are not the source of truth for actual seating.
- This decouples the booking commitment from the operational seating, giving staff
  flexibility to accommodate the party without cancelling and re-creating the reservation.

Source: design spec D6.

---

## 14. Key Integration Points

### 14.1 Floor Plan (`GetFloorPlan`)

The floor plan handler enriches each table with an `UpcomingReservation` field (populated
when a BOOKED reservation's hold window contains `now`). The FE uses this to:
- Render the "da dat HH:MM" badge on HOLDING tables
- Show a warning modal when opening a walk-in ticket on a reserved table

Source: `GetFloorPlan.cs` (floor plan handler).

### 14.2 Table Lock (before seat)

Before calling `POST .../seat`, the FE must acquire pessimistic table locks on each
selected table via `POST /api/cashier/tables/{tableId}/lock`. The seat handler calls
`ITableOperationGuard.EnsureHeldAsync` to verify locks are held.

Source: `SeatReservation.cs` lines 86-91; frontend guide §6.4.

### 14.3 Cash Drawer Session (for seat)

Seat requires an open `CashDrawerSession` for the reservation's counter. If no open drawer
exists, seat fails with `TicketErrors.NoOpenCashDrawer`.

Source: `SeatReservation.cs` lines 115-121.

### 14.4 Cancellation Reason Lookup (for cancel)

Cancel requires a valid, active `CancellationReason`. The system uses the shared
`CancellationReason` table (also used by OrderItem and Ticket cancellation). The FE
should load this lookup for the cancel dialog.

Source: `CancelReservation.cs` lines 50-55.

### 14.5 Version Bump (polling)

Every reservation mutation bumps `VersionScopes.FloorPlan`, which is polled by the
Cashier FE to refresh the floor plan badge and reservation list in near-realtime.
No WebSocket — polling only.

Source: create/seat/cancel handler `BumpAsync` calls.

---

## 15. Out of Scope (v1)

- **Cron/no-show background job** — replaced by lazy-on-read (BR-R8)
- **Automatic merge of per-table tickets** — cashier uses existing Merge Tickets (UC-08)
- **Customer master / loyalty** — anonymous, plain-text phone (Glossary §9)
- **Deposit / pre-payment on reservation**
- **Enforced relation between GuestCount and number of tables**
- **Reservation-specific CancellationReason screen** — uses the shared lookup
- **WebSocket for hold state changes** — polling only

Source: design spec §8.

---

## 17. Frontend Implementation Guide

Detailed frontend integration guide for the reservation feature (API calls, screen flow, component architecture):

→ See `Rpom-backend/docs/RPOM_Reservation_Frontend_Guide.md`

### 17.1 FE Update — Create Reservation UX (2026-08-13)

The Create Reservation flow was redesigned to replace the two-screen time-picker gate
(`ReservationTimeGate`) with a shift-based scheduler integrated directly into the workspace.

**Key changes:**

| Area | Before | After |
|---|---|---|
| **Entry** | Two screens: pick date → pick time slot (client-configured `reservationTimeFrames`) → then workspace | Click "Đặt bàn" enters workspace directly; bootstrap auto-selects the shift containing the current time + default time slot |
| **Left column** | `ReservationListPanel` (reservation list) | `ReservationSchedulerPanel` — pick **date** + pick **shift** (`GET /api/lookups/shifts`) → show **time slots** from `GET /api/lookups/shifts/{shiftId}/reservation-slots`. Selecting a slot sets `TargetTime` and reloads the floor plan projection |
| **Middle column** | `CreateReservationForm` with time picker + area selector | `CreateReservationForm` — removed time picker and area selector; compact `w-[300px]`, `overflow-hidden` (no scroll). All fields + “Xác nhận đặt bàn” button visible |
| **Right column** | `TableReservationPanel` with inline area filter | `TableReservationPanel` — area filter moved to dropdown in the column header |
| **Timeline** | Client-configured time frames | Server-generated time slots from shift config (synchronized with left column) |

**Service addition:** `lookupService.getShiftReservationSlots(shiftId)` — calls the new UC-R7 endpoint.

**Removed:** `reservationTimeFrames` (client-side time frame configuration) is no longer used for the reservation flow.

Source: `Operations-Management-System-FE/Change.md` (2026-08-13 entry); `ReservationPage.tsx` lines 26-75, 228-230, 271-305, 468-474; `CreateReservationForm.tsx` lines 1-29; `lookupService.ts` lines 47-52.
