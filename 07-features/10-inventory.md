# 10. Inventory (Kho & Nguyen lieu)

**Feature code:** INVENTORY  
**Area:** H — Inventory & Recipe (Logical ERD Area H)  
**Sub-areas:** Stock Dashboard, Stock Movement, BOM/Recipe, UoM Conversion, Ingredient Lock  
**Status:** Implemented (v1 complete)

---

## 10.1. Overview

The Inventory feature manages stockable goods and recipe materials for a restaurant. It comprises:

- **ItemStock** — materialized current quantity per stockable item
- **StockMovement** — append-only ledger recording every stock change
- **BomLine** — recipe definition (sellable item → material)
- **ItemUomConversion** — per-item alternative units of measure
- **IngredientLock / ItemAreaLock** — out-of-stock locking mechanism

The inventory system is **single-warehouse, single-tenant** (capstone scope: one restaurant, one shared warehouse). Multi-warehouse is out of scope.

---

## 10.2. Core Entities

### 10.2.1. ItemStock — Materialized Stock Quantity

**File:** `src/Rpom.Domain/Inventory/ItemStock.cs`

```
ItemStock
├── ItemId (PK, FK → Item.Id)   // 1:0..1 with Item
├── CurrentQty        decimal    // Ton hien tai in Item.BaseUomId
├── ReservedQty       decimal    // v1 optional — reserved for sent-but-not-cooked orders
├── LastMovementAt    DateTime?  // Snapshot of latest StockMovement.CreatedAt
└── UpdatedAt         DateTime   // Poll cursor for stock dashboard + AI low-stock alert
```

- Only `IsStockable=true` items have a row (1:0..1 with Item).
- `CurrentQty` always equals `BalanceAfter` of the latest `StockMovement` for that item.
- Both `ItemStock` and `StockMovement` are updated in the **same transaction** by `StockMovementService` (`src/Rpom.Infrastructure/Inventory/StockMovementService.cs:338-352`).
- `ReservedQty` is reserved for future use (v1 may stay 0). Future versions may use it for sent-but-not-cooked order inventory pre-reservation.

**EF Configuration:** `src/Rpom.Infrastructure/Database/Configurations/Inventory/ItemStockConfiguration.cs`
- `CurrentQty` precision `(22,5)`, default `0`
- `ReservedQty` precision `(22,5)`, default `0`
- Index on `UpdatedAt` for polling cursor
- Index on `CurrentQty` for low-stock filtering

---

### 10.2.2. StockMovement — Append-Only Ledger

**File:** `src/Rpom.Domain/Inventory/StockMovement.cs`

```
StockMovement
├── Id                long (PK)
├── ItemId            int (FK → Item)
├── MovementType      string(20)  // STOCK_IN | ADJUST_IN | ADJUST_OUT | DEDUCT | RETURN_IN
├── QtyInBase         decimal     // SIGNED (positive = IN, negative = OUT/DEDUCT)
├── BalanceAfter      decimal     // ItemStock.CurrentQty after this row applied
├── ReferenceType     string(30)? // ORDER_DISH | MANUAL | ORDER_RETURN | ORDER_RETURN_COMPONENT | NULL
├── ReferenceId       long?       // Polymorphic FK (OrderItem.Id, NULL for manual)
├── Reason            string(500)?
├── CreatedByStaffId  int (FK → StaffAccount)
└── CreatedAt         DateTime
```

**Key design rule:** Rows are INSERT only, never UPDATE/DELETE. This is an **append-only ledger** — see `src/Rpom.Domain/Inventory/StockMovement.cs:8-12` (XML doc).

**Check constraints** (`src/Rpom.Infrastructure/Database/Configurations/Inventory/StockMovementConfiguration.cs:20-27`):
- `movement_type IN ('STOCK_IN', 'ADJUST_IN', 'ADJUST_OUT', 'DEDUCT', 'RETURN_IN')`
- `reference_type IS NULL OR reference_type IN ('ORDER_DISH', 'MANUAL', 'ORDER_RETURN', 'ORDER_RETURN_COMPONENT')`

**Indices:** `(ItemId, CreatedAt)` for item ledger queries, `(ReferenceType, ReferenceId)` for polymorphic lookups, `CreatedAt` for time-range filtering.

---

### 10.2.3. StockMovementType — Movement Type Catalog

**File:** `src/Rpom.Domain/Inventory/StockMovementType.cs`

| Type | Sign | Who | Description |
|---|---|---|---|
| `STOCK_IN` | + | Owner/Manager | Nhap kho moi (new stock purchase) |
| `ADJUST_IN` | + | Owner/Manager | Dieu chinh tang (inventory count surplus, return) |
| `ADJUST_OUT` | - | Owner/Manager | Hao hut / hu hong / do be / kiem ke hut |
| `DEDUCT` | - | System (auto) | OrderItem PENDING → PROCESSING triggers deduction |
| `RETURN_IN` | + | System (auto) | Hoan kho khi bep xu ly dong tra hang |

---

### 10.2.4. StockMovementReferenceType — Polymorphic Source Reference

**File:** `src/Rpom.Domain/Inventory/StockMovementReferenceType.cs`

| ReferenceType | Description |
|---|---|
| `ORDER_DISH` | DEDUCT triggered by OrderItem; ReferenceId = OrderItem.Id |
| `MANUAL` | Manual movement (STOCK_IN, ADJUST_*); ReferenceId = NULL |
| `ORDER_RETURN` | RETURN_IN restock for refund OrderItem; ReferenceId = refund OrderItem.Id |
| `ORDER_RETURN_COMPONENT` | RETURN_IN restock for SET-MENU refund COMPONENT; ReferenceId = refund OrderItemDetail.Id |

---

### 10.2.5. BomLine — Recipe Definition

**File:** `src/Rpom.Domain/Inventory/BomLine.cs`

```
BomLine
├── Id                  int (PK)
├── SellableItemId      int (FK → Item)   // Item with HasRecipe=true
├── MaterialItemId      int (FK → Item)   // Item with IsStockable=true
├── Quantity            decimal           // Amount of material consumed per 1 unit of sellable item
├── UomId               int (FK → Uom)    // Unit for Quantity (must be material's base UoM or conversion)
├── IsActive            bool              // default true
├── CreatedAt           DateTime
└── UpdatedAt           DateTime
```

- Self-ref junction: Item ↔ Item. No separate Recipe table — the recipe **is** the set of BomLine rows for a given `SellableItemId`.
- `SellableItem.HasRecipe` must be `true` (application-enforced, no DB FK to enforce this).
- `MaterialItem.IsStockable` must be `true`, `MaterialItem.HasRecipe` must be `false` (avoid chaining).
- **`MaterialItem` must sit under the `NGUYEN_VAT_LIEU` category root** (`CreateBomLine.cs`, error `BomLine.MaterialNotRawMaterial`). Stockable-and-recipe-free does not identify an ingredient on its own: a canned drink is both, yet it is sold rather than cooked with. The root is the same signal `CreateItem` uses to decide an item is not sellable, resolved through `ItemCategoryRules.IsUnderRootAsync` against the item's MAIN category.
  Added 2026-08-14. Before that the picker offered every stockable item — measured on the demo database, **28 of the 31 on offer were HANG_BAN** (7Up lon, Bia Heineken lon, Ba chỉ heo nướng…) and only 3 were real materials. No stored `BomLine` had actually used one (0 of 59), so no data cleanup was needed.

**Unique index:** `(SellableItemId, MaterialItemId)` — no duplicate material in a recipe.  
**File:** `src/Rpom.Infrastructure/Database/Configurations/Inventory/BomLineConfiguration.cs`

---

### 10.2.6. ItemUomConversion — Per-Item Alternative Unit Conversion

**File:** `src/Rpom.Domain/Inventory/ItemUomConversion.cs`

```
ItemUomConversion
├── Id              int (PK)
├── ItemId          int (FK → Item)
├── UomId           int (FK → Uom)        // Alternative unit
├── FactorToBase    decimal               // 1 [Uom] = FactorToBase × BaseUom
├── IsActive        bool                  // default true
├── CreatedAt       DateTime
└── UpdatedAt       DateTime
```

- Conversion is **per-item**, not global: "chai" means 750ml for fish sauce vs 330ml for beer.
- The base UoM itself (Item.BaseUomId) is NOT in this table — factor 1 is implicit. Creating such a row is refused (`ItemUomConversion.SameAsBaseUom`, `CreateUomConversion.cs`): `UomConverter.FactorAsync` short-circuits on `uomId == baseUomId` before reading the table, so the row could never take effect while still appearing in the conversion list as if it did.
- **`Item.BaseUomId` is immutable after creation** — see §10.2.6.1.
- `FactorToBase` precision `(18,8)` to accommodate both tiny (gram→kg = 0.001) and large (thung→chai = 24) factors.

**Unique index:** `(ItemId, UomId)` — one conversion per item per UoM.  
**File:** `src/Rpom.Infrastructure/Database/Configurations/Inventory/ItemUomConversionConfiguration.cs`

#### 10.2.6.1. Item.BaseUomId is immutable (BLOCKING)

`UpdateItem.Handler` rejects any request whose `BaseUomId` differs from the stored value, with `Item.BaseUomImmutable`. To use a different base unit, create a new Item.

**Why.** The base UoM is the denominator of every derived number, and none of them record which unit they were written under:

| Data | Stored in | Effect of changing the base |
|---|---|---|
| `ItemUomConversion.FactorToBase` | factor relative to base | Every factor becomes wrong (kg→g makes `bao → 25` mean 25 g instead of 25 000 g) |
| `ItemStock.CurrentQty` | `Item.BaseUomId` | 10 kg silently becomes "10 g" — no rescale |
| `StockMovement.QtyInBase` / `BalanceAfter` | `Item.BaseUomId`, append-only | Old rows were kg, new rows g, both feeding one running balance. **Unrecoverable** — the ledger is immutable history with no unit column |
| `BomLine.UomId` | validated at create only (`CreateBomLine.cs:95`) | A line whose UoM was the old base is now neither base nor a registered conversion |

The BOM case is the sharpest: `StockMovementService.cs:81-82` falls back to `?? bl.Quantity` — *"treat as base if no conversion"* — so a recipe reading "200 g beef" would deduct **200 kg** after a kg→g change. No exception, no log. That fallback's comment ("BOM validator prevents this") holds only at BOM-create time; mutating `BaseUomId` afterwards invalidates it.

**FE:** `WinItem.tsx` disables the ĐVT select when editing (`isEdit`), with a tooltip explaining why. The BE check is the enforcement; the disabled control is just the explanation.

---

### 10.2.7. IngredientLock — Global Ingredient Out-of-Stock

**File:** `src/Rpom.Domain/Operations/IngredientLock.cs`

```
IngredientLock
├── ItemId              int (PK, FK → Item)    // Material being locked
├── LockedByStaffId     int
├── Note                string(200)?
└── LockedAt            DateTime
```

- **Presence = locked** (no `IsActive` flag — row existence is the lock).
- **Global scope**: blocks the ingredient across ALL areas/stations (shared warehouse).
- When locked, every recipe item using this material (via BomLine) gets a cascade `ItemAreaLock` row with `IsIngredientLock=true`.
- Unlock cascades back — removes cascade locks when no other locked ingredients block the recipe item.

**EF Configuration:** `src/Rpom.Infrastructure/Database/Configurations/Operations/IngredientLockConfiguration.cs`
- PK = `ItemId` (no auto-increment, FK → Item with cascade delete)

---

### 10.2.8. ItemAreaLock — Per-Area Item Lock

**File:** `src/Rpom.Domain/Operations/ItemAreaLock.cs`

```
ItemAreaLock
├── ItemId               int (PK₁, FK → Item)
├── AreaId               int (PK₂, FK → Area)
├── LockedByStaffId      int
├── Note                 string(200)?
├── LockedAt             DateTime
└── IsIngredientLock     bool    // default false — true = cascade from IngredientLock
```

- Composite PK `(ItemId, AreaId)`: one row per item per area.
- Two lock sources:
  1. **Ingredient cascade** (`IsIngredientLock=true`): created/locked by `LockIngredient` handler, only removed by `UnlockIngredient`.
  2. **Manual F5 toggle** (`IsIngredientLock=false`): kitchen staff manually locks an item per area via the KDS.

**EF Configuration:** `src/Rpom.Infrastructure/Database/Configurations/Operations/ItemAreaLockConfiguration.cs`
- Index on `AreaId` for area-scoped lookup (GetMenu, GetKitchenMenu query by area).

---

## 10.3. Design Decisions

### 10.3.1. Why ItemStock is materialized (not computed from StockMovement SUM)

**Decision:** `ItemStock.CurrentQty` is stored as a pre-computed, always-consistent snapshot rather than computed via `SUM(QtyInBase)` on `StockMovement` rows at query time.

**Rationale:**
- **Performance**: Stock dashboard queries run frequently (every FE poll, every menu load). Computing SUM over thousands of ledger rows per item on every read would be expensive. A single-row read is O(1).
- **Simplicity**: The read path (`GetStockDashboard`, `GetStockableItems`, `GetKitchenMenu`, `GetMenu`) simply joins `ItemStock` without any aggregation.
- **Consistency**: Both the ledger and the materialized row are updated in the same transaction by `StockMovementService` (`src/Rpom.Infrastructure/Inventory/StockMovementService.cs:42-43`). There is no window where they disagree.
- **Source of truth remains the ledger**: `ItemStock` is a cache. If corruption occurs, it can be rebuilt by replaying `StockMovement` rows. The `BalanceAfter` column on each movement row provides point-in-time verification.

### 10.3.2. Why DEDUCT has no reversal

**Decision:** Once ingredients are deducted (OrderItem → PROCESSING), the original `DEDUCT` row is never deleted or marked as reversed. Cancellation/return of a dish creates a **new** `RETURN_IN` movement instead.

**Rationale:**
- **Append-only ledger integrity**: The ledger is immutable by design. Deleting or negating past rows would violate the append-only constraint and make audit untrustworthy.
- **Real-world semantics**: Ingredients are physically consumed when cooking starts. A later cancellation does not unconsumed them — the restaurant may or may not recover physical ingredients. Returning ingredients is a separate business decision (kitchen staff chooses which items to restock, and may choose not to if the dish was already plated).
- **Compensating movement model**: `RETURN_IN` with `ReferenceType=ORDER_RETURN` creates a clear audit trail: "DEDUCT at 10:00, RETURN_IN at 10:15." Any automated or manual process can compute net consumption by `SUM(DEDUCT) - SUM(RETURN_IN)` for each order item.
- **Idempotency**: `RestockReturnLinesAsync` checks if a return already exists for a given `(ReferenceType, ReferenceId)` and becomes a no-op on second call (`src/Rpom.Infrastructure/Inventory/StockMovementService.cs:223-225`).

### 10.3.3. Why BOM is a self-ref Item↔Item junction (not a separate Recipe table)

**Decision:** Recipe lines are a single `BomLine` table with `SellableItemId` and `MaterialItemId` both referencing `Item`. There is no separate `Recipe` header entity.

**Rationale:**
- **Simplicity**: A "recipe" is just the set of `BomLine` rows for a given `SellableItemId`. No need for a Recipe header when every relevant Item already has a `HasRecipe` flag.
- **No multi-version recipes**: v1 does not support recipe versioning or alternate recipes per dish. Each sellable item has exactly one active recipe at a time (live-edited, not versioned).
- **Natural compatibility with Modifier concept**: Modifier IS an Item (`src/Rpom.Domain/Menu/Item.cs:65`). A BOM material IS an Item. Using the same identity for both reduces entity count and simplifies the domain model.
- **Cycle prevention**: Application-enforced (no self-loop, no `MaterialItem.HasRecipe=true`), not schema-enforced, because detecting cycles requires DFS, not a CHECK constraint.

### 10.3.4. Why UoM conversion is per-item (not global)

**Decision:** `ItemUomConversion` is scoped to one item. A global conversion table would define, e.g., "1 thung = 24 chai" for all items, but real restaurant UoM is item-dependent.

**Rationale:**
- **Real-world example**: "1 chai" = 750ml for fish sauce, 330ml for beer, 500ml for cooking oil. A global conversion cannot express this.
- **Each item has its own base UoM** (`Item.BaseUomId`). Alternative units and their factors are defined relative to that base, not relative to a global UoM system.
- **UoM lookup (`Uom` table)** remains global as a catalog of unit codes/names. Only the conversion factor to an item's base is per-item.

---

## 10.4. Flows

### 10.4.1. Manual Stock Movement (STOCK_IN / ADJUST_IN / ADJUST_OUT)

**Flow step-by-step:**

1. Owner/Manager fills the stock movement form on `WinStockMovement` (FE) — selects item, movement type, quantity in chosen UoM.
2. FE calls `POST /api/stock-movements` with `{ itemId, movementType, quantity, uomId, reason? }`.
3. `CreateStockMovement.Handler` (`src/Rpom.Application/Inventory/CreateStockMovement/CreateStockMovement.cs`):
   - Validates item exists + `IsStockable=true` (line 64-69).
   - Converts quantity to base UoM via `IUomConverter.ToBaseAsync` (line 72-74).
   - Rejects invalid UoM with `StockMovementErrors.InvalidUom` (line 75).
   - Signs the quantity: `STOCK_IN`/`ADJUST_IN` = positive, `ADJUST_OUT` = negative (line 77-82).
   - Embeds the original UoM info in the reason text when not entered in base UoM (line 86-89).
   - Delegates to `IStockMovementService.CreateManualAsync` (line 96-97):
     - Loads last balance from `StockMovements` table (`GetLastBalanceAsync`, line 328-335).
     - Computes new balance = last balance + signed quantity (line 28).
     - INSERTs one `StockMovement` row (line 30-40).
     - UPSERTs `ItemStock` row (`UpsertItemStockAsync`, line 338-352).
     - Both in same `SaveChangesAsync` (line 43).
   - Writes AuditLog (line 101-111).
   - Bumps `VersionScopes.Menu` (line 114-115).
4. Response: `201 Created` with movement ID, signed base qty, and new balance.

**Validator rules** (`src/Rpom.Application/Inventory/CreateStockMovement/CreateStockMovement.cs:36-55`):
- `MovementType` must be `STOCK_IN`, `ADJUST_IN`, or `ADJUST_OUT` (DEDUCT/RETURN_IN are system-only).
- `Quantity` > 0 (sign is derived from movement type).
- `Reason` is **required** for `ADJUST_IN` / `ADJUST_OUT` (FR-OWN-15 — an adjustment must record why stock changed); optional for `STOCK_IN`. Max 500 characters.

**Error codes:**
| Code | HTTP | Condition |
|---|---|---|
| `StockMovement.ItemNotFound` | 404 | Item does not exist |
| `StockMovement.ItemNotStockable` | 400 | Item.IsStockable = false |
| `StockMovement.QuantityNotPositive` | 400 | Quantity <= 0 |
| `StockMovement.InvalidUom` | 400 | UoM is neither base nor registered conversion |

### 10.4.2. Auto DEDUCT (StartCook → Stock Deduction)

**Flow step-by-step:**

1. Kitchen staff clicks "StartCook" on PENDING order items (KDS).
2. `POST .../kitchen/order-items/start-cook` → `StartCookOrderItem.Handler` (`src/Rpom.Application/Kitchen/StartCookOrderItem/StartCookOrderItem.cs`).
3. After saving the status transition (PENDING → PROCESSING) and order status (SENT → PROCESSING), the handler calls `stockMovement.DeductAsync(oi.Id, staffId, ct)` for each item (line 90-91).
4. `STOCKMOVEMENTSERVICE.DeductAsync` (`src/Rpom.Infrastructure/Inventory/StockMovementService.cs:49-126`):
   - Skips non-stockable, non-recipe items (line 61).
   - **HasRecipe=true**: Loads active `BomLine` rows where `SellableItemId` = item's ID (line 67-76). For each material:
     - Converts BOM quantity to material's base UoM (line 80-82).
     - Computes `signedQty = -(perUnitBase * orderItem.Quantity)` (line 83).
     - Creates DEDUCT movement with `ReferenceType=ORDER_DISH`, `ReferenceId=orderItemId` (line 87-98).
   - **HasRecipe=false, IsStockable=true**: Deducts the item itself (line 103-122).
   - Each material gets its own `StockMovement` row.
5. All in one `SaveChangesAsync` (line 125).

### 10.4.3. Auto DEDUCT for Set-Menu Component (StartCookComponent)

**Flow step-by-step:**

1. Kitchen staff clicks "StartCook" on set-menu components (PENDING OrderItemDetail).
2. `POST .../kitchen/order-item-components/start-cook` → `StartCookComponent.Handler` (`src/Rpom.Application/Kitchen/StartCookComponent/StartCookComponent.cs`).
3. After status transition, calls `stockMovement.DeductComponentAsync(detailId, staffId, ct)` (line 86).
4. `DeductComponentAsync` (`src/Rpom.Infrastructure/Inventory/StockMovementService.cs:128-206`):
   - Same BOM expansion logic as `DeductAsync`, but:
     - Total quantity = `OrderItem.Quantity × component.Quantity` (line 139).
     - `ReferenceId` = parent `OrderItemId` (line 174/196), not the detail ID.

### 10.4.4. Auto RETURN_IN (ProcessReturnItem)

**Flow step-by-step:**

1. Kitchen staff processes a refund line (negative-qty OrderItem).
2. `POST .../kitchen/order-items/{orderItemId}/process-return` → `ProcessReturnItem.Handler` (`src/Rpom.Application/Kitchen/ProcessReturnItem/ProcessReturnItem.cs`).
3. Handler calls `stockMovement.GetReturnBreakdownAsync(refund.Id, ct)` to get the BOM breakdown (line 112).
4. Depending on `RestockFull`:
   - **Full restock**: uses the BOM-derived caps as-is (line 207).
   - **Partial restock**: validates each requested ingredient quantity is ≤ its BOM cap (lines 208-220).
5. After saving the refund status (→ DONE), calls `stockMovement.RestockReturnLinesAsync(refund.Id, lines, staffId, ct)` (line 126).
6. `RestockReturnLinesAsync` (`src/Rpom.Infrastructure/Inventory/StockMovementService.cs:219-230`):
   - Idempotent check: already restocked for `(ORDER_RETURN, refundOrderItemId)` → no-op (line 223-225).
   - Creates `RETURN_IN` rows with `ReferenceType=ORDER_RETURN`, `ReferenceId=refundOrderItemId` (line 228).

**Set-menu return** follows the same pattern via `RestockReturnComponentLinesAsync` (lines 248-258), using `ORDER_RETURN_COMPONENT` as reference type.

### 10.4.5. Ingredient Lock/Unlock

#### Lock (LockIngredient)

**File:** `src/Rpom.Application/Kitchen/LockIngredient/LockIngredient.cs`

1. Owner/kitchen staff marks a material as "het hang" on the ingredient management screen.
2. `POST .../kitchen/ingredients/{itemId}/lock` → validates item is a material (used in active BomLine as MaterialItemId).
3. INSERTs `IngredientLock` row (idempotent).
4. **Cascade**: finds all recipe items (`SellableItemId`) using this material via active BomLines (line 76-80).
5. For each recipe item, creates `ItemAreaLock` with `IsIngredientLock=true` in every area that serves this item (lines 82-107).
6. AuditLog action: `INGREDIENT_LOCK`.
7. Bumps `MENU` and `FLOOR_PLAN` versions.

#### Unlock (UnlockIngredient)

**File:** `src/Rpom.Application/Kitchen/UnlockIngredient/UnlockIngredient.cs`

1. Owner/kitchen staff unlocks a material.
2. DELETE `IngredientLock` row.
3. Checks if any **other** locked ingredients still block each recipe item (lines 58-71).
4. Removes cascade `ItemAreaLock` rows only for items not blocked by other locked ingredients (lines 76-78).
5. Only removes cascade locks (`IsIngredientLock=true`) — manual F5 locks are preserved.
6. AuditLog action: `INGREDIENT_UNLOCK`.

#### Manual F5 Toggle (LockItemArea / UnlockItemArea)

**File:** `src/Rpom.Application/Kitchen/UnlockItemArea/UnlockItemArea.cs` (and `LockItemArea` counterpart)

- Kitchen staff can manually lock/unlock an item per area via the KDS menu.
- Uses `ItemAreaLock` with `IsIngredientLock=false`.
- Unlike IngredientLock cascade, F5 toggle is per-area, not global.
- Unlock only removes rows where `IsIngredientLock=false` — avoids F5 accidentally reopening items blocked by ingredient shortage.

### 10.4.6. Stock Dashboard

**File:** `src/Rpom.Application/Inventory/GetStockDashboard/GetStockDashboard.cs`

- Query drives from `Items` (LEFT JOIN `ItemStock`) so every stockable item appears — including never-stocked items at qty 0.
- Supports `search` (by code/name) and `lowStock` filter (currentQty <= lowStockThreshold).
- Returns: ItemId, Code, Name, BaseUomCode/Name, CurrentQty, ReservedQty, LowStockThreshold, LastMovementAt, UpdatedAt.
- FE: `WinStock` (`components/windows/WinStock.tsx`) — grid with low-stock row highlighting. Clicking a row opens `WinStockMovement` filtered to that item.

### 10.4.7. Stock Movement History

**File:** `src/Rpom.Application/Inventory/ListStockMovements/ListStockMovements.cs`

- Paginated, newest-first, with optional filters: `itemId`, `movementType`, `from`/`to` date range.
- Returns full ledger rows with item code/name and staff name.
- FE: `WinStockMovement` (`components/windows/WinStockMovement.tsx`) — two-panel window: create form + history grid.

### 10.4.8. Other Lookups

| Purpose | Handler | Endpoint |
|---|---|---|
| Items valid as BOM material (IsStockable && !HasRecipe && under NGUYEN_VAT_LIEU) | `GetBomMaterials` (`src/Rpom.Application/Lookups/GetBomMaterials/GetBomMaterials.cs`) | `GET /api/lookups/bom-materials?search=` |
| All stockable items (IsStockable=true) with current stock | `GetStockableItems` (`src/Rpom.Application/Lookups/GetStockableItems/GetStockableItems.cs`) | `GET /api/lookups/stockable-items?search=&lowStock=` |

---

## 10.5. Reports

### 10.5.1. Stock Alert Report

**File:** `src/Rpom.Application/Reports/StockAlertReport/StockAlertReport.cs`

Enumerates all stockable items with a computed `Status`:
- `NEGATIVE`: `CurrentQty <= 0` (regardless of threshold).
- `LOW`: `0 < CurrentQty <= LowStockThreshold`.
- `OK`: `CurrentQty > LowStockThreshold` or no threshold configured.

FE: `StockAlertTab` (`components/reports/StockAlertTab.tsx`) — tab inside WinReports.

### 10.5.2. Ingredient Consumption Report

**File:** `src/Rpom.Application/Reports/IngredientConsumption/IngredientConsumption.cs`

- Reads actual ingredient consumption from the StockMovement ledger (`MovementType=DEDUCT`), written by `StockMovementService` at cook time.
- Returns: ingredient item info, total consumed qty, current stock, and `PercentUsed` (consumed / consumed+current × 100).
- No counterId filter — stock/ledger are restaurant-wide (single warehouse). Optional filter by ingredient `ItemId`.

---

## 10.6. API Endpoints

### Stock Movements

| Method | Route | Permissions | Handler |
|---|---|---|---|
| `POST` | `/api/stock-movements` | `MasterDataManage` | `CreateStockMovement` |
| `GET` | `/api/stock-movements` | `MasterDataView` | `ListStockMovements` |

### Stock Dashboard

| Method | Route | Permissions | Handler |
|---|---|---|---|
| `GET` | `/api/inventory/stock` | `MasterDataView` | `GetStockDashboard` |

### BomLine (nested under Items)

| Method | Route | Permissions | Handler |
|---|---|---|---|
| `GET` | `/api/items/{itemId}/bom` | `MasterDataView` | `ListBomLines` |
| `GET` | `/api/items/{itemId}/bom/{id}` | `MasterDataView` | `GetBomLine` |
| `POST` | `/api/items/{itemId}/bom` | `MasterDataManage` | `CreateBomLine` |
| `PUT` | `/api/items/{itemId}/bom/{id}` | `MasterDataManage` | `UpdateBomLine` |
| `DELETE` | `/api/items/{itemId}/bom/{id}` | `MasterDataManage` | `DeleteBomLine` |

### ItemUomConversion (nested under Items)

| Method | Route | Permissions | Handler |
|---|---|---|---|
| `GET` | `/api/items/{itemId}/uom-conversions` | `MasterDataView` | `ListUomConversions` |
| `GET` | `/api/items/{itemId}/uom-conversions/{id}` | `MasterDataView` | `GetUomConversion` |
| `POST` | `/api/items/{itemId}/uom-conversions` | `MasterDataManage` | `CreateUomConversion` |
| `PUT` | `/api/items/{itemId}/uom-conversions/{id}` | `MasterDataManage` | `UpdateUomConversion` |
| `DELETE` | `/api/items/{itemId}/uom-conversions/{id}` | `MasterDataManage` | `DeleteUomConversion` |

### Lookups

| Method | Route | Permissions | Handler |
|---|---|---|---|
| `GET` | `/api/lookups/bom-materials` | `MasterDataView` | `GetBomMaterials` |
| `GET` | `/api/lookups/stockable-items` | `MasterDataView` | `GetStockableItems` |

### Ingredient Lock

| Method | Route | Permissions | Handler |
|---|---|---|---|
| `POST` | `/api/kitchen/ingredients/{itemId}/lock` | `ItemToggleAvailability` | `LockIngredient` |
| `POST` | `/api/kitchen/ingredients/{itemId}/unlock` | `ItemToggleAvailability` | `UnlockIngredient` |
| `GET` | `/api/kitchen/ingredient-locks` | `ItemToggleAvailability` | `GetIngredientLocks` |
| `POST` | `/api/kitchen/items/{itemId}/lock` | `ItemToggleAvailability` | `LockItemArea` |
| `POST` | `/api/kitchen/items/{itemId}/unlock` | `ItemToggleAvailability` | `UnlockItemArea` |

### System-triggered (via Kitchen lifecycle)

| Method | Route | Involves Inventory |
|---|---|---|
| `POST` | `/api/kitchen/order-items/start-cook` | Calls `DeductAsync` |
| `POST` | `/api/kitchen/order-item-components/start-cook` | Calls `DeductComponentAsync` |
| `POST` | `/api/kitchen/order-items/{orderItemId}/process-return` | Calls `RestockReturnLinesAsync` / `RestockReturnComponentLinesAsync` |

### Reports

| Method | Route | Permissions | Handler |
|---|---|---|---|
| `GET` | `/api/reports/stock-alert` | `ViewReports` | `StockAlertReport` |
| `GET` | `/api/reports/ingredient-consumption` | `ViewReports` | `IngredientConsumption` |

---

## 10.7. Frontend Windows & Components

### 10.7.1. WinStock (Stock Dashboard)

- **File:** `components/windows/WinStock.tsx`
- **Page code:** `nexterp.stock`
- Shows a sortable/filterable grid of stockable items with current qty, threshold, and last update.
- Low-stock rows highlighted in red (`#fef2f2`).
- Clicking a row opens `WinStockMovement` filtered for that item (via sessionStorage + custom event `STOCK_MOVEMENT_FILTER_EVENT`).

### 10.7.2. WinStockMovement (Stock Movement Form + History)

- **File:** `components/windows/WinStockMovement.tsx`
- **Page code:** `nexterp.stock_movement`
- Two sections:
  1. **DetailPanel (collapsible)**: create form with item picker, movement type selector, qty+UoM input, live conversion preview, reason text.
  2. **Grid**: paginated ledger history with filters (item, type, date range).
- Movement type colors: STOCK_IN=green, ADJUST_IN=teal, ADJUST_OUT=orange, DEDUCT=red.
- Client-side library: `lib/inventory/movement.ts` — type labels, colors, qty formatting, UoM conversion helpers.

### 10.7.3. WinItem — BOM Tab

- **File:** `components/inventory/ItemBomTab.tsx`
- Tab inside `WinItem` (item detail window).
- CRUD grid for recipe lines of a sellable item.
- Material picker uses dedicated lookup `bomMaterialsLookupApi` (server already filters to valid materials).
- UoM dropdown dynamically loads the selected material's conversions.

### 10.7.4. WinUomConversion

- **File:** `components/windows/WinUomConversion.tsx`
- **Page code:** `nexterp.uom_conversion`
- Left panel: stockable item list. Right panel: `ItemUomConversionTab` for the selected item.
- Input shows "1 [alternative unit] = ? [base unit]" format.
- Disables editing the UoM itself after creation (server rejects UoM change).

### 10.7.5. Ingredient Lock Screen (Kitchen KDS)

- **File:** `components/windows/KitchenStock.tsx` (KDS panel)
- Lists all materials with lock state, current stock, affected recipe items.
- Provides Lock/Unlock buttons.
- Integrated into the KDS sidebar: when a material runs out, kitchen staff can lock it, which cascades to block all recipe items using it.

### 10.7.6. Stock Alert Report Tab

- **File:** `components/reports/StockAlertTab.tsx`
- Tab inside `WinReports` — shows stock status (OK/LOW/NEGATIVE) with row coloring.
- Low-stock toggle filter defaults to ON.

### 10.7.7. Ingredient Consumption Report Tab

- **File:** `components/reports/IngredientTab.tsx`
- Tab inside `WinReports` — shows ingredient usage over a date range.
- Integrates with the standard `ReportFilterBar` (date range, optional ingredient item filter).

---

## 10.8. Error Classes

| Class | File | Codes |
|---|---|---|
| `StockMovementErrors` | `src/Rpom.Domain/Inventory/StockMovementErrors.cs` | `ItemNotFound`, `ItemNotStockable`, `QuantityNotPositive`, `InvalidUom` |
| `BomLineErrors` | `src/Rpom.Domain/Inventory/BomLineErrors.cs` | `NotFound`, `DuplicateMaterial`, `SellableItemNotFound`, `MaterialItemNotFound`, `SameItem`, `MaterialMustBeStockable`, `MaterialAlreadyHasRecipe`, `MaterialNotRawMaterial`, `InvalidMaterialUom` |
| `ItemUomConversionErrors` | `src/Rpom.Domain/Inventory/ItemUomConversionErrors.cs` | `NotFound`, `DuplicateUom`, `SameAsBaseUom` |

---

## 10.9. Abstractions & Services

### IStockMovementService

**File:** `src/Rpom.Application/Abstraction/Inventory/IStockMovementService.cs`

| Method | Purpose |
|---|---|
| `CreateManualAsync` | Manual STOCK_IN/ADJUST_IN/ADJUST_OUT |
| `DeductAsync` | Auto DEDUCT for OrderItem entering PROCESSING |
| `DeductComponentAsync` | Auto DEDUCT for set-menu component OrderItemDetail |
| `GetReturnBreakdownAsync` | BOM expansion of a refund order item |
| `RestockReturnLinesAsync` | RETURN_IN for refund (idempotent) |
| `GetComponentReturnBreakdownAsync` | BOM expansion of a set-menu refund component |
| `RestockReturnComponentLinesAsync` | RETURN_IN for set-menu refund component (idempotent) |

**Implementation:** `src/Rpom.Infrastructure/Inventory/StockMovementService.cs`  
**DI registration:** `src/Rpom.Infrastructure/DependencyInjection.cs:114`

### IUomConverter

**File:** `src/Rpom.Application/Abstraction/Inventory/IUomConverter.cs`

| Method | Purpose |
|---|---|
| `ToBaseAsync` | Convert qty in any valid UoM to base UoM |
| `IsValidUomAsync` | Check if UoM is usable for the item |

**Implementation:** `src/Rpom.Infrastructure/Inventory/UomConverter.cs`  
Logic: if `uomId == baseUomId` → factor=1; else look up `ItemUomConversion(uomId)`.

---

## 10.10. Integration Points

### Kitchen Lifecycle

Inventory deduction is triggered by kitchen flow transitions, not by order placement:
- **StartCook** (PENDING → PROCESSING) → `DeductAsync` / `DeductComponentAsync`
- **ProcessReturn** (refund line → DONE) → `RestockReturnLinesAsync` / `RestockReturnComponentLinesAsync`

These are called **after** `SaveChangesAsync` for the status transition (`src/Rpom.Application/Kitchen/StartCookOrderItem/StartCookOrderItem.cs:87-91`) — the status change and stock deduction are in separate transactions. This ensures that even if stock deduction fails, the OrderItem is already PROCESSING (the kitchen can cook; the inventory inconsistency is a separate issue to reconcile).

### GetMenu (Cashier)

In `GetMenu.Handler` (`src/Rpom.Application/Cashier/GetMenu/GetMenu.cs:194-205`):
- `IsAvailable = !IsStockable || (CurrentQty - ReservedQty > 0)` — stockable items with zero stock show as unavailable.
- `IsLocked` — checks `ItemAreaLock` for `(ItemId, AreaId)`.
- Both affect FE rendering (unavailable/locked items are greyed out and unselectable).

### GetKitchenMenu (KDS)

In `GetKitchenMenu.Handler` (`src/Rpom.Application/Kitchen/GetKitchenMenu/GetKitchenMenu.cs:111-137`):
- Stock availability: `CurrentQty - ReservedQty > 0` for stockable items.
- Item locks: checks `ItemAreaLock` for `(ItemId, AreaId)`.
- Items are excluded from the KDS menu if locked or out of stock.

### Domain Version Bumps

All inventory mutations bump `VersionScopes.Menu` (and `FLOOR_PLAN` for lock operations). See `src/Rpom.Application/Inventory/CreateStockMovement/CreateStockMovement.cs:114-115`, `src/Rpom.Application/Kitchen/LockIngredient/LockIngredient.cs:127-128`.

---

## 10.11. Future / v1 Optional

- **ReservedQty usage**: Pre-reserve stock when OrderItem is SENT (before PROCESSING). Currently deduction happens only at StartCook.
- **Multi-warehouse**: Out of capstone scope.
- **Recipe versioning**: Multiple recipes per item with effective dates.
- **Batch/Lot tracking**: Not in scope.
- **Automatic low-stock reorder suggestions**: AI Operations Assistant (Area I) reads `ItemStock.UpdatedAt` for polling.
