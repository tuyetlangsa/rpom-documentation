# Module/Page UI Authorization — Design

> **Status:** ✅ Implemented — feature present in source code (verified 2026-07-03). Dated design record; source code is the current truth.

**Date:** 2026-06-20
**Status:** Approved (brainstorm) — ready for implementation plan
**Area:** Access (Area A)

---

## 1. Problem & Goal

Today authorization is a single layer: **flat per-account permissions** (`{aggregate}:{action}`,
e.g. `ticket:open`), checked server-side on every API via `.RequireAuthorization(...)`. The FE
reads the granted list once from `GetMyProfile` and shows/hides action buttons accordingly.

We need a **second, independent layer**: **navigation access** to the UI's modules and pages.

- The FE is split into modules (NextERP, Cashier, Order, Kitchen). Each module has pages.
- When a user navigates to a page, the FE must know whether the account is allowed into that
  module/page, and show an "access denied" screen otherwise.
- This is **distinct from permissions**: permissions gate *actions inside a page* (server-enforced
  on API calls, unchanged). Page access gates *which pages a user can open* (FE navigation).

**Non-goal:** server-side hard-enforcement of page access on API calls. The existing permission
checks remain the only server gate. Page access is a navigation/menu layer served to the FE.

---

## 2. Key Decisions (locked during brainstorm)

| # | Decision |
|---|---|
| Assignment unit | **Per-account** (mirrors permissions), independent of permission grants. |
| Hierarchy | **Module → Page** (2 tiers). NextERP/Cashier/Order/Kitchen are all modules; "site" is FE-side grouping only, BE doesn't model it. |
| Catalog source | **Code catalog + seed** (like `Permissions.cs`). Dev-controlled, no Owner CRUD. |
| Check delivery | **Bulk fetch once** at app load (`GET /api/access/my-menu`). FE route-guards locally. No per-navigation API call. |
| Server enforcement | **FE navigation layer only.** Permissions stay the server gate. No endpoint→page middleware. |
| Data model | **Approach A** — dedicated triad `Module` / `Page` / `StaffAccountPageAccess`, mirroring `Permission` / `PermissionGroup` / `StaffAccountPermission`. |
| `Page.Path` column | **Dropped.** FE owns `pageCode → route` mapping. BE knows only `Code`. |
| Admin endpoint perm | **New `page_access:assign`** (group Access), separate from `permission:assign`. |

---

## 3. Data Model (3 new entities)

Mirrors the existing `Permission` / `PermissionGroup` / `StaffAccountPermission` triad.
Naming per CLAUDE.md §5 (PascalCase, no Hungarian prefix, `Id` PK, `<Entity>Id` FK).

### 3.1 `Module` (catalog, dev-seeded)

| Column | Type | Notes |
|---|---|---|
| `Id` | int PK | |
| `Code` | string | `nexterp`, `cashier`, `order`, `kitchen` — unique |
| `Name` | string | Display label |
| `DisplayOrder` | short | Sidebar ordering |

No `IsActive` — catalog is dev-owned, mirrors `Permission` (which has none).

### 3.2 `Page` (catalog, dev-seeded) — belongs to one `Module`

| Column | Type | Notes |
|---|---|---|
| `Id` | int PK | |
| `Code` | string | Module-prefixed, globally unique: `cashier.tickets`, `cashier.floor_plan` |
| `Name` | string | Display label |
| `ModuleId` | int FK → `Module` | |
| `DisplayOrder` | short | Ordering within module |

No `Path`, no `IsActive`. FE maps `Code → route`.

### 3.3 `StaffAccountPageAccess` (junction, per-account, append-only)

Exact mirror of `StaffAccountPermission`.

| Column | Type | Notes |
|---|---|---|
| `StaffAccountId` | int FK | |
| `PageId` | int FK | |
| `CreatedAt` | datetime2(3) | Junction = `CreatedAt` only (CLAUDE.md §5) |
| PK | (`StaffAccountId`, `PageId`) | composite |

**Grant granularity:** Page-level only (atomic unit, like a permission). There is **no**
`StaffAccountModuleAccess` table. A module is "visible" to an account iff the account has access
to **≥1 page** in that module.

---

## 4. Code Catalog + Seeding

### 4.1 Catalog files (Rpom.Application/Access)

- `Modules.cs` — `const string` codes, mirrors `Roles.cs`.
- `Pages.cs` — `const string` codes, mirrors `Permissions.cs`.

### 4.2 Initial catalog (proposal — FE confirms final page list)

The page list below is a representative starting set derived from existing personas/endpoints.
Pages map 1:1 to actual FE screens, so the final list is confirmed with the FE during
implementation; adding/removing a page later = add a const + a seed row (no migration).

| Module | Page codes (initial) |
|---|---|
| `nexterp` | `nexterp.dashboard`, `nexterp.items`, `nexterp.categories`, `nexterp.menu`, `nexterp.price_tables`, `nexterp.discount_policies`, `nexterp.areas_tables`, `nexterp.counters`, `nexterp.shifts`, `nexterp.kitchen_stations`, `nexterp.inventory`, `nexterp.staff_accounts`, `nexterp.roles_permissions`, `nexterp.config`, `nexterp.reports` |
| `cashier` | `cashier.floor_plan`, `cashier.tickets`, `cashier.payment`, `cashier.cash_drawer` |
| `order` | `order.floor_plan`, `order.tickets`, `order.menu` |
| `kitchen` | `kitchen.kds`, `kitchen.stations`, `kitchen.ingredients` |

### 4.3 AccessSeeder additions (idempotent, mirrors existing steps)

Append after current steps:
- Seed `Module` rows from `Modules.cs`.
- Seed `Page` rows from `Pages.cs` (resolve `ModuleId` by module code).
- **Bootstrap Owner gets ALL pages** (same as it gets all permissions), with a
  `SyncOwnerPageAccessAsync` for newly added pages on restart (mirror `SyncOwnerPermissionsAsync`).

### 4.4 Role default template

`RolePageDefaults.cs` — static map `RoleCode → page codes` (default page set per role).

- There is **no `CreateStaffAccount` handler yet** and no role→permission template today, so
  page access is the first place this concept appears.
- **This iteration** wires the default map into the **admin assign endpoint** as a "reset to
  role default" operation (populates the checkbox grid from `RolePageDefaults`).
- When `CreateStaffAccount` is built later, it calls the same `RolePageDefaults` map to seed a
  new account's initial page access. (Out of scope now — documented as the integration point.)

---

## 5. Endpoints

All under persona **System**, `.WithTags("Access")` (tag by aggregate, CLAUDE.md §3).
Each use case = 1 file, nested `Query/Command` + `Response` (CLAUDE.md §2).

### 5.1 `GET /api/access/my-menu`

- **Auth:** authenticated staff only (any logged-in account — mirror `MeEndpoint`/`GetMyProfile`).
- **Returns:** module→page tree the **current** account can access (modules with ≥1 granted page;
  only granted pages listed). Source for FE sidebar + route guard.
- Read-only: no AuditLog, no version bump.

```
Response(IReadOnlyList<ModuleNode> Modules)
ModuleNode(string Code, string Name, short DisplayOrder, IReadOnlyList<PageNode> Pages)
PageNode(string Code, string Name, short DisplayOrder)
```

### 5.2 `GET /api/access/staff-accounts/{id}/page-access`

- **Auth:** `page_access:assign`.
- **Returns:** the **full** module/page catalog, each page flagged `granted` for the target
  account → renders the admin checkbox grid.

```
Response(IReadOnlyList<ModuleGroup> Modules)
ModuleGroup(string Code, string Name, IReadOnlyList<PageRow> Pages)
PageRow(string Code, string Name, bool Granted)
```

### 5.3 `PUT /api/access/staff-accounts/{id}/page-access`

- **Auth:** `page_access:assign`.
- **Body:** `Command(int StaffAccountId, IReadOnlyList<string> PageCodes)` — **full replace** of the
  account's page-access set (the saved checkbox grid). Optional flag/companion endpoint to
  "reset to role default" populates `PageCodes` from `RolePageDefaults`.
- **Behavior:** diff current vs requested, add/remove `StaffAccountPageAccess` rows in one
  `SaveChangesAsync`.
- **Side effects (CLAUDE.md §8, §9):**
  - Write `AuditLog` (Action `UPDATE`, EntityType `StaffAccount`, EntityId = target id,
    Summary = page-access change).
  - After `SaveChangesAsync` → `versionService.BumpAsync(VersionScopes.Access, ...)`.

### 5.4 New permission

Add to `Permissions.cs` + `AccessSeeder` catalog (group `Access`):

```
public const string PageAccessAssign = "page_access:assign";
```

---

## 6. Cache Invalidation / Versioning

- `VersionScopes.Access = "ACCESS"` already exists.
- FE already polls `GET .../versions` (`GetVersions`). When `ACCESS` version changes, FE re-fetches
  `my-menu` (and `GetMyProfile` for permissions). No new polling mechanism needed.
- Only the **PUT page-access** mutation bumps `ACCESS`. The read endpoints do not.

---

## 7. FE Route-Guard Pattern (reusable — doc only, no FE code in this repo)

The reusable contract the FE implements:

1. **After login**, fetch `GET /api/access/my-menu` **once**. Build:
   - `accessiblePages: Set<string>` (page codes), and
   - `accessibleModules: Set<string>` (module codes).
2. **Each FE route declares `meta.pageCode`** (e.g. route `/cashier/tickets` → `cashier.tickets`).
   The `pageCode → route` mapping lives entirely in the FE router.
3. **Route guard** on navigation: if `meta.pageCode ∉ accessiblePages` → redirect to a `/403`
   "Không có quyền truy cập" screen. (If a route has no `pageCode`, it is public-to-authenticated.)
4. **Sidebar** renders only modules/pages present in the sets, ordered by `DisplayOrder`.
5. **Invalidation:** on `ACCESS` version change (from the existing version poll), re-fetch
   `my-menu` and rebuild the sets.
6. **Actions inside a page** stay gated by **permissions** from `GetMyProfile` (unchanged) —
   the two layers are orthogonal: page access = "can I open this screen", permission = "can I do
   this action on it".

---

## 8. Scope of This Iteration

In scope:
- 3 entities + EF configs + migration.
- `Modules.cs`, `Pages.cs`, `RolePageDefaults.cs` catalogs.
- `AccessSeeder` extensions (+ bootstrap Owner all-pages + sync).
- 3 endpoints (§5.1–5.3) + `page_access:assign` permission.
- This design doc as the FE route-guard contract reference.

Out of scope (documented integration points):
- `CreateStaffAccount` handler (will call `RolePageDefaults` when built).
- Server-side endpoint→page enforcement (explicitly rejected).
- Owner CRUD of modules/pages (catalog is dev-seeded).

---

## 9. Backwards Compatibility

Purely additive: 3 new tables, 1 new permission, 3 new endpoints. No change to existing
permission checks, `GetMyProfile`, or any current flow. An account with no `StaffAccountPageAccess`
rows simply sees an empty menu (bootstrap Owner is seeded with all pages).
