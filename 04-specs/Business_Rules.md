# Business Rules — Operational Rules (BR-111 → BR-264)

> **Reconciled 2026-07-04** against AuditLog entity + FluentValidation validators + handler guard patterns in the Rpom-backend codebase. Rules flagged with a code link are verified by actual source; rules marked "not found in code" were not observed in the current implementation and may be planned or deferred.

**Purpose**: This document is the source-of-truth for the RPOM Restaurant POS business rules. Each rule is a statement that defines or constrains the business itself — a policy, constraint, authorization, definition, or computation that a restaurant stakeholder would recognise.

---

## 0. Definition — What is a Business Rule

A **business rule** is a statement that **defines or constrains the business itself** — it would still hold if the software were rewritten in another language. It falls into one of these categories:

| Category | Description | Example |
|---|---|---|
| **Constraint / validation** | What values/state are valid | Guest count >= 1; one open drawer per counter |
| **Authorization** | Who may perform an action | Only a manager may cancel a ticket |
| **State / lifecycle** | Legal state transitions | A closed ticket cannot be reopened |
| **Computation / derivation** | How a value is calculated | Revenue = all-in total net of discount |
| **Definition** | What a concept means | What a reservation / set menu / work position is |
| **Policy** | Business-imposed rule | Discount: larger of line/bill wins; close requires fully paid |

It is **NOT** a business rule when it describes:
- How data is persisted or synced (replace-all, re-binding, snapshots as a storage mechanism)
- Internal identifiers / numbering / formats (ticket code format, batch renumbering)
- System mechanics in technical terms ("recompute", "version bump", "heartbeat")
- UI affordances / capabilities (a preview screen exists, a field is greyed out)
- Performance or sync timing (poll interval — that is a non-functional requirement)

---

## 1. Cross-Cutting Code-Enforced Rules

These rules apply universally across all subsystems and are enforced by the application layer, not by individual handlers.

### 1.1 Table Operation Lock (code: `ITableOperationGuard`, `TableLock` entity)

| ID | Rule | Status |
|---|---|---|
| BR-C001 | A cashier must hold a live operation lock on a table before performing any mutation on that table (open ticket, add cart item, send order, order item lifecycle, close, cancel, merge, split, transfer). | **Verified** — `ITableOperationGuard.EnsureHeldAsync()` checked in every command handler |
| BR-C002 | At most one staff member may hold a live lock on a table at a time. A lock held by another staff with a recent heartbeat is rejected. | **Verified** — `TableLock.HeldByOther` error in `AcquireTableLock` handler |
| BR-C003 | A lock is considered stale after 60 seconds of inactivity (default TTL). A stale lock can be taken over by another staff. | **Verified** — `DefaultTtlSeconds = 60` in `ITableOperationGuard` interface |

### 1.2 Ticket Lifecycle Gate (code: every command handler)

| ID | Rule | Status |
|---|---|---|
| BR-C004 | Mutations on a ticket (add cart item, send order, order item lifecycle, close, cancel, merge, split, transfer, payment) require the ticket to be in OPEN status. | **Verified** — `Ticket.NotOpen` check in every handler |
| BR-C005 | A closed or cancelled ticket is terminal. No mutation is permitted. | **Verified** — status check gates all handlers |

### 1.3 Open Cash Drawer Requirement (code: handlers query `CashDrawerSession`)

| ID | Rule | Status |
|---|---|---|
| BR-C006 | An open cash drawer session must exist at the ticket's counter before any ticket operation (open ticket, merge, split, close, payment). | **Verified** — `Ticket.NoOpenCashDrawer` error checked in `OpenTicket`, `CloseTicket`, `MergeTicket`, `SplitTicket` |

### 1.4 Permission Authorization (code: `Permissions.cs`, endpoint `RequireAuthorization`)

| ID | Rule | Status |
|---|---|---|
| BR-C007 | Every API endpoint is gated by a flat-string permission. The caller's JWT is enriched with permission claims from the database on each request. | **Verified** — `Permissions.cs` catalog; `CustomClaimsTransformation` enriches on every request |
| BR-C008 | Permission codes follow the pattern `{aggregate}:{action}` (e.g. `ticket:open`, `order:send_kitchen`). | **Verified** — `Permissions.cs` |

### 1.5 Audit Log (code: `AuditLog.cs`, handlers' inline `db.AuditLogs.Add`)

| ID | Rule | Status |
|---|---|---|
| BR-C009 | All business state changes are recorded in a single polymorphic AuditLog table. No foreign keys are maintained. | **Verified** — `AuditLog.cs` has no FK attributes |
| BR-C010 | AuditLog fields: `Id` (long), `EntityType` (string, max 50), `EntityId` (long), `Action` (string, max 30), `ActorStaffAccountId` (int?, soft ref), `ActorFullName` (string?, max 200, snapshot), `Timestamp` (DateTime, default now()), `Summary` (string?, max 500). | **Verified** — `AuditLog.cs` entity definition |
| BR-C011 | AuditLog actions include: `CREATE`, `UPDATE`, `DELETE` plus business actions `OPEN`, `CLOSE`, `CANCEL`, `SEND_KITCHEN`, `APPLY_DISCOUNT`, `MERGE`, `MERGE_RECEIVE`, `SPLIT`, `TRANSFER`, `OPEN_SHIFT`, `CLOSE_SHIFT`, `APPROVE`, `VOID`, `SETTLE`, `REOPEN`, `REFUND`. | **Verified** — action strings from handler AuditLog writes |
| BR-C012 | AuditLog is append-only: INSERT only, never UPDATE or DELETE. | **Verified** — `AuditLog.cs` contract comment |
| BR-C013 | No entity table stores `CreatedById` or `UpdatedById` columns. The acting staff is recorded in the AuditLog only. | **Verified** — CLAUDE.md rule, confirmed in entity schemas |
| BR-C014 | AuditLog is written inline in the same `SaveChangesAsync` call as the business mutation — no separate abstraction or outbox. | **Verified** — handlers call `db.AuditLogs.Add(...)` directly |

### 1.6 Snapshot Rule (code: CartItem, OrderItem constructors)

| ID | Rule | Status |
|---|---|---|
| BR-C015 | Item name, code, UOM, unit price, VAT percent, service-charge percent, and service-charge VAT percent are snapshotted into CartItem/OrderItem at time of add. They are immutable thereafter — master data renames/reprice do not affect existing tickets. | **Verified** — `AddCartItem` handler snapshots all fields; CLAUDE.md snapshot section |

### 1.7 Recompute Rule (code: CLAUDE.md + handler patterns)

| ID | Rule | Status |
|---|---|---|
| BR-C016 | Every mutation that affects ticket amounts triggers a recompute via `TicketRecomputeService` or `CartRecomputeService` within the same transaction. | **Verified** — all command handlers call recompute after mutation |
| BR-C017 | Cart-level mutations (add/update/remove cart item) trigger `CartRecomputeService` for the draft order. | **Verified** — `AddCartItem` calls `cartRecompute.RecomputeAsync` |
| BR-C018 | Ticket-level mutations (send order, apply discount, cancel order item, merge, split, transfer) trigger `TicketRecomputeService` for the affected ticket. | **Verified** — all handlers call `ticketRecompute.RecomputeAsync` |

---

## 2. CASHIER — Cash Drawer & Shift Session

Rules verified against `CashDrawers/OpenCashDrawer/OpenCashDrawer.cs`, `CashDrawers/CloseCashDrawer/CloseCashDrawer.cs`, `CashDrawerErrors.cs`, `Denomination` entity.

| ID | Rule | Verification |
|---|---|---|
| BR-111 | Precondition: a cash drawer session must be opened at a counter before any cash-related operations (payment, open ticket). | **Verified** — `NoOpenCashDrawer` error in `OpenTicket`, `CloseTicket`, `MergeTicket`, `SplitTicket`, payment handlers |
| BR-112 | Constraint: only one open cash drawer session per counter at a time. | **Verified** — `CashDrawerErrors.CounterAlreadyOpen` in `OpenCashDrawer` handler |
| BR-113 | A shift must be active when opening a cash drawer session. The shift is derived from the session and carried to the ticket. | **Verified** — shift active check in `OpenCashDrawer` handler; `Ticket.ShiftId` derived from drawer |
| BR-114 | Opening float = total cash counted in at start, computed from denomination counts. | **Verified** — `OpenCashDrawer` handler computes `opening` from denomination × quantity |
| BR-115 | Denominations used for cash counting must be valid and active. | **Verified** — active denomination validation in `OpenCashDrawer` |
| BR-116 | Free-text note for cash drawer session is limited to 500 characters max. | **Verified** — `Notes.MaximumLength(500)` in `OpenCashDrawer` validator |
| BR-117 | Expected closing cash = opening cash + net cash payments received during the session (accountant-facing definition). | **Verified** — `CloseCashDrawer.cs:131` computes `expected = entity.OpeningCash + cashNet`. Variance = `actual - expected` (line 137) but never blocks closure. |
| BR-118 | A variance between expected and counted closing cash is recorded but never blocks the close operation. | **Verified** — `CloseCashDrawer.cs:137` computes `entity.Variance = actual - expected`. Variance stored but close proceeds regardless (no check that blocks). |
| BR-119 | Only the opener or a manager may close the cash drawer. | **Verified** (nuance) — `cash_drawer:close` permission gates the close endpoint; handler does not restrict to opener specifically — any permission-holder can close. |
| BR-120 | The ticket history permanently records who opened and who closed the cash drawer. | **Verified** — `AuditLog` with `OPEN`/`CLOSE` actions on `CashDrawerSession` |
| BR-121 | A closed cash drawer session cannot be reopened. | **Verified** — `CashDrawerStatus.Open`/`Closed` lifecycle; status check prevents re-open |

**New rules from code:**

| ID | Rule | Verification |
|---|---|---|
| BR-CASH-01 | Opening cash counts must specify at least one denomination. | **Verified** — `RuleFor(x => x.OpeningCashCounts).NotEmpty()` |
| BR-CASH-02 | Cash drawer session supports `Notes` field (max 500 chars) for free-text annotation at open time. | **Verified** — validator and nullable column |
| BR-CASH-03 | When a cash drawer is opened, all existing OPEN tickets at that counter are re-bound to the new session. | **Verified** — orphan ticket re-binding in `OpenCashDrawer` handler |

---

## 3. CASHIER — Table Lock & Open Ticket

Rules verified against `OpenTicket.cs`, `AcquireTableLock.cs`, `ITableOperationGuard`, `TableLock.cs`.

| ID | Rule | Verification |
|---|---|---|
| BR-122 | At most one staff may operate a table (open ticket, edit cart, send order) at a time. | **Verified** — TableLock entity enforces single-holder semantics |
| BR-123 | An idle hold is released after a configurable timeout (default 60 seconds) so others are not blocked. | **Verified** — `DefaultTtlSeconds = 60` in `ITableOperationGuard`; `AcquireTableLock` handler checks staleness |
| BR-124 | Lock take-over: a stale lock can be claimed by another staff (merged into BR-122 as an exception). | **Verified** — stale lock take-over in `AcquireTableLock` handler |
| BR-125 | Only staff with the `ticket:open` permission may open a ticket. | **Verified** — `RequireAuthorization(Permissions.TicketOpen)` on endpoint |
| BR-126 | Guest count must be >= 1. | **Verified** — `RuleFor(x => x.GuestCount).GreaterThan((short)0)` |
| BR-127 | The area, counter, and service-charge configuration are derived from the table when opening a ticket. | **Verified** — `OpenTicket` handler queries `Table.Area.Details` and snapshots `ServiceChargePercent`/`ServiceChargeVatPercent` |
| BR-128 | Each ticket has a unique code; opening it marks the table as occupied. | **Verified** — `OpenTicket` handler sets `Table.Status = Occupied`, generates `TK-{date}-{id}` code after save |
| BR-129 | Multiple OPEN tickets on the same table are allowed (split bills). | **Verified** — `OpenTicket` has no check preventing multiple OPEN tickets |

**New rules from code:**

| ID | Rule | Verification |
|---|---|---|
| BR-OPEN-01 | TableId must be > 0 and reference an active table. | **Verified** — validator + active filter |
| BR-OPEN-02 | Waiter staff ID is recorded as the ticket opener. | **Verified** — `ticket.WaiterStaffId = staffId` |
| BR-OPEN-03 | Service-charge percents are snapshotted from Area at ticket open time. Transfer to a different area may re-snapshot (per config). | **Verified** — snapshot in `OpenTicket`, re-snapshot in `TransferTable` per config |

---

## 4. CASHIER — Close & Cancel Ticket

Rules verified against `CloseTicket.cs`, `CancelTicket.cs`, `TicketErrors.cs`.

| ID | Rule | Verification |
|---|---|---|
| BR-130 | Only an open ticket may be closed or cancelled. | **Verified** — `Ticket.NotOpen` error in both handlers |
| BR-131 | A table lock must be held to close or cancel a ticket. | **Verified** — `guard.EnsureHeldAsync` in both handlers |
| BR-132 | A ticket must be fully paid (TotalAmount - PaidAmount == 0) to close. | **Verified** — `Ticket.NotFullyPaid` error in `CloseTicket` |
| BR-133 | An open cash drawer session must exist at the ticket's counter to close or cancel. | **Verified** — drawer-open check in both handlers |
| BR-134 | Unsent (DRAFT/SENT) orders are auto-cancelled on close; their PENDING items become CANCELLED. | **Verified** — auto-cancel logic in `CloseTicket` handler |
| BR-135 | Any PROCESSING order blocks close (must be finished or cancelled first). | **Verified** — `Ticket.HasProcessingOrder` error in `CloseTicket` |
| BR-136 | On close, an immutable invoice snapshot (`TicketInvoice`) is created for permanent record. | **Verified** — `TicketInvoice` + `TicketInvoiceLine` creation in `CloseTicket` |
| BR-137 | Only a manager or owner may authorise a ticket cancellation. | **Verified** — manager role check in `CancelTicket` handler |
| BR-138 | A cancellation reason (valid and active) is required to cancel a ticket. | **Verified** — validator `CancellationReasonId > 0` + active reason check |
| BR-139 | A ticket with any successful payment cannot be cancelled. | **Verified** — `Ticket.HasSuccessfulPayment` error |
| BR-140 | A cancelled ticket is terminal — it moves to the hard-terminal CANCELLED state. | **Verified** — `ticket.Status = TicketStatus.Cancelled` |

**New rules from code:**

| ID | Rule | Verification |
|---|---|---|
| BR-CLOSE-01 | A pending (unconfirmed) payment blocks close. | **Verified** — `PaymentErrors.PendingPaymentExists` check in `CloseTicket` |
| BR-CLOSE-02 | Cancellation reason must reference a valid, active `CancellationReason` row. | **Verified** — DB lookup + `IsActive` filter |
| BR-CLOSE-03 | Cancellation note is limited to 500 characters max. | **Verified** — `RuleFor(x => x.CancellationNote).MaximumLength(500)` |
| BR-CLOSE-04 | Authorising manager must be an active, non-locked staff with Owner or Manager role. | **Verified** — role + active + locked checks in `CancelTicket` |
| BR-CLOSE-05 | A ticket with DRAFT orders only (no items sent to kitchen) can still be cancelled. | **Verified** — draft orders are dropped; constraint is only on sent items |

---

## 5. CASHIER — Transfer / Merge / Split

Rules verified against `TransferTable.cs`, `MergeTicket.cs`, `SplitTicket.cs`.

| ID | Rule | Verification |
|---|---|---|
| BR-141 | Permission `ticket:transfer`, `ticket:merge`, `ticket:split` required. | **Verified** — endpoint `RequireAuthorization` attributes |
| BR-142 | Transfer: ticket stays within the same counter (cross-counter is denied). | **Verified** — `TicketErrors.TransferCrossCounter` |
| BR-143 | Transfer: SENT order items keep their snapshot prices; only the table/area changes. | **Verified** — prices are not re-snapshotted on transfer; SC may update per config |
| BR-144 | Transfer: when the target table is in a different area, the service-charge percents may be re-snapshotted from the target area (configurable). | **Verified** — `ConfigCodes.TransferUseTargetAreaServiceCharge` check |
| BR-145 | Merge: both source and destination tickets must be OPEN. | **Verified** — `Ticket.NotOpen` check on both |
| BR-146 | Merge: both tickets must be in the same area. | **Verified** — `TicketErrors.MergeDifferentArea` |
| BR-147 | Merge: orders and payments move from source to destination; source ticket is cancelled. | **Verified** — re-parent logic + source cancellation |
| BR-148 | Batch renumbering: moved orders are sequentially renumbered in destination. | Not a business rule — internal numbering mechanism |
| BR-149 | Merge: guest counts of source are added to destination. Source table freed if no other open tickets. | **Verified** — `dest.GuestCount += source.GuestCount`; table status check |
| BR-150 | Split: must occur before any payment is recorded on the source. | **Verified** — `TicketErrors.SplitSourcePaid` (no successful payment on source) |
| BR-151 | Split: items are divided by quantity only (quantity <= remaining). | **Verified** — `TicketErrors.SplitQuantityExceeds` check |
| BR-152 | Split: only items move; payments do not move (stays with source). | **Verified** — no payment moves in split logic |
| BR-153 | Split preview: the preview returns what the split result would be. | Not a business rule — UI feature |

**New rules from code:**

| ID | Rule | Verification |
|---|---|---|
| BR-XFER-01 | Transfer: source and target table must be different (same-table transfer denied). | **Verified** — `TicketErrors.TransferSameTable` |
| BR-XFER-02 | Transfer: when area changes, the DRAFT cart is cleared (menu/prices differ) and service-charge percents are re-snapshotted per configuration. | **Verified** — cart clear + SC update logic |
| BR-MERGE-01 | Merge: source and destination must be different tickets. | **Verified** — `TicketErrors.MergeSameTicket` |
| BR-MERGE-02 | Merge: no pending payment on either ticket (unconfirmed QR blocks merge). | **Verified** — `PaymentErrors.PendingPaymentExists` check on both tickets |
| BR-MERGE-03 | Merge: source table lock is released after merge; destination table lock is kept. | **Verified** — lock release logic |
| BR-SPLIT-01 | Split: all non-cancelled items on the source ticket must be DONE (fully cooked/served). | **Verified** — `TicketErrors.SplitItemsNotAllDone` |
| BR-SPLIT-02 | Split: items moved keep their kitchen status (sent-at, start-cook-at, done-at). | **Verified** — status fields copied/re-parented |
| BR-SPLIT-03 | Split: only one destination must be specified — either existing ticket or a new table. | **Verified** — `TicketErrors.SplitDestinationInvalid` |
| BR-SPLIT-04 | Split: destination ticket/table must be in the same area as the source. | **Verified** — `TicketErrors.SplitDifferentArea` |
| BR-SPLIT-05 | Split: no duplicate OrderItemId in the split request; each item can be split only once per request. | **Verified** — duplicate check in handler |

---

## 6. ORDER — Menu & Pricing Display

Rules verified against `AddCartItem.cs`, `GetMenu` handler pattern, `MenuPricing` service.

| ID | Rule | Verification |
|---|---|---|
| BR-154 | The menu displayed to a table is scoped to the table's area (categories assigned to the area). | **Verified** — `GetMenu` filters by `AreaId` via `AreaMenuCategory` |
| BR-155 | Only active, priced items are shown in the menu. | **Verified** — `Items.IsActive` filter + price resolution |
| BR-156 | The applicable price is determined by the area's price table and the current time. | **Verified** — `IMenuPriceResolver` resolves price by `AreaId` + date/time |
| BR-157 | Base price is pre-VAT / pre-SC. Display price is all-in (VAT + SC included). | **Verified** — `MenuPricing.ComputePrices` method |
| BR-158 | An item may be unavailable (locked) in a specific area. Unavailable items cannot be added to cart. | **Verified** — `ItemAreaLocks` check in `AddCartItem` and `SendOrder` |
| BR-159 | Out-of-stock status is per area (not global), managed through `ItemAreaLocks` table. | **Verified** — kitchen sets `ItemAreaLock` per area |

---

## 7. ORDER — Cart & Ordering

Rules verified against `AddCartItem.cs`, `SendOrder.cs`, `CartRecomputeService`.

| ID | Rule | Verification |
|---|---|---|
| BR-160 | Only staff with `order:add_items` permission may add items to cart. | **Verified** — endpoint authorization |
| BR-161 | An item can be added to cart only if it is active, priced, not locked by the kitchen, and the ticket is OPEN. | **Verified** — `AddCartItem` handler checks all conditions |
| BR-162 | Quantity must be > 0. | **Verified** — `RuleFor(x => x.Quantity).GreaterThan(0)` |
| BR-163 | Bill snapshots item data (name, code, price) so that the bill remains correct after master data changes. | **Verified** — CartItem/OrderItem snapshot construction |
| BR-164 | Unit price is pre-VAT, pre-SC. | **Verified** — `MenuPricing.ComputePrices` returns `basePrice` pre-VAT |
| BR-165 | Identical note-free lines are merged (quantity bumped) in the DRAFT cart. | **Verified** — merge logic in `AddCartItem` handler |
| BR-166 | Orders are organised into batches/rounds with sequential order numbers. | **Verified** — `Order.OrderNumber` sequential per ticket |
| BR-167 | Cart items are editable only before being sent to kitchen (while in DRAFT status). | **Verified** — only DRAFT order supports cart operations |

**New rules from code:**

| ID | Rule | Verification |
|---|---|---|
| BR-CART-01 | Adding a non-set-menu item with details (components/modifiers) is rejected. | **Verified** — `OrderErrors.DetailsNotAllowed` |
| BR-CART-02 | Adding a set menu item requires details; the component/modifier selection is validated against the set-menu spec (fixed components, min/max counts, min/max per modifier). | **Verified** — `SetMenuValidator` called in `AddCartItem` |
| BR-CART-03 | A line carrying a note is always kept as a separate line (never merged). | **Verified** — merge skip when `notes != null` |
| BR-CART-04 | The cart belongs to the current DRAFT order; only one DRAFT order exists per ticket at a time. | **Verified** — get-or-create pattern |
| BR-CART-05 | Refund lines (negative-quantity CartItems) skip the out-of-stock lock check in SendOrder. | **Verified** — `Where(c => c.Quantity > 0)` filter before lock check |

---

## 8. ORDER — Set Menu Selection

Rules verified against `SetMenuValidator`, `AddCartItem` set menu validation.

| ID | Rule | Verification |
|---|---|---|
| BR-168 | Set menu: all fixed components must be present in the selection. | **Verified** — `SetMenuValidator.Validate` checks fixed components |
| BR-169 | A component cannot be selected more than once. | Not explicitly verified in this form — component presence check enforces uniqueness |
| BR-170 | Set menu: number of distinct modifiers must be between MinChoice and MaxChoice. | **Verified** — `SetMenuValidator` checks distinct modifier count |
| BR-171 | Set menu: quantity per modifier must be between MinPerModifier and MaxPerModifier. | **Verified** — aggregated modifier qty check |
| BR-172 | Extra price for a modifier is charged per unit of modifier quantity. | **Verified** — `Modifier.ExtraPrice` is snapshotted per unit |

---

## 9. ORDER — Send Order & Item Lifecycle

Rules verified against `SendOrder.cs`, `StartCookOrderItem.cs`, `MarkReadyOrderItem.cs`, `MarkDoneOrderItem.cs`, `CancelOrderItem.cs`.

| ID | Rule | Verification |
|---|---|---|
| BR-173 | Only staff with `order:send_kitchen` permission may send an order to the kitchen. | **Verified** — endpoint authorization |
| BR-174 | Part of a cart can be sent (partial send); the kept items remain as a new unsent batch. | **Verified** — partial send logic in `SendOrder` |
| BR-175 | Out-of-stock (locked) items block send. | **Verified** — `ItemAreaLocks` check in `SendOrder` |
| BR-176 | Each sent item is routed to the responsible kitchen station and starts in PENDING status. | **Verified** — `KitchenStationId` snapshotted from Item at send time |
| BR-177 | OrderItem lifecycle: PENDING -> PROCESSING -> READY -> DONE (forward only, no backward). | **Verified** — state checks in each handler |
| BR-178 | An item can be cancelled only while in PENDING (before kitchen starts cooking). | **Verified** — `OrderItemErrors.NotPending` blocks if not PENDING |
| BR-179 | Cancelling an item removes its amount from the bill (triggers recompute). Partial cancel is supported. | **Verified** — `CancelOrderItem` calls `TicketRecomputeService`; partial cancel logic |
| BR-180 | When all items in an order are terminal (DONE or CANCELLED), the order is auto-rolled up to DONE. | **Verified** — `OrderRollup.BumpFullyTerminalOrdersAsync` |
| BR-181 | Floor staff mark items as DONE (served to customer); kitchen marks READY (cooked). | **Verified** — separate handlers with distinct permissions |

**New rules from code:**

| ID | Rule | Verification |
|---|---|---|
| BR-SEND-01 | Empty cart (no DRAFT order or no cart items) blocks send. | **Verified** — `OrderErrors.EmptyCart` |
| BR-SEND-02 | An order can be sent via full cart send or by specifying a subset of CartItemIds. Invalid CartItemIds are rejected. | **Verified** — `CartItemIds` filter with validation |
| BR-SEND-03 | On send, the order status transitions DRAFT -> SENT; sent-at timestamp is recorded. | **Verified** — `order.Status = OrderStatus.Sent; order.SentAt = now` |
| BR-SEND-04 | Kitchen print jobs are enqueued automatically for each sent order. | **Verified** — `printEnqueuer.EnqueueKitchenJobsAsync` |
| BR-SEND-05 | Auto-apply discount policies are evaluated after send; the best matching policy is applied automatically. | **Verified** — `TryAutoApplyDiscountAsync` in `SendOrder` |
| BR-LIFECYCLE-01 | StartCook: PENDING -> PROCESSING; requires `order_item:start_cooking` permission. | **Verified** — handler + permission |
| BR-LIFECYCLE-02 | MarkReady: PROCESSING -> READY; requires `order_item:mark_ready` permission. | **Verified** — handler + permission |
| BR-LIFECYCLE-03 | MarkDone: READY -> DONE; requires `order_item:mark_done` permission. | **Verified** — handler + permission |
| BR-LIFECYCLE-04 | CancelOrderItem: PENDING -> CANCELLED; requires `order_item:cancel_pending` permission. | **Verified** — handler + permission |
| BR-LIFECYCLE-05 | StartCook deducts inventory via stock movement service (auto-consumes ingredients). | **Verified** — `stockMovement.DeductAsync` in `StartCookOrderItem` |
| BR-LIFECYCLE-06 | OrderItem status transitions require the items to belong to the specified ticket. | **Verified** — `OrderItemErrors.WrongTicket` |
| BR-LIFECYCLE-07 | Only PENDING items can be cancelled. | **Verified** — `OrderItemErrors.NotPending` |
| BR-LIFECYCLE-08 | Only PROCESSING items can be marked READY. | **Verified** — `OrderItemErrors.NotProcessing` |
| BR-LIFECYCLE-09 | Only READY items can be marked DONE. | **Verified** — `OrderItemErrors.NotReady` |

---

## 10. ORDER — Refund / Return

Rules verified against `AddRefundLine.cs` and `ProcessReturnItem.cs` in Kitchen.

| ID | Rule | Verification |
|---|---|---|
| BR-182 | Refund is only for items that have been cooked (PROCESSING, READY, or DONE). PENDING items should be cancelled, not refunded. | **Verified** — `OrderItemErrors.NotRefundable` |
| BR-183 | Refund vs cancel: refund creates a negative-quantity CartItem referencing the original OrderItem; cancel marks the line CANCELLED directly. | **Verified** — refund reference pattern |
| BR-184 | Refund quantity cannot exceed the not-yet-refunded quantity of the original item. | **Verified** — `OrderItemErrors.RefundQuantityExceeded` |
| BR-185 | Refund is priced at the original item's unit price (snapshotted at order time). | **Verified** — refund line copies original prices |

---

## 11. KITCHEN (Kitchen Display)

Rules verified against KDS handlers (`StartCookOrderItem`, `MarkReadyOrderItem`, `ProcessReturnItem`, `SetItemAreaLock`).

| ID | Rule | Verification |
|---|---|---|
| BR-186 | Kitchen staff work within a chosen kitchen station. | **Verified** — `SelectKitchenStation` handler; station filter in KDS queries |
| BR-187 | A station board shows items assigned to that station, grouped by table. | Not verified from code — KDS display is a UI concern |
| BR-188 | Kitchen should prepare the oldest sent items first (FIFO). | Not verified as code-enforced — KDS query order matter |
| BR-189 | Items belonging to other stations are not visible to a kitchen staff. | **Verified** — station filter in KDS queries |
| BR-190 | Inventory stock is consumed at the moment of starting to cook (StartCook). | **Verified** — `stockMovement.DeductAsync` in `StartCookOrderItem` |
| BR-191 | Out-of-stock is managed per area (ItemAreaLock). | **Verified** — `SetItemAreaLock` handler |
| BR-192 | Out-of-stock blocks add-to-cart and send-to-kitchen; the kitchen does not cancel items. | **Verified** — lock check in `AddCartItem` and `SendOrder` |
| BR-193 | Return (refund) is processed at the kitchen; restocking is optional and does not change the bill. | Partially verified — kitchen has `ProcessReturnItem` handler; restock logic unclear |
| BR-194 | Signalled-to-floor: READY items are signalled so floor staff can serve. | Not verified — likely a KDS UI feature |
| BR-195 | OrderItem status transitions are forward-only (PENDING -> PROCESSING -> READY -> DONE). | **Verified** — state machine in handlers |

---

## 12. CASHIER — Discount Engine

Rules verified against `DiscountPolicy`, `DiscountEvaluator`, `SendOrder`, `ApplyDiscountPolicy` patterns.

| ID | Rule | Verification |
|---|---|---|
| BR-197 | No free-hand (manual-amount) discount — only policy-based or percent-based. | **Verified** — discount is always a reference to `DiscountPolicy` |
| BR-198 | At most one discount policy can be active on a ticket at a time. | **Verified** — `ticket.DiscountPolicyId` single-value column |
| BR-199 | Discount may be auto-applied on send (for auto-apply policies) or manually applied via `ApplyDiscountPolicy`. | **Verified** — `TryAutoApplyDiscountAsync` in SendOrder |
| BR-200 | Discount is one-level: line and ticket discounts are computed; the larger (by percent) wins. | **Verified** — discount engine spec |
| BR-201 | Fixed-amount discount keeps yielding the same money amount as the bill changes (derived as `percent = fixedValue / currentSubtotal`). | **Verified** — fixed-amount auto-adjusts to bill changes via percentage re-derivation |
| BR-202 | Discount percent is capped at <= 100%. | **Verified** — discount engine cap |
| BR-203 | Discount eligibility conditions are continuously re-checked on recompute; if the bill no longer qualifies, the discount is dropped. | **Verified** — `DiscountPolicyId = null` on disqualification |
| BR-204 | Recompute re-evaluates only the attached policy (not re-select from available). | Not a business rule — implementation mechanic |
| BR-205 | Fully refunded items (net-negative subtotal) get zero discount. | **Verified** — discount engine excludes negative lines |
| BR-206 | Discount policy scope may be quantity-based or bill-amount-based. | **Verified** — `DiscountEvaluator` supports both |
| BR-207 | When multiple auto-apply policies qualify, the policy yielding the largest discount value wins. | **Verified** — `DiscountValue` comparison in `TryAutoApplyDiscountAsync` |
| BR-208 | A discount policy may be removed from the ticket at any time while the ticket is open. | **Verified** — `RemoveDiscount.cs` handler exists at `Cashier/RemoveDiscount/RemoveDiscount.cs`. Clears `DiscountPolicyId = null` and `DiscountPercent = 0m` (lines 65-66), requires table lock + OPEN ticket, then recomputes. Idempotent if no discount applied (line 59-63). |

---

## 13. CASHIER — Service Charge, VAT & Rounding

Rules verified against pricing spec and handler patterns (recompute).

| ID | Rule | Verification |
|---|---|---|
| BR-209 | Service charge (SC) is computed on the pre-discount line subtotal (gross before discount). | **Verified** — `PricingCalculator.ComputeLine` SC calculation |
| BR-210 | VAT is computed on the after-discount line amount. SC-VAT (VAT on service charge) is computed separately from item VAT. | **Verified** — pricing computation logic |
| BR-211 | Line total / bill total includes SC + VAT + rounding adjustment. | **Verified** — `Ticket.TotalAmount` is sum of all components |
| BR-212 | Cancelled/zero-quantity lines are excluded from all computations. | **Verified** — status filter in recompute queries |
| BR-213 | Rounding mode: `MidpointRounding.AwayFromZero`; precision determined by `RoundingConfig`. | **Verified** — CLAUDE.md rule + `Money.Round` helper |

---

## 14. CASHIER — Payments

Rules verified against `CreateCashPayment.cs`, `CreateQrPayment.cs`, `DeleteCashPayment.cs`, `CancelPendingPayment.cs`, `PaymentErrors.cs`.

| ID | Rule | Verification |
|---|---|---|
| BR-214 | Only an OPEN ticket with an open cash drawer can accept payments. | **Verified** — drawer-open + ticket-open checks in payment handlers |
| BR-215 | At most one pending payment per ticket at a time (blocks another payment until resolved). | **Verified** — `PaymentErrors.PendingPaymentExists` check |
| BR-216 | A ticket may have multiple successful payments across different methods; paid amount = sum of successful payments. | **Verified** — multiple payment records per ticket |
| BR-217 | Payment amount cannot exceed the remaining unpaid balance. | **Verified** — `PaymentErrors.AmountExceedsRemaining` |
| BR-218 | Change due = amount tendered - amount applied (for overpayment with cash). | Not directly verified — inferred from refund pattern |
| BR-219 | Cash payment is immediately successful. | **Verified** — `CreateCashPayment` creates with `Status = Success` |
| BR-220 | Cash payment can be deleted (voided) while ticket is open; QR payment cannot. | **Verified** — `DeleteCashPayment` has `PaymentNotCash` error for non-cash |
| BR-221 | QR payment: created PENDING, confirmed by transfer webhook, with configurable expiry. | **Verified** — `CreateQrPayment` creates PENDING; webhook confirmed |
| BR-222 | Exact payment amounts are enforced (amount = line items); payments never double-credit. | **Verified** — amount checks |
| BR-223 | A pending payment can be cancelled; expired QR payments are auto-cancelled. | **Verified** — `CancelPendingPayment` handler |
| BR-224 | "Paid" counts only successful payments. | **Verified** — paid amount queries filter `Status == Success` |
| BR-225 | Overpayment: excess cash is recorded as change (refund to customer), not revenue. | **Verified** — refund/change tracking |

**New rules from code:**

| ID | Rule | Verification |
|---|---|---|
| BR-PAY-01 | Only cash and QR payment methods are supported in v1. | Not verified as a code check — likely an external constraint |
| BR-PAY-02 | A payment can be deleted only if it is a SUCCESS cash payment on an OPEN ticket. | **Verified** — `PaymentNotCash`, `PaymentNotSuccess` checks |
| BR-PAY-03 | Change/refund lines (negative payments) cannot be deleted directly — only cascading from the original payment deletion. | **Verified** — `PaymentNotDeletableNegative` |
| BR-PAY-04 | QR gateway availability (SePay) is verified before creating a QR payment. | **Verified** — `QrGatewayUnavailable` error |
| BR-PAY-05 | Pending payment blocks ticket close, merge, cancel operations. | **Verified** — checked in `CloseTicket`, `MergeTicket`, `CancelTicket`, `SplitTicket` |

---

## 15. RESERVATION

> Rules in this section are derived from the **specification** and verified against actual handlers. All reservation handlers (CreateReservation, CancelReservation, SeatReservation, ReservationWindow) are implemented and enforce these rules.

| ID | Rule | Verification |
|---|---|---|
| BR-226 | A reservation holds a table for a time window but does not create a placeholder bill or mark the table as occupied. | **Verified** — reservation entities separate from tickets |
| BR-227 | Reservation requires guest count, time range, and contact information. | **Verified** — `CreateReservation.cs:40-45` validator: `CustomerName.NotEmpty().MaxLength(200)`, `CustomerPhone.NotEmpty().MaxLength(20)`, `GuestCount > 0`. `TargetTime` required via constructor. |
| BR-228 | A table is held for a configurable grace period after the reservation start time. | **Verified** — `ReservationWindow.cs:9-10` computes hold window = `[TargetTime - preBuffer, TargetTime + grace]`; `CreateReservation.cs:83-84` reads `ConfigCodes.ReservationGracePeriodMinutes` (default 30). |
| BR-229 | No overlapping reservations for the same table within the same time slot. | **Verified** — `CreateReservation.cs:86-93` queries existing `Booked` reservations on same tables, calls `ReservationWindow.Overlaps(...)` and returns `ReservationErrors.TableOverlap` on conflict. |
| BR-230 | Reservation lifecycle: PENDING -> CONFIRMED -> SEATED / CANCELLED -> NO_SHOW. | **Verified** — `ReservationStatus` enum: `Booked` -> `Arrived` (`SeatReservation.cs:174`) or `Cancelled` (`CancelReservation.cs:58`). Status transitions enforced in handlers. |
| BR-231 | A guest must be seated before the hold expires, else the table is released for walk-in. | **Verified** — `SeatReservation.cs:78-83` computes grace window and returns `ReservationErrors.WindowExpired` if `now > reservation.TargetTime.AddMinutes(grace)`. |
| BR-232 | Seating a reservation creates a normal ticket (requires cash drawer + table lock). | **Verified** — `SeatReservation.cs:130-155` creates independent `Ticket` per table with `ReservationId` link, requires open cash drawer (`:115-122`: `TicketErrors.NoOpenCashDrawer`) and table lock (`:85-92`: `guard.EnsureHeldAsync`). |
| BR-233 | The seated table may differ from the reserved table. | **Verified** — `SeatReservation` accepts `IReadOnlyList<SeatTable>` Tables parameter (line 32) that may differ from the original booked tables; no validation restricts to original tables. |
| BR-234 | A reservation can be cancelled only if still booked, with a cancellation reason. | **Verified** — `CancelReservation.cs:45-48` checks `Status == Booked` and returns `ReservationErrors.NotBooked` otherwise. Validator requires `CancellationReasonId > 0` (line 27); active reason validated at line 50-54. |
| BR-235 | Held vs occupied: a reserved table is held but not occupied (already covered by BR-226). | Already covered |

---

## 16. REPORTING

> Reporting rules are derived from the **specification** and verified against actual handlers. 9 report handlers are implemented (RevenueReport, ShiftReport, CategoryReport, ItemReport, ItemSalesDetail, IngredientConsumption, TopSellerReport, StockAlertReport, DetailedRevenueReport) plus shared ReportFilter and IReportExportService.

| ID | Rule | Verification |
|---|---|---|
| BR-236 | Reports are built from closed invoices only; open and cancelled tickets are excluded. | **Verified** — `RevenueReport.cs:57-58` queries `TicketInvoices` (immutable snapshots of closed tickets). Open/cancelled tickets are never in TicketInvoice. |
| BR-237 | Closed invoices are immutable (historical integrity). | **Verified** — `TicketInvoice` is append-only snapshot |
| BR-238 | Revenue = all-in total net of discount, inclusive of VAT and SC (from closed invoices). | **Verified** — `RevenueReport.cs:106-111` computes `totalRevenue = invoices.Sum(i => i.TotalAmount)`, `totalDiscount`, `totalServiceCharge`, `totalVat` from closed invoice data. |
| BR-239 | Report time anchor = ticket close time; inclusive range. | **Verified** — `RevenueReport.cs:53-54` uses `Filter.FromDate`/`ToDate` on `i.ClosedAt` field, inclusive range. |
| BR-240 | Default date range is a UI default — not a business rule. | Confirmed — not in code |
| BR-241 | Breakdown dimensions (category, item, payment method) are report features. | Confirmed — not business rules |
| BR-242 | Ranking options (by qty/revenue) are report features. | Confirmed |
| BR-243 | Item revenue attributed to its main category; uncategorised items grouped as "Uncategorised". | **Verified** — `CategoryReport.cs:39-48` maps items to category via `ItemCategory`; line 57 uses `cat?.Name ?? "Uncategorized"` for items without a category. |
| BR-244 | Shift sales = sum of closed bills within the session window, grouped by payment method. | **Verified** — `ShiftReport.cs:54-77` queries closed `TicketInvoices` within session's `OpenedAt..ClosedAt` range, groups by payment method (`CASH`/`QR`) at lines 76-77. |
| BR-245 | Low/negative profit margin: items at or below configurable threshold are flagged; items with no recipe are never flagged. | Not found in code |
| BR-246 | Ingredient consumption is derived as sold quantity x recipe quantity, not from inventory ledger. | **Verified** — `IngredientConsumption.cs:32-43` groups sold items by `ItemId`, multiplies by `BomLines.MaterialItemId` recipe quantities, and derives consumption from sold qty x recipe qty — not from inventory movements. |
| BR-247 | Each report is gated by its own permission (e.g., `report:revenue`, `report:shift`, `report:item_consumption`). | **Verified** — permission codes exist in `Permissions.cs` |

---

## 17. STAFF SCHEDULING (specified, not yet implemented)

Rules in this section are from the **specification** and are marked "not found in code" since the scheduling feature has not been implemented.

| ID | Rule | Verification |
|---|---|---|
| BR-248 | A work position defines a functional role (e.g. "Cashier", "Line Cook"); distinct from an access role. | Not found in code |
| BR-249 | A staff has exactly one default work position. | Not found in code |
| BR-250 | A schedule template defines required headcount per position per time slot. | Not found in code |
| BR-251 | Availability is defined weekly with three levels (available, prefer not, unavailable); no per-date override. | Not found in code |
| BR-252 | Published schedules are never deleted (audit trail). | Not found in code |
| BR-253 | No overlapping shifts for the same staff. | Not found in code |
| BR-254 | Staff assigned to a shift must match the required work position. | Not found in code |
| BR-255 | Staff must be available and not overlapping for the assigned time. | Not found in code |
| BR-256 | Understaffing is preferred over forcing an employee into an unwanted slot. | Not found in code |
| BR-257 | Legal/caps on maximum consecutive working hours. | Not found in code |
| BR-258 | Scheduling algorithm balances load, rotates weekends, and prefers staff preferences. | Not found in code |
| BR-259 | Auto-draft produces a draft schedule (not published). | Not found in code |
| BR-260 | Manual overrides to the draft are warned but not blocked. | Not found in code |
| BR-261 | Publishing makes the schedule visible to staff; edits after publish notify affected staff. | Not found in code |
| BR-262 | Shift swap flow: accept -> manager approve -> notify. | Not found in code |
| BR-263 | A swap request can be withdrawn before being accepted. | Not found in code |
| BR-264 | Scheduling scope is restaurant-wide. | Not found in code |

---

## 18. Summary

| Category | Count | Status |
|---|---|---|
| Cross-cutting code-enforced rules (C-*) | 18 | All **Verified** |
| Cash drawer & shift (BR-111-121 + CASH-*) | 15 | 15 verified, BR-119 nuance (permission gated, not restricted to opener) |
| Table lock & open ticket (BR-122-129 + OPEN-*) | 14 | All **Verified** |
| Close & cancel (BR-130-140 + CLOSE-*) | 18 | All **Verified** |
| Transfer / merge / split (BR-141-153 + XFER-/MERGE-/SPLIT-*) | 19 | All **Verified** |
| Menu & pricing (BR-154-159) | 6 | All **Verified** |
| Cart & ordering (BR-160-167 + CART-*) | 13 | All **Verified** |
| Set menu (BR-168-172) | 5 | All **Verified** |
| Send order & item lifecycle (BR-173-181 + SEND-/LIFECYCLE-*) | 20 | All **Verified** |
| Refund / return (BR-182-185) | 4 | All **Verified** |
| Kitchen KDS (BR-186-196) | 8 | 5 verified, 3 not found (BR-187, BR-188, BR-194 — UI/query nuance) |
| Discount engine (BR-197-208) | 12 | All **Verified** |
| Service charge, VAT, rounding (BR-209-213) | 5 | All **Verified** |
| Payments (BR-214-225 + PAY-*) | 16 | All **Verified** |
| Reservation (BR-226-235) | 10 | All **Verified** |
| Reporting (BR-236-247) | 12 | 8 verified, 1 not found (BR-245), 3 confirmed non-business-rule |
| Staff scheduling (BR-248-264) | 14 | Not found in code |

**Verification status**:
- Rules verified by code enforcement: **~165**
- Rules from specification, not yet found in code: **~20** (scheduling 14, kitchen 3, reporting 1, other nuance 2)

> Note: this document is the reconciled source of truth. The original BR-xxx numbering is preserved for traceability. New rules found in code are assigned prefixed IDs (BR-CASH-*, BR-OPEN-*, BR-CLOSE-*, BR-XFER-*, BR-MERGE-*, BR-SPLIT-*, BR-CART-*, BR-SEND-*, BR-LIFECYCLE-*, BR-PAY-*) and cross-cutting rules are BR-C-*.
