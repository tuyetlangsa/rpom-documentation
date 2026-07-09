# Account Management & Authorization Admin — Design

> **Status:** ✅ Implemented — feature present in source code (verified 2026-07-03). Dated design record; source code is the current truth.

**Date:** 2026-06-20
**Status:** Approved (brainstorm) — ready for implementation plan
**Area:** Access (Area A) — backend (Rpom-backend) + frontend (NextERP)
**Reference UI:** F2TECH "Người dùng" screen (group tree left · account grid right · detail dialog with record navigator + bottom permission tabs).

---

## 1. Problem & Goal

Build the ERP admin screen to **manage staff accounts and grant authorization**. One screen:

- Left: **Role** list (flat, rendered as a tree under a "Tất cả" root) — click to filter accounts.
- Right: **account grid** filtered by the selected role.
- Click an account → **detail dialog**: edit account fields + two checkbox-tree tabs:
  - **Menu** tab → Module/Page navigation access.
  - **Quyền chức năng** tab → Permission (function) grants.
- **Save = overwrite** the account's info + page grants + permission grants.

This reuses the navigation-access layer (`Module`/`Page`/`StaffAccountPageAccess`) built in
`2026-06-20-module-page-ui-authorization-design.md` and adds the missing account CRUD and
permission-assignment APIs plus the NextERP UI.

---

## 2. Key Decisions (locked during brainstorm)

| # | Decision |
|---|---|
| Left tree | **Role** (flat), not a new entity. No `UserGroup`/branch concept (single-tenant). |
| Spec scope | **One combined spec**: backend APIs + NextERP UI. No new DB entity/migration. |
| Account ops | Create, update info, activate/lock (`IsActive`/`IsLocked`), reset password. |
| Role default | A **"Apply role default"** button per tab (not auto-overwrite). Pages reuse existing `GetRolePageDefault`; permissions need a new `RolePermissionDefaults` catalog + endpoint. |
| Permission grant | Leaf-level (`Permission`); `PermissionGroup` is UI grouping only (tri-state parent in the tree). Mirrors page/module. |
| Save flow | **Option A** — FE orchestrates 3 sequential calls (`UpdateStaffAccount` + `SetStaffPageAccess` + `SetStaffPermissions`). Reuses granular endpoints; non-atomic (re-save recovers). |
| Dropped from F2 | "Chi nhánh" (branch) tab, multi-group membership, `Barcode`/`Đặc biệt`/`Kiểm tra đăng nhập` fields. |

---

## 3. Backend — existing vs new

**Existing (reuse, do not change):**
- `GetStaffPageAccess` — full module/page catalog + `granted` flags for an account.
- `SetStaffPageAccess` — full-replace page grants (writes AuditLog, bumps ACCESS).
- `GetRolePageDefault` — default page codes for a role.
- `Permissions` catalog incl. `StaffAccountManage = "staff_account:manage"`,
  `RoleManage = "role:manage"`, `PermissionAssign = "permission:assign"`,
  `PageAccessAssign = "page_access:assign"`.
- `IPasswordHasher` (`Rpom.Application.Abstraction.Authentication`) — `Hash(string)`.

**New use cases** (each = 1 file in `Rpom.Application/Access/<UseCase>/<UseCase>.cs`, nested
`Query`/`Command` + `Response`; CLAUDE.md §2). Endpoints under `Rpom.Api/Endpoints/System/Access/`,
`.WithTags("Access")` (CLAUDE.md §3).

### 3.1 `ListRoles` (query)
- **Route:** `GET /api/access/roles` · **Auth:** `staff_account:manage`.
- Returns active roles for the left tree + the detail role selector, each with an **account count**.
- `Response(IReadOnlyList<RoleRow> Roles)` ·
  `RoleRow(int Id, string Code, string Name, bool IsSystemRole, int AccountCount)`.

### 3.2 `ListStaffAccounts` (query)
- **Route:** `GET /api/access/staff-accounts?roleId=&search=&pageIndex=&pageSize=` · **Auth:** `staff_account:manage`.
- Grid source. Filter by `roleId` (null = all), `search` (username/fullname contains, case-insensitive). Paged via `Page<T>` (Rpom.Application.Common).
- `Row(int Id, string Username, string FullName, string? Phone, string RoleCode, string RoleName, bool IsActive, bool IsLocked)`.

### 3.3 `GetStaffAccount` (query)
- **Route:** `GET /api/access/staff-accounts/{id:int}` · **Auth:** `staff_account:manage`.
- Detail form source. 404 → `AccessErrors.StaffNotFound`.
- `Response(int Id, string Username, string FullName, string? Phone, string? Email, int RoleId, string RoleCode, string RoleName, bool IsActive, bool IsLocked, DateTime? LastLoginAt, DateTime CreatedAt, DateTime UpdatedAt)`.

### 3.4 `CreateStaffAccount` (command)
- **Route:** `POST /api/access/staff-accounts` · **Auth:** `staff_account:manage`.
- `Command(string Username, string Password, string FullName, string? Phone, string? Email, int RoleId)`.
- Validator: username non-empty + unique (→ `AccessErrors.UsernameDuplicate`, new); password min length 6; fullname non-empty; roleId exists (→ `AccessErrors.RoleNotFound`, new).
- Hash password via `IPasswordHasher`. `IsActive = true`, `IsLocked = false`, stamp `CreatedAt`/`UpdatedAt`.
- AuditLog (`CREATE`, `StaffAccount`, new id) + bump `VersionScopes.Access`.
- `Response(int Id, string Username, string FullName, int RoleId)`.
- **Page/permission grants are NOT set here** — created account starts with empty grants; the admin
  uses "Apply role default" + Save in the detail dialog (consistent with Save = overwrite). The
  `RolePageDefaults`/`RolePermissionDefaults` integration point noted in the page-access spec is the
  FE button, not an auto-apply on create.

### 3.5 `UpdateStaffAccount` (command)
- **Route:** `PUT /api/access/staff-accounts/{id:int}` · **Auth:** `staff_account:manage`.
- `Command(int Id, string FullName, string? Phone, string? Email, int RoleId, bool IsActive, bool IsLocked)`. Username immutable (not in command).
- 404 → `StaffNotFound`; roleId exists → `RoleNotFound`. Stamp `UpdatedAt`.
- AuditLog (`UPDATE`, `StaffAccount`, id) + bump ACCESS.
- `Response` = same shape as `GetStaffAccount.Response`.

### 3.6 `ResetPassword` (command)
- **Route:** `PUT /api/access/staff-accounts/{id:int}/password` · **Auth:** `staff_account:manage`.
- `Command(int StaffAccountId, string NewPassword)`. Validator: min length 6. 404 → `StaffNotFound`.
- Re-hash via `IPasswordHasher`. AuditLog (action `RESET_PASSWORD`, `StaffAccount`, id) — **no version bump** (password isn't part of polled ACCESS state).
- `Response` = none (return `Result` / 204 NoContent via `MatchNoContent`).

### 3.7 `GetStaffPermissions` (query)
- **Route:** `GET /api/access/staff-accounts/{id:int}/permissions` · **Auth:** `permission:assign`.
- Mirror `GetStaffPageAccess`: full permission catalog grouped by `PermissionGroup`, each permission flagged `granted` for the account. 404 → `StaffNotFound`.
- `Response(IReadOnlyList<Group> Groups)` · `Group(string Code, string Name, IReadOnlyList<PermissionRow> Permissions)` · `PermissionRow(string Code, string Name, bool Granted)`. Ordered by group `DisplayOrder` then permission `DisplayOrder`.

### 3.8 `SetStaffPermissions` (command)
- **Route:** `PUT /api/access/staff-accounts/{id:int}/permissions` · **Auth:** `permission:assign`.
- Mirror `SetStaffPageAccess`: `Command(int StaffAccountId, IReadOnlyList<string> PermissionCodes)` — **full-replace** of `StaffAccountPermission` rows (diff add/remove).
- 404 → `StaffNotFound`; any unknown code → `AccessErrors.UnknownPermissionCode` (new). AuditLog (`UPDATE`, `StaffAccount`, id) + bump ACCESS.
- `Response(int StaffAccountId, IReadOnlyList<string> GrantedPermissionCodes)`.

### 3.9 `GetRolePermissionDefault` (query) + `RolePermissionDefaults.cs`
- **Route:** `GET /api/access/role-permission-defaults/{roleCode}` · **Auth:** `permission:assign`.
- Pure lookup (no DB) — mirror `GetRolePageDefault`. New catalog `RolePermissionDefaults.cs`
  (`Rpom.Application/Access/`) mapping role code → default permission codes, with
  `ForRole(roleCode)` returning empty for unknown roles.
- Initial template per role (dev-confirmed; add a const + map entry to change, no migration):
  - **Manager**: all POS + Cashier + Reporting + Config view permissions (not access-control mgmt).
  - **Cashier**: `cash_drawer:*`, `payment:*`, `ticket:open/view_detail/view_cashier/apply_discount/close`, `order:*`, `floor_plan:view_cashier`, `menu:view_cashier`, `e_invoice:issue`, `notification:view`.
  - **Order Staff**: `ticket:open/view_detail`, `order:add_items/send_kitchen`, `order_item:cancel_pending/mark_done`, `reservation:*`, `notification:view`.
  - **Kitchen Staff**: `kds:view`, `order_item:start_cooking/mark_ready/process_return`, `item:toggle_availability`.
  - **Owner / Admin Vendor**: empty template (Owner gets all via bootstrap; Admin Vendor set manually).
- `Response(string RoleCode, IReadOnlyList<string> PermissionCodes)`.

### 3.10 New errors (`Rpom.Domain/Access/AccessErrors.cs`)
- `UsernameDuplicate` (Validation/400), `RoleNotFound` (NotFound/404), `UnknownPermissionCode` (Validation/400).

---

## 4. Frontend (NextERP)

Stack: Next.js 16 / React 19 / Syncfusion EJ2 / axios / Tailwind. Follow the existing `Win*`
desktop-window pattern (`components/windows/`), Syncfusion components, and `lib/api` + `useResource`
conventions (mirror `components/windows/WinSetMenu.tsx`).

### 4.1 Files
- `components/windows/WinStaffAccount.tsx` — the window (the only new component file; if it grows past ~400 lines, split the detail dialog into `components/windows/StaffAccountDialog.tsx`).
- `lib/api/access.ts` — typed client for all §3 endpoints (axios via `lib/http/client`).
- `types/api/access.ts` — request/response types matching §3.
- Register the window in the desktop start menu / window registry the way other `Win*` are registered (follow existing registration; do not hand-wire if convention-based).

### 4.2 Main window layout
- `WinToolbar` (`TB`): **Thêm**, **Sửa**, **Khoá/Mở khoá** (toggle IsLocked), **Reset mật khẩu**, search box (binds `ListStaffAccounts.search`).
- Left: `TreeViewComponent` (or list) of roles from `ListRoles` under a synthetic "Tất cả" root; selecting a role sets the grid filter `roleId` (root = null). Show `AccountCount` per role.
- Right: `GridComponent` from `ListStaffAccounts` — columns: Username, Họ tên (FullName), Điện thoại (Phone), Vai trò (RoleName), Trạng thái (IsActive/IsLocked rendered as badge). Row click → open detail dialog.
- `StatusBar` shows total + active role filter. `LoadingBar`/`ErrorBar` via `useResource` + `formatApiError`.

### 4.3 Detail dialog (`DialogComponent`)
- Title: `Chi tiết người dùng: [role] FullName`. Toolbar: **Tạo mới**, **Lưu**, **Bỏ qua**, and a **record navigator** (⏮ ◀ `i / n` ▶ ⏭) paging through the current grid result set without closing.
- Form (`Field` from DetailPanel): Họ tên\*, Tên đăng nhập\* (read-only on edit), Mật khẩu\* (create only; on edit a **Reset** action calls `ResetPassword`), Điện thoại, Email, Role selector (`DropDownList` from `ListRoles`), checkboxes **Kích hoạt** (IsActive) / **Khoá** (IsLocked).
- Two `TabComponent` tabs, each a `TreeViewComponent` with `showCheckBox=true` (tri-state, `autoCheck` parent↔child):
  - **Menu** — module→page tree built from `GetStaffPageAccess`; pre-checked = `granted` pages.
  - **Quyền chức năng** — group→permission tree built from `GetStaffPermissions`; pre-checked = `granted` permissions.
  - Each tab has **"Áp dụng mặc định theo role"**: calls `GetRolePageDefault` / `GetRolePermissionDefault` for the selected role and re-checks the tree to that template (replaces current checks in that tab only; does not save until Save).

### 4.4 Tree → checkbox semantics
- Parent nodes (module / permission group) are **UI-only tri-state**: checked / indeterminate ("một phần") / unchecked, derived from children. Toggling a parent toggles all its leaves.
- On **Save**, collect **checked leaves only**: page codes (from Menu tab) + permission codes (from Quyền chức năng tab). Parent module/group codes are never sent.

### 4.5 Save orchestration (Option A — FE sequential)
On **Lưu**:
1. If new account → `CreateStaffAccount` (get new id); else → `UpdateStaffAccount(id, ...)`.
2. `SetStaffPageAccess(id, checkedPageCodes)`.
3. `SetStaffPermissions(id, checkedPermissionCodes)`.
Run in order; on any step failure, show the error (`formatApiError`), stop, and keep the dialog open so the admin can retry (re-Save is idempotent overwrite). After all succeed: toast success, refetch the grid + (if open) the trees. **Reset password** is a separate explicit action, not part of Save.
- **Non-atomic caveat** (accepted): a failure between steps can leave info saved but grants not. Re-saving overwrites to the intended state. Documented; revisit with a combined atomic endpoint only if it becomes a problem.

---

## 5. Versioning / Cache

- Writes that change polled state (`Create`/`Update`/`SetStaffPageAccess`/`SetStaffPermissions`) bump `VersionScopes.Access`. `ResetPassword` does not.
- An account whose own permissions/pages change picks them up via the existing per-request claims transformation (permissions) and the `my-menu` refresh on ACCESS version change (pages) — no extra work here.

---

## 6. Scope of This Iteration

In scope: the 9 new backend use cases (§3.1–3.9) + 3 new errors + `RolePermissionDefaults.cs`;
the NextERP `WinStaffAccount` window + `lib/api/access.ts` + `types/api/access.ts`.

Out of scope: combined atomic save endpoint (Option B); role CRUD (roles are seeded, read-only here);
branch/multi-group; F2 `Barcode`/`Đặc biệt` fields; `CreateStaffAccount` auto-applying role defaults
(defaults are an explicit FE button).

---

## 7. Backwards Compatibility

Backend is additive: new endpoints + 1 code catalog + 3 errors, no schema/migration, no change to
existing handlers. Frontend adds one new window; no change to existing NextERP screens.
