# Choice Category + Set Menu Admin — Design Spec (C2 + C3)

> **Status:** ✅ Implemented — feature present in source code (verified 2026-07-03). Dated design record; source code is the current truth.

**Date:** 2026-06-07
**Status:** Approved (verbal) — implement directly, no separate plan.
**Scope:** Backend only. Admin CRUD enabling SET_MENU + modifier ordering, prerequisite
for cashier write APIs. Two cohesive sub-projects:
- **C2 — ChoiceCategory + Modifier** (reusable modifier groups).
- **C3 — SetMenu + SetMenuDetail** (compose a set menu on an existing Item).

Consumed by the already-shipped `GetMenu` read API (`LoadSetMenuSpecsAsync`).
Reference FE screens: `restaurant erp web application/windows-menu.jsx` → `WinChoice`,
`WinSetMenu`. F2 ref: `RESCHOICESET` pattern (modifier IS an Item).

---

## 0. Model reality (read first)

- **No `Item.type` column.** Glossary mentions `type ∈ {SINGLE, SET_MENU}` but the
  implementation marks a set menu by the **existence of a `SetMenu` row** (PK = ItemId,
  1:1). `GetMenu` already uses `IsSetMenu = SetMenu != null`. We keep existence-based;
  do NOT add a `type` column.
- `ChoiceCategory`: `Name` unique (EF index), MinChoice default 1, MaxChoice? (null =
  unlimited). Reusable, independent of any set menu.
- `Modifier`: composite PK `(ChoiceCategoryId, ItemId)` — "modifier IS an Item".
  FK Item = Restrict, FK ChoiceCategory = Cascade. ExtraPrice ≥ 0 (fixed only).
- `SetMenuDetail`: PK Id; FK `SetMenuItemId` → SetMenu (Cascade). Check constraint
  `detail_type IN ('COMPONENT','CHOICE_CATEGORY')`. COMPONENT → ComponentItemId +
  Quantity + IsFixed (ChoiceCategoryId null); CHOICE_CATEGORY → ChoiceCategoryId
  (others null). FK ComponentItem / ChoiceCategory = Restrict.

All mutations bump `VersionScopes.Menu` and write an `AuditLog` (mirror existing CRUD
+ `UpsertPriceEntries`). New error classes: `ChoiceCategoryErrors`, `SetMenuErrors`.

---

## 1. C2 — ChoiceCategory + Modifier

ChoiceCategory CRUD (like Counter/Uom) + a **replace-all modifiers** endpoint
(like `PriceVariant → UpsertPriceEntries`). Tag `"ChoiceCategories"`.

| Method | Route | Perm | Use case |
|---|---|---|---|
| GET | `api/choice-categories?search=&isActive=` | MasterDataView | ListChoiceCategories → `IReadOnlyList<Response>` (incl. ModifierCount) |
| GET | `api/choice-categories/{id:int}` | MasterDataView | GetChoiceCategory → Response (incl. Modifiers[]) |
| POST | `api/choice-categories` | MasterDataManage | CreateChoiceCategory → Response (201) |
| PUT | `api/choice-categories/{id:int}` | MasterDataManage | UpdateChoiceCategory → Response |
| DELETE | `api/choice-categories/{id:int}` | MasterDataManage | DeleteChoiceCategory → 204 |
| PUT | `api/choice-categories/{id:int}/modifiers` | MasterDataManage | SetModifiers (replace-all) → Response |

### Records
- `ModifierRef(int ItemId, string ItemCode, string ItemName, decimal ExtraPrice,
  int MinPerModifier, int MaxPerModifier, short DisplayOrder, bool IsActive)`.
- Create/Update Command fields: `Name, Note?, MinChoice, MaxChoice?, DisplayOrder, IsActive`.
- SetModifiers: `Command(int ChoiceCategoryId, IReadOnlyList<ModifierInput> Modifiers)`,
  `ModifierInput(int ItemId, decimal ExtraPrice, int MinPerModifier, int MaxPerModifier,
  short DisplayOrder, bool IsActive)`, `Response(int ChoiceCategoryId, int Inserted,
  int Updated, int Deleted, int Total)`.

### Rules
- Validator: Name notempty ≤100; Note ≤200; MinChoice ≥0; MaxChoice null or ≥ MinChoice;
  DisplayOrder ≥0. SetModifiers: ExtraPrice ≥0; MinPerModifier ≥0; MaxPerModifier ≥1;
  no duplicate ItemId.
- Name unique → `ChoiceCategoryErrors.NameDuplicate` (check + DbUpdateException guard).
- Create/Update missing id → `ChoiceCategoryErrors.NotFound`.
- **Delete blocked** if referenced by any `SetMenuDetail` (DetailType=CHOICE_CATEGORY,
  ChoiceCategoryId=id) → `ChoiceCategoryErrors.InUse`. Modifiers cascade away with the CC.
- SetModifiers: CC exists; all ItemIds exist → else `ChoiceCategoryErrors.ItemNotFound`;
  diff by composite key — add/update/remove; only audit+bump when changed.

---

## 2. C3 — SetMenu + SetMenuDetail

A set menu is attached to an existing Item; upsert SetMenu row + replace-all details.
Tag `"SetMenus"`.

| Method | Route | Perm | Use case |
|---|---|---|---|
| GET | `api/items/{itemId:int}/set-menu` | MasterDataView | GetSetMenu → Response |
| PUT | `api/items/{itemId:int}/set-menu` | MasterDataManage | UpsertSetMenu (create-or-update + replace details) → Response |
| DELETE | `api/items/{itemId:int}/set-menu` | MasterDataManage | DeleteSetMenu → 204 (item reverts to SINGLE) |

### Records
- `Command(int ItemId, string? Description, IReadOnlyList<DetailInput> Details)`,
  `DetailInput(string DetailType, int? ComponentItemId, decimal? Quantity, bool? IsFixed,
  int? ChoiceCategoryId, short DisplayOrder)`,
  `Response(int ItemId, int DetailCount)`.
- GetSetMenu `Response(int ItemId, string ItemCode, string ItemName, string? Description,
  IReadOnlyList<DetailRef> Details)`,
  `DetailRef(int Id, string DetailType, int? ComponentItemId, string? ComponentItemName,
  decimal? Quantity, bool? IsFixed, int? ChoiceCategoryId, string? ChoiceCategoryName,
  short DisplayOrder)`.

### Rules
- Validator: ItemId >0; each detail DetailType ∈ {COMPONENT, CHOICE_CATEGORY};
  COMPONENT → ComponentItemId & Quantity (>0) & IsFixed non-null, ChoiceCategoryId null;
  CHOICE_CATEGORY → ChoiceCategoryId non-null, component fields null.
- Upsert: Item exists → else `ItemErrors.NotFound`. ComponentItemIds exist and ≠ ItemId
  (else `SetMenuErrors.SelfComponent` / `SetMenuErrors.ComponentNotFound`);
  ChoiceCategoryIds exist & active → else `SetMenuErrors.ChoiceCategoryNotFound`.
  Create SetMenu row if absent (this makes the Item a SET_MENU); set Description;
  replace-all `SetMenuDetail` rows. Audit + bump MENU.
- GetSetMenu / DeleteSetMenu: SetMenu must exist → else `SetMenuErrors.NotASetMenu`.

---

## 3. Tests (Testcontainers, mirror existing integration tests)
- ChoiceCategory create/get/update/list; name duplicate → conflict.
- SetModifiers replace: insert/update/remove; unknown item → error; bump once when changed.
- Delete CC blocked when referenced by a set menu; allowed otherwise.
- UpsertSetMenu: makes item a set menu, components + choice categories persist; GetMenu
  surfaces the spec; self-component / unknown choice category rejected; replace removes
  old details. DeleteSetMenu reverts item to SINGLE (GetMenu isSetMenu=false).

## 4. Out of scope
- Item.type column (existence-based marker kept).
- Percentage extra prices (fixed only, per Glossary).
- Cashier write / ordering validation (separate sub-projects).
