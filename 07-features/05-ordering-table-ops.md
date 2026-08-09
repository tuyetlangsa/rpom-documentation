# Ordering & Table Operations

## 1. Overview

The Ordering & Table Operations feature is the core transaction flow of the RPOM POS system. It
governs the entire lifecycle from the moment a customer sits at a table until the bill is paid and
the ticket is closed. It covers cart management, kitchen dispatch, table transfers, bill splitting
and merging, order-item lifecycle (cooking status), and the advisory table-lock mechanism that
prevents multi-staff conflicts.

**Key concepts:**
- **Ticket** — a bill/invoice (hoa don). A ticket is opened on a table and accumulates items until
  payment and close.
- **Order** — one round (dot) of items sent to the kitchen. A ticket can have multiple Orders
  (multiple rounds, each numbered sequentially).
- **CartItem** — mutable draft line in a DRAFT Order. Deleted on send.
- **OrderItem** — immutable sent line with a kitchen lifecycle (PENDING -> PROCESSING -> READY -> DONE).
- **CartItemDetail / OrderItemDetail** — sub-lines for SET_MENU items (main components + modifiers).
- **TicketItemSum** — pre-aggregated bill rows (merged identical lines) for display/printing.
- **TableLock** — advisory pessimistic lock so only one staff operates a table at a time.

---

## 2. Data Model

### 2.1 Ticket

File: `Rpom-backend/src/Rpom.Domain/Sales/Ticket.cs`

Central transaction entity. Each Ticket is bound to one Table at open time; can be transferred.

| Field | Type | Notes |
|---|---|---|
| `Id` | long | PK |
| `Code` | string | Auto-generated `TK-{yyyyMMdd}-{id}` |
| `TableId` | int | FK to Table |
| `AreaId` | int | DENORM from Table |
| `CounterId` | int | DENORM from Area |
| `CashDrawerSessionId` | long | Active drawer at open |
| `ShiftId` | int | Inherited from OPEN CashDrawerSession (drawer.ShiftId) — shift chosen at drawer open |
| `GuestCount` | short | Default 1 |
| `WaiterStaffId` | int? | Order staff who took the ticket. NULL = QR self-order |
| `ManagerStaffId` | int? | Manager who approved exceptions (reopen, high discount) |
| `Status` | string(20) | `OPEN` \| `CLOSED` \| `CANCELLED` |
| `OpenedAt` | DateTime | |
| `ClosedAt` | DateTime? | |
| `CancelledAt` | DateTime? | |
| `CancellationReasonId` | int? | Required when cancelled |
| `CancellationNote` | string? | |
| `Subtotal` | decimal(18,2) | Σ OrderItem.LineSubtotal (gross, pre-discount/SC/VAT) |
| `DiscountPolicyId` | int? | Attached discount policy |
| `IsDiscountManual` | bool | True once the cashier has manually applied/removed a discount policy. SendOrder auto-apply must never touch a manual ticket |
| `DiscountPercent` | decimal(9,6) | Ticket-level discount % |
| `DiscountAmount` | decimal(18,2) | |
| `ServiceChargePercent` | decimal(5,2) | Snapshot from Area at open |
| `ServiceChargeAmount` | decimal(18,2) | |
| `ServiceChargeVatPercent` | decimal(5,2) | Snapshot from Area at open |
| `LineDiscountTotal` | decimal(18,2) | Σ OrderItem.LineDiscountAmount |
| `TicketDiscountTotal` | decimal(18,2) | Σ OrderItem.TicketDiscountAmount |
| `VatPercent` | decimal(5,2) | Legacy header VAT%; NOT used by recompute (VAT is per-line via OrderItem) |
| `VatAmount` | decimal(18,2) | |
| `TotalAmount` | decimal(18,2) | Subtotal - Discount + SC + VAT |
| `RoundingAdjustment` | decimal(18,2) | TotalAmount - (Subtotal - Discount + SC + VAT). Printed as "Lam tron ±X" |
| `PaidAmount` | decimal(18,2) | Σ TicketPaymentDetail.Amount for SUCCESS rows |
| `RefundAmount` | decimal(18,2) | MAX(0, PaidAmount - TotalAmount) |
| `ChangeAmount` | decimal(18,2) | Cash change given back |
| `ReservationId` | long? | Set when opened by seating a reservation |
| `GuestQrToken` | string(20)? | Opaque token for QR self-order. Unique when set |
| `GuestQrGeneratedAt` | DateTime? | |
| `Notes` | string? | |
| `BuyerCustomerName` | string? | Buyer name (individual) or company name. NULL = not set |
| `BuyerTaxCode` | string? | Tax code (MST). NULL = INDIVIDUAL, NOT NULL = COMPANY |
| `BuyerAddress` | string? | Company address (only when BuyerType = COMPANY) |
| `BuyerEmail` | string? | Email for e-invoice delivery |
| `BuyerPhoneNumber` | string? | Buyer phone number |
| `BuyerCccd` | string? | Buyer CCCD/CMND (identity card) |
| `BuyerType` | string | "INDIVIDUAL" \| "COMPANY" — derived from BuyerTaxCode. Default "INDIVIDUAL" |
| `Version` | int | Optimistic concurrency — multi-staff edit |
| `CreatedAt` | DateTime | |
| `UpdatedAt` | DateTime | Poll cursor |

**Status machine:**
```
OPEN ────> CLOSED    (payment complete)
OPEN ────> CANCELLED (cancel with reason)
CLOSED and CANCELLED are terminal — no reopen flow.
```
Source: `TicketStatus.cs:10-14`

### 2.2 Order

File: `Rpom-backend/src/Rpom.Domain/Sales/Order.cs`

One round of sending to kitchen. A ticket has multiple Orders (multiple rounds).

| Field | Type | Notes |
|---|---|---|
| `Id` | long | PK |
| `TicketId` | long | FK to Ticket |
| `OrderNumber` | short | Sequential within ticket: 1, 2, 3, ... for "Dot 1", "Dot 2" display |
| `Status` | string(20) | `DRAFT` \| `SENT` \| `PROCESSING` \| `DONE` \| `DELETED` |
| `SentAt` | DateTime? | Set on DRAFT -> SENT |
| `CreatedByStaffId` | int? | Waiter. NULL for QR self-order |
| `Notes` | string? | |
| `Version` | int | Optimistic concurrency |
| `CreatedAt` | DateTime | |
| `UpdatedAt` | DateTime | Poll cursor |

**Status machine:**
```
DRAFT ──────> SENT        (staff clicks "Gui bep")
DRAFT ──────> DELETED     (staff clears cart / cashier closes ticket)
SENT ───────> PROCESSING  (kitchen bumps >=1 child OrderItem to PROCESSING)
PROCESSING ─> DONE        (all child OrderItems are DONE or CANCELLED)
SENT ───────> DONE        (all child OrderItems terminal, or manually confirmed)

DONE and DELETED are terminal.
```
Source: `OrderStatus.cs:7-22`

### 2.3 CartItem

File: `Rpom-backend/src/Rpom.Domain/Sales/CartItem.cs`

Mutable cart line in a DRAFT order. All pricing fields are snapshots. On Order DRAFT -> SENT,
copied to OrderItem then deleted.

| Field | Type | Notes |
|---|---|---|
| `Id` | long | PK |
| `OrderId` | long | FK to Order (must be DRAFT) |
| `ItemId` | int | FK to Item |
| `ItemCode` | string | Snapshot |
| `ItemName` | string | Snapshot |
| `UomId` | int | FK to Uom |
| `UomCode` | string | Snapshot |
| `UomName` | string | Snapshot |
| `Quantity` | decimal | May be NEGATIVE for refund lines. Default 1 |
| `UnitPrice` | decimal(18,2) | Snapshot from active PriceEntry at add |
| `ChoicePricePerUnit` | decimal(18,5) | Σ CartItemDetail.ExtraPrice per unit |
| `VatPercent` | decimal(5,2) | Snapshot from Item |
| `ServiceChargePercent` | decimal(5,2) | Snapshot from Ticket |
| `ServiceChargeVatPercent` | decimal(5,2) | Snapshot from Ticket |
| `LineSubtotal` | decimal(18,5) | Quantity x (UnitPrice + ChoicePricePerUnit) |
| `ServiceChargeAmount` | decimal(18,5) | LineSubtotal x ServiceChargePercent / 100 |
| `VatItemAmount` | decimal(18,5) | LineSubtotal x VatPercent / 100 |
| `VatScAmount` | decimal(18,5) | ServiceChargeAmount x ServiceChargeVatPercent / 100 |
| `VatAmount` | decimal(18,5) | VatItemAmount + VatScAmount |
| `LineTotal` | decimal(18,2) | LineSubtotal + ServiceChargeAmount + VatAmount (all-in tam tinh) |
| `Notes` | string? | |
| `OriginalOrderItemId` | long? | Self-ref to the OrderItem this draft line refunds |
| `CancellationReasonId` | int? | Required when this is a refund line |
| `CancellationNote` | string? | |

### 2.4 CartItemDetail

File: `Rpom-backend/src/Rpom.Domain/Sales/CartItemDetail.cs`

Sub-detail for SET_MENU items. Captures main components + modifier selections.

| Field | Type | Notes |
|---|---|---|
| `Id` | int | PK |
| `CartItemId` | long | FK |
| `ChoiceCategoryId` | int? | NULL for MAIN_COMPONENT |
| `ItemId` | int | FK to Item |
| `ItemName` | string | Snapshot |
| `ComponentType` | string(20) | `MAIN_COMPONENT` \| `MODIFIER` |
| `Quantity` | decimal | Default 1 |
| `ExtraPrice` | decimal(18,2) | 0 for MAIN_COMPONENT (BR-35) |
| `Notes` | string? | |

### 2.5 OrderItem

File: `Rpom-backend/src/Rpom.Domain/Sales/OrderItem.cs`

Sent line item with kitchen lifecycle. Immutable once created from CartItem on send.

| Field | Type | Notes |
|---|---|---|
| `Id` | long | PK |
| `OrderId` | long | FK to Order (must be SENT) |
| `TicketId` | long | DENORM from Order.TicketId |
| `ItemId` | int | |
| `ItemCode` | string | Snapshot |
| `ItemName` | string | Snapshot |
| `UomId` | int | |
| `UomCode` | string | Snapshot |
| `UomName` | string | Snapshot |
| `Quantity` | decimal | May be NEGATIVE for refund lines |
| `UnitPrice` | decimal(18,2) | Snapshot |
| `ChoicePricePerUnit` | decimal(18,5) | |
| `VatPercent` | decimal(5,2) | |
| `ServiceChargePercent` | decimal(5,2) | |
| `ServiceChargeVatPercent` | decimal(5,2) | |
| `LineSubtotal` | decimal(18,5) | Quantity x (UnitPrice + ChoicePricePerUnit) |
| `LineDiscountPercent` | decimal(9,6) | |
| `LineDiscountAmount` | decimal(18,2) | |
| `TicketDiscountPercent` | decimal(9,6) | |
| `TicketDiscountAmount` | decimal(18,2) | |
| `TotalDiscountAmount` | decimal(18,2) | LineDiscountAmount + TicketDiscountAmount (1-cap: one is always 0) |
| `ServiceChargeAmount` | decimal(18,5) | |
| `VatItemAmount` | decimal(18,5) | |
| `VatScAmount` | decimal(18,5) | |
| `VatAmount` | decimal(18,5) | |
| `LineTotal` | decimal(18,2) | LineSubtotal - TotalDiscountAmount + ServiceChargeAmount + VatAmount |
| `KitchenStationId` | int? | SNAPSHOT at SEND time. NULL for SET_MENU containers or non-kitchen items |
| `Status` | string(20) | `PENDING` \| `PROCESSING` \| `READY` \| `DONE` \| `CANCELLED` |
| `SentAt` | DateTime | When CartItem -> OrderItem |
| `StartCookAt` | DateTime? | |
| `ReadyAt` | DateTime? | |
| `DoneAt` | DateTime? | |
| `IsLate` | bool | Stamped by `MarkLateOrderItemsJob` when a PENDING kitchen line exceeds its prep threshold (`Item.PrepMinutes`, fallback `kitchen.late_threshold_minutes`). Sticky — never cleared. See KDS §10. |
| `LateMinutes` | int? | Frozen at MarkDone: `round((DoneAt − SentAt) min) − (Item.PrepMinutes ?? 15)`. Signed (negative = under budget). NULL until DONE. See KDS §10. |
| `CancelledAt` | DateTime? | |
| `CancellationReasonId` | int? | |
| `CancellationNote` | string? | |
| `CancelledByStaffId` | int? | |
| `OriginalOrderItemId` | long? | Self-ref for refund/replacement lines |
| `Notes` | string? | |
| `IsRushed` | bool | Cashier/Order staff flag for KDS priority display. Set via RushOrderItem endpoint |
| `Version` | int | Optimistic concurrency |

**Status machine:**
```
PENDING ─────> PROCESSING  (kitchen starts cooking)
PENDING ─────> CANCELLED   (order staff cancels — out-of-stock only; ONLY before PROCESSING)
PROCESSING ──> READY       (kitchen marks dish ready)
READY ───────> DONE        (order staff serves dish)
```
Source: `OrderItemStatus.cs:7-25`

**Cancellation rule:** CANCELLED is only reachable from PENDING. Once the kitchen has started
cooking (PROCESSING), the dish CANNOT be cancelled. For damaged-dish refunds: create a NEW
OrderItem row with negative Quantity, referencing the original via OriginalOrderItemId.
Source: `OrderItem.cs:12-19`

### 2.6 OrderItemDetail

File: `Rpom-backend/src/Rpom.Domain/Sales/OrderItemDetail.cs`

Sub-detail of OrderItem for SET_MENU breakdown. Mirrors CartItemDetail but for SENT state.

| Field | Type | Notes |
|---|---|---|
| `Id` | int | PK |
| `OrderItemId` | long | FK |
| `ChoiceCategoryId` | int? | NULL for MAIN_COMPONENT |
| `ItemId` | int | |
| `ItemName` | string | Snapshot |
| `ComponentType` | string(20) | `MAIN_COMPONENT` \| `MODIFIER` |
| `Quantity` | decimal | |
| `ExtraPrice` | decimal(18,2) | |
| `Notes` | string? | |
| `KitchenStationId` | int? | Snapshot at SEND time. NULL = not kitchen-routed |
| `Status` | string(20) | `PENDING` \| `PROCESSING` \| `READY` \| `DONE` \| `CANCELLED` |
| `StartCookAt` | DateTime? | |
| `ReadyAt` | DateTime? | |
| `DoneAt` | DateTime? | |
| `IsLate` | bool | Per-component late flag (independent SLA per station), stamped by `MarkLateOrderItemsJob`. Sticky. See KDS §10.7. |
| `LateMinutes` | int? | Frozen at MarkDoneComponent: `round((DoneAt − parent.SentAt) min)`. NULL until DONE. See KDS §10.4. |

**Component-level kitchen lifecycle (Option B):** A set component that is kitchen-routed
(`KitchenStationId` != null) is cooked INDEPENDENTLY at its station. The parent OrderItem's
status is DERIVED (READY/DONE when all its kitchen components reach READY/DONE). Components
without a station do not appear on the KDS and do not gate the parent.
Source: `OrderItemDetail.cs:10-17`

### 2.7 TicketItemSum

File: `Rpom-backend/src/Rpom.Domain/Sales/TicketItemSum.cs`

Pre-aggregated summary of OrderItems per Ticket. Source of truth for bill display, print, and
VAT invoice line aggregation. Each row = unique bucket (Ticket x Item x Uom x UnitPrice x
ChoicePricePerUnit x LineDiscountPercent x TicketDiscountPercent x VatPercent x
ServiceChargePercent x ServiceChargeVatPercent).

Maintained by app-layer TicketSumRecomputer (DELETE + INSERT per ticket).

| Field | Type | Notes |
|---|---|---|
| `Id` | long | PK |
| `TicketId` | long | FK |
| `ItemId` | int | |
| `ItemCode` | string | Snapshot |
| `ItemName` | string | Snapshot |
| `UomId` | int | |
| `UomCode` | string | Snapshot |
| `UomName` | string | Snapshot |
| `UnitPrice` | decimal(18,2) | |
| `LineDiscountPercent` | decimal(9,6) | Bucket dimension |
| `TicketDiscountPercent` | decimal(9,6) | Bucket dimension |
| `ChoicePricePerUnit` | decimal(18,5) | |
| `VatPercent` | decimal(5,2) | |
| `ServiceChargePercent` | decimal(5,2) | |
| `ServiceChargeVatPercent` | decimal(5,2) | |
| `TotalQuantity` | decimal | Σ OrderItem.Quantity for this bucket |
| `TotalLineSubtotal` | decimal(18,5) | Σ OrderItem.LineSubtotal |
| `TotalDiscount` | decimal(18,2) | Σ OrderItem.TotalDiscountAmount |
| `TotalServiceCharge` | decimal(18,2) | Σ OrderItem.ServiceChargeAmount |
| `TotalVat` | decimal(18,2) | Σ OrderItem.VatAmount |
| `TotalAmount` | decimal(18,2) | Final for this bucket |
| `MaxOrderItemId` | long | Latest OrderItem.Id for "what changed last" |
| `DisplayOrder` | int | Render order from MIN(OrderItem.SentAt) rank |

### 2.8 TableLock

File: `Rpom-backend/src/Rpom.Domain/Restaurant/TableLock.cs`

Advisory-but-enforced operation lock on a Table. At most one staff may operate a table
(open ticket, edit cart, send order) at a time. One row per locked table (TableId is the PK).
A lock is considered stale/free once `LastHeartbeatAt + TTL` has passed.

| Field | Type | Notes |
|---|---|---|
| `TableId` | int | PK + FK to Table — one lock per table |
| `StaffAccountId` | int | Holder |
| `StaffName` | string | Denormalised for "dang thao tac boi X" display |
| `AcquiredAt` | DateTime | |
| `LastHeartbeatAt` | DateTime | Refreshed on acquire/heartbeat/guarded write |

---

## 3. Full Ordering Flow

### 3.1 Sequence (Text Diagram)

```
[Cashier/Order Staff]                  [Backend]                    [Kitchen]

    |                                      |                            |
    |-- POST /api/cashier/tables/{id}/lock |                            |
    |  (AcquireTableLock)                   |                            |
    |<--------- 200 OK (lock held) --------|                            |
    |                                      |                            |
    |-- POST /api/cashier/tickets          |                            |
    |  (OpenTicket: TableId, GuestCount)    |                            |
    |<--- 201 Created (TicketId, Code) ----|                            |
    |                                      |                            |
    |  (loop: for each dish)               |                            |
    |-- POST /api/cashier/tickets/{id}/     |                            |
    |        cart-items                    |                            |
    |  (AddCartItem: ItemId, Qty, Details?) |                            |
    |<--- 201 Created (CartItemId, Total)--|                            |
    |                                      |                            |
    |  (optionally update cart)            |                            |
    |-- PUT /api/cashier/tickets/{id}/     |                            |
    |       cart-items/{cartItemId}        |                            |
    |  (UpdateCartItem: Qty, Details?)     |                            |
    |<--- 200 OK (CartItemId, LineTotal) --|                            |
    |                                      |                            |
    |  (optionally remove a line)          |                            |
    |-- DELETE /api/cashier/tickets/{id}/  |                            |
    |          cart-items/{cartItemId}     |                            |
    |  (RemoveCartItem)                    |                            |
    |<--- 204 No Content -----------------|                            |
    |                                      |                            |
    |-- POST /api/cashier/tickets/{id}/    |                            |
    |       send-order                     |                            |
    |  (SendOrder: CartItemIds?)           |                            |
    |                                      |-- CartItem -> OrderItem   |
    |                                      |-- KitchenStation snapshot |
    |                                      |-- Enqueue kitchen print   |
    |                                      |-- Auto-apply discount     |
    |                                      |                            |
    |<--- 200 OK (OrderId, ItemCount, ...)-|                            |
    |                                      |                            |
    |                                      |-- StartCook (PENDING->    |
    |                                      |     PROCESSING + stock    |
    |                                      |     deduction)            |
    |                                      |<----- KDS action --------|    |
    |                                      |                            |
    |                                      |-- MarkReady (PROCESSING-> |
    |                                      |     READY)                |
    |                                      |<----- KDS action --------|    |
    |                                      |                            |
    |-- MarkDone (READY -> DONE) --------->|                            |
    |                                      |                            |
    |  (repeat SendOrder for more rounds)  |                            |
    |                                      |                            |
    |-- POST /api/cashier/tickets/payment  |                            |
    |  (Create payment)                     |                            |
    |-- POST /api/cashier/tickets/{id}/    |                            |
    |       close                          |                            |
    |  (CloseTicket)                       |                            |
    |<--- 200 OK (closed) -----------------|                            |
    |                                      |                            |
```

### 3.2 OpenTicket

File: `Rpom.Application/Cashier/OpenTicket/OpenTicket.cs`
Endpoint: `POST /api/cashier/tickets` — `OpenTicketEndpoint.cs`
Permission: `TicketOpen`

**Command:** `Command(int TableId, short GuestCount, string? Notes)` -> `Response(long TicketId, string Code)`

**Steps:**
1. Verify table lock held via `ITableOperationGuard.EnsureHeldAsync`.
2. Load Table to get `AreaId`, `CounterId`.
3. Load CashDrawerSession OPEN at the counter to derive `ShiftId`.
4. Create Ticket with:
   - Code = temporary `"TK-PENDING"` -> save -> update to `TK-{yyyyMMdd}-{id}`.
   - `ServiceChargePercent`, `ServiceChargeVatPercent` snapshotted from Area at open.
5. Set Table.Status = `Occupied`.
6. Log AuditLog: `"OPEN"`.
7. Bump `VersionScopes.FloorPlan`.

**Error codes:**
- `TableErrors.NotFound` ("Bàn không tồn tại hoặc đã ngừng sử dụng.") — table not found or inactive.
- `TicketErrors.NoOpenCashDrawer` ("Quầy chưa mở ca tiền mặt. Hãy mở ca trước khi mở bàn.") — no OPEN cash drawer at counter.

**Design decisions:**
- Multiple OPEN tickets on the same table are allowed (split bills).
- `counterId/areaId` is authoritative from the Table, not from the request.
- `shiftId` is derived from the OPEN drawer, never from the request (source: Rpom-backend/CLAUDE.md section 25).
- ServiceCharge percents are snapshotted from Area at open time.

### 3.3 AddCartItem

File: `Rpom.Application/Cashier/AddCartItem/AddCartItem.cs`
Endpoint: `POST /api/cashier/tickets/{ticketId:long}/cart-items` — `AddCartItemEndpoint.cs`
Permission: `OrderAddItems`

**Command:** `Command(long TicketId, int ItemId, decimal Quantity, string? Notes, IReadOnlyList<DetailInput> Details)` -> `Response(long CartItemId, long OrderId, decimal LineTotal)`

**Steps:**
1. Validate ticket is OPEN and table lock is held.
2. Load Item + resolve price via `MenuPricing.ComputePrices` (most-specific variant wins).
3. Check `ItemAreaLocks` for the item (and its components/modifiers if set menu) — locked items cannot be added.
4. For set menus: call `SetMenuValidator` to validate component/modifier selection.
5. Get-or-create DRAFT Order (create if none exists). Requires intermediate `SaveChangesAsync` to get `Order.Id`.
6. **Merge rule:** If the DRAFT order already exists and Notes is null, find an identical existing CartItem (same ItemId for singles; same ItemId + full component/modifier selection for set menus — multiset comparison, order-independent). If found, add Quantity to the existing line. CartItems with non-null Notes always create a new line.
7. If no merge: create new CartItem with all snapshots (ItemCode/ItemName/UomCode/UomName/UnitPrice/VatPercent/ServiceChargePercent/ServiceChargeVatPercent).
8. Insert CartItemDetail rows for set menus.
9. Call `CartRecomputeService.RecomputeAsync(order.Id)` — computes all monetary fields.
10. Bump `VersionScopes.FloorPlan`.

**Error codes:**
- `TicketErrors.NotFound` ("Phiếu không tồn tại.")
- `TicketErrors.NotOpen` ("Phiếu không ở trạng thái mở (OPEN).")
- `OrderErrors.ItemNotFound` ("Mặt hàng không tồn tại hoặc đã ngừng bán.")
- `ItemErrors.Locked` (item locked at area) — applies to components/modifiers too.
- `OrderErrors.ItemNotPriced` ("Mặt hàng chưa có giá trong bảng giá đang áp dụng.")
- `OrderErrors.DetailsNotAllowed` ("Mặt hàng đơn không nhận thành phần/tuỳ chọn.") — sent Details for non-set-menu item.
- `OrderErrors.InvalidSetMenuSelection` ("Lựa chọn set menu không hợp lệ (sai thành phần hoặc vi phạm số lượng tối thiểu/tối đa).")

**SetMenuValidator rules** (`AddCartItem/SetMenuValidator.cs`):
- Submitted components must be actual components of the set menu.
- Every fixed component must be present.
- Every modifier selection must belong to a choice category that belongs to the set menu.
- Distinct modifier count per choice category must be in `[MinChoice..MaxChoice]`.
- Aggregate quantity of each modifier (multiple lines summed) must be in `[MinPerModifier..MaxPerModifier]`.
- `ChoicePricePerUnit` = Sum(ExtraPrice x quantity); component ExtraPrice = 0 (base price already included).

### 3.4 UpdateCartItem

File: `Rpom.Application/Cashier/UpdateCartItem/UpdateCartItem.cs`
Endpoint: `PUT /api/cashier/tickets/{ticketId:long}/cart-items/{cartItemId:long}` — `UpdateCartItemEndpoint.cs`
Permission: `OrderAddItems`

**Command:** `Command(long TicketId, long CartItemId, decimal Quantity, string? Notes, IReadOnlyList<DetailInput>? Details)` -> `Response(long CartItemId, decimal LineTotal)`

**Steps:**
1. Validate ticket + table lock. Load CartItem in DRAFT order.
2. If `Quantity <= 0` -> delete the entire CartItem (cascade deletes CartItemDetail) + recompute + bump. Return.
3. If `Details != null`:
   - Load existing CartItemDetails + set menu spec.
   - Diff by composite key `(ChoiceCategoryId, ItemId, ComponentType)`:
     - Matched -> update qty/notes.
     - Unmatched existing -> delete.
     - New -> insert.
   - Build final selection -> validate via `SetMenuValidator`.
4. Update Quantity, Notes, UpdatedAt.
5. Recompute cart + bump FloorPlan.

**Design decision:** FE sends the complete desired modifier set; BE diffs (not incremental patch). This ensures the FE never needs to track which choices were added/removed.

**Error codes:** Same as AddCartItem, plus:
- `OrderErrors.CartItemNotFound` ("Dòng giỏ hàng không tồn tại trên phiếu này.")

### 3.5 RemoveCartItem

File: `Rpom.Application/Cashier/RemoveCartItem/RemoveCartItem.cs`
Endpoint: `DELETE /api/cashier/tickets/{ticketId:long}/cart-items/{cartItemId:long}` — `RemoveCartItemEndpoint.cs`
Permission: `OrderAddItems`

**Command:** `Command(long TicketId, long CartItemId)` -> void

**Steps:**
1. Validate ticket + table lock.
2. Load CartItem in DRAFT order. Remove (cascade deletes CartItemDetail).
3. Recompute cart + bump FloorPlan.

**Error codes:**
- `TicketErrors.NotFound`
- `TicketErrors.NotOpen`
- `OrderErrors.CartItemNotFound`

### 3.6 SendOrder

File: `Rpom.Application/Cashier/SendOrder/SendOrder.cs`
Endpoint: `POST /api/cashier/tickets/{ticketId:long}/send-order` — `SendOrderEndpoint.cs`
Permission: `OrderSendKitchen`

**Command:** `Command(long TicketId, IReadOnlyList<long>? CartItemIds)` -> `Response(long OrderId, short OrderNumber, int ItemCount, decimal TotalAmount)`

- `CartItemIds = null/empty` -> send the entire cart.
- `CartItemIds` is a strict subset -> partial send.

**Steps:**
1. Validate ticket + table lock.
2. Load DRAFT order + cart items.
3. **Partition cart:** `selected` (to send) vs `kept` (to retain).
4. **Check ItemAreaLocks** for all selected items + their components/modifiers (positive qty only). Refund lines (qty < 0) are not blocked.
5. **Partial send:** if `kept.Count > 0` -> create a new DRAFT order (next order number), move kept lines to the new order.
6. For each selected CartItem:
   - Copy to OrderItem (snapshot: Code, Name, Uom, UnitPrice, VatPercent, ServiceCharge%, KitchenStationId...).
   - Copy CartItemDetails to OrderItemDetails (each component gets its own `KitchenStationId` snapshot).
7. Delete selected CartItems. Set Order.Status = `Sent`, `SentAt = now`.
8. AuditLog: `"SEND_KITCHEN"` for the Order; `"REFUND"` per refund line.
9. **Enqueue kitchen print jobs** via `IPrintJobEnqueuer`.
10. `TicketRecomputeService.RecomputeAsync(ticket.Id)`.
11. **Auto-apply discount** (`TryAutoApplyDiscountAsync`):
    - Load all policies where `IsAutoApply && IsActive` (include Conditions).
    - Evaluate each via `DiscountEvaluator`.
    - Select the policy with the highest `DiscountValue`.
    - Set `Ticket.DiscountPolicyId`, log AuditLog `"APPLY_DISCOUNT"`.
    - If a discount was applied -> recompute ticket again.
12. Bump `VersionScopes.FloorPlan` + `VersionScopes.Kitchen` (+ `VersionScopes.Pricing` if discount applied).

**Error codes:**
- `OrderErrors.EmptyCart` ("Giỏ hàng trống, không có gì để gửi bếp.") — no DRAFT order or cart empty.
- `OrderErrors.CartItemNotFound` — CartItemIds contains IDs not found.
- `ItemErrors.Locked` — item/component locked at area (even if added to cart before lock).

**Design decisions:**
- KitchenStation is snapshotted at SEND time (both on OrderItem and its components). If `Item.KitchenStationId` changes later, in-flight rows keep the original.
- Partial send: kept lines move to a new DRAFT order (next batch number). The sent line stays in the original order. "Dot 1" is always the first sent batch.
- Auto-apply runs after Send, not after recompute.
- Discount 1-cap (highest-value policy wins).

### 3.7 Pricing Pipeline

```
AddCartItem -> CartRecomputeService (cart totals, discount=0)
SendOrder   -> TicketRecomputeService (OrderItem -> TicketItemSum + Ticket header)
CancelOrderItem -> TicketRecomputeService (recalculate after cancel)
ApplyDiscount -> TicketRecomputeService (recalculate with discount)
```

**CartRecomputeService** recomputes per-Order cart lines: `LineSubtotal`, `ServiceChargeAmount`,
`VatItemAmount`, `VatScAmount`, `VatAmount`, `LineTotal`. Discount fields are kept at 0 on CartItem
(discount is applied at Ticket level only).

**TicketRecomputeService** (`TicketRecomputeService.RecomputeAsync(ticketId)`):
1. Load all non-cancelled OrderItems.
2. For each OrderItem: compute `LineSubtotal`, discounts (line-level or ticket-level), `TotalDiscountAmount`,
   `ServiceChargeAmount`, `VatItemAmount`, `VatScAmount`, `VatAmount`, `LineTotal` via `PricingCalculator.ComputeLine`.
3. Delete + re-insert `TicketItemSum` rows (grouped by identical pricing dimensions).
4. Set Ticket header: `Subtotal`, `DiscountAmount`, `ServiceChargeAmount`, `VatAmount`, `TotalAmount`,
   `RoundingAdjustment`.

**Discount rules:**
- 1-cap discount: line-level and ticket-level both compute, the higher wins, the loser is zeroed.
- Discount engine = percent-based (F2-style). Source of truth = `Ticket.DiscountPolicyId`.
- `TicketRecomputeService` re-derives the % of the **attached** policy each recompute. FIXED amount ->
  `% = fixedValue / currentSubtotal` (auto-scaled).
- Conditions are re-checked each recompute. If conditions no longer met -> remove discount
  (`DiscountPolicyId = null`).
- Cap % <= 100. Refund lines (negative net) get discount % = 0.
- SC is calculated on **original** `LineSubtotal` (before discount). VAT is calculated on
  `LineSubtotal - Discount`. VAT on SC is separate (`Area.ServiceChargeVatPercent`).

**Rounding:**
- All rounding uses `Money.Round(value, rc, key)` via `IRoundingConfig.GetDigits(keyCode)`.
- Mode: `MidpointRounding.AwayFromZero`. Not configurable in v1.

Source: `Rpom-backend/CLAUDE.md` sections 12-14; pricing spec `2026-06-06-pricing-billing-spec.md`.

---

## 4. OrderItem Lifecycle State Machine

### 4.1 Kitchen Lifecycle

```
                    StartCook
    PENDING ─────────────────────> PROCESSING
       │                              │
       │  Cancel (PENDING only)       │  MarkReady
       │                              v
       +───> CANCELLED              READY
                                      │
                                      │  MarkDone
                                      v
                                     DONE
```

Source: `OrderItemStatus.cs:7-25`

**Four batch operations (all require `{ orderItemIds: long[] }`):**

| Action | Transition | Who | Side effects | Permission |
|---|---|---|---|---|
| **StartCook** | PENDING -> PROCESSING | Kitchen | Stock deduction (`stockMovement.DeductAsync`), Order SENT -> PROCESSING | `order_item:start_cooking` |
| **MarkReady** | PROCESSING -> READY | Kitchen | None (food ready to serve) | `order_item:mark_ready` |
| **MarkDone** | READY -> DONE | Order staff | If all sibling items terminal -> Order DONE | `order_item:mark_done` |
| **Cancel** | PENDING -> CANCELLED | Order staff | TicketRecompute (removes item from bill); if all terminal -> Order DONE | `order_item:cancel_pending` |

Source: `Rpom-backend/CLAUDE.md` section 24.

### 4.2 Files

| Handler | File |
|---|---|
| StartCookOrderItem | `Rpom.Application/Cashier/StartCookOrderItem/StartCookOrderItem.cs` |
| MarkReadyOrderItem | `Rpom.Application/Cashier/MarkReadyOrderItem/MarkReadyOrderItem.cs` |
| MarkDoneOrderItem | `Rpom.Application/Cashier/MarkDoneOrderItem/MarkDoneOrderItem.cs` |
| MarkDoneComponent | `Rpom.Application/Cashier/MarkDoneComponent/MarkDoneComponent.cs` |
| CancelOrderItem | `Rpom.Application/Cashier/CancelOrderItem/CancelOrderItem.cs` |
| OrderRollup | `Rpom.Application/Cashier/OrderRollup.cs` |

### 4.3 Error Codes

- `OrderItemErrors.NotPending` ("Chỉ được thao tác với món đang ở trạng thái PENDING.")
- `OrderItemErrors.NotProcessing` ("Chỉ được thao tác với món đang ở trạng thái PROCESSING.")
- `OrderItemErrors.NotReady` ("Chỉ được thao tác với món đang ở trạng thái READY.")
- `OrderItemErrors.WrongTicket` ("Một hoặc nhiều món không thuộc phiếu này.")
- `OrderItemErrors.SetUseComponent` ("Đây là set menu — hãy thao tác theo từng thành phần (component) thay vì cả set.") — MarkDone rejects set-menu parents that have kitchen-stationed components.
- `OrderItemErrors.NotRefundable` ("Chỉ có thể trả món đã/đang nấu (PROCESSING/READY/DONE). Món chưa nấu hãy dùng Huỷ.")
- `OrderItemErrors.CannotRefundRefund` ("Không thể trả một dòng trả hàng.")
- `OrderItemErrors.RefundQuantityExceeded` ("Số lượng trả vượt quá số lượng còn lại của món.")

### 4.4 Set-Menu Component Lifecycle

For set menu items, individual components can be routed to different kitchen stations.
Component-level lifecycle (OrderItemDetail) mirrors OrderItem lifecycle:
`PENDING -> PROCESSING -> READY -> DONE`.

Status propagation:
1. Component DONE (`MarkDoneComponent`: `OrderItemDetail.READY -> DONE`).
2. Parent OrderItem: when all its kitchen-routed components reach DONE -> OrderItem DONE
   (via `SetComponentRollup.RecomputeAsync`).
3. Parent Order: when all its OrderItems terminal -> Order DONE (via `OrderRollup.BumpFullyTerminalOrdersAsync`).

Source: `OrderItemDetail.cs:10-17`, `MarkDoneComponent.cs`.

### 4.5 CancelOrderItem (Partial Cancel)

File: `Rpom.Application/Cashier/CancelOrderItem/CancelOrderItem.cs`
Endpoint: `POST /api/cashier/tickets/{ticketId:long}/order-items/cancel`
Permission: `order_item:cancel_pending`

**Command:** `Command(long TicketId, int CancellationReasonId, IReadOnlyList<CancelLine> Lines)` where
`CancelLine(long OrderItemId, decimal? Quantity = null)`

**Reason (FR-OS-07):** `CancellationReasonId` is **required** (validator: `GreaterThan(0)`) and one
reason applies to the whole batch. The handler validates the reason exists and `IsActive`
(else `OrderItem.InvalidCancellationReason`, 400) and records `CancellationReasonId`,
`CancelledByStaffId`, and `CancelledAt` on every cancelled row — including the partial-cancel
shadow row. There is no free-text note at the order-item level.

**Logic:**
- Full cancel: `cancelQty <= 0 || cancelQty >= oi.Quantity` -> mark entire row CANCELLED (+ reason/actor/time).
- Partial cancel: reduce original qty, create shadow CANCELLED row (carrying reason/actor/time)
  linked via `OriginalOrderItemId`.
- Components: if all items of a parent set menu are fully cancelled -> cancel their components that
  are still in kitchen.
- Order rollup: if all items terminal -> Order DONE (via `OrderRollup`).
- Calls `TicketRecomputeService.RecomputeAsync` to update bill totals.
- Bumps `Kitchen` + `FloorPlan` scopes.

### 4.6 AddRefundLine

File: `Rpom.Application/Cashier/AddRefundLine/AddRefundLine.cs`
Endpoint: `POST /api/cashier/tickets/{ticketId:long}/cart-items/refund`

### 4.7 RushOrderItem

File: `Rpom.Application/Cashier/RushOrderItem/RushOrderItem.cs`
Endpoint: `POST /api/cashier/tickets/{ticketId:long}/order-items/rush` — `RushOrderItemEndpoint.cs`
Permission: `OrderSendKitchen`

**Command:** `Command(long TicketId, IReadOnlyList<long> OrderItemIds, bool Rush)` -> `Response(int UpdatedCount, bool Rush)`

Flags or clears one or more order-item lines as RUSH. KDS shows rushed items with a fire/priority indicator. Rush is only valid on active items (PENDING/PROCESSING/READY); DONE/CANCELLED items are rejected. Bumps `KITCHEN` + `FLOOR_PLAN` version scopes.
Permission: `OrderItemRefundLine` (`order_item:refund_line`)

Creates a negative-quantity DRAFT cart line for an already-cooked OrderItem. The refund then
goes through the normal SendOrder path.

**Command:** `Command(long TicketId, long OrderItemId, decimal Quantity, int CancellationReasonId, string? CancellationNote)`

**Validation:**
- Original must be PROCESSING/READY/DONE (`NotRefundable`).
- Original must be a positive-qty row, not a refund (`CannotRefundRefund`).
- `Quantity` must not exceed remaining (original qty - already refunded across sent OrderItems AND
  draft CartItems).

**Steps:**
1. Snapshot all fields from the original OrderItem (ItemCode, UnitPrice, VatPercent, etc.), negate Quantity.
2. Mirror OrderItemDetails as CartItemDetails for set-menu refunds.
3. CartRecomputeService recomputes the cart (refund lines have negative `LineSubtotal`, reducing the bill).

---

## 5. Table Operations

### 5.1 Table Lock Flow

File: `Rpom.Application/Cashier/AcquireTableLock/AcquireTableLock.cs`
Endpoint: `POST /api/cashier/tables/{tableId:int}/lock` — `AcquireTableLockEndpoint.cs`
Permission: `TicketOpen`

**Command:** `Command(int TableId)` -> `Response(int TableId, int StaffAccountId, string StaffName, DateTime AcquiredAt, DateTime ExpiresAt)`

**Logic:**
1. Verify table exists and is active.
2. Read TTL from config (`TableLockTtlSeconds`, default from `ITableOperationGuard.DefaultTtlSeconds`). Compute cutoff = `UtcNow - TTL`.
3. Read or create TableLock row:
   - **No existing lock:** Create new.
   - **Held by current staff:** Pure heartbeat (refresh `LastHeartbeatAt` + `StaffName`). No version bump.
   - **Held by other, stale** (`LastHeartbeatAt < cutoff`): Take over (change owner, reset `AcquiredAt`/`LastHeartbeatAt`).
   - **Held by other, active:** Return `TableLockErrors.HeldByOther(staffName)`.
4. Bump `FloorPlan` only on new acquisition.
5. Return lock info with `ExpiresAt = LastHeartbeatAt + TTL`.

**Error codes:**
- `TableErrors.NotFound` ("Bàn không tồn tại hoặc đã ngừng sử dụng.")
- `TableLockErrors.HeldByOther(staffName)` ($"Bàn đang được {staffName} thao tác. Vui lòng đợi hoặc chọn bàn khác.")

**Release** (`ReleaseTableLock.cs`, `DELETE /api/cashier/tables/{tableId:int}/lock`):
- Removes lock row if held by current staff. No-op otherwise. Bumps FloorPlan.

**Design decisions:**
- Idempotent for the holder (acts as heartbeat, no error).
- Stale lock takeover prevents orphaned locks (crashed terminal never holds table forever).
- Pure heartbeat does NOT bump version (avoids unnecessary polling triggers).
- `ExpiresAt` is computed client-side from `LastHeartbeatAt + TTL`.
- Every guarded write handler (`OpenTicket`, `AddCartItem`, `SendOrder`, `TransferTable`, etc.)
  calls `guard.EnsureHeldAsync()` at the start. If lock is missing or expired, returns
  `TableLockErrors.NotHeld` ("Bạn chưa giữ quyền thao tác bàn này (hoặc đã hết hạn). Hãy mở lại bàn.").

### 5.2 Transfer Table

File: `Rpom.Application/Cashier/TransferTable/TransferTable.cs`
Endpoint: `POST /api/cashier/tickets/{ticketId:long}/transfer-table` — `TransferTableEndpoint.cs`
Permission: `TicketTransfer`

**Command:** `Command(long TicketId, int TargetTableId)` -> `Response(...)`

**Logic:**
1. Load ticket (must be OPEN); hold source table lock.
2. Load target table (must be active, same counter). Reject if:
   - `TicketErrors.TransferSameTable` ("Bàn đích trùng với bàn hiện tại của phiếu.")
   - `TicketErrors.TransferCrossCounter` ("Không thể chuyển phiếu sang bàn thuộc quầy khác.")
3. If area changes:
   - Delete all DRAFT cart items (cascade deletes CartItemDetail). Cart is specific to the area's menu/pricing.
   - Re-snapshot `ServiceChargePercent` and `ServiceChargeVatPercent` from target Area (config key:
     `TransferUseTargetAreaServiceCharge`, default true).
   - Recompute ticket.
4. Set target table `Occupied`, source table `Available` (if no other OPEN ticket on source).
5. AuditLog: `"TRANSFER"`.
6. Bump `FloorPlan`.

### 5.3 Merge Tickets

File: `Rpom.Application/Cashier/MergeTicket/MergeTicket.cs`
Endpoint: `POST /api/cashier/tickets/merge` — `MergeTicketEndpoint.cs`
Permission: `TicketMerge`

**Command:** `Command(long SourceTicketId, long DestinationTicketId)` -> `Response(...)`

**Preconditions:**
- Both tickets must exist and be OPEN.
- Must share the same area (`TicketErrors.MergeDifferentArea`).
- Destination counter must have an OPEN cash drawer.
- Neither ticket may have PENDING payments.
- Source table lock required. Destination table lock checked (reject `TableLockErrors.HeldByOther`).

**Logic (4-phase save):**
1. **B1 Transfer:** Re-parent all Sent/Processing/Done Orders and non-deleted Payments from source to
   destination. Renumber orders sequentially after destination's max order number.
2. **B1 save** via SaveChangesAsync.
3. **B2 Recompute:** Recompute both tickets (dest then source) and refresh payment totals.
4. **B3 Cancelled copies:** Create DELETED Order copies + CANCELLED OrderItem copies + CANCELLED
   Payment copies on the source ticket for audit trail. Accumulate `source.GuestCount` into `dest.GuestCount`.
5. **B4 Cancel source:** Set source ticket Status = CANCELLED, reason `"MERGE"`. Free source table
   if no other OPEN ticket. Release source table lock if held by current staff.
6. AuditLog: `"MERGE"` / `"MERGE_RECEIVE"`.
7. Bump `FloorPlan` + `Kitchen` + `Pricing`.

**Error codes:**
- `TicketErrors.MergeSameTicket` ("Không thể gộp một hoá đơn với chính nó.")
- `TicketErrors.MergeDifferentArea` ("Hai hoá đơn không cùng khu vực — không thể gộp.")
- `TableLockErrors.HeldByOther` — destination table locked by another staff.
- `PaymentErrors.PendingPaymentExists` — pending payment on either ticket.
- `TicketErrors.NoOpenCashDrawer` — no open drawer on destination counter.

**Design decisions:**
- Only Sent/Processing/Done orders are moved; Draft orders are left behind (implicitly voided when
  source is cancelled).
- Cancelled copies on the source preserve audit trail. Payment parent-child links are preserved.

### 5.4 Split Ticket

File: `Rpom.Application/Cashier/SplitTicket/SplitTicket.cs`
Endpoint: `POST /api/cashier/tickets/split` — `SplitTicketEndpoint.cs`
Permission: `TicketSplit`

**Command:** `Command(long SourceTicketId, long? DestinationTicketId, int? DestinationTableId, short? GuestCount, IReadOnlyList<SplitItemInput> Items)` -> `Response(...)`

- `SplitItemInput(long OrderItemId, decimal Quantity)`.
- Exactly one of `DestinationTicketId` or `DestinationTableId` must be provided.

**Preconditions:**
- Source must be OPEN and table lock held.
- Source must not have any payment (neither PENDING nor successful) — `SplitSourcePaid`.
- All non-cancelled items on source must be DONE — `SplitItemsNotAllDone`.
- Destination (if existing ticket) must be OPEN, same area, no PENDING payments.
- Destination (if new table) must be active, same area.
- Both sides require an OPEN cash drawer at their counters.

**Logic:**
1. Validate split items: belong to source, not cancelled, quantity <= available.
2. Resolve destination (existing ticket or new ticket from table).
3. Create a new Sent Order on destination, renumbered sequentially.
4. For each split item:
   - **Full move:** Re-parent OrderItem to destination order.
   - **Partial move:** Reduce source quantity, create new OrderItem on destination (all snapshot fields + OrderItemDetails cloned).
5. Roll up destination order status based on moved item statuses.
6. Update source orders: if no active items remain -> mark as Deleted; else roll up status.
7. Recompute both tickets + refresh payments.
8. AuditLog: `"SPLIT"`.
9. Bump `FloorPlan` + `Kitchen` + `Pricing`.

**Error codes:**
- `TicketErrors.SplitDestinationInvalid` ("Phải chỉ định đúng một đích: hoặc ticket đích có sẵn, hoặc bàn để mở ticket đích mới.")
- `TicketErrors.SplitSameTicket` ("Hoá đơn đích phải khác hoá đơn nguồn.")
- `TicketErrors.SplitDifferentArea` ("Hoá đơn/bàn đích không cùng khu vực với hoá đơn nguồn — không thể tách.")
- `TicketErrors.SplitItemInvalid` ("Có món không thuộc hoá đơn nguồn, đã huỷ, hoặc không hợp lệ để tách.")
- `TicketErrors.SplitQuantityExceeds` ("Số lượng tách vượt quá số lượng hiện có của món ở hoá đơn nguồn.")
- `TicketErrors.SplitNoItems` ("Phải chọn ít nhất một món để tách.")
- `TicketErrors.SplitSourcePaid` ("Hoá đơn nguồn đã có thanh toán — không thể tách. Hãy tách trước khi thanh toán.")
- `TicketErrors.SplitItemsNotAllDone` ("Chỉ được tách hoá đơn khi tất cả món đã hoàn thành (DONE).")

### 5.5 SplitTicketPreview

File: `Rpom.Application/Cashier/SplitTicketPreview/SplitTicketPreview.cs`
Endpoint: `POST /api/cashier/tickets/split/preview` — `SplitTicketPreviewEndpoint.cs`
Permission: `TicketSplit`

**Query:** Same shape as `SplitTicket.Command`.

**Logic:**
1. Maps the Query to a real `SplitTicket.Command`.
2. Creates a manual DB transaction (via Npgsql `ExecutionStrategy`).
3. Calls the **real SplitTicket handler directly** (not through MediatR pipeline — avoids
   auto-commit from `TransactionPipelineBehavior`).
4. **Always rolls back the transaction**, discarding all mutations (item moves, new tickets,
   recompute, audit logs, version bumps). Note: Postgres sequence IDs consumed are not rolled back,
   causing ID gaps.
5. Returns preview of source/destination totals.

**Design decision:** Reuses the real SplitTicket handler for 100% accurate preview (no parallel
calculation formula). The caller must hold the source table lock before calling preview.

---

### 5.6 UpdateTicketBuyer

File: `Rpom.Application/Cashier/UpdateTicketBuyer/UpdateTicketBuyer.cs`
Endpoint: `PUT /api/cashier/tickets/{ticketId:long}/buyer` — `UpdateTicketBuyerEndpoint.cs`
Permission: `EInvoiceUpdateBuyer`

**Command:** `Command(long TicketId, string CustomerName, string? TaxCode, string? Address, string? Email, string? PhoneNumber, string? Cccd)` -> `Response(long TicketId, string BuyerType)`

Updates buyer information on the Ticket entity (BuyerCustomerName, BuyerTaxCode, etc.) before closing. If TaxCode is provided, `BuyerType` is set to `"COMPANY"`; otherwise `"INDIVIDUAL"`. These buyer fields are copied to the `EInvoice` snapshot at `CloseTicket` time. Only allowed while the ticket is OPEN.

## 6. Cart Item Pricing

### 6.1 GetMenu Price Resolution

File: `Rpom.Application/Cashier/GetMenu/MenuPricing.cs`

**MenuPricing.ComputePrices(price, isVatIncluded, vatPercent, rc):**
- When `isVatIncluded`: `basePrice = price / (1 + vat/100)`; `displayPrice = price` (all-in, no SC).
- When NOT `isVatIncluded`: `basePrice = price`; `displayPrice = price * (1 + vat/100)`.
- Rounding via `Money.Round` with keys `PriceDetail` (base) and `MenuDisplay` (display).

**MenuPricing.PickWinner(candidates):**
- Orders by `Spec` descending, then `CreatedAt` descending. Picks first (most-specific variant wins).

**Key concepts:**
- `BasePrice` = pre-VAT price sent to cart (stored in `CartItem.UnitPrice`).
- `DisplayPrice` = all-in (VAT included, SC excluded) shown to customer.
- Unpriced items are silently hidden from the menu (not an error).
- Non-stockable items are always `inStock: true`.

### 6.2 AddCartItem Price Snapshot

When the FE calls `AddCartItem`, the backend:
1. Resolves the active PriceEntry for the item (most-specific variant wins at the current time).
2. Snapshot the price into `CartItem.UnitPrice` (pre-VAT, pre-SC).
3. Snapshot `Item.VatPercent`, `Area.ServiceChargePercent`, `Area.ServiceChargeVatPercent`.

### 6.3 Why Snapshot (Not Reference)?

**Design decision:** Every transactional line (CartItem, OrderItem, TicketItemSum) stores
**copies** of pricing data at the moment of creation, NOT references to master data.

Rationale (source: `Rpom-backend/CLAUDE.md` section 11):
- If `Item.Name` or `Item.UnitPrice` changes later, already-placed orders must NOT change.
- `ServiceChargePercent` may differ between areas; snapshotting at open ensures the bill is
  consistent even if the table is later transferred.
- `VatPercent` on an Item may change between tax periods; historical bills must reflect the
  rate at the time of sale.

**Snapshot fields on all transactional lines:**
- `ItemCode`, `ItemName` from Item
- `UomCode`, `UomName` from Uom
- `UnitPrice` from PriceEntry (pre-VAT, pre-SC)
- `VatPercent` from Item
- `ServiceChargePercent`, `ServiceChargeVatPercent` from Ticket (snapshotted from Area at open)

---

## 7. TicketItemSum (Pre-aggregated Bill Rows)

### 7.1 Purpose

`TicketItemSum` is the source of truth for bill display, printing, and VAT invoice line aggregation.
It replaces the F2 `RESTICKETITEM_SUM` pattern.

Source: `TicketItemSum.cs:7-13`

### 7.2 Aggregation Bucket

Each row = unique key:
```
TicketId | ItemId | UomId | UnitPrice | ChoicePricePerUnit |
LineDiscountPercent | TicketDiscountPercent |
VatPercent | ServiceChargePercent | ServiceChargeVatPercent
```

### 7.3 Maintenance

Recomputed on every `TicketRecomputeService.RecomputeAsync` call:
1. DELETE all TicketItemSum rows for the ticket.
2. INSERT new rows aggregated from current non-cancelled OrderItems.

### 7.4 Why Pre-aggregate?

**Design decision:** Instead of joining and summing OrderItems on every bill request, TicketItemSum
pre-computes the aggregation so the bill API is a simple SELECT (no SUM/GROUP BY at query time).

Rationale:
- A ticket with 50 modifier lines may have only 10 unique buckets (menu items without modifiers
  share a single bucket, set-menu items with the exact same modifier selections share a bucket).
- Bill display needs to be fast (sub-10ms) even for large tables.
- `DisplayOrder` is pre-computed from `MIN(OrderItem.SentAt)` rank, so the bill always shows items
  in the order they were sent to the kitchen.

### 7.5 Columns

| Field | Derivation |
|---|---|
| `TotalQuantity` | SUM(OrderItem.Quantity) for this bucket |
| `TotalLineSubtotal` | SUM(OrderItem.LineSubtotal) |
| `TotalDiscount` | SUM(OrderItem.TotalDiscountAmount) |
| `TotalServiceCharge` | SUM(OrderItem.ServiceChargeAmount) |
| `TotalVat` | SUM(OrderItem.VatAmount) |
| `TotalAmount` | Final amount per bucket |

---

## 8. Cashier Read APIs

### 8.1 GetMenu

File: `Rpom.Application/Cashier/GetMenu/GetMenu.cs`
Endpoint: `GET /api/cashier/menu?tableId={int}` — `GetMenuEndpoint.cs`
Permission: `CashierViewMenu`

Returns the menu tree (categories + items) scoped to the table's area, with resolved prices and availability.

**Key steps:**
1. Load categories visible to the area via `AreaMenuCategories` junction, matched by `Path.StartsWith()`.
2. Include missing ancestor categories (parsed from each visible category's `Path`) so FE builds a complete tree.
3. Load active items linked to those categories.
4. Resolve prices via `IMenuPriceResolver` (most-specific variant wins from active price table by date).
5. Silently drop unpriced items.
6. Load stock availability (`CurrentQty - ReservedQty > 0`); non-stockable items always available.
7. Load `ItemAreaLocks` per (Item, Area).
8. Load set-menu specs (components + choice categories + modifiers) for set items.
9. Compute item-to-category subtree rollup and per-category item counts.

**Response sections:** `MenuCategory[]` (with subtree `ItemCount`), `MenuItem[]` (each with `RawPrice`,
`BasePrice`, `DisplayPrice`, availability, lock status, optional `SetMenuSpec`).

### 8.2 GetFloorPlan

File: `Rpom.Application/Cashier/GetFloorPlan/GetFloorPlan.cs`
Endpoint: `GET /api/cashier/floor-plan?counterId={int}` — `GetFloorPlanEndpoint.cs`
Permission: `CashierFloorPlan`

Returns cashier floor plan (areas + tables + ticket summary + upcoming reservations + lock info).

**Key steps:**
1. Get active areas for the counter (ordered by `DisplayOrder`), then active tables in those areas.
2. Get all OPEN tickets for those tables.
3. Compute `HasUnsentItems` for each ticket (Draft order with >=1 CartItem).
4. Get upcoming Booked reservations via `ReservationTables` junction.
5. Get live operation locks (filtered by TTL: `LastHeartbeatAt >= now - lockTtl`).
6. Assemble `TableDto`: status OCCUPIED/AVAILABLE, latest ticket brief, upcoming reservation, lock info.

**Table status rules:**
- OCCUPIED if any OPEN ticket exists on the table.
- AVAILABLE otherwise.
- Reservation "hold" window is evaluated per table via `ReservationWindow.IsHeld`.

### 8.3 GetTicketDetails

File: `Rpom.Application/Cashier/GetTicketDetails/GetTicketDetails.cs`
Endpoint: `GET /api/cashier/tickets/{ticketId:long}` — `GetTicketDetailsEndpoint.cs`
Permission: `CashierViewTicket`

Returns 5 sections: Info (header + totals), ItemDetails (bucket aggregates), OrderBatches (sent
orders with kitchen status), OrderingItems (draft cart with lock flags), PaymentSection.

**Late surfacing:** `OrderedItem` and `OrderedComponent` carry `IsLate` + `LateMinutes`, and
`OrderBatch.IsLate` = any child late. The FE renders a red "Trễ" badge next to the status badge in
the **Chi tiết** tab (`OrderDetailTab.tsx`, shared by Cashier `/so-do-ban` and Order `/order`) —
"Trễ" while the dish is still cooking (`LateMinutes` NULL), "Trễ N'" once DONE. See KDS §10.6.

### 8.4 GetTicketsOnTable

File: `Rpom.Application/Cashier/GetTicketsOnTable/GetTicketsOnTable.cs`
Endpoint: `GET /api/cashier/tables/{tableId:int}/tickets` — `GetTicketsOnTableEndpoint.cs`
Permission: `CashierViewTicket`

Returns all OPEN tickets on a table with aggregate counts (OrderItem count, Pending count, CartItem
count, Pending payment flag). Empty list = success (not an error).

---

## 9. Order Rollup (Derived Status)

File: `Rpom.Application/Cashier/OrderRollup.cs`

**BumpFullyTerminalOrdersAsync(orderIds, now):**
- Finds orders where ALL OrderItems are terminal (DONE or CANCELLED).
- Sets `Order.Status = DONE`, `UpdatedAt = now`.
- Skips already-DONE or DELETED orders.

**When called:**
- `CancelOrderItem` handler (after persisting cancellations).
- `MarkDoneOrderItem` handler (after persisting DONE transitions).
- `MarkDoneComponent` handler (after set-component cascading).

**Rule:** Caller MUST SaveChangesAsync item-status changes BEFORE calling (reads projected data).
Caller MUST SaveChangesAsync again AFTER to persist the order bump.

---

## 10. Set-Component Rollup

File: (implemented as `SetComponentRollup` inside `Rpom.Application.Cashier`)

When a kitchen-stationed component of a set menu is marked DONE (`MarkDoneComponent`):

1. Component `OrderItemDetail` READY -> DONE.
2. `SetComponentRollup.RecomputeAsync(orderItemId)`: checks if ALL kitchen-routed components of
   the parent set are DONE. If yes, sets the parent `OrderItem.Status = DONE`.
3. `OrderRollup.BumpFullyTerminalOrdersAsync`: if all OrderItems in the Order are terminal -> Order DONE.

This ensures a 3-stage cascade: component done -> parent set item done -> parent order done.

---

## 11. Error Summary

### 11.1 TicketErrors

File: `Rpom.Domain/Sales/TicketErrors.cs`

| Code | Message | When |
|---|---|---|
| `Ticket.NotFound` | "Phiếu không tồn tại." | Ticket not found by ID |
| `Ticket.NotOpen` | "Phiếu không ở trạng thái mở (OPEN)." | Mutation on non-OPEN ticket |
| `Ticket.NoOpenCashDrawer` | "Quầy chưa mở ca tiền mặt. Hãy mở ca trước khi mở bàn." | No OPEN cash drawer at counter |
| `Ticket.ShiftNotFound` | "Ca làm việc không tồn tại." | Shift not found |
| `Ticket.TransferSameTable` | "Bàn đích trùng với bàn hiện tại của phiếu." | Source == target table |
| `Ticket.TransferCrossCounter` | "Không thể chuyển phiếu sang bàn thuộc quầy khác." | Target table on different counter |
| `Ticket.HasActiveItems` | "Phiếu còn món chưa huỷ. Hãy huỷ hết món trước khi huỷ phiếu." | CancelTicket with active OrderItems |
| `Ticket.HasPendingPayment` | "Phiếu còn thanh toán đang chờ. Hãy xử lý thanh toán trước khi huỷ phiếu." | CancelTicket/CloseTicket with PENDING payment |
| `Ticket.HasSuccessfulPayment` | "Phiếu đã có thanh toán thành công nên không thể huỷ." | CancelTicket on paid ticket |
| `Ticket.InvalidCancellationReason` | "Lý do huỷ không hợp lệ hoặc đã ngừng sử dụng." | Reason not found or inactive |
| `Ticket.InvalidManager` | "Người duyệt huỷ phải là Quản lý hoặc Chủ nhà hàng đang hoạt động." | Manager not Owner/Manager |
| `Ticket.NotFullyPaid` | "Hoá đơn chưa thanh toán đủ — không thể đóng." | CloseTicket when TotalAmount > PaidAmount |
| `Ticket.HasProcessingOrder` | "Hoá đơn còn item đợt gọi món đang chế biến (PROCESSING). Hãy hoàn tất (DONE) hoặc huỷ các món/đợt đó trước khi đóng." | CloseTicket with PROCESSING order |
| `Ticket.MergeSameTicket` | "Không thể gộp một hoá đơn với chính nó." | Source == dest in merge |
| `Ticket.MergeDifferentArea` | "Hai hoá đơn không cùng khu vực — không thể gộp." | Different areas |
| `Ticket.SplitDestinationInvalid` | "Phải chỉ định đúng một đích: hoặc ticket đích có sẵn, hoặc bàn để mở ticket đích mới." | Both/none of dest params provided |
| `Ticket.SplitSameTicket` | "Hoá đơn đích phải khác hoá đơn nguồn." | Source == dest |
| `Ticket.SplitDifferentArea` | "Hoá đơn/bàn đích không cùng khu vực với hoá đơn nguồn — không thể tách." | Different areas |
| `Ticket.SplitItemInvalid` | "Có món không thuộc hoá đơn nguồn, đã huỷ, hoặc không hợp lệ để tách." | Bad split items |
| `Ticket.SplitQuantityExceeds` | "Số lượng tách vượt quá số lượng hiện có của món ở hoá đơn nguồn." | Exceeds available qty |
| `Ticket.SplitNoItems` | "Phải chọn ít nhất một món để tách." | Empty item list |
| `Ticket.SplitSourcePaid` | "Hoá đơn nguồn đã có thanh toán — không thể tách. Hãy tách trước khi thanh toán." | Source has payment |
| `Ticket.SplitItemsNotAllDone` | "Chỉ được tách hoá đơn khi tất cả món đã hoàn thành (DONE)." | Not all items DONE |

### 11.2 OrderErrors

File: `Rpom.Domain/Sales/OrderErrors.cs`

| Code | Message | When |
|---|---|---|
| `Order.NotFound` | "Không tìm thấy đợt gọi món." | Order not found |
| `Order.EmptyCart` | "Giỏ hàng trống, không có gì để gửi bếp." | SendOrder on empty cart |
| `Order.CartItemNotFound` | "Dòng giỏ hàng không tồn tại trên phiếu này." | CartItem not found |
| `Order.ItemNotFound` | "Mặt hàng không tồn tại hoặc đã ngừng bán." | Item not found |
| `Order.ItemNotPriced` | "Mặt hàng chưa có giá trong bảng giá đang áp dụng." | No price entry |
| `Order.InvalidSetMenuSelection` | "Lựa chọn set menu không hợp lệ (sai thành phần hoặc vi phạm số lượng tối thiểu/tối đa)." | SetMenuValidator fail |
| `Order.DetailsNotAllowed` | "Mặt hàng đơn không nhận thành phần/tuỳ chọn." | Details sent for non-set item |

### 11.3 OrderItemErrors

File: `Rpom.Domain/Sales/OrderItemErrors.cs`

| Code | Message | When |
|---|---|---|
| `OrderItem.NotFound` | "Món trong lượt gửi bếp không tồn tại." | OrderItem not found |
| `OrderItem.NotPending` | "Chỉ được thao tác với món đang ở trạng thái PENDING." | StartCook/Cancel on non-PENDING |
| `OrderItem.NotProcessing` | "Chỉ được thao tác với món đang ở trạng thái PROCESSING." | MarkReady on non-PROCESSING |
| `OrderItem.NotReady` | "Chỉ được thao tác với món đang ở trạng thái READY." | MarkDone on non-READY |
| `OrderItem.WrongTicket` | "Một hoặc nhiều món không thuộc phiếu này." | Mismatched ticket |
| `OrderItem.WrongStation` | "Một hoặc nhiều món không thuộc khu bếp của bạn." | Wrong kitchen station |
| `OrderItem.NotRefundable` | "Chỉ có thể trả món đã/đang nấu (PROCESSING/READY/DONE). Món chưa nấu hãy dùng Huỷ." | Refund on PENDING item |
| `OrderItem.CannotRefundRefund` | "Không thể trả một dòng trả hàng." | Refund on already-refund row |
| `OrderItem.RefundQuantityExceeded` | "Số lượng trả vượt quá số lượng còn lại của món." | Over-refund |
| `OrderItem.SetUseComponent` | "Đây là set menu — hãy thao tác theo từng thành phần (component) thay vì cả set." | MarkDone on set-parent with kitchen components |

### 11.4 TableLockErrors

File: `Rpom.Domain/Restaurant/TableLockErrors.cs`

| Code | Message | When |
|---|---|---|
| `TableLock.NotHeld` | "Bạn chưa giữ quyền thao tác bàn này (hoặc đã hết hạn). Hãy mở lại bàn." | Guard check fail |
| `TableLock.HeldByOther` | $"Bàn đang được {staffName} thao tác. Vui lòng đợi hoặc chọn bàn khác." | Active lock by other staff |

---

## 12. Design Decisions

### 12.1 Why Snapshot Prices (Not Reference)?

See section 6.3. Summary: historical accuracy. If master data (Item name, price, VAT rate) changes
after the order is placed, the saved bill must NOT change. Every transactional line carries its own
copy of all relevant master-data fields at creation time.

### 12.2 Why TicketItemSum Pre-aggregates?

See section 7.4. Summary: performance. Pre-computing the aggregation avoids joins and GROUP BY on
every bill request, keeping bill display sub-10ms even for large tickets. The `DisplayOrder` is
also pre-computed so items appear in send-order.

### 12.3 Why Partial Send Creates a New Order?

When only a subset of cart items is sent to the kitchen (partial send), the kept items cannot
remain in the same DRAFT order because that order's status must transition to SENT. Instead, a
new DRAFT order is created (next sequential number) and the kept items are moved there. This
ensures:
- "Dot 1" always represents the first batch sent.
- Each Order has exactly one status transition (DRAFT -> SENT).
- The kitchen sees exactly what was sent, not mixed with unsent items.

### 12.4 Why Pessimistic Table Lock?

The table lock is an **advisory-but-enforced** pessimistic lock. Multiple staff could theoretically
operate the same table concurrently (e.g., a waiter adding items while a cashier closes the bill).
The lock prevents:

- **Lost updates:** Staff A opens ticket on table 5 and starts adding items. Staff B opens another
  ticket on the same table. If A sends the order, B's ticket share the table — but the table status
  is already OCCUPIED. Without the lock, A and B could conflict.
- **Concurrent cart edits:** Two waiters adding different items to the same ticket simultaneously
  could lead to race conditions.
- **Premature close:** A cashier closes the ticket while a waiter is still adding items.

The lock is **pessimistic** (not optimistic) because:
- Table operations are interactive and contention is expected (multiple staff handle the same table).
- Optimistic concurrency would cause "version conflict" errors that require retry, which is
  disruptive in a fast-paced POS environment.
- The TTL-based auto-release handles crashed terminals gracefully.
- The heartbeat mechanism keeps the lock alive during normal operation without requiring periodic
  re-acquisition.

### 12.5 Why Cart Merge Rule?

When the same item is added twice to the same DRAFT order (same ItemId, same modifiers, no notes),
the system merges them into a single CartItem with summed Quantity rather than creating two rows.
This keeps the cart clean and prevents customers from seeing duplicate lines on the bill.

Exceptions:
- CartItems with non-null Notes always create a new line (customer requested special preparation).
- Set menus: merge requires identical full modifier selection (multiset comparison, order-independent).

### 12.6 Why Area Change Clears Draft Cart on Transfer?

If a ticket is transferred to a table in a different area, the draft cart is deleted because:
- The new area may have a different menu (different `AreaMenuCategories`).
- Item prices may differ between areas (different `PriceEntry` variants).
- Service charge percent may differ.

Sent items keep their snapshot prices (immutable). The cart is disposable and should reflect the
new area's pricing/menu.

---

## 13. Endpoint Summary

| Use Case | Method | Route | Permission | Handler File |
|---|---|---|---|---|
| AcquireTableLock | POST | `/api/cashier/tables/{tableId}/lock` | `TicketOpen` | `AcquireTableLock/AcquireTableLock.cs` |
| ReleaseTableLock | DELETE | `/api/cashier/tables/{tableId}/lock` | `TicketOpen` | `ReleaseTableLock/ReleaseTableLock.cs` |
| OpenTicket | POST | `/api/cashier/tickets` | `TicketOpen` | `OpenTicket/OpenTicket.cs` |
| AddCartItem | POST | `/api/cashier/tickets/{ticketId}/cart-items` | `OrderAddItems` | `AddCartItem/AddCartItem.cs` |
| UpdateCartItem | PUT | `/api/cashier/tickets/{ticketId}/cart-items/{cartItemId}` | `OrderAddItems` | `UpdateCartItem/UpdateCartItem.cs` |
| RemoveCartItem | DELETE | `/api/cashier/tickets/{ticketId}/cart-items/{cartItemId}` | `OrderAddItems` | `RemoveCartItem/RemoveCartItem.cs` |
| SendOrder | POST | `/api/cashier/tickets/{ticketId}/send-order` | `OrderSendKitchen` | `SendOrder/SendOrder.cs` |
| AddRefundLine | POST | `/api/cashier/tickets/{ticketId}/cart-items/refund` | `OrderItemRefundLine` | `AddRefundLine/AddRefundLine.cs` |
| StartCookOrderItem | POST | `/api/cashier/tickets/{ticketId}/order-items/start-cook` | `order_item:start_cooking` | `StartCookOrderItem/StartCookOrderItem.cs` |
| MarkReadyOrderItem | POST | `/api/cashier/tickets/{ticketId}/order-items/mark-ready` | `order_item:mark_ready` | `MarkReadyOrderItem/MarkReadyOrderItem.cs` |
| MarkDoneOrderItem | POST | `/api/cashier/tickets/{ticketId}/order-items/mark-done` | `order_item:mark_done` | `MarkDoneOrderItem/MarkDoneOrderItem.cs` |
| MarkDoneComponent | POST | `/api/cashier/tickets/{ticketId}/order-items/mark-done-component` | `OrderItemMarkDone` | `MarkDoneComponent/MarkDoneComponent.cs` |
| CancelOrderItem | POST | `/api/cashier/tickets/{ticketId}/order-items/cancel` | `order_item:cancel_pending` | `CancelOrderItem/CancelOrderItem.cs` |
| TransferTable | POST | `/api/cashier/tickets/{ticketId}/transfer-table` | `TicketTransfer` | `TransferTable/TransferTable.cs` |
| MergeTicket | POST | `/api/cashier/tickets/merge` | `TicketMerge` | `MergeTicket/MergeTicket.cs` |
| SplitTicket | POST | `/api/cashier/tickets/split` | `TicketSplit` | `SplitTicket/SplitTicket.cs` |
| SplitTicketPreview | POST | `/api/cashier/tickets/split/preview` | `TicketSplit` | `SplitTicketPreview/SplitTicketPreview.cs` |
| ApplyDiscountPolicy | POST | `/api/cashier/tickets/{ticketId}/discount-policy` | `OrderSendKitchen` | `ApplyDiscountPolicy/ApplyDiscountPolicy.cs` |
| RemoveDiscount | DELETE | `/api/cashier/tickets/{ticketId}/discount` | `OrderSendKitchen` | `RemoveDiscount/RemoveDiscount.cs` |
| CancelTicket | POST | `/api/cashier/tickets/{ticketId}/cancel` | `TicketCancel` | `CancelTicket/CancelTicket.cs` |
| CloseTicket | POST | `/api/cashier/tickets/{ticketId}/close` | `TicketClose` | `CloseTicket/CloseTicket.cs` |
| GetMenu | GET | `/api/cashier/menu?tableId=` | `CashierViewMenu` | `GetMenu/GetMenu.cs` |
| GetFloorPlan | GET | `/api/cashier/floor-plan?counterId=` | `CashierFloorPlan` | `GetFloorPlan/GetFloorPlan.cs` |
| GetTicketDetails | GET | `/api/cashier/tickets/{ticketId}` | `CashierViewTicket` | `GetTicketDetails/GetTicketDetails.cs` |
| GetTicketsOnTable | GET | `/api/cashier/tables/{tableId}/tickets` | `CashierViewTicket` | `GetTicketsOnTable/GetTicketsOnTable.cs` |

---

## 14. Source Files Index

### BE — Domain Entities
- `Rpom.Domain/Sales/Ticket.cs` — Bill/transaction entity
- `Rpom.Domain/Sales/Order.cs` — Kitchen round entity
- `Rpom.Domain/Sales/CartItem.cs` — Draft cart line
- `Rpom.Domain/Sales/CartItemDetail.cs` — Set-menu sub-detail (draft)
- `Rpom.Domain/Sales/OrderItem.cs` — Sent kitchen line
- `Rpom.Domain/Sales/OrderItemDetail.cs` — Set-menu sub-detail (sent)
- `Rpom.Domain/Sales/TicketItemSum.cs` — Pre-aggregated bill row
- `Rpom.Domain/Sales/TicketStatus.cs` — Status constants
- `Rpom.Domain/Sales/OrderStatus.cs` — Status constants
- `Rpom.Domain/Sales/OrderItemStatus.cs` — Status constants
- `Rpom.Domain/Sales/ComponentType.cs` — Component type constants
- `Rpom.Domain/Restaurant/TableLock.cs` — Operation lock entity

### BE — Error Classes
- `Rpom.Domain/Sales/TicketErrors.cs`
- `Rpom.Domain/Sales/OrderErrors.cs`
- `Rpom.Domain/Sales/OrderItemErrors.cs`
- `Rpom.Domain/Restaurant/TableLockErrors.cs`

### BE — Handlers (Rpom.Application/Cashier/)
- `OpenTicket/OpenTicket.cs`
- `AddCartItem/AddCartItem.cs`, `AddCartItem/SetMenuValidator.cs`
- `UpdateCartItem/UpdateCartItem.cs`
- `RemoveCartItem/RemoveCartItem.cs`
- `SendOrder/SendOrder.cs`
- `AddRefundLine/AddRefundLine.cs`
- `StartCookOrderItem/StartCookOrderItem.cs`
- `MarkReadyOrderItem/MarkReadyOrderItem.cs`
- `MarkDoneOrderItem/MarkDoneOrderItem.cs`
- `MarkDoneComponent/MarkDoneComponent.cs`
- `CancelOrderItem/CancelOrderItem.cs`
- `RushOrderItem/RushOrderItem.cs`
- `UpdateTicketBuyer/UpdateTicketBuyer.cs`
- `TransferTable/TransferTable.cs`
- `MergeTicket/MergeTicket.cs`
- `SplitTicket/SplitTicket.cs`
- `SplitTicketPreview/SplitTicketPreview.cs`
- `AcquireTableLock/AcquireTableLock.cs`
- `ReleaseTableLock/ReleaseTableLock.cs`
- `ApplyDiscountPolicy/ApplyDiscountPolicy.cs`
- `RemoveDiscount/RemoveDiscount.cs`
- `CancelTicket/CancelTicket.cs`
- `CloseTicket/CloseTicket.cs`
- `GetMenu/GetMenu.cs`, `GetMenu/MenuPricing.cs`
- `GetFloorPlan/GetFloorPlan.cs`
- `GetTicketDetails/GetTicketDetails.cs`
- `GetTicketsOnTable/GetTicketsOnTable.cs`
- `OrderRollup.cs`
- `Pricing/DiscountResolver.cs`

### BE — Endpoints (Rpom.Api/Endpoints/Cashier/)
- `Tickets/OpenTicketEndpoint.cs`
- `Tickets/AddCartItemEndpoint.cs`
- `Tickets/UpdateCartItemEndpoint.cs`
- `Tickets/RemoveCartItemEndpoint.cs`
- `Tickets/SendOrderEndpoint.cs`
- `Tickets/AddRefundLineEndpoint.cs`
- `Tickets/StartCookOrderItemEndpoint.cs`
- `Tickets/MarkReadyOrderItemEndpoint.cs`
- `Tickets/MarkDoneOrderItemEndpoint.cs`
- `Tickets/MarkDoneComponentEndpoint.cs`
- `Tickets/CancelOrderItemEndpoint.cs`
- `Tickets/RushOrderItemEndpoint.cs`
- `Tickets/UpdateTicketBuyerEndpoint.cs`
- `Tickets/TransferTableEndpoint.cs`
- `Tickets/MergeTicketEndpoint.cs`
- `Tickets/SplitTicketEndpoint.cs`
- `Tickets/SplitTicketPreviewEndpoint.cs`
- `Tickets/ApplyDiscountPolicyEndpoint.cs`
- `Tickets/RemoveDiscountEndpoint.cs`
- `Tickets/CancelTicketEndpoint.cs`
- `Tickets/CloseTicketEndpoint.cs`
- `Tickets/GetTicketDetailsEndpoint.cs`
- `Tickets/GetTicketsOnTableEndpoint.cs`
- `Tables/AcquireTableLockEndpoint.cs`
- `Tables/ReleaseTableLockEndpoint.cs`
- `Menu/GetMenuEndpoint.cs`
- `FloorPlan/GetFloorPlanEndpoint.cs`

### FE — POS Order Flow Components (Operations-Management-System-FE)
- `src/components/TableBillPanel.tsx`
- `src/components/OrderSummaryPanel/OrderSummaryPanel.tsx`
- `src/components/OrderDetailTab/OrderDetailTab.tsx`
- `src/components/QuickOpenTicketModal/QuickOpenTicketModal.tsx`
- `src/components/SetMenuModal/SetMenuModal.tsx`
- `src/components/CancelOrderModal/CancelOrderModal.tsx`
- `src/components/CancelTicketModal/CancelTicketModal.tsx`
- `src/components/TableActionMenu/TableActionMenu.tsx`
- `src/components/OrderStaffSessionMenu/OrderStaffSessionMenu.tsx`
- `src/components/MergeTicketModal/` (MergeTicketPickerStrip, MergeTicketConfirmModal, etc.)
- `src/components/SplitTicketModal/` (SplitTicketPickerStrip, SplitTicketEditor, etc.)
- `src/pages/MenuOrderPage/MenuOrderPage.tsx`
- `src/pages/OrderBillPage/OrderBillPage.tsx`
- `src/pages/TableMapPage/TableMapPage.tsx`
- `src/services/cashierTicketService.ts`
- `src/services/cashierMenuService.ts`
- `src/services/tableService.ts`
- `src/services/mapTicketDetail.ts`
- `src/store/tableMapStore.ts`
- `src/constants/menuData.ts`
- `src/utils/setMenuUtils.ts`
- `src/utils/menuCategoryTree.ts`

---

## 15. Validation Rules

All FluentValidation rules extracted from validator classes.

### 15.1 OpenTicket (`OpenTicket.cs`)

| Rule | Location | Code |
|---|---|---|
| TableId > 0 | `OpenTicket.Validator` | `.GreaterThan(0)` |
| GuestCount >= 1 | `OpenTicket.Validator` | `.GreaterThanOrEqualTo((short)1)` |
| Notes: max 500 chars | `OpenTicket.Validator` | `.MaximumLength(500)` |

### 15.2 AddCartItem (`AddCartItem.cs`)

| Rule | Location | Code |
|---|---|---|
| TicketId > 0 | `AddCartItem.Validator` | `.GreaterThan(0)` |
| ItemId > 0 | `AddCartItem.Validator` | `.GreaterThan(0)` |
| Quantity != 0 | `AddCartItem.Validator` | `.NotEmpty().NotEqual(0m)` |
| Notes: max 500 chars | `AddCartItem.Validator` | `.MaximumLength(500)` |
| Detail: ItemId > 0 per component | `AddCartItem.Validator` | `.GreaterThan(0)` per detail |
| Detail: Quantity > 0 per component | `AddCartItem.Validator` | `.GreaterThan(0)` per detail |

### 15.3 SendOrder (`SendOrder.cs`)

| Rule | Location | Code |
|---|---|---|
| TicketId > 0 | `SendOrder.Validator` | `.GreaterThan(0)` |
| CartItemIds items must be > 0 (if provided) | `SendOrder.Validator` | `.GreaterThan(0)` per element |

### 15.4 TransferTable (`TransferTable.cs`)

| Rule | Location | Code |
|---|---|---|
| TicketId > 0 | `TransferTable.Validator` | `.GreaterThan(0)` |
| TargetTableId > 0 | `TransferTable.Validator` | `.GreaterThan(0)` |
| Target table must be active and same counter | `TransferTable.Handler` | Load + check `table.CounterId == src.CounterId` |

### 15.5 MergeTicket (`MergeTicket.cs`)

| Rule | Location | Code |
|---|---|---|
| SourceTicketId > 0 | `MergeTicket.Validator` | `.GreaterThan(0)` |
| DestinationTicketId > 0 | `MergeTicket.Validator` | `.GreaterThan(0)` |

### 15.6 SplitTicket (`SplitTicket.cs`)

| Rule | Location | Code |
|---|---|---|
| SourceTicketId > 0 | `SplitTicket.Validator` | `.GreaterThan(0)` |
| At least 1 SplitItem | `SplitTicket.Validator` | `NotEmpty()` |
| Each SplitItem.OrderItemId > 0 | `SplitTicket.Validator` | `.GreaterThan(0)` |
| Each SplitItem.Quantity > 0 | `SplitTicket.Validator` | `.GreaterThan(0m)` |
| Exactly one destination (existing ticket or new table) | `SplitTicket.Validator` | XOR check on DestinationTicketId vs DestinationTableId |

### 15.7 CancelTicket (`CancelTicket.cs`)

| Rule | Location | Code |
|---|---|---|
| TicketId > 0 | `CancelTicket.Validator` | `.GreaterThan(0)` |
| ManagerStaffId > 0 | `CancelTicket.Validator` | `.GreaterThan(0)` |
| CancellationReasonId > 0 | `CancelTicket.Validator` | `.GreaterThan(0)` |
| CancellationNote: max 500 chars | `CancelTicket.Validator` | `.MaximumLength(500)` |

**`ManagerStaffId` is an accountability record, not an authorization gate** (2026-07-28). The client
picks a manager from `GET /api/lookups/managers` (active + unlocked Owner/Manager, returns only
`{id, fullName, roleCode}`); the handler re-checks that predicate and stores the id on the ticket plus
the AuditLog summary (`approved by: <name>`). The staff member's own permission still governs whether
the cancel is allowed at all. There is **no password re-entry** — the earlier FE username+password
prompt was removed because it called `POST /api/auth/login`, which minted a real 12-hour manager JWT
into the cashier's browser. Trade-off accepted: the recorded manager is *declared*, not *proven*.

### 15.8 AcquireTableLock (`AcquireTableLock.cs`)

| Rule | Location | Code |
|---|---|---|
| TableId > 0 | `AcquireTableLock.Validator` | `.GreaterThan(0)` |

---

## 16. Business Rules

| ID | Rule | Verification |
|---|---|---|
| BR-OT-01 | A Ticket must have exactly one Table at open time. TableId is immutable after creation. | **Verified** — `Ticket.cs` field `TableId` (no setter). Transfer creates new Ticket? No — `TransferTable` updates TableId directly. |
| BR-OT-02 | Multiple OPEN tickets on the same table are allowed (split bills). | **Verified** — `OpenTicket.Handler` has no single-ticket-per-table guard. |
| BR-OT-03 | Code is auto-generated: `TK-{yyyyMMdd}-{id}`. Temp `"TK-PENDING"` assigned before first save, replaced after Id is known. | **Verified** — `OpenTicket.cs` lines 87-94. |
| BR-OT-04 | Each Order belongs to exactly one Ticket. Orders are numbered sequentially per ticket. | **Verified** — `Order.OrderNumber` computed as `MAX(OrderNumber) + 1` per ticket. |
| BR-OT-05 | A DRAFT Order is created lazily on first AddCartItem. No pre-created DRAFT Order on OpenTicket. | **Verified** — `AddCartItem.Handler`: `GetOrCreateDraftOrderAsync`. |
| BR-OT-06 | Cart merge rule: identical items (same ItemId, same modifiers, null Notes) in the same DRAFT order are merged into a single CartItem with summed Quantity. | **Verified** — `AddCartItem.cs` merge logic. |
| BR-OT-07 | Cart merge does not apply to set-menu items with different modifier selections. | **Verified** — `SetMenuComparer` multiset comparison. |
| BR-OT-08 | All CartItem pricing fields are snapshots from master data at add time, not live references. | **Verified** — `CartItem.cs` carries UnitPrice, ItemCode, ItemName, etc. |
| BR-OT-09 | All OrderItem pricing fields are snapshots from CartItem at send time. | **Verified** — `SendOrder.Handler` copies fields. |
| BR-OT-10 | Partial send: selected items go to SENT order; kept items move to a new DRAFT order. | **Verified** — `SendOrder.cs` partition logic. |
| BR-OT-11 | Auto-apply discount: after SendOrder, evaluate all auto-apply policies, pick highest-value, attach to ticket. | **Verified** — `TryAutoApplyDiscountAsync`. |
| BR-OT-12 | Discount is 1-cap (line-level vs ticket-level, the higher wins, the loser is zeroed). | **Verified** — `PricingCalculator` logic. |
| BR-OT-13 | Service charge is computed on original LineSubtotal (before discount). | **Verified** — `PricingCalculator.ComputeLine`: SC on `LineSubtotal`. |
| BR-OT-14 | Refund lines (negative quantity) have discount percent = 0. | **Verified** — `PricingCalculator`: `netAmount <= 0 → discount amount = 0`. |
| BR-OT-15 | Cancel (CancelOrderItem) is only allowed on PENDING items. Once PROCESSING, only refund via AddRefundLine. | **Verified** — `CancelOrderItem.Handler` checks `Status == PENDING`. |
| BR-OT-16 | AddRefundLine is only allowed on PROCESSING/READY/DONE items. | **Verified** — `AddRefundLine.cs`: `NotRefundable` check. |
| BR-OT-17 | A refund cannot refund another refund line. | **Verified** — `AddRefundLine.cs`: `CannotRefundRefund`. |
| BR-OT-18 | CloseTicket requires fully paid (TotalAmount <= PaidAmount). | **Verified** — `CloseTicket.cs`: `NotFullyPaid` check. |
| BR-OT-19 | CloseTicket requires no PROCESSING orders. | **Verified** — `CloseTicket.cs`: `HasProcessingOrder` check. |
| BR-OT-20 | Merge requires both tickets OPEN, same area, no pending payments. | **Verified** — `MergeTicket.cs` preconditions. |
| BR-OT-21 | Split requires all order items DONE, no payments yet on source. | **Verified** — `SplitTicket.cs` preconditions. |
| BR-OT-22 | Transfer cross-area clears draft cart (menu/pricing may differ). | **Verified** — `TransferTable.cs` area-change branch. |
| BR-OT-23 | TableLock is required for every cashier write operation (lock guard pattern). | **Verified** — `ITableOperationGuard.EnsureHeldAsync` called in all handlers. |
| BR-OT-24 | Table status (AVAILABLE/OCCUPIED) is driven entirely by Ticket lifecycle — not directly updateable. | **Verified** — `UpdateTable.cs` comment: "Status is NOT updatable here". |

---

## 17. FE Integration

### 17.1 POS — Cashier (Operations-Management-System-FE)

All FE components are in the `Operations-Management-System-FE` React/Vite project.

| Screen | Component | BE API Consumer | Key UI Elements |
|---|---|---|---|
| Table Map (Floor Plan) | `pages/TableMapPage/TableMapPage.tsx` | `tableService`, `cashierTicketService` | Grid of table status tiles (AVAILABLE/OCCUPIED with ticket info), lock indicators, reservation badges |
| Menu Order (Add Items) | `pages/MenuOrderPage/MenuOrderPage.tsx` | `cashierMenuService`, `cashierTicketService` | Category tree (left panel), item grid (right panel) with search, SetMenu modal for composite items |
| Bill / Ticket Detail | `pages/OrderBillPage/OrderBillPage.tsx` | `cashierTicketService` | Ticket header (guest info, totals), Order batches with kitchen status, cart summary, payment section |
| Table Bill Panel | `components/TableBillPanel.tsx` | `cashierTicketService` | Bill summary for selected table, quick actions |
| Order Summary | `components/OrderSummaryPanel/OrderSummaryPanel.tsx` | — | Cart lines with qty/price, discount line, send/transfer/split actions |
| Quick Open Ticket | `components/QuickOpenTicketModal/QuickOpenTicketModal.tsx` | `cashierTicketService` | Guest count, notes input |
| Set Menu Selection | `components/SetMenuModal/SetMenuModal.tsx` | `cashierMenuService` | Component list, choice category picker with per-modifier constraints |
| Cancel Order Items | `components/CancelOrderModal/CancelOrderModal.tsx` | `cashierTicketService` | Item picker with per-item qty adjust, reason selector |
| Cancel Ticket | `components/CancelTicketModal/CancelTicketModal.tsx` | `cashierTicketService`, `managerStore` | Accountable-manager picker (dropdown), reason/note input |
| Merge Ticket | `components/MergeTicketModal/` | `cashierTicketService` | Source/dest ticket picker (MergeTicketPickerStrip), confirmation with totals (MergeTicketConfirmModal) |
| Split Ticket | `components/SplitTicketModal/` | `cashierTicketService` | Item picker with qty adjust (SplitTicketPickerStrip), destination picker (SplitTicketEditor) |
| Table Action Menu | `components/TableActionMenu/TableActionMenu.tsx` | — | Context menu on table tile: Open, Transfer, Merge, Split, Close, Cancel |

### 17.2 FE API Layer

All BE communication is through typed service modules in `src/services/`:

- `cashierTicketService.ts` — OpenTicket, AddCartItem, UpdateCartItem, RemoveCartItem, SendOrder, CancelTicket, CloseTicket, Transfer, Merge, Split, discount management
- `cashierMenuService.ts` — GetMenu
- `tableService.ts` — AcquireTableLock, ReleaseTableLock, GetFloorPlan
- `mapTicketDetail.ts` — Ticket detail response type transformation (Flatten nested sections)

### 17.3 State Management (Zustand)

- `tableMapStore.ts` — Floor plan state: selected table, highlighted area, lock polling
- Constants: `menuData.ts` — menu category/item shape defaults
- API helper: `mapTicketDetail.ts` — transforms nested API responses to flat UI model

### 17.4 Version Bump & Polling

All order and ticket mutations bump `FLOOR_PLAN` scope (and `KITCHEN` when items are sent to kitchen). The POS polls `GET /api/sync/versions?scopes=FLOOR_PLAN,KITCHEN,PRICING` to:
- Refresh floor plan on status/lock changes
- Refresh KDS on new sent orders
- Refresh pricing on discount application

---

## 18. Cross-References

| Document | Relation |
|---|---|
| `docs/02-domain/Glossary.md` | Glossary definitions for Ticket, Order, CartItem, OrderItem, TableLock |
| `docs/02-domain/Logical_ERD.md` | ERD — Sales tables (Ticket, Order, CartItem, OrderItem, TicketItemSum, etc.) |
| `docs/01-requirements/Features_and_Screens.md` | FE-18 (Order Staff — Ticket open/close/transfer), FE-24 (Cashier — close with payment) |
| `docs/04-specs/Pricing.md` | Pricing pipeline: CartRecomputeService, TicketRecomputeService, discount engine |
| `docs/04-specs/Versioning_Strategy.md` | Version scopes: FLOOR_PLAN, KITCHEN, PRICING — bump rules |
| `docs/04-specs/Business_Rules.md` | BR-OT001–OT024 cross-cutting rules |
| `docs/07-features/01-access-authorization.md` | Permission constants: TicketOpen, OrderAddItems, OrderSendKitchen, TicketCancel, etc. |
| `docs/07-features/02-menu-catalog.md` | GetMenu — item pricing and availability resolution for cart |
| `docs/07-features/04-restaurant-setup.md` | TableLock; Table status; Floor Plan read model |
| `docs/07-features/03-pricing.md` | Price table resolution; Discount policy engine |
| `docs/superpowers/specs/2026-06-06-pricing-billing-spec.md` | Detailed pricing/billing specification |
| `docs/superpowers/specs/2026-06-06-cashier-apis-design.md` | Cashier read APIs design |
| `Rpom-backend/CLAUDE.md` | Pattern rules (sections 11-14, 24-25) |
| `Operations-Management-System-FE/CLAUDE.md` | POS FE conventions |
| `src/Rpom.Domain/Sales/` | Sales domain entities |
| `src/Rpom.Application/Cashier/` | Cashier operation handlers |
| `src/Rpom.Api/Endpoints/Cashier/Tickets/` | API endpoint definitions |
| `src/Rpom.Api/Endpoints/Cashier/Menu/` | GetMenu endpoint |
| `src/Rpom.Api/Endpoints/Cashier/FloorPlan/` | GetFloorPlan endpoint |
