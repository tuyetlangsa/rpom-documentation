# Verification Report: Versioning_Strategy.md

**Date**: 2026-07-04  
**Spec**: `docs/04-specs/Versioning_Strategy.md`  
**Source base**: `Rpom-backend/src/`  
**Status**: 5 of 5 core claims PASS, but 10 discrepancies found

---

## 1. Scope enum values -> VersionScopes class

**Spec** (§5): `VersionScopes` with 6 constants: `MENU`, `PRICING`, `FLOOR_PLAN`, `KITCHEN`, `ACCESS`, `CONFIG`

**Source**: `src/Rpom.Application/Abstraction/Versioning/VersionScopes.cs` (lines 10-16)

| Spec value | Code constant | PASS/FAIL |
|---|---|---|
| `"MENU"` | `VersionScopes.Menu = "MENU"` | PASS |
| `"PRICING"` | `VersionScopes.Pricing = "PRICING"` | PASS |
| `"FLOOR_PLAN"` | `VersionScopes.FloorPlan = "FLOOR_PLAN"` | PASS |
| `"KITCHEN"` | `VersionScopes.Kitchen = "KITCHEN"` | PASS |
| `"ACCESS"` | `VersionScopes.Access = "ACCESS"` | PASS |
| `"CONFIG"` | `VersionScopes.Config = "CONFIG"` | PASS |

`IsKnown()` and `All` list match spec.

**Verdict**: PASS

---

## 2. API endpoint path + signature -> code

**Spec** (§7.1): `GET /api/sync/versions?scopes=MENU,FLOOR_PLAN,KITCHEN,PRICING`

**Source**: `src/Rpom.Api/Endpoints/System/Sync/GetVersionsEndpoint.cs` (line 12)

| Claim | Code | PASS/FAIL |
|---|---|---|
| Path `api/sync/versions` | `app.MapGet("api/sync/versions", ...)` | PASS |
| Query param `?scopes=` comma-separated | `scopes.Split(',', ...)` | PASS |
| `VersionScopes.IsKnown()` filters unknown | `GetVersions.Handler` line 19 | PASS |
| Empty/null scopes -> empty map | `Array.Empty<string>()` -> line 20-23 | PASS |
| Scope not in DB -> version=0 | `GetAsync` builds map with `0L` default (line 43) | PASS |
| Response `{ versions: { "MENU": 17 } }` | `GetVersions.Response(IReadOnlyDictionary<string, long>)` | PASS |
| No POST/PUT/DELETE | Only `MapGet` exists | PASS |

**Verdict**: PASS

---

## 3. Auth requirement

**Spec** (§7.1): `.RequireAuthorization()` — any authenticated user, no specific permission.

**Source**: `GetVersionsEndpoint.cs` line 21

```
.RequireAuthorization() // any authed user — no specific permission
```

**Verdict**: PASS

---

## 4. DomainVersion entity

**Spec** (§4, table):

| Column | Type | Code declaration | PASS/FAIL |
|---|---|---|---|
| Scope (PK) | varchar(50) | `string Scope`, `HasMaxLength(50)`, `HasKey(x => x.Scope)` | PASS |
| Version | bigint NOT NULL DEFAULT 0 | `long Version`, `HasDefaultValue(0L)` | PASS |
| UpdatedAt | timestamp(3) NOT NULL | `DateTime UpdatedAt`, `HasDefaultValueSql("now()")` | PASS |
| UpdatedBySource | varchar(100)? | `string? UpdatedBySource`, `HasMaxLength(100)` | PASS |

**Source entity**: `src/Rpom.Domain/Common/DomainVersion.cs`  
**Source EF config**: `src/Rpom.Infrastructure/Database/Configurations/Audit/DomainVersionConfiguration.cs`

Table name in DB: `domain_versions` (confirmed in migration `ToTable("domain_versions")`).  
Spec says `domain_versions` (plural) — matches.

**Verdict**: PASS

---

## 5. VersionService interface and implementation

### IVersionService

**Spec** (§8, interface block). **Source**: `src/Rpom.Application/Abstraction/Versioning/IVersionService.cs`

```csharp
Task BumpAsync(string scope, string source, CancellationToken ct);
Task<IReadOnlyDictionary<string, long>> GetAsync(IReadOnlyList<string> scopes, CancellationToken ct);
```

**Verdict**: Signatures match spec exactly. PASS.

### VersionService.BumpAsync

**Spec** (§8): Postgres UPSERT with `ON CONFLICT DO UPDATE`.  
**Source**: `src/Rpom.Infrastructure/Versioning/VersionService.cs` lines 20-27

```sql
INSERT INTO domain_versions (scope, version, updated_at, updated_by_source)
VALUES ({scope}, 1, {now}, {source})
ON CONFLICT (scope) DO UPDATE
  SET version = domain_versions.version + 1, ...
```

**Verdict**: Implementation matches spec. PASS.

### VersionService.GetAsync

**Spec** (§8): parameter `IReadOnlyList<string>`, missing scopes -> 0.  
**Source**: line 30-49 — builds dictionary with `0L` default, fills from DB.  

**Verdict**: PASS.

### Bump ordering (SAU SaveChanges)

All handlers inspected call `BumpAsync` AFTER `SaveChangesAsync`:
- CreateItem (line 176-177): `SaveChangesAsync` -> `BumpAsync`
- OpenTicket (line 122-123): `SaveChangesAsync` -> `BumpAsync`
- All other handlers follow the same pattern.

**Verdict**: PASS.

---

## 6. Actual Bump Rules: Code vs Spec

### 6.1 HARD DISCREPANCIES

#### A. KitchenStation CRUD missing KITCHEN bump (HIGH)

| Handler | Spec says bump | Code bumps | Status |
|---|---|---|---|
| CreateKitchenStation | KITCHEN + MENU (§6 KITCHEN table) | MENU only | FAIL |
| UpdateKitchenStation | KITCHEN + MENU (§6 KITCHEN table) | MENU only | FAIL |
| DeleteKitchenStation | KITCHEN + MENU (§6 KITCHEN table) | MENU only | FAIL |

**Source files**: `KitchenStations/CreateKitchenStation.cs:104`, `UpdateKitchenStation.cs:106`, `DeleteKitchenStation.cs:70`

#### B. UpdateConfigValue missing CONFIG bump (HIGH)

**Spec** (§6 CONFIG, event #1): "ConfigValue UPDATE 1 key" -> bump CONFIG  
**Code**: `Configuration/UpdateConfigValue/UpdateConfigValue.cs` — NO `BumpAsync` call at all (only `SaveChangesAsync` at line 67).

**Status**: FAIL (missing entire bump)

#### C. UpdateItem missing KITCHEN bump on KitchenStationId change (MEDIUM)

**Spec** (§6 MENU, event #9): "Item UPDATE (KitchenStationId routing) -> Bump ca KITCHEN nua"  
**Code**: `Items/UpdateItem/UpdateItem.cs:189` — only bumps `VersionScopes.Menu`. No check for KitchenStationId change.

**Status**: FAIL (missing KITCHEN bump when routing changes)

#### D. Spec internal inconsistency: KITCHEN §6 note vs Matrix §17 (MEDIUM)

**§6 KITCHEN table note**: OrderItem CREATE/status flip/cancel (StartCook/MarkReady/MarkDone/CancelOrderItem) "KHONG bump -- per-row poll handle"

**§17 Matrix**: StartCook/MarkReady/MarkDone/CancelOrderItem all bump FLOOR_PLAN + KITCHEN

**Code** (reality): These handlers DO bump KITCHEN + FLOOR_PLAN (matching the matrix, contradicting §6):

| Handler | KITCHEN bump | FLOOR_PLAN bump |
|---|---|---|
| CancelOrderItem.cs:147-148 | YES | YES |
| StartCookOrderItem.cs:87-88 | YES | YES |
| MarkReadyOrderItem.cs:68-69 | YES | YES |
| MarkDoneOrderItem.cs:84-85 | YES | YES |

**Status**: Spec §6 note is stale — should match matrix and code.

### 6.2 MODERATE DISCREPANCIES (Missing handlers)

#### E. BulkUpdateConfigValues handler not found

**Spec** (§6 CONFIG, event #2): "ConfigValue BULK UPDATE" bump CONFIG  
**Code**: No handler file found.

**Status**: NOT IMPLEMENTED

#### F. ToggleItemAvailability handler not found

**Spec** (§6 MENU, event #26): ToggleItemAvailability bumps MENU + KITCHEN  
**Code**: No handler file found (migration `20260618185247_AddItemAvailabilityAndStaffNotification` exists but no handler).

**Status**: NOT IMPLEMENTED

#### G. ACCESS CRUD handlers incomplete

**Spec** (§6 ACCESS) mentions these handlers:
- Role CREATE / UPDATE / DELETE -> bump ACCESS — **NOT FOUND** (only `ListRoles` query handler exists)
- StaffAccount DELETE -> bump ACCESS — **NOT FOUND**
- GrantPermission -> bump ACCESS — **NOT FOUND** (code uses `SetStaffPermissions`)
- RevokePermission -> bump ACCESS — **NOT FOUND**
- SetRolePermissions -> bump ACCESS — **NOT FOUND**

**Existing**: `CreateStaffAccount` (bumps ACCESS ✅), `UpdateStaffAccount` (bumps ACCESS ✅), `SetStaffPermissions` (bumps ACCESS ✅), `SetStaffPageAccess` (bumps ACCESS ✅).

**Status**: PARTIAL IMPLEMENTATION

### 6.3 LOW DISCREPANCIES (Handler naming, missing spec coverage)

#### H. Handler naming differences

| Spec calls it | Actual handler |
|---|---|
| `AssignAreaMenuCategory` / `UnassignAreaMenuCategory` | `SetAreaMenuCategories` (single handler, bulk replace) |
| `AssignItemCategory` / `UnassignItemCategory` | Embedded in `CreateItem` / `UpdateItem` (ItemCategory junction replaced in bulk) |
| `CreateModifier` / `UpdateModifier` / `DeleteModifier` | No modifier handlers exist — Modifier **is an Item** per `CLAUDE.md` §22; choice assignment via `ChoiceCategories/SetModifiers` |
| `GrantPermission` / `RevokePermission` | `SetStaffPermissions` (single handler, full-snapshot replace) |
| `BulkUpdateConfigValues` | Does not exist |

**Status**: Spec uses imaginary handler names; code uses bulk-snapshot approach. Should sync names.

#### I. Payment handlers bump but not in spec

Handlers bumping FLOOR_PLAN + PRICING that are NOT documented in spec §6:

| Handler | File |
|---|---|
| `CreateCashPayment` | `Payments/CreateCashPayment.cs:209-210` |
| `DeleteCashPayment` | `Payments/DeleteCashPayment.cs:105-106` |
| `CreateQrPayment` | `Payments/CreateQrPayment.cs:199-200` |
| `CancelPendingPayment` | `Payments/CancelPendingPayment.cs:77-78` |
| `HandleSePayWebhook` | `Payments/HandleSePayWebhook.cs:165-166` |

**Status**: Not covered in spec bump tables.

#### J. BomLine and UomConversion handlers bump MENU but not in spec

| Handler | Bump |
|---|---|
| `CreateBomLine` | MENU |
| `UpdateBomLine` | MENU |
| `DeleteBomLine` | MENU |
| `CreateUomConversion` | MENU |
| `UpdateUomConversion` | MENU |
| `DeleteUomConversion` | MENU |

**Status**: Not covered in spec event tables.

#### K. KitchenStation UPDATE "chỉ khi Name đổi" not enforced

**Spec** (§6 MENU, entry for KitchenStation): "Chỉ khi Name đổi (Code đổi ít)"  
**Code**: Always bumps MENU unconditionally on every `UpdateKitchenStation`.  
**Status**: Optimization note not enforced (no behavioral impact).

#### L. Extra Kitchen handlers not in spec

`PinKitchenOrder`, `UnpinKitchenOrder`, `LockItemArea`, `UnlockItemArea`, `LockIngredient`, `UnlockIngredient`, `StartCookComponent`, `MarkReadyComponent`, `ProcessReturnItem` — all exist and bump KITCHEN or MENU or both but are not documented in spec §6.

**Status**: Spec does not cover kitchen operational handlers.

### 6.4 VERIFIED CORRECT BUMP BEHAVIORS

These handlers bump the correct scope(s) as specified:

| Handler(s) | Bumps | Status |
|---|---|---|
| Uom CRUD (3 handlers) | MENU | PASS |
| Category CRUD (3 handlers) | MENU | PASS |
| Item CRUD (3 handlers) | MENU | PASS |
| Counter CRUD (3 handlers) | FLOOR_PLAN | PASS |
| Area CRUD (3 handlers) | FLOOR_PLAN | PASS |
| Table CRUD + BatchCreate (4 handlers) | FLOOR_PLAN | PASS |
| OpenTicket | FLOOR_PLAN | PASS |
| CloseTicket | FLOOR_PLAN + KITCHEN | PASS |
| CancelTicket | FLOOR_PLAN | PASS |
| TransferTable | FLOOR_PLAN | PASS |
| AddCartItem / UpdateCartItem / RemoveCartItem | FLOOR_PLAN | PASS |
| SendOrder | FLOOR_PLAN + KITCHEN (+ PRICING if auto-discount) | PASS |
| ApplyDiscountPolicy | PRICING | PASS |
| RemoveDiscount | PRICING | PASS |
| AcquireTableLock / ReleaseTableLock | FLOOR_PLAN | PASS |
| MergeTicket / SplitTicket | FLOOR_PLAN + KITCHEN + PRICING | PASS |
| CancelOrderItem / StartCook / MarkReady / MarkDone | FLOOR_PLAN + KITCHEN | PASS |
| MarkDoneComponent | FLOOR_PLAN + KITCHEN | PASS |
| AddRefundLine | FLOOR_PLAN | PASS |
| ChoiceCategory CRUD (3 handlers) | MENU | PASS |
| SetModifiers | MENU | PASS |
| SetMenu Upsert/Delete (2 handlers) | MENU | PASS |
| SetAreaMenuCategories | MENU | PASS |
| PriceTable CRUD (3 handlers) | PRICING | PASS |
| PriceVariant CRUD (3 handlers) | PRICING | PASS |
| UpsertPriceEntries | PRICING | PASS |
| DiscountPolicy CRUD (3 handlers) | PRICING | PASS |
| CreateStaffAccount / UpdateStaffAccount | ACCESS | PASS |
| SetStaffPermissions / SetStaffPageAccess | ACCESS | PASS |
| UpdateRoundingConfig | CONFIG | PASS |
| Reservation Create/Cancel/Seat | FLOOR_PLAN | PASS |
| CreateReservation | FLOOR_PLAN | PASS |
| CancelReservation | FLOOR_PLAN | PASS |
| SeatReservation | FLOOR_PLAN (=== MarkReservationArrived) | PASS |

---

## 7. Summary Table

| # | Check | Verdict |
|---|---|---|
| 1 | Scope enum values match VersionScopes class | PASS |
| 2 | API endpoint path + signature | PASS |
| 3 | Auth: `.RequireAuthorization()` | PASS |
| 4 | DomainVersion entity columns | PASS |
| 5 | IVersionService interface signatures | PASS |
| 6 | BumpAsync Postgres UPSERT SQL | PASS |
| 7 | GetAsync returns 0 for missing scopes | PASS |
| 8 | Bump AFTER SaveChangesAsync (all handlers) | PASS |
| 9 | **KitchenStation CRUD missing KITCHEN bump** | **FAIL** |
| 10 | **UpdateConfigValue missing CONFIG bump** | **FAIL** |
| 11 | **UpdateItem missing KITCHEN bump on routing change** | **FAIL** |
| 12 | Spec §6 vs §17 matrix: KITCHEN note out of sync | **STALE** |
| 13 | Missing handler: BulkUpdateConfigValues | **NOT IMPL** |
| 14 | Missing handler: ToggleItemAvailability | **NOT IMPL** |
| 15 | Missing handlers: Role CRUD, Grant/Revoke permission | **NOT IMPL** |
| 16 | Missing handlers: DeleteStaffAccount | **NOT IMPL** |
| 17 | Handler names in spec vs code differ | **STALE** |
| 18 | Payment bump events undocumented in spec | **MISSING** |
| 19 | BomLine/UomConversion bump events undocumented | **MISSING** |
| 20 | KitchenStation UPDATE "Name only" not enforced | **LOW** |
| 21 | Extra Kitchen handlers undocumented | **MISSING** |

---

## 8. Critical Action Items

### Must fix (spec or code):

1. **KitchenStation CRUD**: Add `VersionScopes.Kitchen` bump to Create/Update/Delete handlers (or update spec if KITCHEN bump is intentionally omitted).  
   Files: `CreateKitchenStation.cs:104`, `UpdateKitchenStation.cs:106`, `DeleteKitchenStation.cs:70`

2. **UpdateConfigValue**: Add `versionService.BumpAsync(VersionScopes.Config, ...)` after SaveChangesAsync.  
   File: `UpdateConfigValue.cs:67`

3. **UpdateItem**: Add `VersionScopes.Kitchen` bump when `KitchenStationId` changes, OR update spec if the KITCHEN bump was removed intentionally.  
   File: `UpdateItem.cs:189`

4. **Spec §6 KITCHEN note**: Remove the line claiming StartCook/MarkReady/MarkDone/CancelOrderItem do not bump KITCHEN — code (and §17 matrix) correctly bumps them.

### Spec should add:

5. Add bump events for: Payment handlers (FLOOR_PLAN + PRICING), BomLine handlers (MENU), UomConversion handlers (MENU), extra Kitchen operational handlers.

6. Rename handler references in spec to match actual code names (SetAreaMenuCategories instead of AssignAreaMenuCategory/UnassignAreaMenuCategory, etc.)

### Code should add (future):

7. Implement ToggleItemAvailability handler.
8. Implement BulkUpdateConfigValues handler.
9. Implement Role CRUD handlers.
10. Implement GrantPermission / RevokePermission / SetRolePermissions handlers.
11. Implement DeleteStaffAccount handler.
