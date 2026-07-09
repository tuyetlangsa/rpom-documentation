# KF1 — Staff & Shift Management: TODO List

**Generated from verification:** 2026-07-04
**Source:** `docs/verify/KF1-verify.md`

---

## A. Doc Fixes (Update KF1_StaffScheduling.md)

### A.1 Endpoint Path Corrections (5 items)

> These are endpoint paths in the KF1 doc that do not match the actual code. If FE uses the doc as reference, calls will hit wrong URLs.

| # | Doc section | Current (wrong) | Correct (actual code) | Priority |
|---|---|---|---|---|
| 1 | UC-AC-05 | `POST /api/access/staff-accounts/{id:int}/reset-password` | `PUT /api/access/staff-accounts/{id:int}/password` | High |
| 2 | UC-PM-02 | `GET /api/access/roles/{code}/permissions` | `GET /api/access/role-permission-defaults/{roleCode}` | High |
| 3 | UC-PM-03 | `GET /api/access/roles/{code}/pages` | `GET /api/access/role-page-defaults/{roleCode}` | High |
| 4 | UC-LG-03 | `GET /api/auth/my-menu` | `GET /api/access/my-menu` | Medium |
| 5 | UC-LG-04 | `POST /api/auth/select-kitchen-station` | `POST /api/auth/select-station` | Medium |

### A.2 Stale Count Fixes

| # | Location | Current | Correct | Priority |
|---|---|---|---|---|
| 6 | Sec 4 header | "29 permissions" | "55 permissions" | Low |

### A.3 Entity File Path

| # | Location | Current (wrong) | Correct | Priority |
|---|---|---|---|---|
| 7 | Sec 8 entity table | `Rpom.Domain/Operations/CashDrawerSession.cs` | `Rpom.Domain/Sales/CashDrawer/CashDrawerSession.cs` | Low |

---

## B. Implementation Gaps (Not Doc Errors)

### B.1 Missing `api/access/staff-accounts/{id:int}/password` Unit?

The ResetPassword endpoint at `PUT /api/access/staff-accounts/{id:int}/password` exists and works. The KF1 doc's `POST .../reset-password` was the original design that was changed during implementation. No code change needed.

### B.2 Check: Should Get My Menu be Under `api/auth/`?

The `api/auth/` prefix is used for Login and GetMyProfile. GetMyMenu (`api/access/my-menu`) uses the Access prefix. The current path is deliberate -- "my menu" (navigation tree) is an access-control concern, not an auth concern. Consider whether the KF1 doc should adopt `api/access/my-menu`.

---

## C. Future-Proofing Notes

### C.1 Seeding Default Permissions on Account Creation

The `CreateStaffAccount` handler does NOT automatically seed the role's default permissions into `StaffAccountPermission`. The handler only creates the account row. The UI is expected to call `GetRolePermissionDefault` and then `SetStaffPermissions` to set initial permissions.

This is by design (see `RolePermissionDefaults.cs` comments: "a convenience applied via the 'Apply role default' button"). Update KF1 doc to clarify if needed.

### C.2 Lock/Unlock Not a Separate Endpoint

`IsLocked` field is updated via `UpdateStaffAccount` (`PUT /api/access/staff-accounts/{id:int}`). There is no dedicated `POST .../lock` or `POST .../unlock` endpoint. This is fine -- the single Update covers all field changes. The KF1 doc correctly maps US-OWN-AC-04 to the update use case.

---

## D. Items Requiring No Action

| Check | Verdict |
|---|---|
| Scheduling REMOVED features | Correctly documented with no source code |
| Permission models match | All 55 permission codes verified against endpoints |
| Role definitions match | All 6 system roles match `Roles.cs` |
| Page access model matches | 17 seeded pages + 6 future, all match `Pages.cs` |
| Actor cross-references | All actors align with Glossary |
| Shift domain entity | `Shift.cs` fields match doc exactly |
| CashDrawerSession domain entity | Fields in `CashDrawerSession.cs` match doc exactly |
| Handler class names | All 19 handler class names match 100% |
