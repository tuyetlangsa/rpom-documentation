# KF1 — Staff & Shift Management

## User Stories & Use Cases per Actor

**Project:** Restaurant POS and Operations Management Platform (RPOM)
**Key Feature:** KF1 — Staff & Shift Management (shift master data, cash drawer lifecycle, staff account & role management)
**Document type:** Requirements artefact — feeds into Use Case Diagrams and implementation backlog
**Document version:** v2 — reconciled against source code

> **Reconciled 2026-08-06** against Application handlers + API endpoints. Source code is the truth.
>
> ⚠️ **The 2026-07-04 revision of this doc claimed scheduling was NOT implemented. That is no longer true** — the module was built after that reconciliation and the statement was left behind. Everything below that assumes "no scheduling exists" is stale and is being rewritten.
>
> **What exists in code today** (verified 2026-08-06):
>
> | Entity | Path |
> |---|---|
> | `Schedule` | `src/Rpom.Domain/Scheduling/Schedule.cs` |
> | `ScheduleAssignment` | `src/Rpom.Domain/Scheduling/ScheduleAssignment.cs` |
> | `ShiftSwapRequest` | `src/Rpom.Domain/Scheduling/ShiftSwapRequest.cs` |
> | `ScheduleTemplate` | `src/Rpom.Domain/Scheduling/ScheduleTemplate.cs` |
>
> Endpoints live under `api/schedules/*`, `api/schedule-templates/*` and `api/swap-requests/*`:
>
> ```
> GET    api/schedules            GET  api/schedules/mine
> POST   api/schedules/generate   POST api/schedules/duplicate
> POST   api/schedules/{id}/publish
> POST   api/schedules/{scheduleId}/assignments
> PUT    api/schedules/{scheduleId}/assignments/batch
> GET    api/schedules/assignments/{assignmentId}/preview
> GET/POST api/swap-requests      GET  api/swap-requests/mine
> GET    api/swap-requests/candidates
> POST   api/swap-requests/{id}/approve | /reject | /cancel
> CRUD   api/schedule-templates
> ```
>
> Handler count: Schedules 13, SwapRequests 9, Scheduling 9, ScheduleTemplates 6.
>
> **Still NOT implemented**: `WorkPosition` and `ShiftPreference` — no entity, no handler. The auto-draft algorithm exists as `api/schedules/generate`; verify its rules against `Schedules/GenerateSchedule` before relying on any v1 description of it.
>
> **This doc is a requirements/use-case doc and carries no API reference.** A `07-features/17-staff-scheduling.md` implementation doc, matching the shape of the other feature docs, does not exist yet — see Next Steps.

---

## 1. Actor Overview

| Actor | Role / Scope in KF1 | Subsystem(s) used |
|---|---|---|
| **Owner** | Manages staff accounts, roles, permissions, page access; defines shift master data; views permission catalog; resets passwords, locks/unlocks accounts | ERP Web (`api/access/*`, `api/shifts`) |
| **Manager** | Views staff accounts, roles; limited permission assignment if granted by Owner | ERP Web |
| **Cashier** | Opens/closes cash drawer sessions with cash counts by denomination; views current drawer | NextCashier (`api/cash-drawers`) |
| **Admin (vendor)** *(peripheral)* | Provisions initial Owner account, seeds Role/Permission catalogs — covered in KF3; does not appear in daily KF1 operations | Platform Admin Portal |
| **System** | Seeds default roles, permission catalog, permission groups on first deploy; enforces permission checks at endpoint level via `PermissionAuthorizationHandler` | Backend infrastructure |

### Role Definition (from code — `Roles.cs`)

Roles are **labels only** – they do NOT carry permissions. Permissions are assigned per-account via `StaffAccountPermission` table. System roles (`IsSystemRole=true`) cannot be deleted.

| Code | Name | System role |
|---|---|---|
| `OWNER` | Owner | Yes |
| `MANAGER` | Manager | Yes |
| `CASHIER` | Cashier | Yes |
| `ORDER_STAFF` | Order Staff | Yes |
| `KITCHEN_STAFF` | Kitchen Staff | Yes |
| `ADMIN_VENDOR` | Admin Vendor | Yes |
| *(custom)* | Custom roles created by Owner | No |

---

## 2. User Stories per Actor

### 2.1. Owner

| ID | User Story |
|---|---|
| US-OWN-SH-01 | Là Owner, tôi muốn **CRUD Shift master data** (code: S_MORNING/S_AFTERNOON/S_NIGHT, name, BeginTime, EndTime, IsNextDay flag, IsActive), để định nghĩa các ca làm việc của nhà hàng (vd "Ca Sáng 06:00-14:00"). |
| US-OWN-AC-01 | Là Owner, tôi muốn **CRUD Staff Accounts** (username, password, full name, phone, email, RoleId), để quản lý danh sách nhân viên. |
| US-OWN-AC-02 | Là Owner, tôi muốn **assign 1 Role cho mỗi Staff Account**, để account biết role label của mình (display/filter). |
| US-OWN-AC-03 | Là Owner, tôi muốn **reset password** cho account khi nhân viên quên, để khôi phục truy cập. |
| US-OWN-AC-04 | Là Owner, tôi muốn **lock/unlock account** (`IsLocked` field) mà không xoá, để tạm dừng nhân viên (vd nghỉ phép dài, vi phạm). |
| US-OWN-PM-01 | Là Owner, tôi muốn **xem Permission Catalog** (read-only, seeded) — toàn bộ permissions + permission groups (UI grouping), để hiểu phạm vi quyền. |
| US-OWN-PM-02 | Là Owner, tôi muốn **assign permissions cho từng account** (`StaffAccountPermission` — flat M:N), để cấp quyền cụ thể cho nhân viên. |
| US-OWN-PM-03 | Là Owner, tôi muốn **assign page access cho từng account** (`StaffAccountPageAccess` — which pages in which module), để control navigation visibility. |
| US-OWN-PM-04 | Là Owner, tôi muốn **xem role permission defaults** (`RolePermissionDefault`) và **role page defaults** (`RolePageDefault`), để biết permission template của mỗi role khi tạo account mới. |

### 2.2. Manager

| ID | User Story |
|---|---|
| US-MGR-SH-01 | Là Manager, tôi muốn **xem và sửa shift master data** (nếu được Owner grant quyền master_data:manage), để hỗ trợ Owner khi cần. |
| US-MGR-PM-01 | Là Manager, tôi muốn **xem staff accounts và roles** (nếu được grant), để tra cứu thông tin nhân sự. |

### 2.3. Cashier

| ID | User Story |
|---|---|
| US-CSH-CD-01 | Là Cashier, tôi muốn **mở cash drawer đầu ca** — chọn Counter + Shift, nhập opening cash counts theo từng mệnh giá (500k, 200k, ..., 1k), để bắt đầu ca thu ngân. |
| US-CSH-CD-02 | Là Cashier, tôi muốn **xem cash drawer hiện tại** (current session) của counter tôi đang làm việc, để biết trạng thái. |
| US-CSH-CD-03 | Là Cashier, tôi muốn **đóng cash drawer cuối ca** — nhập closing cash counts theo mệnh giá, hệ thống tính Expected/Actual/Variance, để kết toán ca. |

### 2.4. System

| ID | User Story (system as actor) |
|---|---|
| US-SYS-SH-01 | System phải **seed Permission Catalog + Permission Groups (8 groups: common, master_data, pos, kds, cashier, reporting, ai, access) + Predefined Roles** khi deploy lần đầu, để Owner có sẵn structure tối thiểu. |
| US-SYS-SH-02 | System phải **enforce permission check ở mọi endpoint** qua `PermissionAuthorizationHandler` — mỗi endpoint map 1 permission code, nếu account không có permission đó → 403 Forbidden. |
| US-SYS-SH-03 | System phải **cho phép 1 OPEN CashDrawerSession duy nhất per Counter** tại 1 thời điểm (unique index trên CounterId + Status='OPEN'). |
| US-SYS-SH-04 | System phải **tính Variance = ActualClosingCash − ExpectedClosingCash** khi close drawer, và log variance — không block close nếu variance khác 0. |

---

## 3. Use Cases Catalog

### Shift Master Data
| UC | Name | Primary actor | Endpoint | Handler class |
|---|---|---|---|---|
| UC-SH-01 | List Shifts | Owner / Manager | `GET /api/shifts` | `ListShifts.Query` |
| UC-SH-02 | Get Shift | Owner / Manager | `GET /api/shifts/{id:int}` | `GetShift.Query` |
| UC-SH-03 | Create Shift | Owner | `POST /api/shifts` | `CreateShift.Command` |
| UC-SH-04 | Update Shift | Owner | `PUT /api/shifts/{id:int}` | `UpdateShift.Command` |
| UC-SH-05 | Delete Shift | Owner | `DELETE /api/shifts/{id:int}` | `DeleteShift.Command` |

### Cash Drawer Lifecycle
| UC | Name | Primary actor | Endpoint | Handler class |
|---|---|---|---|---|
| UC-CD-01 | Open Cash Drawer (with cash counts) | Cashier | `POST /api/cash-drawers` | `OpenCashDrawer.Command` |
| UC-CD-02 | Get Current Cash Drawer | Cashier | `GET /api/cash-drawers/current?counterId=` | `GetCurrentCashDrawer.Query` |
| UC-CD-03 | Close Cash Drawer (with cash counts + variance) | Cashier | `POST /api/cash-drawers/{id:long}/close` | `CloseCashDrawer.Command` |

### Staff Account Management
| UC | Name | Primary actor | Endpoint | Handler class |
|---|---|---|---|---|
| UC-AC-01 | List Staff Accounts (paged, filter by role + search) | Owner | `GET /api/access/staff-accounts` | `ListStaffAccounts.Query` |
| UC-AC-02 | Get Staff Account | Owner | `GET /api/access/staff-accounts/{id:int}` | `GetStaffAccount.Query` |
| UC-AC-03 | Create Staff Account | Owner | `POST /api/access/staff-accounts` | `CreateStaffAccount.Command` |
| UC-AC-04 | Update Staff Account | Owner | `PUT /api/access/staff-accounts/{id:int}` | `UpdateStaffAccount.Command` |
| UC-AC-05 | Reset Password | Owner | `PUT /api/access/staff-accounts/{id:int}/password` | `ResetPassword.Command` |

### Role & Permission Management
| UC | Name | Primary actor | Endpoint | Handler class |
|---|---|---|---|---|
| UC-PM-01 | List Roles (with account counts) | Owner | `GET /api/access/roles` | `ListRoles.Query` |
| UC-PM-02 | Get Role Permission Defaults | Owner | `GET /api/access/role-permission-defaults/{roleCode}` | `GetRolePermissionDefault.Query` |
| UC-PM-03 | Get Role Page Defaults | Owner | `GET /api/access/role-page-defaults/{roleCode}` | `GetRolePageDefault.Query` |
| UC-PM-04 | Get Staff Permissions (catalog + granted flags) | Owner | `GET /api/access/staff-accounts/{id:int}/permissions` | `GetStaffPermissions.Query` |
| UC-PM-05 | Set Staff Permissions | Owner | `PUT /api/access/staff-accounts/{id:int}/permissions` | `SetStaffPermissions.Command` |
| UC-PM-06 | Get Staff Page Access | Owner | `GET /api/access/staff-accounts/{id:int}/page-access` | `GetStaffPageAccess.Query` |
| UC-PM-07 | Set Staff Page Access | Owner | `PUT /api/access/staff-accounts/{id:int}/page-access` | `SetStaffPageAccess.Command` |

### Authentication
| UC | Name | Primary actor | Endpoint | Handler class |
|---|---|---|---|---|
| UC-LG-01 | Login (username + password → JWT) | All staff | `POST /api/auth/login` | `Login.Command` |
| UC-LG-02 | Get My Profile | All staff | `GET /api/auth/me` | `GetMyProfile.Query` |
| UC-LG-03 | Get My Menu (page access tree) | All staff | `GET /api/access/my-menu` | `GetMyMenu.Query` |
| UC-LG-04 | Select Kitchen Station (for KDS staff) | Kitchen Staff | `POST /api/auth/select-station` | `SelectKitchenStation.Command` |

---

## 4. Permission Model (from code — `Permissions.cs`)

All permissions are flat string codes (`{aggregate}:{action}`), assigned per-account via `StaffAccountPermission` (M:N). Permission groups are UI-only categorization.

### Permission Catalog (55 permissions, 8 groups)

**Permission Groups** (from `PermissionGroups.cs`): `common`, `master_data`, `pos`, `kds`, `cashier`, `reporting`, `ai`, `access`

| Permission Code | Group | Used by |
|---|---|---|
| `staff:login` | common | All staff |
| `master_data:view` | master_data | Owner, Manager (granted) |
| `master_data:manage` | master_data | Owner |
| `ticket:open` | pos | Cashier, Order Staff |
| `ticket:view_detail` | pos | Cashier, Order Staff |
| `ticket:transfer` | pos | Cashier, Order Staff |
| `ticket:merge` | pos | Cashier, Order Staff |
| `ticket:split` | pos | Cashier, Order Staff |
| `ticket:cancel` | pos | Cashier, Order Staff |
| `order:add_items` | pos | Cashier, Order Staff |
| `order:send_kitchen` | pos | Cashier, Order Staff |
| `order_item:cancel_pending` | pos | Cashier, Order Staff |
| `order_item:refund_line` | pos | Cashier, Order Staff |
| `reservation:view` | pos | Cashier, Order Staff |
| `reservation:create` | pos | Cashier, Order Staff |
| `reservation:seat` | pos | Cashier, Order Staff |
| `reservation:cancel` | pos | Cashier, Order Staff |
| `notification:view` | pos | All operational staff |
| `ticket:list` | pos | Cashier, Order Staff |
| `ticket:audit_log` | pos | Cashier, Manager |
| `kds:view` | kds | Kitchen Staff |
| `order_item:start_cooking` | kds | Kitchen Staff |
| `order_item:mark_ready` | kds | Kitchen Staff |
| `order_item:mark_done` | kds | Kitchen Staff |
| `order_item:process_return` | kds | Kitchen Staff |
| `item:toggle_availability` | kds | Kitchen Staff |
| `cash_drawer:open` | cashier | Cashier |
| `cash_drawer:close` | cashier | Cashier |
| `payment:cash` | cashier | Cashier |
| `payment:qr` | cashier | Cashier |
| `payment:cancel_pending` | cashier | Cashier |
| `payment:delete_record` | cashier | Cashier |
| `ticket:apply_discount` | cashier | Cashier |
| `ticket:close` | cashier | Cashier |
| `e_invoice:issue` | cashier | Cashier |
| `floor_plan:view_cashier` | cashier | Cashier |
| `ticket:view_cashier` | cashier | Cashier |
| `menu:view_cashier` | cashier | Cashier |
| `print:trigger` | cashier | Cashier |
| `print:config_manage` | cashier | Cashier |
| `print:template_manage` | cashier | Cashier |
| `print:service_access` | cashier | Print Service |
| `report:revenue` | reporting | Manager, Owner |
| `report:shift` | reporting | Manager, Owner |
| `report:item_consumption` | reporting | Manager, Owner |
| `report:export_excel` | reporting | Manager, Owner |
| `ai:ask` | ai | Manager, Owner |
| `ai:view_notifications` | ai | Manager, Owner |
| `staff_account:manage` | access | Owner |
| `role:manage` | access | Owner |
| `permission:assign` | access | Owner |
| `page_access:assign` | access | Owner |
| `config:view` | access | Owner, Manager |
| `config:manage` | access | Owner |
| `rounding_config:update` | access | Owner |

---

## 5. Subsystem URL Mapping

| URL | Subsystem | Pages (from `Pages.cs`) |
|---|---|---|
| `admin.rpom.com` | ERP Web — Staff & Shift sections (NextERP module) | `nexterp.staff_accounts`, `nexterp.shifts`, `nexterp.cancellation_reasons` |
| `cashier.rpom.com` | NextCashier — cash drawer open/close | `cashier.cash_drawer` |
| *(System/Access endpoints are called by ERP Web FE)* | | |

### Page Access Model (from `Pages.cs`)

Pages define which FE windows a staff can access. Grouped by Module.

**Seeded pages (17 for NextERP):**
- Mặt bằng: `nexterp.counters`, `nexterp.areas`, `nexterp.area_menu_category`, `nexterp.tables`
- Thực đơn: `nexterp.items`, `nexterp.uom`, `nexterp.uom_conversion`, `nexterp.choice_categories`, `nexterp.set_menu`, `nexterp.kitchen_stations`
- Kho: `nexterp.stock`, `nexterp.stock_movement`
- Giá & Khuyến mãi: `nexterp.pricing`, `nexterp.discount_policies`
- Hệ thống: `nexterp.staff_accounts`, `nexterp.shifts`, `nexterp.cancellation_reasons`

**Future (declared, not seeded):** `nexterp.floor_plan`, `nexterp.service_charge`, `nexterp.schedule`, `nexterp.config`, `nexterp.reports`, `nexterp.ai`

---

## 6. Summary

| Actor | # User Stories | # Use Cases (owned) |
|---|---|---|
| Owner | 10 | 14 (UC-SH-01→05, UC-AC-01→05, UC-PM-01→07, shared) |
| Manager | 2 | 0 (reuses Owner UCs if granted) |
| Cashier | 3 | 3 (UC-CD-01→03) |
| System | 4 | — (infrastructure) |
| **TOTAL** | **19 user stories** | **~17 use cases** |

---

## 7. Open Items / TBD

- [x] **Scheduling module** (Schedule, ScheduleAssignment, ShiftSwapRequest, ScheduleTemplate, auto-draft via `api/schedules/generate`) — **IMPLEMENTED**, see the banner at the top of this doc. The "confirmed NOT IMPLEMENTED" note here was from 2026-07-04 and was never revisited after the module shipped.
- [ ] **Write `07-features/17-staff-scheduling.md`** — the module has ~37 handlers and no implementation doc, unlike every other feature area.
- [ ] **`WorkPosition` / `ShiftPreference`** — still no entity or handler. Decide whether they are still in scope.
- [ ] **StaffWorkSession** (clock-in/clock-out) — separate from CashDrawerSession (cash tracking only). Not implemented.
- [ ] **Multi-counter assignment** for StaffAccount — currently account has RoleId but no CounterId assignment.

---

## 8. Domain Entities Summary (for reference)

| Entity | File | Key fields |
|---|---|---|
| `Shift` | `Rpom.Domain/Operations/Shift.cs` | Id, Code, Name, BeginTime, EndTime, IsNextDay, IsActive |
| `CashDrawerSession` | `Rpom.Domain/Sales/CashDrawer/CashDrawerSession.cs` | Id, CounterId, ShiftId, OpenedBy, OpeningCash, ClosedBy, ExpectedClosingCash, ActualClosingCash, Variance, Status (OPEN/CLOSED), Version |
| `CashDrawerCashCount` | `Rpom.Domain/Sales/CashDrawer/CashDrawerCashCount.cs` | SessionId, Phase (OPENING/CLOSING), DenominationId, Quantity, Subtotal |
| `StaffAccount` | `Rpom.Domain/Access/StaffAccount.cs` | Id, Username, PasswordHash, FullName, Phone, Email, RoleId, IsActive, IsLocked |
| `Role` | `Rpom.Domain/Access/Role.cs` | Id, Code, Name, Description, IsSystemRole |
| `Permission` | `Rpom.Domain/Access/Permission.cs` | Id, Code, Name, Description, PermissionGroupId, DisplayOrder |
| `PermissionGroup` | `Rpom.Domain/Access/PermissionGroup.cs` | Id, Code, Name, DisplayOrder |
| `StaffAccountPermission` | `Rpom.Domain/Access/StaffAccountPermission.cs` | StaffAccountId, PermissionId (composite PK) |
| `StaffAccountPageAccess` | `Rpom.Domain/Access/StaffAccountPageAccess.cs` | StaffAccountId, PageCode, ModuleCode |
| `Module` | `Rpom.Domain/Access/Module.cs` | Id, Code, Name |
| `Page` | `Rpom.Domain/Access/Page.cs` | Id, Code, Name, ModuleId |

---

## 9. Next Steps

1. ✅ This file reconciled against source code
2. ⏭️ Render **Use Case Diagram** for KF1 (revised scope — no scheduling)
3. ⏭️ Update Glossary to remove WorkPosition, Schedule, ShiftSwap, ShiftPreference references
