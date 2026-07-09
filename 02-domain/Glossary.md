# RPOM — Domain Glossary & Business Concepts

**Project:** Restaurant POS and Operations Management Platform (RPOM)
**Purpose:** A reference document for developers to understand the domain, business rules, entities, and key concepts agreed upon during requirements clarification.
**Document version:** Final v8 — Reconciled 2026-07-04 against Rpom.Domain source code.

> **Reconciled 2026-07-04** against Rpom.Domain source code (`src/Rpom.Domain/`). Source code is the truth. Every entity/field/enum claim below is traceable to a `.cs` file. Features documented in earlier versions but not found in source code have been removed or noted as deferred.

---

# 1. Roles

| Role | Description |
|---|---|
| **Owner** | The **restaurant owner / business owner** (the customer of our SaaS). Has full administrative access **within their restaurant tenant**. Configures all master data (areas, menu, pricing, staff, permissions, discount policies, etc.), manages staff and access control, sets policies. **The strongest role from the customer-facing perspective.** |
| **Admin (vendor)** | The **software vendor's platform team** (us, the development company). Provisions new restaurant tenants, supports customers, manages platform-level config and hardware integration. **Admin permissions are a superset of Owner permissions** — Admin has everything Owner has + vendor-exclusive `Platform — *` permissions (hardware setup, tenant management, support access). Not involved in daily restaurant operations. |
| **Manager** | Oversees daily operations within a restaurant. Has access to Reporting & Analytics, approves operational exceptions, can view audit logs. **Typically a subset of Owner** — Owner can grant Manager additional master data permissions. |
| **Order Staff** | Front-of-house waiter. Manages tables, opens tickets, takes orders, sends to kitchen, performs table operations (transfer/merge/split). |
| **Kitchen Staff** | Cook/chef working with the Kitchen Display System (KDS). Receives orders, updates preparation status, toggles item availability when ingredients run out. |
| **Cashier** | Handles ticket payment. Reviews ticket, applies discount policies, processes cash/QR payments, issues VAT invoices, prints receipts. Performs shift open/close with cash counting. **Cashier role is seeded as a superset of Order Staff** — can also take orders at the counter (order-at-counter use case). |
| **Customer** | Real-world actor (not a system user). Interacts only through staff. The system tracks their ticket but does not authenticate them. |
| **Guest** *(Customer self-order mode)* | A Customer holding a valid `GuestQrToken` URL after scanning the printed QR code at their table. Anonymous — no Staff Account, no Role, no RBAC. Identified solely by the token in the URL. Scope: scoped to exactly one Ticket; can view menu (for the Ticket's Area), add / edit / remove items in the shared draft Order, send the Order to kitchen, and view bill total. Cannot: view kitchen status, cancel sent items, apply discount, self-pay, or access any other Ticket. Token revoked the moment the Ticket transitions to CLOSED or staff regenerates a new token. |

### Role hierarchy

```
Admin (vendor)
   ⊃ Owner permissions
       ⊃ Manager permissions
           ⊃ Operational permissions (Cashier / Order Staff / Kitchen Staff)
   + Platform — * (vendor-exclusive: hardware, tenant mgmt, support)
```

→ **Owner is the most powerful role within a restaurant tenant's scope.**
→ **Admin (vendor) extends Owner** with platform-level permissions; lives in a separate vendor portal (`platform.rpom.com`).
→ **Manager is a typical subset** of Owner. Owner can clone Owner role → "Senior Manager" with extra master data perms as needed.

> **Role** is a **label** on a user account (e.g. "Cashier", "Manager") used for display, filtering, and reports. Each account has exactly one role. **Permissions are assigned DIRECTLY to accounts** — there is no inheritance from Role to account in the schema. When Owner creates a new account and picks a Role from the dropdown, the system pre-populates the account with that role's default permission set (defaults coded in the seeder script). After creation, Owner customises permissions per-account by ticking/unticking individual permissions. See section 2 for full details.

> **Counter context at login:** After authentication, every operational user (Order Staff / Kitchen Staff / Cashier / Manager) must **select a Counter** before entering the main app. The selected counter scopes all subsequent screens — only Areas attached to that counter, only tickets opened at those areas, and the cash drawer session itself are tied to the counter context. **Owner and Admin (vendor)** working on master data in the ERP Web do **not** require a counter context — they manage data globally for the restaurant.

---

# 2. Permissions & Access Control

## 2.1. Module

UI navigation **module** — top tier of the navigation-access tree (nexterp, cashier, order, kitchen). Catalog only: dev-seeded, not user-editable, does NOT gate API calls (permissions do that). A module is "visible" to an account iff the account has access to ≥1 of its Pages.

**Fields:** `Id` (PK), `Code` (machine-readable: nexterp, cashier, order, kitchen), `Name`, `DisplayOrder`.

Source: `src/Rpom.Domain/Access/Module.cs`

## 2.2. Page

UI **page** — second tier of the navigation-access tree, belongs to one Module. The atomic unit granted to an account via `StaffAccountPageAccess` (mirrors Permission). FE owns the pageCode → route mapping; BE stores only Code.

**Fields:** `Id` (PK), `Code` (module-prefixed, globally unique: cashier.tickets, cashier.floor_plan), `Name`, `ModuleId` (FK → Module), `DisplayOrder`.

Source: `src/Rpom.Domain/Access/Page.cs`

## 2.3. Permission

The **smallest unit** of access control. **Every action / button in the system is a permission** — fine-grained 1:1 mapping with user-facing actions. Seeded by developers; not user-editable.

**Examples:**
- `ticket:view_cashier` (View Ticket in Cashier)
- `item:create` (Create Item)
- `cash_drawer:open` (Open Cash Drawer)
- `order_item:cancel_pending` (Cancel Pending Order Item)

**Properties:**
- Defined by developers at build time (seeded in `AccessSeeder`), **not** by restaurant Owner.
- Restaurants cannot create, edit, rename, or delete permissions — they can only **assign / toggle**.
- Each permission corresponds 1:1 with an action exposed in the UI.
- Runtime auth check tests membership in `StaffAccountPermission` (flat assignment). No hierarchy, no inheritance.

Source: `src/Rpom.Domain/Access/Permission.cs`

## 2.4. Permission Group (Phan he)

A **UI grouping of related permissions, organized by subsystem**, used purely to organise the permission-picker screen so Owner can navigate the 80+ permissions easily. Each Permission Group represents one subsystem of the application — e.g., `common`, `master_data`, `pos`, `kds`, `cashier`, `reporting`.

**Important:** Permission Group is a **UI categorization device only**. It does NOT participate in permission assignment — permissions are assigned directly to accounts, not to groups, and groups are not assigned to roles or accounts. The group only tells the UI "show these checkboxes under this header".

**Properties:**
- Defined by developers at build time (seeded in code), like Permissions.
- Restaurants cannot CRUD Permission Groups.
- Each permission belongs to exactly one Permission Group.

Source: `src/Rpom.Domain/Access/PermissionGroup.cs`

## 2.5. Role (label)

A **label/category** identifying the type of a user account — e.g. "Cashier", "Manager". Used for display, list filtering ("show me all Cashiers"), and reports.

**Important — Role does NOT carry permissions in the schema.** It is purely a label. Permissions are assigned directly to accounts (see §2.7).

**Two kinds of roles:**
- **System roles** (cannot be deleted, `IsSystemRole = true`): Owner, Manager, Cashier, Order Staff, Kitchen Staff, Admin (vendor). Seeded by the system.
- **Custom roles** (full CRUD): Owner creates extra labels if the default 6 do not fit (e.g., "Senior Cashier", "Trainee Order Staff").

**Default permissions per role** are coded in the application's seeder script (e.g. `AccessSeeder.cs`), version-controlled with the database migration. When Owner creates a new account and picks a Role, the seeder maps "Cashier" → default permissions and inserts those rows into `StaffAccountPermission`. The Role row itself has no permission FK columns.

When Owner edits the default permission set for a role, the change applies to **newly created accounts**, not existing ones. Existing accounts keep whatever permissions they currently have until the Owner manually edits them — this is predictable and avoids surprise mass-updates across staff.

Source: `src/Rpom.Domain/Access/Role.cs`

## 2.6. Staff Account Page Access

THE page-access assignment table. Direct M:N: account ↔ page. Composite PK `(StaffAccountId, PageId)`. Navigation gate is a single membership test. No "IsGranted" override — assignment exists or it doesn't. Append-only contract.

Source: `src/Rpom.Domain/Access/StaffAccountPageAccess.cs`

## 2.7. User Account — Permission Assignment

When Owner creates a User Account and picks a Role from the dropdown, the system reads the role's default permission set (from seeder code) and **inserts** one `StaffAccountPermission` row per default permission for this account.

**Owner can then toggle at BOTH layers for the specific account:**
After the initial seeding, the Owner customises the account by ticking or unticking individual permissions in the permission-picker UI (organised by Permission Group for navigation). Each tick = INSERT a `StaffAccountPermission` row; each untick = DELETE the row. There is no "override" or "inheritance" layer — assignment is binary: row exists → permission granted; row missing → not granted.

> **Data-layer truth:** the database stores a **flat mapping `account ↔ permissions`** in a single junction table (`StaffAccountPermission`). The runtime auth check is a single membership test: "does this account have permission X?". Role is a label only; Permission Group is a UI categorization device only — neither participates in the runtime resolution.

Source: `src/Rpom.Domain/Access/StaffAccountPermission.cs`

---

# 3. Master Data Entities

## 3.1. Restaurant Profile

A **single-record** configuration for the restaurant where the system is deployed. Set once during installation.

**Fields:** name, address, tax code (MST), hotline, logo, default language, currency.

> Used as the header for printed receipts, VAT invoices, and shift reports. Note: not a dedicated entity — these values are stored across `ConfigValue` rows or app-level settings.

## 3.2. Counter (Quay)

A **counter** (or "service station") is the **top-level grouping** in the spatial hierarchy of the restaurant. It represents a logical operational unit, typically corresponding to a physical service desk or POS station.

**Spatial hierarchy:** `Counter → Area → Table`

**Fields:** `Id` (PK), `Name`, `Note` (nullable, replaces "description"), `DisplayOrder`, `IsActive`, `CreatedAt`, `UpdatedAt`.

Source: `src/Rpom.Domain/Restaurant/Counter.cs`

**Why Counters matter:**

- A single restaurant may have multiple service stations (e.g., main floor counter, garden counter, VIP floor counter), each handling its own subset of Areas.
- After authentication, every user must **select a Counter** for the session. The selected counter scopes the entire UI: only Areas attached to the selected Counter are visible, and all subsequent operations (orders, tickets, cash drawer sessions) are tied to that Counter.
- Cash drawer sessions are scoped to a specific Counter; cashiers cannot process tickets outside their selected counter context.

**Relationship to Area:**

- Each Area is attached to exactly one Counter (1 Counter : N Areas). Areas cannot exist without a parent Counter.
- When the Owner creates an Area, they must select a Counter to attach it to.

## 3.3. Area

A spatial grouping of tables within the restaurant (e.g., "Indoor Hall", "Garden", "VIP Room"). Each Area:

- **Belongs to exactly one Counter** (`CounterId`, required). An Area cannot exist without a parent Counter.
- Has a **Service Charge percentage** (`ServiceChargePercent`, `ServiceChargeVatPercent`) applied to tickets opened in this area.
- Owns a set of associated tables (`Tables` collection).
- Menu visibility is resolved via the `AreaMenuCategory` junction table (§3.5.1) — NOT a `menu_path` field.

**Fields:** `Id` (PK), `CounterId` (FK → Counter), `Name`, `Description` (nullable), `DisplayOrder`, `IsActive`, `ServiceChargePercent` (decimal), `ServiceChargeVatPercent` (decimal), `CreatedAt`, `UpdatedAt`.

Source: `src/Rpom.Domain/Restaurant/Area.cs`

> Areas filter by the user's currently selected Counter — only Areas attached to the active Counter are shown on the Floor Plan, in dropdowns, and in operational screens.

## 3.4. Table

A physical seating unit inside an Area. Has capacity, status, and an enable/disable flag.

**Status lifecycle:** `AVAILABLE ↔ OCCUPIED` (driven by ticket open/close). The `RESERVED` state is NOT stored — it is **derived** at Floor Plan render time by joining with `Reservation`.

**Fields:** `Id` (PK), `AreaId` (FK → Area), `Code` (owner-defined business code, e.g. "T01", "VIP1"), `SeatCount` (int, default 1), `Description` (nullable), `Status` (string: `AVAILABLE` | `OCCUPIED`), `IsActive` (soft delete), `CreatedAt`, `UpdatedAt`.

Source: `src/Rpom.Domain/Restaurant/Table.cs`, `src/Rpom.Domain/Restaurant/TableStatus.cs`

### 3.4.1. Table Operation Lock

A **server-enforced pessimistic lock** ensuring only one staff member can operate on a table at a time. Implemented as `TableLock` entity:

| Field | Type | Purpose |
|---|---|---|
| `TableId` | int PK, FK→Table | Which table |
| `StaffAccountId` | int | Who holds the lock |
| `StaffName` | string | Denorm for display ("dang thao tac boi X") |
| `AcquiredAt` | datetime2(3) | When lock was first claimed |
| `LastHeartbeatAt` | datetime2(3) | Last activity timestamp |

**TTL = 60 seconds.** A lock is stale when `LastHeartbeatAt + 60s < now`.

**Behavior:**
- **Acquire** (`POST .../tables/{id}/lock`): idempotent — free/mine/stale → claim or heartbeat; another's live lock → 409.
- **Release** (`DELETE .../tables/{id}/lock`): no-op if not mine/absent.
- **Guard** (`ITableOperationGuard.EnsureHeldAsync`): called at the top of every write handler. Lock must exist, match staff, not stale → else 409.

GetFloorPlan returns `lockedByStaffId`, `lockedByName`, `lockedSince` for each table so the FE can display who is operating on which table.

Source: `src/Rpom.Domain/Restaurant/TableLock.cs`

## 3.5. Category

A flexible, hierarchical grouping for items. Categories form a tree (parent → child → grandchild …) with no fixed depth. Denormalized `Path` (semicolon-separated ancestor IDs) enables fast descendants query.

**Two seeded root categories (mandatory by convention):**

| Root | Meaning | Children (Owner extends freely) |
|---|---|---|
| **Hang ban** | Items sellable to customers | Mon chinh, Do uong, Phu kien, ... |
| **Nguyen vat lieu** | Raw materials consumed by recipes — not sold directly | Thit, Gia vi, Rau cu, ... |

Owner organizes Items by placing them under appropriate categories for menu / UI grouping. Application code references these seeded roots by their canonical **`Code`** values — `"HANG_BAN"` and `"NGUYEN_VAT_LIEU"`. Category tree is purely organizational — it does NOT determine inventory behavior. Stockable / recipe behavior is driven by explicit `Item.IsStockable` + `Item.HasRecipe` flags that Owner sets per item (see §3.8).

**Fields:** `Id` (PK), `Code`, `Name`, `Description` (nullable), `ParentId` (nullable, self-ref FK), `Path` (semicolon-separated ancestor IDs denormalized), `Level` (short, depth in tree; root = 0), `DisplayOrder`, `IsActive`, `CreatedAt`, `UpdatedAt`.

Source: `src/Rpom.Domain/Menu/Category.cs`

### 3.5.1. Area Menu Category (Menu Visibility)

Menu visibility is resolved through the `AreaMenuCategory` junction table (`AreaId`, `CategoryId`) — **not** a `menu_path` field on Area. Including a parent Category implicitly includes ALL descendants (via `Category.Path`).

When an Order Staff opens the POS menu while ordering at a table, the items shown are determined by **four combined conditions**:

1. **Category in scope:** the Item's main category (`ItemCategory.IsMain=true`) or any of its sub-categories, or any **ancestor** of either in the tree, must appear in the Area's `AreaMenuCategory` entries.
2. **Price is set:** the **currently active Price variant** must have a `PriceEntry` configured for the Item. If an Item has no price, it is hidden.
3. **System-active:** `IsActive = true` (the item is not permanently deactivated / retired).
4. **Area lock:** the Item is not locked for this Area via `ItemAreaLock`.

> All conditions must be true. If any fails, the Item is silently filtered out from the POS menu for that Area.

Source: `src/Rpom.Domain/Menu/AreaMenuCategory.cs`

## 3.6. Unit of Measurement (Uom)

The unit assigned to each menu item. Has `Code`, `Name`, `Description`, `IsActive`. **No `type` field** — the codebase does not distinguish count/weight/volume at the schema level.

**Fields:** `Id` (PK), `Code` (machine-readable: kg, g, l, ml, chai, lon), `Name`, `Description` (nullable), `IsActive`, `CreatedAt`, `UpdatedAt`.

> Conversion between Uoms is per-item (not global), see `ItemUomConversion` (§3.27) — "chai" means 750ml for fish sauce vs 330ml for beer.

Source: `src/Rpom.Domain/Menu/Uom.cs`

## 3.7. Item

**The most important entity. Everything sellable AND every raw material in the system is an Item.** Distinguished by which root category it belongs to (§3.5) — Hang ban vs Nguyen vat lieu.

**Fields:**

| Field | Type | Notes |
|---|---|---|
| `Id` | PK | |
| `Code` | string | Owner-defined item code (e.g. "BOPHO01", "COCA-LON"), unique |
| `Name` | string | Display name |
| `Description` | string, nullable | |
| `ImageUrl` | string, nullable | Item image |
| `BaseUomId` | FK → Uom | Base unit for the item |
| `VatPercent` | decimal | Per-item VAT (e.g. 10.00 for 10%) |
| `IsStockable` | bool | true = has `ItemStock` row and inventory tracking |
| `HasRecipe` | bool | true = consumption deducts materials via `BomLine` |
| `LowStockThreshold` | decimal, nullable | Alert level for stockable items |
| `KitchenStationId` | int, nullable | FK → KitchenStation; NULL when not kitchen-routed |
| `IsActive` | bool | System-wide active/inactive (soft-delete) |
| `CreatedAt` / `UpdatedAt` | datetime2(3) | |

**Notable absences (compared to earlier Glossary versions):**
- **No `Type` column** — the SINGLE/SET_MENU discriminator is **derived**: an Item is a SET_MENU iff a `SetMenu` 1:1 row exists for it (see §3.10).
- **No `BasePrice` column** — pricing is handled entirely via `PriceEntry` (§3.12).
- **No `IsHiddenFromMenu` column** — menu visibility is controlled by `AreaMenuCategory` inclusion (§3.5.1) and `IsActive` flag.

Source: `src/Rpom.Domain/Menu/Item.cs`

### 3.7.1. Item ↔ Category — Multi-category model

Each Item has categories managed through the `ItemCategory` junction table `(ItemId, CategoryId, IsMain, CreatedAt)`:
- **Exactly 1 row** with `IsMain=true` — primary classification, used for default reporting/grouping.
- **0..N rows** with `IsMain=false` — additional tags (e.g., "Bestseller", "Promotion-Thang3", "Healthy").

Source: `src/Rpom.Domain/Menu/ItemCategory.cs`

### 3.7.2. SINGLE Item

A simple dish. No additional structure — it's just a sellable unit (e.g., "Pho Bo", "Tra dao", "Com ga"). Distinguished by the absence of a `SetMenu` row.

### 3.7.3. SET_MENU Item

A composite item — a "combo" or "set". Has additional structure defined by the `SetMenu` 1:1 specialization + `SetMenuDetail` rows:

- `SetMenu.Description` complements `Item.Description`.
- `SetMenuDetail` rows discriminated by `DetailType` (`COMPONENT` | `CHOICE_CATEGORY`) — see §3.7.4 for full entity structure.

> Note: a SET_MENU item is itself an Item — it can be added to a ticket, has its own price (via `PriceEntry`), and VAT.

Source: `src/Rpom.Domain/Menu/SetMenu.cs`, `src/Rpom.Domain/Menu/SetMenuDetail.cs`, `src/Rpom.Domain/Menu/SetMenuDetailType.cs`

### 3.7.4. SetMenuDetail

Detail rows attached to a SET_MENU, discriminated by `DetailType` (`COMPONENT` | `CHOICE_CATEGORY`). Unified `DisplayOrder` allows components and choice categories to be interleaved in the UI.

**Fields:**

| Field | Type | Notes |
|---|---|---|
| `Id` | PK | |
| `SetMenuItemId` | FK → SetMenu (Item.Id) | Only SET_MENU items can have details |
| `DetailType` | enum string | `COMPONENT` or `CHOICE_CATEGORY` |
| `ComponentItemId` | int? nullable | Ref to a SINGLE Item; NULL when `DetailType = CHOICE_CATEGORY` |
| `ChoiceCategoryId` | int? nullable | FK → ChoiceCategory; NULL when `DetailType = COMPONENT` |
| `Quantity` | decimal? nullable | How many of this item (COMPONENT); NULL when CHOICE_CATEGORY |
| `IsFixed` | bool? nullable | `true` = mandatory; `false` = optional; NULL when CHOICE_CATEGORY |
| `DisplayOrder` | short | Unified ordering for UI rendering |
| `CreatedAt` | datetime2(3) | |
| `UpdatedAt` | datetime2(3) | |

> **Important for COMPONENT type:** the item does NOT add price to the set, regardless of whether it is kept or skipped (BR-35).
>
> **Nullable note:** `ComponentItemId`, `Quantity`, and `IsFixed` are only set when `DetailType = COMPONENT`. These fields are NULL when `DetailType = CHOICE_CATEGORY`. Conversely, `ChoiceCategoryId` is NULL when `DetailType = COMPONENT`.

## 3.8. Choice Category (CC)

A **reusable group of selectable options** that can be attached to SET_MENU items.

**Fields:**
- `Id` (PK), `Name` (e.g., "Sauce", "Topping", "Drink Choice"), `Note` (nullable).
- `MinChoice` (short, default 1) — minimum number of options customer must select.
- `MaxChoice` (short, nullable) — maximum; NULL = unlimited.
- `DisplayOrder`, `IsActive`, `CreatedAt`, `UpdatedAt`.

> Choice Categories are defined in their own master data screens, **independent of any specific SET_MENU**, and can be reused across multiple SET_MENU items. They are NOT used for SINGLE items.

Source: `src/Rpom.Domain/Menu/ChoiceCategory.cs`

## 3.9. Modifier *(modifier IS an Item)*

A **modifier option** inside a Choice Category. **A Modifier IS an Item** — same row in the `Item` master table that can also be sold standalone OR a pure-attribute Item with BasePrice=0.

Linked into a Choice Category via the `Modifier` junction (M:N `ChoiceCategory ↔ Item`). The junction holds:

**Fields:** `ChoiceCategoryId` (PK, FK), `ItemId` (PK, FK), `ExtraPrice` (decimal — fixed amount added when selected, × quantity at order time), `MinPerModifier` (int, default 0), `MaxPerModifier` (int, default 1), `DisplayOrder`, `IsActive`, `CreatedAt`, `UpdatedAt`.

> **Important:** Modifiers CAN add price to the SET_MENU (via `ExtraPrice`); main components CANNOT.
>
> **Why "Item, not separate Modifier entity"?** Matches F2 RESCHOICESET design — avoids duplicating ItemMaster metadata (name, image, code). Same Item can be modifier option in multiple Choice Categories with different extra prices.

Source: `src/Rpom.Domain/Menu/Modifier.cs`

## 3.10. SetMenu (1:1 marker)

1:1 specialization of Item for SET_MENU aspect. **PK = FK = ItemId.** Existence of row = marker "this Item is a SET_MENU". Components + choice categories captured in `SetMenuDetail`.

**Fields:** `ItemId` (PK), `Description` (nullable), `CreatedAt`, `UpdatedAt`.

Source: `src/Rpom.Domain/Menu/SetMenu.cs`

## 3.11. Price Table *(2-level structure)*

A **named pricing strategy container** organized in 2 levels: a `PriceTable` header (strategy theme + optional validity window) owning 1..N `PriceVariant` children. Each `PriceVariant` is a "cot gia" (price column) — a conditional pricing scenario with its own applicability conditions and its own set of `PriceEntry` (Item → Price) rows.

### PriceTable (strategy container)

**Fields:** `Id`, `Code`, `Name`, `Description`, `BeginDate` (nullable), `EndDate` (nullable), `IsActive`, `CreatedAt`, `UpdatedAt`.

### PriceVariant ("cot gia")

**Fields:**
- `Id`, `PriceTableId` (FK — mandatory, cannot exist standalone).
- `Code` (unique within PriceTable: `V_DEFAULT`, `V_HAPPY_HOUR`), `Name`, `Description` (nullable).
- `BeginTime` / `EndTime` (`TimeOnly`, nullable) — daily time window.
- `DayMask` (`int?`, nullable) — **bitmask** (Mon=1, Tue=2, Wed=4, Thu=8, Fri=16, Sat=32, Sun=64). NULL = all days. Replaces the earlier comma-separated CSV design.
- `AppliesToAllAreas` (`bool`, default true) — true = applies to every Area; false = only Areas in `PriceVariantArea` junction.
- `IsActive`, `CreatedAt`, `UpdatedAt`.
- `Specificity` (computed) — number of dimensions specified (0..3), used for conflict resolution.

### PriceEntry (Item × Variant → Price)

`(Id, PriceVariantId, ItemId, Price, IsVatIncluded, CreatedAt, UpdatedAt)` mappings via `PriceEntry`. Each entry belongs to a specific `PriceVariant` (not the parent `PriceTable`). Same Item can have different prices under different variants.

### PriceVariantArea (junction)

Only meaningful when `PriceVariant.AppliesToAllAreas = false`. Composite PK `(PriceVariantId, AreaId)` with `CreatedAt` audit field.

### Resolution at order time

System calls `fn_GetItemPrice(item_id, area_id, at)` which:
1. Filters parent `PriceTable.IsActive = true` and date window covers today.
2. Filters `PriceVariant.IsActive = true` and time/day/area conditions match.
3. ORDER BY variant specificity + priority, take TOP 1.
4. Returns the matching variant's `PriceEntry.Price` for that Item.

### UI

The PriceTable detail screen displays a grid pivot: **rows = Items, columns = PriceVariants, cells = PriceEntry.Price**. Owner edits inline or bulk-imports from Excel.

Sources: `src/Rpom.Domain/Menu/PriceTable.cs`, `src/Rpom.Domain/Menu/PriceVariant.cs`, `src/Rpom.Domain/Menu/PriceEntry.cs`, `src/Rpom.Domain/Menu/PriceVariantArea.cs`

## 3.12. Tax & Service Charge

Global configuration:
- Items carry their own `VatPercent` (decimal, e.g. 10.00 for 10%).
- Areas carry `ServiceChargePercent` and `ServiceChargeVatPercent`.
- `Ticket` snapshots these values on open; re-snapshot on table transfer.
- Per-item VAT can be set in `PriceEntry.IsVatIncluded`.

No separate Tax entity — all handled by per-item/per-area columns.

## 3.13. Payment Method

A method enabled for the restaurant. v1 seeds: `CASH` and `QR`. `CARD` deferred to v2. Each can be enabled/disabled.

**Fields:** `Id` (PK), `Code` (CASH | QR | CARD - future), `Name`, `Description` (nullable), `DisplayOrder`, `IsActive`, `CreatedAt`, `UpdatedAt`.

**Constants** (`PaymentMethodCodes.cs`): `Cash = "CASH"`, `Qr = "QR"`.

Source: `src/Rpom.Domain/Sales/PaymentMethod.cs`, `src/Rpom.Domain/Sales/PaymentMethodCodes.cs`

## 3.14. Shift

A work period definition with `BeginTime` and `EndTime`. Cashiers select a shift when opening a cash drawer session.

**Fields:** `Id` (PK), `Code` (e.g. `S_MORNING`), `Name`, `BeginTime` (TimeOnly), `EndTime` (TimeOnly), `IsNextDay` (bool — true when EndTime ≤ BeginTime, e.g. night shift 22:00→06:00), `Note` (nullable), `IsActive`, `CreatedAt`, `UpdatedAt`.

Source: `src/Rpom.Domain/Operations/Shift.cs`

## 3.15. Printer

A physical printer added to the system. Assignment XOR by Type: `KITCHEN` → `KitchenStationId` set, `CounterId` NULL; `CASHIER` → `CounterId` set, `KitchenStationId` NULL.

**Fields:** `Id`, `Code`, `Name`, `Type` (KITCHEN | CASHIER), `KitchenStationId` (nullable, FK), `CounterId` (nullable, FK), `IpAddress` (nullable), `PrinterName` (nullable — OS-level printer name), `PrintCopy` (short, default 1), `IsActive`, `CreatedAt`, `UpdatedAt`.

> No separate `port` field — IP address is stored as a single string.

Source: `src/Rpom.Domain/Operations/Printer.cs`, `src/Rpom.Domain/Operations/PrinterType.cs`

## 3.16. Staff Account

A user account. Identity for all auth + audit.

**Fields:** `Id` (PK), `Username` (unique), `PasswordHash` (BCrypt), `FullName`, `Phone` (nullable), `Email` (nullable), `RoleId` (FK → Role), `IsActive` (bool), `IsLocked` (bool — manual lock by Owner, separate from IsActive), `LastLoginAt` (datetime, nullable), `CreatedAt`, `UpdatedAt`.

Source: `src/Rpom.Domain/Access/StaffAccount.cs`

## 3.17. Discount Policy

A discount rule. Multiple policies coexist at the same time. Two types (see `DiscountType.cs`): `TICKET_THRESHOLD` or `QUANTITY_ITEM`.

### 3.17.1. Ticket-level Discount (TICKET_THRESHOLD)

Triggered by total ticket subtotal.
- Condition rows each have: `ThresholdAmount` (ticket subtotal must be ≥ this), `AreaId?` (optional scope), `ApplyType` (PERCENT or FIXED), `DiscountValue`, `DisplayOrder`.
- Example: "If ticket ≥ 500,000d → discount 10%" or "→ discount 50,000d".
- PERCENT: sets `Ticket.DiscountPercent` → each OrderItem gets `TicketDiscountPercent`.
- FIXED: converted to `% = fixedValue / currentSubtotal`. The percent-derived value automatically adjusts to the exact fixed amount.

### 3.17.2. Quantity-based Discount (QUANTITY_ITEM)

Triggered by quantity of a specific item.
- Condition rows each have: `ItemId`, `QuantityThreshold` (total quantity must be ≥ this), `AreaId?`, `ApplyType`, `DiscountValue`, `DisplayOrder`.
- Example: "If customer buys ≥ 5 Pho → 15% off all Pho".
- PERCENT: sets `OrderItem.LineDiscountPercent = X` on matching items only.
- FIXED: converted to percent same as ticket-level.

### 3.17.3. 1-Cap Discount Rule

Per line, **only one discount source applies**: the larger of `|LineDiscount|` vs `|TicketDiscount|` wins, the loser is zero. In practice they never conflict because a ticket has at most one policy, and the policy is either TICKET or QUANTITY type.

### 3.17.4. Policy-level Configuration

- `Code` (unique, ≤20), `Name` (≤150), `Description?` (≤500).
- `DiscountType`: `TICKET_THRESHOLD` | `QUANTITY_ITEM`.
- `IsAutoApply`: true = server auto-applies on SendOrder; false = cashier picks manually via `POST .../discount-policy`.
- `DaysOfWeek`: comma-separated "1,2,3,4,5" (1=Monday..7=Sunday); null = all days.
- `IsActive`: manually turn on/off.
- Conditions validated: discriminator (correct fields per type), no duplicate triggers, referenced ItemId/AreaId exist.

### 3.17.5. Auto-apply vs Manual

- **Auto-apply:** After SendOrder copies cart→OrderItem and recomputes the ticket, the server evaluates all `IsAutoApply=true, IsActive=true` policies via `DiscountEvaluator`. The best match (highest DiscountValue) wins and is applied automatically. FE does nothing.
- **Manual apply:** Cashier calls `POST api/cashier/tickets/{id}/discount-policy` with a `discountPolicyId`. Works for any active policy (including `IsAutoApply=false`). Only one policy at a time — remove first to switch.
- **Remove:** `DELETE api/cashier/tickets/{id}/discount` clears all discount fields and recomputes. Idempotent.

> **Important: there is no ad-hoc cashier discount.** All discounts must come from policies. If a special discount is needed, Owner pre-creates a Manual policy (e.g., "Compensation 10%") that the cashier can pick.

Source: `src/Rpom.Domain/Operations/DiscountPolicy.cs`, `src/Rpom.Domain/Operations/DiscountPolicyCondition.cs`, `src/Rpom.Domain/Operations/DiscountType.cs`, `src/Rpom.Domain/Operations/DiscountApplyType.cs`

## 3.18. Cancellation Reason

A **lookup table** of pre-defined cancellation reasons. Owner manages the list per restaurant.

**Fields:** `Id` (PK), `Code` (CUS_CHANGE_MIND | OUT_OF_STOCK | WRONG_DISH | FOREIGN_OBJECT | QUALITY | OTHER), `Name`, `DisplayOrder`, `IsActive`, `CreatedAt`, `UpdatedAt`.

Source: `src/Rpom.Domain/Sales/CancellationReason.cs`

## 3.19. e-Invoice (Hoa don dien tu)

A VAT invoice request record. 1:1 specialization of Ticket — PK = FK = TicketId. When a customer requests one, the cashier inputs:
- `CustomerName`, `TaxCode`, `Address`, `Email`.

**Fields:** `TicketId` (PK), `CustomerName`, `TaxCode` (nullable), `Address` (nullable), `Email` (nullable), `IssuedAt` (nullable), `ExternalInvoiceNumber` (nullable — for future integration), `Notes` (nullable), `CreatedAt`, `UpdatedAt`.

> The data is stored in a **dedicated `EInvoice` table**, designed to hold all fields required by Vietnamese tax authorities and ready for **future integration** with e-invoice providers (VNPT, MISA, Viettel) — though the integration itself is **out of scope** for this version.

Source: `src/Rpom.Domain/Sales/EInvoice.cs`

## 3.20. Denomination

VND cash denomination lookup. Used by `CashDrawerCashCount` for cashier open/close cash counting.

**Fields:** `Id` (PK), `FaceValue` (decimal: 500000, 200000, 100000, ...), `Name`, `DisplayOrder`, `IsActive`, `CreatedAt`, `UpdatedAt`.

Source: `src/Rpom.Domain/Sales/Denomination.cs`

## 3.21. Kitchen Station

A **physical or logical kitchen sub-area** that handles a subset of items (e.g., "Bep Nong", "Bep Lanh", "Bar", "Pha che"). Items are routed to one or more Kitchen Stations based on their `Item.KitchenStationId`. Each Kitchen Station typically has its own KDS terminal and printer.

**Fields:** `Id` (PK), `Code` (e.g. BN, BL, BAR), `Name`, `Description` (nullable), `DisplayOrder`, `IsActive`, `CreatedAt`, `UpdatedAt`.

> Note: Kitchen Routing is not a separate entity. Items carry `KitchenStationId` directly, and routing rules are per-Item. There is no `KitchenRouting` junction table for (Item, Area) → Station routing in v1.

Source: `src/Rpom.Domain/Operations/KitchenStation.cs`

## 3.22. ItemUoM Conversion

Per-item table declaring **alternative units** of an Item (beyond its `BaseUomId`) and the factor to convert each back to the base unit.

**Structure:**
| Field | Type | Notes |
|---|---|---|
| `Id` | PK | |
| `ItemId` | FK Item | Owner item |
| `UomId` | FK Uom | Alternative unit |
| `FactorToBase` | decimal | 1 `<Uom>` = factor × BaseUom |
| `IsActive` | bool | Enable/disable conversion |
| `CreatedAt` | datetime2(3) | |
| `UpdatedAt` | datetime2(3) | |

> Conversion is **per-item** (not global) because the same unit "chai" means different volumes for different products (chai nuoc mam = 750ml, chai bia = 330ml).

Source: `src/Rpom.Domain/Inventory/ItemUomConversion.cs`

## 3.23. BOM Line *(cong thuc che bien — recipe line)*

A line in the **recipe** of a sellable Item that has `HasRecipe = true`. Self-referencing M:N on Item — a sellable Item consumes raw-material Items.

**Structure:**
| Field | Type | Notes |
|---|---|---|
| `Id` | PK | |
| `SellableItemId` | FK Item | The Hang ban item with `HasRecipe = true` |
| `MaterialItemId` | FK Item | The Nguyen vat lieu item being consumed |
| `Quantity` | decimal | Quantity required per 1 unit of the sellable item |
| `UomId` | FK Uom | Unit used in the recipe |
| `IsActive` | bool | Enable/disable recipe line |
| `CreatedAt` | datetime2(3) | |
| `UpdatedAt` | datetime2(3) | |

**Constraints:**
- `SellableItemId` must have `HasRecipe = true`.
- `MaterialItemId` must have `IsStockable = true`.
- No self-loop (`SellableItemId ≠ MaterialItemId`).
- `(SellableItemId, MaterialItemId)` unique (one row per ingredient per recipe).

Source: `src/Rpom.Domain/Inventory/BomLine.cs`

## 3.24. Item Stock

The **current quantity in stock** for an Item — 1:0..1 with Item (only `IsStockable=true` items have a row).

**Structure:**
| Field | Type | Notes |
|---|---|---|
| `ItemId` | PK, FK → Item | 1 row per stockable item |
| `CurrentQty` | decimal | Ton hien tai (in `Item.BaseUomId`) |
| `ReservedQty` | decimal, default 0 | (v1 optional) Reserved for sent-but-not-cooked orders |
| `LastMovementAt` | datetime, nullable | Snapshot of latest update |
| `UpdatedAt` | datetime | Poll cursor for stock dashboard + AI low-stock alert |

**Which items have an ItemStock row?**

| Item | Root | `HasRecipe` | Has ItemStock row? |
|---|---|---|---|
| Nguyen vat lieu (e.g., Bo) | Nguyen vat lieu | — (N/A) | Yes |
| Sellable + sold-as-is (e.g., Coca lon, khan) | Hang ban | `false` | Yes |
| Sellable + cooked from recipe (e.g., Pho Bo) | Hang ban | `true` | No (consumption tracked via its BomLines into materials) |

**Relationship with StockMovement:**
- `ItemStock` = materialized current (fast read, 1 number)
- `StockMovement` (§3.25) = source-of-truth ledger
- Every write to `StockMovement` updates `ItemStock.CurrentQty` transactionally

Source: `src/Rpom.Domain/Inventory/ItemStock.cs`

## 3.25. Stock Movement *(so cai ton — append-only ledger)*

Append-only log of every stock change. Source of truth for inventory history.

**Structure:**
| Field | Type | Notes |
|---|---|---|
| `Id` | PK | |
| `ItemId` | FK Item (stockable) | |
| `MovementType` | enum string | `STOCK_IN` / `ADJUST_IN` / `ADJUST_OUT` / `DEDUCT` / `RETURN_IN` |
| `QtyInBase` | decimal, signed | Negative for OUT/DEDUCT, positive for IN |
| `BalanceAfter` | decimal | Snapshot of stock after this row |
| `ReferenceType` | string, nullable | `ORDER_DISH` / `MANUAL` / `ORDER_RETURN` / `ORDER_RETURN_COMPONENT` |
| `ReferenceId` | bigint, nullable | e.g., OrderItem Id that triggered DEDUCT |
| `Reason` | string, nullable | Required for ADJUST_*; optional for STOCK_IN |
| `CreatedByStaffId` | FK Account | Who performed the movement |
| `CreatedAt` | datetime | |

**Five movement types:**

| Type | Direction | Trigger | Source |
|---|---|---|---|
| `STOCK_IN` | + | Owner nhap kho moi | Manual |
| `ADJUST_IN` | + | Owner dieu chinh tang (kiem ke thay them, hoan lai) | Manual |
| `ADJUST_OUT` | − | Owner ghi nhan hao hut / hu hong / do be / kiem ke hut | Manual |
| `DEDUCT` | − | OrderItem chuyen PENDING → PROCESSING | Automatic (system) |
| `RETURN_IN` | + | Hoan kho khi bep xu ly dong tra hang | Automatic (system) |

> No reversal flow in v1: a `DEDUCT` row stays even if the OrderItem is later cancelled — once the dish entered PROCESSING, the ingredients are considered consumed (cooked). Manager can post a compensating `ADJUST_IN` if appropriate.

Source: `src/Rpom.Domain/Inventory/StockMovement.cs`, `src/Rpom.Domain/Inventory/StockMovementType.cs`, `src/Rpom.Domain/Inventory/StockMovementReferenceType.cs`

## 3.26. ItemAreaLock

Locks an Item at a specific Area — prevents the Item from being ordered in that Area (e.g., out-of-stock in one area but available in another).

**Fields:** `ItemId` (PK, FK → Item), `AreaId` (PK, FK → Area), `LockedByStaffId` (int), `Note` (nullable), `LockedAt` (datetime), `IsIngredientLock` (bool — true = cascade from IngredientLock, false = manual F5 lock).

Source: `src/Rpom.Domain/Operations/ItemAreaLock.cs`

### 3.26.1. IngredientLock

A **system-wide stock-out lock** for a NGUYEN LIEU (material/ingredient) — not per-Area/Station, because inventory is shared across the entire restaurant. Presence of a row = ingredient is locked. PK = FK = `ItemId`.

When an ingredient is locked, all `HasRecipe=true` Items that consume it (via `BomLine`) get cascaded locks via `ItemAreaLock` rows with `IsIngredientLock=true`. This prevents ordering any dish that depends on the locked ingredient.

**Fields:**

| Field | Type | Notes |
|---|---|---|
| `ItemId` | int PK, FK → Item | The ingredient being locked |
| `LockedByStaffId` | int | Who locked it |
| `Note` | string? nullable | Optional reason |
| `LockedAt` | datetime | When locked |

Source: `src/Rpom.Domain/Operations/IngredientLock.cs`

## 3.27. PosTerminal

POS terminal device. Tied to a Counter. Used for device-level binding (CustomerDisplay, etc.).

**Fields:** `Id`, `CounterId` (FK), `Name`, `DeviceToken`, `LastSeenAt` (nullable), `IsActive`, `CreatedAt`, `UpdatedAt`.

Source: `src/Rpom.Domain/Operations/PosTerminal.cs`

## 3.28. CustomerDisplay

Customer-facing display screen (man hinh huong khach). 1:1 bound to a `PosTerminal`. Polls via `DeviceToken`; displays QR PENDING of the bound terminal, shows `IdleMediaUrl` when idle.

**Fields:** `Id`, `PosTerminalId` (FK, 1:1), `Name`, `DeviceToken`, `ActivatedClientId` (nullable — 1 token only 1 device), `ActivatedAt` (nullable), `IdleMediaUrl` (nullable), `LastSeenAt` (nullable), `IsActive`, `CreatedAt`, `UpdatedAt`.

Source: `src/Rpom.Domain/Operations/CustomerDisplay.cs`

## 3.29. ConfigValue

Flat key-value store for runtime configuration. `Code` = PK string; `Value` always stored as text and parsed by caller. Defaults seeded idempotently on startup.

**Fields:** `Code` (PK, e.g. "reservation.pre_buffer_minutes"), `Value` (string, nullable), `ValueType` (BOOL | TEXT | NUMBER | TIME), `Description` (nullable), `UpdatedAt`, `UpdatedByStaffAccountId` (nullable).

Source: `src/Rpom.Domain/Configuration/ConfigValue.cs`

## 3.30. RoundingConfig

Per-field rounding precision. `KeyCode` = PK (e.g. "I_ROUNDLINESUBTOTAL"). `Digits` = decimal places. Seeded idempotently.

**Fields:** `KeyCode` (PK), `Digits` (short), `Description` (nullable), `CreatedAt`, `UpdatedAt`.

Source: `src/Rpom.Domain/Configuration/RoundingConfig.cs`

## 3.31. PrintConfig

Maps a `(scope, PrintType)` to the Windows printer name. Scope is Counter (cashier: TAM_TINH/KET_THUC) XOR KitchenStation (kitchen: BEP).

**Fields:** `Id`, `CounterId` (nullable, XOR), `KitchenStationId` (nullable, XOR), `PrintType` (TAM_TINH | KET_THUC | BEP), `PrinterName`, `UpdatedAt`.

Source: `src/Rpom.Domain/Operations/PrintConfig.cs`

## 3.32. PrintTemplate

A DevExpress `.repx` layout uploaded via ERP. One active template per `PrintType`. Version is a monotonic counter bumped on each upload.

**Fields:** `Id`, `PrintType`, `Name`, `FileContent` (byte[]), `Version` (int), `UpdatedAt`.

Source: `src/Rpom.Domain/Operations/PrintTemplate.cs`

## 3.33. PrintJob

A queued print request. Created by API triggers (SendOrder, CloseTicket) or by the cashier (tam tinh / ket thuc). Polled by the Windows Print Service.

**Lifecycle:** `PENDING → PRINTED | FAILED`. Reprint = a brand new PrintJob.

**Fields:** `Id`, `PrintType` (TAM_TINH | KET_THUC | BEP), `EntityType` (TICKET | ORDER_ITEM | ORDER_ITEM_DETAIL), `EntityId`, `PrinterName`, `CounterId` (nullable), `KitchenStationId` (nullable), `Status` (PENDING | PRINTED | FAILED), `ErrorMessage` (nullable), `CreatedAt`, `PrintedAt` (nullable).

Sources: `src/Rpom.Domain/Operations/PrintJob.cs`, `src/Rpom.Domain/Operations/PrintJobStatus.cs`, `src/Rpom.Domain/Operations/PrintType.cs`, `src/Rpom.Domain/Operations/PrintEntityType.cs`

## 3.34. StaffNotification

Broadcast operational notification to staff terminals (Cashier / Order Staff), scoped by Counter. FE polls by the staff's current counter. v1 use: item out-of-stock / back-in-stock.

**Types:** `ITEM_OUT_OF_STOCK` | `ITEM_BACK_IN_STOCK` (see `StaffNotificationType.cs`).

**Fields:** `Id`, `CounterId` (FK), `AreaId` (FK, nullable), `Type`, `Title`, `Body`, `RefItemId` (nullable, soft ref — no FK), `CreatedByStaffId`, `CreatedAt`.

Source: `src/Rpom.Domain/Operations/StaffNotification.cs`, `src/Rpom.Domain/Operations/StaffNotificationType.cs`

## 3.35. NotificationReadState

Per-staff read cursor for broadcast notifications of a counter. Badge unread = count of notifications with `Id > LastReadNotificationId`.

**Fields:** `StaffAccountId` (PK), `CounterId` (PK), `LastReadNotificationId`, `UpdatedAt`.

Source: `src/Rpom.Domain/Operations/NotificationReadState.cs`

## 3.36. KitchenOrderPin

Pins an Order to the top of a specific Kitchen Station's KDS screen. Each kitchen station pins independently — the same Order can be pinned by different stations. Pinned orders float above unpinned ones within the same area; later pins (higher `PinnedAt`) sit above earlier pins. Unpin = delete the row.

Composite PK `(KitchenStationId, OrderId)`.

**Fields:**

| Field | Type | Notes |
|---|---|---|
| `KitchenStationId` | int PK, FK → KitchenStation | Which kitchen station |
| `OrderId` | long PK, FK → Order | Which order to pin |
| `PinnedAt` | datetime | Pin timestamp — sorted descending |
| `PinnedByStaffId` | int | Kitchen staff who pinned (soft ref) |

Source: `src/Rpom.Domain/Operations/KitchenOrderPin.cs`

## 3.37. AI AI Related Entities

### AiConversation
Chat session between Manager/Owner and the AI Operations Assistant. Private to `OwnerStaffId`.

**Status:** `ACTIVE` | `ENDED`.

**Fields:** `Id`, `OwnerStaffId` (FK), `Title` (nullable), `Status`, `StartedAt`, `EndedAt` (nullable), `MessageCount`, `CreatedAt`, `UpdatedAt`.

### AiMessage
Single message in an `AiConversation`.

**Role:** `USER` | `ASSISTANT` | `TOOL_CALL` | `SYSTEM`.

**Fields:** `Id`, `ConversationId` (FK), `Role`, `Content`, `SequenceNumber`, `TokenCount` (nullable), `CreatedAt`.

### AiToolCallLog
Audit trace of tool invocations within an ASSISTANT message.

**Status:** `SUCCESS` | `ERROR` | `TIMEOUT` | `REJECTED_PERMISSION`.

**Fields:** `Id`, `MessageId` (FK), `ToolName`, `InputJson`, `OutputJson` (nullable), `Status`, `ErrorMessage` (nullable), `LatencyMs` (nullable), `CreatedAt`.

### AiNotification
Proactive cron-driven notification from AI Operations Assistant.

**Type:** `LOW_STOCK` | `EOD_SUMMARY`.

**Status:** `UNREAD` | `READ` | `DISMISSED` | `ARCHIVED`.

**Fields:** `Id`, `RecipientStaffId` (FK), `Type`, `Title`, `Body`, `RefItemId` (nullable), `RefCounterId` (nullable), `Status`, `ReadAt` (nullable), `DismissedAt` (nullable), `TriggeredByCronAt`, `CreatedAt`, `UpdatedAt`.

### RagDocumentChunk
Indexed content chunk for retrieval-augmented generation (RAG). Uses pgvector for semantic search.

**SourceType:** `GLOSSARY` | `BUSINESS_RULE` | `PROCESS_PLAYBOOK` | `AI_SPEC`.

**Fields:** `Id`, `SourceType`, `SourceRef`, `ChunkText`, `ChunkOrder`, `Embedding` (pgvector), `EmbeddingModel` (nullable), `TokenCount` (nullable), `IsActive`, `IndexedAt`, `CreatedAt`, `UpdatedAt`.

Sources: `src/Rpom.Domain/Ai/*.cs`

---

## 3.38. DomainVersion *(Aggregate polling version)*

Aggregate snapshot version per logical scope. FE clients poll `GET /api/sync/versions?scopes=...` at a low frequency to detect cross-row changes cheaply. Not a business entity — infrastructure for the polling real-time mechanism.

**Fields:**

| Field | Type | Notes |
|---|---|---|
| `Scope` | string PK | Catalog scope key (MENU, PRICING, FLOOR_PLAN, KITCHEN, ACCESS, CONFIG) |
| `Version` | long | Monotonic counter; +1 on each bump |
| `UpdatedAt` | datetime2(3) | Timestamp of the latest bump |
| `UpdatedBySource` | string, nullable | Annotation of the latest bump (e.g. "Uom.Create(id=11)") |

> Mutated only by `IVersionService.BumpAsync` via atomic UPSERT. Command handlers never write to this table directly.

Source: `src/Rpom.Domain/Common/DomainVersion.cs`

---

# 4. Operational Entities

## 4.1. Ticket

The **central transactional entity**. Represents a customer session at a table — opened when the customer is seated, closed when payment is complete.

**Lifecycle (state machine):**
```
OPEN  →  CLOSED           (cashier closes after payment complete)
OPEN  →  CANCELLED        (ticket cancelled with reason)
```

> Both `CLOSED` and `CANCELLED` are hard terminal — no reopen flow. To re-emit a bill post-close, open a NEW Ticket.

**Key fields:** `Id`, `Code` (auto-generated business code), `TableId` (FK), `AreaId` (denorm), `CounterId` (denorm), `CashDrawerSessionId` (FK), `ShiftId` (FK), `GuestCount`, `WaiterStaffId` (FK, nullable), `ManagerStaffId` (FK, nullable), `Status` (OPEN | CLOSED | CANCELLED), `OpenedAt`, `ClosedAt` (nullable), `CancelledAt` (nullable), `CancellationReasonId` (nullable), `CancellationNote` (nullable), `Notes` (nullable, general-purpose note field).

**Money fields (computed snapshots, recomputed on every mutation while OPEN):**

| Field | Meaning |
|---|---|
| `Subtotal` | Σ OrderItem.LineSubtotal — gross, before discount/SC/VAT |
| `DiscountPercent` | Ticket-level discount % (from policy or 0) |
| `DiscountPolicyId` | Which policy is applied (null = none) |
| `DiscountAmount` | Total discount = LineDiscountTotal + TicketDiscountTotal |
| `LineDiscountTotal` | Σ OrderItem.LineDiscountAmount |
| `TicketDiscountTotal` | Σ OrderItem.TicketDiscountAmount |
| `ServiceChargePercent` | Snapshot from Area at open; re-snapshot on table transfer |
| `ServiceChargeVatPercent` | Snapshot from Area at open |
| `ServiceChargeAmount` | Σ OrderItem.ServiceChargeAmount |
| `VatPercent` | Legacy header field (not used by recompute; VAT is per-line) |
| `VatAmount` | Σ OrderItem.VatAmount |
| `TotalAmount` | Subtotal − Discount + SC + VAT = what customer pays |
| `RoundingAdjustment` | TotalAmount − (Subtotal − Discount + SC + VAT) — printed as "Lam tron ±X" |
| `PaidAmount` | Σ TicketPaymentDetail.Amount for SUCCESS rows |
| `RefundAmount` | MAX(0, PaidAmount − TotalAmount) |
| `ChangeAmount` | Cash change given back (overpay refund) |
| `Version` | Optimistic concurrency token (int) |
| `GuestQrToken` | Nullable opaque 20-char token for QR self-order |
| `GuestQrGeneratedAt` | Nullable timestamp when token was generated |
| `ReservationId` | FK → Reservation (nullable), set when seated from reservation |

Source: `src/Rpom.Domain/Sales/Ticket.cs`, `src/Rpom.Domain/Sales/TicketStatus.cs`

## 4.2. Order *(kitchen-order batch)*

A **batch of dishes sent to the kitchen** from a Ticket. One Ticket can have multiple Orders (multiple "send waves"). Each Order has a sequential `OrderNumber` (1, 2, 3...) within its ticket. At most one Order is DRAFT at any time (the current cart).

**Lifecycle (state machine):**
```
DRAFT  →  SENT  →  PROCESSING  →  DONE
   ↓
DELETED                 (DRAFT scrapped — all dishes removed or ticket closed)
```

**Key fields:** `Id`, `TicketId`, `OrderNumber` (short, sequential), `Status` (DRAFT | SENT | PROCESSING | DONE | DELETED), `SentAt` (nullable), `CreatedByStaffId` (nullable — NULL for Guest self-order), `Notes` (nullable), `CreatedAt`, `UpdatedAt`, `Version` (optimistic concurrency).

**Partial Send:** When the cashier sends only a subset of cart items (`CartItemIds` provided), the kept items are moved to a **new DRAFT Order** (next OrderNumber), and the current Order (now containing only the selected items) flips to SENT.

Source: `src/Rpom.Domain/Sales/Order.cs`, `src/Rpom.Domain/Sales/OrderStatus.cs`

## 4.3. CartItem *(cart line in a DRAFT Order)*

A **line in a DRAFT Order** — the "cart" mechanism. Captures what the staff has selected but not yet sent to the kitchen. Mutable while the parent Order is in DRAFT.

**Snapshot fields:** `ItemCode`, `ItemName`, `UomCode`, `UomName`, `UnitPrice`, `ChoicePricePerUnit`, `VatPercent`, `ServiceChargePercent`, `ServiceChargeVatPercent`.

**Money fields:** `LineSubtotal`, `ServiceChargeAmount`, `VatItemAmount`, `VatScAmount`, `VatAmount`, `LineTotal`.

For SET_MENU items: selected components/modifiers captured in `CartItemDetail` (discriminated by `ComponentType`: MAIN_COMPONENT or MODIFIER).

Source: `src/Rpom.Domain/Sales/CartItem.cs`, `src/Rpom.Domain/Sales/CartItemDetail.cs`, `src/Rpom.Domain/Sales/ComponentType.cs`

## 4.4. OrderItem *(line sent to kitchen, with own lifecycle)*

A **dish that has been sent to the kitchen** — has its own kitchen-side state machine. Created when the parent Order goes DRAFT → SENT.

**Lifecycle (state machine):**
```
PENDING  →  PROCESSING  →  READY  →  DONE
                                         ↑
CANCELLED     ← reachable from PENDING only
```

**Discount fields:** `LineDiscountPercent`, `LineDiscountAmount`, `TicketDiscountPercent`, `TicketDiscountAmount`, `TotalDiscountAmount`.

**Money fields:** `LineSubtotal`, `ServiceChargeAmount`, `VatItemAmount`, `VatScAmount`, `VatAmount`, `LineTotal`.

**KitchenStationId** — snapshot from Item at send time. Does NOT change if admin updates Item.KitchenStationId later.

For SET_MENU dishes, components/modifiers captured in `OrderItemDetail` (mirrors `CartItemDetail`).

**Damaged-dish refund pattern:** When a DONE dish needs to be refunded, a NEW `OrderItem` row is created with NEGATIVE `Quantity`, `OriginalOrderItemId` pointing back to the original DONE row.

Source: `src/Rpom.Domain/Sales/OrderItem.cs`, `src/Rpom.Domain/Sales/OrderItemStatus.cs`, `src/Rpom.Domain/Sales/OrderItemDetail.cs`

## 4.5. Ticket Payment Detail

A **single payment event** against a ticket. A ticket can have **multiple** payment details.

**Lifecycle:** `PENDING → SUCCESS` (cashier confirms / vendor callback), `PENDING → CANCELLED` (cashier cancels), `SUCCESS → DELETED` (soft-delete for audit).

**Fields:** `Id`, `TicketId` (FK), `PaymentMethodId` (FK), `Amount`, `Status` (PENDING | SUCCESS | CANCELLED | DELETED), `ProcessedAt` (nullable), `ProcessedByStaffId` (FK), `TransactionRef` (nullable — vendor transaction id for QR), `ExpiresAt` (nullable — TTL for pending QR), `PosTerminalId` (nullable), `ParentPaymentDetailId` (nullable — for payment chains/refunds), `Notes` (nullable), `CreatedAt`, `UpdatedAt`.

Source: `src/Rpom.Domain/Sales/TicketPaymentDetail.cs`, `src/Rpom.Domain/Sales/TicketPaymentStatus.cs`

## 4.6. PaymentTransaction (SePay raw record)

Raw payment transaction record from SePay webhook. Stores the bank transfer data before matching to a `TicketPaymentDetail`.

**Status:** `UNMATCHED` | `MATCHED` | `MISMATCH` | `DUPLICATE` | `IGNORED`.

**Fields:** `Id`, `Gateway` (default "SEPAY"), `GatewayTransactionId`, `BankBrand` (nullable), `AccountNumber` (nullable), `SubAccount` (nullable), `TransferType`, `TransferAmount`, `Accumulated`, `Code` (nullable), `Content` (nullable), `ReferenceCode` (nullable), `Description` (nullable), `TransactionDate`, `RawPayload` (nullable), `Status`, `MatchedReferenceCode` (nullable), `MatchedPaymentDetailId` (nullable, FK → TicketPaymentDetail), `CreatedAt`, `UpdatedAt`.

Source: `src/Rpom.Domain/Sales/PaymentTransaction.cs`, `src/Rpom.Domain/Sales/PaymentTransactionStatus.cs`

## 4.7. CashDrawerSession *(formerly "Shift Session")*

An instance of a cash drawer session **at a specific Counter**. Tracks opening / closing cash counts and variance for that counter. 1 OPEN drawer per Counter at any time (filtered unique index).

**Lifecycle:** `OPEN → CLOSED` (terminal).

**Fields:**
| Field | Type | Notes |
|---|---|---|
| `Id` | PK | |
| `CounterId` | int, FK → Counter | Which counter |
| `ShiftId` | int, FK → Shift | Work shift for this session |
| `OpenedByStaffAccountId` | int, FK | Who opened |
| `OpenedAt` | datetime | |
| `OpeningCash` | decimal | Sum of CashCount Phase=OPENING subtotals |
| `ClosedByStaffAccountId` | int, FK, nullable | Who closed (may differ from opener) |
| `ClosedAt` | datetime, nullable | |
| `ExpectedClosingCash` | decimal, nullable | OpeningCash + Σ cash payments − Σ change |
| `ActualClosingCash` | decimal, nullable | Sum of CashCount Phase=CLOSING subtotals |
| `Variance` | decimal, nullable | ActualClosingCash − ExpectedClosingCash |
| `Status` | string: OPEN / CLOSED | |
| `Notes` | string, nullable | |
| `Version` | int | Optimistic concurrency |

The cash breakdown is stored in separate `CashDrawerCashCount` rows with `Phase` = `OPENING` or `CLOSING`, each referencing a `Denomination`.

> A cash drawer session is **scoped to a Counter** — opened cash, transactions processed, and the shift report all belong to the counter at which the cashier opened the session.

Source: `src/Rpom.Domain/Sales/CashDrawer/CashDrawerSession.cs`, `src/Rpom.Domain/Sales/CashDrawer/CashDrawerStatus.cs`, `src/Rpom.Domain/Sales/CashDrawer/CashDrawerCashCount.cs`, `src/Rpom.Domain/Sales/CashDrawer/CashDrawerCashPhase.cs`

## 4.8. TicketItemSum

Pre-aggregated summary of OrderItem per Ticket. Source of truth for bill display, print, and VAT invoice line aggregation. Each row = unique bucket (Ticket × Item × Uom × UnitPrice × ChoicePricePerUnit × discount percents × VatPercent × SC percents). Maintained by app-layer `TicketSumRecomputer` (DELETE + INSERT per ticket).

Source: `src/Rpom.Domain/Sales/TicketItemSum.cs`

## 4.9. TicketInvoice

IMMUTABLE snapshot of the final bill at ticket close time. Created ONCE when ticket transitions OPEN → CLOSED. Never updated or deleted. 1:1 with Ticket.

**Header fields (snapshots from Ticket at close):** `TicketCode`, `CounterId`, `AreaId`, `ShiftId`, `TableId`, `TableCode`, `GuestCount`, `WaiterName`, `ClosedByName`, and all money snapshots.

**Lines:** `TicketInvoiceLine` — one row per `TicketItemSum` bucket at close time. Snapshot fields for display.

Source: `src/Rpom.Domain/Sales/TicketInvoice.cs`, `src/Rpom.Domain/Sales/TicketInvoiceLine.cs`

## 4.10. Audit Log

A cross-cutting record of critical actions. Append-only: INSERT only, never UPDATE or DELETE.

**Schema:** `Id`, `EntityType` (table name), `EntityId` (polymorphic — NO FK), `Action` (CREATE | UPDATE | DELETE | business actions), `ActorStaffAccountId` (nullable, soft ref — NO FK), `ActorFullName` (nullable, snapshot for resilience), `Timestamp`, `Summary` (nullable).

> Entity tables do NOT carry `CreatedById/UpdatedById` columns — actor info is captured only in `AuditLog`. Entity tables keep `CreatedAt/UpdatedAt` for polling + ordering.

Source: `src/Rpom.Domain/Audit/AuditLog.cs`

## 4.11. Reservation

A **phone-booking record** — a customer calls the restaurant, staff records a table booking for a future time. Shared by Cashier + Order Staff, scoped to a Counter.

**Status:** `BOOKED → ARRIVED / CANCELLED / NOT_ARRIVED` (lazy on read).

**Fields:** `Id`, `Code` (auto "R-{yyyy}-{id}"), `CounterId` (denorm), `CustomerName`, `CustomerPhone`, `GuestCount`, `Note` (nullable), `TargetTime`, `Status`, `ArrivedAt` (nullable), `CancelledAt` (nullable), `CancellationReasonId` (nullable), `CancellationNote` (nullable), `CreatedByStaffId`, `Version` (optimistic concurrency), `CreatedAt`, `UpdatedAt`.

### ReservationTable (junction)

`(ReservationId, TableId, CreatedAt)` — the booked tables (booking intent). Source of truth for overlap (BR-R1), floor-plan projection, and the hold badge.

**Hold mechanism (no fake ticket):** A reservation does **not** create a placeholder ticket. The hold is **derived**: a table is held whenever now falls inside a BOOKED reservation's **hold window** `[target_time − pre_buffer, target_time + grace_period]` (buffers from ConfigValue), computed at read time. Hold is **non-blocking**: a walk-in ticket may still be opened on a held table (warning only).

> Seated tickets: when the party arrives, one **independent Ticket per selected table** is opened and linked back via the nullable FK `Ticket.ReservationId`.

Source: `src/Rpom.Domain/Reservation/Reservation.cs`, `src/Rpom.Domain/Reservation/ReservationStatus.cs`, `src/Rpom.Domain/Reservation/ReservationTable.cs`

---

# 5. Key Concepts & Flags

| Concept | Description |
|---|---|
| **SINGLE vs SET_MENU (derived)** | Item Type is not a stored column. An Item is SET_MENU iff a `SetMenu` 1:1 row exists. Otherwise SINGLE. |
| **IsFixed (SetMenuDetail.Component)** | Whether a main component is mandatory. `true` → cannot be skipped at order time; `false` → customer may un-tick. |
| **MinChoice / MaxChoice** | Group-level constraint on a Choice Category. The customer's total selections within this CC must fall in this range. |
| **MinPerModifier / MaxPerModifier** | Per-option constraint inside a CC. The quantity of this specific modifier selected must fall in this range. |
| **ExtraPrice (Modifier)** | Additional price added to the set when this modifier is selected. ≥ 0. Fixed amount only. |
| **Default-tick logic** | At order time for SET_MENU items, the system auto-ticks modifiers from top down up to `MaxChoice` of each CC (when `MinChoice > 0`). |
| **Active flag (Discount Policy)** | A simple on/off switch for whether a policy is currently usable. |
| **Auto-apply flag (Discount Policy)** | If true, the policy is automatically applied when its conditions match — no cashier action needed. |
| **Multi-transaction** | A single ticket can have multiple ticket payment details (e.g., partially cash, partially QR). |
| **Discount 1-cap** | Per line, only one discount source applies: the larger of |LineDiscount| vs |TicketDiscount|, the loser is zero. |
| **Variance (Cash Drawer)** | Difference between actual and expected closing cash. Just logged, no escalation. |
| **Denomination** | A specific banknote face value (500,000d, 200,000d, 100,000d, etc.). Cashiers count cash by denomination at drawer open/close. |
| **DayMask (PriceVariant)** | Day-of-week bitmask: Mon=1, Tue=2, Wed=4, Thu=8, Fri=16, Sat=32, Sun=64. NULL = all days. |
| **Polling real-time** | FE polls via `UpdatedAt` cursor and `DomainVersion` aggregate version (incrementing counter per subsystem). No WebSocket in v1. |
| **AI Operations Assistant** | A **conversational AI** accessible from a sidebar on every screen of the ERP Web. Manager/Owner ask any operational question in Vietnamese (sales, stock, staff, menu, kitchen); the AI answers using a **whitelisted tool layer** for live data + a **RAG layer** over indexed business documentation. |

---

# 6. State Lifecycles

## 6.1. Ticket Status

```
OPEN  →  CLOSED           (cashier closes after payment complete)
OPEN  →  CANCELLED        (ticket cancelled with reason)
```

> Both CLOSED and CANCELLED are **hard terminal** — no reopen flow.

## 6.2. Order Status *(the kitchen-order batch)*

```
DRAFT  →  SENT  →  PROCESSING  →  DONE
   ↓
DELETED                  (DRAFT scrapped before send)
```

- DRAFT → SENT: staff clicks Send.
- SENT → PROCESSING: at least one OrderItem in the batch enters PROCESSING.
- PROCESSING → DONE: all OrderItems reach terminal state (auto OR manually confirmed).
- DRAFT → DELETED: all dishes removed or ticket closed without sending.

## 6.3. OrderItem Status *(the line sent to kitchen)*

```
PENDING  →  PROCESSING  →  READY  →  DONE
   ↓
CANCELLED                    (reachable ONLY from PENDING)
```

- PENDING → PROCESSING: kitchen starts cooking.
- PROCESSING → READY: kitchen marks ready.
- READY → DONE: staff serves the dish.
- PENDING → CANCELLED: order staff cancels (out-of-stock). **Only allowed before PROCESSING.** Once kitchen has started cooking, the dish CANNOT be cancelled.

> Derive `LATE` = `PROCESSING` where `now − cook_start > expected_duration`. KDS-side computed at read time — **not** a stored status.

## 6.4. Table Status

```
AVAILABLE  ↔  OCCUPIED
```

> Triggered by ticket open/close and table transfers. RESERVED not stored — derived at Floor Plan render time.

## 6.5. CashDrawerSession Status

```
OPEN  →  CLOSED
```

> 1 OPEN drawer per Counter at any time.

## 6.6. Ticket Payment Detail Status

```
PENDING  →  SUCCESS                (cashier confirms / vendor callback confirms)
         →  CANCELLED              (cashier cancels pending payment)
SUCCESS  →  DELETED                (cashier soft-deletes the payment record for audit)
```

## 6.7. Reservation Status

```
BOOKED  →  ARRIVED       (customer arrived, one Ticket per seated table opened)
        →  CANCELLED     (customer phoned to cancel — reason required)
        →  NOT_ARRIVED   (past window_end, no-show — set LAZILY on read of the list, no cron)
```

`ARRIVED`, `CANCELLED`, `NOT_ARRIVED` are terminal.

**Derived phases inside BOOKED** — NOT stored, computed at read time:

```
PENDING   : now < target_time − pre_buffer
HOLDING   : target−pre_buffer ≤ now ≤ target+grace
EXPIRED   : now > target_time + grace_period
```

---

# 7. Calculation Formulas

## 7.1. Ticket Total

```
Subtotal           = Σ (line_item.qty × line_item.effective_price)
Discount           = LineDiscountTotal + TicketDiscountTotal (1-cap: one is always 0)
Service Charge     = Σ (LineSubtotal × ServiceChargePercent / 100)
VAT                = Σ (LineSubtotal × VatPercent / 100)
                   + Σ (ServiceChargeAmount × ServiceChargeVatPercent / 100)
Total              = Subtotal − Discount + ServiceCharge + VAT
RoundingAdjustment = Total − (Subtotal − Discount + SC + VAT)
```

## 7.2. SET_MENU Effective Price

```
SetMenu.price = SetMenu's PriceEntry.Price
              + Σ (modifier.ExtraPrice × modifier.quantity_selected)
              for all selected modifiers across all attached Choice Categories
```

> Main components do NOT contribute to price.

## 7.3. Multi-transaction

```
Remaining = Total − Σ (transactions[].amount where status == SUCCESS)

At close:
   - If overpayment exists → return change
   - Ticket closes when Σ paid ≥ Total
```

## 7.4. Cash Drawer Variance

```
expected_closing_cash = opening_cash
                      + Σ cash_transactions during shift session

actual_closing_cash   = Σ (face_value × quantity)
                        from CashDrawerCashCount Phase=CLOSING

variance              = actual_closing_cash − expected_closing_cash
```

## 7.5. Reservation Hold Window

```
hold_window_start = target_time − pre_buffer_minutes
hold_window_end   = target_time + grace_period_minutes
table is HELD  ⇔  reservation.status = BOOKED
                  AND now ∈ [hold_window_start, hold_window_end]
```

> Computed at read time. Never stored. Buffer values from `ConfigValue` rows.

---

# 8. Business Rules Summary

| ID | Rule |
|---|---|
| BR-01 | A ticket spans the customer session from "open table" to "close ticket". |
| BR-02 | A line item can only be cancelled when its KDS status = PENDING (pre-cooking). |
| BR-03 | A ticket can have multiple ticket payment details (Cash + QR mix). |
| BR-04 | VAT invoice is the customer's optional choice, not tied to overpayment. |
| BR-05 | Service charge is automatically applied based on the table's Area. |
| BR-06 | OrderItem status transitions are linear: PENDING → PROCESSING → READY → DONE. No rollback. |
| BR-07 | A table is only AVAILABLE again when its ticket is fully closed. |
| BR-08 | Auto-apply discounts are applied immediately when conditions match, requiring no cashier action. |
| BR-09 | All discounts must come from a Discount Policy — no ad-hoc cashier discount. |
| BR-10 | Cashier cannot process tickets without first opening a cash drawer session (OPEN). |
| BR-11 | Variance is recorded for every cash drawer session — no manager approval required, no block. |
| BR-12 | Shift Report must be printed before closing a shift (audit). |
| BR-13 | Kitchen does NOT cancel orders. Kitchen only signals out-of-stock; Order Staff/Cashier cancel via E1. |
| BR-14 | Notifications (item availability changes) are pushed via `StaffNotification` table, polled by FE. |
| BR-15 | Cancelled items remain in history (not deleted) and are visibly highlighted on the KDS. |
| BR-16 | Ticket ID does not change during table transfer; only the table reference changes. |
| BR-17 | After merge, source ticket is CANCELLED with CancellationReason and CancellationNote. |
| BR-18 | Split Bill transfers selected OrderItems to another OPEN ticket. |
| BR-19 | After split, both source and destination tickets remain OPEN and independent. |
| BR-20 | *(removed)* CLOSED and CANCELLED are hard terminal — to re-emit a bill, open a NEW Ticket. |
| BR-21 | Payment records are never physically deleted — soft-delete via `Status=DELETED`. |
| BR-22 | *(removed)* — no reopen flow. |
| BR-23 | *(removed)* — no reopen flow. |
| BR-24 | Tax/Service Charge configuration follows Areas + Items in setup order. |
| BR-25 | Choice Categories must exist before they can be attached to SET_MENU items. |
| BR-26 | Permissions and Permission Groups are seeded by developers; admins cannot CRUD them. |
| BR-27 | Every user-facing action / button in the system is gated by exactly one Permission. |
| BR-28 | Each Permission belongs to exactly one Permission Group, used **purely for UI grouping**. |
| BR-29 | Role is a **label only** on a user account. Role does NOT carry permissions in schema. |
| BR-30 | System roles cannot be deleted (`IsSystemRole = true`); custom roles can be created and deleted by Owner. |
| BR-31 | Permissions are assigned **directly to user accounts** via `StaffAccountPermission`. |
| BR-32 | At runtime, effective permission set = rows in `StaffAccountPermission` — no inheritance, no overrides. |
| BR-32b | Editing a role's default permission template affects **newly created accounts only**. |
| BR-33 | Choice Categories are reusable across multiple SET_MENU items. |
| BR-34 | Choice Categories are attached only to SET_MENU items. |
| BR-35 | Main Components do not add price to a SET_MENU regardless of skip/keep. |
| BR-36 | Modifiers CAN add price to a SET_MENU based on `ExtraPrice` × quantity selected. |
| BR-37 | Default-tick at order time fills modifiers from top down up to `MaxChoice` when `MinChoice > 0`. |
| BR-38 | Real-time validation enforces both group-level and per-modifier rules at order time. |
| BR-39 | The AI Operations Assistant is **tool-bound** — whitelisted read-only tools only, no free-form SQL. |
| BR-40 | The spatial hierarchy is `Counter → Area → Table`. An Area cannot exist without a parent Counter. |
| BR-41 | After login, every operational user must select a Counter before entering the main app. |
| BR-42 | All operational screens are scoped to the selected Counter. |
| BR-43 | A cash drawer session is opened at a specific Counter. |
| BR-44 | A user may have access to multiple Counters; at login they pick one for the session. |
| BR-45 | Categories form a flexible tree with no enforced "type" discrimination. |
| BR-46 | An Item appears in the POS menu for an Area iff category in `AreaMenuCategory`, price exists, `IsActive=true`, and no `ItemAreaLock`. |
| BR-47 | Including a parent Category in `AreaMenuCategory` implicitly includes all descendants. |
| BR-48 | Removing a Category from an Area's `AreaMenuCategory` hides all of that Category's items from that Area. |
| BR-49 | An Item without a price in the active PriceVariant cannot be sold. |
| BR-50 | Each Item has exactly one `IsMain=true` `ItemCategory` row and zero-to-many `IsMain=false` rows. |
| BR-51 | `IsActive = false` is a **soft-delete**: hidden from all dropdowns, menus, and new reports. |
| BR-52 | System roles (Owner, Manager, Cashier, Order Staff, Kitchen Staff, Admin Vendor) cannot be deleted. |
| BR-53 | Counter + Area denorm on Ticket enables fast scoped queries without JOIN chains. |

### Reservation rules

| ID | Rule |
|---|---|
| BR-R1 | On each booked table, two BOOKED reservations may not have overlapping hold windows. |
| BR-R2 | Opening a walk-in ticket on a table with an upcoming reservation is **allowed** (warning only). |
| BR-R3 | A reservation holds a table only while `status = BOOKED` and `now` is inside its hold window. |
| BR-R5 | Seating opens **one independent Ticket per selected table**, sets `Ticket.ReservationId`, status → ARRIVED. |
| BR-R6 | All tables in one reservation must belong to the same Counter. |
| BR-R7 | Seat is allowed only while `status = BOOKED` and `now ≤ target+grace`. |
| BR-R8 | Lazy no-show: on read of the list, any BOOKED reservation past window → `NOT_ARRIVED`. No cron. |
| BR-R9 | Booking lead time: `target_time ≥ now + min_advance_minutes`. |
| BR-CR1 | `CANCELLED` requires a Cancellation Reason. |

### Inventory / BOM rules

| ID | Rule |
|---|---|
| BR-INV1 | Two seeded root categories — `Hang ban` and `Nguyen vat lieu`. |
| BR-INV2 | An Item is stockable if `IsStockable = true`. |
| BR-INV3 | A BOM Line's `MaterialItemId` must have `IsStockable = true`. |
| BR-INV4 | A BOM Line cannot reference its own `SellableItemId` as the material. |
| BR-INV5 | The unit on a BOM Line must be present in the material item's `ItemUomConversion`. |
| BR-INV6 | Stock deduction triggers when OrderItem transitions PENDING → PROCESSING. |
| BR-INV7 | Deductions are **not reversed** when an OrderItem is cancelled after entering PROCESSING. |
| BR-INV8 | Insufficient stock does **not block** kitchen workflow — `CurrentQty` may go negative. |
| BR-INV9 | Every stock change writes a row to `StockMovement` AND updates `ItemStock` transactionally. |
| BR-INV10 | `CurrentQty` can only change via the five movement types (STOCK_IN / ADJUST_IN / ADJUST_OUT / DEDUCT / RETURN_IN). |
| BR-INV11 | Conversion factors and BOM quantities are **snapshot at deduction time**. |

### Customer Self-Order (Guest) rules

| ID | Rule |
|---|---|
| BR-GST1 | Guest is anonymous, identified solely by `GuestQrToken`. |
| BR-GST2 | Token is regenerated every time staff regenerates QR. |
| BR-GST3 | Token revoked when Ticket transitions to CLOSED. |
| BR-GST4 | Multiple guests share **one** draft Order — cart is synchronized via polling. |
| BR-GST5 | Cart uses **last-write-wins** concurrency. |
| BR-GST6 | Either Guest or Staff can press "Send Order" on the shared cart. |
| BR-GST7 | Guests cannot: view kitchen status, cancel sent items, apply discount, issue invoice, or initiate payment. |
| BR-GST8 | Token applies to one Ticket only. |
| BR-GST9 | Every guest action is written to the Audit Log with `source = GUEST`. |

### Print rules

| ID | Rule |
|---|---|
| BR-PR1 | Printer assignment XOR: KITCHEN → `KitchenStationId` set; CASHIER → `CounterId` set. |
| BR-PR2 | `PrintJob` is created by API triggers; polled by Windows Print Service. |
| BR-PR3 | Reprint = brand new `PrintJob`; no retry mechanism on existing jobs. |

---

# 9. Out-of-Scope Concepts (Do NOT Build)

These are concepts that may exist in similar systems but are **explicitly excluded** from this version:

- Multi-branch / chain support — the system serves one restaurant.
- Customer / loyalty database — customers are anonymous; only VAT invoice info is captured.
- **Multi-warehouse inventory** — v1 has only 1 implicit warehouse; all stock is global.
- **Batch / Lot tracking** — ingredients tracked as one bulk number per item; no lot-level breakdown.
- **Expiry date tracking + FIFO** — no expiry-based deduction or near-expiry alerts.
- **Cost / COGS calculation** — only quantity tracked; FIFO / weighted-average cost is out of scope.
- **Supplier / Purchase Order management** — Owner enters stock manually via "Stock Adjustment"; no PO workflow.
- **Reorder point automation** — system shows low-stock alert but does not auto-generate purchase orders.
- **Modifier-driven ingredient consumption** — "them trung" / "extra cheese" modifiers affect price only, not stock deduction in v1.
- **Component swap re-resolving BOM** — if a customer swaps a SET_MENU component, the system still deducts the default BOM in v1.
- **Production receipt for finished goods** — cooked dishes do not have their own stock count.
- **Guest self-payment from phone** — customers cannot pay through Guest; payment remains a Cashier-handled flow.
- **Guest self-cancellation of sent items** — customers cannot cancel an OrderItem after Send.
- **Guest discount / voucher application** — customers cannot apply discounts themselves.
- **Guest authenticated identity** — Guest is anonymous (token = key); no phone OTP.
- **Guest viewing of kitchen status** — guests see only their cart and the bill total.
- **Staff Scheduling module** (WorkPosition, ScheduleTemplate, ScheduleAssignment, ShiftSwap, Schedule) — deferred to a future version. Not present in current source code.
- **Staff Weekly Shift Preference** — deferred.
- **Kitchen Routing as separate entity** — Item has `KitchenStationId` directly; no (Item, Area) → Station routing junction in v1.
- Pre-order (ordering food before arrival).
- Refund/void after a Ticket is CLOSED — open a NEW Ticket.
- Audit log dedicated viewer screen — logging exists but no UI for viewing.
- Real e-invoice integration with tax authority providers (VNPT/MISA/Viettel).
- Free gift item discount type.
- Customer / customer-group discount targeting.
- Approval workflow for discount policies.
- Multi-currency support beyond the single configured currency.
- **3rd-party delivery integration** (Grab, ShopeeFood, Baemin, etc.) — system does dine-in only.
- **Labor-law engine beyond basic caps** — monthly/yearly OT accumulation.
- **Multi-skill staff** — each staff has exactly one `default_position` in scheduling.
- **One-off time-off requests** — manager handles via direct schedule edit or swap requests.
- **Per-shift labor cost budgets** — schedule does not enforce a $$ cap per shift.

---

# 10. Open Questions (TBD — Detail Design Phase)

| ID | Question |
|---|---|
| TBD-01 | When multiple discount policies match a single ticket, how are they combined (stack all / best only / cashier picks / split by type)? |
| TBD-02 | What does the Apply Discount UX look like at the Cashier screen? (Depends on TBD-01.) |
| TBD-03 | What is the scope of a quantity-based discount? Apply to all qualifying items / threshold count only / whole ticket? |
| TBD-04 | AI Analytics details — language (VN/EN/both), chat history persistence, output format. |
| TBD-05 | VAT invoice integration approach — collection-only vs mock e-invoice generation. |
| TBD-06 | Discount × VAT interaction — applied before or after VAT calculation? |
| TBD-07 | Service charge × Discount interaction — does discount reduce the base for service charge calculation? |

---

This glossary should give a developer enough domain understanding to:
1. Model the data correctly (entities, relationships, constraints).
2. Implement business rules consistently across modules.
3. Recognize when a question falls outside scope vs into a TBD.
4. Communicate using the same vocabulary as the domain experts and end users.
