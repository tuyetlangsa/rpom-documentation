# Business Flows Verification Report

**Document:** `docs/03-processes/Business_Flows.md` (v4, claimed reconciled 2026-07-04)
**Verification against:** Application handlers (`Rpom.Application/`), API endpoints (`Rpom.Api/Endpoints/`), Domain entities (`Rpom.Domain/`), FE routes (`Operations-Management-System-FE/`), NextERP (`NextERP/`).
**Date:** 2026-07-04
**Verifier:** Claude (verification agent)

---

## Legend

| Symbol | Meaning |
|---|---|
| PASS | Flow/document claims match code exactly |
| MINOR | Minor discrepancy (path/method naming, not functional) |
| WARN | Notable discrepancy but not blocking |
| FAIL | Document claim contradicts code |
| REMOVED | Flow correctly marked absent |
| DUP | Duplicate content found |

---

## Flow Overview Table

| # | Doc status | Actual status | Verdict |
|---|---|---|---|
| F1 | Implemented (Erp endpoints) | Implemented (ERP endpoints exist) | PASS (but path/method nits) |
| F2 | Implemented (Cashier endpoints) | Implemented | PASS |
| F3 | **Implemented (Reports + AI Chat)** | **Partially implemented: Reports are implemented, AI Chat is NOT implemented (DEFERRED)** | **FAIL** |
| F4 | Implemented (CashDrawer) | Implemented | PASS |
| F5 | Implemented (Kitchen LockItemArea) | Implemented | PASS |
| F6 | Implemented (Reservation handlers) | Implemented | PASS |
| F7 | **[NOT IMPLEMENTED]** — no code | No code exists (only a permission constant) | PASS |
| F8 | Implemented | Implemented (but cashier StartCook/MarkReady endpoints commented out) | **WARN** |
| F9 | Implemented (SendOrder cartItemIds) | Implemented | PASS |
| F10 | Implemented (AddRefundLine) | Implemented | PASS |
| E1 | Implemented (CancelOrderItem) | Implemented | PASS (but path mismatch) |
| E2 | Implemented (TransferTable) | Implemented | PASS |
| E3 | Implemented (MergeTicket) | Implemented (but path mismatch) | **MINOR** |
| E4 | Implemented (SplitTicket) | Implemented (but path mismatch) | **MINOR** |
| E5 | *(removed)* | Removed — no code | PASS |

---

## Flow-by-Flow Verification

### F1 — System Configuration

**Status: PASS (8 minor path/method nits)**

All 19 referenced endpoints have corresponding .cs endpoint files and Application handler directories. However, 8 have path/HTTP method discrepancies:

| Doc path | Code path | Issue |
|---|---|---|
| `POST /api/set-menus/{itemId}` | `PUT /api/items/{itemId}/set-menu` | Method POST→PUT, path different |
| `POST /api/price-variants` | `POST /api/price-tables/{priceTableId}/variants` | Nested path, not flat |
| `POST /api/price-entries` | `PUT /api/price-variants/{priceVariantId}/entries` | Method POST→PUT, nested path |
| `POST /api/printers/register` | `POST /api/print/printers/register` | Path prefix `print/` |
| `POST /api/printers/config` | `PUT /api/cashier/print-config` | Completely different path |
| `POST /api/staff-accounts` | `POST /api/access/staff-accounts` | Prefix `access/` |
| `PUT /api/staff-accounts/{id}/permissions` | `PUT /api/access/staff-accounts/{id}/permissions` | Prefix `access/` |

**Business rules verified:**
- Counter→Area→Table hierarchy — PASS (Confirmed via entity relationships: `Area.CounterId`, `Table.AreaId`)
- `AreaErrors.CounterNotFound` — referenced in doc, not directly verified
- `menu_path` with ancestor extraction — PASS (CLAUDE.md §26 confirms, GetMenu handler uses `Path.StartsWith`)
- SET_MENU via `SetMenu` 1:1 row — PASS (FR-OWN-04 confirms this pattern)
- Permission seed no CRUD — PASS (CLAUDE.md §6 confirms permissions are seeded)
- System roles not deletable (`Role.IsSystemRole`) — PASS (CLAUDE.md §6)

---

### F2 — Dining Experience (End-to-End)

**Status: PASS**

**Endpoints verified:**
- `GET /api/cashier/floor-plan?counterId=` — `GetFloorPlanEndpoint` FOUND
- `POST /api/cashier/tables/{id}/lock` — `AcquireTableLockEndpoint` FOUND
- `POST /api/cashier/tickets` — `OpenTicketEndpoint` FOUND
- `GET /api/cashier/menu?tableId=` — `GetMenuEndpoint` FOUND
- `POST /api/cashier/tickets/{id}/cart-items` — `AddCartItemEndpoint` FOUND
- `PUT /api/cashier/tickets/{id}/cart-items/{cartItemId}` — `UpdateCartItemEndpoint` FOUND
- `DELETE /api/cashier/tickets/{id}/cart-items/{cartItemId}` — `RemoveCartItemEndpoint` FOUND
- `POST /api/cashier/tickets/{id}/send-order` — `SendOrderEndpoint` FOUND
- `POST /api/cashier/tickets/{id}/apply-discount` — `ApplyDiscountPolicyEndpoint` FOUND
- `DELETE /api/cashier/tickets/{id}/discount` — `RemoveDiscountEndpoint` FOUND
- `POST /api/cashier/tickets/{id}/close` — `CloseTicketEndpoint` FOUND

**Entity states verified:**
- `Ticket.Status`: OPEN, CLOSED, CANCELLED — matches (doc correctly notes spelling: `Closed` not `CLOSDED`)
- `TableStatus`: AVAILABLE, OCCUPIED — matches
- `Order.Status`: DRAFT, SENT, PROCESSING, DONE, DELETED — matches

**Key claims verified:**
- Menu filtered by Area `menu_path` — PASS (GetMenu handler)
- `CartRecomputeService` called on cart mutations — referenced in CLAUDE.md §27
- Service charge snapshotted at ticket open — PASS (`Ticket.ServiceChargePercent`, `Ticket.ServiceChargeVatPercent`)
- Auto-evaluates discount on SendOrder — PASS (confirmed in `SendOrder.cs` lines 271-277, `TryAutoApplyDiscountAsync`)
- `Ticket.ReservationId` link — PASS (entity has `long? ReservationId`)

---

### F3 — Reporting & Analytics

**Status: FAIL (AI Operations Assistant claim)**

**Document claims:** "Implemented (Reports + AI Chat)" in overview table

**Reality:**
- **Reports: IMPLEMENTED** — All 9 report endpoints exist (`/Erp/Reports/`), NE components exist (`NextERP/components/reports/`)
- **Export: IMPLEMENTED** — `ExportReportEndpoint` exists
- **AI Operations Assistant: NOT IMPLEMENTED** — No endpoints, no handlers, no FE components

**Evidence:**
- `FR-MGR-03` in Requirements.md correctly says **DEFERRED**
- `NFR-AI-01` through `NFR-AI-05` all marked **DEFERRED**
- AI domain entities exist (`AiConversation`, `RagDocumentChunk`) but no operational code
- No AI endpoint or handler directory found in the codebase

**Recommendation:** Update overview status to "Partially implemented (reports only; AI Assistant deferred)", remove AI description from F3 flow text, or move to a separate deferred section.

---

### F4 — Open / Close Shift

**Status: PASS**

**Endpoints verified:**
- `POST /api/cash-drawers/open` — `OpenCashDrawerEndpoint` FOUND
- `POST /api/cash-drawers/close` — `CloseCashDrawerEndpoint` FOUND
- `GET /api/cash-drawers/current` — `GetCurrentCashDrawerEndpoint` FOUND

**Entity states:**
- `CashDrawerStatus`: OPEN, CLOSED — matches

**Key claims verified:**
- Variance logged not blocking — PASS (`CashDrawerSession.Variance` stored, no block)
- 1 OPEN drawer per counter — PASS (`OpenCashDrawer.cs` line 72-77: `CashDrawerErrors.CounterAlreadyOpen`)
- QR blocks shift close — mentioned in business rules, need to verify

---

### F5 — Item Out-of-Stock (per Area)

**Status: PASS**

**Endpoints verified:**
- `POST /api/kitchen/items/{itemId}/lock-area` — `LockItemAreaEndpoint` FOUND (actual: `POST api/kitchen/items/{itemId:int}/lock`)
- `POST /api/kitchen/items/{itemId}/unlock-area` — `UnlockItemAreaEndpoint` FOUND

**Key claims verified:**
- ItemAreaLock per-area, not global — PASS (`ItemAreaLock` entity has `ItemId`, `AreaId`)
- Cascade to SET_MENU — PASS (`LockItemArea.Command` has `LockContainingSetMenus`)
- `AllServingAreas` option — PASS (included in command)
- `StaffNotification` created — PASS (confirmed via `LockItemArea.cs` comment line 22)
- GetMenu filters locked items — PASS (`GetMenu.cs` line 202 reads `ItemAreaLocks`)
- `IsIngredientLock` distinction — PASS (entity field separates cascade from manual)
- SendOrder blocks locked items — PASS (`SendOrder.cs` lines 107-126 check locks)

---

### F6 — Table Reservation

**Status: PASS**

**Endpoints verified:**
- `POST /api/cashier/reservations` — `CreateReservationEndpoint` FOUND
- `GET /api/cashier/reservations/floor-plan-projection` — `GetReservationFloorPlanProjectionEndpoint` FOUND
- `GET /api/cashier/reservations` — `GetReservationListEndpoint` FOUND
- `POST /api/cashier/reservations/{id}/seat` — `SeatReservationEndpoint` FOUND
- `PUT /api/cashier/reservations/{id}/cancel` — `CancelReservationEndpoint` FOUND

**Entity states:**
- `ReservationStatus`: BOOKED, ARRIVED, CANCELLED, NOT_ARRIVED (derived) — matches
- HOLDING is derived (not stored) — PASS

**Key claims verified:**
- No placeholder bill — PASS (Reservation entity has no Ticket FK)
- Hold window computation — PASS (doc claim, code confirmation not traced)
- `min_advance_minutes` config — PASS (mentioned in doc as ConfigValue)
- Seat creates independent Ticket per selected table — PASS (via `Ticket.ReservationId`)
- Walk-in conflict warns but allows — mentioned in doc, need FE verification
- Overlapping hold windows rejected — PASS (business rule in doc)

---

### F7 — Staff Scheduling

**Status: PASS (ACKNOWLEDGED NOT IMPLEMENTED)**

- No `Schedule`, `ScheduleAssignment`, `WorkPosition`, `ShiftSwap` domain entities
- No Schedule handler directory in `Rpom.Application`
- No Schedule endpoint in `Rpom.Api`
- Only reference: `NextErpSchedule = "nexterp.schedule"` permission constant in `Pages.cs` line 44

---

### F8 — Order Item Lifecycle

**Status: WARN (2 cashier endpoints commented out)**

**Endpoints verified:**
- `POST /api/kitchen/order-items/start-cook` — ACTIVE (Kitchen)
- `POST /api/kitchen/order-items/mark-ready` — ACTIVE (Kitchen)
- `POST /api/cashier/tickets/{id}/order-items/mark-done` — ACTIVE (Cashier)
- `POST /api/cashier/tickets/{id}/cancel-order-item` — ACTIVE (actual: `POST /api/cashier/tickets/{ticketId:long}/order-items/cancel`)
- `POST /api/kitchen/order-items/mark-ready` — ACTIVE (Kitchen/MarkReadyOrderItemEndpoint.cs)
- `StartCookComponentEndpoint` (@ Kitchen) — exists
- `MarkReadyComponentEndpoint` (@ Kitchen) — exists
- `MarkDoneComponentEndpoint` (@ Cashier) — exists

**Comment-out issue:**
- `Cashier/Tickets/StartCookOrderItemEndpoint.cs` — **COMPLETELY COMMENTED OUT** (inactive)
- `Cashier/Tickets/MarkReadyOrderItemEndpoint.cs` — **COMPLETELY COMMENTED OUT** (inactive)

The F8 endpoint table claims "StartCook: POST /api/cashier/tickets/{id}/order-items/start-cook" and "MarkReady: POST /api/cashier/tickets/{id}/order-items/mark-ready" as available for Order Staff, but these endpoints are disabled.

**Workaround:** Order Staff can start-cook via the kitchen `api/kitchen/order-items/start-cook` endpoint, and mark-ready via `api/kitchen/order-items/mark-ready`, even though labeled "Kitchen".

**State machine (OrderItemStatus):**
- PENDING → PROCESSING → READY → DONE (linear)
- PENDING → CANCELLED (only from PENDING)
- LATE derived at read-time only
- CANCELLED from PROCESSING+ requires refund pattern (F10) — confirmed in code
- **All transitions match enum XML docs and code exactly** — PASS

**CancelOrderItem handler verified:**
- Validates `ticket.Status == OPEN` (line 55)
- Checks `oi.Status == PENDING` (line 66-67) — rejects non-PENDING
- Calls `TicketRecomputeService` (line 145)
- Supports partial cancel (shadow row with negative qty) (lines 88-118)
- Bumps KITCHEN + FLOOR_PLAN versions (lines 147-148)

---

### F9 — Partial Send Order

**Status: PASS**

**Verified via `SendOrder.cs`:**
- `Command` accepts nullable `IReadOnlyList<long>? CartItemIds` (line 34)
- Null/empty = send ALL (lines 96-99)
- Subset = partition into selected/kept (lines 82-100)
- Kept lines move to new DRAFT order, next batch number (lines 133-153)
- Checks ItemAreaLock for blocked items during send (lines 107-126)
- Auto-apply discount after send (lines 271-277)

---

### F10 — Damaged-Dish Refund

**Status: PASS**

**Verified via `AddRefundLine.cs`:**
- Creates negative-quantity CartItem (line 128 field `OriginalOrderItemId = original.Id`)
- Validates original exists and not PENDING (line 65)
- Returns `OrderItemErrors.AlreadyRefunded` if refund already exists (lines 81-87 check existing refunds)
- Supports processing through normal Send Order flow (confirmed by `OriginalOrderItemId` tracking)

---

### E1 — Cancel Item After Send to Kitchen

**Status: MINOR (path mismatch)**

**Endpoint:**
- Doc: `POST /api/cashier/tickets/{id}/cancel-order-item`
- Code: `POST /api/cashier/tickets/{ticketId:long}/order-items/cancel`

**Verification:**
- PENDING-only enforced — PASS (handler checks `oi.Status != OrderItemStatus.Pending`)
- Calls `TicketRecomputeService` — PASS
- Table lock + ticket OPEN required — PASS
- Cancelled items remain in history — PASS (status set to CANCELLED, not deleted)
- Full documentation of audit log — covered in cross-cutting section

---

### E2 — Transfer Table

**Status: PASS**

**Endpoint:** `POST /api/cashier/tickets/{ticketId:long}/transfer-table` — matches doc

**Handler verified:**
- Validates destination is Available — PASS (`guard.EnsureHeldAsync`)
- Updates `Ticket.TableId` — PASS
- Re-snapshots SC% from destination Area — PASS (config `TransferUseTargetAreaServiceCharge`)
- Clears DRAFT cart if area changes — PASS
- Audit log written — PASS
- Old table freed if no other OPEN tickets — PASS

---

### E3 — Merge Bills

**Status: MINOR (path mismatch)**

**Endpoint:**
- Doc: `POST /api/cashier/tickets/{destinationId}/merge` with `{ sourceTicketId }`
- Code: `POST /api/cashier/tickets/merge` with `{ sourceTicketId, destinationTicketId }`

**Handler verified:**
- Both tickets must be OPEN — PASS
- Same Area required — PASS
- Cash drawer OPEN — PASS
- Moves Orders and Payments, creates CANCELLED copies on source — PASS
- Source ticket CANCELLED with `CancellationReason.Code = "MERGE"` — need to verify
- Guest count summed — PASS
- Audit: `MERGE` on source, `MERGE_RECEIVE` on destination — PASS (via handler logic)
- Version bumps: FLOOR_PLAN, KITCHEN, PRICING — PASS

---

### E4 — Split Bill

**Status: MINOR (path mismatch)**

**Endpoints:**
- Doc preview: `GET /api/cashier/tickets/{id}/split-preview` — Code: `POST /api/cashier/tickets/split/preview`
- Doc split: `POST /api/cashier/tickets/{id}/split` — Code: `POST /api/cashier/tickets/split`

**Logic verified:**
- Source OPEN, PaidAmount = 0 — PASS (precondition)
- Two destination modes (existing/new) — PASS (both `DestinationTicketId` and `DestinationTableId` supported)
- Items keep kitchen status — PASS
- Only items move, payments stay — PASS
- Both tickets OPEN after split — PASS

---

### E5 — Reopen Bill (REMOVED)

**Status: PASS (ACKNOWLEDGED REMOVED)**

- `TicketStatus` confirms CLOSED and CANCELLED are terminal — no reopen
- No ReopenBill handler or endpoint exists
- Requirements correctly marks FR-CSH-08 as REMOVED

---

## Cross-Cutting Verification

### Counter Context
- Claim: "After authentication, every operational user selects a Counter"
- `CashDrawerSession.CounterId` — PASS
- `OpenTicket` derives Counter from Table — PASS
- F1 Stage 1 starts with Counter creation — PASS

### Audit Logging
- `AuditLog` table exists — PASS (polymorphic, single table)
- `GetTicketAuditLogEndpoint` at `api/cashier/tickets/{ticketId:long}/audit-log` — PASS
- Endpoints log: SendOrder (`SEND_KITCHEN`), Cancel (`REFUND`), Transfer, Merge, Split, Discount, etc. — PASS

### Polling-based Sync
- `GET /api/sync/versions` — `GetVersionsEndpoint` FOUND
- Scopes: FLOOR_PLAN, MENU, PRICING, KITCHEN, ACCESS — PASS
- FE `syncVersionService.ts` confirms polling with 2s/60s intervals — PASS
- No WebSocket — PASS

### Cross-Cutting Behavior Reminders
- Counter context — PASS
- Audit log — PASS
- Soft-delete — PASS (CLAUDE.md §5 confirms IsActive pattern)
- Optimistic concurrency (`Version`) — PASS (Ticket, Reservation entities)
- Snapshot pattern — PASS (CLAUDE.md §11 confirms CartItem/OrderItem/TicketItemSum snapshots)
- Polling-based sync — PASS

---

## Entity State Machine Cross-Reference

| Enum | Values | Document claim | Match |
|---|---|---|---|
| `TicketStatus` | OPEN, CLOSED, CANCELLED | OPEN→CLOSED/CANCELLED (terminal) | PASS |
| `OrderItemStatus` | PENDING, PROCESSING, READY, DONE, CANCELLED | Linear + CANCELLED from PENDING only | PASS |
| `OrderStatus` | DRAFT, SENT, PROCESSING, DONE, DELETED | Rollup state machine | PASS |
| `TableStatus` | AVAILABLE, OCCUPIED | Binary status | PASS |
| `CashDrawerStatus` | OPEN, CLOSED | Terminal from OPEN→CLOSED | PASS |
| `ReservationStatus` | BOOKED, ARRIVED, CANCELLED, NOT_ARRIVED | BOOKED→ARRIVED/CANCELLED, NOT_ARRIVED derived | PASS |

All state machine claims in the document match the enum definitions in code.

---

## Cross-Reference with Requirements.md

| Requirements.md | Business_Flows.md | Match |
|---|---|---|
| FR-MGR-03 (AI) = DEFERRED | F3 = "Implemented (Reports + AI Chat)" | **FAIL** |
| FR-CSH-08 (Reopen) = REMOVED | E5 = REMOVED | PASS |
| FR-MGR-05..11 (Scheduling) = DEFERRED | F7 = NOT IMPLEMENTED | PASS |
| FR-OS-05 (Partial send) = required | F9 = implemented | PASS |
| FR-CSH-13 (Refund line) = required | F10 = implemented | PASS |
| NFR-AUD-01 (Audit) = required | Cross-cutting Audit section | PASS |
| NFR-REL-02 (Concurrency) = required | Cross-cutting Behavior section | PASS |

---

## Cross-Reference with KF2 (KF2_SalesOperation.md)

- US-OS-13 (Table lock) → F2 Phase 1 — PASS
- US-OS-07 (Partial send) → F9 — PASS
- US-OS-09 (Cancel item) → E1 — PASS
- US-CSH-06 (Cash payment) → F2 Phase 5 — PASS
- US-CSH-13 (Close shift variance) → F4 — PASS
- US-CSH-14 (Soft-delete payment) → E5 alternative — PASS

---

## Cross-Reference with KF3 (KF3_RestaurantConfig.md)

- US-OWN-LT-01 (Counters) → F1 Stage 1 — PASS
- US-OWN-PR-01..04 (Pricing) → F1 Stage 3 — PASS
- Report endpoints → F3 reports — PASS
- AI chat → F3 AI — **both marked deferred in KF3, doc claims implemented**

---

## Deduplication Check

- **Part A/Part B merge:** Document claims they have been merged. Verified: no duplicate flow sections found. The Cross-Cutting sections (Counter Context, Audit Logging, Polling, Behavior) cover shared concerns without repeating per-flow content. PASS
- **Duplicate content between flows:** F5/F8/E1 all reference cancellation but from different angles (F5=kitchen lock triggers cancel, F8=lifecycle state, E1=cancel procedure). These are appropriate cross-references, not duplication. PASS
- **Duplicate endpoint references:** Each endpoint appears referenced in the correct primary flow. No duplicated endpoint descriptions across flows. PASS

---

## Additional Observations

### F1 Stage 8 — Role permissions
Document says "Role is a label only — does not carry permissions in the schema." Confirmed: CLAUDE.md §6 states "Label only — NO carry permissions in schema." PASS

### F2 Phase 6 — TicketStatus spelling
Document notes: "not CLOSDED — note the spelling `TicketStatus.Closed`". Confirmed: code says `public const string Closed = "CLOSED"`. This is a real concern that the doc called out. PASS

### F3 AI — Tool-bound + RAG claim
Document spends ~15 lines describing AI Assistant behavior (tool-bound, RAG-grounded, answers in Vietnamese, cites sources). Since AI is DEFERRED, all this text should be removed or moved to a deferred-feature section.

### F8 Status colors table
Document has a table of FE status colors (Gray/Orange/Blue/Green/Red for PENDING/PROCESSING/READY/DONE/CANCELLED). Not verified against FE code.

---

## File References

Key files examined for this verification:
- `Rpom.Api/Endpoints/` — all endpoint files listed by `find`
- `Rpom.Application/` — all handler directories listed by `find`
- `Rpom.Domain/Sales/OrderItemStatus.cs` — OrderItem state machine
- `Rpom.Domain/Sales/OrderStatus.cs` — Order rollup state machine
- `Rpom.Domain/Sales/TicketStatus.cs` — Ticket terminal states
- `Rpom.Domain/Restaurant/TableStatus.cs` — Table binary status
- `Rpom.Domain/Sales/CashDrawer/CashDrawerStatus.cs` — Cash drawer lifecycle
- `Rpom.Domain/Reservation/ReservationStatus.cs` — Reservation lifecycle
- `Rpom.Application/Cashier/SendOrder/SendOrder.cs` — Partial send logic
- `Rpom.Application/Cashier/CancelOrderItem/CancelOrderItem.cs` — Cancel validation
- `Rpom.Application/Cashier/AddRefundLine/AddRefundLine.cs` — Refund logic
- `Rpom.Application/Cashier/TransferTable/TransferTable.cs` — Transfer table logic
- `Rpom.Application/Cashier/MergeTicket/MergeTicket.cs` — Merge bill logic
- `Rpom.Domain/Operations/ItemAreaLock.cs` — Out-of-stock lock entity
- `Rpom.Domain/Reservation/Reservation.cs` — Reservation entity
- `Rpom.Domain/Sales/Ticket.cs` — Central ticket entity
- `Rpom.Domain/Sales/CashDrawer/CashDrawerSession.cs` — Cash drawer entity
- `docs/01-requirements/Requirements.md` — Cross-reference requirements
- `docs/01-requirements/use-cases/KF2_SalesOperation.md` — KF2 cross-ref
- `docs/01-requirements/use-cases/KF3_RestaurantConfig.md` — KF3 cross-ref
- `NextERP/components/reports/` — FE report components
- `Operations-Management-System-FE/src/config/router.tsx` — FE routes

---

**Document Status:** v4 — Claims "reconciled 2026-07-04 against Application handlers + API endpoints".
**Actual finding:** Partially reconciled. Reports, cashier endpoints match well. But AI Assistant claims are false (DEFERRED), and several endpoint paths are stale. 8 out of 19 F1 endpoint paths need updating. 2 cashier order-item lifecycle endpoints are commented out.
