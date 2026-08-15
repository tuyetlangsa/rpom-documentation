# 01 — Access & Authorization

> **Source-code verified 2026-08-15.** Every claim traces to a specific file:line.

## 1. Overview

- **Purpose**: Authenticate restaurant staff via username/password, issue JWT tokens, and authorize all subsequent API calls through a flat permission model. A separate page-access mechanism gates navigation (which modules/pages appear in the UI). Together these form a two-pipeline authorization system.
- **Actors**: Owner, Manager, Cashier, Order Staff, Kitchen Staff, Admin Vendor
- **Key Entities**: StaffAccount, Role, Permission, PermissionGroup, StaffAccountPermission, Module, Page, StaffAccountPageAccess

### Two-pipeline architecture

| Pipeline | What it gates | Data source | Lifetime |
|---|---|---|---|
| **Page access** | Navigation visibility (what modules/pages load in FE) | `GET /api/access/my-menu` → `StaffAccountPageAccess` joined with `Page` → `Module` | Refreshed on login and on scope `ACCESS` version bump (poll ~60s) |
| **Action permission** | API endpoint calls + UI button enable/disable | `GET /api/auth/me` → `permissions[]` → `StaffAccountPermission` joined with `Permission` | Augmented per-request via `CustomClaimsTransformation` |

The system has **no role-based inheritance for permissions**. A role is purely a label and a template source ("Apply role default"); effective permissions are stored as flat rows in `StaffAccountPermission` per account.

## 2. Entity Schema

### 2.1 StaffAccount

Hub entity for all auth and audit. Referenced by 8 subject areas.

| Field | Type | Constraints | Description | Source |
|---|---|---|---|---|
| `Id` | `int` | PK | Auto-increment identity | `Rpom.Domain/Access/StaffAccount.cs:13` |
| `Username` | `string` | NOT NULL, max 100 | Login identifier, unique (checked at create time) | `StaffAccount.cs:14` |
| `PasswordHash` | `string` | NOT NULL | BCrypt hash (work factor 12); plain password never stored | `StaffAccount.cs:17` |
| `FullName` | `string` | NOT NULL, max 200 | Display name | `StaffAccount.cs:19` |
| `Phone` | `string?` | max 20 | Contact phone | `StaffAccount.cs:20` |
| `Email` | `string?` | max 200 | Contact email | `StaffAccount.cs:21` |
| `RoleId` | `int` | FK → Role.Id, NOT NULL | 1 account = exactly 1 role (label only) | `StaffAccount.cs:24` |
| `IsActive` | `bool` | default true | Soft delete; account history preserved | `StaffAccount.cs:27` |
| `IsLocked` | `bool` | default false | Manual lock by Owner; separate from IsActive | `StaffAccount.cs:30` |
| `LastLoginAt` | `DateTime?` | nullable | Updated by login flow; NULL = never logged in | `StaffAccount.cs:33` |
| `CreatedAt` | `DateTime` | NOT NULL | Audit timestamp | `StaffAccount.cs:35` |
| `UpdatedAt` | `DateTime` | NOT NULL | Audit timestamp | `StaffAccount.cs:36` |

Navigation properties:
- `Role` → `Role` (`StaffAccount.cs:38`)
- `StaffAccountPermissions` → `ICollection<StaffAccountPermission>` (`StaffAccount.cs:40-41`)
- `StaffAccountPageAccesses` → `ICollection<StaffAccountPageAccess>` (`StaffAccount.cs:43-44`)

### 2.2 Role

Label-only entity. Does NOT own permissions.

| Field | Type | Constraints | Description | Source |
|---|---|---|---|---|
| `Id` | `int` | PK | Auto-increment identity | `Rpom.Domain/Access/Role.cs:12` |
| `Code` | `string` | NOT NULL | Machine-readable: OWNER, MANAGER, CASHIER, ORDER_STAFF, KITCHEN_STAFF, ADMIN_VENDOR, or custom | `Role.cs:15` |
| `Name` | `string` | NOT NULL | Display name | `Role.cs:16` |
| `Description` | `string?` | nullable | Human description | `Role.cs:17` |
| `IsSystemRole` | `bool` | default false | System roles cannot be deleted, only deactivated | `Role.cs:21` |
| `IsActive` | `bool` | default true | Soft delete | `Role.cs:23` |
| `CreatedAt` | `DateTime` | NOT NULL | — | `Role.cs:24` |
| `UpdatedAt` | `DateTime` | NOT NULL | — | `Role.cs:25` |

Navigation: `StaffAccounts` → `ICollection<StaffAccount>` (`Role.cs:27`)

### 2.3 Permission

Smallest unit of access control — 1:1 with a user-facing action/button.

| Field | Type | Constraints | Description | Source |
|---|---|---|---|---|
| `Id` | `int` | PK | Auto-increment identity | `Rpom.Domain/Access/Permission.cs:12` |
| `Code` | `string` | NOT NULL | Machine-readable colon-namespaced: `ticket:open`, `report:revenue`, `permission:assign` | `Permission.cs:15` |
| `Name` | `string` | NOT NULL | Display name | `Permission.cs:16` |
| `Description` | `string?` | nullable | — | `Permission.cs:17` |
| `PermissionGroupId` | `int` | FK → PermissionGroup.Id | UI grouping only | `Permission.cs:19` |
| `DisplayOrder` | `short` | NOT NULL | Sort order within group | `Permission.cs:20` |

Navigation: `PermissionGroup` → `PermissionGroup`, `StaffAccountPermissions` → `ICollection<StaffAccountPermission>` (`Permission.cs:22-24`)

### 2.4 PermissionGroup

UI grouping of related permissions. No runtime auth participation.

| Field | Type | Constraints | Description | Source |
|---|---|---|---|---|
| `Id` | `int` | PK | Auto-increment | `Rpom.Domain/Access/PermissionGroup.cs:12` |
| `Code` | `string` | NOT NULL | Machine-readable: common, master_data, pos, kds, cashier, reporting, ai, access | `PermissionGroup.cs:15` |
| `Name` | `string` | NOT NULL | Display name | `PermissionGroup.cs:16` |
| `Description` | `string?` | nullable | — | `PermissionGroup.cs:17` |
| `DisplayOrder` | `short` | NOT NULL | Sort order | `PermissionGroup.cs:18` |

Groups seeded (from `Rpom.Infrastructure/Database/Seeding/Essential/AccessSeeder.cs:43-54`):
`Common`(10), `Master Data`(20), `Inventory`(25), `POS Operations`(30), `Kitchen Display`(40), `Cashier`(50), `Reporting`(60), `AI Assistant`(70), `Access Control`(80)

### 2.5 StaffAccountPermission

THE permission assignment table. Direct M:N account ↔ permission.

| Field | Type | Constraints | Description | Source |
|---|---|---|---|---|
| `StaffAccountId` | `int` | PK (composite), FK → StaffAccount.Id | — | `Rpom.Domain/Access/StaffAccountPermission.cs:12` |
| `PermissionId` | `int` | PK (composite), FK → Permission.Id | — | `StaffAccountPermission.cs:13` |
| `CreatedAt` | `DateTime` | NOT NULL | Append-only; no "IsGranted" override | `StaffAccountPermission.cs:14` |

Runtime auth check is a single membership test: `StaffAccountId == @id AND PermissionId == @permissionId`.

### 2.6 Module

Top tier of the navigation-access tree (nexterp, cashier, order, kitchen).

| Field | Type | Constraints | Description | Source |
|---|---|---|---|---|
| `Id` | `int` | PK | — | `Rpom.Domain/Access/Module.cs:12` |
| `Code` | `string` | NOT NULL | Machine-readable: nexterp, cashier, order, kitchen | `Module.cs:15` |
| `Name` | `string` | NOT NULL | Display name | `Module.cs:17` |
| `DisplayOrder` | `short` | NOT NULL | Sort order | `Module.cs:18` |

Navigation: `Pages` → `ICollection<Page>` (`Module.cs:20`)

### 2.7 Page

Second tier of the navigation-access tree. The atomic unit granted via `StaffAccountPageAccess`.

| Field | Type | Constraints | Description | Source |
|---|---|---|---|---|
| `Id` | `int` | PK | — | `Rpom.Domain/Access/Page.cs:13` |
| `Code` | `string` | NOT NULL | Module-prefixed, globally unique: `cashier.tickets`, `nexterp.staff_accounts` | `Page.cs:16` |
| `Name` | `string` | NOT NULL | Display name | `Page.cs:17` |
| `ModuleId` | `int` | FK → Module.Id | Parent module | `Page.cs:18` |
| `DisplayOrder` | `short` | NOT NULL | Sort order within module | `Page.cs:19` |

FE owns the pageCode → route mapping; BE stores only Code.

### 2.8 StaffAccountPageAccess

THE page-access assignment table. Direct M:N account ↔ page.

| Field | Type | Constraints | Description | Source |
|---|---|---|---|---|
| `StaffAccountId` | `int` | PK (composite), FK → StaffAccount.Id | — | `Rpom.Domain/Access/StaffAccountPageAccess.cs:12` |
| `PageId` | `int` | PK (composite), FK → Page.Id | — | `StaffAccountPageAccess.cs:13` |
| `CreatedAt` | `DateTime` | NOT NULL | Append-only contract | `StaffAccountPageAccess.cs:14` |

## 3. API Endpoints

### 3.1 Auth endpoints

| Method | Path | Auth | Handler | Permission | Purpose | Source |
|---|---|---|---|---|---|---|
| `POST` | `/api/auth/login` | Anonymous | `Login.Command` | (none — public) | Authenticate with username+password, return JWT + profile | `Rpom.Api/Endpoints/System/Auth/LoginEndpoint.cs:13` |
| `GET` | `/api/auth/me` | Authenticated | `GetMyProfile.Query` | (any authenticated user) | Current staff profile + permissions[] | `Rpom.Api/Endpoints/System/Auth/MeEndpoint.cs:12` |
| `POST` | `/api/auth/select-station` | Authenticated | `SelectKitchenStation.Command` | `kds:view` | Select kitchen station, reissue JWT with `kitchen_station_id` claim | `Rpom.Api/Endpoints/System/Auth/SelectKitchenStationEndpoint.cs:13` |

### 3.2 Access / Staff account management endpoints

| Method | Path | Auth | Handler | Permission | Purpose | Source |
|---|---|---|---|---|---|---|
| `GET` | `/api/access/my-menu` | Authenticated | `GetMyMenu.Query` | (any authenticated user) | Current account's module/page navigation tree | `Rpom.Api/Endpoints/System/Access/GetMyMenuEndpoint.cs:12` |
| `POST` | `/api/access/staff-accounts` | Authenticated | `CreateStaffAccount.Command` | `staff_account:manage` | Create staff account (BCrypt hashed) | `CreateStaffAccountEndpoint.cs:14` |
| `GET` | `/api/access/staff-accounts` | Authenticated | `ListStaffAccounts.Query` | `staff_account:manage` | Paged list of accounts, filterable by role + search | `ListStaffAccountsEndpoint.cs:13` |
| `GET` | `/api/access/staff-accounts/{id}` | Authenticated | `GetStaffAccount.Query` | `staff_account:manage` | Single account detail | `GetStaffAccountEndpoint.cs:13` |
| `PUT` | `/api/access/staff-accounts/{id}` | Authenticated | `UpdateStaffAccount.Command` | `staff_account:manage` | Update account profile, role, active/locked | `UpdateStaffAccountEndpoint.cs:14` |
| `PUT` | `/api/access/staff-accounts/{id}/password` | Authenticated | `ResetPassword.Command` | `staff_account:manage` | Reset password (new BCrypt hash) | `ResetPasswordEndpoint.cs:14` |
| `GET` | `/api/access/staff-accounts/{id}/page-access` | Authenticated | `GetStaffPageAccess.Query` | `page_access:assign` | Full module/page catalog with granted flags | `GetStaffPageAccessEndpoint.cs:13` |
| `PUT` | `/api/access/staff-accounts/{id}/page-access` | Authenticated | `SetStaffPageAccess.Command` | `page_access:assign` | Full-replace page-access grants | `SetStaffPageAccessEndpoint.cs:14` |
| `GET` | `/api/access/staff-accounts/{id}/permissions` | Authenticated | `GetStaffPermissions.Query` | `permission:assign` | Full permission catalog with granted flags | `GetStaffPermissionsEndpoint.cs:13` |
| `PUT` | `/api/access/staff-accounts/{id}/permissions` | Authenticated | `SetStaffPermissions.Command` | `permission:assign` | Full-replace permission grants | `SetStaffPermissionsEndpoint.cs:14` |
| `POST` | `/api/access/roles` | Authenticated | `CreateRole.Command` | `staff_account:manage` | Create a custom (non-system) role (code must be unique, UPPER_SNAKE) | `CreateRoleEndpoint.cs:14` |
| `PUT` | `/api/access/roles/{id}` | Authenticated | `UpdateRole.Command` | `staff_account:manage` | Rename / re-describe a custom role (system roles rejected) | `UpdateRoleEndpoint.cs:14` |
| `DELETE` | `/api/access/roles/{id}` | Authenticated | `DeleteRole.Command` | `staff_account:manage` | Delete a custom role (system roles or roles with accounts rejected) | `DeleteRoleEndpoint.cs:14` |
| `GET` | `/api/access/roles` | Authenticated | `ListRoles.Query` | `staff_account:manage` | Active roles with account counts | `ListRolesEndpoint.cs:13` |
| `GET` | `/api/access/roles/assignable` | Authenticated | `ListAssignableRoles.Query` | `staff_account:manage` | Roles assignable to staff (excludes MANAGER, ADMIN_VENDOR) | `ListAssignableRolesEndpoint.cs:13` |
| `GET` | `/api/access/role-page-defaults/{roleCode}` | Authenticated | `GetRolePageDefault.Query` | `page_access:assign` | Default page-access template for a role | `GetRolePageDefaultEndpoint.cs:13` |
| `GET` | `/api/access/role-permission-defaults/{roleCode}` | Authenticated | `GetRolePermissionDefault.Query` | `permission:assign` | Default permission codes for a role | `GetRolePermissionDefaultEndpoint.cs:13` |

### 3.3 Endpoints that require permission via `.RequireAuthorization(Permissions.<Code>)`

Every operational endpoint across all personas (Cashier, Order, Kitchen, ERP) gate with `.RequireAuthorization()`. The permission code is used as the policy name, dynamically resolved by `PermissionAuthorizationPolicyProvider` into a `PermissionRequirement` (`Rpom.Infrastructure/Authorization/PermissionAuthorizationHandler.cs:8-21`).

All permissions defined in the system (`Rpom.Application/Access/Permissions.cs:17-158`):

#### Common

| Permission constant | Code string | Used on |
|---|---|---|
| `StaffLogin` | `staff:login` | (implicit — login is anonymous) |

#### Master Data (Owner/Manager via NextERP)

| Permission constant | Code string | Used on |
|---|---|---|
| `MasterDataView` | `master_data:view` | Master data read endpoints |
| `MasterDataManage` | `master_data:manage` | Master data write endpoints |

#### POS — Order Staff + Cashier

| Permission constant | Code string | Used on |
|---|---|---|
| `TicketOpen` | `ticket:open` | OpenTicket |
| `TicketViewDetail` | `ticket:view_detail` | GetTicketDetails |
| `TicketTransfer` | `ticket:transfer` | TransferTable |
| `TicketMerge` | `ticket:merge` | MergeTicket |
| `TicketSplit` | `ticket:split` | SplitTicket |
| `TicketCancel` | `ticket:cancel` | CancelTicket |
| `OrderAddItems` | `order:add_items` | AddCartItem, UpdateCartItem, RemoveCartItem |
| `OrderSendKitchen` | `order:send_kitchen` | SendOrder |
| `OrderItemCancelPending` | `order_item:cancel_pending` | CancelOrderItem |
| `OrderItemRefundLine` | `order_item:refund_line` | AddRefundLine |
| `OrderItemRush` | `order_item:rush` | RushOrderItem |
| `ReservationView` | `reservation:view` | Reservation list/detail endpoints |
| `ReservationCreate` | `reservation:create` | CreateReservation |
| `ReservationSeat` | `reservation:seat` | SeatReservation |
| `ReservationCancel` | `reservation:cancel` | CancelReservation |
| `NotificationView` | `notification:view` | Notification endpoints |

#### POS — Ticket Management

| Permission constant | Code string | Used on |
|---|---|---|
| `TicketList` | `ticket:list` | ListTickets |
| `TicketAuditLog` | `ticket:audit_log` | GetTicketAuditLog |

#### KDS — Kitchen Staff

| Permission constant | Code string | Used on |
|---|---|---|
| `KdsView` | `kds:view` | SelectKitchenStation, KDS endpoints |
| `OrderItemStartCooking` | `order_item:start_cooking` | StartCookOrderItem |
| `OrderItemMarkReady` | `order_item:mark_ready` | MarkReadyOrderItem |
| `OrderItemMarkDone` | `order_item:mark_done` | MarkDoneOrderItem |
| `OrderItemProcessReturn` | `order_item:process_return` | ProcessReturnItem |
| `ItemToggleAvailability` | `item:toggle_availability` | ToggleItemAvailability |

#### Cashier — Payment + Cash Drawer

| Permission constant | Code string | Used on |
|---|---|---|
| `CashDrawerOpen` | `cash_drawer:open` | OpenCashDrawer |
| `CashDrawerClose` | `cash_drawer:close` | CloseCashDrawer |
| `CashDrawerViewSummary` | `cash_drawer:view_summary` | GetCashDrawerSummary |
| `PaymentCash` | `payment:cash` | CreateCashPayment |
| `PaymentQr` | `payment:qr` | CreateQrPayment |
| `PaymentCancelPending` | `payment:cancel_pending` | CancelPendingPayment |
| `PaymentDeleteRecord` | `payment:delete_record` | DeletePaymentRecord |
| `CashDocumentCreateReceive` | `cash_document:create_receive` | CreateCashReceiveVoucher |
| `CashDocumentCreatePayment` | `cash_document:create_payment` | CreateCashPaymentVoucher |
| `CashDocumentVoid` | `cash_document:void` | VoidCashDocument |
| `CashDocumentView` | `cash_document:view` | ViewCashDocuments |
| `TicketApplyDiscount` | `ticket:apply_discount` | ApplyDiscountPolicy |
| `TicketClose` | `ticket:close` | CloseTicket |
| `CashierFloorPlan` | `floor_plan:view_cashier` | GetFloorPlan |
| `CashierViewTicket` | `ticket:view_cashier` | GetTicketDetails, GetTicketsOnTable |
| `CashierViewMenu` | `menu:view_cashier` | GetMenu (Cashier POS) |

#### Printing

| Permission constant | Code string | Used on |
|---|---|---|
| `PrintTrigger` | `print:trigger` | EnqueuePrintJob |
| `PrintConfigManage` | `print:config_manage` | Print config management endpoints |
| `PrintServiceAccess` | `print:service_access` | Print Service service-account scope (poll jobs, post status, sync, register) |

#### Inventory — Manager/Owner

| Permission constant | Code string | Used on |
|---|---|---|
| `InventoryView` | `inventory:view` | Stock dashboard, stock movement list endpoints |
| `InventoryManage` | `inventory:manage` | CreateStockMovement |

#### Reporting — Manager/Owner

| Permission constant | Code string | Used on |
|---|---|---|
| `ReportRevenue` | `report:revenue` | RevenueReport endpoints |
| `ReportShift` | `report:shift` | ShiftReport endpoints |
| `ReportItemConsumption` | `report:item_consumption` | ItemConsumptionReport endpoints |
| `ReportExportExcel` | `report:export_excel` | ExportReport |

#### AI Operations Assistant

| Permission constant | Code string | Used on |
|---|---|---|
| `AiAsk` | `ai:ask` | AI assistant query endpoints |
| `AiViewNotifications` | `ai:view_notifications` | AI notification endpoints |
| `AiKnowledgeManage` | `ai:knowledge_manage` | AI knowledge base management |
| `AiMonitor` | `ai:monitor` | AI monitoring endpoints |

#### AI Lock Suggestion — Kitchen Staff / Manager / Owner

| Permission constant | Code string | Used on |
|---|---|---|
| `AiLockSuggestionView` | `ai_lock_suggestion:view` | View AI lock suggestions |
| `AiLockSuggestionReview` | `ai_lock_suggestion:review` | Review AI lock suggestions |
| `AiLockSuggestionManage` | `ai_lock_suggestion:manage` | Manage AI lock suggestions |

#### Access Control — Owner

| Permission constant | Code string | Used on |
|---|---|---|
| `StaffAccountManage` | `staff_account:manage` | Staff account CRUD + Role CRUD endpoints |
| `RoleManage` | `role:manage` | CreateRole, UpdateRole, DeleteRole (reserved for future granular gating) |
| `PermissionAssign` | `permission:assign` | Get/Set permissions endpoints |
| `PageAccessAssign` | `page_access:assign` | Get/Set page-access endpoints |

#### Configuration — Owner/Manager

| Permission constant | Code string | Used on |
|---|---|---|
| `ConfigView` | `config:view` | Read config values |
| `ConfigManage` | `config:manage` | UpdateConfigValue |
| `UpdateRoundingConfig` | `rounding_config:update` | UpdateRoundingConfig |

#### E-Invoice (Cashier)

| Permission constant | Code string | Used on |
|---|---|---|
| `EInvoiceIssue` | `e_invoice:issue` | (reserved) |
| `EInvoiceView` | `einvoice:view` | View e-invoice details |
| `EInvoiceUpdateBuyer` | `einvoice:update_buyer` | Update e-invoice buyer info |
| `EInvoicePublish` | `einvoice:publish` | Publish e-invoice |
| `EInvoiceCancel` | `einvoice:cancel` | Cancel e-invoice |

#### Staff Scheduling — Manager + Staff

| Permission constant | Code string | Used on |
|---|---|---|
| `ScheduleTemplateManage` | `schedule:template_manage` | Manage schedule templates |
| `ScheduleManage` | `schedule:manage` | Manage schedules |
| `ScheduleView` | `schedule:view` | View all schedules |
| `ScheduleViewOwn` | `schedule:view_own` | View own schedule |
| `SwapRequest` | `swap:request` | Request shift swap |
| `SwapApprove` | `swap:approve` | Approve shift swap |

## 4. Detailed Flows

### 4.1 Login Flow

**Step-by-step**:

1. **FE** (NextERP or POS) sends `POST /api/auth/login` with `{ username, password }`.
   - NextERP: `LoginScreen.tsx:23` calls `authApi.login({ username, password })`
   - POS (Cashier/Order/Kitchen): `LoginPage.tsx:119` calls `login()` from `useAuth` hook → `authService.login()` → `api.post('/api/auth/login', credentials)` (`authService.ts:7-8`)

2. **BE LoginEndpoint** (`LoginEndpoint.cs:13`): receives request, sends `Login.Command` via MediatR.

3. **Validator** checks `Username.NotEmpty().MaximumLength(50)` and `Password.NotEmpty().MaximumLength(255)` (`Login.cs:29-31`).

4. **Handler** (`Login.cs:41-97`):
   a. Loads `StaffAccount` + `Role` by `Username` (`Login.cs:43-45`).
   b. If staff not found: returns `AccessErrors.InvalidCredentials` (`Login.cs:48-49`). Same error for wrong password — does NOT reveal which field is wrong.
   c. If `!staff.IsActive`: returns `AccessErrors.AccountInactive` (`Login.cs:52-54`).
   d. If `staff.IsLocked`: returns `AccessErrors.AccountLocked` (`Login.cs:57-59`).
   e. Verifies password with `IPasswordHasher.Verify()` — BCrypt `Verify()` (`Login.cs:62-64`). Wrong password returns same `InvalidCredentials`.
   f. Updates `LastLoginAt`, `UpdatedAt` to UTC now (`Login.cs:67-69`).
   g. Writes `AuditLog` with Action=`"LOGIN"`, `EntityType="StaffAccount"` (`Login.cs:71-79`).
   h. Calls `SaveChangesAsync` (`Login.cs:82`).
   i. Issues JWT via `IJwtTokenService.IssueAccessToken(staffId, username)` → token with claims `sub` (StaffAccountId) and `username` (`Login.cs:88`).
   j. Returns `{ accessToken, expiresAt, staffAccountId, username, fullName, roleCode }` (`Login.cs:90-96`).

5. **After login on POS FE** (`authStore.ts:80-134`):
   - Stores token in `localStorage` key `oms_auth_token` (`authStore.ts:92`).
   - Calls `GET /api/auth/me` to get `permissions[]` + full profile (`authStore.ts:94`).
   - Calls `GET /api/access/my-menu` to get `accessibleModules[]` + `accessiblePages[]` (`authStore.ts:100`).
   - Validates selected module (from localStorage `oms_selected_module`) against accessible modules/pages (`authStore.ts:112-118`). If denied: `"Tài khoản không có quyền vào phân hệ này."`.
   - Stores user in Zustand persisted store (`authStore.ts:121-129`).

6. **After login on NextERP FE** (`authApi.ts:10-13`):
   - Stores token in `localStorage` key `rpom.accessToken` (`auth-storage.ts:18-19`).
   - `DesktopShell.tsx:73-81`: calls `GET /api/access/my-menu` to load `accessiblePages` for Start Menu / desktop icon guard.

7. **Post-login routing** on POS:
   - Cashier → `StaffLoginRedirect` → checks if cash drawer is open at selected counter → either `/so-do-ban` or `/vao-ca` (`CashierLoginRedirect.tsx:13-46`).
   - Order → `OrderStaffLoginRedirect` → `/order` (`OrderStaffLoginRedirect.tsx:5-6`).
   - Kitchen → `KitchenLoginRedirect` → prepares kitchen session → either `/kitchen` or `/vao-ca` (`KitchenLoginRedirect.tsx:8-41`).

### 4.2 Create Staff Account

**Path**: NextERP WinStaffAccount → "Thêm" button → fill form → Save

1. **FE** sends `POST /api/access/staff-accounts` with `{ username, password, fullName, phone?, email?, roleId }` (`access.ts:26-27`).

2. **Validator** checks (`CreateStaffAccount.cs:29-36`):
   - `Username.NotEmpty().MaximumLength(100)`
   - `Password.NotEmpty().MinimumLength(6)`
   - `FullName.NotEmpty().MaximumLength(200)`
   - `Phone.MaximumLength(20)`
   - `Email.MaximumLength(200)`
   - `RoleId.GreaterThan(0)`

3. **Handler** (`CreateStaffAccount.cs:47-99`):
   a. Trims username, lowercases for duplicate check (`CreateStaffAccount.cs:49-51`).
   b. If duplicate username exists → `AccessErrors.UsernameDuplicate` (`CreateStaffAccount.cs:52-54`).
   c. Validates `RoleId` exists → `AccessErrors.RoleNotFound` if not (`CreateStaffAccount.cs:57-60`).
   d. Creates `StaffAccount` entity, `PasswordHash = passwordHasher.Hash(password)` (`CreateStaffAccount.cs:64-76`).
   e. **Two-save pattern**: SaveChanges → get entity.Id → add AuditLog "CREATE" → SaveChanges again (`CreateStaffAccount.cs:78-94`). Both saves inside same DB transaction via `TransactionPipelineBehavior`.
   f. Bumps `VersionScopes.Access` (`CreateStaffAccount.cs:96` — triggers FE `refreshAccess()` poll next cycle).

4. After Save, `WinStaffAccount.tsx:468-476`: FE also calls `PUT /api/access/staff-accounts/{id}/page-access` and `PUT /api/access/staff-accounts/{id}/permissions` to set the account's initial page-access and permission grants.

### 4.3 Assign Permissions

**Path**: NextERP WinStaffAccount → select account → "Quyền chức năng" tab → tick/untick checkboxes → Save

1. **FE loads catalog**: `GET /api/access/staff-accounts/{id}/permissions` (`access.ts:41`).
   - Returns all `PermissionGroup` → `Permission` catalog with `granted: bool` per permission (`GetStaffPermissions.cs:34-58`).

2. **FE renders** TreeView with checkboxes (`WinStaffAccount.tsx:861-879`). Groups expand to show individual permissions. Parent checkbox auto-checks all children; partial selection shows dash.

3. **"Áp dụng mặc định theo vai trò" button**: calls `GET /api/access/role-permission-defaults/{roleCode}` (`WinStaffAccount.tsx:385-386`) and pre-checks the result codes.

4. **Save**: sends `PUT /api/access/staff-accounts/{id}/permissions` with array of `permissionCodes` (`access.ts:42-43`).

5. **Handler** (`SetStaffPermissions.cs:37-103`):
   a. Validates staff account exists (`SetStaffPermissions.cs:39-43`).
   b. Resolves all `permissionCodes` to valid `Permission.Id` values. If any code is unknown → `AccessErrors.UnknownPermissionCode` (`SetStaffPermissions.cs:47-53`).
   c. Computes diff: removes grants no longer requested, adds newly requested (`SetStaffPermissions.cs:56-80`).
   d. Writes AuditLog "UPDATE" (`SetStaffPermissions.cs:82-91`).
   e. Bumps `VersionScopes.Access` (`SetStaffPermissions.cs:96-99`).

### 4.4 My Menu (Page Access)

**Path**: `GET /api/access/my-menu`

1. **Handler** (`GetMyMenu.cs:26-57`):
   - Reads `currentStaff.StaffAccountId` from `ICurrentStaff`.
   - Queries `StaffAccountPageAccesses` joined with `Page` → `Module`.
   - Groups by Module, orders by `DisplayOrder`.
   - Returns `{ modules: [{ code, name, displayOrder, pages: [{ code, name, displayOrder }] }] }`.

2. **FE usage on POS** (`authStore.ts:100`): Store calls `getMyMenu()` to populate `accessibleModules[]` and `accessiblePages[]`.

3. **FE usage on NextERP** (`DesktopShell.tsx:73-81`): DesktopShell loads menu to build `accessiblePages: Set<string>`, then `canSeeSubsystem()` in StartMenu (`pageAccess.ts:58-66`) filters which desktop icons and Start Menu items are visible. A subsystem with `win === null` (coming-soon) is always visible; real windows require the corresponding page code in the set.

4. **Page-access assignment** (NextERP WinStaffAccount → "Truy cập trang" tab): identical flow to Permissions (4.3) but with `page_access/` endpoints and `RolePageDefaults` templates (`RolePageDefaults.cs:11-46`).

### 4.5 Role CRUD

**List**: `GET /api/access/roles` → returns all active roles with account count + description (`ListRoles.cs`). Permission `staff_account:manage`.

**Assignable list**: `GET /api/access/roles/assignable` → same permission, but **excludes the elevated
`MANAGER` and `ADMIN_VENDOR`**; returns `{ id, code, name, description }` for the rest, custom roles
included (`ListAssignableRoles.cs`). Use it to populate a role picker when creating or editing a
staff account. It is a **separate** endpoint rather than a filter on `ListRoles` because the account
window's role tree must keep listing every role — otherwise existing Manager accounts would have
nowhere to appear.

**Custom-role CRUD** (all `staff_account:manage`) — added 2026-07-20, managed from the role panel in NextERP `WinStaffAccount`:
- `POST /api/access/roles` `{ code, name, description? }` → creates a **non-system** role; `Code` unique + `UPPER_SNAKE`. (`CreateRole.cs`)
- `PUT /api/access/roles/{id}` `{ name, description? }` → renames a role; **system roles rejected** (`Role.SystemRoleImmutable`, 409); `Code` immutable. (`UpdateRole.cs`)
- `DELETE /api/access/roles/{id}` → deletes a custom role; rejected for a system role or a role still assigned to any account (`Role.InUse`, 409). (`DeleteRole.cs`)

**Templates** (read-only defaults applied at account creation):
- `GET /api/access/role-page-defaults/{roleCode}` → static in-memory lookup from `RolePageDefaults` dictionary (`GetRolePageDefault.cs:12-18`).
- `GET /api/access/role-permission-defaults/{roleCode}` → static in-memory lookup from `RolePermissionDefaults` dictionary (`GetRolePermissionDefault.cs:12-18`).

**System roles** (seeded by `AccessSeeder.cs`): Owner, Manager, Cashier, Order Staff, Kitchen Staff, Admin Vendor. All have `IsSystemRole = true` — **fully immutable**: cannot be renamed, edited, or deleted.

### 4.6 Kitchen Station Selection

**Path**: Kitchen staff → after login → selects station → `POST /api/auth/select-station`

1. **FE** sends `{ kitchenStationId }` (`authService.ts:11-12`, `authStore.ts:136-173`).
2. **Handler** (`SelectKitchenStation.cs:36-57`):
   - Validates station exists and is active (`SelectKitchenStation.cs:43-46`).
   - Issues NEW JWT with `kitchen_station_id` claim via `jwtTokenService.IssueAccessToken(staffId, username, station.Id)` (`SelectKitchenStation.cs:50-51`).
3. **FE**: stores new token, persists station name/code in localStorage (`authStore.ts:146-166`).

### 4.7 Reset Password

**Path**: NextERP WinStaffAccount → select account → "Reset mật khẩu" button

1. **FE dialog** validates: password ≥ 6 chars, confirm must match (`WinStaffAccount.tsx:420-427`).
2. **FE sends** `PUT /api/access/staff-accounts/{id}/password` with `{ newPassword }` (`access.ts:30-31`).
3. **Validator** (`ResetPassword.cs:18-23`): `StaffAccountId.GreaterThan(0)`, `NewPassword.NotEmpty().MinimumLength(6)`.
4. **Handler** (`ResetPassword.cs:27-61`):
   - Loads account, fails with `StaffNotFound` if missing (`ResetPassword.cs:35-39`).
   - Sets `PasswordHash = passwordHasher.Hash(newPassword)` (`ResetPassword.cs:43`).
   - Writes AuditLog "RESET_PASSWORD" (`ResetPassword.cs:47-56`).
   - Returns 204 No Content (`ResetPasswordEndpoint.cs:18`).

### 4.8 Role Defaults (Canonical Templates)

Two static dictionaries define the "Apply role default" templates used when creating accounts or resetting their grants:

| Dictionary | Source | Purpose |
|---|---|---|
| `RolePermissionDefaults.ByRole` | `Rpom.Application/Access/RolePermissionDefaults.cs` | Maps each system role code → list of permission codes to pre-check |
| `RolePageDefaults.ByRole` | `Rpom.Application/Access/RolePageDefaults.cs` | Maps each system role code → list of page codes to pre-check |

**Lookup**: `RolePermissionDefaults.ForRole(roleCode)` and `RolePageDefaults.ForRole(roleCode)` return the template or an empty list for unknown roles.

**Owner + AdminVendor**: receive `Permissions.All` / `Pages.All` (every code in the catalog). These are full-access roles.

**Usage**:
- **Bootstrap seeder** (`BootstrapStaffSeeder.cs:72-73`): each bootstrap account is created with the permission/page defaults for its role.
- **"Apply role default" button** in NextERP WinStaffAccount: FE calls `GET /api/access/role-permission-defaults/{roleCode}` (handler `GetRolePermissionDefault.cs:12-18`) and `GET /api/access/role-page-defaults/{roleCode}` (handler `GetRolePageDefault.cs:12-18`), then pre-checks the returned codes in the UI before the user saves.
- **Owner auto-sync on restart** (`AccessSeeder`): the bootstrap Owner account is granted every newly added permission and page on app startup — compare-and-insert pattern, idempotent. This prevents accidental lock-out from new features.

These dictionaries are NOT runtime gates — they are templates. Effective grants always come from `StaffAccountPermission` / `StaffAccountPageAccess` rows.

### 4.9 Bootstrap Account Roster

`BootstrapStaffSeeder` (`Rpom.Infrastructure/Database/Seeding/Essential/BootstrapStaffSeeder.cs`) creates a fixed set of demo accounts **once** on first startup. An existing username is a strict no-op: profile, password, role, permissions, and page access are never synchronized on subsequent runs.

| Username | FullName | Role | Default password |
|---|---|---|---|
| `owner` | Chủ nhà hàng | OWNER | `123` |
| `admin` | Quản trị hệ thống | ADMIN_VENDOR | `123` |
| `manager01` | Nguyễn Minh Quân | MANAGER | `123` |
| `manager02` | Trần Thu Hà | MANAGER | `123` |
| `cashier01` | Lê Thảo Nguyên | CASHIER | `123` |
| `cashier02` | Phạm Ngọc Mai | CASHIER | `123` |
| `order01` | Nguyễn Hoàng Nam | ORDER_STAFF | `123` |
| `order02` | Trần Khánh Linh | ORDER_STAFF | `123` |
| `kitchen01` | Võ Đức Anh | KITCHEN_STAFF | `123` |
| `kitchen02` | Đặng Minh Khoa | KITCHEN_STAFF | `123` |

**Seeding behavior**:
1. Each account is checked by `Username` (case-insensitive). If it already exists → skip entirely (no profile sync).
2. Password is BCrypt-hashed with the same `IPasswordHasher` used in the login flow.
3. Permissions and page access are seeded from `RolePermissionDefaults.ForRole()` and `RolePageDefaults.ForRole()` — the same templates exposed to the "Apply role default" button.
4. `EnsureCodesExist()` validates that every code referenced by the role defaults actually exists in the Permission/Page catalogs. Missing codes throw `InvalidOperationException` at startup.

**Seeding tiers** (from `SeedOptions.cs` + `SeedExecutionPolicy.cs`):
- **Essential** (always runs): `AccessSeeder` (catalogs + role labels), `ConfigValueSeeder`, `PrintServiceAccountSeeder`.
- **Bootstrap** (always runs after Essential): `BootstrapStaffSeeder` — the 10-account roster above.
- **Presentation** (opt-in via `Seed:PresentationBaseline=true`): `PresentationBaselineSeeder` and children — restaurant layout, menu, pricing.
- **Demo** (opt-in via `Seed:Demo=true`, forbidden in Production): `DemoStaffSeeder` — additional demo accounts beyond the bootstrap roster.

## 5. Validation Rules

All FluentValidation rules extracted from validator classes.

### Login (`Login.cs:26-32`)
```
Username: NotEmpty, MaximumLength(50)
Password: NotEmpty, MaximumLength(255)
```

### Create Staff Account (`CreateStaffAccount.cs:28-37`)
```
Username: NotEmpty, MaximumLength(100)
Password: NotEmpty, MinimumLength(6)
FullName: NotEmpty, MaximumLength(200)
Phone:    MaximumLength(20)
Email:    MaximumLength(200)
RoleId:   GreaterThan(0)
```

### Update Staff Account (`UpdateStaffAccount.cs:31-39`)
```
Id:       GreaterThan(0)
FullName: NotEmpty, MaximumLength(200)
Phone:    MaximumLength(20)
Email:    MaximumLength(200)
RoleId:   GreaterThan(0)
```

### Reset Password (`ResetPassword.cs:18-24`)
```
StaffAccountId: GreaterThan(0)
NewPassword:    NotEmpty, MinimumLength(6)
```

### List Staff Accounts (`ListStaffAccounts.cs:28-33`)
```
PageNumber: GreaterThanOrEqualTo(1)
PageSize:   InclusiveBetween(1, 500)
```

### Set Staff Permissions (`SetStaffPermissions.cs:23-28`)
```
StaffAccountId:  GreaterThan(0)
PermissionCodes: NotNull
```

### Set Staff Page Access (`SetStaffPageAccess.cs:23-28`)
```
StaffAccountId: GreaterThan(0)
PageCodes:      NotNull
```

### Select Kitchen Station (`SelectKitchenStation.cs:29-33`)
```
KitchenStationId: GreaterThan(0)
```

## 6. Business Rules

All guard clauses and policy checks extracted from handlers.

### Login handler (`Login.cs:41-97`)

| Check | Condition | Result | Source |
|---|---|---|---|
| Account exists | Staff not found by username | `AccessErrors.InvalidCredentials` (same message as wrong password) | `Login.cs:47-49` |
| Active | `!staff.IsActive` | `AccessErrors.AccountInactive` ("Tai khoan da bi vo hieu hoa.") | `Login.cs:52-54` |
| Locked | `staff.IsLocked` | `AccessErrors.AccountLocked` ("Tai khoan dang bi khoa.") | `Login.cs:57-59` |
| Password match | `!passwordHasher.Verify(password, hash)` | `AccessErrors.InvalidCredentials` ("Username hoac mat khau khong dung.") | `Login.cs:62-64` |

### Create Staff Account (`CreateStaffAccount.cs:47-99`)

| Check | Condition | Result | Source |
|---|---|---|---|
| Username duplicate | Lowercased match found in DB | `AccessErrors.UsernameDuplicate` | `CreateStaffAccount.cs:51-54` |
| Role exists | `RoleId` not found | `AccessErrors.RoleNotFound` | `CreateStaffAccount.cs:57-60` |

### Update Staff Account (`UpdateStaffAccount.cs:42-97`)

| Check | Condition | Result | Source |
|---|---|---|---|
| Account exists | `Id` not found | `AccessErrors.StaffNotFound` | `UpdateStaffAccount.cs:53-55` |
| Role exists (if changed) | `entity.RoleId != request.RoleId` and new RoleId not found | `AccessErrors.RoleNotFound` | `UpdateStaffAccount.cs:58-64` |

### Set Staff Permissions (`SetStaffPermissions.cs:37-103`)

| Check | Condition | Result | Source |
|---|---|---|---|
| Target account exists | Not found by StaffAccountId | `AccessErrors.StaffNotFound` | `SetStaffPermissions.cs:39-43` |
| All codes valid | Any `permissionCode` has no DB match | `AccessErrors.UnknownPermissionCode` | `SetStaffPermissions.cs:47-53` |

### Set Staff Page Access (`SetStaffPageAccess.cs:37-104`)

| Check | Condition | Result | Source |
|---|---|---|---|
| Target account exists | Not found by StaffAccountId | `AccessErrors.StaffNotFound` | `SetStaffPageAccess.cs:39-43` |
| All page codes valid | Any `pageCode` has no DB match | `AccessErrors.UnknownPageCode` | `SetStaffPageAccess.cs:48-54` |

### Select Kitchen Station (`SelectKitchenStation.cs:36-56`)

| Check | Condition | Result | Source |
|---|---|---|---|
| Station exists + active | Not found by Id + IsActive | `KitchenStationErrors.NotFound` | `SelectKitchenStation.cs:43-47` |

## 7. Error Messages

| Code | Message | Source |
|---|---|---|
| `Access.InvalidCredentials` | `Username hoặc mật khẩu không đúng.` | `Rpom.Domain/Access/AccessErrors.cs:7-9` |
| `Access.AccountInactive` | `Tài khoản đã bị vô hiệu hoá. Liên hệ chủ nhà hàng.` | `AccessErrors.cs:11-14` |
| `Access.AccountLocked` | `Tài khoản đang bị khoá. Liên hệ chủ nhà hàng để mở khoá.` | `AccessErrors.cs:16-19` |
| `Access.StaffNotFound` | `Không tìm thấy tài khoản nhân viên.` | `AccessErrors.cs:21-23` |
| `Access.UnknownPageCode` | `Mã trang không hợp lệ.` | `AccessErrors.cs:25-27` |
| `Access.UsernameDuplicate` | `Tên đăng nhập đã tồn tại.` | `AccessErrors.cs:29-31` |
| `Access.RoleNotFound` | `Không tìm thấy vai trò.` | `AccessErrors.cs:33-35` |
| `Access.UnknownPermissionCode` | `Mã quyền không hợp lệ.` | `AccessErrors.cs:37-39` |

Error classes defined in `Rpom.Domain.Common.Error` with typed factories:
- `Error.BadRequest(...)` → HTTP 400 (InvalidCredentials, UnknownPageCode, UsernameDuplicate)
- `Error.NotFound(...)` → HTTP 404 (StaffNotFound, RoleNotFound)
- `Error.Conflict(...)` → HTTP 409 (UsernameDuplicate)
- `Error("...", "...", ErrorType.UnAuthorized)` → HTTP 401 (AccountInactive, AccountLocked)

## 8. Design Decisions

### 8.1 Why flat permissions (no role inheritance)?

**Decision**: Permissions are assigned directly per-account in `StaffAccountPermission`. A Role is a label only.

**Rationale**: Role-based inheritance creates an indirection layer that is hard to audit ("what does this role actually allow?") and hard to customize ("Manager A needs X but not Y"). Flat assignment gives:
- Explicit audit: every permission is a row in one table.
- No "inheritance surprise": changing a role's permission set does NOT retroactively change existing accounts.
- Simple runtime check: one membership query on `StaffAccountPermission`.

Source: `Rpom.Domain/Access/Role.cs:6-8` ("LABEL ONLY — does NOT directly own permissions") and `Rpom.Domain/Access/StaffAccountPermission.cs:6-8` ("THE permission assignment table. Runtime auth check is a single membership test.")

### 8.2 Why JWT does not embed permissions?

**Decision**: JWT contains only `sub` (StaffAccountId) and `username`. No permissions, no roles.

**Rationale**:
1. **Staleness**: If an Owner changes an account's permissions mid-session, the existing JWT would carry stale grants until expiry. By resolving permissions per-request via `CustomClaimsTransformation`, permission changes take effect on the very next API call.
2. **Token size**: ~50+ permission codes would bloat the JWT, causing headers >8KB on every request.
3. **Separation of concerns**: JWT is for authentication ("who you are"), `CustomClaimsTransformation` + `PermissionService` handle authorization ("what you can do").

Source: `CustomClaimsTransformation.cs:18-56` ("permissions are fetched per-request... rather than baked into the token") and CLAUDE.md §6 ("JWT chi chua sub (StaffAccountId). KHONG embed permissions trong JWT.").

### 8.3 Why BCrypt?

**Decision**: Password hashing uses BCrypt.Net with work factor 12.

**Rationale**:
- Industry standard for password storage (adaptive, salted).
- Work factor 12 (~250ms per hash) is the recommended minimum in 2026 for production use.
- No plaintext password ever stored; JWT access token expiry limits exposure window.
- `BCrypt.Net.BCrypt.HashPassword()` generates its own salt per invocation — no manual salt management.

Source: `PasswordHasher.cs:7-12` (`private const int WorkFactor = 12;`)

### 8.4 Why separate Module/Page/StaffAccountPageAccess?

**Decision**: Navigation hierarchy is modeled as two catalog tables (Module, Page) + one junction table (StaffAccountPageAccess), separate from the permission system.

**Rationale**:
1. **Two different concerns**: Permission gates API calls (backend enforcement). Page access gates navigation visibility (UI convenience). A user might have permission to view tickets but not have the "Cashier" module in their navigation menu (unlikely but possible).
2. **Tree structure**: Pages organized under Modules (4 modules: nexterp, cashier, order, kitchen). The FE builds its navigation tree from this structure. A Module is "visible" to an account iff the account has access to >=1 of its Pages (`Module.cs:17` — "A module is visible to an account iff the account has access to >=1 of its Pages").
3. **Future UI independence**: When new screens are added to a module, the page catalog just needs a new Page row seeded; no permission catalog change required unless new API actions are needed.

Source: `Module.cs:16-18` ("Catalog only: dev-seeded, not user-editable, does NOT gate API calls (permissions do that).")

### 8.5 Why `CustomClaimsTransformation` per-request instead of middleware?

**Decision**: ASP.NET Core's `IClaimsTransformation` runs once per request, right after JWT authentication, before the authorization middleware.

**Rationale**:
- Runs automatically as part of the ASP.NET Core auth pipeline — no custom middleware ordering needed.
- `ClaimsPrincipal` is augmented with `permission` claims before any `[Authorize]` attribute or `.RequireAuthorization()` is evaluated.
- Skip-if-already-enriched check (`CustomClaimsTransformation.cs:24-26`) prevents re-running on redirects or nested auth challenges.
- Per-request fetching means permissions are always fresh (no cache invalidation issue).

Source: `CustomClaimsTransformation.cs:11-17` and `ClaimsPrincipalExtensions.cs:27-33` for permission extraction.

### 8.6 Why two-save pattern in CreateStaffAccount?

**Decision**: Create handler saves the StaffAccount first, then adds the AuditLog, then saves again.

**Rationale**: AuditLog needs `entity.Id` which is only assigned by the DB on INSERT. This is safe because the entire handler runs inside a `TransactionPipelineBehavior` (`Rpom.Application/Behaviors/`), so both saves are atomic. Same pattern used in `AccessSeeder.cs:380-408`.

Source: `CreateStaffAccount.cs:78-94` ("Both saves run inside the handler's transaction, staying atomic.")

### 8.7 Why JWT reissue on select-station?

**Decision**: `POST /api/auth/select-station` returns a new JWT with `kitchen_station_id` claim.

**Rationale**: Kitchen station context is needed per-request for every KDS operation. Rather than passing it as a query parameter on every call (error-prone, open to tampering), it's baked into the JWT and extracted via `ICurrentStaff.KitchenStationId` from `ClaimsPrincipalExtensions.GetKitchenStationId()`. Same model as the cashier counter context (but counter is resolved via runtime CashDrawerSession lookup instead).

Source: `SelectKitchenStation.cs:13-16` ("chon khu bep... va cap lai JWT co kem claim kitchen_station_id") and `ClaimsPrincipalExtensions.cs:21-24`.

### 8.8 Why Owner auto-syncs permissions on app startup?

**Decision**: `AccessSeeder.SyncOwnerPermissionsAsync` and `SyncOwnerPageAccessAsync` grant every newly added permission/page to the bootstrap Owner on restart.

**Rationale**: When developers add new permission codes or page codes to the catalog between releases, the bootstrap Owner automatically gains them without manual re-assignment. This prevents accidental lock-out from new features. Compare-and-insert pattern ensures idempotency — no duplicate rows.

Source: `AccessSeeder.cs:421-447` ("Idempotent permission sync — grants every Permission row that the bootstrap Owner doesn't already have.")

## 9. FE Integration

### 9.1 NextERP (Web Admin, Windows desktop UI)

**Login**: `components/auth/LoginScreen.tsx` → `POST /api/auth/login` → stores token in `localStorage` (`rpom.accessToken`).

**Desktop shell**: `components/desktop/DesktopShell.tsx`:
- On mount: calls `GET /api/access/my-menu` to load `accessiblePages: Set<string>` (`DesktopShell.tsx:73-81`).
- Desktop icons and Start Menu items filtered by `canSeeSubsystem()` (`pageAccess.ts:58-66`).
- Subsystem <-> page code mapping in `data/pageAccess.ts` `SUBSYSTEM_PAGE_CODE`.

**Staff account management**: `components/windows/WinStaffAccount.tsx`:
- Left panel: role tree filter (from `GET /api/access/roles`).
- Main grid: staff account list (from `GET /api/access/staff-accounts`), paged with search.
- Detail dialog: profile fields (name, username, phone, email, role, active/locked) + two tabs:
  - "Truy cập trang" tab: TreeView of all Modules → Pages with checkboxes.
  - "Quyền chức năng" tab: TreeView of all PermissionGroups → Permissions with checkboxes.
  - "Áp dụng mặc định theo vai trò" button: calls role-default APIs and pre-checks nodes.
  - Save action: calls `createAccount`/`updateAccount` + `setPageAccess` + `setPermissions` sequentially.

**Role templates**: Static defaults (`RolePageDefaults.cs`, `RolePermissionDefaults.cs`). Owner cannot be defaulted; Admin Vendor has empty defaults.

### 9.2 POS (React/Vite app — Cashier/Order/Kitchen)

**Login flow** (`pages/LoginPage/LoginPage.tsx`):
1. User selects module first (`/chon-phan-he`) → stored in `localStorage` key `oms_selected_module`.
2. Login page shows:
   - Counter dropdown (if Cashier or Order).
   - Kitchen station dropdown (if Kitchen).
   - Virtual keyboard support for touch screens.
3. After login → stores token → calls `GET /api/auth/me` + `GET /api/access/my-menu` → validates module access.
4. Redirect: Cashier → `/so-do-ban` or `/vao-ca`; Order → `/order`; Kitchen → `/kitchen`.

**Auth store** (`store/authStore.ts`):
- Persisted state: `user`, `token`, `accessibleModules`, `accessiblePages`.
- `login()`: token → getMe + getMyMenu → validate selected module → store.
- `refreshAccess()`: called by ACCESS scope version poll (~60s) — re-fetches permissions + my-menu without re-login.
- `logout()`: clears token + all state.
- Unauthorized handler registered via `registerUnauthorizedHandler(() => useAuthStore.getState().logout())` — fires on 401 from any API call.

**Route guard** (`constants/moduleAccess.ts`):
- `ROUTE_PAGE_CODES` maps each route to a page code.
- `canAccessSelectedModule()` checks if the selected module code is in `accessibleModules[]` or any accessible page starts with `{module}.`.
- `PageAccessRoute` component reads `handle.pageCode` from React Router route config.

**Action permission hook** (`hooks/useAccess.ts`):
- `useCan()` returns `(code: string) => boolean`.
- Used to `disabled` buttons (disable, not hide).
- Constants mirror BE: `src/constants/permissions.ts` → `PERMISSIONS`.

**Kitchen station selection**:
- After login on Kitchen module: `POST /api/auth/select-station` → new JWT with `kitchen_station_id` claim.
- `KitchenLoginRedirect` (`components/KitchenLoginRedirect/KitchenLoginRedirect.tsx`):
  Prepares session via `prepareKitchenSession()`, checks cash drawer at the station's counter, redirects to KDS or clock-in.

## 10. Cross-References

- **User stories**: `docs/KF2_SalesOperation_UserStories_UseCases.md` (Sales staff roles), `docs/KF1_StaffScheduling_UserStories_UseCases.md` (Admin roles)
- **Logical ERD**: `docs/RPOM_Logical_ERD.md` (Area A: Access — 8 tables)
- **Glossary**: `docs/RPOM_Glossary.md` (StaffAccount, Role definitions)
- **Backend code rules**: `Rpom-backend/CLAUDE.md` §6 (Permissions), §8 (AuditLog)
- **Frontend POS conventions**: `Operations-Management-System-FE/CLAUDE.md` (two-pipeline auth, sync version for ACCESS scope)
- **Versioning strategy**: `docs/RPOM_Versioning_Strategy.md` (`VersionScopes.Access` bump on permission/account changes)
- **Design-history specs**:
  - `docs/superpowers/specs/2026-06-27-erp-reporting-ui-design.md` (NextERP UI layout)
  - `docs/superpowers/plans/2026-06-27-erp-reporting-ui-implementation.md`
- **Seed data**: `Rpom.Infrastructure/Database/Seeding/Essential/AccessSeeder.cs` (full catalog of permissions, pages, modules, roles)
- **Bootstrap staff**: `Rpom.Infrastructure/Database/Seeding/Essential/BootstrapStaffSeeder.cs` (create-once demo roster)
- **Role defaults**: `Rpom.Application/Access/RolePermissionDefaults.cs`, `Rpom.Application/Access/RolePageDefaults.cs`
