# RPOM Requirements -- TODO and Action Items

**Date:** 2026-07-04
**Source:** Verification of `docs/01-requirements/Requirements.md` v2 against code
**Priority levels:** P0 (blocking/critical gap), P1 (important gap), P2 (minor gap/enhancement)

---

## P0 -- Critical Gaps (must fix before release)

### 1. NFR-SEC-04: Manager authorization (re-login) for elevated operations
**Issue:** FR requires "sensitive operations (discount override, payment soft-delete) shall require manager authorization (re-login for elevated permission)." FE has re-auth UX (`CancelTicketModal` has `managerUsername`/`managerPassword` fields) but **no backend handler validates re-login credentials**. Standard permission checks alone do not satisfy the NFR.

**Evidence file:**
- FE mock: `Operations-Management-System-FE/src/components/CancelTicketModal/CancelTicketModal.tsx` (fields exist)
- No backend re-auth handler found in any handler

**Action:** Implement a `ManagerAuthorize` endpoint or middleware that re-validates manager credentials before allowing sensitive operations. Wire it into `CancelTicket`, `DeleteCashPayment`, and `ApplyDiscountPolicy` / `RemoveDiscount` flows.

---

### 2. FR-OWN-02: Service Charge fields not exposed via API
**Issue:** `Area.ServiceChargePercent` and `Area.ServiceChargeVatPercent` are defined on the entity and used by ticket recomputation, but **cannot be set or updated by any API endpoint**. CreateArea/UpdateArea commands do not accept these fields. Only the seeder populates them.

**Evidence files:**
- `Rpom.Domain/Restaurant/Area.cs` (fields exist)
- `Rpom.Application/Areas/CreateArea/CreateArea.cs` (command lacks SC fields)
- `Rpom.Application/Areas/UpdateArea/UpdateArea.cs` (command lacks SC fields)

**Action:** Add `ServiceChargePercent` and `ServiceChargeVatPercent` to both CreateArea and UpdateArea command records, endpoint request DTOs, and response projections. OR create a dedicated `SetAreaServiceCharge` handler.

---

### 3. FR-OS-07: CancelOrderItem lacks CancellationReasonId
**Issue:** When cancelling an individual PENDING item, the `CancelOrderItem.Command` has no `CancellationReasonId` parameter. The spec requires cancellation with a reason. `CancelTicket` (for whole tickets) does accept a reason, but `CancelOrderItem` does not.

**Evidence files:**
- `Rpom.Application/Cashier/CancelOrderItem/CancelOrderItem.cs` (Command record: `TicketId, IReadOnlyList<CancelLine> Lines` -- no reason field)
- `Rpom.Api/Endpoints/Cashier/Tickets/CancelOrderItemEndpoint.cs`

**Action:** Add `CancellationReasonId` (and optionally `CancellationNote`) to `CancelOrderItem.Command` and `CancelLine`. Validate the reason exists. Write it to the audit log.

---

## P1 -- Important Gaps (should fix for v1 completeness)

### 4. FR-OWN-10: Role CRUD not implemented
**Issue:** The spec says "let the Owner define roles (labels only)." Only `ListRoles` endpoint exists. No `CreateRole`, `UpdateRole`, or `DeleteRole` handlers/endpoints exist.

**Evidence files:**
- `Rpom.Application/Access/` -- only ListRoles
- `Rpom.Domain/Access/Role.cs` -- entity exists with all needed fields

**Action:** Implement CreateRole, UpdateRole, DeleteRole handlers and endpoints. Role remains label-only (no permission FK). Validate `IsSystemRole=true` roles cannot be deleted.

---

### 5. FR-OWN-12: Payment Method management endpoints missing
**Issue:** Payment methods (CASH/QR) are seeded only. The spec says "let the Owner configure payment methods (CASH / QR) -- enable/disable." No CRUD handler or endpoint exists for payment method management.

**Evidence files:**
- `Rpom.Domain/Sales/PaymentMethod.cs` (entity exists with IsActive)
- No handler directory in `Rpom.Application/`

**Action:** Implement List/Update/Toggle handlers and endpoints for PaymentMethod. Enable/disable should toggle `IsActive`.

---

### 6. FR-OS-01: No explicit LOCKED or RESERVED table status
**Issue:** The floor plan FR requires table statuses `AVAILABLE, OCCUPIED, LOCKED, derived RESERVED`. In code, only `AVAILABLE` and `OCCUPIED` are stored/returned. Lock info is in separate fields; reservation info is in a separate `ReservationBrief`. The status field is never set to `LOCKED` or `RESERVED`.

**Evidence files:**
- `Rpom.Domain/Restaurant/TableStatus.cs` (only Available, Occupied)
- `Rpom.Application/Cashier/GetFloorPlan/GetFloorPlan.cs` (status derived from ticket count only)

**Action:** Either (a) add LOCKED as a derived status when a table lock exists, and RESERVED when an upcoming reservation's hold window is active, OR (b) update spec to clarify that lock/reservation info is returned as separate fields rather than the Status enum. If (a), update `GetFloorPlan` to compute these.

---

### 7. FR-OS-03: No menu search endpoint
**Issue:** The FR requires "browsing or searching the menu" by name or code. No search endpoint exists under `api/cashier/menu`. The `GetMenu` handler only returns the full tree, no filter/search.

**Evidence:** `Rpom.Application/Cashier/GetMenu/GetMenu.cs` -- no search/filter parameter.

**Action:** Add a `GET /api/cashier/menu/search?q=` endpoint that searches items by name/code within the menu scope for a given table.

---

### 8. FR-KS-05: Late order derivation not implemented
**Issue:** Config key `kitchen.late_threshold_minutes` exists (seeded default: 15 min). `OrderItemStatus` comment says "LATE is DERIVED at read-time." But `GetKitchenOrders` handler never reads this config or computes late status.

**Evidence files:**
- `Rpom.Application/Configuration/ConfigCodes.cs` (key exists)
- `Rpom.Application/Kitchen/GetKitchenOrders/GetKitchenOrders.cs` (no late computation)
- `Rpom.Domain/Sales/OrderItemStatus.cs` (comment says derived, but not implemented)

**Action:** In `GetKitchenOrders`, read `kitchen.late_threshold_minutes` from `IConfigValueService`, compute elapsed time for PROCESSING items, and add an `IsLate` boolean or `LateMinutes` field to the item response.

---

### 9. NFR-SEC-05: No HTTPS enforcement in application code
**Issue:** `Program.cs` does not call `app.UseHttpsRedirection()` or configure HSTS.

**Evidence:** `Rpom.Api/Program.cs`

**Action:** Add `app.UseHttpsRedirection()` and optionally `app.UseHsts()` in production. Confirm that HTTPS is handled at the infrastructure/reverse-proxy level if not enforced in code.

---

## P2 -- Minor Gaps and Improvements

### 10. FR-OWN-15: Stock adjustment reason validation not enforced
**Issue:** Domain comment says reason is mandatory for ADJUST_IN/ADJUST_OUT, but `CreateStockMovement` FluentValidation does not enforce this.

**Evidence:** `Rpom.Application/Inventory/CreateStockMovement/CreateStockMovement.cs` (validator missing `.NotEmpty().When(movementType == ADJUST_IN/ADJUST_OUT)`)

**Action:** Add FluentValidation rule to require `Reason` when `MovementType` is ADJUST_IN or ADJUST_OUT.

---

### 11. FR-CSH-07: EInvoice capture handler not implemented
**Issue:** `EInvoice.cs` entity exists with all fields. Permission `EInvoiceIssue` is seeded. But no handler or endpoint captures the invoice data. The FR says "capture VAT invoice details stored in the EInvoice table" -- the store is implemented but the capture flow is not.

**Evidence files:**
- `Rpom.Domain/Sales/EInvoice.cs` (entity ready)
- No handler in `Rpom.Application/` for EInvoice creation

**Action:** Implement a `CaptureEInvoice` handler (POST endpoint) that validates and stores the customer VAT info against an OPEN ticket.

---

### 12. FR-OWN-02 minor: Service charge "before/after-tax calculation rule" not defined
**Issue:** The FR says "with its before/after-tax calculation rule." The entity only stores two percentages. There is no explicit "rule" field (e.g., `IsBeforeTax` boolean). The calculation logic is embedded in the recompute service.

**Action:** Either add an `IsBeforeTax` field to Area (and apply in TicketRecomputeService), or update the spec to remove the ambiguous "calculation rule" language.

---

### 13. NFR-SCL-01/02: No explicit scalability mechanisms
**Issue:** No distributed cache, message queue, or clustering. In-memory Quartz job store. Not blocking for v1 but should be documented as technical debt.

**Evidence:** `QuartzConfiguratorExtensions.cs` has commented-out `UsePersistentStore` with TODO comment.

**Action:** File as known tech debt. Document in architecture docs.

---

### 14. FR-OWN-16: ALLERGY code gap in CancellationReason comment
**Issue:** The FR spec lists 7 predefined codes including `ALLERGY`. The `CancellationReason.cs` entity comment lists only 6 codes and omits `ALLERGY`.

**Action:** Add ALLERGY to the domain entity comment to match the spec, or update the spec if the code is intentionally excluded.

---

### 15. FR-MGR-01: Live operational dashboard deferred, no workaround
**Issue:** FR-MGR-01 is marked DEFERRED but there is no workaround for daily operational monitoring besides running individual reports. Consider if a simplified "quick stats" view should be built.

**Action:** Document scope. Consider mini dashboard for v1.1.

---

## Summary of Count

| Priority | Count |
|---|---|
| P0 (critical) | 3 |
| P1 (important) | 6 |
| P2 (minor) | 6 |
| **Total** | **15** |

## Legend

- **P0:** Requirement is broken or security feature is missing -- blocks release readiness.
- **P1:** Significant functional gap in a user-facing feature -- should fix before v1 ships.
- **P2:** Minor gap, missing validation, or documentation inconsistency -- can defer to v1.x.
