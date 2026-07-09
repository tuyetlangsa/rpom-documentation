# Area Menu Category Admin + Menu Subtree Rollup — Design Spec

> **Status:** ✅ Implemented — feature present in source code (verified 2026-07-03). Dated design record; source code is the current truth.

**Date:** 2026-06-07
**Status:** Approved (verbal) — implement directly, no separate plan.
**Scope:** Backend only (Rpom-backend). Two cohesive changes in the Area↔Menu area:
1. **GetMenu subtree rollup** — make parent category surface all descendant items.
2. **AreaMenuCategory admin (C1)** — owner assigns which categories a counter-area sells.

Related: extends the LOCKED `2026-06-06-cashier-apis-design.md` (GetMenu read API) and
the cashier-pricing feature branch. F2 reference: `sp_API_ItemCategory_GetAll`
(`SQLQuery11.sql`) — path-based subtree match, cherry-picked (not the multi-level
hardcode / RESPOSCONFIG machinery).

---

## 1. Background — Category.Path semantics

`Category.Path` is a materialized path of ancestor ids **including self**, semicolon
**terminated**: root `"1;"`, child `"1;5;"`, grandchild `"1;5;12;"`
(`CategoryTreeHelpers.ComputePath`). The trailing `;` makes `StartsWith(parentPath)`
select the node + all descendants without prefix collisions (`"52;".StartsWith("5;")`
is false). This is equivalent to F2's two-condition `LIKE b.PATH OR LIKE b.PATH+';%'`,
collapsed into one `StartsWith` thanks to the trailing `;`.

`AreaMenuCategory` is a junction `(AreaId, CategoryId)` only — **no Path column**.
"Area menu path" = `Category.Path` of the assigned categories, reached via navigation.

---

## 2. Change 1 — GetMenu subtree rollup (Cách A)

### Problem
Current `GetMenu` attributes each item to its **direct** categories only
(`MenuItem.categoryIds` = direct `ItemCategory` links) and `Category.itemCount`
counts **direct** items only. So clicking a parent category shows an empty group;
items appear only under their leaf category. The cashier-apis spec already states
`itemCount` = "số item trong subtree" — the implementation deviates from it.

### Desired UI behavior
- Click **parent** category → show **all** items in its subtree (incl. descendants).
- Click a **child** nested under it → show **only** that child's items.

### Decision — Cách A: expand `categoryIds` to include visible ancestors
For each item, `categoryIds` becomes the union over its direct categories of the
ancestor-chain ids parsed from `Category.Path`, **intersected with the area's visible
category set**. FE grouping stays trivial: `item.categoryIds.contains(clickedId)`.

- Item directly in child `Bia[5]` (Path `"2;5;"`), area sees `{2,5,12}` →
  `categoryIds = [2,5]`. Click `Đồ uống[2]` → shown; click `Bia[5]` → shown.
- Item only in parent `Đồ uống[2]` → `categoryIds = [2]`. Click child `[5]` → not shown. ✓
- Intersect with visible set so `categoryIds` never references a category absent from
  the response (e.g. when the area assigns a child directly and the true parent is not visible).

`itemCount` per category = number of items whose **expanded** `categoryIds` contains
that category id → naturally the subtree count the spec intends.

### Contract impact (intentional spec amendment)
`MenuItem.categoryIds` meaning changes from "direct junction (main + sub)" to
"junction + visible ancestors". Documented here as a deliberate change to the LOCKED
cashier-apis spec. `itemCount` now matches its documented "subtree" definition.
No response-shape change — only value semantics. No FE field renames.

### Touched file
`src/Rpom.Application/Cashier/GetMenu/GetMenu.cs` — handler only (record shapes unchanged).

### Tests (`GetMenuPriceResolutionTests` or integration)
- Parent assigned, item in child → item.categoryIds contains both parent+child;
  parent.itemCount counts the child item.
- Child assigned directly (parent not visible) → categoryIds intersect = visible only.
- Item only in parent → not surfaced when filtering by child id.

---

## 3. Change 2 — AreaMenuCategory admin (C1)

Owner/Manager assigns which categories a counter-area sells. Replace-all PUT
(mirrors `UpsertPriceEntries` full-snapshot pattern). Empty set allowed (clears menu).
Stores exactly the category ids the admin ticks (parent and/or child) — subtree
expansion is a read-side concern (Change 1 + GetMenu visibility filter).

### Endpoints (tag "Areas")

| Method | Route | Permission |
|---|---|---|
| GET | `api/areas/{areaId:int}/menu-categories` | `MasterDataView` |
| PUT | `api/areas/{areaId:int}/menu-categories` | `MasterDataManage` |

### GET — `GetAreaMenuCategories`
- `Query(int AreaId) : IQuery<Response>`.
- Area must exist → else `AreaErrors.NotFound`.
- `Response(int AreaId, IReadOnlyList<CategoryRef> Categories)`,
  `CategoryRef(int CategoryId, string Code, string Name, string Path, short Level)` —
  only directly-assigned categories, ordered by `Category.DisplayOrder`.

### PUT — `SetAreaMenuCategories`
- `Command(int AreaId, IReadOnlyList<int> CategoryIds) : ICommand<Response>`.
- Validator: `CategoryIds.NotNull()` (empty allowed); each id `> 0`.
- Handler (deps: `IDbContext, ICurrentStaff, IDateTimeProvider, IVersionService`):
  1. Area exists → else `AreaErrors.NotFound`.
  2. Dedupe ids. If any → verify all exist and `IsActive` (count match) → else
     `CategoryErrors.NotFound`.
  3. Diff junction vs DB: add missing, remove absent (junction has no updatable field).
  4. If `inserted + deleted > 0`: write `AuditLog(EntityType=nameof(Area),
     EntityId=areaId, Action="SET_MENU_CATEGORIES", ActorStaffAccountId, ActorFullName,
     Timestamp, Summary="+{i} -{d}")` → `SaveChangesAsync` →
     `BumpAsync(VersionScopes.Menu, "AreaMenuCategory.Set(areaId=...)")`.
  5. `Response(int AreaId, int Inserted, int Deleted, int Total)`.

### Touched files
- `src/Rpom.Application/Areas/GetAreaMenuCategories/GetAreaMenuCategories.cs`
- `src/Rpom.Application/Areas/SetAreaMenuCategories/SetAreaMenuCategories.cs`
- `src/Rpom.Api/Endpoints/Erp/Areas/GetAreaMenuCategoriesEndpoint.cs`
- `src/Rpom.Api/Endpoints/Erp/Areas/SetAreaMenuCategoriesEndpoint.cs`
  (with `.WithSummary/.WithDescription/.Produces<ApiResult<…>>` per house style)
- Reuse existing `AreaErrors`, `CategoryErrors`.

### Tests (Testcontainers, mirror `CashierReadApiIntegrationTests`)
- Set categories → GET returns them; GetMenu surfaces the subtree.
- Replace removes old ids; empty `[]` clears (valid) → menu empty.
- Non-existent / inactive category id → `CategoryErrors.NotFound`.
- Non-existent area → `AreaErrors.NotFound`.
- MENU version bumped once when changed; not bumped when payload equals current.

---

## 4. Out of scope
- Server-side "menu group level" flattening (F2 `@ItemGroupLevel` / `I_LEVELGROUP`) —
  RPOM keeps the full tree; FE renders. Not needed given Change 1.
- FE rendering work.
- Cashier write APIs (separate sub-projects).
