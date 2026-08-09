# Restaurant Setup

## 1. Overview

Restaurant Setup is the master-data foundation of the RPOM system. It defines the physical
spatial layout of the restaurant — the counters (service points), the dining areas within each
counter, and the individual tables. It also wires each area to the menu categories it offers,
and configures the service-charge policy per area.

The setup is performed exclusively through the **ERP back-office** (NextERP). The POS front-end
(Operations-Management-System-FE) consumes the output: the floor plan determines what the cashier
sees and how table/ticket state transitions work at runtime.

---

## 2. Spatial Hierarchy

```
Counter  (Quay phuc vu)
   |
   +-- Area  (Khu vuc)   [{ServiceChargePercent, ServiceChargeVatPercent}]
         |
         +-- Table  (Ban an)   [{Code, SeatCount, Status}]
```

**Invariants:**
- A Counter owns many Areas (1:N). Areas are a flat list — no nested areas, no `parent_id`
  self-reference.
  - Source: `Area.cs` line 7-8: "FLAT list inside Counter — no nested Areas, no parent_id self-ref."
- An Area belongs to exactly 1 Counter (`Area.CounterId` FK).
- A Table belongs to exactly 1 Area (`Table.AreaId` FK).
- Status lifecycle is driven entirely by Ticket lifecycle (see section 5).

---

## 3. Entity Map

### 3.1 Counter

File: `Rpom-backend/src/Rpom.Domain/Restaurant/Counter.cs`

| Field | Type | Notes |
|---|---|---|
| `Id` | int | PK |
| `Name` | string | Unique, case-insensitive. Max 200 chars. |
| `Note` | string? | Free-text remark. Max 500 chars. |
| `DisplayOrder` | short | Sort key for UI lists. |
| `IsActive` | bool | Soft-disable; default true. |
| `CreatedAt` | DateTime | |
| `UpdatedAt` | DateTime | |
| Navigation: `Areas` | ICollection\<Area\> | |

**Error codes** (`CounterErrors.cs`):
- `Counter.NotFound` — referenced counter does not exist
- `Counter.NameRequired` — name is empty
- `Counter.NameDuplicate` — name already taken (checked at create/update)
- `Counter.InUse` — cannot delete because Areas still reference it

### 3.2 Area

File: `Rpom-backend/src/Rpom.Domain/Restaurant/Area.cs`

| Field | Type | Notes |
|---|---|---|
| `Id` | int | PK |
| `CounterId` | int | FK to Counter |
| `Name` | string | Max 200 chars |
| `Description` | string? | Max 500 chars |
| `DisplayOrder` | short | Sort key |
| `IsActive` | bool | Default true |
| `ServiceChargePercent` | decimal(5,2) | SC% applied to tickets opened in this area (pricing spec section 3.1) |
| `ServiceChargeVatPercent` | decimal(5,2) | VAT% applied to the service-charge amount |
| `CreatedAt` | DateTime | |
| `UpdatedAt` | DateTime | |
| Navigation: `Counter` | virtual Counter | |
| Navigation: `Tables` | virtual ICollection\<Table\> | |

**Error codes** (`AreaErrors.cs`):
- `Area.NotFound` — referenced area does not exist
- `Area.CounterNotFound` — referenced counter does not exist
- `Area.NameRequired` — name is empty
- `Area.InUse` — cannot delete because Tables still reference it

### 3.3 Table

File: `Rpom-backend/src/Rpom.Domain/Restaurant/Table.cs`

| Field | Type | Notes |
|---|---|---|
| `Id` | int | PK |
| `AreaId` | int | FK to Area |
| `Code` | string | Business code, unique within Area (e.g. "T01", "VIP1") |
| `SeatCount` | int | Default seating capacity; min 1 |
| `Description` | string? | |
| `Status` | string(20) | `AVAILABLE` | `OCCUPIED` (see TableStatus.cs) |
| `IsActive` | bool | Soft-delete flag; historical tickets keep referencing the row |
| `CreatedAt` | DateTime | |
| `UpdatedAt` | DateTime | Poll cursor for Floor Plan UI — updated in same transaction as status flip |

Navigation: `Area` | virtual Area | |

**Status constants** (`TableStatus.cs`):
- `AVAILABLE` — no open ticket
- `OCCUPIED` — at least one OPEN ticket exists

**Error codes** (`TableErrors.cs`):
- `Table.NotFound` — referenced table does not exist
- `Table.AreaNotFound` — referenced area does not exist
- `Table.CodeRequired` — code is empty
- `Table.CodeDuplicateInArea` — code already exists within the same area
- `Table.CannotDeleteOccupied` — cannot delete a table that currently has OCCUPIED status

### 3.4 AreaMenuCategory (Junction)

File: `Rpom-backend/src/Rpom.Domain/Menu/AreaMenuCategory.cs`

| Field | Type | Notes |
|---|---|---|
| `AreaId` | int | FK to Area |
| `CategoryId` | int | FK to Category |
| `CreatedAt` | DateTime | |

**Convention:** composite PK `(AreaId, CategoryId)`. Including a parent Category implicitly
includes ALL descendants (via `Category.Path`). This replaces F2's denormalized `MENUPATH`
varchar field.

### 3.5 TableLock

File: `Rpom-backend/src/Rpom.Domain/Restaurant/TableLock.cs`

| Field | Type | Notes |
|---|---|---|
| `TableId` | int | PK + FK to Table — one lock per table |
| `StaffAccountId` | int | Who holds the lock |
| `StaffName` | string | Denormalised holder name for "dang thao tac boi X" display |
| `AcquiredAt` | DateTime | |
| `LastHeartbeatAt` | DateTime | Refreshed on acquire, heartbeat, and every guarded write |

**Error codes** (`TableLockErrors.cs`):
- `TableLock.NotHeld` — caller does not hold the lock (or the lock is stale)
- `TableLock.HeldByOther(staffName)` — another staff holds a live lock

---

## 4. Counter Scoping

Every operational user (Cashier, Order Staff) must pick a Counter at login time. This choice
scopes:

- **Floor Plan** — only areas/tables belonging to that counter are shown
- **Cash Drawer Session** — the drawer is opened against a specific counter (counterId is
  embedded in `CashDrawerSession`)
- **Ticket** — counterId is derived from the table when the ticket is opened, stored in
  `Ticket.CounterId`
- **Shift** — shift schedules are counter-scoped
- **AI EOD Summary** — future: EOD report is per-counter

**Runtime resolution:**
- Counter context is **not** embedded in the JWT (`CLAUDE.md` section 5).
- Instead, the cashier opens a `CashDrawerSession` bound to `(StaffAccountId, CounterId)`.
- The FE stores the selected counter ID in `localStorage` key `oms_selected_counter`.
- Operational endpoints look up the open session via `ICurrentStaff` at runtime.

---

## 5. Table State Machine

```
                     OpenTicket
  AVAILABLE ──────────────────────────► OCCUPIED
     ▲                                       │
     │                                       │  CloseTicket (no other OPEN tickets)
     │                                       │  CancelTicket releases lock but does NOT
     │                                       │  flip status (no active items means table
     │                                       │  may remain OCCUPIED if split bills exist)
     │                                       │
     └───────────────────────────────────────┘
```

**Transition details:**

| From | To | Trigger | Side effects |
|---|---|---|---|
| AVAILABLE | OCCUPIED | OpenTicket handler | `TableRow.Status = Occupied`; `TableRow.UpdatedAt = now`; bumps FLOOR_PLAN |
| OCCUPIED | AVAILABLE | CloseTicket handler | Set only when `!otherOpenTicket` (no other OPEN ticket on the same table); creates `TicketInvoice` snapshot; bumps FLOOR_PLAN + KITCHEN |
| OCCUPIED | (stays OCCUPIED) | CloseTicket | When another OPEN ticket remains — table stays OCCUPIED |

**File references:**
- OpenTicket: `OpenTicket.cs` line 107-109 — sets `TableRow.Status = Occupied`
- CloseTicket: `CloseTicket.cs` line 112-121 — sets `TableRow.Status = Available` when `!otherOpenTicket`
- CancelTicket: `CancelTicket.cs` — does NOT flip Table.Status; only drops the lock and marks ticket CANCELLED

**Important:** `UpdateTable` handler explicitly excludes `Status` from updatable fields.
The comment in `UpdateTable.cs` line 17-18 states: "Status is NOT updatable here — it is
driven by Ticket lifecycle in a separate command."

---

## 6. TableLock — Pessimistic UI Lock

### 6.1 Why pessimistic

The system chose a pessimistic (advisory) lock over optimistic concurrency for table operations
because:

1. **Multi-step operations** — opening a ticket, adding cart items, sending to kitchen, and
   closing are a sequence of writes spanning multiple requests. Optimistic version checks only
   protect single-row updates on the last write, not the intent across the sequence.
2. **Human coordination** — the lock not only prevents data races but also signals to other
   staff (via the floor plan) that "someone is working on this table." This avoids the confusion
   of two cashiers both believing they are serving the same table.
3. **Heartbeat-based TTL** — a crashed browser or network disconnect releases the lock
   automatically after `table.lock_ttl_seconds` (default 60s). No manual unlock needed.

### 6.2 Lock lifecycle

1. **Acquire** — cashier clicks a table on the floor plan. `AcquireTableLock` handler is called.
   - If no lock row exists: create one, set `AcquiredAt = LastHeartbeatAt = now`.
   - If lock row exists and is mine (`StaffAccountId == mine`): refresh heartbeat (idempotent).
   - If lock row is held by another but stale (`LastHeartbeatAt + ttl < now`): take over.
   - If held by another and live: reject with `TableLockErrors.HeldByOther`.
2. **Heartbeat** — every guarded write (OpenTicket, AddCartItem, SendOrder, etc.) calls
   `ITableOperationGuard.EnsureHeldAsync` which refreshes `LastHeartbeatAt = now`.
3. **Release** — cashier deselects the table or the ticket is cancelled; `ReleaseTableLock`
   removes the row.
4. **TTL expiry** — stale lock rows are filtered out at read time by the Floor Plan query
   (`LastHeartbeatAt >= now - ttl`). They are not auto-deleted; the next acquire of the same
   table overwrites them.

**Config key:** `table.lock_ttl_seconds` (default: 60, defined in `ConfigCodes.cs` line 41,
fallback in `ITableOperationGuard.DefaultTtlSeconds`).

### 6.3 Guard implementation

The `ITableOperationGuard` interface (`ITableOperationGuard.cs`) is injected into every cashier
write handler. Its implementation (`TableOperationGuard.cs`):

1. Queries `TableLock` row.
2. If null, not owned by caller, or stale → returns `Result.Failure(TableLockErrors.NotHeld)`.
3. If valid → refreshes `lockRow.LastHeartbeatAt = now` (caller's `SaveChangesAsync` persists it).

### 6.4 Bump rules

A **genuine (re)acquisition** (new lock or takeover) bumps `FLOOR_PLAN` so other terminals
disable the table UI. A **pure heartbeat** (re-acquire while already holding) does not bump,
avoiding unnecessary floor-plan reloads. (`AcquireTableLock.cs` lines 99-103).

---

## 7. Floor Plan — Runtime Read Model

The cashier's floor plan is assembled by `GetFloorPlan` handler (`GetFloorPlan.cs`), which
aggregates:

- **Counter** — validated active; provides name
- **Areas** — active, ordered by `DisplayOrder`
- **Tables** — active, ordered by `AreaId` then `Code`, enriched with:
  - **Status** — computed from open ticket count: `ts.Count > 0 ? "OCCUPIED" : "AVAILABLE"`
  - **OpenTicketCount** — count of OPEN tickets on this table
  - **LatestTicket** — most recently opened OPEN ticket (if any), with `Subtotal`, `TotalAmount`,
    `HasUnsentItems` (computed via in-memory check against DRAFT orders with CartItems)
  - **UpcomingReservation** — nearest BOOKED reservation whose hold window includes `now`
    (computed via `ReservationWindow.IsHeld` with configurable `pre_buffer_minutes` and
    `grace_period_minutes`)
  - **Lock info** — `lockedByStaffId`, `lockedByName`, `lockedSince` from live locks
    (TTL-filtered at query time)

**Polling:** The FE polls `FLOOR_PLAN` version scope every ~2 seconds. Only the version hash
is polled; the full payload is fetched only when the version changes (`syncVersionService.ts`,
`CLAUDE.md` section "Sync phien ban").

---

## 8. Area-Category Mapping (Menu Scoping)

Each Area can be configured to show a subset of the menu. This is managed through the junction
table `AreaMenuCategory` (`Area - Category` many-to-many).

### 8.1 SetAreaMenuCategories — full-snapshot replace

**Handler:** `SetAreaMenuCategories.cs`

The ERP sends the complete set of `CategoryIds` that the area should display. The handler:

1. Validates the area exists.
2. Validates all category IDs exist and are active.
3. Diffs with existing `AreaMenuCategory` rows.
4. Inserts new rows, deletes removed rows.
5. If any change occurred: writes an AuditLog (`ACTION=SET_MENU_CATEGORIES`) and bumps
   `MENU` scope (not `FLOOR_PLAN`) so cashier `GetMenu` refetches.

**Empty set** is valid — clears the area menu entirely (the area sells nothing).

**Category tree handling** (FE-side in `WinAreaMenuCategory.tsx`):
- FE displays categories in a tree (indented by `Category.Level`).
- When a parent is checked, all descendants are implicitly covered. The PUT payload only
  sends the parent ID — the backend does NOT expand descendants.
- When a parent is unchecked, FE may check individual children to sell a subtree only.
- FE normalizes before save: drops child IDs when an ancestor is already checked
  (`normalizeForSave`).

### 8.2 Read

`GetAreaMenuCategories` returns only the directly-assigned categories (not the expanded subtree).
The expansion via `Category.Path` prefix is done by the read-side `GetMenu` handler.

---

## 9. Service Charge Policy

Service charge is configured at the **Area** level, not at the Table or Counter level:

- `Area.ServiceChargePercent` — e.g. 5.00 for 5% service charge
- `Area.ServiceChargeVatPercent` — VAT applied to the service charge amount

**Managed via a dedicated window** (NextERP `WinServiceCharge`, subsystem `service-charge`, page
`nexterp.service_charge`) — separate from the Area list window. It lists every area grouped by
counter with the two SC percentages, editable by the Owner. Backend endpoints:

| Method | Route | Permission | Handler |
|---|---|---|---|
| GET | `/api/areas/service-charges` | `MasterDataView` | `Areas/GetAreaServiceCharges` |
| PUT | `/api/areas/{id}/service-charge` | `MasterDataManage` | `Areas/UpdateAreaServiceCharge` |

Both percentages are validated to `0..100`. The update writes an `AuditLog`
(`Action = UPDATE_SERVICE_CHARGE`) and bumps the `FLOOR_PLAN` version scope. Only these two
fields change here; area identity (name, counter, ...) stays with `UpdateArea`.

**When a ticket is opened**, these values are snapshotted into the ticket header
(`Ticket.ServiceChargePercent`, `Ticket.ServiceChargeVatPercent`). This ensures that changing
the Area config later does not retroactively affect open tickets.

**Transfer:** When a ticket is transferred to a table in a different area, the config key
`transfer.use_target_area_service_charge` (default: `true`) controls whether the SC percents
are re-snapshotted from the target area. When `true`, the ticket is recomputed. When `false`,
the original SC percents are kept.

---

## 10. ERP Windows (NextERP FE)

The Restaurant Setup is managed through four Syncfusion EJ2 Grid-based windows:

### 10.1 WinCounter (`WinCounter.tsx`)

- Grid columns: ID, name, note, displayOrder, isActive
- Detail panel: name, note, displayOrder, isActive
- Shows a read-only sub-list of Areas belonging to the selected Counter
- CRUD via REST API, full toolbar (Create/Save/Delete/Refresh/Export)

### 10.2 WinArea (`WinArea.tsx`)

- Grid columns: ID, name, description, counterName (derived), tableCount, displayOrder, isActive
- Counter filter dropdown
- Detail panel: name, description, counter (select), displayOrder, isActive
- CRUD via REST API

### 10.3 WinAreaMenuCategory (`WinAreaMenuCategory.tsx`)

- Left panel: Area grid with counter filter
- Right panel: Category tree with checkboxes
- Indentation by `Category.Level`; parent-child coverage logic
- Replace-all semantics — PUT sends the full set
- Search filter on category name/code

### 10.4 WinTable (`WinTable.cshtml` → `WinTable.tsx`)

- Grid columns: ID, code, seatCount, counterName, areaName, description, isActive
- Grouped by Area (`groupSettings.columns: ["areaName"]`)
- Dual filter: counter + area cascading dropdown
- Single create/edit mode and **batch create** mode (prefix + startNumber + count)
- Batch create generates codes like `B01`, `B02`, ... `B10` with dynamic zero-padding
- Status column is NOT shown (Status is read-only, driven by ticket lifecycle)

---

## 11. API Endpoints

### 11.1 Counters (ERP — Permission: `MasterDataManage`/`MasterDataView`)

| Method | Route | Handler |
|---|---|---|
| GET | `/api/counters?search=&isActive=` | `ListCounters` |
| GET | `/api/counters/{id}` | `GetCounter` |
| POST | `/api/counters` | `CreateCounter` |
| PUT | `/api/counters/{id}` | `UpdateCounter` |
| DELETE | `/api/counters/{id}` | `DeleteCounter` |
| GET | `/api/lookups/counters` | `GetCounters` (anonymous, for selection lists) |

### 11.2 Areas (ERP — Permission: `MasterDataManage`/`MasterDataView`)

| Method | Route | Handler |
|---|---|---|
| GET | `/api/areas?counterId=&search=&isActive=` | `ListAreas` |
| GET | `/api/areas/{id}` | `GetArea` |
| POST | `/api/areas` | `CreateArea` |
| PUT | `/api/areas/{id}` | `UpdateArea` |
| DELETE | `/api/areas/{id}` | `DeleteArea` |
| GET | `/api/areas/{id}/menu-categories` | `GetAreaMenuCategories` |
| PUT | `/api/areas/{id}/menu-categories` | `SetAreaMenuCategories` |

### 11.3 Tables (ERP — Permission: `MasterDataManage`/`MasterDataView`)

| Method | Route | Handler |
|---|---|---|
| GET | `/api/tables?counterId=&areaId=&search=&isActive=` | `ListTables` |
| GET | `/api/tables/{id}` | `GetTable` |
| POST | `/api/tables` | `CreateTable` |
| PUT | `/api/tables/{id}` | `UpdateTable` |
| DELETE | `/api/tables/{id}` | `DeleteTable` |
| POST | `/api/tables/batch` | `BatchCreateTables` |

### 11.4 Table Lock (Cashier — Permission: `ticket:open`)

| Method | Route | Handler |
|---|---|---|
| POST | `/api/cashier/tables/{tableId}/lock` | `AcquireTableLock` |
| DELETE | `/api/cashier/tables/{tableId}/lock` | `ReleaseTableLock` |

### 11.5 Floor Plan (Cashier — Permission: `CashierFloorPlan` (`floor_plan:view_cashier`))

| Method | Route | Handler |
|---|---|---|
| GET | `/api/cashier/floor-plan?counterId=` | `GetFloorPlan` |

### 11.6 Lookup endpoints (all of them)

Thin read-only endpoints under `src/Rpom.Application/Lookups/` that only feed dropdowns and pickers. They are listed together here because they cut across features — the individual ones are also mentioned in the doc for the feature that consumes them.

| Route | Auth | Returns |
|---|---|---|
| `/api/lookups/counters` | **anonymous** | Counters — needed before login (counter picker) |
| `/api/lookups/kitchen-stations` | **anonymous** | Kitchen stations — needed at station selection on the KDS login |
| `/api/lookups/areas` | authenticated | `id, name, counterId, displayOrder` |
| `/api/lookups/categories` | authenticated | `id, name, parentId, displayOrder` — `parentId` lets the client build the tree |
| `/api/lookups/shifts` | authenticated | Shifts |
| `/api/lookups/managers` | authenticated | Active manager-level accounts, for the "responsible manager" picker |
| `/api/lookups/schedule-templates` | authenticated | **All** schedule templates, active *and* inactive — management screens need the inactive ones too |
| `/api/lookups/denominations` | authenticated | Cash denominations (cash-count grid) |
| `/api/lookups/document-types` | authenticated | Cash voucher document types (reasons) |
| `/api/lookups/cancellation-reasons` | authenticated | Active cancellation reasons for the cancel/refund picker |
| `/api/lookups/bom-materials` | authenticated | Items usable as BOM material (`IsStockable=true AND HasRecipe=false`) |
| `/api/lookups/stockable-items` | authenticated | Active stockable items with current stock |

Only the first two are anonymous, and both for the same reason: they are consumed on screens that render **before** a token exists. Everything else requires authentication but no specific permission — a lookup list is not sensitive, and gating them would force every screen to carry extra permissions just to populate a dropdown.

Note `/api/lookups/cancellation-reasons` (`ListCancellationReasons`) is distinct from the ERP CRUD on the same entity, which sits under `/api/cancellation-reasons` and requires `MasterDataView`/`MasterDataManage`.

---

## 12. Concurrency & Versioning

All mutations to Counter, Area, Table, and AreaMenuCategory bump the `FLOOR_PLAN` version
scope (or `MENU` for menu-category changes). The cashier POS polls this scope to keep the
floor plan in sync across terminals.

| Mutation | Scope Bumped | File (line) |
|---|---|---|
| Counter Create/Update/Delete | `FLOOR_PLAN` | `CreateCounter.cs:96`, `UpdateCounter.cs:99`, `DeleteCounter.cs:71` |
| Area Create/Update/Delete | `FLOOR_PLAN` | `CreateArea.cs:88`, `UpdateArea.cs:94`, `DeleteArea.cs:66` |
| Table Create/Update/Delete/Batch | `FLOOR_PLAN` | `CreateTable.cs:98`, `UpdateTable.cs:110`, `DeleteTable.cs:65`, `BatchCreateTables.cs:112` |
| AreaMenuCategory Set | `MENU` | `SetAreaMenuCategories.cs:117` |
| TableLock Acquire (genuine) | `FLOOR_PLAN` | `AcquireTableLock.cs:101` |
| TableLock Release | `FLOOR_PLAN` | `ReleaseTableLock.cs:38` |
| OpenTicket | `FLOOR_PLAN` | `OpenTicket.cs:123` |
| CloseTicket | `FLOOR_PLAN` (+ `KITCHEN` if orders cancelled) | `CloseTicket.cs:210-212` |
| CancelTicket | `FLOOR_PLAN` | `CancelTicket.cs:150` |
| TransferTable | `FLOOR_PLAN` | `TransferTable.cs:161` |

---

## 13. Design Decisions

### 13.1 Why RESERVED is not stored on Table

The `TableStatus` enum contains only two values: `AVAILABLE` and `OCCUPIED`. There is no
`RESERVED` state. Instead, upcoming reservations are **computed at floor-plan render time**
by joining with the `Reservation` + `ReservationTable` junction tables.

**Rationale:**
- A reservation holds a table only during a time window (`[TargetTime - preBuffer, TargetTime + grace]`).
  Storing a persistent `RESERVED` status would require a background job to flip it on/off,
  adding complexity and failure points.
- The hold window is configurable per restaurant (`reservation.pre_buffer_minutes`,
  `reservation.grace_period_minutes`). A stored status would need to be recalculated whenever
  these configs change.
- The floor plan already computes `UpcomingReservation` per table at query time
  (`GetFloorPlan.cs` lines 133-146). Adding a `RESERVED` pseudo-status at the UI layer is
  trivial and does not require data duplication.

### 13.2 Why pessimistic lock instead of optimistic lock

See section 6.1 for the full argument. In short: table operations are multi-request sequences
where the intent matters across requests, not just the final write. The advisory lock serves
both as a data-race prevention mechanism and as a human coordination signal on the floor plan.

### 13.3 Why flat Areas (no nesting)

Area is intentionally a flat list under Counter, without a `parent_id` self-reference. This
keeps the floor plan simple: the POS renders one level of area tabs, and tables are grouped
within each area. Nested areas would add UI complexity (nested tabs or breadcrumbs) without
a clear business use case for a single-counter restaurant.

### 13.4 Why hard-delete (not soft-delete) for Counter/Area/Table

Counter, Area, and Table are **master-data** entities with a delete guard:
- Counters refuse deletion if any Area references them (`DeleteCounter.cs` line 46-49)
- Areas refuse deletion if any Table references them (`DeleteArea.cs` line 41-44)
- Tables refuse deletion if OCCUPIED (`DeleteTable.cs` line 41-44)

If the entity passes these guards, it means there are no dependent operational records.
A hard delete is safe and keeps the data model clean. For temporary disable, `IsActive = false`
is the standard pattern (explicitly documented in `DeleteCounter.cs` lines 17-19).

### 13.5 Why Counter scoping is not in the JWT

JWT tokens are intentionally kept minimal (only `sub` = StaffAccountId). The Counter context is
derived at runtime from the open `CashDrawerSession`. This follows the principle that auth
tokens carry identity, not operational context. It also means a user can switch counters by
closing one drawer and opening another, without re-authenticating.

---

## 14. Key Business Rules

1. **Table code uniqueness** — `Code` must be unique within an Area (not globally).
   Checked at create and update; batch create checks all generated codes at once.
2. **Default status** — new tables are created with `Status = AVAILABLE`.
3. **Batch create** — generates codes as `prefix + zeroPaddedNumber(count)`. Validates
   count between 1 and 100 to prevent accidental mass creation.
4. **Area service charge** — snapshotted into Ticket at open time; does not change if Area
   config changes mid-service.
5. **Transfer cross-area** — clears the unsent DRAFT cart because the target area may have
   a different menu and pricing. Optionally re-snapshots service charge from target area.
6. **Area-Category assign** — empty set is valid (area sells nothing). Only active categories
   can be assigned.
7. **Floor plan status** — computed from OPEN ticket count; `HasUnsentItems` is computed
   in-memory (not in EF projection) to avoid translation issues with nested `.Any()`.
8. **Lock staleness** — expired locks are filtered at query time (`LastHeartbeatAt >= now - ttl`)
   rather than auto-deleted, keeping the read simple and avoiding background cleanup jobs.

---

## 15. Validation Rules

### 15.1 Counter Validation

| Rule | Location | Code |
|---|---|---|
| Name: required, max 200 chars | `CreateCounter.Validator` | `.NotEmpty().MaximumLength(200)` |
| Note: max 500 chars | `CreateCounter.Validator` | `.MaximumLength(500)` |
| Name unique (case-insensitive) | `CreateCounter.Handler` | `AnyAsync(c => c.Name.ToLower() == nameLower)` |
| Delete refused if Areas exist | `DeleteCounter.Handler` | `Areas.AnyAsync(a => a.CounterId == request.Id)` |

### 15.2 Area Validation

| Rule | Location | Code |
|---|---|---|
| Name: required, max 200 chars | `CreateArea.Validator` | `.NotEmpty().MaximumLength(200)` |
| Description: max 500 chars | `CreateArea.Validator` | `.MaximumLength(500)` |
| CounterId must reference existing counter | `CreateArea.Handler` | `FindAsync(request.CounterId)` → `AreaErrors.CounterNotFound` |
| ServiceChargePercent: 0 to 100 | `CreateArea.Validator` | `.InclusiveBetween(0m, 100m)` |
| ServiceChargeVatPercent: 0 to 100 | `CreateArea.Validator` | `.InclusiveBetween(0m, 100m)` |
| Delete refused if Tables exist | `DeleteArea.Handler` | `Tables.AnyAsync(t => t.AreaId == request.Id)` |

### 15.3 Table Validation

| Rule | Location | Code |
|---|---|---|
| Code: required, max 50 chars | `CreateTable.Validator` | `.NotEmpty().MaximumLength(50)` |
| SeatCount: >= 1 | `CreateTable.Validator` | `.GreaterThanOrEqualTo(1)` |
| Description: max 500 chars | `CreateTable.Validator` | `.MaximumLength(500)` |
| Code unique within Area | `CreateTable.Handler` | `AnyAsync(t => t.AreaId == request.AreaId && t.Code.ToLower() == codeLower)` |
| AreaId must reference existing area | `CreateTable.Handler` | `FindAsync(request.AreaId)` → `TableErrors.AreaNotFound` |
| Status is NOT updatable via API | `UpdateTable.Handler` | Comment: "Status is NOT updatable here — driven by Ticket lifecycle" |
| Delete refused if OCCUPIED | `DeleteTable.Handler` | `entity.Status == TableStatus.OCCUPIED` → `TableErrors.CannotDeleteOccupied` |
| Batch count: 1 to 100 | `BatchCreateTables.Validator` | `.InclusiveBetween(1, 100)` |

---

## 16. Error Messages

All error messages are defined as static `Error` instances in aggregate-specific error classes.

### 16.1 Counter Errors (`CounterErrors.cs`)

| Code | Message | Type |
|---|---|---|
| `Counter.NotFound` | Không tìm thấy Quầy. | NotFound |
| `Counter.NameRequired` | Tên Quầy là bắt buộc. | BadRequest |
| `Counter.NameDuplicate` | Tên Quầy đã tồn tại. Vui lòng chọn tên khác. | Conflict |
| `Counter.InUse` | Không xoá được vì Quầy đang có Khu sử dụng. Hãy chuyển hoặc xoá các Khu trước. | Conflict |

### 16.2 Area Errors (`AreaErrors.cs`)

| Code | Message | Type |
|---|---|---|
| `Area.NotFound` | Không tìm thấy Khu. | NotFound |
| `Area.CounterNotFound` | Quầy được tham chiếu không tồn tại. | NotFound |
| `Area.NameRequired` | Tên Khu là bắt buộc. | BadRequest |
| `Area.InUse` | Không xoá được vì Khu đang có Bàn sử dụng. Hãy chuyển hoặc xoá các Bàn trước. | Conflict |

### 16.3 Table Errors (`TableErrors.cs`)

| Code | Message | Type |
|---|---|---|
| `Table.NotFound` | Không tìm thấy Bàn. | NotFound |
| `Table.AreaNotFound` | Khu được tham chiếu không tồn tại. | NotFound |
| `Table.CodeRequired` | Mã Bàn là bắt buộc. | BadRequest |
| `Table.CodeDuplicateInArea` | Mã Bàn đã tồn tại trong Khu này. | Conflict |
| `Table.CannotDeleteOccupied` | Không xoá được Bàn đang phục vụ. | Conflict |

### 16.4 TableLock Errors (`TableLockErrors.cs`)

| Code | Message | Type |
|---|---|---|
| `TableLock.NotHeld` | Bạn chưa giữ quyền thao tác bàn này (hoặc đã hết hạn). Hãy mở lại bàn. | Conflict |
| `TableLock.HeldByOther`(staffName) | Bàn đang được {staffName} thao tác. Vui lòng đợi hoặc chọn bàn khác. | Conflict |

---

## 17. Cross-References

| Document | Relation |
|---|---|
| `docs/02-domain/Glossary.md` | Glossary definitions for Counter, Area, Table |
| `docs/02-domain/Logical_ERD.md` | ERD — Restaurant layout tables (Counter, Area, Table, AreaMenuCategory, TableLock) |
| `docs/01-requirements/Features_and_Screens.md` | FE-06 (Floor Plan), FE-07 (Table Management), FE-08 (Counter) |
| `docs/04-specs/Pricing.md` | Service Charge policy — Area-level SC% snapshot into Ticket |
| `docs/04-specs/Versioning_Strategy.md` | Version scope FLOOR_PLAN bump rules for all spatial mutations |
| `docs/07-features/02-menu-catalog.md` | AreaMenuCategory junction for menu visibility scoping |
| `docs/07-features/05-ordering-table-ops.md` | TableLock lifecycle (acquire, heartbeat, release); OpenTicket/CloseTicket status transitions |
| `docs/07-features/03-pricing.md` | Price table resolution per area |
| `src/Rpom.Domain/Restaurant/` | Restaurant domain entities (Counter.cs, Area.cs, Table.cs, TableLock.cs) |
| `src/Rpom.Application/Restaurant/` | Restaurant CRUD handlers |
| `src/Rpom.Application/Cashier/GetFloorPlan/` | Floor Plan read model handler |
| `src/Rpom.Application/Cashier/AcquireTableLock/` | Table lock acquire handler |
| `NextERP/components/windows/WinCounter.tsx` | Counter management UI |
| `NextERP/components/windows/WinArea.tsx` | Area management UI |
| `NextERP/components/windows/WinTable.tsx` | Table management UI |
| `NextERP/components/windows/WinAreaMenuCategory.tsx` | Area menu category assignment UI |
