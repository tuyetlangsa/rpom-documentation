# NextERP — Module & Page Catalog (Backend Seed + FE Mapping)

> **Status:** 📋 Reference catalog — descriptive inventory, kept as reference (2026-07-03).

**Date:** 2026-06-21  
**Status:** Approved for backend seed  
**Audience:** Backend dev (`Rpom-backend`) + NextERP FE dev  
**Related:** `2026-06-20-module-page-ui-authorization-design.md`

---

## 1. Purpose

This document is the **single source of truth** for NextERP navigation authorization:

- What to seed in `Module` / `Page` tables (backend).
- What `pageCode` each NextERP desktop window maps to (frontend).
- How to migrate from the old coarse catalog (`nexterp.dashboard`, `nexterp.areas_tables`, …).

**Scope:** NextERP admin web only. Operations modules (`cashier`, `order`, `kitchen`) are unchanged — see `2026-06-21-operations-fe-authorization-integration-guide.md`.

---

## 2. Mental model (recap)

| Layer | Question | Source | Enforced by |
|---|---|---|---|
| **Page access** | User can **open** this screen? | `GET /api/access/my-menu` | FE only (Start Menu / desktop icon guard) |
| **Permission** | User can **do** this action? | `permissions[]` from `GET /api/auth/me` | Server on every API + FE hide buttons |

NextERP uses **one module** (`nexterp`) with many **pages** — one page per launchable window.

---

## 3. Module (seed exactly 1 row for NextERP)

| Code | Name (admin UI) | DisplayOrder |
|---|---|---|
| `nexterp` | NextERP — Quản trị | 10 |

Full system module list (unchanged):

| Code | Name | DisplayOrder |
|---|---|---|
| `nexterp` | NextERP — Quản trị | 10 |
| `cashier` | Cashier | 20 |
| `order` | Order | 30 |
| `kitchen` | Kitchen | 40 |

---

## 4. Page catalog — implemented UI (seed now)

**Rule:** 1 page = 1 window in `DesktopShell.WIN_REGISTRY` / Start Menu entry with `win !== null`.

Source: `NextERP/data/subsystems.ts` (as of 2026-06-21).

### 4.1 Mặt bằng (`group: layout`)

| DisplayOrder | `pageCode` | Name (VI) | Subsystem `id` | Window component |
|---:|---|---|---|---|
| 10 | `nexterp.counters` | Quầy | `counter` | `WinCounter` |
| 11 | `nexterp.areas` | Khu vực | `area` | `WinArea` |
| 12 | `nexterp.area_menu_category` | Menu theo khu | `area-menu-category` | `WinAreaMenuCategory` |
| 13 | `nexterp.tables` | Bàn / Phòng / Máy | `table` | `WinTable` |

### 4.2 Thực đơn (`group: menu`)

| DisplayOrder | `pageCode` | Name (VI) | Subsystem `id` | Window component |
|---:|---|---|---|---|
| 20 | `nexterp.items` | Hàng hóa / Dịch vụ | `items` | `WinItem` |
| 21 | `nexterp.uom` | Đơn vị tính | `uom` | `WinUom` |
| 22 | `nexterp.uom_conversion` | Quy đổi ĐVT | `uom-conversion` | `WinUomConversion` |
| 23 | `nexterp.choice_categories` | Loại lựa chọn | `choice` | `WinChoice` |
| 24 | `nexterp.set_menu` | Set Menu | `setmenu` | `WinSetMenu` |
| 25 | `nexterp.kitchen_stations` | Bếp con | `kitchen-station` | `WinKitchenStation` |

> **Note:** Categories are managed inside `WinItem` — no separate `nexterp.categories` page.

### 4.3 Kho (`group: inventory`)

| DisplayOrder | `pageCode` | Name (VI) | Subsystem `id` | Window component |
|---:|---|---|---|---|
| 30 | `nexterp.stock` | Tồn kho | `stock` | `WinStock` |
| 31 | `nexterp.stock_movement` | Nhập/Xuất kho | `stock-movement` | `WinStockMovement` |

### 4.4 Giá & Khuyến mãi (`group: pricing`)

| DisplayOrder | `pageCode` | Name (VI) | Subsystem `id` | Window component |
|---:|---|---|---|---|
| 40 | `nexterp.pricing` | Bảng giá bán | `pricing` | `WinPricing` |
| 41 | `nexterp.discount_policies` | Chính sách giảm giá | `discount` | `WinDiscountPolicy` |

### 4.5 Hệ thống (`group: system`)

| DisplayOrder | `pageCode` | Name (VI) | Subsystem `id` | Window component |
|---:|---|---|---|---|
| 50 | `nexterp.staff_accounts` | Quản lý tài khoản & phân quyền | `users` | `WinStaffAccount` |
| 51 | `nexterp.shifts` | Danh sách ca | `shifts` | `WinShift` |
| 52 | `nexterp.cancellation_reasons` | Lý do huỷ/trả | `cancellation-reason` | `WinCancellationReason` |

> **Note:** `WinStaffAccount` covers both staff CRUD and permission/page-access assignment tabs — no separate `nexterp.roles_permissions` page.

**Total implemented pages: 17**

---

## 5. Page catalog — future UI (optional seed, phase 2)

Subsystem entries exist in `subsystems.ts` but `win: null` (not yet implemented).

| DisplayOrder | `pageCode` | Name (VI) | Subsystem `id` | Status |
|---:|---|---|---|---|
| 14 | `nexterp.floor_plan` | Sơ đồ bàn (editor) | `floorplan` | Planned |
| 42 | `nexterp.service_charge` | Phí phục vụ | `service-charge` | Planned |
| 53 | `nexterp.schedule` | Lịch làm việc tháng | `schedule` | Planned |
| 54 | `nexterp.config` | Cấu hình nhà hàng | `config` | Planned |
| 60 | `nexterp.reports` | Báo cáo & Phân tích | `reports` | Planned |
| 61 | `nexterp.ai` | AI Conversational | `ai` | Planned |

Seed these only when the window is built, or seed early if you want to pre-assign grants in admin.

---

## 6. Old catalog → new catalog (migration map)

The previous seed used coarse pages that don't match NextERP windows. Replace as follows:

| Old `pageCode` (remove / deprecate) | Reason | New grant(s) |
|---|---|---|
| `nexterp.dashboard` | No dashboard screen | *(none — drop grant)* |
| `nexterp.categories` | Categories inside WinItem | `nexterp.items` |
| `nexterp.menu` | Too vague | `nexterp.items`, `nexterp.choice_categories`, `nexterp.set_menu` |
| `nexterp.areas_tables` | Lumps 3 screens | `nexterp.counters`, `nexterp.areas`, `nexterp.tables` |
| `nexterp.counters` | *(old name existed)* | Keep — same code |
| `nexterp.price_tables` | Renamed | `nexterp.pricing` |
| `nexterp.inventory` | Lumps 2 screens | `nexterp.stock`, `nexterp.stock_movement` |
| `nexterp.kitchen_stations` | *(old name existed)* | Keep — same code |
| `nexterp.roles_permissions` | Same WinStaffAccount window | `nexterp.staff_accounts` |
| `nexterp.config` | No UI yet | Phase 2 or keep as future |
| `nexterp.reports` | No UI yet | Phase 2 or keep as future |

### 6.1 SQL migration script (run once on existing DB)

```sql
-- Map old StaffAccountPageAccess rows to new pages.
-- Assumes Page.Id resolved by Code; adjust if your schema differs.

-- nexterp.areas_tables → counters + areas + tables
INSERT INTO StaffAccountPageAccess (StaffAccountId, PageId, CreatedAt)
SELECT DISTINCT sa.StaffAccountId, p_new.Id, SYSUTCDATETIME()
FROM StaffAccountPageAccess sa
JOIN [Page] p_old ON p_old.Id = sa.PageId AND p_old.Code = 'nexterp.areas_tables'
CROSS JOIN [Page] p_new
WHERE p_new.Code IN ('nexterp.counters', 'nexterp.areas', 'nexterp.tables')
  AND NOT EXISTS (
    SELECT 1 FROM StaffAccountPageAccess x
    WHERE x.StaffAccountId = sa.StaffAccountId AND x.PageId = p_new.Id
  );

-- nexterp.menu → items + choice_categories + set_menu
INSERT INTO StaffAccountPageAccess (StaffAccountId, PageId, CreatedAt)
SELECT DISTINCT sa.StaffAccountId, p_new.Id, SYSUTCDATETIME()
FROM StaffAccountPageAccess sa
JOIN [Page] p_old ON p_old.Id = sa.PageId AND p_old.Code = 'nexterp.menu'
CROSS JOIN [Page] p_new
WHERE p_new.Code IN ('nexterp.items', 'nexterp.choice_categories', 'nexterp.set_menu')
  AND NOT EXISTS (
    SELECT 1 FROM StaffAccountPageAccess x
    WHERE x.StaffAccountId = sa.StaffAccountId AND x.PageId = p_new.Id
  );

-- nexterp.categories → items
INSERT INTO StaffAccountPageAccess (StaffAccountId, PageId, CreatedAt)
SELECT DISTINCT sa.StaffAccountId, p_new.Id, SYSUTCDATETIME()
FROM StaffAccountPageAccess sa
JOIN [Page] p_old ON p_old.Id = sa.PageId AND p_old.Code = 'nexterp.categories'
JOIN [Page] p_new ON p_new.Code = 'nexterp.items'
WHERE NOT EXISTS (
  SELECT 1 FROM StaffAccountPageAccess x
  WHERE x.StaffAccountId = sa.StaffAccountId AND x.PageId = p_new.Id
);

-- nexterp.price_tables → pricing
INSERT INTO StaffAccountPageAccess (StaffAccountId, PageId, CreatedAt)
SELECT DISTINCT sa.StaffAccountId, p_new.Id, SYSUTCDATETIME()
FROM StaffAccountPageAccess sa
JOIN [Page] p_old ON p_old.Id = sa.PageId AND p_old.Code = 'nexterp.price_tables'
JOIN [Page] p_new ON p_new.Code = 'nexterp.pricing'
WHERE NOT EXISTS (
  SELECT 1 FROM StaffAccountPageAccess x
  WHERE x.StaffAccountId = sa.StaffAccountId AND x.PageId = p_new.Id
);

-- nexterp.inventory → stock + stock_movement
INSERT INTO StaffAccountPageAccess (StaffAccountId, PageId, CreatedAt)
SELECT DISTINCT sa.StaffAccountId, p_new.Id, SYSUTCDATETIME()
FROM StaffAccountPageAccess sa
JOIN [Page] p_old ON p_old.Id = sa.PageId AND p_old.Code = 'nexterp.inventory'
CROSS JOIN [Page] p_new
WHERE p_new.Code IN ('nexterp.stock', 'nexterp.stock_movement')
  AND NOT EXISTS (
    SELECT 1 FROM StaffAccountPageAccess x
    WHERE x.StaffAccountId = sa.StaffAccountId AND x.PageId = p_new.Id
  );

-- nexterp.roles_permissions → staff_accounts
INSERT INTO StaffAccountPageAccess (StaffAccountId, PageId, CreatedAt)
SELECT DISTINCT sa.StaffAccountId, p_new.Id, SYSUTCDATETIME()
FROM StaffAccountPageAccess sa
JOIN [Page] p_old ON p_old.Id = sa.PageId AND p_old.Code = 'nexterp.roles_permissions'
JOIN [Page] p_new ON p_new.Code = 'nexterp.staff_accounts'
WHERE NOT EXISTS (
  SELECT 1 FROM StaffAccountPageAccess x
  WHERE x.StaffAccountId = sa.StaffAccountId AND x.PageId = p_new.Id
);

-- Remove grants on deprecated page codes (after verifying new rows exist)
DELETE sa FROM StaffAccountPageAccess sa
JOIN [Page] p ON p.Id = sa.PageId
WHERE p.Code IN (
  'nexterp.dashboard',
  'nexterp.categories',
  'nexterp.menu',
  'nexterp.areas_tables',
  'nexterp.price_tables',
  'nexterp.inventory',
  'nexterp.roles_permissions'
);

-- Optional: delete orphaned Page rows (only after migration verified)
-- DELETE FROM [Page] WHERE Code IN (...same list...);
```

`AccessSeeder` is idempotent — it **adds** new pages but does **not** remove old ones. Run migration SQL or manual cleanup after deploying new seed.

---

## 7. Backend — `Pages.cs` (full NextERP section)

Replace the NextERP block in `src/Rpom.Application/Access/Pages.cs`:

```csharp
// ============ NextERP (admin web) ============

// Mặt bằng
public const string NextErpCounters = "nexterp.counters";
public const string NextErpAreas = "nexterp.areas";
public const string NextErpAreaMenuCategory = "nexterp.area_menu_category";
public const string NextErpTables = "nexterp.tables";
public const string NextErpFloorPlan = "nexterp.floor_plan";               // future

// Thực đơn
public const string NextErpItems = "nexterp.items";
public const string NextErpUom = "nexterp.uom";
public const string NextErpUomConversion = "nexterp.uom_conversion";
public const string NextErpChoiceCategories = "nexterp.choice_categories";
public const string NextErpSetMenu = "nexterp.set_menu";
public const string NextErpKitchenStations = "nexterp.kitchen_stations";

// Kho
public const string NextErpStock = "nexterp.stock";
public const string NextErpStockMovement = "nexterp.stock_movement";

// Giá & KM
public const string NextErpPricing = "nexterp.pricing";
public const string NextErpDiscountPolicies = "nexterp.discount_policies";
public const string NextErpServiceCharge = "nexterp.service_charge";     // future

// Hệ thống
public const string NextErpStaffAccounts = "nexterp.staff_accounts";
public const string NextErpShifts = "nexterp.shifts";
public const string NextErpCancellationReasons = "nexterp.cancellation_reasons";
public const string NextErpSchedule = "nexterp.schedule";                  // future
public const string NextErpConfig = "nexterp.config";                      // future

// Báo cáo (future)
public const string NextErpReports = "nexterp.reports";
public const string NextErpAi = "nexterp.ai";

// --- DEPRECATED (remove after DB migration) ---
[Obsolete("Use NextErpCounters, NextErpAreas, NextErpTables instead")]
public const string NextErpAreasTables = "nexterp.areas_tables";
[Obsolete("Use NextErpItems")]
public const string NextErpCategories = "nexterp.categories";
[Obsolete("Use NextErpItems, NextErpChoiceCategories, NextErpSetMenu")]
public const string NextErpMenu = "nexterp.menu";
[Obsolete("Removed — no dashboard screen")]
public const string NextErpDashboard = "nexterp.dashboard";
[Obsolete("Use NextErpPricing")]
public const string NextErpPriceTables = "nexterp.price_tables";
[Obsolete("Use NextErpStock, NextErpStockMovement")]
public const string NextErpInventory = "nexterp.inventory";
[Obsolete("Use NextErpStaffAccounts")]
public const string NextErpRolesPermissions = "nexterp.roles_permissions";
```

---

## 8. Backend — `AccessSeeder.SeedPagesAsync` (NextERP rows)

Replace the NextERP section in the seed catalog array:

```csharp
// ----- NextERP: Mặt bằng -----
(Pages.NextErpCounters, "Quầy", Modules.NextErp),
(Pages.NextErpAreas, "Khu vực", Modules.NextErp),
(Pages.NextErpAreaMenuCategory, "Menu theo khu", Modules.NextErp),
(Pages.NextErpTables, "Bàn / Phòng / Máy", Modules.NextErp),
// (Pages.NextErpFloorPlan, "Sơ đồ bàn", Modules.NextErp),

// ----- NextERP: Thực đơn -----
(Pages.NextErpItems, "Hàng hóa / Dịch vụ", Modules.NextErp),
(Pages.NextErpUom, "Đơn vị tính", Modules.NextErp),
(Pages.NextErpUomConversion, "Quy đổi ĐVT", Modules.NextErp),
(Pages.NextErpChoiceCategories, "Loại lựa chọn", Modules.NextErp),
(Pages.NextErpSetMenu, "Set Menu", Modules.NextErp),
(Pages.NextErpKitchenStations, "Bếp con", Modules.NextErp),

// ----- NextERP: Kho -----
(Pages.NextErpStock, "Tồn kho", Modules.NextErp),
(Pages.NextErpStockMovement, "Nhập/Xuất kho", Modules.NextErp),

// ----- NextERP: Giá & KM -----
(Pages.NextErpPricing, "Bảng giá bán", Modules.NextErp),
(Pages.NextErpDiscountPolicies, "Chính sách giảm giá", Modules.NextErp),
// (Pages.NextErpServiceCharge, "Phí phục vụ", Modules.NextErp),

// ----- NextERP: Hệ thống -----
(Pages.NextErpStaffAccounts, "Quản lý tài khoản & phân quyền", Modules.NextErp),
(Pages.NextErpShifts, "Danh sách ca", Modules.NextErp),
(Pages.NextErpCancellationReasons, "Lý do huỷ/trả", Modules.NextErp),
// (Pages.NextErpSchedule, "Lịch làm việc", Modules.NextErp),
// (Pages.NextErpConfig, "Cấu hình nhà hàng", Modules.NextErp),

// ----- NextERP: Báo cáo (future) -----
// (Pages.NextErpReports, "Báo cáo & Phân tích", Modules.NextErp),
// (Pages.NextErpAi, "AI Conversational", Modules.NextErp),
```

Remove deprecated rows from the seed array (do not re-seed old codes on fresh installs):

```csharp
// DELETE these lines from SeedPagesAsync:
// (Pages.NextErpDashboard, ...),
// (Pages.NextErpItems, "Items", ...) — keep new VI name,
// (Pages.NextErpCategories, ...),
// (Pages.NextErpMenu, ...),
// (Pages.NextErpPriceTables, ...),
// (Pages.NextErpDiscountPolicies, ...) — keep with new order,
// (Pages.NextErpAreasTables, ...),
// (Pages.NextErpInventory, ...),
// (Pages.NextErpRolesPermissions, ...),
// (Pages.NextErpConfig, ...),  — uncomment when UI exists
// (Pages.NextErpReports, ...),  — uncomment when UI exists
```

After deploy, restart API so `SyncOwnerPageAccessAsync` grants new pages to bootstrap Owner.

---

## 9. Backend — `RolePageDefaults.cs` (Manager template)

```csharp
[Roles.Manager] = new[]
{
    // NextERP — all implemented pages (17)
    Pages.NextErpCounters,
    Pages.NextErpAreas,
    Pages.NextErpAreaMenuCategory,
    Pages.NextErpTables,
    Pages.NextErpItems,
    Pages.NextErpUom,
    Pages.NextErpUomConversion,
    Pages.NextErpChoiceCategories,
    Pages.NextErpSetMenu,
    Pages.NextErpKitchenStations,
    Pages.NextErpStock,
    Pages.NextErpStockMovement,
    Pages.NextErpPricing,
    Pages.NextErpDiscountPolicies,
    Pages.NextErpStaffAccounts,
    Pages.NextErpShifts,
    Pages.NextErpCancellationReasons,

    // Operations (unchanged)
    Pages.CashierFloorPlan,
    Pages.CashierTickets,
    Pages.CashierPayment,
    Pages.CashierCashDrawer,
},
```

| Role | NextERP pages |
|---|---|
| `OWNER` | ALL (seeded by AccessSeeder) |
| `MANAGER` | All 17 implemented pages (above) |
| `CASHIER` | None |
| `ORDER_STAFF` | None |
| `KITCHEN_STAFF` | None |
| `ADMIN_VENDOR` | None (custom per deployment) |

---

## 10. Frontend — subsystem → pageCode map

Create `NextERP/constants/pageAccess.ts`:

```typescript
/**
 * Maps each desktop subsystem id → backend Page.Code.
 * Used by Start Menu / desktop icon guard after GET /api/access/my-menu.
 */
export const SUBSYSTEM_PAGE_CODE: Record<string, string> = {
  // layout
  counter: "nexterp.counters",
  area: "nexterp.areas",
  "area-menu-category": "nexterp.area_menu_category",
  table: "nexterp.tables",
  floorplan: "nexterp.floor_plan",

  // menu
  items: "nexterp.items",
  uom: "nexterp.uom",
  "uom-conversion": "nexterp.uom_conversion",
  choice: "nexterp.choice_categories",
  setmenu: "nexterp.set_menu",
  "kitchen-station": "nexterp.kitchen_stations",

  // inventory
  stock: "nexterp.stock",
  "stock-movement": "nexterp.stock_movement",

  // pricing
  pricing: "nexterp.pricing",
  discount: "nexterp.discount_policies",
  "service-charge": "nexterp.service_charge",

  // system
  users: "nexterp.staff_accounts",
  shifts: "nexterp.shifts",
  "cancellation-reason": "nexterp.cancellation_reasons",
  schedule: "nexterp.schedule",
  config: "nexterp.config",

  // reports
  reports: "nexterp.reports",
  ai: "nexterp.ai",
};

/** Subsystems with no window yet — hide launch even if page granted (optional UX). */
export const UNIMPLEMENTED_SUBSYSTEM_IDS = new Set([
  "floorplan",
  "service-charge",
  "schedule",
  "config",
  "reports",
  "ai",
]);

export function pageCodeForSubsystem(subsystemId: string): string | undefined {
  return SUBSYSTEM_PAGE_CODE[subsystemId];
}

export function canLaunchSubsystem(
  subsystemId: string,
  accessiblePages: Set<string>,
): boolean {
  const code = pageCodeForSubsystem(subsystemId);
  if (!code) return false;
  if (UNIMPLEMENTED_SUBSYSTEM_IDS.has(subsystemId)) return false;
  return accessiblePages.has(code);
}
```

### 10.1 FE integration checklist (NextERP)

- [ ] After login: call `GET /api/access/my-menu` + store `accessiblePages: Set<string>`.
- [ ] `StartMenu`: filter `subsystems` with `canLaunchSubsystem(id, accessiblePages)`.
- [ ] Desktop icons: same filter for `showOnDesktop: true` entries.
- [ ] On `ACCESS` version bump: refetch `my-menu` + `GET /api/auth/me`.
- [ ] Subsystems without mapping: treat as denied (fail closed).
- [ ] Action buttons inside windows: still use `permissions[]` (`master_data:view`, `master_data:manage`, `staff_account:manage`, …).

---

## 11. Permissions vs pages (reference)

Page access gates **navigation**. These permissions gate **API actions** inside each window (already seeded):

| Window | Typical view permission | Typical manage permission |
|---|---|---|
| Master data windows (items, areas, …) | `master_data:view` | `master_data:manage` |
| Staff accounts | — | `staff_account:manage`, `permission:assign`, `page_access:assign` |
| Config (future) | `config:view` | `config:manage` |
| Reports (future) | `report:revenue`, … | `report:export_excel` |

A user may have page access to open `WinItem` but only `master_data:view` — they see the screen read-only. A user with `master_data:manage` but **no** `nexterp.items` page grant should not open the window (FE guard), and APIs still enforce permissions server-side.

---

## 12. Admin UI preview (WinStaffAccount → tab Menu)

After seed, the checkbox tree under module **NextERP — Quản trị** should look like:

```
☐ NextERP — Quản trị
    ☐ Quầy
    ☐ Khu vực
    ☐ Menu theo khu
    ☐ Bàn / Phòng / Máy
    ☐ Hàng hóa / Dịch vụ
    ☐ Đơn vị tính
    ☐ Quy đổi ĐVT
    ☐ Loại lựa chọn
    ☐ Set Menu
    ☐ Bếp con
    ☐ Tồn kho
    ☐ Nhập/Xuất kho
    ☐ Bảng giá bán
    ☐ Chính sách giảm giá
    ☐ Quản lý tài khoản & phân quyền
    ☐ Danh sách ca
    ☐ Lý do huỷ/trả
```

Ordered by `DisplayOrder` ascending within the module.

---

## 13. Verification checklist

### Backend
- [ ] Fresh DB: 17 NextERP pages seeded under module `nexterp`.
- [ ] Bootstrap Owner has all 17 grants (+ Operations pages).
- [ ] `GET /api/access/staff-accounts/{id}/page-access` returns new tree with Vietnamese names.
- [ ] `PUT .../page-access` with unknown code → `Access.UnknownPageCode`.
- [ ] Grant change bumps `ACCESS` sync version.

### NextERP FE (when wired)
- [ ] Manager account: all desktop icons / Start Menu entries visible.
- [ ] Account granted only `nexterp.stock` + `nexterp.stock_movement`: only Kho group items launchable.
- [ ] Account with zero NextERP pages: desktop empty, message "Chưa được cấp quyền".
- [ ] Revoke page in admin → after ACCESS poll, icon disappears without re-login.

---

## 14. Changelog

| Date | Change |
|---|---|
| 2026-06-21 | Initial catalog aligned to `NextERP/data/subsystems.ts` — 17 implemented pages, 6 future pages, migration map from coarse v1 seed |
