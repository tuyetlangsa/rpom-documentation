# Menu & Catalog

**Feature Area C** — Part of the RPOM Master Data Management subsystem.

**Status:** Implemented (reconciled 2026-08-15 against source code).

---

## 1. Overview

Menu & Catalog is the core master data subsystem that defines **what a restaurant sells**. It covers six entities: Item (the universal product master), Category (hierarchical organizational tree), ChoiceCategory (reusable modifier groups), SetMenu (composite/ combo products with components and choices), Modifier (the M:N junction linking modifier options to ChoiceCategories), and Uom (unit of measurement).

The subsystem serves two primary consumers:

- **ERP Web (NextERP):** Owner/Manager CRUD screens for all menu entities. The ERP provides the complete administrative surface — WinItem, WinCategory (tree-based grid), WinChoice, WinSetMenu, WinUom — all following the Windows-desktop metaphor with Syncfusion EJ2 Grids.
- **Cashier POS (GetMenu):** A read-only browse query that resolves pricing, filters by Area menu visibility, checks stock availability and per-area out-of-stock locks, and returns fully priced menu items with set-menu specs.

**Key architectural decisions:**

- Item is a **universal master** — one `Item` table covers sellable goods (food/drink), raw ingredients, and future scopes (tools, uniforms). Kind is driven by boolean flags (`IsStockable`, `HasRecipe`), not by Category tree.
- SET_MENU is a **1:1 specialization** (existence of a `SetMenu` row marks the Item as composite). No flag or enum on Item.
- Modifier **IS an Item** (F2 pattern, see GLossary 3.9). The `Modifier` table is a junction between `ChoiceCategory` and `Item` with per-option price and constraints.
- Category is a **self-referencing tree** with denormalized `Path` (semicolon-separated ancestor IDs) and `Level` for fast subtree queries via `LIKE` + `StartsWith`.
- Multi-category model replaces F2's `MainCategoryId` + `ItemSubCategory` junction. Each Item has exactly **one** main category (`ItemCategory.IsMain=true`) and 0..N sub-categories.

---

## 2. Entity Schema

### 2.1 Item (`Item.cs`)

The universal product master. Hub of Areas C, D, E, H, and I.

| Field | Type | Notes |
|---|---|---|
| `Id` | int PK | Auto-increment |
| `Code` | string(50) | Owner-defined item code, unique (case-insensitive). Example: "BOPHO01", "COCA-LON" |
| `Name` | string(200) | Display name |
| `Description` | string(500)? | Optional |
| `ImageUrl` | string(500)? | Cloudinary URL or paste URL |
| `BaseUomId` | int FK | → Uom.Id. **Immutable after creation** (inventory doc §10.2.6.1). Alternative units via `ItemUomConversion` (Area H) |
| `VatPercent` | decimal(5,2) | VAT percentage, e.g. 10.00 for 10% |
| `IsStockable` | bool | `true` → has `ItemStock` row + `StockMovement` ledger (Area H). Source of truth for stockable logic |
| `HasRecipe` | bool | `true` → consumption deducts materials via `BomLine`. Only meaningful when `IsStockable=false`. Guarded by `ItemRecipeRules` — cannot enable on stockable items or items used as material elsewhere; cannot disable while BOM lines exist (see §5.6) |
| `LowStockThreshold` | decimal? | Stock alert threshold in base UoM. Only meaningful when `IsStockable=true` |
| `KitchenStationId` | int? FK | → KitchenStation. NULL when not kitchen-routed (raw ingredients, ready-to-sell items, SET_MENU containers) |
| `PrepMinutes` | int? | Standard cook/prep time in minutes. Entity stays nullable for legacy rows, but Create/Update require it (1–600). Drives the per-item late threshold (`MarkLateOrderItemsJob`) and is the estimator fallback for cook-suggestion `p`. See KDS §10, §15. |
| `IsActive` | bool | Soft delete flag. Default `true` |
| `CreatedAt` | datetime2(3) | |
| `UpdatedAt` | datetime2(3) | |

**Navigation properties:**

- `BaseUom` → `Uom` (required)
- `KitchenStation` → `KitchenStation` (optional)
- `SetMenu` → `SetMenu` (1:1, optional — existence marks Item as SET_MENU)
- `ItemCategories` → `ICollection<ItemCategory>` (M:N via junction)
- `PriceEntries` → `ICollection<PriceEntry>` (Area C pricing)
- `ModifierRoles` → `ICollection<Modifier>` (roles this Item plays as a modifier option)

**Source:** `src/Rpom.Domain/Menu/Item.cs:12-66`

### 2.2 Category (`Category.cs`)

Self-referencing tree for item categorization. Purely organizational — item kind is determined by Item flags, not by Category root.

| Field | Type | Notes |
|---|---|---|
| `Id` | int PK | Auto-increment |
| `Code` | string(50) | Unique |
| `Name` | string(200) | |
| `Description` | string(500)? | |
| `ParentId` | int? FK | Self-ref. NULL for root categories |
| `Path` | string | Denormalized tree path, semicolon-separated ancestor IDs + trailing ';'. Example: "1;5;12;" |
| `Level` | smallint | Depth in tree; root = 0 |
| `DisplayOrder` | smallint | Sorting |
| `IsActive` | bool | |
| `CreatedAt` | datetime2(3) | |
| `UpdatedAt` | datetime2(3) | |

**Navigation:**

- `Parent` → `Category`? (self-ref)
- `Children` → `ICollection<Category>`
- `ItemCategories` → `ICollection<ItemCategory>`

**Seeded roots (v1):** "Hang ban" (sellable), "Nguyen vat lieu" (raw materials). Referenced by app-level constants (`CategoryRootIds` pattern).

**Source:** `src/Rpom.Domain/Menu/Category.cs:10-38`

### 2.3 ItemCategory (`ItemCategory.cs`)

Junction Item ↔ Category with primary category discriminator.

| Field | Type | Notes |
|---|---|---|
| `ItemId` | int FK | Composite PK |
| `CategoryId` | int FK | Composite PK |
| `IsMain` | bool | Exactly 1 row per Item must have `IsMain=true`. 0..N rows have `IsMain=false` |
| `CreatedAt` | datetime2(3) | |

**Source:** `src/Rpom.Domain/Menu/ItemCategory.cs:9-24`

### 2.4 AreaMenuCategory (`AreaMenuCategory.cs`)

Junction Area ↔ Category for menu visibility scoping.

| Field | Type | Notes |
|---|---|---|
| `AreaId` | int FK | Composite PK |
| `CategoryId` | int FK | Composite PK |
| `CreatedAt` | datetime2(3) | |

Including a parent Category implicitly includes ALL descendants (via `Category.Path`).

**Source:** `src/Rpom.Domain/Menu/AreaMenuCategory.cs:11-23`

### 2.5 Uom (`Uom.cs`)

Unit of measurement lookup. Conversion between Uoms is per-item (see `ItemUomConversion` in Area H).

| Field | Type | Notes |
|---|---|---|
| `Id` | int PK | |
| `Code` | string(20) | Machine-readable: "kg", "g", "l", "ml", "chai", "lon", "to", "phan". Unique |
| `Name` | string(50) | |
| `Description` | string(200)? | |
| `IsActive` | bool | |
| `CreatedAt` | datetime2(3) | |
| `UpdatedAt` | datetime2(3) | |

**Source:** `src/Rpom.Domain/Menu/Uom.cs:10-24`

### 2.6 ChoiceCategory (`ChoiceCategory.cs`)

Reusable group of modifier options. Attached to SET_MENU items via `SetMenuDetail` (`DetailType = CHOICE_CATEGORY`).

| Field | Type | Notes |
|---|---|---|
| `Id` | int PK | |
| `Name` | string(100) | Unique. Example: "Loai nuoc", "Muc do cay", "Topping" |
| `Note` | string(200)? | |
| `MinChoice` | smallint | Minimum options customer must select. Default 1 |
| `MaxChoice` | smallint? | Maximum; NULL = unlimited |
| `DisplayOrder` | smallint | |
| `IsActive` | bool | |
| `CreatedAt` | datetime2(3) | |
| `UpdatedAt` | datetime2(3) | |

**Navigation:** `Modifiers` → `ICollection<Modifier>` (the actual modifier options).

**Source:** `src/Rpom.Domain/Menu/ChoiceCategory.cs:10-28`

### 2.7 Modifier (`Modifier.cs`)

M:N junction `ChoiceCategory` ↔ `Item`. Each row = a modifier option (an Item) within a ChoiceCategory, with per-option price and constraints.

| Field | Type | Notes |
|---|---|---|
| `ChoiceCategoryId` | int FK | Composite PK |
| `ItemId` | int FK | Composite PK. The Item playing the role of modifier option |
| `ExtraPrice` | decimal(18,2) | Fixed amount added to SET_MENU price when modifier is selected (x quantity at order time) |
| `MinPerModifier` | int | Per-option lower bound; 0 = optional |
| `MaxPerModifier` | int | Per-option upper bound; e.g. 1 = at most 1, 5 = up to 5 times. Default 1 |
| `DisplayOrder` | smallint | |
| `IsActive` | bool | |
| `CreatedAt` | datetime2(3) | |
| `UpdatedAt` | datetime2(3) | |

**Source:** `src/Rpom.Domain/Menu/Modifier.cs:10-33`

### 2.8 SetMenu (`SetMenu.cs`)

1:1 specialization of Item for SET_MENU aspect. PK = FK = ItemId. Existence of row = marker "this Item is a SET_MENU" (no flag/enum on Item).

| Field | Type | Notes |
|---|---|---|
| `ItemId` | int PK/FK | → Item.Id. 1:1 specialization, no separate Id |
| `Description` | string? | SET_MENU-specific description; complements Item.Description |
| `CreatedAt` | datetime2(3) | |
| `UpdatedAt` | datetime2(3) | |

**Navigation:** `Details` → `ICollection<SetMenuDetail>`.

**Source:** `src/Rpom.Domain/Menu/SetMenu.cs:10-23`

### 2.9 SetMenuDetail (`SetMenuDetail.cs`)

Unified detail rows attached to a SET_MENU. Discriminated by `DetailType`.

| Field | Type | Notes |
|---|---|---|
| `Id` | int PK | |
| `SetMenuItemId` | int FK | → SetMenu.ItemId |
| `DetailType` | string(20) | `COMPONENT` or `CHOICE_CATEGORY` |
| `ComponentItemId` | int? FK | Required when DetailType=COMPONENT; NULL when CHOICE_CATEGORY |
| `ChoiceCategoryId` | int? FK | Required when DetailType=CHOICE_CATEGORY; NULL when COMPONENT |
| `Quantity` | decimal? | Required when COMPONENT; NULL when CHOICE_CATEGORY |
| `IsFixed` | bool? | Component-only: if true, customer cannot skip/replace. NULL when CHOICE_CATEGORY |
| `DisplayOrder` | smallint | Unified — UI renders components + choice groups interleaved |
| `CreatedAt` | datetime2(3) | |
| `UpdatedAt` | datetime2(3) | |

**Valid DetailType values** (`SetMenuDetailType` constants):
- `COMPONENT` — a fixed/optional dish within the set
- `CHOICE_CATEGORY` — a modifier group the customer can choose from

**Source:** `src/Rpom.Domain/Menu/SetMenuDetail.cs:10-39`

---

## 3. API Endpoints

All endpoints under the ERP persona are gated by `Permissions.MasterDataView` (read) or `Permissions.MasterDataManage` (write). Cashier GetMenu is gated by POS permissions.

### 3.1 Items

| Method | Route | Permission | Handler | Summary |
|---|---|---|---|---|
| `GET` | `/api/items` | `master_data:view` | `ListItems` | Paginated list with optional `categoryId` (subtree filter), `search`, `isActive`. Returns `Page<Item>` |
| `GET` | `/api/items/{id}` | `master_data:view` | `GetItem` | Single item detail with category assignments |
| `POST` | `/api/items` | `master_data:manage` | `CreateItem` | Create item with category assignments |
| `PUT` | `/api/items/{id}` | `master_data:manage` | `UpdateItem` | Update item fields + replace category assignments |
| `DELETE` | `/api/items/{id}` | `master_data:manage` | `DeleteItem` | Hard-delete (refused if in use — 7 reference checks) |
| `GET` | `/api/items/{id}/set-menu` | `master_data:view` | `GetSetMenu` | Get SET_MENU spec for an item |
| `PUT` | `/api/items/{id}/set-menu` | `master_data:manage` | `UpsertSetMenu` | Create or update SET_MENU spec (upsert + replace-all details) |
| `DELETE` | `/api/items/{id}/set-menu` | `master_data:manage` | `DeleteSetMenu` | Remove SET_MENU aspect, revert Item to SINGLE |
| `GET` | `/api/items/{id}/bom-lines` | `master_data:view` | `ListBomLines` | List BOM lines (Area H) |
| `POST` | `/api/items/{id}/bom-lines` | `master_data:manage` | `CreateBomLine` | Create BOM line (Area H). **Rejects materials not under the raw-material root category** (`BomLine.MaterialNotRawMaterial`) |
| `GET` | `/api/items/recipes` | `master_data:view` | `ListRecipeItems` | List items for the recipe window, split by `hasRecipe` flag. `hasRecipe=true` returns dishes with BOM line counts; `hasRecipe=false` returns only items eligible to become a recipe (not stockable, not used as material elsewhere). Optional `categoryId`, `search`, `isActive`, `pageNumber`, `pageSize` |
| `PUT` | `/api/items/{itemId}/recipe-flag` | `master_data:manage` | `SetItemRecipe` | Turn `HasRecipe` on or off without touching the rest of the item. Guarded by `ItemRecipeRules`. Returns `{ id, code, name, hasRecipe, bomLineCount }`. 409 when item is used as material elsewhere (`RecipeMaterialInUse`), still has BOM lines (`RecipeHasLines`), or is stockable (`RecipeStockableConflict`) |
| `GET` | `/api/items/{id}/uom-conversions` | `master_data:view` | `ListUomConversions` | List UOM conversions (Area H) |
| `POST` | `/api/items/{id}/uom-conversions` | `master_data:manage` | `CreateUomConversion` | Create UOM conversion (Area H) |

**ListItems response shape** (`ListItems.Item`):
```
{
  id, code, name, imageUrl, baseUomCode, vatPercent,
  isStockable, hasRecipe, isActive, isSetMenu,
  categoryNames: string[],
  primaryCategoryId, primaryCategoryName
}
```

**GetItem / CreateItem / UpdateItem response shape** (`Response`):
```
{
  id, code, name, description, imageUrl,
  baseUomId, baseUomCode, baseUomName, vatPercent,
  isStockable, hasRecipe, lowStockThreshold,
  kitchenStationId, kitchenStationName, prepMinutes, isActive,
  categories: [{ categoryId, name, isMain }],
  createdAt, updatedAt
}
```

**Sources:**
- `src/Rpom.Application/Items/ListItems/ListItems.cs`
- `src/Rpom.Application/Items/GetItem/GetItem.cs`
- `src/Rpom.Application/Items/CreateItem/CreateItem.cs`
- `src/Rpom.Application/Items/UpdateItem/UpdateItem.cs`
- `src/Rpom.Application/Items/DeleteItem/DeleteItem.cs`
- `src/Rpom.Application/Items/SetItemRecipe/SetItemRecipe.cs`
- `src/Rpom.Application/Items/ListRecipeItems/ListRecipeItems.cs`
- `src/Rpom.Application/Items/ItemRecipeRules.cs`
- `src/Rpom.Api/Endpoints/Erp/Items/ListItemsEndpoint.cs`
- `src/Rpom.Api/Endpoints/Erp/Items/CreateItemEndpoint.cs`
- `src/Rpom.Api/Endpoints/Erp/Items/SetItemRecipeEndpoint.cs`
- `src/Rpom.Api/Endpoints/Erp/Items/ListRecipeItemsEndpoint.cs`

### 3.2 Categories

| Method | Route | Permission | Handler | Summary |
|---|---|---|---|---|
| `GET` | `/api/categories` | `master_data:view` | `ListCategories` | List all categories; optional `search`, `isActive`, `RootCode` (subtree filter) |
| `GET` | `/api/categories/{id}` | `master_data:view` | `GetCategory` | Single category with `itemCount`, `childCount` |
| `POST` | `/api/categories` | `master_data:manage` | `CreateCategory` | Create category; auto-computes `Path` + `Level` |
| `PUT` | `/api/categories/{id}` | `master_data:manage` | `UpdateCategory` | Update + optional parent move (cascades Path/Level to descendants) |
| `DELETE` | `/api/categories/{id}` | `master_data:manage` | `DeleteCategory` | Refused if has items or children |

**Response shape:** `{ id, code, name, description, parentId, path, level, displayOrder, isActive, itemCount, childCount, createdAt, updatedAt }`

**Sources:**
- `src/Rpom.Application/Categories/ListCategories/ListCategories.cs`
- `src/Rpom.Application/Categories/CreateCategory/CreateCategory.cs`
- `src/Rpom.Application/Categories/UpdateCategory/UpdateCategory.cs`
- `src/Rpom.Application/Categories/DeleteCategory/DeleteCategory.cs`
- `src/Rpom.Application/Categories/CategoryTreeHelpers.cs`
- `src/Rpom.Api/Endpoints/Erp/Categories/CreateCategoryEndpoint.cs`

### 3.3 Choice Categories

| Method | Route | Permission | Handler | Summary |
|---|---|---|---|---|
| `GET` | `/api/choice-categories` | `master_data:view` | `ListChoiceCategories` | List with optional `search`, `isActive`; includes `modifierCount` |
| `GET` | `/api/choice-categories/{id}` | `master_data:view` | `GetChoiceCategory` | Detail with full modifier list (ItemCode, ItemName, ExtraPrice, constraints) |
| `POST` | `/api/choice-categories` | `master_data:manage` | `CreateChoiceCategory` | Create choice category |
| `PUT` | `/api/choice-categories/{id}` | `master_data:manage` | `UpdateChoiceCategory` | Update fields |
| `DELETE` | `/api/choice-categories/{id}` | `master_data:manage` | `DeleteChoiceCategory` | Refused if in use by SetMenuDetail |
| `PUT` | `/api/choice-categories/{id}/modifiers` | `master_data:manage` | `SetModifiers` | Full-snapshot replace of all modifiers. Returns `{ inserted, updated, deleted, total }` |

**Sources:**
- `src/Rpom.Application/ChoiceCategories/CreateChoiceCategory/CreateChoiceCategory.cs`
- `src/Rpom.Application/ChoiceCategories/GetChoiceCategory/GetChoiceCategory.cs`
- `src/Rpom.Application/ChoiceCategories/SetModifiers/SetModifiers.cs`
- `src/Rpom.Application/ChoiceCategories/DeleteChoiceCategory/DeleteChoiceCategory.cs`
- `src/Rpom.Api/Endpoints/Erp/ChoiceCategories/SetModifiersEndpoint.cs`

### 3.4 UOMs

| Method | Route | Permission | Handler | Summary |
|---|---|---|---|---|
| `GET` | `/api/uoms` | `master_data:view` | `ListUoms` | List; optional `search`, `isActive` |
| `GET` | `/api/uoms/{id}` | `master_data:view` | `GetUom` | Single Uom |
| `POST` | `/api/uoms` | `master_data:manage` | `CreateUom` | Create; code unique (case-insensitive) |
| `PUT` | `/api/uoms/{id}` | `master_data:manage` | `UpdateUom` | Update (code editable even when in use) |
| `DELETE` | `/api/uoms/{id}` | `master_data:manage` | `DeleteUom` | Refused if referenced by any of 6 tables |

**Sources:**
- `src/Rpom.Application/Uoms/CreateUom/CreateUom.cs`
- `src/Rpom.Application/Uoms/ListUoms/ListUoms.cs`
- `src/Rpom.Application/Uoms/UpdateUom/UpdateUom.cs`
- `src/Rpom.Application/Uoms/DeleteUom/DeleteUom.cs`
- `src/Rpom.Api/Endpoints/Erp/Uoms/CreateUomEndpoint.cs`

### 3.5 Area Menu Visibility

| Method | Route | Permission | Handler | Summary |
|---|---|---|---|---|
| `PUT` | `/api/areas/{areaId}/menu-categories` | `master_data:manage` | `SetAreaMenuCategories` | Full-snapshot replace of categories assigned to an area's menu |
| `GET` | `/api/areas/{areaId}/menu-categories` | `master_data:view` | `GetAreaMenuCategories` | List current category assignments for an area |

**Source:** `src/Rpom.Application/Areas/SetAreaMenuCategories/SetAreaMenuCategories.cs`

### 3.6 Cashier GetMenu

| Method | Route | Permission | Handler | Summary |
|---|---|---|---|---|
| `GET` | `/api/cashier/menu?tableId={id}` | `CashierViewMenu` (`menu:view_cashier`) | `GetMenu` | Full menu for a table's area: categories (visible + ancestors), items with resolved prices, stock availability, per-area locks, set-menu specs |

**Response shape** (`GetMenu.Response`):
```
{
  tableId, areaId, areaName,
  serviceChargePercent, serviceChargeVatPercent,
  priceTableId, priceTableName, resolvedAt,
  categories: [{ categoryId, code, name, parentId, path, displayOrder, itemCount }],
  items: [{
    itemId, code, name, description, imageUrl,
    baseUomId, uomCode, uomName, categoryIds,
    kitchenStationId, kitchenStationName,
    isSetMenu, isStockable, isAvailable, isLocked,
    rawPrice, isVatIncluded, vatPercent, basePrice, displayPrice,
    setMenu?: { mainComponents, choiceCategories }
  }]
}
```

**Source:** `src/Rpom.Application/Cashier/GetMenu/GetMenu.cs`

---

## 4. Detailed Flows

### 4.1 Category Tree Management

The Category tree uses a denormalized `Path` (semicolon-separated ancestor IDs) and `Level` for efficient subtree queries.

**ComputePath** (`CategoryTreeHelpers.cs:18-21`):
```
Root: "1;"
Child of root: "1;5;"
Grandchild: "1;5;12;"
```

**Descendant query** (used by `ListItems` when `categoryId` filter is provided): `WHERE c.Path LIKE 'parentId;%'` covers both self and all descendants.

**Parent move** (`UpdateCategory` handler): When `ParentId` changes, the handler:
1. Validates no cycles via `WouldCreateCycle`: checks if newParent.Path contains `candidateId;` (proof: `CategoryTreeHelpers.cs:31-39`)
2. Updates the node's Path + Level
3. Calls `RecomputeDescendantsAsync` to cascade Path/Level through every descendant whose old Path starts with the old prefix (`CategoryTreeHelpers.cs:46-69`)

**Why semicolon-terminated Path?** The trailing ';' lets `LIKE 'parentPath%'` select all descendants (including the parent itself if needed) without OR-ing. Without trailing ';', `LIKE '1%'` would falsely match "12".

### 4.2 Item CRUD with Category Assignment

**Create flow:**
1. Validate code uniqueness (case-insensitive)
2. Validate BaseUomId exists and is active
3. Validate KitchenStationId exists and is active (if provided)
4. Validate all `CategoryId`s in `Categories` input exist
5. Validate exactly 1 category has `IsMain=true` and at least 1 category total
6. Create Item + all `ItemCategory` junctions in same transaction
7. Write AuditLog, bump VersionScope.MENU

**Replace junction strategy for Update:** The simplest approach — remove all existing `ItemCategory` rows, then add the desired set. No diff/merge logic. This is safe because `ItemCategory` is an append-only junction with no additional transactional state.

**Delete guard:** `DeleteItem` checks 7 tables before allowing hard-delete:
- `CartItem`, `OrderItem`, `TicketItemSum`, `PriceEntry`, `BomLine`, `SetMenuDetail`, `Modifier`
If any reference exists, returns `ItemErrors.InUse`. Owner should toggle `IsActive=false` instead.

### 4.3 Set Menu Upsert

`UpsertSetMenu` is a single endpoint for both create and update of the SET_MENU aspect:

1. Validate the Item exists
2. Validate no self-referencing components (`SetMenuErrors.SelfComponent`)
3. Validate all `ComponentItemId`s exist as Items
4. Validate all `ChoiceCategoryId`s exist and are active
5. Upsert the `SetMenu` row (create if not exists, update Description if exists)
6. Replace-all `SetMenuDetail` rows — remove existing, add new from payload

**DeleteSetMenu** simply removes the `SetMenu` row (details cascade via ORM). The Item reverts to SINGLE. The Item master row is untouched.

### 4.4 Choice Category + Modifiers

`SetModifiers` performs a full-snapshot replace of all modifiers in a ChoiceCategory:

1. Load existing modifiers for the ChoiceCategory
2. Diff by composite key `(ChoiceCategoryId, ItemId)`:
   - New ItemId → INSERT
   - Existing ItemId with changed fields → UPDATE
   - ItemId absent from payload → DELETE
3. Three validation checks before any write:
   - `MaxPerModifier` must not exceed `MaxChoice` of the category
   - `MinPerModifier` must not exceed `MaxPerModifier` on the same row
   - Sum of all `MinPerModifier` must not exceed `MaxChoice`
4. Duplicate ItemId in payload is rejected

### 4.5 GetMenu — Cashier Menu Resolution

The most complex read flow in the system, servicing the Cashier POS menu browse:

1. **Area resolution** — resolve table → area → area config (SC%, SC VAT%)
2. **Category visibility** — load `AreaMenuCategory` rows for the area, expand each linked category's subtree via `Path.StartsWith`, then also include ancestor categories whose IDs appear in any visible category's Path (so FE can build a complete drill-down tree)
3. **Item resolution** — find all items whose `ItemCategory` links intersect with visible categories; filter to active only
4. **Pricing resolution** (`IMenuPriceResolver`): resolve active price table by date, find most-specific variant per item (highest Spec, tie-break by newest CreatedAt). Unpriced items are silently hidden
5. **Stock availability** — for stockable items, check `ItemStock.CurrentQty - ReservedQty > 0`
6. **Per-area locks** — check `ItemAreaLock` for this (Item, Area) pair
7. **Price normalization** (`MenuPricing.ComputePrices`): compute `BasePrice` (pre-VAT) and `DisplayPrice` (all-in including VAT, excluding SC)
8. **Set-menu specs** — for SET_MENU items, load `SetMenuDetail` rows, filter to active components and active choice categories, fetch modifier options

The response returns both `BasePrice` (what FE submits when adding to cart) and `DisplayPrice` (what the customer sees on screen).

### 4.6 Area Menu Category Assignment

`SetAreaMenuCategories` replaces all category assignments for an area in one call:

1. Validate area exists
2. Validate all requested category IDs exist and are active
3. Diff with existing: insert new IDs, delete removed IDs
4. No-op if nothing changed
5. GET `/api/areas/{areaId}/menu-categories` lists current assignments

When a parent category is assigned, GetMenu expands it to all descendants via `Path.StartsWith`. The FE `WinAreaMenuCategory` normalizes checked IDs before PUT — if a parent is checked, child IDs are dropped from the payload since the subtree expansion handles them.

### 4.7 Standalone Recipe Window

The recipe window is a dedicated management surface (NextERP page `nexterp.recipes`, granted to Manager by default) that lets owners manage `Item.HasRecipe` and BOM lines without the full item-edit context.

**ListRecipeItems** (`ListRecipeItems.cs`): Two modes controlled by the `hasRecipe` query parameter:
- `hasRecipe=true` (default): returns items where `HasRecipe=true`, each with `BomLineCount` and `ActiveBomLineCount` so the window can flag a dish that has the flag on but nothing to deduct.
- `hasRecipe=false`: returns only items that would pass `ItemRecipeRules` — not stockable and not already used as someone else's material. Offering ineligible items and failing on write is avoided by pre-filtering.

Both modes support `categoryId` (subtree filter), `search`, `isActive`, and pagination.

**SetItemRecipe** (`SetItemRecipe.cs`): Flips `Item.HasRecipe` on or off in isolation, without touching categories, prep time, or kitchen station. The recipe window's payload has none of the context `UpdateItem` requires, so this is a dedicated command rather than a full item round-trip that could clobber fields it never displayed.

**ItemRecipeRules** (`ItemRecipeRules.cs`): Shared guard used by both `SetItemRecipe` and `UpdateItem` to enforce flag consistency:
- **Enabling** (`false → true`): blocked if item is stockable (`RecipeStockableConflict`) or used as a material in another item's recipe (`RecipeMaterialInUse`). Both guards protect single-level BOM expansion — `DeductAsync` walks one level only.
- **Disabling** (`true → false`): blocked if any `BomLine` rows still reference the item (`RecipeHasLines`). The lines would become unreachable (never read by `DeductAsync`), causing silent stock drift.
- **No-op** (unchanged): returns success immediately, so callers can invoke unconditionally.

**Source:** `src/Rpom.Application/Items/ItemRecipeRules.cs:1-62`

### 4.8 BOM Material Restriction to Raw-Material Root

BOM materials (recipe ingredients) are restricted to items whose main category descends from the **Nguyen vat lieu** (raw materials) root. Previously, the only filter was `IsStockable && !HasRecipe`, which matched sellable items like canned drinks (28 of 31 picker results were HANG_BAN).

**GetBomMaterials** (`GetBomMaterials.cs`): The lookup query now joins through `ItemCategory` (where `IsMain=true`) → `Category.Path` and filters to items whose main category path starts with the raw-material root's path. This mirrors the signal `CreateItem` uses to decide sellability.

**CreateBomLine** (`CreateBomLine.cs`): Enforces the same constraint server-side — the dropdown filter shapes the UI, but the endpoint is reachable with any item ID. If the material's main category does not descend from `NGUYEN_VAT_LIEU`, returns `BomLine.MaterialNotRawMaterial` (400).

**Source:** `src/Rpom.Application/Lookups/GetBomMaterials/GetBomMaterials.cs`, `src/Rpom.Application/Items/CreateBomLine/CreateBomLine.cs:83-96`

---

## 5. Validation Rules

### 5.1 Item Validation

| Rule | Location | Code |
|---|---|---|
| Code: required, max 50 chars | `CreateItem.Validator` | `RuleFor(x => x.Code).NotEmpty().MaximumLength(50)` |
| Name: required, max 200 chars | `CreateItem.Validator` | `RuleFor(x => x.Name).NotEmpty().MaximumLength(200)` |
| Description: max 500 chars | `CreateItem.Validator` | `RuleFor(x => x.Description).MaximumLength(500)` |
| ImageUrl: max 500 chars | `CreateItem.Validator` | `RuleFor(x => x.ImageUrl).MaximumLength(500)` |
| BaseUomId: must be > 0 | `CreateItem.Validator` | `RuleFor(x => x.BaseUomId).GreaterThan(0)` |
| VatPercent: 0 to 100 inclusive | `CreateItem.Validator` | `RuleFor(x => x.VatPercent).InclusiveBetween(0m, 100m)` |
| PrepMinutes: 1 to 600 (required) | `CreateItem`/`UpdateItem.Validator` | `RuleFor(x => x.PrepMinutes).InclusiveBetween(1, 600)` |
| LowStockThreshold: >= 0 when provided | `CreateItem.Validator` | `RuleFor(x => x.LowStockThreshold).GreaterThanOrEqualTo(0m).When(x => x.LowStockThreshold.HasValue)` |
| At least 1 category required | `CreateItem.Validator` | `RuleFor(x => x.Categories).NotEmpty()` |
| Exactly 1 main category | `CreateItem.Validator` | `RuleFor(x => x.Categories).Must(cs => cs.Count(c => c.IsMain) == 1)` |
| Code case-insensitive unique | `CreateItem.Handler` | DB unique index + pre-check: `AnyAsync(x => x.Code.ToLower() == codeLower)` |
| Code unique on update (exclude self) | `UpdateItem.Handler` | `AnyAsync(x => x.Id != request.Id && x.Code.ToLower() == codeLower)` |
| **BaseUomId immutable after creation** | `UpdateItem.Handler` | `request.BaseUomId != entity.BaseUomId` → `ItemErrors.BaseUomImmutable`. Stock, UoM conversions and BOM lines are all denominated in it — see inventory doc §10.2.6.1 |
| BaseUom must be active | `CreateItem.Handler` | `Where(u => u.Id == request.BaseUomId && u.IsActive)` |
| KitchenStation must be active | `CreateItem.Handler` | `Where(s => s.Id == request.KitchenStationId.Value && s.IsActive)` |
| All CategoryIds must exist | `CreateItem.Handler` | `cats.Count != categoryIds.Count` → failure |

### 5.2 Category Validation

| Rule | Location | Code |
|---|---|---|
| Code: required, max 50 chars | `CreateCategory.Validator` | `RuleFor(x => x.Code).NotEmpty().MaximumLength(50)` |
| Name: required, max 200 chars | `CreateCategory.Validator` | `RuleFor(x => x.Name).NotEmpty().MaximumLength(200)` |
| Description: max 500 chars | `CreateCategory.Validator` | `RuleFor(x => x.Description).MaximumLength(500)` |
| DisplayOrder: >= 0 | `CreateCategory.Validator` | `RuleFor(x => x.DisplayOrder).GreaterThanOrEqualTo((short)0)` |
| Code case-insensitive unique | `CreateCategory.Handler` | `AnyAsync(x => x.Code.ToLower() == codeLower)` |
| ParentId must reference existing category | `CreateCategory.Handler` | `parent is null` → check |
| Cannot set self as parent | `UpdateCategory.Handler` | `request.ParentId.Value == entity.Id` → `ParentSelf` |
| Cannot create parent cycle | `UpdateCategory.Handler` | `WouldCreateCycle(newParent, entity.Id)` → `ParentCycle` |
| Delete refused if has items | `DeleteCategory.Handler` | `ItemCategories.AnyAsync(ic => ic.CategoryId == request.Id)` |
| Delete refused if has children | `DeleteCategory.Handler` | `Categories.AnyAsync(c => c.ParentId == request.Id)` |

### 5.3 ChoiceCategory Validation

| Rule | Location | Code |
|---|---|---|
| Name: required, max 100 chars | `CreateChoiceCategory.Validator` | `RuleFor(x => x.Name).NotEmpty().MaximumLength(100)` |
| Note: max 200 chars | `CreateChoiceCategory.Validator` | `RuleFor(x => x.Note).MaximumLength(200)` |
| MinChoice >= 0 | `CreateChoiceCategory.Validator` | `RuleFor(x => x.MinChoice).GreaterThanOrEqualTo((short)0)` |
| MaxChoice >= MinChoice (when provided) | `CreateChoiceCategory.Validator` | `.GreaterThanOrEqualTo(x => x.MinChoice).When(x => x.MaxChoice.HasValue)` |
| DisplayOrder >= 0 | `CreateChoiceCategory.Validator` | `RuleFor(x => x.DisplayOrder).GreaterThanOrEqualTo((short)0)` |
| Name unique (case-insensitive) | `CreateChoiceCategory.Handler` | `AnyAsync(c => c.Name.ToLower() == nameLower)` |
| Delete refused if referenced by SetMenuDetail | `DeleteChoiceCategory.Handler` | `SetMenuDetails.AnyAsync(d => d.ChoiceCategoryId == request.Id)` |

### 5.4 Modifier Validation (SetModifiers)

Validation runs in two phases: duplicate and existence checks first (so item names can be resolved for error messages), then limit checks.

| Rule | Location | Code |
|---|---|---|
| ItemId > 0 | `SetModifiers.Validator` | `RuleFor(x => x.ItemId).GreaterThan(0)` |
| ExtraPrice >= 0 | `SetModifiers.Validator` | `RuleFor(x => x.ExtraPrice).GreaterThanOrEqualTo(0)` |
| MinPerModifier >= 0 | `SetModifiers.Validator` | `RuleFor(x => x.MinPerModifier).GreaterThanOrEqualTo(0)` |
| MaxPerModifier >= 1 | `SetModifiers.Validator` | `RuleFor(x => x.MaxPerModifier).GreaterThanOrEqualTo(1)` |
| No duplicate ItemId in payload | `SetModifiers.Handler` | `itemIds.Count != itemIds.Distinct().Count()` → `DuplicateModifierItem`. Runs before existence check |
| All modifier ItemIds must exist | `SetModifiers.Handler` | `found != distinct.Count` → `ItemNotFound` |
| MaxPerModifier ≤ MaxChoice | `SetModifiers.Handler` | Each modifier's `MaxPerModifier > cc.MaxChoice` → `MaxPerModifierExceedsMaxChoice(itemName, maxPerModifier, maxChoice)` |
| MinPerModifier ≤ MaxPerModifier | `SetModifiers.Handler` | `m.MinPerModifier > m.MaxPerModifier` → `MinPerModifierExceedsMaxPerModifier(itemName, minPerModifier, maxPerModifier)` |
| Σ MinPerModifier ≤ MaxChoice | `SetModifiers.Handler` | `sumMin > cc.MaxChoice.Value` → `MinPerModifierSumExceedsMaxChoice(sumMin, maxChoice)` |

**Readable error messages** (commit `fa4b086`): Error messages were refactored to use on-screen labels (Món, Nhóm lựa chọn, Min, Max), name the offending dish, quote the numbers, and end with the action that fixes it. Previously they leaked column names and raw IDs ("MaxPerModifier of Item 135") which the restaurant owner could not map back to the screen. Item names are resolved before limit checks run — the duplicate and not-found guards execute first so names are available for the three limit error messages.

### 5.5 SetMenu Validation

| Rule | Location | Code |
|---|---|---|
| ItemId > 0 | `UpsertSetMenu.Validator` | `RuleFor(x => x.ItemId).GreaterThan(0)` |
| DetailType must be COMPONENT or CHOICE_CATEGORY | `UpsertSetMenu.Validator` | `.Must(t => t == "COMPONENT" || t == "CHOICE_CATEGORY")` |
| COMPONENT: requires ComponentItemId + Quantity > 0 + IsFixed | `UpsertSetMenu.Validator` | `.NotNull().When(...)` |
| COMPONENT: ChoiceCategoryId must be null | `UpsertSetMenu.Validator` | `.Null().When(x => x.DetailType == "COMPONENT")` |
| CHOICE_CATEGORY: requires ChoiceCategoryId | `UpsertSetMenu.Validator` | `.NotNull().When(x => x.DetailType == "CHOICE_CATEGORY")` |
| CHOICE_CATEGORY: ComponentItemId must be null | `UpsertSetMenu.Validator` | `.Null().When(x => x.DetailType == "CHOICE_CATEGORY")` |
| Self-component forbidden | `UpsertSetMenu.Handler` | `componentIds.Contains(request.ItemId)` → `SelfComponent` |
| All component Items must exist | `UpsertSetMenu.Handler` | `found != componentIds.Count` → `ComponentNotFound` |
| All choice categories must be active | `UpsertSetMenu.Handler` | `found != choiceCategoryIds.Count` → `ChoiceCategoryNotFound` |

### 5.6 Recipe Flag Validation (SetItemRecipe / UpdateItem)

The `HasRecipe` flag is guarded by `ItemRecipeRules.ValidateTransitionAsync`, shared by both `SetItemRecipe` and `UpdateItem` so neither path can reach an inconsistent state.

| Rule | Location | Code |
|---|---|---|
| Cannot enable HasRecipe on a stockable item | `ItemRecipeRules` | `isStockable && newHasRecipe` → `RecipeStockableConflict`. Stock deduction branches on `HasRecipe` — both flags set would cause the item's own `ItemStock` to drift upward forever |
| Cannot enable HasRecipe on an item used as material elsewhere | `ItemRecipeRules` | `BomLines.Any(bl => bl.MaterialItemId == itemId)` → `RecipeMaterialInUse`. Would create a second BOM level that never deducts |
| Cannot disable HasRecipe while BOM lines exist | `ItemRecipeRules` | `BomLines.Any(bl => bl.SellableItemId == itemId)` → `RecipeHasLines`. Lines would become unreachable, causing silent stock drift |
| Flag unchanged → no-op | `ItemRecipeRules` | Returns success immediately; callers invoke unconditionally |

### 5.7 BOM Material Validation (CreateBomLine / GetBomMaterials)

| Rule | Location | Code |
|---|---|---|
| Material must be stockable | `CreateBomLine.Handler` | `!material.IsStockable` → `MaterialMustBeStockable` |
| Material must not have its own recipe | `CreateBomLine.Handler` | `material.HasRecipe` → `MaterialAlreadyHasRecipe` (single-level BOM invariant) |
| Material's main category must descend from Nguyen vat lieu root | `CreateBomLine.Handler` | Main category path does not start with raw-material root path → `MaterialNotRawMaterial`. Mirrors `GetBomMaterials` filter |
| Sellable and material cannot be the same item | `CreateBomLine.Handler` | `sellableItemId == materialItemId` → `SameItem` |
| No duplicate material in recipe | `CreateBomLine.Handler` | `BomLines.Any(bl => bl.SellableItemId == id && bl.MaterialItemId == materialId)` → `DuplicateMaterial` |

### 5.8 Uom Validation

| Rule | Location | Code |
|---|---|---|
| Code: required, non-whitespace, max 20 chars | `CreateUom.Validator` | `.NotEmpty().Must(...).MaximumLength(20)` |
| Name: required, max 50 chars | `CreateUom.Validator` | `.NotEmpty().MaximumLength(50)` |
| Description: max 200 chars | `CreateUom.Validator` | `.MaximumLength(200)` |
| Code case-insensitive unique | `CreateUom.Handler` | `AnyAsync(x => x.Code.ToLower() == codeLower)` |
| Delete refused if referenced by 6 tables | `DeleteUom.Handler` | Items, ItemUomConversions, BomLines, CartItems, OrderItems, TicketItemSums |
| Code editable even when in use | `UpdateUom.cs:20-21` | BR-2: snapshot tables already captured UomCode at write time |
| IsActive=false allowed regardless of FK refs | `UpdateUom.cs:21` | BR-3: soft retire |

---

## 6. Business Rules

| ID | Rule | Verification |
|---|---|---|
| BR-MC-01 | Item code is case-insensitive unique across all items. | **Verified** — `CreateItem.Handler` pre-check + DB unique index |
| BR-MC-02 | Each item must belong to at least 1 category, with exactly 1 main category. | **Verified** — `CreateItem.Validator` rules |
| BR-MC-03 | An item can be a SET_MENU (composite) or SINGLE (atomic). The type is derived: an Item is a SET_MENU iff a `SetMenu` row with its Id exists. | **Verified** — `Item.SetMenu` navigation check |
| BR-MC-04 | A SET_MENU cannot contain itself as a component. | **Verified** — `SetMenuErrors.SelfComponent` |
| BR-MC-05 | A SET_MENU's fixed components must exist as active items. | **Verified** — `UpsertSetMenu.Handler` validates existence |
| BR-MC-06 | Choice categories attached to a SET_MENU must be active. | **Verified** — `UpsertSetMenu.Handler` checks `c.IsActive` |
| BR-MC-07 | A modifier's MaxPerModifier must not exceed the ChoiceCategory's MaxChoice. | **Verified** — `SetModifiers.Handler` validates constraint |
| BR-MC-08 | MinPerModifier must not exceed MaxPerModifier on the same modifier row. | **Verified** — `SetModifiers.Handler` |
| BR-MC-09 | Sum of all MinPerModifier across all modifiers must not exceed MaxChoice. | **Verified** — `SetModifiers.Handler` |
| BR-MC-10 | A ChoiceCategory cannot contain duplicate modifier items. | **Verified** — `ChoiceCategoryErrors.DuplicateModifierItem` |
| BR-MC-11 | Category tree cannot have cycles. Changing a category's parent to a descendant is rejected. | **Verified** — `WouldCreateCycle` check |
| BR-MC-12 | A category with items assigned cannot be hard-deleted. | **Verified** — `CategoryErrors.InUseByItems` |
| BR-MC-13 | A category with children cannot be hard-deleted. | **Verified** — `CategoryErrors.InUseByChildren` |
| BR-MC-14 | An item referenced by any transactional or pricing table (CartItem, OrderItem, TicketItemSum, PriceEntry, BomLine, SetMenuDetail, Modifier) cannot be hard-deleted. | **Verified** — `ItemErrors.InUse` (7-table check) |
| BR-MC-15 | A UoM referenced by any table (Items, ItemUomConversions, BomLines, CartItems, OrderItems, TicketItemSums) cannot be hard-deleted. | **Verified** — `UomErrors.InUse` (6-table check) |
| BR-MC-16 | Code is editable on UoM even when in use — snapshot tables captured the code at write time. | **Verified** — `UpdateUom.cs` handler |
| BR-MC-17 | IsActive=false on UoM is allowed regardless of FK references (soft retire). | **Verified** — `UpdateUom.cs` handler (no reference check for deactivation) |
| BR-MC-18 | Item kind (sellable vs material) is driven by `IsStockable` + `HasRecipe` flags, not by Category tree position. | **Verified** — `Item.cs` doc comment |
| BR-MC-19 | A ChoiceCategory referenced by any SetMenuDetail cannot be hard-deleted. | **Verified** — `ChoiceCategoryErrors.InUse` |
| BR-MC-20 | Categories assigned to an area for menu visibility must be active. | **Verified** — `SetAreaMenuCategories.Handler` checks `c.IsActive` |
| BR-MC-21 | Unpriced items are silently hidden from the Cashier menu. | **Verified** — `GetMenu.Handler`: `pricedItems = items.Where(i => winnerByItem.ContainsKey(i.Id))` |
| BR-MC-22 | Item price in GetMenu is pre-VAT (`BasePrice`) for cart submission and all-in (`DisplayPrice`) for customer viewing. | **Verified** — `MenuPricing.ComputePrices` |
| BR-MC-23 | Stock-unavailable items (stockable with zero/negative available qty) are marked `isAvailable=false` but still visible. | **Verified** — `GetMenu.Handler`: `available = !i.IsStockable || stockAvail.GetValueOrDefault(i.Id, true)` |
| BR-MC-24 | Per-area locked items (`ItemAreaLock`) are marked `isLocked=true` but still visible. | **Verified** — `GetMenu.Handler`: `lockedItemIds` HashSet check |
| BR-MC-25 | Including a parent category in `AreaMenuCategory` implicitly includes all descendants. | **Verified** — `GetMenu.Handler` subtree expansion via `Path.StartsWith` |
| BR-MC-26 | `HasRecipe` cannot be enabled on a stockable item (deduction would double-branch). | **Verified** — `ItemRecipeRules.ValidateTransitionAsync` returns `RecipeStockableConflict` |
| BR-MC-27 | `HasRecipe` cannot be enabled on an item that is used as a material in another item's recipe (single-level BOM invariant). | **Verified** — `ItemRecipeRules` returns `RecipeMaterialInUse` |
| BR-MC-28 | `HasRecipe` cannot be disabled while BOM lines still reference the item (would strand lines, causing silent stock drift). | **Verified** — `ItemRecipeRules` returns `RecipeHasLines` |
| BR-MC-29 | BOM materials must descend from the Nguyen vat lieu (raw materials) root category — stockable-and-recipe-free alone does not qualify (e.g. canned drinks are sellable, not ingredients). | **Verified** — `CreateBomLine.Handler` + `GetBomMaterials` query filter |

---

## 7. Error Messages

All error messages are defined as static `Error` instances in aggregate-specific error classes.

### 7.1 Item Errors (`ItemErrors.cs`)

| Code | Message | Type |
|---|---|---|
| `Item.NotFound` | Khong tim thay hang hoa. | NotFound |
| `Item.CodeDuplicate` | Ma hang hoa da ton tai. | Conflict |
| `Item.UomNotFound` | Don vi tinh duoc tham chieu khong ton tai. | NotFound |
| `Item.KitchenStationNotFound` | Bep duoc tham chieu khong ton tai. | NotFound |
| `Item.CategoriesRequired` | Hang hoa phai thuoc it nhat 1 nhom. | BadRequest |
| `Item.PrimaryCategoryRequired` | Phai chi dinh dung 1 nhom chinh (primary category). | BadRequest |
| `Item.CategoryNotFound` | Mot nhom duoc tham chieu khong ton tai. | NotFound |
| `Item.InUse` | Khong xoa duoc — hang hoa dang duoc su dung (don hang, bang gia, cong thuc, hoac set menu). Hay tat kich hoat thay vi xoa. | Conflict |
| `Item.WrongStation` | Hang hoa nay khong thuoc khu bep cua ban — khong the bat/tat het hang. | Conflict |
| `Item.NotKitchenRouted` | Hang hoa nay khong gan khu bep nao — khong the thao tac het hang tai bep. | Conflict |
| `Item.AreaNotServing` | Khu vuc duoc chon khong phuc vu mon nay — khong the khoa/mo tai day. Hoac tat ca AreaId phai > 0. | BadRequest |
| `Item.Locked` | Mon nay dang duoc bep danh het hang tai khu vuc nay — khong the them vao don. | Conflict |
| `Item.NotAnIngredient` | Hang hoa nay khong phai nguyen vat lieu (khong duoc dung lam material trong cong thuc nao). | BadRequest |
| `Item.RecipeMaterialInUse` | Không bật được công thức — hàng hoá này đang là nguyên liệu trong công thức của món khác. Công thức chỉ hỗ trợ 1 cấp, nên một hàng hoá không thể vừa là nguyên liệu vừa có công thức riêng. | Conflict |
| `Item.RecipeHasLines` | Không tắt được công thức — món này vẫn còn dòng nguyên liệu. Hãy xoá hết nguyên liệu trong công thức trước. | Conflict |
| `Item.RecipeStockableConflict` | Không bật được công thức — hàng hoá này đang bật theo dõi tồn kho. Món có công thức thì trừ kho qua nguyên liệu, nên bản thân nó không được track tồn. | Conflict |

### 7.2 Category Errors (`CategoryErrors.cs`)

| Code | Message | Type |
|---|---|---|
| `Category.NotFound` | Khong tim thay nhom hang. | NotFound |
| `Category.CodeDuplicate` | Ma nhom hang da ton tai. | Conflict |
| `Category.ParentNotFound` | Nhom cha khong ton tai. | NotFound |
| `Category.ParentSelf` | Mot nhom khong the la cha cua chinh no. | BadRequest |
| `Category.ParentCycle` | Doi cha se tao vong lap — khong hop le. Ban dang gan cha la mot nhom con cua chinh no. | BadRequest |
| `Category.InUseByItems` | Khong xoa duoc — dang co hang hoa thuoc nhom nay. Hay chuyen hang hoa sang nhom khac truoc. | Conflict |
| `Category.InUseByChildren` | Khong xoa duoc — nhom nay con nhom con. Hay xoa hoac chuyen nhom con truoc. | Conflict |

### 7.3 Choice Category Errors (`ChoiceCategoryErrors.cs`)

| Code | Message | Type |
|---|---|---|
| `ChoiceCategory.NotFound` | Khong tim thay Nhom lua chon. | NotFound |
| `ChoiceCategory.NameDuplicate` | Ten Nhom lua chon da ton tai. | Conflict |
| `ChoiceCategory.InUse` | Khong xoa duoc vi Nhom lua chon dang duoc Set menu su dung. | Conflict |
| `ChoiceCategory.ItemNotFound` | Có món trong danh sách không còn tồn tại. Hãy tải lại trang rồi chọn lại món. | NotFound |
| `ChoiceCategory.DuplicateModifierItem` | Một món đang bị thêm hai lần vào nhóm này. Hãy xoá bớt dòng trùng. | BadRequest |
| `Modifier.MaxPerModifierExceedsMaxChoice`(itemName, maxPerModifier, maxChoice) | Món "{itemName}" đang cho chọn tối đa {maxPerModifier}, nhiều hơn mức tối đa {maxChoice} của cả nhóm nên khách sẽ không bao giờ chọn được đủ. Hãy giảm Max của món xuống {maxChoice}, hoặc tăng Max của nhóm lựa chọn. | BadRequest |
| `Modifier.MinPerModifierExceedsMaxPerModifier`(itemName, minPerModifier, maxPerModifier) | Món "{itemName}" có Min ({minPerModifier}) lớn hơn Max ({maxPerModifier}). Hãy nhập Min nhỏ hơn hoặc bằng Max. | BadRequest |
| `Modifier.MinPerModifierSumExceedsMaxChoice`(sumMin, maxChoice) | Tổng Min của các món trong nhóm là {sumMin}, vượt mức tối đa {maxChoice} của cả nhóm nên khách không thể chọn đủ số lượng bắt buộc. Hãy giảm Min ở một vài món, hoặc tăng Max của nhóm lựa chọn. | BadRequest |

### 7.4 Set Menu Errors (`SetMenuErrors.cs`)

| Code | Message | Type |
|---|---|---|
| `SetMenu.NotASetMenu` | Mat hang nay khong phai Set menu. | NotFound |
| `SetMenu.ComponentNotFound` | Mot hoac nhieu Mat hang thanh phan khong ton tai. | NotFound |
| `SetMenu.SelfComponent` | Set menu khong the chua chinh no lam thanh phan. | BadRequest |
| `SetMenu.ChoiceCategoryNotFound` | Mot hoac nhieu Nhom lua chon khong ton tai hoac da ngung dung. | NotFound |

### 7.5 Uom Errors (`UomErrors.cs`)

| Code | Message | Type |
|---|---|---|
| `Uom.NotFound` | Khong tim thay don vi tinh. | NotFound |
| `Uom.CodeDuplicate` | Ma don vi tinh da ton tai. | Conflict |
| `Uom.InUse` | Khong xoa duoc vi don vi tinh dang duoc su dung boi Hang hoa. Hay doi don vi tinh cua cac Hang hoa truoc. | Conflict |

### 7.6 BOM Line Errors (`BomLineErrors.cs`)

| Code | Message | Type |
|---|---|---|
| `BomLine.NotFound` | Không tìm thấy dòng công thức. | NotFound |
| `BomLine.DuplicateMaterial` | Nguyên liệu này đã có trong công thức. | Conflict |
| `BomLine.SellableItemNotFound` | Hàng hoá bán không tồn tại. | NotFound |
| `BomLine.MaterialItemNotFound` | Nguyên liệu không tồn tại. | NotFound |
| `BomLine.SameItem` | Hàng hoá bán và nguyên liệu không thể giống nhau. | BadRequest |
| `BomLine.MaterialMustBeStockable` | Nguyên liệu phải là item có IsStockable. | BadRequest |
| `BomLine.MaterialNotRawMaterial` | Nguyên liệu phải thuộc nhóm Nguyên vật liệu. | BadRequest |
| `BomLine.MaterialAlreadyHasRecipe` | Nguyên liệu này đã là SellableItem của 1 BOM khác — không được dùng làm nguyên liệu. | Conflict |
| `BomLine.InvalidMaterialUom` | Đơn vị tính phải là đơn vị cơ bản của nguyên liệu hoặc một quy đổi đã đăng ký. | BadRequest |

---

## 8. Design Decisions

### 8.1 Why does Item have no Type field (SINGLE vs SET_MENU)?

Instead of an enum or string discriminator like `ItemType = "SINGLE" | "SET_MENU"`, the system uses the **existence of a `SetMenu` row** as the marker. This is a 1:1 specialization pattern. Rationale:

- The `SetMenu` table carries its own fields (`Description`, related `SetMenuDetail` rows) that don't belong on the `Item` table.
- Adding an enum column would require migrations when new composite types emerge.
- Querying `Item.SetMenu != null` is straightforward in EF: `IsSetMenu = x.SetMenu != null` (used in `ListItems` projection).
- The pattern treats "is a SET_MENU" as a **role** an Item can acquire or lose, rather than an immutable type. `DeleteSetMenu` removes the aspect without affecting the Item master.

### 8.2 Why does SetMenuDetail use a DetailType discriminator instead of separate tables?

A single `SetMenuDetail` table with `DetailType` discriminator (`COMPONENT` | `CHOICE_CATEGORY`) was chosen over separate `SetMenuComponent` + `SetMenuChoiceCategory` tables. Rationale:

- The two types share 90% of fields (id, SetMenuItemId, DisplayOrder, audit columns).
- The UI renders components and choice groups **interleaved** by unified `DisplayOrder` — a single ordered list is simpler with one table.
- The discriminator supports future detail types (e.g., `NOTE`, `SIDE_DISH`) without schema changes.
- Constraint enforcement (mutually exclusive field groups) is handled by the application validator, not schema.

### 8.3 Why Multi-Category instead of MainCategoryId + SubCategory junction?

The old F2 model had `Item.MainCategoryId` (single FK) + `ItemSubCategory` (junction for additional categories). RPOM replaces both with a single `ItemCategory` junction where every row has an `IsMain` discriminator. Rationale:

- One junction to rule them all — simpler schema, single query pattern.
- Always exactly 1 main category, 0..N sub-categories. This is enforced by application logic (validator: `Count(c => c.IsMain) == 1`), not schema.
- Changing the main category is just an UPDATE on the existing junction row's `IsMain` flag, not a DELETE + INSERT across two tables.
- Self-join patterns are simpler: "find items in this category" = `WHERE ic.CategoryId == X` regardless of IsMain.

### 8.4 Why denormalized Path + Level on Category instead of recursive CTEs?

The self-referencing `Category` tree uses a denormalized `Path` (semicolon-separated ancestor IDs) and `Level` cache. Rationale:

- Recursive CTEs work but are expensive for query patterns like "find all descendants" on every `ListItems` call with `categoryId` filter or `GetMenu` menu resolution.
- `LIKE 'parentPath%'` is an indexable string operation (when Path is indexed) and works for both Oracle and Postgres/SQL Server.
- The trailing ';' and `StartsWith` pattern avoids OR-ing the parent node separately.
- Maintenance cost is low: `Path` and `Level` are computed once on create and only recomputed when a category is reparented (`UpdateCategory`). `RecomputeDescendantsAsync` cascades changes to the entire subtree in a single loop.
- Cycle detection is also O(1) with Path: check if `newParent.Path.Contains($"{candidateId};")`.

### 8.5 Why is Modifier an M:N junction instead of a separate table?

Following the F2 pattern, a Modifier **IS an Item** (Glossary 3.9). The `Modifier` table is purely a junction between `ChoiceCategory` and `Item` with per-option pricing and constraints. Rationale:

- Modifier options are real Items in the catalog (e.g., "Extra cheese", "Bubble", "Fried egg"). They have their own price, stock, and recipe data.
- Item data does not repeat — the junction just adds `ExtraPrice`, `MinPerModifier`, `MaxPerModifier` to the existing Item definition.
- The Cashier GetMenu can return modifier options as Item references (with name, price, constraints) without joining a separate table.
- Items can be used as modifiers in multiple ChoiceCategories, and the same Item can be both a sellable product and a modifier option.

### 8.6 Why is BasePrice/DisplayPrice computed server-side instead of client-side?

`MenuPricing.ComputePrices` normalizes the raw `PriceEntry.Price` into two values based on the `IsVatIncluded` flag on the price variant:

- If `IsVatIncluded = true` (price already includes VAT, common for retail): `BasePrice = Price / (1 + VAT%)`, `DisplayPrice = Price`
- If `IsVatIncluded = false` (price excludes VAT, common for wholesale): `BasePrice = Price`, `DisplayPrice = Price * (1 + VAT%)`

The FE always receives both values. The FE uses `BasePrice` when adding items to cart (since all cart/order/pricing computations are pre-VAT internally) and shows `DisplayPrice` to the customer. This centralized approach ensures rounding consistency (using `IRoundingConfig` and `RoundingKeys.PriceDetail`/`RoundingKeys.MenuDisplay`) rather than relying on each client to implement the same rounding logic.

### 8.7 Why does GetMenu filter out unpriced items silently?

Per the pricing spec, an item with no price in the active price table is silently hidden from the Cashier menu. Rationale:

- This prevents selling items that haven't been priced yet (which would cause downstream failures in Cart/Order recompute).
- The behavior matches F2's POS logic.
- Owner is expected to set up pricing via `WinPricing` before the menu goes live.
- If no active price table exists at all for the area, GetMenu returns a hard error (`PriceTableErrors.NoActivePriceTable`).

### 8.8 Why is area-menu visibility done via Category-level assignment instead of Item-level?

The `AreaMenuCategory` junction associates Categories (not Items) with Areas. Rationale:

- Managing 50+ items individually per area is impractical. Assigning a category like "Do uong" to an area automatically includes "Bia" (child), "Nuoc ngot" (child), etc.
- Items in multiple categories are visible if ANY of their categories is assigned to the area (GetMenu expands ancestor IDs and checks intersection).
- The pattern matches F2's `MENUPATH` approach but replaces the denormalized varchar field with a normalized junction table.

---

## 9. FE Integration

### 9.1 NextERP Windows

All FE components reside in `NextERP/components/windows/` and use Syncfusion EJ2 React controls.

| Window | Component | BE API Consumer | Key UI Elements |
|---|---|---|---|
| WinItem | `WinItem.tsx` | `itemsApi`, `categoriesApi`, `uomsApi` | TreeView (categories), Grid (items), DetailPanel (info/image/categories/sub-categories tabs) |
| WinCategory | (embedded in WinItem's TreeView) | `categoriesApi` | TreeView with inline CRUD (add/edit/delete nodes) |
| WinUom | `WinUom.tsx` | `uomsApi` | Grid with inline edit, DetailPanel sidebar |
| WinChoice | `WinChoice.tsx` | `choiceCategoriesApi` | Grid with inline edit, ItemPickerDialog for modifier assignment |
| WinSetMenu | `WinSetMenu.tsx` | `itemsApi`, `choiceCategoriesApi`, `setMenuApi` | Dual grid layout: item grid (filter by SET_MENU/non-SET_MENU) + detail grid |
| WinAreaMenuCategory | `WinAreaMenuCategory.tsx` | `areaMenuCategoriesApi`, `categoriesApi` | Dual grid: Area list + category checkbox tree |
| WinRecipe | `WinRecipe.tsx` | `itemsApi` (via `ListRecipeItems`, `SetItemRecipe`), `bomLinesApi` | Dual-panel: left grid (items split by HasRecipe flag) + right panel (BOM line editor). Items are pre-filtered to only show eligible candidates |
| ItemPickerDialog | `components/menu/ItemPickerDialog.tsx` | `itemsApi` (filtered to HANG_BAN) | Searchable item picker modal |

### 9.2 FE API Layer

Each menu entity has a corresponding API client in `NextERP/lib/api/`:

- `menu.ts` — `uomsApi`, `categoriesApi`, `itemsApi`
- `choice.ts` — `choiceCategoriesApi`
- `setMenu.ts` — `setMenuApi`

These use a shared `http` service (axios wrapper) from `lib/http/client.ts`.

### 9.3 FE Type Definitions

TypeScript interfaces in `NextERP/types/api/` mirror the backend response shapes:

- `menu.ts` — `Uom`, `Category`, `ItemListRow`, `ItemDetail`, `ItemCategoryAssignment`, `Page<T>`
- `choice.ts` — `ChoiceCategoryListRow`, `ChoiceCategoryDetail`, `ChoiceCategoryModifier`, `ChoiceCategoryUpsert`
- `setMenu.ts` — `SetMenuConfig`, `SetMenuDetailRow`, `SetMenuUpsert`, `SetMenuUpsertResult`

### 9.4 Category Tree Building

The FE `WinAreaMenuCategory` has a notable helper function `normalizeForSave` (`WinAreaMenuCategory.tsx:52-58`): when saving checked categories, it drops child IDs if an ancestor is already checked, because the BE GET /api/areas/{id}/menu-categories endpoint returns only the junction rows (direct assignments), and the GetMenu handler expands subtrees via `Path.StartsWith`.

The function `buildCategoryDfs` creates a DFS-ordered category list from the flat API response, grouping by `parentId` and sorting by `DisplayOrder` within each level.

### 9.5 Item Picker for Modifiers & Components

`ItemPickerDialog` (`components/menu/ItemPickerDialog.tsx`) is a shared component used by both `WinChoice` (selecting modifier items) and `WinSetMenu` (selecting component items). It filters items to the "Hang ban" (sellable) root subtree and provides search + pagination.

### 9.6 Cashier Menu Rendering

The Cashier FE (`Operations-Management-System-FE/`) consumes the `GET /api/cashier/menu?tableId={id}` endpoint. The response includes:

- **Categories** — fully expanded tree (direct assignments + descendants + ancestor rollup) with `itemCount` badges
- **Items** — priced, with `isAvailable` and `isLocked` flags for visual state
- **SetMenuSpec** — for composite items, the FE renders component dishes (fixed=always included, non-fixed=customer can skip) and choice groups (modifier selection with real-time validation of MinChoice/MaxChoice/per-modifier constraints)

### 9.7 Version Bump & Polling

All write operations in Menu & Catalog bump `VersionScopes.Menu`. The Cashier and Order FE poll `GET /api/sync/versions?scopes=MENU` to detect changes and refresh the menu.

---

## 10. Cross-References

| Document | Relation |
|---|---|
| `docs/02-domain/Glossary.md` | Glossary definitions for Item, SetMenu, Modifier, ChoiceCategory (3.9-3.14) |
| `docs/02-domain/Logical_ERD.md` | ERD v0.18 changes for Area C (Item, Category, ChoiceCategory, Modifier, SetMenu tables) |
| `docs/04-specs/Pricing.md` | Pricing 3-layer model: PriceTable → PriceVariant → PriceEntry; GetMenu price resolution |
| `docs/04-specs/Versioning_Strategy.md` | Version scope MENU bump rules for all item/category/choice mutations |
| `docs/04-specs/Business_Rules.md` | BR-C001–C018 cross-cutting rules, discount rules set by flag |
| `docs/01-requirements/Features_and_Screens.md` | FE-09 (Categories), FE-10 (UoM), FE-11 (Items), FE-12 (ChoiceCategories), FE-13 (SetMenu), FE-07b (Menu by Area), FE-81–FE-83 (Inventory extensions) |
| `docs/05-architecture/System_Overview.md` | System topology, subsystem interactions |
| `Rpom-backend/CLAUDE.md` | Pattern rules (section 21 — source-of-truth docs), architecture |
| `NextERP/AGENTS.md` | NextJS project conventions |
| `src/Rpom.Domain/Menu/` | All menu domain entities |
| `src/Rpom.Application/Items/` | Item CRUD handlers |
| `src/Rpom.Application/Items/SetItemRecipe/` | Recipe flag toggle command |
| `src/Rpom.Application/Items/ListRecipeItems/` | Recipe window list query |
| `src/Rpom.Application/Items/ItemRecipeRules.cs` | Shared recipe flag guards |
| `src/Rpom.Application/Lookups/GetBomMaterials/` | BOM material picker (raw-material root filter) |
| `src/Rpom.Application/Items/CreateBomLine/` | BOM line creation (raw-material enforcement) |
| `src/Rpom.Application/Categories/` | Category CRUD + tree helpers |
| `src/Rpom.Application/ChoiceCategories/` | ChoiceCategory CRUD + SetModifiers |
| `src/Rpom.Application/SetMenus/` | SetMenu upsert/get/delete |
| `src/Rpom.Application/Uoms/` | Uom CRUD |
| `src/Rpom.Application/Cashier/GetMenu/` | Cashier menu query + pricing |
| `src/Rpom.Application/Access/Permissions.cs` | Permission constants: `master_data:view`, `master_data:manage`, `item:toggle_availability` |
| `NextERP/components/windows/WinItem.tsx` | Item management UI |
| `NextERP/components/windows/WinChoice.tsx` | Choice category management UI |
| `NextERP/components/windows/WinSetMenu.tsx` | Set menu configuration UI |
| `NextERP/components/windows/WinUom.tsx` | Uom management UI |
| `NextERP/components/windows/WinAreaMenuCategory.tsx` | Area menu category assignment UI |
| `NextERP/components/windows/WinRecipe.tsx` | Recipe management window |
