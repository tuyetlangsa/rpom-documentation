# RPOM — Logical ERD (rationale + per-table notes)

**Project:** Restaurant POS and Operations Management Platform
**Pair with:** `Logical_ERD.dbml` (canonical dbdiagram.io source)

> ## Reconciliation 2026-07-04 — source code is now the truth
>
> The changelog below (v0.1 → v0.18) is **historical** and stopped at **51 tables / 2026-05-31**. Reconciled against `Rpom.Domain` (real EF entities), the model is now **72 tables**. The `.dbml` has been brought in sync; the per-table rationale notes below remain valid for the tables they cover.
>
> **17 tables existed in code but were missing from the old ERD** (TableLock, Module, Page, StaffAccountPageAccess, ConfigValue, RoundingConfig, PosTerminal, CustomerDisplay, PrintConfig, PrintTemplate, PrintJob, StaffNotification, NotificationReadState, ItemAreaLock, PaymentTransaction, TicketInvoice, TicketInvoiceLine). `Table` and `Order` were already defined in main sections — duplicates have been removed.
>
> **2 additional entities** were added on 2026-07-04 per verification: `IngredientLock` and `KitchenOrderPin` (Operations). The `.dbml` now has **72 unique entity tables** across all areas.
>
> Infra-only classes intentionally **not** in the logical ERD: `OutboxMessage`, `OutboxMessageConsumer`, `Result` (plumbing, not domain tables).
>
> The Conceptual ERD (33 entities) is an early artifact — **the `.dbml` + this note are the current data-model reference**, not the conceptual model.

**v0.18 change vs v0.17:** Table rename per user request — structure unchanged, name only.

| Old name | New name | Vai trò |
|---|---|---|
| `OrderItem` (old) | **`CartItem`** | Line in DRAFT cart (mutable) |
| `OrderItemComponent` | **`CartItemDetail`** | Cart line modifier/component picks |
| `OrderDish` | **`OrderItem`** (new) | Line after SENT (kitchen-tracked) |
| `OrderDishComponent` | **`OrderItemDetail`** | Sent line modifier/component picks |

Parent `"Order"` table unchanged. All FKs, indexes, cross-area refs (StockMovement.ReferenceId, TicketItemSum buckets) renamed via 4-step sed across 12 docs + 3 memory files. Running total unchanged: 51 tables.

**v0.17 change vs v0.16:** Added Area I — AI Operations Assistant (5 tables):
- `AiConversation` — chat session (ACTIVE → ENDED), private to OwnerStaffId, denormalized MessageCount for inbox preview
- `AiMessage` — weak entity, append-only, 4 roles (USER | ASSISTANT | TOOL_CALL | SYSTEM), TokenCount for cost tracking
- `AiToolCallLog` — sub-detail of ASSISTANT messages, tracks each whitelisted tool invocation with InputJson/OutputJson + Status + LatencyMs
- `AiNotification` — proactive cron-driven push (LOW_STOCK / EOD_SUMMARY), UNREAD → READ → DISMISSED → ARCHIVED, polymorphic refs to Item/Counter (no FK)
- `RagDocumentChunk` — cross-cutting RAG infrastructure with vector embeddings; SQL Server varbinary in v1, pgvector v2 if needed

Spec ref: `RPOM_AI_Operations_Assistant_V1.md`. Running total: 51 tables.

**v0.16 change vs v0.15:** Added Area H — Inventory & Recipe (4 tables):
- `ItemUomConversion` — per-item alternative units with factor to base
- `BomLine` — Item↔Item self-ref recipe (sellable → material). App-enforced constraints: SellableItem.HasRecipe=true, MaterialItem.IsStockable=true, no cycles
- `ItemStock` — 1:0..1 with Item (PK=FK=ItemId). Materialized current quantity; UpdatedAt poll cursor for stock dashboard + AI low-stock alert (Area I)
- `StockMovement` — append-only ledger with 5 types (STOCK_IN, ADJUST_IN, ADJUST_OUT, DEDUCT, RETURN_IN). Polymorphic ReferenceType/ReferenceId for DEDUCT-from-OrderItem linking

`StockMovementService.create()` is the only writer to ItemStock + StockMovement (transactional consistency). DEDUCT no-reversal rule per Glossary §3.29.

Running total: 46 tables.

**v0.15 change vs v0.14:** Simplified kitchen routing.
- DROP `ItemKitchenRouting` junction (was `(ItemId, AreaId) → KitchenStation`)
- ADD `Item.KitchenStationId` nullable FK to `KitchenStation` (Area D)
- Same Item routes to same kitchen regardless of Area ordered from
- Per-Area routing was over-engineering for capstone scope (typical SME has 1-3 kitchens)
- `OrderItem.KitchenStationId` now snapshot from `Item.KitchenStationId` at SEND time
- Area D: 6 → 5 tables. Running total: 42 tables (was 43).

**v0.14 change vs v0.13:** Added `TicketItemSum` table to Area E. Pre-aggregated bill display rows — multiple OrderItem rows of same Item with same pricing dimensions (UnitPrice + DiscountPercent + ChoicePricePerUnit + VatPercent + ServiceChargePercent) merge into 1 bucket. Maintained by app-layer `TicketSumRecomputer` service on every mutation of OrderItem / OrderItemDetail / Ticket pricing fields. Matches F2 RESTICKETITEM_SUM pattern. Area E now 14 tables. Running total: 43 tables.

**v0.13 change vs v0.12:** Added Area F — Reservation. **Reservation redesign:** `Reservation` (phone bookings) + `ReservationTable` junction (multi-table bookings, many-to-many). State machine `BOOKED → ARRIVED | CANCELLED | NOT_ARRIVED` (`NOT_ARRIVED` = no-show, set lazily on read, no cron). Hold is DERIVED at read time from `[TargetTime − pre_buffer, TargetTime + grace_period]`, **non-blocking** (walk-in still allowed). Counter-scoped via denormalized `CounterId`; `Version` for optimistic concurrency. Seated tickets link back via nullable `Ticket.ReservationId` (1 reservation → N tickets on the actual seated tables — no single `LinkedTicketId`). Uses `CancellationReason` lookup from Area E. Config: `pre_buffer`/`grace_period`/`min_advance_minutes` (Glossary §3.18).

**v0.12 change vs v0.11:** Added Area E — Sales Transaction (13 tables):
- 3 lookups: `PaymentMethod`, `CancellationReason`, `Denomination`
- 2 shift tables: `CashDrawerSession` (open/close instance with cash reconciliation) + `CashDrawerCashCount` (denomination breakdown per phase)
- Ticket hub with denormalized AreaId/CounterId/ShiftId, `Version int` for multi-staff concurrency, `GuestQrToken` for NextGuest QR self-order
- `Order` (DRAFT → SENT batch — note quoted in dbml as SQL reserved keyword)
- `CartItem` + `CartItemDetail` (mutable cart for SET_MENU picks)
- `OrderItem` + `OrderItemDetail` (kitchen-tracked with PENDING/PROCESSING/READY/DONE/CANCELLED lifecycle, snapshot KitchenStationId from Item.KitchenStationId at send time — v0.15)
- `TicketPaymentDetail` (multi-payment, INITIATED/SUCCESS/FAILED/CANCELLED status for async QR vendor callbacks)
- `EInvoice` (1:1 specialization for VAT invoice request — optional, future VNPT/MISA integration)

Heavy snapshot pattern: `ItemCode`, `ItemName`, `UnitPrice`, `ExtraPrice` copied at order time for audit immutability against renames/reprices.

Running total: 41 tables.

**v0.11 change vs v0.10:** Added Area D — Operational Config (6 tables):
- `Shift` (work shift definitions, used by CashDrawerSession/Ticket/ScheduleAssignment/StaffWeeklyShiftPreference)
- `KitchenStation` (sub-kitchen: Bếp Nóng, Bếp Lạnh, Bar)
- `Printer` (separated from KitchenStation; XOR assignment to KitchenStation OR Counter via nullable FKs + Type discriminator)
- `DiscountPolicy` (2 types: TICKET_THRESHOLD | QUANTITY_ITEM)
- `DiscountPolicyCondition` (sub-detail; condition rows with nullable fields per type)
- ~~`ItemKitchenRouting` junction~~ *(dropped v0.15; replaced by direct FK Item.KitchenStationId)*

Total Area D: 4 strong + 1 sub-detail + 1 junction = 6 tables. Running total: 28 tables.

**v0.10 change vs v0.9:** Rename junction `ChoiceCategoryItem` → `Modifier` (clearer domain term). Drop `IsExtraPricePercent` column — extra price is always a fixed amount in v1. Net: Area C stays 13 tables; junction column count -1.

**v0.9 change vs v0.8:** Drop `Category.RootKind` discriminator field (over-engineering — only 1 use in v1). Add explicit `Item.IsStockable boolean` (Owner sets per item). Item kind logic now driven entirely by `Item.IsStockable + Item.HasRecipe`. Category tree stays purely organizational; code uses seeded root Category Ids (e.g. `CategoryRootIds.HANG_BAN`) when filtering by root.

**v0.8 change vs v0.7:** Area C pricing refactor — split `PriceTable` into 2 levels:
- `PriceTable` becomes header-only (pricing strategy container with strategy-level validity window). Drops `Priority`, `BeginTime`, `EndTime`, `DaysOfWeek`, `AppliesToAllAreas` fields.
- New `PriceVariant` child entity holds applicability conditions and represents a "cột giá" in F2's UI terminology. 1 PriceTable owns 1..N PriceVariants.
- Rename `PriceTableEntry` → `PriceEntry`; FK changed from `PriceTableId` → `PriceVariantId` (entry now belongs to a specific variant).
- Rename `PriceTableArea` → `PriceVariantArea`; FK changed similarly.
- UI keeps F2's familiar grid pivot (rows=Items, columns=Variants, cells=Price) but backend is normalized rows instead of 50 nullable columns.
- Total Area C: 12 → 13 tables.

**v0.7 change vs v0.6:** Area C major refactor per team review.
- Drop `Item.MainCategoryId` + `Item.ItemType` fields — Item is now universal master for ALL restaurant items (kind derived from Category root)
- Rename `ItemSubCategory` → `ItemCategory` + add `IsMain bool` (unified main+sub junction)
- `Category.IsMaterialRoot bit` → `Category.RootKind varchar(30)` enum (extensible: HANG_BAN, NGUYEN_VAT_LIEU, future CONG_CU_DUNG_CU, CO_SO_VAT_CHAT...)
- Add `SetMenu` 1:1 specialization table — existence marks Item as SET_MENU
- Merge `ItemSetMenuComponent` + `ItemChoiceCategoryLink` → `SetMenuDetail` with DetailType discriminator (F2 RESSETMENU pattern, unified DisplayOrder for UI)
- Drop standalone `Modifier` table; replace with `ChoiceCategoryItem` junction (modifier IS Item per F2 RESCHOICESET pattern)
- Expand `PriceTable` conditions (Priority, BeginTime/EndTime, DaysOfWeek, AppliesToAllAreas) + add `PriceTableArea` junction

Total Area C: 11 → 12 tables. Net +1 (added SetMenu + SetMenuDetail + ChoiceCategoryItem + PriceTableArea; removed Modifier + ItemSetMenuComponent + ItemChoiceCategoryLink + ItemSubCategory (renamed)).

**v0.6 change vs v0.5:** Initial Area C — Menu & Catalog (superseded by v0.7).

**v0.5 change vs v0.4:** Added Area B — Restaurant Setup (Counter, Area, Table). Table name `Table` matches Conceptual ERD business term (Bàn). SQL note: "Table" is a SQL Server reserved keyword — raw SQL must bracket as `[Table]`; ORMs handle transparently. In dbml file the name is quoted: `Table "Table" { ... }`. Status field on Table for poll efficiency (Floor Plan UI). RESERVED state computed at render time from Reservation join (not stored).

**v0.4 change vs v0.3:** Dropped `StaffAccountCounterAccess` junction. Staff can freely pick any Counter at login — no per-account restriction. Simplifies onboarding for small restaurants (1-3 counters, staff rotate freely).

**v0.3 change vs v0.2:** Centralized audit into single polymorphic `AuditLog` table. Removed `CreatedById` and `UpdatedById` columns from every entity table. Kept `CreatedAt + UpdatedAt` for polling + ordering. All actor info (who did what) now in AuditLog.

**v0.2 change vs v0.1:** Simplified RBAC from 9 tables → 5 tables. Role is label only; permissions assigned directly to accounts.

---

## 1. Conventions (apply across all areas)

| Aspect | Convention | Example |
|---|---|---|
| Table name | PascalCase singular noun | `Counter`, `StaffAccount`, `OrderItem` |
| Primary key | `Id int [pk, increment]` (or bigint for high-volume) | `Id` |
| Foreign key column | `<EntityName>Id` PascalCase | `CounterId`, `MainCategoryId` |
| Field name | PascalCase | `Name`, `DisplayOrder`, `LowStockThreshold` |
| Boolean | `Is*` or `Has*` prefix | `IsActive`, `HasRecipe` |
| **Pure DATE (no time component)** | `*Date` suffix, type `date` | `BeginDate`, `EndDate` *(PriceTable validity)*, `BirthDate` |
| **DATETIME (timestamp, includes time)** | `*At` suffix, type `datetime2(3)` | `CreatedAt`, `UpdatedAt`, `ClosedAt`, `LastLoginAt`, `StartCookAt`, `BookingFromAt` |
| Money / decimal | clear noun, `decimal(18,2)` | `Price`, `VatAmount` |
| Quantity | `Quantity`, `decimal(18,3)` | `Quantity` |
| Status enum | `Status varchar(20)` with named values + note | `'DRAFT'`, `'SENT'`, `'CANCELLED'` |
| Soft delete | `IsActive boolean default true` | master tables only |

### Audit columns per table type (v0.3 simplified)

| Table type | Audit columns on entity |
|---|---|
| **Master** *(Role, Item, Category, Counter, ...)* | `CreatedAt, UpdatedAt, IsActive` |
| **Transactional** *(Ticket, Order, OrderItem, ...)* | `CreatedAt, UpdatedAt` *(+ `Version int` if concurrency-critical)* |
| **Append-only ledger** *(StockMovement, AiMessage, AuditLog)* | `CreatedAt` only |
| **Junction** *(StaffAccountPermission, ...)* | `CreatedAt` only |

**NO `CreatedById` or `UpdatedById` ON ANY ENTITY TABLE.** Actor info (who did what) lives in `AuditLog` (see §6 Cross-cutting).

### Output format

- **Canonical source:** `RPOM_Logical_ERD.dbml` — paste into [dbdiagram.io](https://dbdiagram.io) to render
- **This document** explains *why* each table looks the way it does, what was kept/dropped from F2, and how it ties back to RPOM requirements

---

## 2. Concurrency strategy v1 (poll)

User chose **polling over WebSocket** for v1. Field application rules:

| Pattern | Field | When to add |
|---|---|---|
| Audit timestamps | `CreatedAt, UpdatedAt` | Every entity table (UpdatedAt may be skipped on append-only ledgers) |
| Polling for realtime UI | `UpdatedAt` doubles as poll cursor (same field) | Transactional tables only: Table, Ticket, Order, CartItem, OrderItem, Reservation, ItemStock, AiNotification |
| Optimistic concurrency | `Version int default 0` (app bumps on UPDATE) | Only tables with high concurrent-edit risk: **Ticket + ScheduleAssignment** |

App-layer (repository pattern) MUST bump `UpdatedAt = sysutcdatetime()` and `Version = Version + 1` on every UPDATE, AND insert an `AuditLog` row in the same transaction.

---

## 3. Audit strategy v1 (centralized polymorphic)

User chose **single AuditLog table** over per-entity audit columns. See §6 below for the table schema.

**Key principles:**
- Entity tables have NO `CreatedById` / `UpdatedById` columns
- Actor info lives ONLY in `AuditLog` (with snapshot `ActorFullName` for resilience)
- No FK on AuditLog (`EntityId` is polymorphic; `ActorStaffAccountId` is soft ref)
- Append-only — never UPDATE or DELETE AuditLog rows
- Every business write operation MUST insert an AuditLog row in the same transaction

**Querying audit history for a specific row** (used by the per-screen audit panel — Glossary §665):

```sql
SELECT TOP 50 Action, ActorFullName, Timestamp, Summary
FROM AuditLog
WHERE EntityType = 'Ticket' AND EntityId = @ticketId
ORDER BY Timestamp DESC;
```

**Querying all actions by a user:**

```sql
SELECT TOP 100 EntityType, EntityId, Action, Timestamp, Summary
FROM AuditLog
WHERE ActorStaffAccountId = @userId
ORDER BY Timestamp DESC;
```

---

## 4. F2 reference policy (cherry-pick, don't copy blindly)

F2 SQL definitions in `docs/table definitions.sql` are reference only. Full keep/drop list in memory file `feedback_f2_reference.md`. Summary: keep audit/soft-delete/snapshot/3-level Ticket-Order-Dish patterns; drop multi-warehouse, multi-currency, multi-language, lots-serial, accounting, excise tax, manufacturing, image BLOB.

Note: F2 uses per-table audit columns (OBJ_CREATEBY, OBJ_UPDATEBY, *_CREATEDATE, *_UPDATEDATE) — **RPOM diverges** from this pattern in favor of centralized AuditLog. F2's snapshot pattern (copying employee name into transaction tables) is still adopted where business-critical (e.g., OrderItem.ItemName snapshot for historical accuracy).

---

## 5. Area A — Access Control & Staff (simplified RBAC)

### 5.1 Scope

Conceptual ERD §2.1.A had **2 strong entities** (Role, StaffAccount). Logical ERD adds RBAC internals (Permission, PermissionGroup — deferred from Conceptual §2.3) and 1 junction table. Total: **4 strong + 1 junction = 5 tables** for Area A.

Simplified design (Option B chosen 2026-05-31):
- Role is a **label only** on StaffAccount
- Permissions assigned **directly** to accounts via `StaffAccountPermission`
- Role defaults pre-populated on account creation via seeder code
- Runtime auth check: single membership query on `StaffAccountPermission`

Hub entity: **StaffAccount** (referenced by every other area).

Realtime UI: **none** (all master/config) — no `UpdatedAt` polling, no `Version int`.

### 5.2 Tables — per-table rationale

#### 5.2.1 `PermissionGroup` (strong, seeded)

- **What:** UI grouping of related permissions, organized by subsystem.
- **Why exists:** Glossary §65. Used by the account-permission UI to organize the 80+ permissions into navigable buckets.
- **Seeded, not user-editable** — no audit columns.
- **v0.2 role:** UI categorization device only — does NOT participate in permission assignment.

#### 5.2.2 `Permission` (strong, seeded)

- **What:** Smallest atomic action unit, 1:1 with a user-facing button/action.
- **Why exists:** Glossary §46.
- **N:1 to PermissionGroup** (each permission belongs to exactly 1 subsystem).
- **Seeded, not user-editable** — no audit.

#### 5.2.3 `Role` (strong, label only)

- **What:** Label/category for a user account.
- **Why exists:** Glossary §1 (6 system roles).
- **`IsSystemRole`** flag protects the 6 seeded roles from deletion.
- **Audit columns (v0.3):** `CreatedAt, UpdatedAt` only — actor info captured in AuditLog with EntityType='Role'.

#### 5.2.4 `StaffAccount` (strong, master, HUB)

- **What:** Restaurant staff user account. Hub entity for auth + audit + cross-cutting.
- **Why exists:** Glossary §2.1.
- **`RoleId` mandatory FK** — 1 account = 1 role label.
- **`IsActive` vs `IsLocked`:** soft delete vs manual lock — FE-21.
- **`LastLoginAt`** updated by login flow; nullable for never-logged.
- **`PasswordHash varchar(255)`** future-proof for bcrypt (60) / argon2id (96).
- **Audit columns (v0.3):** `CreatedAt, UpdatedAt` only. To know "who created this account", query `AuditLog WHERE EntityType='StaffAccount' AND EntityId=@id AND Action='CREATE'`.
- **Permission lookup:** runtime check = `SELECT 1 FROM StaffAccountPermission WHERE StaffAccountId = @id AND PermissionId = @permId`. Cached per session.

#### 5.2.5 `StaffAccountPermission` (junction — THE permission table)

- **What:** Direct M:N assignment: account ↔ permission.
- **Why exists:** Only table that determines effective permissions at runtime.
- **PK:** composite `(StaffAccountId, PermissionId)`.
- **Population workflow:**
  1. Owner creates StaffAccount + picks Role from dropdown
  2. App seeder code maps role code → default permission set
  3. App INSERTs one row per default permission
  4. Owner customizes per-account via UI checkboxes
- **No `IsGranted` flag** — assignment is binary: row exists = granted; row missing = not granted.
- **Audit (v0.3):** `CreatedAt` only. Each INSERT/DELETE writes an AuditLog row with action 'GRANT_PERMISSION' / 'REVOKE_PERMISSION'.

### 5.3 Runtime permission resolution

Single query — see §5.2.4 above. Cache per session, invalidate on permission change.

### 5.4 Default permission seeding (app-layer)

When account is created, app code applies defaults for the chosen role:

```
function createStaffAccount(input):
  account = INSERT StaffAccount (..., RoleId = input.RoleId, ...)
  logAudit('StaffAccount', account.Id, 'CREATE', currentUser, ...)

  defaults = RoleDefaults.getPermissionCodesFor(input.RoleId)
  for code in defaults:
    permId = lookupPermissionId(code)
    INSERT StaffAccountPermission (account.Id, permId)
    logAudit('StaffAccountPermission', null, 'GRANT_PERMISSION', currentUser, summary='Granted ' + code)

  return account
```

`RoleDefaults` is a static map in code, version-controlled with the migration that seeds Permission rows.

---

## 6. Area B — Restaurant Setup / Spatial

### 6.1 Scope

Conceptual ERD §2.1.B has **3 strong entities** (Counter, Area, Table) forming a linear 1:N:N hierarchy. Logical ERD keeps the same 3 entities; no junctions in this area (the M:N "Area menu-shows Categories" relationship is deferred to Area C when Category is introduced).

**Naming note:** Table name `Table` matches Conceptual ERD business term. "Table" is a SQL Server reserved keyword — DDL and raw SQL must bracket as `[Table]`. EF Core / Dapper / modern ORMs handle this transparently. The dbml file declares it as `Table "Table" { ... }` (quoted) so dbdiagram parser doesn't confuse the keyword.

**Polling:** `Table.Status` changes frequently (every Ticket open/close) → `UpdatedAt` used as poll cursor for Floor Plan UI. Counter and Area are master data, rarely changed → no polling needed.

**Cross-area dependencies unblocked:** Area A's `StaffAccountCounterAccess` was dropped in v0.4 so Area A no longer needs Counter. Area B is now fully foundational (only depends on Area A's `AuditLog` indirectly via the universal audit contract).

### 6.2 Tables — per-table rationale

#### 6.2.1 `Counter` (strong, master)

- **What:** Top of spatial hierarchy. The service station / quầy.
- **Why exists:** Glossary §3.2 + §38. Login context — every operational user picks a Counter at login.
- **Cross-area refs (incoming):**
  - Area B: Area belongs to Counter (1:N)
  - Area E: CashDrawerSession opens at Counter; Cashier counters revenue per Counter
  - Area I: AI EOD Summary can be scoped per Counter (RefCounterId)
- **`Name` UNIQUE** — no duplicate counter names per restaurant.
- **F2 ref `RESCOUNTER`** — trimmed: dropped multi-language NAME1/2, ROWVERSION.
- **No polling cursor use** — master data, rarely changes.

#### 6.2.2 `Area` (strong, master)

- **What:** Khu vực within a Counter, groups Tables that share a service area (e.g. "Phòng VIP", "Tầng 2", "Sân Vườn").
- **Why exists:** Glossary §3.2.
- **`CounterId` mandatory FK** — every Area belongs to exactly 1 Counter.
- **Flat list within Counter** — no parent_id self-ref (unlike F2 RESAREA's REA_PARENTID + PATH/LEVEL). RPOM Area is intentionally flat.
- **F2 ref `RESAREA`** — heavily trimmed: dropped parent self-ref, Path/Level denorm, Image BLOB, ORG/RBT/MapNumber/AreaSize. Dropped MenuPath denormalized string — will use junction table `AreaMenuCategory` in Area C instead.
- **Index `(CounterId, IsActive)`** — for "show me active areas in counter X" queries (Counter Selection screen).

#### 6.2.3 `Table` (strong, master + status state)

- **What:** Physical dining table within an Area.
- **Why exists:** Glossary §3.3.
- **`AreaId` mandatory FK** — every Table belongs to exactly 1 Area.
- **`Code` business identifier** UNIQUE within Area (e.g. "T01", "VIP1", "S5"). Owner-defined, used for printing on receipts and Floor Plan labels.
- **`SeatCount`** default 1.
- **`Status varchar(20)`** — `AVAILABLE` | `OCCUPIED`. State is stored (not derived) for polling efficiency. App/trigger updates Status + UpdatedAt in same transaction as Ticket state change.
- **`RESERVED` state NOT stored** — computed at Floor Plan render time by joining Reservation table where BOOKED + target_time within HOLDING window. Avoids dual sources of truth.
- **`UpdatedAt` = POLL CURSOR** for Floor Plan UI.
- **Indexes:**
  - `(AreaId, UpdatedAt)` — primary Floor Plan polling query
  - UNIQUE `(AreaId, Code)` — code uniqueness within area
- **F2 ref `RESTABLE`** — heavily trimmed: dropped TableType, Layer/Coords/Border/Width/Height/Inclination (no free-form floor plan in v1), MapNumber, ColorRGB, IsSmoking/IsWindow, Image BLOB, TransparentFlag.

#### 6.2.4 `TableLock` (operational, server-enforced)

- **What:** Per-table pessimistic operation lock. At most 1 row per table, 0 or 1 staff member holding it.
- **Why exists:** Prevents two cashiers from writing to the same table concurrently. Optimistic concurrency wouldn't help — AddCartItem inserts new rows (no row to conflict on).
- **`TableId int PK, FK→Table ON DELETE CASCADE`** — one lock per table.
- **`StaffAccountId int FK→StaffAccount`** — who holds the lock.
- **`StaffName varchar(150)`** — denorm for display ("đang thao tác bởi X").
- **`AcquiredAt timestamp(3)`** — when lock was first claimed.
- **`LastHeartbeatAt timestamp(3)`** — last activity; TTL = 60s. Stale when `LastHeartbeatAt + 60s < now`.
- **Behavior:** Acquire is idempotent (free/mine/stale→claim; another's live→409). Release is no-op if not mine. Guard (`ITableOperationGuard`) called at top of every write handler.
- **No FK from Ticket** — lock is per-table, not per-ticket. Multiple tickets can be open on a locked table (split bill).
- **Indexes:** PK `(TableId)` — all queries are by table.

### 6.3 Floor Plan polling pattern

Frontend timer (2-3s) queries:

```
GET /api/floorplan?counterId=4&updatedSince=2026-05-31T10:00:00.123
```

Backend executes:

```sql
SELECT dt.Id, dt.AreaId, dt.Code, dt.SeatCount, dt.Status, dt.UpdatedAt
FROM Table dt
JOIN Area a ON a.Id = dt.AreaId
WHERE a.CounterId = @counterId
  AND dt.IsActive = 1
  AND a.IsActive = 1
  AND dt.UpdatedAt > @updatedSince
ORDER BY dt.UpdatedAt ASC;
```

Returns only changed rows; client merges into floor plan state.

For **first load** (no `updatedSince`), client fetches all active tables + areas + counter info in one call (separate endpoint or `updatedSince=epoch`).

### 6.4 Status transition flow

| Event | Table.Status before | After | Trigger |
|---|---|---|---|
| Ticket opens at this table | AVAILABLE | OCCUPIED | Ticket INSERT |
| Ticket closes (paid) | OCCUPIED | AVAILABLE | Ticket UPDATE Status=CLOSED |
| Ticket cancels | OCCUPIED | AVAILABLE | Ticket UPDATE Status=CANCELLED |
| Reservation HOLDING window active | (no change) | (no change — RESERVED computed at render) | n/a |
| Manager closes table for cleaning *(v2)* | AVAILABLE | CLEANING | Manual action (not in v1) |

App-layer (or DB trigger) responsibility: every Ticket state change that affects a Table MUST also update `Table.Status` and `Table.UpdatedAt` in the same transaction, and write an AuditLog row with action `STATUS_CHANGE`.

### 6.5 Open items deferred

| # | Item | Defer to |
|---|---|---|
| B-1 | `AreaMenuCategory` junction (M:N Area ↔ Category) | Area C (when Category defined) |
| B-2 | Conditional Floor Plan layout coords (X, Y, shape) | v2 — out of v1 capstone scope |
| B-3 | Table merging (1 ticket spans multiple tables) | Area E (Ticket-Table M:N junction) |
| B-4 | `CLEANING` status | v2 |

### 6.6 Cross-area dependencies

| Reference | Resolved by |
|---|---|
| Area C: AreaMenuCategory junction (Area × Category) | Area C |
| Area E: Ticket references Table | Area E (FK TableId on Ticket) |
| Area F: Reservation references Table | Area F (FK TableId on Reservation) |

---

## 7. Area C — Menu & Catalog *(v0.7 major refactor + v0.8 pricing refactor)*

### 7.1 Scope

Conceptual ERD §2.1.C has **5 strong entities** (Category, Item, ChoiceCategory, PriceTable, PriceTableEntry — the last became PriceEntry under PriceVariant in v0.8). v0.7+v0.8 Logical ERD adds:

- **`Uom`** — foundational lookup; shared with Areas E and H
- **`SetMenu`** — 1:1 specialization on Item; existence marks Item as SET_MENU
- **`PriceVariant`** *(NEW v0.8)* — "cột giá" child of PriceTable, holds applicability conditions
- **5 junctions** — `ItemCategory` (unified main+sub), `SetMenuDetail` (merged components + choice categories with DetailType discriminator), `Modifier` (modifier-as-Item junction), `AreaMenuCategory` (resolves Area B's defer), `PriceVariantArea` (variant area applicability)

Total: **1 lookup + 7 strong + 5 junctions = 13 tables**.

Hub entity: **Item** (universal master for ALL restaurant items — referenced by Areas C, D, E, H, I).

Realtime UI: **none** (all master data) — no polling cursor use; UpdatedAt is audit only.

### Key design principles in v0.7 / v0.8

| Principle | Implementation |
|---|---|
| Item is universal master for ALL restaurant items (hàng bán, NVL, future: CCDC, CSVC...) | NO `ItemType` or kind enum on Item |
| Item kind = explicit Item flags *(v0.9)* | `Item.IsStockable` + `Item.HasRecipe` are source of truth — Owner sets per item; Category tree is purely organizational |
| Unified Item ↔ Category relationship | `ItemCategory` junction with `IsMain bool` (replaces Item.MainCategoryId + ItemSubCategory) |
| SET_MENU = specialization aspect | `SetMenu` 1:1 table (PK=FK=ItemId); existence marks Item as SET_MENU |
| Components + ChoiceCategories merged | `SetMenuDetail` with `DetailType` discriminator (COMPONENT \| CHOICE_CATEGORY) — unified DisplayOrder for UI |
| Modifier IS an Item (F2 pattern) | `Modifier` junction (renamed v0.10 from `ChoiceCategoryItem`) holds extra price per (ChoiceCategory, Item); no standalone modifier entity |
| Pricing is 2-level: strategy + variant *(v0.8)* | `PriceTable` (strategy header, no conditions) → owns 1..N `PriceVariant` ("cột giá" with conditions) → each variant has its own `PriceEntry` rows |
| F2 grid UX preserved with normalized backend *(v0.8)* | UI pivots `PriceEntry` rows into grid (rows=Items, columns=Variants, cells=Price) matching F2's familiar layout; backend stores normalized rows |

### 7.2 Tables — per-table rationale

#### 7.2.1 `Uom` (lookup, foundational)

- **What:** Unit of Measurement lookup.
- **Why exists:** Glossary §3.21. Foundational lookup needed by Item and downstream Areas E + H.
- **Owner-editable** via FE-10 ("Manage units of measurement").
- **Per-item conversion** (not global) — handled by `ItemUomConversion` in Area H. The same "chai" can mean 750ml for fish sauce vs 330ml for beer.
- **F2 ref `PUBUOM`** — kept simple, dropped multi-language NAME1/2.

#### 7.2.2 `Category` (strong, tree)

- **What:** Tree of categories for ALL restaurant items. **Purely organizational** — no discriminator field on the row.
- **Why exists:** Glossary §3.5.
- **Self-ref `ParentId`** nullable; null for root.
- **`Path varchar(500)` + `Level smallint`** — denormalized cache for fast tree queries:
  - Descendants of X: `WHERE Path LIKE CAST(X.Id AS varchar) + ';%'`
  - Ancestors of Y: walk Path tokens
  - Roots: `WHERE Level = 0`
- **App/trigger MUST maintain** Path + Level on INSERT and ParentId UPDATE.
- **v0.9 simplification:** Dropped `RootKind` discriminator and `IsMaterialRoot bit`. Item kind logic moved to explicit `Item.IsStockable` + `Item.HasRecipe` flags.
- **v1 seeds 2 roots:** "Hàng bán" + "Nguyên vật liệu". Application code references these roots by canonical `Code` strings — `"HANG_BAN"` and `"NGUYEN_VAT_LIEU"`. The `ListCategories` query exposes `?rootCode=<code>` returning the subtree via `Path StartsWith` (semicolon-terminated path). FE never hardcodes IDs. Owner can rename display Name without breaking code; renaming `Code` is reserved (would require code update on consumers).

#### 7.2.3 `Item` (strong, master, HUB — UNIVERSAL)

- **What:** Universal master for ALL restaurant items — sellable goods, raw ingredients, future scopes (tools, facilities, uniforms...).
- **Why exists:** Hub of Areas C, D, E, H, I.
- **NO `ItemType` field** *(removed v0.7)* — kind concerns separated from structural concerns.
- **NO `MainCategoryId` field** *(removed v0.7)* — main category is now an `ItemCategory` row with `IsMain = true`.
- **NO SET_MENU marker** *(handled via SetMenu 1:1 table)* — existence of SetMenu row marks Item as SET_MENU.
- **`BaseUomId`** mandatory FK to Uom; alternative units via `ItemUomConversion` in Area H.
- **`IsStockable bit`** *(NEW v0.9)* — Owner sets explicitly. `true` → Item has an `ItemStock` row + StockMovement ledger entries; `false` → no stock tracking. Source of truth for Area H stockable logic.
- **`HasRecipe bit`** — Owner sets explicitly. `true` → consumption deducts materials via this Item's `BomLine`; `false` → consumption deducts this Item directly (only meaningful if `IsStockable=true`).
- **`LowStockThreshold`** nullable — alert threshold in base UoM. Only meaningful when `IsStockable=true`.
- **Heavily trimmed from F2 `PUBITEMS`** (~80 cols → 12 cols): dropped accounting, multi-currency, multi-warehouse, lot/serial, manufacturing, excise/import/export tax, cost methods.

#### 7.2.4 `ChoiceCategory` (strong, master)

- **What:** Reusable modifier group (e.g. "Loại nước", "Mức độ cay").
- **Why exists:** Glossary §3.7.4.
- **Attached to SET_MENU** via `SetMenuDetail` (DetailType = CHOICE_CATEGORY).
- **Modifier options** are Items linked via `Modifier` junction (modifier-as-Item pattern — v0.7; junction renamed v0.10).
- **`MinChoice / MaxChoice`** — group-level constraint (customer must pick within this range).

#### 7.2.5 `PriceTable` *(v0.8: header-only)*

- **What:** Top-level pricing strategy container.
- **Why exists:** Glossary §3.10. Groups 1..N PriceVariants under a single strategy theme.
- **Fields:** `Code`, `Name`, `Description`, `BeginDate`, `EndDate`, `IsActive`.
- **No applicability conditions** — those moved to child `PriceVariant` rows.
- **Strategy-level switch:** disabling `PriceTable.IsActive` disables all variants under it.
- **Examples:**
  - `PT-2026` — "Chiến lược giá 2026" (chứa V_DEFAULT + V_HAPPY_HOUR + V_VIP)
  - `PT-TET-2026` — "Tết 2026" (chứa V_TET only, BeginDate=2026-01-20 EndDate=2026-02-10)

#### 7.2.6 `PriceVariant` *(NEW v0.8)* — "cột giá" in F2 terms

- **What:** A priced scenario with its own applicability conditions, owned by a parent PriceTable.
- **Why exists:** Replaces F2 PUBSALEPRICEDETAIL's `clPrice1..clPrice50` wide-table antipattern (50 fixed columns) with normalized rows (unlimited variants per PriceTable).
- **Composition:** cannot exist without parent PriceTable. Delete PriceTable → cascade delete variants.
- **Applicability fields** *(refactored per Plan A — see `RPOM_Pricing_Spec.md`)*:
  - `BeginTime / EndTime time` — daily time window (e.g. 14:00–17:00 happy hour). Inclusive/exclusive; NULL = whole day.
  - `DayMask int` — 7-bit day-of-week bitmask (Mon=1, Tue=2, ..., Sun=64). NULL = every day. Replaces the old `DaysOfWeek` CSV.
  - `AppliesToAllAreas boolean` — if false, see `PriceVariantArea` junction.
- **Dropped fields** (vs older versions): `Priority` (replaced by computed `Specificity` = count of non-NULL/non-AllAreas dimensions); variant-level `BeginDate/EndDate` (inherited from parent PriceTable).
- **UNIQUE `(PriceTableId, Code)`** — variant code unique within its parent table.

#### 7.2.7 `PriceEntry` *(renamed from PriceTableEntry)* — associative Item × Variant

- **What:** Item × PriceVariant → Price (with `IsVatIncluded` flag).
- **Why renamed:** FK changed from `PriceTableId` → `PriceVariantId` in v0.8. Each entry now belongs to a specific variant (e.g. Phở Bò has 1 entry in V_DEFAULT with price 50k AND 1 entry in V_HAPPY_HOUR with price 40k).
- **UNIQUE `(PriceVariantId, ItemId)`** — 1 row per (variant, item) combination.
- **UI Grid Pivot:** the PriceTable detail screen displays `PriceEntry` rows as a grid pivot — rows=Items, columns=Variants, cells=Price — matching F2's familiar grid UX. See §7.6 for grid SQL.

#### 7.2.8 `SetMenu` *(NEW v0.7)* — 1:1 specialization on Item

- **What:** 1:1 specialization table marking Item as SET_MENU.
- **Why exists:** Avoids polluting Item with SET_MENU-only fields. Existence of SetMenu row = "this Item is a SET_MENU".
- **PK = FK = ItemId** (no surrogate Id — self-documenting "SetMenu IS an Item aspect").
- **Marker query:** `EXISTS (SELECT 1 FROM SetMenu WHERE ItemId = @id)`.
- **Future SET_MENU-specific fields** (NumberOfCourses, ServingSize, SetMenuKind enum) go here without polluting Item.
- **FK enforcement bonus:** child tables `SetMenuDetail` FK to `SetMenu.ItemId` (not `Item.Id`) → DB-level guarantee "only SET_MENU items can have details".

#### 7.2.9 `ItemCategory` *(renamed + new in v0.7)* — unified Item ↔ Category junction

- **What:** Unified main + sub categorization. Replaces v0.6's `Item.MainCategoryId` FK + `ItemSubCategory` junction.
- **PK:** composite `(ItemId, CategoryId)`.
- **`IsMain boolean`** — exactly 1 row per Item must have `IsMain = true` (primary classification); 0..N rows with `IsMain = false` (sub categories).
- **App-enforced constraint** (DB filtered unique index at Physical): exactly 1 IsMain=true per ItemId.
- **Owner cannot delete the IsMain row** (must replace with another first).
- **Item kind:** v0.9 — driven by explicit `Item.IsStockable + Item.HasRecipe` flags, NOT derived from Category. The IsMain row still identifies the primary Category for UI/menu organization and seeded-root filtering.

#### 7.2.10 `SetMenuDetail` *(merged from 2 in v0.7)* — unified components + choice categories

- **What:** Single table for ALL SET_MENU children (components + choice categories), with `DetailType` discriminator.
- **Why merged:** F2 RESSETMENU pattern + unified `DisplayOrder` lets UI interleave components and choice categories in 1 ordered list (vd "1. Phở chính | 2. Chọn nước | 3. Tráng miệng | 4. Topping").
- **Discriminator semantics:**
  - `DetailType = 'COMPONENT'` → ComponentItemId NOT NULL, ChoiceCategoryId NULL, Quantity + IsFixed NOT NULL
  - `DetailType = 'CHOICE_CATEGORY'` → ChoiceCategoryId NOT NULL, ComponentItemId NULL, Quantity + IsFixed NULL
- **FK to `SetMenu.ItemId`** (not Item.Id) → DB enforces "only SET_MENU items can have details".
- **Main Components don't add price** (BR-35); CHOICE_CATEGORY modifiers can add price via `Modifier.ExtraPrice`.

#### 7.2.11 `Modifier` *(renamed v0.10 from ChoiceCategoryItem)*

- **What:** M:N junction ChoiceCategory ↔ Item. Modifier IS an Item *(per F2 RESCHOICESET pattern)*. Each row represents a modifier option (an Item) within a Choice Category.
- **Why exists:** Same Item can be a modifier option in multiple ChoiceCategories with different extra prices (vd "Thêm bò" = +20k in "Topping Phở", +15k in "Topping Bún").
- **`ExtraPrice decimal(18,2)`** — fixed amount added to SET_MENU price when modifier selected (multiplied by quantity at order time). v0.10: dropped `IsExtraPricePercent` — always fixed amount in v1.
- **`MinPerModifier / MaxPerModifier`** — per-option constraint (validated real-time at order entry).
- **Pure-attribute modifiers** like "Cay nhiều" / "Không hành" are also Items with BasePrice=0, ExtraPrice=0, kept under a "Modifier-only" sub-category.

#### 7.2.12 `AreaMenuCategory` (junction)

- **What:** Which Categories appear in POS menu for which Area.
- **Why exists:** Resolves Area B's M:N "Area menu-shows Categories" + replaces F2's denormalized MENUPATH varchar field.
- **Tree resolution:** including a parent Category implicitly includes all descendants (Glossary §191). POS join logic: visible Items are those whose Category (main or sub via ItemCategory) is in this junction OR descends from a Category in this junction (via Category.Path).

#### 7.2.13 `PriceVariantArea` *(renamed from PriceTableArea in v0.8)*

- **What:** Junction PriceVariant ↔ Area for area-specific variant applicability.
- **Why exists:** Glossary §3.10 — "by area (e.g., VIP room has different prices)".
- **Only meaningful when** `PriceVariant.AppliesToAllAreas = false`.
- **Example:** V_VIP variant (AppliesToAllAreas=false) + this junction pointing to VIP Area → V_VIP applies only when ordering from VIP Area.

### 7.3 Stockable rule recap *(v0.9: explicit Item flags)*

The stockable + recipe behavior of an Item is determined by **2 explicit Item flags** that Owner sets per item:

| `IsStockable` | `HasRecipe` | Behavior | Typical example |
|---|---|---|---|
| ✅ true | ❌ false | Physical stock-tracked item; sold directly deducts ItemStock | Coca lon, Bò viên ingredient |
| ❌ false | ✅ true | Cooked-on-demand; sold deducts materials via this Item's BomLine | Phở Bò, món xào |
| ✅ true | ✅ true | Batch-prepared (rare); has stock AND BOM | Nước dùng nấu sẵn lưu kho |
| ❌ false | ❌ false | Non-physical / service; no stock, no deduction | Phí phục vụ (defer if not used v1) |

Category tree provides **organization only**, not classification logic. When code needs "all items under Hàng bán root" or "all items under Nguyên vật liệu root", it uses seeded root Category Ids (see §7.2.2).

### 7.4 Tree path maintenance (Category)

App or DB trigger MUST maintain `Path + Level` consistently:

```
On Category INSERT:
  IF ParentId IS NULL:
    Path = CAST(Id AS varchar)
    Level = 0
  ELSE:
    parent = SELECT Path, Level FROM Category WHERE Id = NEW.ParentId
    Path = parent.Path + ';' + CAST(NEW.Id AS varchar)
    Level = parent.Level + 1

On Category UPDATE (ParentId changed):
  rebuild Path + Level for THIS row
  AND cascade rebuild for ALL descendants
  (descendant matched by old Path prefix)
```

This is fragile in raw SQL — implement in app layer (repository pattern) with full descendant rebuild in same transaction. Cover with audit log + tests.

### 7.5 POS menu resolution (combining AreaMenuCategory + Category.Path)

For a customer at a Table in Area `A`, the visible POS menu Items are:

```sql
DECLARE @visibleCategoryIds TABLE (CategoryId int)

-- Step 1: collect categories explicitly attached to Area A + all descendants
INSERT INTO @visibleCategoryIds
SELECT c.Id
FROM Category c
WHERE c.IsActive = 1
  AND EXISTS (
    SELECT 1 FROM AreaMenuCategory amc
    JOIN Category root ON root.Id = amc.CategoryId
    WHERE amc.AreaId = @areaId
      AND (
        c.Id = root.Id
        OR c.Path LIKE root.Path + ';%'
      )
  )

-- Step 2: select items whose ANY category (main or sub) is visible
-- v0.7: unified through ItemCategory junction
SELECT DISTINCT i.*
FROM Item i
WHERE i.IsActive = 1
  AND EXISTS (
    SELECT 1 FROM ItemCategory ic
    WHERE ic.ItemId = i.Id
      AND ic.CategoryId IN (SELECT CategoryId FROM @visibleCategoryIds)
  )
```

### 7.6 Active price resolution *(refactored per Plan A — see `RPOM_Pricing_Spec.md`)*

#### 7.6.1 Get price for an Item at a Counter/Area, now

Canonical algorithm + full SQL CTE: **`docs/RPOM_Pricing_Spec.md` §13.1**. Short form:

```text
1. Filter active PriceTable (date window) + active PriceVariant.
2. Filter variants matching the request context:
   - TimeMatch:  BeginTime IS NULL OR (BeginTime <= @time AND @time < EndTime)
   - DayMatch:   DayMask   IS NULL OR ((DayMask & dayBit(@today)) != 0)
   - AreaMatch:  AppliesToAllAreas = true
                 OR EXISTS PriceVariantArea(variantId, @areaId)
3. INNER JOIN PriceEntry to drop variants that don't price this item.
4. ROW_NUMBER PARTITION BY ItemId ORDER BY specificity DESC, CreatedAt DESC
   → pick rn=1.

specificity = (BeginTime|EndTime IS NOT NULL ? 1 : 0)
            + (DayMask IS NOT NULL ? 1 : 0)
            + (AppliesToAllAreas = false ? 1 : 0)
```

The save-time validator (`OverlapChecker`) guarantees no two variants share the top specificity for any context, so the winner is always unique. Implementation: `src/Rpom.Application/PriceVariants/Shared/OverlapChecker.cs`.

#### 7.6.2 Multi-variant example for a restaurant

Single PriceTable `PT-2026 "Chiến lược giá 2026"` (BeginDate 2026-01-01, EndDate 2026-12-31) owns 4 PriceVariants:

| Variant | Specificity | Conditions |
|---|---|---|
| V_DEFAULT  | 0 | no conditions, AppliesToAllAreas=true |
| V_HAPPY_HOUR | 2 | BeginTime=14:00, EndTime=17:00, DayMask=31 (Mon-Fri) |
| V_WEEKEND_DINNER | 2 | BeginTime=18:00, EndTime=23:00, DayMask=96 (Sat+Sun) |
| V_VIP | 1 | AppliesToAllAreas=false + PriceVariantArea row pointing to VIP Area |

Plus a separate PriceTable `PT-TET-2026` (BeginDate 2026-01-20, EndDate 2026-02-10) with 1 variant:

| Variant | Specificity | Conditions |
|---|---|---|
| V_TET | 0 | inherits parent date window (Tết only) |

**Result by query context** *(`PT-TET-2026` only active during Tết window — Owner toggles `PT-2026.IsActive=false` when activating Tết)*:

| Context | Matched variants | Winner | Source |
|---|---|---|---|
| Tuesday 15:30, normal area | V_DEFAULT(0), V_HAPPY_HOUR(2) | V_HAPPY_HOUR | spec 2 > 0 |
| Tuesday 15:30, VIP area | V_DEFAULT(0), V_HAPPY_HOUR(2), V_VIP(1) | V_HAPPY_HOUR | spec 2 highest |
| Saturday 20:00, normal area | V_DEFAULT(0), V_WEEKEND_DINNER(2) | V_WEEKEND_DINNER | spec 2 > 0 |
| Sunday 12:00, 2026-01-25, normal area | V_TET(0) only — PT-2026 inactive during Tết | V_TET | only active table |

### 7.6.b Grid pivot for PriceTable detail UI

The Owner-facing PriceTable detail screen displays a grid with Items as rows and PriceVariants as columns. Backend can return flat rows; frontend pivots:

```sql
-- API: GET /api/pricetables/{priceTableId}/grid
SELECT
  i.Id           AS ItemId,
  i.Code         AS ItemCode,
  i.Name         AS ItemName,
  pv.Id          AS VariantId,
  pv.Code        AS VariantCode,
  pv.Name        AS VariantName,
  pe.Price       AS Price,
  pe.IsVatIncluded
FROM PriceVariant pv
LEFT JOIN PriceEntry pe ON pe.PriceVariantId = pv.Id
LEFT JOIN Item       i  ON i.Id = pe.ItemId AND i.IsActive = 1
WHERE pv.PriceTableId = @priceTableId
  AND pv.IsActive = 1
ORDER BY i.Code, pv.CreatedAt DESC;
```

Frontend groups by `ItemId` → builds row, then by `VariantId` → builds cells. Empty cell = no `PriceEntry` row for that (Item, Variant) combo (Item is not priced under that variant).

### 7.7 Cross-area dependencies

| Reference | Resolved by |
|---|---|
| `AreaMenuCategory.AreaId` → `Area.Id` (Area B) | Area B ✓ |
| `PriceVariantArea.AreaId` → `Area.Id` (Area B) | Area B ✓ |
| Area D: Item → KitchenStation routing (M:N junction) | Area D |
| Area E: `CartItem.ItemId`, `OrderItem.ItemId` → `Item.Id` | Area E |
| Area E: `CartItem.UomId`, `OrderItem.UomId` → `Uom.Id` | Area E |
| Area H: `ItemUomConversion.FromUomId`, `ToUomId` → `Uom.Id` | Area H |
| Area H: `BomLine.UomId` → `Uom.Id` | Area H |
| Area H: `ItemStock.ItemId` → `Item.Id` | Area H |
| Area H: `BomLine.ParentItemId`, `MaterialItemId` → `Item.Id` | Area H |

### 7.8 Open items deferred to Physical

| # | Item | Decision needed at Physical |
|---|---|---|
| C-1 | Category.Path maintenance: app or trigger? | App-layer recommended for testability |
| C-2 | Performance of `Category.Path LIKE '...;%'` at scale | Add filtered index on Path; consider hierarchyid in v2 |
| C-3 | Cascade behavior on Category delete with descendants | RESTRICT + UI block; force user to move children first |
| C-4 | Cascade on Item delete | RESTRICT (Items with OrderItem history MUST NOT be deleted; only IsActive=false) |
| C-5 | Enforce "exactly 1 ItemCategory row per Item with IsMain=true" | Filtered unique index `WHERE IsMain = 1`; app-layer also validates |
| C-6 | SetMenuDetail XOR constraint between ComponentItemId and ChoiceCategoryId | CHECK constraint at Physical based on DetailType discriminator |
| C-7 | `Path varchar(500)` — sufficient for max depth? | Capstone scope max depth ~5, safe; tighten to varchar(200) at Physical if needed |
| C-8 | Day-of-week storage on PriceVariant | **Resolved** — `DayMask int` 7-bit bitmask (Mon=1..Sun=64); BE uses bitwise AND (O(1)). `DiscountPolicy.DaysOfWeek` stays as CSV (different aggregate, lower throughput). |
| C-9 | Overlap detection on PriceVariants within a PriceTable | **Resolved** — app-layer validator `OverlapChecker` rejects 2 variants with same specificity + 3-dim overlap (Time × Day × Area) at save time. Not enforced at DB. See `RPOM_Pricing_Spec.md` §7. |
| C-10 | Cascade behavior: delete PriceTable should cascade to PriceVariant → PriceEntry / PriceVariantArea | `ON DELETE CASCADE` at Physical (safe — strategy delete is rare and intentional) |

---

## 8. Area D — Operational Config

### 8.1 Scope

Conceptual ERD §2.1.D has **4 strong entities** (Shift, KitchenStation, Printer, DiscountPolicy). Logical ERD adds:

- **`DiscountPolicyCondition`** — child of DiscountPolicy (resolved from Conceptual §2.3 sub-detail defer)
- *(v0.15 dropped: `ItemKitchenRouting` junction — kitchen routing simplified to direct FK `Item.KitchenStationId` in Area C)*

Total: **4 strong + 1 sub-detail = 5 tables**.

Realtime UI: **none** (all master/config) — no polling cursor use; UpdatedAt is audit only.

### 8.2 Tables — per-table rationale

#### 8.2.1 `Shift` (strong, master)

- **What:** Work shift time-window definition. Glossary §3.13.
- **Why exists:** Cashier must "open" a shift instance (Area E `CashDrawerSession`) before processing payments; staff scheduling (Area G) assigns shifts to staff.
- **`BeginTime / EndTime time`** — daily window. If EndTime < BeginTime → set `IsNextDay = true` (vd ca đêm 22:00 → 06:00).
- **Referenced by:** Area E (`CashDrawerSession`, `Ticket.ShiftId`); Area G (`ScheduleAssignment`, `StaffWeeklyShiftPreference`).
- **F2 ref `RESSHIFT`** — trimmed: dropped multi-language NAME1/NAME2, ROWVERSION.

#### 8.2.2 `KitchenStation` (strong, master)

- **What:** Sub-kitchen (Bếp con) where specific Items are prepared. Glossary §3.7.6.
- **Why exists:** Items routed to stations per Area; KDS shows orders per station.
- **Examples:** Bếp Nóng, Bếp Lạnh, Bar.
- **F2 ref `RESKITCHEN`** — heavily trimmed: extracted printer fields into separate `Printer` table. F2 conflates 1 kitchen = 1 printer; RPOM allows 0..N Printers per KitchenStation.

#### 8.2.3 `Printer` (strong, master) — *separated from KitchenStation*

- **What:** Physical printer. Glossary §3.14.
- **Why separated from KitchenStation:** Allows multiple printers per station (primary + backup, vd) and supports CASHIER printers (bill receipts, VAT invoices).
- **XOR assignment** via nullable FKs + Type discriminator:
  - `Type = 'KITCHEN'` → `KitchenStationId NOT NULL`, `CounterId NULL`
  - `Type = 'CASHIER'` → `CounterId NOT NULL`, `KitchenStationId NULL`
- **`PrinterName`** = OS-level printer share name (Windows network printer).
- **`PrintCopy`** = number of copies per job (default 1).
- **Open item C-3 from Area A resolved here:** Printer XOR Kitchen/Cashier handled via nullable FKs + Type field; app-layer enforces.

#### 8.2.4 `DiscountPolicy` (strong, master)

- **What:** Discount rule with applicability conditions. Glossary §3.16.
- **`DiscountType` discriminator** = `'TICKET_THRESHOLD'` | `'QUANTITY_ITEM'`. Determines which fields in child `DiscountPolicyCondition` are used.
- **`IsAutoApply`** — system applies automatically (true) vs cashier manually picks (false). BR-08 + BR-09 (Glossary).
- **`DaysOfWeek varchar(20)`** — comma-separated 1=Mon..7=Sun; NULL = all days. Per Glossary §3.16.3.
- **BR-09:** no ad-hoc cashier discount — all discounts MUST come from a policy. Manual compensation requires Owner to pre-create a policy.

#### 8.2.5 `DiscountPolicyCondition` (sub-detail)

- **What:** Condition rows for a parent DiscountPolicy. Multiple rows per policy support **tiered discounts**.
- **Why exists:** Resolves Conceptual §2.3 sub-detail defer.
- **Field usage by parent's DiscountType** (app-enforced):

| Parent.DiscountType | `ThresholdAmount` | `ItemId` | `QuantityThreshold` |
|---|---|---|---|
| `TICKET_THRESHOLD` | required | NULL | NULL |
| `QUANTITY_ITEM` | NULL | required | required |

- **`AreaId`** is always optional (NULL = all Areas) regardless of type.
- **`ApplyType varchar(10)`** = `'PERCENT'` (0-100) | `'FIXED'` (VND amount).
- **Tiered example** (TICKET_THRESHOLD policy):
  - Row 1: threshold=300k → PERCENT 5
  - Row 2: threshold=500k → PERCENT 10
  - Row 3: threshold=1M → FIXED 200k
  - Highest matching threshold wins (`DiscountEvaluator.Evaluate` — pure function, no DB).

#### 8.2.6 Discount Application on Ticket

`Ticket.DiscountPolicyId` nullable FK → `DiscountPolicy.Id` (SET NULL on policy delete — RESTRICT in app: can't delete a policy referenced by any ticket).

**PERCENT mode:** `Ticket.DiscountPercent` set for TICKET_THRESHOLD; `OrderItem.LineDiscountPercent` set for QUANTITY_ITEM. `TicketRecomputeService` copies `Ticket.DiscountPercent` → each `OrderItem.TicketDiscountPercent` and runs `PricingCalculator.ComputeLine`.

**FIXED mode:** The fixed amount is distributed proportionally by `OrderItem.LineSubtotal` across affected lines. All but the last use `ROUND(Amount × LineSubtotal/Total, 2)`. The last line absorbs rounding: `Amount − Σ previous`. Distribution amounts are passed through `LinePricingInput.ForcedLineDiscountAmount` / `ForcedTicketDiscountAmount` — `ComputeLine` skips the percent calculation and uses them directly.

**1-cấp rule:** Per line, `|LineDiscount| >= |TicketDiscount| → Line wins; else Ticket wins`. One is always zero.

**Auto-apply in SendOrder:** After first recompute, `TryAutoApplyDiscountAsync` loads all `IsAutoApply=true` policies, evaluates each, picks best match (highest DiscountValue across all policies), applies, and recomputes again.

#### 8.2.7 *(removed v0.15)* — Kitchen routing simplified

The `ItemKitchenRouting` junction was removed. Kitchen routing is now a direct FK on Item:
- `Item.KitchenStationId` nullable FK → `KitchenStation`
- Same Item routes to same kitchen regardless of which Area it's ordered from
- Order entry: `OrderItem.KitchenStationId` is snapshot of `Item.KitchenStationId` at SEND time
- NULL on Item means item doesn't go to kitchen (raw ingredients, services, SET_MENU containers, ready-to-sell shelf items)
- Per-Area routing scope considered over-engineering for capstone v1 (typical SME restaurant has 1-3 kitchens total). Defer per-Area routing to v2 if needed.

### 8.3 Open items deferred to Physical

| # | Item | Decision needed at Physical |
|---|---|---|
| D-1 | Printer XOR constraint at DB level | CHECK constraint: `(Type='KITCHEN' AND KitchenStationId IS NOT NULL AND CounterId IS NULL) OR (Type='CASHIER' AND CounterId IS NOT NULL AND KitchenStationId IS NULL)` |
| D-2 | DiscountPolicyCondition nullable field validation | CHECK constraint based on parent.DiscountType; alternative: app-layer only |
| D-3 | Cascade delete DiscountPolicy → DiscountPolicyCondition | `ON DELETE CASCADE` (children belong exclusively to parent) |
| D-4 | Cascade on Item or KitchenStation delete (Item.KitchenStationId FK) | `ON DELETE SET NULL` on KitchenStation delete (vd if Owner removes a kitchen, Items reassign required); `RESTRICT` on Item delete via soft delete pattern |
| D-5 | Index strategy on DiscountPolicyCondition.ItemId for QUANTITY_ITEM lookup at payment time | Already filtered index `WHERE ItemId IS NOT NULL` |

### 8.4 Cross-area dependencies

| Reference | Resolved by |
|---|---|
| `Printer.CounterId` → `Counter.Id` (Area B) | Area B ✓ |
| `DiscountPolicyCondition.ItemId` → `Item.Id` (Area C) | Area C ✓ |
| `DiscountPolicyCondition.AreaId` → `Area.Id` (Area B) | Area B ✓ |
| `Item.KitchenStationId` → `KitchenStation.Id` (Area D) | v0.15 direct FK ✓ |
| Area E: `CashDrawerSession.ShiftId`, `Ticket.ShiftId` → `Shift.Id` | Area E |
| Area E: `OrderItem.KitchenStationId` → `KitchenStation.Id` | Area E |
| Area E: `Ticket.DiscountPolicyId` (applied policy) → `DiscountPolicy.Id` | Area E |
| Area G: `ScheduleAssignment.ShiftId` → `Shift.Id` | Area G |
| Area G: `StaffWeeklyShiftPreference.ShiftId` → `Shift.Id` | Area G |

---

## 9. Area E — Sales Transaction / Operations Core

### 9.1 Scope

Conceptual ERD §2.1.E has **6 strong entities** (Ticket, Order, CartItem, OrderItem, TicketPaymentDetail, CashDrawerSession). Logical ERD adds:

- **3 lookups:** `PaymentMethod`, `CancellationReason`, `Denomination`
- **5 sub-detail / spec / aggregate:** `CartItemDetail` (SET_MENU picks in cart), `OrderItemDetail` (SET_MENU picks after send), `CashDrawerCashCount` (denomination breakdown), `TicketItemSum` (pre-aggregated bill display — F2 pattern v0.14), `EInvoice` (1:1 spec of Ticket)

Total: **6 strong + 5 sub-detail/spec/aggregate + 3 lookup = 14 tables**. **Biggest area in the schema.**

Hub: **Ticket** — referenced by Order, TicketPaymentDetail, EInvoice (1:1), Reservation (Area F seating), AI Notification scope (Area I).

### 9.2 Realtime UI strategy (poll cursors + concurrency)

| Table | `UpdatedAt` poll cursor for | `Version int`? |
|---|---|---|
| Ticket | POS Ticket Detail + Active Tickets List | ✅ (multi-staff edit risk) |
| Order | Kitchen pending list + Cart sync | — |
| CartItem | QR shared cart sync (multi-device) | — *(last-write-wins per Glossary §QR)* |
| OrderItem | KDS status board | — *(KDS single-writer)* |
| TicketPaymentDetail | Async QR vendor callback updates | — |
| CashDrawerSession | Cashier dashboard | ✅ *(guards open-while-closed race)* |

### 9.3 Tables — per-table rationale

#### 9.3.1 Lookups: `PaymentMethod`, `CancellationReason`, `Denomination`

Standard lookup pattern with Code + Name + DisplayOrder + IsActive + audit. v1 seeds:
- PaymentMethod: CASH, QR *(Card defer v2)*
- CancellationReason: CUS_CHANGE_MIND, OUT_OF_STOCK, WRONG_DISH, FOREIGN_OBJECT, QUALITY, OTHER
- Denomination: 9 VND denominations (500k → 100đ)

#### 9.3.2 `CashDrawerSession` + `CashDrawerCashCount` (cashier work period + cash counting)

- **`CashDrawerSession`** — 1 cashier opens a session at 1 counter for 1 shift definition. Tracks open/close timestamps, OpeningCash (snapshot), ExpectedClosingCash (computed), ActualClosingCash (snapshot), Variance.
- **Constraint:** only 1 session with `Status=OPEN` per Counter (app-enforced; Version int guards race).
- **Variance** is logged in AuditLog but does NOT block close (Glossary §3.13).
- **`CashDrawerCashCount`** — denomination breakdown per phase (OPENING / CLOSING). PK includes Phase so 1 session has 2N rows (N denominations × 2 phases).
- **`Subtotal` denormalized** = Quantity × Denomination.FaceValue at count time. Preserves history if FaceValue changes later.
- **Dropped from F2:** multi-currency, mid-shift handover (OBJ_TO), HoldCash (cash kept at counter for next shift). All defer v2.

#### 9.3.3 `Ticket` (hub, ~25 cols trimmed from F2's ~70)

- **Spatial denormalization:** `AreaId`, `CounterId` denormalized from `Table → Area → Counter` for fast filter queries (vd "tickets in Area X"). App-layer maintains on table transfer.
- **Shift binding:** `CashDrawerSessionId` (active session at counter when ticket opened); `ShiftId` denormalized for reporting.
- **Staff actor FKs only** (`WaiterStaffId`, `ManagerStaffId`) — no name snapshots; AuditLog captures actor names per action.
- **Status:** `OPEN | CLOSED | CANCELLED`. CLOSED and CANCELLED are **hard terminal** — v0.20 removed the reopen flow. To re-emit a bill post-close, open a NEW Ticket.
- **Money fields** (Subtotal, DiscountAmount, ServiceChargeAmount, VatAmount, TotalAmount, PaidAmount, ChangeAmount) — final snapshots at payment time.
- **NextGuest QR:** `GuestQrToken varchar(20)` opaque random; filtered UNIQUE index `WHERE GuestQrToken IS NOT NULL`. Revoked on close or staff regenerates.
- **Version int + UpdatedAt** for multi-staff concurrent edit (waiter add + cashier discount + manager approve).
- **Heavily trimmed from F2 RESTICKET:** dropped multi-currency, customer master (anonymous per Glossary §9), VIP/promo card, hold/hour/tip/refund/retail/rose/invoice flags (separate EInvoice table), 5 tax fields ngoài VAT, POS terminal binding, employee name snapshots (handled by AuditLog), reservation hour billing.

#### 9.3.4 `Order` (batch send to kitchen)

- 1 round of sending to kitchen. A Ticket has multiple Orders (Round 1, Round 2, ...).
- State (v0.20): `DRAFT | SENT | PROCESSING | DONE | DELETED`. PROCESSING/DONE are rollup states from children — app layer bumps `Order.Status` when child OrderItem statuses change. DRAFT → DELETED when order staff removes all dishes OR cashier closes ticket while still DRAFT.
- `OrderNumber` sequential within ticket → UNIQUE `(TicketId, OrderNumber)`.
- Table name "Order" is SQL reserved keyword — quoted in dbml as `Table "Order" { ... }` (same as "Table" in Area B).

#### 9.3.5 `CartItem` (cart line, mutable)

- Line in a DRAFT Order. Mutated as customer adds/removes from cart.
- **Snapshot fields:** `ItemCode`, `ItemName`, `UnitPrice` copied from Item/PriceEntry at add time. Preserves historical accuracy.
- **For SET_MENU Items** → child rows in `CartItemDetail` for picks.
- **QR shared cart:** last-write-wins; UpdatedAt for poll sync between devices; no Version int.
- **On Order DRAFT → SENT:** app creates `OrderItem` rows from `CartItem` and deletes CartItem rows (cart cleared). CartItem table stays small.

#### 9.3.6 `CartItemDetail` (sub-detail of CartItem for SET_MENU)

- Captures which MAIN_COMPONENT kept and which MODIFIER selected for each SET_MENU CartItem.
- `ComponentType varchar(20)` discriminator matches `SetMenuDetail.DetailType` (MAIN_COMPONENT | MODIFIER).
- `ExtraPrice` snapshot from `Modifier.ExtraPrice` at order time.
- For MAIN_COMPONENT picks: ChoiceCategoryId NULL, ExtraPrice 0 (per BR-35).

#### 9.3.7 `OrderItem` (sent line, kitchen-tracked, ~18 cols)

- **Created from CartItem on Order DRAFT → SENT transition.**
- **Snapshots** ItemCode/ItemName/UnitPrice — preserved even if Item renamed/repriced.
- **`KitchenStationId` snapshot** — copied from `Item.KitchenStationId` at SEND time (v0.15). Doesn't auto-update if Owner changes Item's kitchen later. NULL allowed for non-kitchen items (SET_MENU containers, ready-to-sell shelf items).
- **`TicketId` denormalized** from Order.TicketId — fast "all dishes of ticket X" query for KDS + POS Ticket Detail.
- **Kitchen lifecycle:** `PENDING → PROCESSING → READY → DONE`. CANCELLED is reachable **ONLY from PENDING** (typically out-of-stock) — once kitchen has started cooking, the dish CANNOT be cancelled.
- **Damaged-dish refund (v0.20):** when a DONE dish needs to be refunded, create a NEW OrderItem row with **NEGATIVE Quantity**, `OriginalOrderItemId` pointing back to the original DONE row. The refund row runs through its own `PENDING → ... → DONE` lifecycle. Original stays at DONE.
- **LATE state is DERIVED** at read time (PROCESSING + SentAt + WaitingTime > now) — not stored.
- **Per-component sub-lifecycle deferred v2** — for v1, components share parent OrderItem status.

#### 9.3.8 `OrderItemDetail` (sub-detail of OrderItem)

- Mirrors `CartItemDetail` but for SENT state (immutable once parent sent).
- On Order DRAFT → SENT, app copies each CartItemDetail → OrderItemDetail alongside CartItem → OrderItem.

#### 9.3.9 `TicketPaymentDetail` (multi-payment)

- A Ticket can have multiple payment rows (vd 200k cash + 100k QR = 2 rows).
- **Status flow (v0.20):**
  - Cash: `PENDING → SUCCESS` immediate (or `CANCELLED` if cashier voids during entry)
  - QR: `PENDING → SUCCESS` after async vendor callback (or `CANCELLED` on failure or void)
  - `SUCCESS → DELETED` soft-delete by cashier (audit trail preserved; row never physically deleted)
- **`TransactionRef`** = vendor transaction id for QR/Card. Filtered UNIQUE `(TicketId, TransactionRef) WHERE TransactionRef IS NOT NULL` prevents double-callback duplicates.
- **Ticket.PaidAmount = Σ Amount WHERE Status=SUCCESS for this ticket.**

#### 9.3.10 `TicketItemSum` *(v0.14 — F2 RESTICKETITEM_SUM pattern)*

- **What:** Pre-aggregated summary of OrderItem per Ticket. Source of truth for bill display, bill print, and VAT invoice line aggregation.
- **Why exists:** OrderItem for same Item can have multiple rows (multi-round orders + different modifiers). Bill display merges these into "Phở Bò × N" lines for customer readability.
- **Bucket = unique `(TicketId, ItemId, UomId, UnitPrice, DiscountPercent, ChoicePricePerUnit, VatPercent, ServiceChargePercent)`.** Multiple OrderItem rows merge IFF all dimensions match.
- **`ChoicePricePerUnit`** serves as modifier signature — captures pricing impact. Different modifier picks with same extra-price total merge (acceptable for billing; KDS detail tracked separately).
- **`MaxOrderItemId`** = latest contributing OrderItem (for "what changed last" + JOIN back for modifier names if bill needs annotation).
- **`DisplayOrder`** populated from `ROW_NUMBER() OVER (ORDER BY MIN(OrderItem.SentAt))` at recompute time.

**Maintenance — app-layer service `TicketSumRecomputer`:**

Recompute triggers (any mutation calls `recompute(ticketId)` in same transaction):
- OrderItem INSERT / UPDATE / DELETE
- OrderItemDetail INSERT / DELETE
- Ticket.DiscountPolicyId changes (re-distributes line discount %)
- Ticket.ServiceChargePercent / VatPercent changes (rare — at close)

Algorithm (idempotent — naive DELETE + INSERT for capstone scope):

```sql
BEGIN TRAN
  DELETE FROM TicketItemSum WHERE TicketId = @id

  INSERT INTO TicketItemSum (
    TicketId, ItemId, ItemCode, ItemName, UomId,
    UnitPrice, DiscountPercent, ChoicePricePerUnit, VatPercent, ServiceChargePercent,
    TotalQuantity, TotalChoiceAmount, Subtotal, TotalDiscount, TotalVat, TotalAmount,
    MaxOrderItemId, DisplayOrder
  )
  SELECT
    @id,
    od.ItemId, od.ItemCode, od.ItemName, od.UomId,
    od.UnitPrice,
    -- ... distribution + aggregation expressions ...
    SUM(od.Quantity), ...,
    MAX(od.Id),
    ROW_NUMBER() OVER (ORDER BY MIN(od.SentAt))
  FROM OrderItem od
  LEFT JOIN OrderItemDetail odc ON odc.OrderItemId = od.Id
  WHERE od.TicketId = @id AND od.Status != 'CANCELLED'
  GROUP BY od.ItemId, od.ItemCode, od.ItemName, od.UomId,
           od.UnitPrice, -- ... full dimension list ...
COMMIT
```

Per ticket: <20 OrderItem rows → recompute <1ms. Acceptable for v1. Defer v2: incremental delta updates.

**Consistency guarantee:** `TicketSumRecomputer` is the ONLY writer. Repository pattern enforces "any mutation → call recompute in same transaction".

#### 9.3.11 `EInvoice` (1:1 specialization)

- PK = FK = TicketId. Existence of row = customer requested VAT invoice.
- Fields: CustomerName, TaxCode, Address, Email, IssuedAt, ExternalInvoiceNumber.
- **Why separate table** (not nullable cols on Ticket): 95% of tickets don't need e-invoice; future VNPT/MISA/Viettel integration may add many vendor-specific fields better isolated here.
- v1: integration out of scope (Glossary §3.17), just captures the request.

### 9.4 Critical flows

#### 9.4.1 Open ticket → add items → send to kitchen

```
1. Cashier opens CashDrawerSession at Counter (if not already open)
2. Waiter at Table T → INSERT Ticket (TableId, AreaId, CounterId,
   CashDrawerSessionId, ShiftId, WaiterStaffId, Status='OPEN', GuestCount)
3. INSERT Order (TicketId, OrderNumber=1, Status='DRAFT', CreatedByStaffId)
4. INSERT CartItem rows as cart grows (+ CartItemDetail for SET_MENU)
5. Waiter clicks "Gửi bếp":
   - For each CartItem in Order:
     a. Lookup Item.KitchenStationId (v0.15 — no per-Area routing)
     b. INSERT OrderItem (snapshot fields + KitchenStationId)
     c. Copy each CartItemDetail → OrderItemDetail
     d. DELETE the CartItem (cart cleared)
   - UPDATE Order SET Status='SENT', SentAt=now
   - Update Ticket.UpdatedAt + Version for poll/concurrency
6. KDS at each KitchenStation polls OrderItem WHERE KitchenStationId=mine
   AND UpdatedAt > lastSeen → shows new PENDING dishes
```

#### 9.4.2 Cashier processes payment (mixed cash + QR)

```
1. Cashier opens Ticket Detail → clicks "Thanh toán"
2. App computes Subtotal/Discount/ServiceCharge/VAT/TotalAmount snapshot
3. Cashier picks payment: 200k Cash
   → INSERT TicketPaymentDetail (PaymentMethodId=CASH, Amount=200k,
     Status='SUCCESS', ProcessedAt=now, ProcessedByStaffId=cashier)
4. Remaining 100k → QR:
   → INSERT TicketPaymentDetail (PaymentMethodId=QR, Amount=100k,
     Status='INITIATED', ProcessedByStaffId=cashier)
   → Generate QR code via vendor integration; show to customer
   → Customer pays; vendor callback updates row:
     UPDATE TicketPaymentDetail SET Status='SUCCESS',
            ProcessedAt=now, TransactionRef=vendor_tx_id
     WHERE Id=X
5. Cashier confirms; app verifies Σ SUCCESS = TotalAmount:
   - If equal: UPDATE Ticket SET Status='CLOSED', ClosedAt=now,
     PaidAmount=300k, ChangeAmount=0
   - If overpaid in cash: ChangeAmount = excess; cashier gives change
6. If customer requests VAT invoice:
   → INSERT EInvoice (TicketId, CustomerName, TaxCode, Address, Email)
   → Print invoice (or queue for VNPT future integration)
```

#### 9.4.3 Cashier closes shift session

```
1. Cashier clicks "Đóng ca" on dashboard
2. App computes ExpectedClosingCash:
   = OpeningCash
   + Σ TicketPaymentDetail.Amount WHERE Status=SUCCESS
        AND PaymentMethod=CASH
        AND Ticket.CashDrawerSessionId=this
   - Σ Ticket.ChangeAmount WHERE Ticket.CashDrawerSessionId=this
3. Cashier counts physical cash → INSERTs CashDrawerCashCount rows
   for each Denomination (Phase='CLOSING', Quantity, Subtotal)
4. App computes ActualClosingCash = Σ Subtotal for Phase=CLOSING
5. Variance = ActualClosingCash - ExpectedClosingCash
6. UPDATE CashDrawerSession SET ClosedAt=now, Status='CLOSED',
        ExpectedClosingCash, ActualClosingCash, Variance, Version+1
7. AuditLog: action='SHIFT_CLOSED', summary='Variance: -50.000đ'
8. If next cashier wants to open new session at same counter,
   they pick fresh OpeningCash (no auto-rollover from this session).
```

### 9.5 Open items deferred to Physical

| # | Item | Decision needed at Physical |
|---|---|---|
| E-1 | Cascade behavior Order → CartItem/OrderItem | `ON DELETE CASCADE` on CartItem (cart cleared on Order cancel); `RESTRICT` on OrderItem (financial record, never auto-delete) |
| E-2 | Denormalized fields on Ticket — trigger or app-managed? | App-managed via repository pattern; integration tests verify consistency |
| E-3 | `Ticket.GuestQrToken` filtered unique index syntax | `CREATE UNIQUE INDEX UX_Ticket_GuestQrToken ON Ticket(GuestQrToken) WHERE GuestQrToken IS NOT NULL` |
| E-4 | Validation: only 1 CashDrawerSession.Status=OPEN per CounterId | Filtered unique index `WHERE Status='OPEN'` or app-layer + Version int |
| E-5 | CartItem auto-deletion vs archive on SEND | DELETE preferred (table stays small; OrderItem keeps full audit record) |
| E-6 | LATE state computation strategy | Computed view OR app-layer at KDS render time (no stored column) |
| E-7 | Storage: Ticket + OrderItem are highest-volume tables | Partition by month at Physical; archive >12 months. Out of scope v1. |
| E-8 | Per-component sub-lifecycle (OrderItemDetail StartCookAt etc.) | Defer v2 — v1 components share parent OrderItem lifecycle |
| E-9 | *(removed v0.20)* Reopen flow removed — CLOSED is hard terminal. To re-emit a bill post-close, open a NEW Ticket. |

### 9.6 Cross-area dependencies

| Reference | Resolved by |
|---|---|
| Ticket.TableId, AreaId, CounterId → Area B | Area B ✓ |
| Ticket.CashDrawerSessionId, ShiftId → Shift (Area D) | Area D ✓ |
| Ticket.WaiterStaffId, ManagerStaffId, CashierStaffId → StaffAccount (Area A) | Area A ✓ |
| Ticket.DiscountPolicyId → DiscountPolicy (Area D) | Area D ✓ |
| CartItem/OrderItem.ItemId → Item (Area C) | Area C ✓ |
| CartItem/OrderItem.UomId → Uom (Area C) | Area C ✓ |
| OrderItem.KitchenStationId → KitchenStation (Area D) | Area D ✓ |
| CartItemDetail/OrderItemDetail.ChoiceCategoryId → ChoiceCategory (Area C) | Area C ✓ |
| Area F: `Ticket.ReservationId` → `Reservation.Id` | Area F |
| Area H: `StockMovement.RefOrderItemId` → `OrderItem.Id` (DEDUCT trigger) | Area H |
| Area I: `AiNotification` may reference Ticket / Counter for scope | Area I |

---

## 10. Area F — Reservation

### 10.1 Scope

Conceptual ERD §2.1.F has **1 strong entity** (Reservation). Logical ERD: 1 table — uses `CancellationReason` lookup from Area E, references `Table` (Area B) + `Ticket` (Area E nullable when ARRIVED) + `StaffAccount` (Area A).

Total: **1 table**.

### 10.2 `Reservation`

- **What:** Phone booking record. Customer calls; staff records table booking for future time. Glossary §4.8.
- **Customer anonymous** (no Customer master per Glossary §9): info stored as plain text on Reservation row (`CustomerName`, `CustomerPhone`).
- **`TargetTime`** = when customer expected to arrive.
- **FK direction:** Seated tickets link back via nullable `Ticket.ReservationId` on Ticket (not on Reservation). When ARRIVED, cashier opens Ticket and sets `Ticket.ReservationId = reservation.Id`. One reservation can seat N tickets (multi-table bookings).
- **`CreatedByStaffId`** — staff who took the call.

### 10.3 Hold mechanism — DERIVED, not stored

Per Glossary §4.8 + BR-R3, no placeholder ticket is created. Hold is **computed at read time**:

```
table_is_held(T, now) :=
  EXISTS (Reservation
          WHERE TableId = T
            AND Status = 'BOOKED'
            AND now ∈ [TargetTime − pre_buffer, TargetTime + grace_period])
```

Pre/grace buffers from `Reservation Config` singleton (settings, not schema). Defaults: pre_buffer=30min, grace_period=30min per Glossary §3.18.

**HOLDING state not stored** — Floor Plan UI derives by joining Reservation at render time. This avoids dual sources of truth ("is table held").

### 10.4 State machine (Glossary §6.7 — v0.20 simplified)

```
BOOKED ──> ARRIVED     (customer arrived; cashier opens Ticket;
                        Ticket.ReservationId set, ArrivedAt timestamped)
       ──> CANCELLED   (customer/staff cancels OR customer doesn't arrive
                        — cashier cancels manually with reason "không đến";
                        reason required per BR-CR1)
```

ARRIVED and CANCELLED are terminal. Re-booking same customer = new Reservation row. NO_SHOW state removed in v0.20.

### 10.5 Business rules implementation

| BR | Implementation |
|---|---|
| BR-R1: no overlapping reservations on same table | App-layer check on create: query existing BOOKED reservations on TableId with overlapping hold window; reject if found. Index `IX_Reservation_TableActive` supports the query. |
| BR-R2: walk-in on table with upcoming reservation allowed but warn | App-layer query similar to BR-R1; show confirmation modal in POS but allow proceed. |
| BR-R3: hold derived from `[TargetTime − pre, TargetTime + grace]` while Status=BOOKED | Floor Plan UI computes at render time. |
| BR-R4 (v0.20): hold expires by time when customer doesn't arrive | No NO_SHOW state, no nightly cron. Cashier manually CANCELS expired reservation with reason "không đến". |
| BR-R5: cashier opens Ticket FROM reservation when customer arrives | Transaction: INSERT Ticket (TableId=this.TableId, ReservationId=this.Id, ...); UPDATE Reservation SET Status='ARRIVED', ArrivedAt=now. App pre-fills Ticket.GuestCount from Reservation. |
| BR-CR1: all CANCELLED transitions require reason | `CancellationReasonId` mandatory when `CancelledAt IS NOT NULL`; app-enforced. |

### 10.6 Cross-area dependencies

| Reference | Resolved by |
|---|---|
| `Reservation.TableId` → `Table.Id` (Area B) | Area B ✓ |
| `Ticket.ReservationId` → `Reservation.Id` (Area F) — FK is on Ticket side | Area E ✓ |
| `Reservation.CancellationReasonId` → `CancellationReason.Id` (Area E) | Area E ✓ |
| `Reservation.CreatedByStaffId` → `StaffAccount.Id` (Area A) | Area A ✓ |

### 10.7 Open items deferred to Physical

| # | Item | Decision |
|---|---|---|
| F-1 | *(removed v0.20)* No NO_SHOW cron required — cashier manually cancels expired reservations. |
| F-2 | BR-R1 overlap detection — DB constraint or app-only? | App-layer (complex date-range overlap; index-supported query). |
| F-3 | Reservation Config singleton storage | Defer — settings table (not in ERD scope v1). Hardcode defaults pre=30 grace=30 for capstone demo. |

---

## 11. Area H — Inventory & Recipe

### 11.1 Scope

Conceptual ERD §2.1.H has **4 entities** (ItemUomConversion, BomLine, ItemStock, StockMovement). Logical ERD: 4 tables. Foundational design follows F2 split between materialized current quantity (ItemStock) + append-only ledger (StockMovement).

### 11.2 Tables — per-table rationale

#### 11.2.1 `ItemUomConversion` (associative)

- **What:** Per-item table for alternative units beyond `Item.BaseUomId`. Each row: "1 [UomId] of [ItemId] = FactorToBase × baseUom".
- **Why per-item (not global):** "chai" = 750ml for nước mắm, 330ml for bia. "Bao" = 25kg gạo, 50kg cát. Conversion factor depends on the specific item.
- **PK:** UNIQUE `(ItemId, UomId)`. Base unit NOT in table (factor 1 implicit).

#### 11.2.2 `BomLine` (self-ref associative)

- **What:** Recipe line — sellable Item consumes material Item. Glossary §3.27.
- **Why self-ref:** both sides are Items (universal Item master).
- **App-enforced constraints:**
  - `SellableItemId.HasRecipe = true`
  - `MaterialItemId.IsStockable = true`
  - `SellableItemId != MaterialItemId` (no self-loop)
  - No recipe cycles (BOM graph acyclic — app validates on save)
  - UNIQUE `(SellableItemId, MaterialItemId)` — 1 row per ingredient per recipe
  - `UomId` must be material's base or in its `ItemUomConversion`

#### 11.2.3 `ItemStock` (1:0..1 specialization)

- **What:** Materialized current quantity. PK = FK = ItemId. Glossary §3.28.
- **Only stockable items have a row** (Item.IsStockable = true). Row created lazily when Owner first sets IsStockable=true.
- **Source of truth = StockMovement ledger.** ItemStock is fast-read cache: `CurrentQty = MAX(StockMovement.BalanceAfter)`.
- **`ReservedQty`** v1 optional (defer functionality; column exists).
- **`UpdatedAt` poll cursor** for stock dashboard + AI low-stock alert (Area I).
- **Indexes:** UpdatedAt (poll), CurrentQty (low-stock query).

#### 11.2.4 `StockMovement` (append-only ledger)

- **What:** Source of truth for inventory history. Glossary §3.29.
- **Append-only contract:** INSERT only. Never UPDATE or DELETE.
- **5 MovementType:**

| Type | Direction | Trigger | Source |
|---|---|---|---|
| `STOCK_IN` | + | Owner nhập kho | Manual (OWN-09) |
| `ADJUST_IN` | + | Kiểm kê thấy thêm, hoàn lại | Manual |
| `ADJUST_OUT` | − | Hao hụt, hư hỏng, đổ bể | Manual |
| `DEDUCT` | − | OrderItem PENDING → PROCESSING | Auto (system) |
| `RETURN_IN` | + | Hoàn kho từ dòng trả hàng (process-return) | Auto (system) |

- **`QtyInBase`** is SIGNED — positive for IN (STOCK_IN, ADJUST_IN, RETURN_IN), negative for OUT/DEDUCT.
- **`BalanceAfter`** snapshot at write time. Audit immutable.
- **`ReferenceType / ReferenceId`** polymorphic (NO FK):
  - DEDUCT: `ORDER_DISH` + `OrderItem.Id`
  - RETURN_IN: `ORDER_DISH` + `OrderItem.Id` (refunds link to original DEDUCT's OrderItem)
  - Manual: `MANUAL` + NULL
- **DEDUCT no-reversal rule** (Glossary §3.29): once dish enters PROCESSING, ingredients consumed; if dish later CANCELLED, DEDUCT row stays. Manager posts compensating ADJUST_IN if needed.

### 11.3 Critical maintenance pattern

**`StockMovementService.create()` is the ONLY writer to ItemStock + StockMovement.** Repository pattern enforces this; direct DML on these tables forbidden.

```pseudocode
function StockMovementService.create(itemId, movementType, qtyInBase, refType, refId, reason, staffId):
  BEGIN TRAN
    -- 1. Validate Item.IsStockable = true
    item = SELECT FROM Item WHERE Id = itemId
    IF NOT item.IsStockable: RAISE "Item not stockable"

    -- 2. Lock + read ItemStock
    stock = SELECT FROM ItemStock WITH (UPDLOCK) WHERE ItemId = itemId
    IF NOT stock:
      stock = INSERT ItemStock (ItemId=itemId, CurrentQty=0, ...)

    -- 3. Compute new balance
    newBalance = stock.CurrentQty + qtyInBase
    IF newBalance < 0 AND movementType IN ('ADJUST_OUT', 'DEDUCT'):
      RAISE "Insufficient stock"  -- v1 strict; v2 may allow negative

    -- 4. INSERT StockMovement
    INSERT StockMovement (
      ItemId=itemId, MovementType=movementType,
      QtyInBase=qtyInBase, BalanceAfter=newBalance,
      ReferenceType=refType, ReferenceId=refId,
      Reason=reason, CreatedByStaffId=staffId
    )

    -- 5. UPDATE ItemStock
    UPDATE ItemStock SET
      CurrentQty = newBalance,
      LastMovementAt = sysutcdatetime(),
      UpdatedAt = sysutcdatetime()
    WHERE ItemId = itemId
  COMMIT
```

### 11.4 DEDUCT flow (from OrderItem PROCESSING)

When `OrderItem` transitions PENDING → PROCESSING in Area E:

```pseudocode
function onOrderItemProcessing(orderDish):
  IF orderDish.Item.HasRecipe:
    -- Cooked dish: deduct each material in BOM
    FOR bomLine IN BomLine WHERE SellableItemId = orderDish.ItemId AND IsActive=true:
      materialQtyInBase = bomLine.Quantity * orderDish.Quantity
                          * factorToBase(bomLine.UomId, bomLine.MaterialItem)
      StockMovementService.create(
        itemId=bomLine.MaterialItemId,
        movementType='DEDUCT',
        qtyInBase=-materialQtyInBase,
        refType='ORDER_DISH', refId=orderDish.Id,
        reason="DEDUCT from OrderItem #" + orderDish.Id,
        staffId=orderDish.CreatedByStaffId
      )
    END
  ELSE IF orderDish.Item.IsStockable:
    -- Ready-to-sell stockable (vd Coca lon): deduct item itself
    StockMovementService.create(
      itemId=orderDish.ItemId,
      movementType='DEDUCT',
      qtyInBase=-orderDish.Quantity,
      refType='ORDER_DISH', refId=orderDish.Id, ...
    )
  END
```

### 11.5 SET_MENU handling

SET_MENU Items do NOT have their own BomLines. When OrderItem for SET_MENU enters PROCESSING:

```
FOR each OrderItemDetail WHERE OrderItemId = setMenuOrderItem.Id
    AND ComponentType = 'MAIN_COMPONENT':
  Apply DEDUCT logic on component's underlying Item (same as 11.4)
```

Modifier items typically don't have their own BOMs in v1 (they're attributes); skip them or treat them as direct-deduct if they happen to be stockable.

### 11.6 Open items deferred to Physical

| # | Item | Decision needed at Physical |
|---|---|---|
| H-1 | Allow negative stock on DEDUCT? | v1 strict reject; v2 may allow with warning for kitchen flexibility |
| H-2 | BOM cycle detection algorithm | App-layer DFS on save; not enforced at DB |
| H-3 | ItemStock row creation: lazy vs eager when toggling Item.IsStockable | Lazy (in StockMovementService.create) — simpler |
| H-4 | Cascade behavior on Item delete with StockMovement history | Soft delete (IsActive=false); historic StockMovement rows preserved |
| H-5 | ReservedQty workflow (v2 — sent-but-not-cooked reservation) | Defer v2 |
| H-6 | Storage: StockMovement is append-only and grows fast | Partition by month at Physical v2; archive >12 months. Out of scope v1. |
| H-7 | Lock strategy on ItemStock during concurrent deductions | Pessimistic UPDLOCK in service method (shown in §11.3); avoids lost updates |

### 11.7 Cross-area dependencies

| Reference | Resolved by |
|---|---|
| `ItemUomConversion.ItemId, UomId` → Area C | Area C ✓ |
| `BomLine.SellableItemId, MaterialItemId, UomId` → Area C | Area C ✓ |
| `ItemStock.ItemId` → Area C | Area C ✓ |
| `StockMovement.ItemId` → Area C | Area C ✓ |
| `StockMovement.CreatedByStaffId` → Area A | Area A ✓ |
| `StockMovement.ReferenceId` → OrderItem (Area E) — polymorphic, NO FK | Area E ✓ |
| Area I: AI low-stock alert queries `ItemStock` + `Item.LowStockThreshold` | Area I |

---

## 12. Area I — AI Operations Assistant

### 12.1 Scope

Conceptual ERD §2.1.I has **3 strong entities** (AiConversation, AiMessage, AiNotification). Logical ERD adds:

- **`AiToolCallLog`** — sub-detail of ASSISTANT messages (deferred from §2.3)
- **`RagDocumentChunk`** — cross-cutting RAG infrastructure for semantic search over project documentation (deferred from §2.3)

Total: **5 tables**. Full spec: `RPOM_AI_Operations_Assistant_V1.md`.

### 12.2 Tables — per-table rationale

#### 12.2.1 `AiConversation`

- **What:** Chat session between Manager/Owner and AI Operations Assistant.
- **Privacy:** private to `OwnerStaffId`; no sharing v1.
- **Lifecycle:** `ACTIVE → ENDED` (user close or 30-min idle timeout).
- **`MessageCount`** denormalized for inbox preview without GROUP BY.
- **`UpdatedAt`** poll cursor — bumps on every new AiMessage so inbox sort-by-recent works fast.

#### 12.2.2 `AiMessage` (weak entity)

- **What:** Single message in a Conversation. Identifying relationship with parent.
- **`Role` discriminator:** `USER | ASSISTANT | TOOL_CALL | SYSTEM`.
- **`SequenceNumber`** ensures stable order (UNIQUE within conversation).
- **`TokenCount`** populated from LLM API response for cost metering (budget ~$50/mo per Spec §5).
- **Append-only** by service contract.

#### 12.2.3 `AiToolCallLog`

- **What:** Trace of tool invocations within an ASSISTANT message.
- **Why separate from Message.Content:** structured rows enable metrics queries (which tool used most, avg latency, error rate).
- **`Status`:** `SUCCESS | ERROR | TIMEOUT | REJECTED_PERMISSION`.
- **`LatencyMs`** for performance monitoring + Spike Plan benchmarks.
- **Tool layer** (Spec §5) enforces RBAC via `StaffAccountPermission` — `REJECTED_PERMISSION` rows audit attempts.

#### 12.2.4 `AiNotification`

- **What:** Proactive push from cron-driven AI triggers. Separate from Conversation (not a chat message).
- **v1 Types:**
  - `LOW_STOCK` — cron every 30 min during operating hours; queries `ItemStock.CurrentQty <= Item.LowStockThreshold`; dedup window 2h per Item
  - `EOD_SUMMARY` — daily 18:00; revenue + top sellers + anomalies + tomorrow forecast
- **Polymorphic refs** (`RefItemId`, `RefCounterId`) — NO FK; reads survive soft-deleted referenced rows.
- **Lifecycle:** `UNREAD → READ → DISMISSED → ARCHIVED` (cron archives after 30 days).

#### 12.2.5 `RagDocumentChunk` (cross-cutting RAG infra)

- **What:** Indexed content for retrieval-augmented generation. Spec §6.
- **Sources:** Glossary, Business Rules, Process Playbook, AI Spec itself.
- **`Embedding varbinary(max)`** — 1536-dim float32 vector (text-embedding-3-small or similar). v1: SQL Server varbinary + app-side cosine sim; v2: pgvector if perf demands.
- **`SourceRef`** human-readable pointer (vd "Glossary §3.10") — used in AI answer citations per NFR-AI-02 grounding requirement.
- **Ingestion** offline daily cron — chunk, embed, UPSERT.
- **NO FK** to source docs (live as markdown files in repo).

### 12.3 RAG query flow at runtime

```
1. User asks domain/concept question: "Discount distribution là gì?"
2. App embeds question via same model → vector
3. SELECT TOP K cosine sim on RagDocumentChunk.Embedding
4. Retrieved chunks injected into LLM system prompt as context
5. LLM generates response citing SourceRef of chunks used
6. AI Message stored with cited sources visible to user
```

### 12.4 Tool call flow

```
1. ASSISTANT message generation in progress
2. AI decides to call tool (vd getStockLevel)
3. Tool layer validates: user has Permission?
   NO → INSERT AiToolCallLog (Status=REJECTED_PERMISSION) + return error to AI
4. Tool executes; INSERT AiToolCallLog (Status=SUCCESS/ERROR/TIMEOUT, LatencyMs, Input/OutputJson)
5. Output fed back to AI for response synthesis
6. Final ASSISTANT message INSERTed with TokenCount; parent Conversation.UpdatedAt bumped
```

### 12.5 Open items deferred to Physical

| # | Item | Decision needed at Physical |
|---|---|---|
| I-1 | Vector storage: SQL Server varbinary vs pgvector | v1 capstone: SQL Server (no extra infra); v2: pgvector if RAG perf < target |
| I-2 | Cosine similarity computation | v1: app-side or CLR; v2: native DB |
| I-3 | Message retention policy | Defer v2 — capstone may keep all messages |
| I-4 | AiNotification dedup window for LOW_STOCK | App config: 2h default (suppress same Item alert within window) |
| I-5 | Conversation idle timeout (ENDED transition) | App config: 30 min default; nightly cron sweeps |
| I-6 | RAG chunk size + overlap strategy | App config: 500 tokens / 50 overlap default |
| I-7 | Embedding model versioning | EmbeddingModel column; re-index when model changes |
| I-8 | Cost budget enforcement (vs reporting only) | v1 monitoring only; v2 may add hard caps |

### 12.6 Cross-area dependencies

| Reference | Resolved by |
|---|---|
| `AiConversation.OwnerStaffId` → `StaffAccount` (Area A) | Area A ✓ |
| `AiNotification.RecipientStaffId` → `StaffAccount` (Area A) | Area A ✓ |
| `AiNotification.RefItemId` → `Item` (Area C) — polymorphic, NO FK | Area C ✓ |
| `AiNotification.RefCounterId` → `Counter` (Area B) — polymorphic, NO FK | Area B ✓ |
| AI tools query: Area E (Ticket/Order revenue), Area H (ItemStock), Area D (Shift), Area G (when built — schedule), Area C (Item master) | All areas |

---

## 13. Cross-cutting infrastructure — AuditLog

### 6.1 Scope

Maps Conceptual ERD §2.3 "Audit Log | Polymorphic NFR, vẽ ở Logical với (entity_type, entity_id)". Resolves the deferred audit-log requirement from Conceptual into a concrete polymorphic table.

Placement: this table is NOT part of any subject area (A-I). It's used by every entity table across the system.

### 6.2 Design decisions

| Decision | Rationale |
|---|---|
| **Single table, polymorphic** | Avoid per-entity audit columns; one source of truth for all audit |
| **No foreign keys** | `EntityId` could refer to any table — FK impossible. `ActorStaffAccountId` kept as soft ref for decoupling (snapshot field preserves history if account deleted) |
| **Minimal columns** | User chose minimal: actor name + action only. No BeforeJson/AfterJson, no IP, no SessionId |
| **Append-only** | Audit logs are immutable history; never UPDATE or DELETE |
| **`bigint` PK** | High-volume table; will grow fast |
| **Snapshot `ActorFullName`** | History remains readable even if StaffAccount renamed/deleted (no FK means no auto-cascade) |

### 6.3 Required columns (8 total)

| Column | Type | Purpose |
|---|---|---|
| `Id` | bigint PK | — |
| `EntityType` | varchar(50) | Table name: 'Ticket', 'Item', 'StaffAccount', ... |
| `EntityId` | bigint | Polymorphic ID — no FK |
| `Action` | varchar(30) | CREATE / UPDATE / DELETE + business actions (APPROVE, VOID, SEND, CANCEL, SETTLE, REFUND_LINE, ...) |
| `ActorStaffAccountId` | int | Soft ref — no FK |
| `ActorFullName` | nvarchar(200) | Snapshot for display resilience |
| `Timestamp` | datetime2(3) | When action occurred |
| `Summary` | nvarchar(500) | Optional human-readable: "Discount applied: VIP 10% (-30,000đ)" |

### 6.4 Indexes

| Index | Purpose |
|---|---|
| `(EntityType, EntityId, Timestamp)` | "Show audit history of entity X" — per-screen audit panel queries |
| `(ActorStaffAccountId, Timestamp)` | "Show actions by user Y" — staff activity reports |
| `Timestamp` | Time-range scans (daily/weekly audit reports) |

### 6.5 App-layer contract

Every business write operation (CRUD on any entity, or business action like APPROVE/VOID/CANCEL) MUST insert an AuditLog row in the same transaction as the entity change.

Two implementation strategies (decide at code layer, not ERD):

| Strategy | Pros | Cons |
|---|---|---|
| **Generic repository save method** | Easy to add business action labels (APPROVE, VOID, CANCEL); testable | Must remember to call audit method consistently |
| **DB-side triggers** | Cannot be bypassed; captures everything | Hard to attach semantic business action labels (everything looks like UPDATE) |

**Recommendation for capstone:** generic repository pattern — explicit, testable, supports semantic actions.

### 6.6 Open items deferred to Physical

| # | Item | Decision needed at Physical |
|---|---|---|
| AL-1 | Partitioning strategy (by Timestamp monthly?) | Out of scope v1 — table will be small for capstone demo |
| AL-2 | Archive strategy (move rows >12 months to AuditLogArchive) | Out of scope v1 |
| AL-3 | Columnstore index for archive | Out of scope v1 |
| AL-4 | Should `ActorStaffAccountId` get a non-clustered index even without FK? | Add `IX_AuditLog_Actor_Time` — already in design |

---

## 14. Open items (Area A)

| # | Item | Decision needed at Physical |
|---|---|---|
| A-1 | Index on `StaffAccountPermission` reverse lookup | Non-clustered on `PermissionId` ✓ already in dbml |
| A-2 | `StaffAccount.RoleId` cascade on Role delete | `ON DELETE RESTRICT` + UI block |
| A-3 | Cache invalidation for permission set | App-layer concern |
| A-4 | `PasswordHash varchar(255)` | Confirmed future-proof |
| A-5 | Audit `CreatedAt` bootstrap for first seeded Owner | Seeder script handles |
| A-6 | Where to store role-default permission templates | Code (seeder) — recommended |

---

## 15. Next areas

| Area | Tables | Status |
|---|---|---|
| A — Access Control & Staff | 5 | ✅ Done (v0.4) |
| B — Restaurant Setup (Counter, Area, Table) | 3 | ✅ Done (v0.5) |
| C — Menu & Catalog (Uom + Category + Item + ChoiceCategory + PriceTable + PriceVariant + PriceEntry + SetMenu + 5 junctions incl. Modifier) | 13 | ✅ Done (v0.10) |
| Cross-cutting AuditLog | 1 | ✅ Done (v0.3) |
| D — Operational Config (Shift + KitchenStation + Printer + DiscountPolicy + DiscountPolicyCondition) | 5 | ✅ Done (v0.11, simplified v0.15) |
| **E — Sales Transaction (3 lookups + CashDrawerSession + CashDrawerCashCount + Ticket + Order + CartItem + CartItemDetail + OrderItem + OrderItemDetail + TicketPaymentDetail + TicketItemSum + EInvoice)** | **14** | **✅ Done (v0.14)** |
| F — Reservation (+ CancellationReason lookup) | ~2 | Pending |
| H — Inventory & Recipe (ItemUomConversion + BomLine + ItemStock + StockMovement) | 4 | ✅ Done (v0.16) |
| **I — AI Operations Assistant (AiConversation + AiMessage + AiToolCallLog + AiNotification + RagDocumentChunk)** | **5** | **✅ Done (v0.17)** |
| G — Staff Scheduling | ~6-7 | Pending (last per user request) |
| **Running total** | **72 tables** | A (5) + B (3) + C (13) + D (7) + E (14) + F (2) + H (4) + I (5) + Cross-cutting (2) + Reconciled (17) |

---

**Document Status:** v0.22 — reconciliation complete. 72 unique entity tables across all areas. Only Area G (Staff Scheduling) remains.
**Last Updated:** 2026-07-04
**Version History:**
- v0.1: initial Area A with 9-table RBAC + group inheritance + 2 override layers; full per-table audit columns
- v0.2: simplified RBAC to 5 tables; Role becomes label only
- v0.3: centralized audit into polymorphic AuditLog table; removed `CreatedById/UpdatedById` from all entity tables; kept `CreatedAt/UpdatedAt` for polling
- v0.4: dropped `StaffAccountCounterAccess` junction — staff can freely pick any Counter at login (no per-account restriction)
- v0.5: added Area B (Counter, Area, Table); kept "Table" matching Conceptual business term (SQL Server keyword requires `[Table]` brackets in raw SQL, handled by ORMs); Status stored on Table as poll cursor for Floor Plan; RESERVED state computed at render time
- v0.6: initial Area C — 11 tables (superseded by v0.7)
- v0.7: Area C major refactor — Item universal (drop ItemType + MainCategoryId); ItemCategory unified junction with IsMain flag; Category.RootKind varchar enum (extensible); SetMenu 1:1 specialization; SetMenuDetail merged with DetailType discriminator; modifier-IS-Item via ChoiceCategoryItem junction; PriceTable with conditions + PriceTableArea junction. 12 tables.
- v0.8: Area C pricing refactor — split PriceTable into 2 levels (header + PriceVariant child); applicability conditions moved from PriceTable to PriceVariant; PriceTableEntry renamed PriceEntry with FK to PriceVariant; PriceTableArea renamed PriceVariantArea; UI keeps F2 grid pivot UX with normalized backend. 13 tables.
- v0.9: simplify Item kind logic — drop Category.RootKind discriminator (over-engineering); add explicit Item.IsStockable flag (Owner sets per item). Stockable + recipe rules driven by 2 explicit Item flags; Category tree stays purely organizational. 13 tables (unchanged).
- v0.10: rename junction ChoiceCategoryItem → Modifier (clearer domain term, matches F2 RESCHOICESET semantic). Drop IsExtraPricePercent column — extra price always fixed amount in v1. 13 tables (unchanged).
- v0.11: Area D added — Operational Config (6 tables: Shift, KitchenStation, Printer separated, DiscountPolicy + DiscountPolicyCondition, ItemKitchenRouting junction). Running total 28 tables.
- v0.12: Area E added — Sales Transaction (13 tables: 3 lookups + CashDrawerSession + CashDrawerCashCount + Ticket hub + Order + CartItem + CartItemDetail + OrderItem + OrderItemDetail + TicketPaymentDetail + EInvoice 1:1 spec). Heavy snapshot pattern for audit-immutability. Poll cursors on 6 tables; Version int on Ticket + CashDrawerSession. Running total 41 tables.
- v0.13: Area F added — Reservation (1 table). Phone booking with `BOOKED → ARRIVED/CANCELLED` state machine (v0.20 simplification — NO_SHOW removed). Hold derived at read time. Running total 42 tables.
- v0.14: Added TicketItemSum to Area E — F2 RESTICKETITEM_SUM pattern for bill display aggregation. Buckets OrderItem by Item × pricing dimensions. Maintained by app-layer TicketSumRecomputer. Area E now 14 tables. Running total 43 tables.
- v0.15: Simplified kitchen routing — drop ItemKitchenRouting junction; add Item.KitchenStationId direct FK. Same Item routes to same kitchen regardless of Area. Area D: 6 → 5 tables. Running total 42 tables.
- v0.16: Added Area H — Inventory & Recipe (4 tables: ItemUomConversion, BomLine, ItemStock 1:0..1 spec, StockMovement append-only ledger). StockMovementService is sole writer with transactional consistency. DEDUCT no-reversal rule. ItemStock UpdatedAt as poll cursor for stock dashboard + AI low-stock alert. Running total 46 tables.
- v0.17: Added Area I — AI Operations Assistant (5 tables: AiConversation w/ ACTIVE→ENDED, AiMessage weak entity 4 roles, AiToolCallLog sub-detail w/ Status+LatencyMs, AiNotification proactive cron-driven w/ polymorphic refs, RagDocumentChunk cross-cutting RAG infra w/ vector embeddings). Spec ref: RPOM_AI_Operations_Assistant_V1.md. Running total 51 tables.
- v0.18: Rename Area E cart/order tables — OrderItem (old)→CartItem, OrderItemComponent→CartItemDetail, OrderDish→OrderItem (new), OrderDishComponent→OrderItemDetail. Parent "Order" table unchanged. Structure / FKs / indexes / refs unchanged — name only. Running total 51 tables (unchanged).
- v0.19: CashDrawerSession generalized to all roles (cashier + order + manager + kitchen). Rename CashierStaffId → StaffAccountId; add KitchenStationId (XOR with CounterId); add HasCashTracking flag; cash columns nullable. 4 DB constraints: ck_cash_drawer_session_scope_xor, ck_cash_drawer_session_cash_tracking_counter, ux_cash_drawer_session_staff_open (filtered), ux_cash_drawer_session_counter_cashier_open (filtered). 51 tables (unchanged).
- **v0.20: State machine refinements per business state-diagrams review. Ticket: no reopen (CLOSED hard terminal). Order: status DRAFT|SENT|PROCESSING|DONE|DELETED (rollup PROCESSING/DONE from children; replaces CANCELLED with DELETED). OrderItem: CANCELLED only from PENDING (out-of-stock); damaged-dish refund pattern = new row negative qty + OriginalOrderItemId self-ref. Reservation: BOOKED|ARRIVED|CANCELLED (drop NO_SHOW + nightly cron; SeatedAt → ArrivedAt). TicketPaymentDetail: PENDING|SUCCESS|CANCELLED|DELETED (drop INITIATED/FAILED/REFUNDED). Plus Phase A guardrails: Version on Order + OrderItem, filtered unique on TicketPaymentDetail (TicketId, TransactionRef), 24 CHECK constraints across 17 tables. 51 tables (unchanged).**
- **v0.21 (2026-06-10): Cashier pricing + order lifecycle.** CashDrawerSession: add ShiftId FK → Shifts (NOT NULL, Restrict). OrderItem: new lifecycle statuses PENDING|PROCESSING|READY|DONE|CANCELLED with check constraint; add StartCookAt, ReadyAt, DoneAt timestamps; add CancellationReasonId FK. Order: status adds PROCESSING (bumped on first StartCook). TicketItemSum: bucket aggregate for bill display — populated by TicketRecomputeService (DELETE+INSERT per recompute). TableLock: operation lock with StaffAccountId + LastHeartbeatAt (TTL 60s). SetMenu: 1:1 Item specialization. SetMenuDetail: COMPONENT|CHOICE_CATEGORY discriminator. ChoiceCategory: modifier groups with MinChoice/MaxChoice. Modifier: junction ChoiceCategory↔Item with ExtraPrice/MinPerModifier/MaxPerModifier. Plus TransactionPipelineBehavior: all IBaseCommand handlers auto-wrapped in CreateExecutionStrategy DB transaction. Total: 51 tables (unchanged — ShiftId column add, no new table).**
- **v0.22 (2026-07-04): Reconciliation v2 — ERD verify fixes.** Added missing columns: Ticket (DiscountPercent, ServiceChargeVatPercent, LineDiscountTotal, TicketDiscountTotal, RoundingAdjustment, RefundAmount, ReservationId — 7 fields), CartItem (ChoicePricePerUnit, VatPercent, ServiceChargePercent, ServiceChargeVatPercent, LineSubtotal, ServiceChargeAmount, VatItemAmount, VatScAmount, VatAmount, OriginalOrderItemId, CancellationReasonId, CancellationNote — 12 fields), OrderItem (ChoicePricePerUnit, VatPercent, ServiceChargePercent, ServiceChargeVatPercent, LineSubtotal, LineDiscountPercent, LineDiscountAmount, TicketDiscountPercent, TicketDiscountAmount, TotalDiscountAmount, ServiceChargeAmount, VatItemAmount, VatScAmount, VatAmount — 14 fields), Area (ServiceChargePercent, ServiceChargeVatPercent — 2 fields). Added kitchen lifecycle fields to OrderItemDetail (KitchenStationId, Status, StartCookAt, ReadyAt, DoneAt, UpdatedAt). Added ExpiresAt, PosTerminalId, ParentPaymentDetailId to TicketPaymentDetail (3 fields). Fixed TicketItemSum field names (DiscountPercent → LineDiscountPercent + TicketDiscountPercent, Subtotal → TotalLineSubtotal, added ServiceChargeVatPercent, dropped TotalChoiceAmount). Fixed StockMovement.Id type (int → bigint). Added 2 new entities (IngredientLock, KitchenOrderPin). Removed duplicate Table/Order definitions from reconciliation section. Total: 72 unique entity tables.**
