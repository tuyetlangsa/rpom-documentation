# TODO-KF2 — KF2 Sales Operation: Action Items

**Generated:** 2026-07-04
**Source:** Cross-reference of KF2_SalesOperation.md v4 vs codebase (Rpom-backend)

---

## Priority: HIGH (doc-code mismatch that blocks FE/QA)

### H1. Fix KF2 routes for UC-KT-05 and UC-KT-06

**KF2 says:** `POST /api/cashier/tickets/{ticketId:long}/order-items/start-cook` and `POST /api/cashier/tickets/{ticketId:long}/order-items/mark-ready`

**Code has:**
- `POST api/kitchen/order-items/start-cook` (active, Kitchen persona)
- `POST api/kitchen/order-items/mark-ready` (active, Kitchen persona)
- `Cashier/Tickets/StartCookOrderItemEndpoint.cs` — **COMMENTED OUT**
- `Cashier/Tickets/MarkReadyOrderItemEndpoint.cs` — **COMMENTED OUT**

**Action:** Update KF2 §3 Kitchen Operations table to use routes `POST /api/kitchen/order-items/start-cook` and `POST /api/kitchen/order-items/mark-ready`. Remove `{ticketId}` from path (ticketId is derived internally from OrderItem).

**Owner:** BA (doc update)

### H2. Fix KF2 route for UC-MG-02 (Shift Report)

**KF2 says:** `GET /api/reports/shifts`

**Code has:** `GET api/reports/shift`

**Action:** Update KF2 route to `/api/reports/shift` (singular) or change endpoint to plural to match KF2.

**Owner:** BA (coordinate with BE if route change needed)

### H3. Fix KF2 query param for UC-KT-02

**KF2 says:** `GET /api/kitchen/menu?stationId=`

**Code has:** `GET api/kitchen/menu?areaId=` (the actual kitchen filter is `areaId`, not `stationId`)

**Action:** Update KF2 doc parameter name from `stationId` to `areaId`.

**Owner:** BA

---

## Priority: MEDIUM (cleanup / alignment)

### M1. Delete or un-comment dormant Cashier endpoint files

Two files are fully commented out:
- `/Users/tuyetlangsa/CapstoneProject/Rpom-backend/src/Rpom.Api/Endpoints/Cashier/Tickets/StartCookOrderItemEndpoint.cs`
- `/Users/tuyetlangsa/CapstoneProject/Rpom-backend/src/Rpom.Api/Endpoints/Cashier/Tickets/MarkReadyOrderItemEndpoint.cs`

These are dead code. Either:
- **Delete them** (recommended — Kitchen endpoint is the active one)
- **Or** add a comment at the top explaining why they are preserved (e.g., "retained for reference, superseded by Kitchen endpoints")

**Owner:** BE

### M2. Add KF2 §8 entities missing from the doc

Entities in code but not in KF2 §8 Domain Entities Summary:

| Entity | File | Why it matters |
|---|---|---|
| `CartItemDetail` | `Sales/CartItemDetail.cs` | Set-menu component/modifier picks in DRAFT — essential for FE cart rendering |
| `OrderItemDetail` | `Sales/OrderItemDetail.cs` | Set-menu component tracking with OWN kitchen lifecycle — critical for KDS |
| `TicketInvoiceLine` | `Sales/TicketInvoiceLine.cs` | Line-level invoice breakdown |
| `EInvoice` | `Sales/EInvoice.cs` | VAT invoice customer info (declared, no handler yet) |
| `Denomination` | `Sales/Denomination.cs` | Cash denomination master data for cash drawer |
| `ComponentType` | `Sales/ComponentType.cs` | MAIN_COMPONENT / MODIFIER enum |

**Action:** Add these to KF2 §8 table or reference Glossary §3 for full entity details.

**Owner:** BA

### M3. Add KF2 use cases for handler groups present in code

KF2 §3 is missing these use cases that are already implemented:

| Missing from KF2 | Handler | Endpoint | Suggested UC code |
|---|---|---|---|
| Set-menu component lifecycle (Kitchen) | `StartCookComponent`, `MarkReadyComponent` | `POST /api/kitchen/order-items/components/start-cook` and `/mark-ready` | UC-KT-10, UC-KT-11 |
| Ingredient lock/unlock | `LockIngredient`, `UnlockIngredient` | Kitchen endpoints | UC-KT-12, UC-KT-13 |
| Item area lock/unlock | `LockItemArea`, `UnlockItemArea` | `POST /api/kitchen/items/{itemId:int}/lock` + unlock | UC-KT-14, UC-KT-15 (expand KT-09) |
| Kitchen return/refund processing | `ProcessReturnItem`, `GetReturnIngredients` | `POST /api/kitchen/order-items/{orderItemId:long}/process-return` | UC-KT-16, UC-KT-17 |
| SePay webhook | `HandleSePayWebhook` | (Webhook, no public endpoint) | UC-SY-07 |
| GetCurrentCashDrawer | `GetCurrentCashDrawer` | `GET /api/cash-drawers/current` | UC-CD-02 |

**Action:** Add these to KF2 §3 Use Cases Catalog or document separately.

**Owner:** BA

---

## Priority: LOW (documentation refinement)

### L1. Update permission code names in KF2 §4

KF2 lists `ticket:apply_discount` permission mapped to `POST .../apply-discount`. Code uses `Permissions.OrderSendKitchen` for both `send-order` and `discount-policy` endpoints.

**Action:** Update KF2 permission table to reflect that `ticket:apply_discount` maps to code constant `OrderSendKitchen`.

**Owner:** BA

### L2. Remove stale notes about US-GST-01 Guest Self-Order

KF2 §7 already documents "Guest Self-Order (QR-based full ordering) — NOT implemented." However, KF2 §2.7 still lists Guest user stories. Consider whether Customer Display (read-only) needs its own US-ID prefix to distinguish it from true self-order.

**Action:** Review if Customer Display read-only use case warrants a dedicated UC code. No action if current doc note suffices.

**Owner:** BA

### L3. Verify `withTags` convention in KF2

KF2 §5 Subsystem URL Mapping references `Pages.cs`. Code endpoints use `.WithTags("<Aggregate>")` (e.g., "Tickets", "Kitchen", "Payments"). The `Pages.cs` reference appears outdated.

**Action:** Update KF2 §5 to reference API endpoint tags instead of (or in addition to) Pages.cs.

**Owner:** BA

---

## Priority: DEFERRED (confirmed not implemented)

### D1. Guest Self-Order (QR-based full ordering)

**Status:** NOT IMPLEMENTED — documented in KF2 §7 Open Items

**Evidence:** Customer Display (table-mounted, read-only) exists at `Endpoints/Guest/CustomerDisplay`. No add-to-cart or send-to-kitchen endpoints for guest role.

**Recommendation:** Keep as deferred. Move to v2 backlog.

### D2. VAT Invoice / E-Invoice

**Status:** NOT IMPLEMENTED — entity exists (`Rpom.Domain/Sales/EInvoice.cs`), permission declared (`e_invoice:issue`), but no handler or endpoint

**Evidence:** `EInvoice.cs` defines customer info fields (CustomerName, CustomerTaxCode, CustomerAddress, CustomerEmail). Cashier can input info (via `TicketInvoice` snapshot at close time) but no formal e-invoice integration with tax authority.

**Recommendation:** Keep as deferred. CloseTicket already snapshots full invoice data into `TicketInvoice` — e-invoice integration can read from that.

### D3. Preparation time / SLA alert threshold

**Status:** PARTIALLY IMPLEMENTED — timestamps exist (`StartCookAt`, `ReadyAt`, `DoneAt`), `Order.IsLate` derived on read via `GetKitchenOrders`. No cron job or push alert.

**Recommendation:** Document current state in KF2 §7. SLA threshold logic can be added when real-time notification system is implemented.

---

## Summary of Action Items

| ID | Severity | Action | Owner |
|---|---|---|---|
| H1 | HIGH | Fix KT-05, KT-06 routes in KF2 doc | BA |
| H2 | HIGH | Fix MG-02 route (shift vs shifts) | BA |
| H3 | HIGH | Fix KT-02 query param (stationId -> areaId) | BA |
| M1 | MEDIUM | Delete commented-out Cashier endpoint files | BE |
| M2 | MEDIUM | Add missing entities to KF2 §8 | BA |
| M3 | MEDIUM | Add missing UC codes for existing features | BA |
| L1 | LOW | Update KF2 §4 permission mapping for apply_discount | BA |
| L2 | LOW | Review Guest Customer Display US prefix | BA |
| L3 | LOW | Update KF2 §5 URL mapping reference | BA |
| D1 | DEFERRED | Guest Self-Order — keep deferred | BA |
| D2 | DEFERRED | VAT E-Invoice — keep deferred | BA |
| D3 | DEFERRED | SLA alerts — document current partial state | BA |
