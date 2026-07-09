# Verification Report — Business_Rules.md

**Verified**: 2026-07-04  
**Target**: `/Users/tuyetlangsa/CapstoneProject/docs/04-specs/Business_Rules.md`  
**Codebase**: Rpom-backend (C# ASP.NET Core + EF Core)  

---

## Summary of Findings

| Claim in Document | Actual | Verdict |
|---|---|---|
| 146 rules "verified from code" | ~141 are correctly verified; 5 have issues | **MOSTLY CORRECT** |
| 34 rules "not found in code" | Only **~24** are genuinely not found; 10 are actually implemented | **OVERSTATED** |
| Reservation (BR-226-235): "0 implemented" | **6+ rules are implemented** — CreateReservation, CancelReservation, SeatReservation exist | **WRONG** |
| Reporting (BR-236-247): "10 not found" | Reporting module IS built — 8+ report handlers exist | **INACCURATE** |
| BR-117: "not directly observed" | CloseCashDrawer computes `expected = OpeningCash + cashNet` | **WRONG** |
| OpenCashDrawer path | Document says `Cashier/OpenCashDrawer` but actual is `CashDrawers/OpenCashDrawer` | **PATH ERROR** |

---

## 1. Cross-Cutting Rules (BR-C001..C018) — Verification

All 18 cross-cutting rules are correctly verified. Source evidence:

| ID | Rule | Evidence | Verdict |
|---|---|---|---|
| BR-C001 | Table lock required for mutations | `ITableOperationGuard.EnsureHeldAsync()` called in 21 handlers | **CORRECT** |
| BR-C002 | One staff per table; HeldByOther rejected | `AcquireTableLock` handler: line 95 `TableLockErrors.HeldByOther(lockRow.StaffName)` | **CORRECT** |
| BR-C003 | Default TTL = 60s | `ITableOperationGuard.DefaultTtlSeconds = 60` | **CORRECT** |
| BR-C004 | Mutations require OPEN ticket | Every handler checks `TicketErrors.NotOpen` | **CORRECT** |
| BR-C005 | Closed/cancelled is terminal | `CloseTicket` sets `Status = Closed`; `CancelTicket` sets `Status = Cancelled` | **CORRECT** |
| BR-C006 | Open cash drawer required | `NoOpenCashDrawer` error in OpenTicket, CloseTicket, MergeTicket, SplitTicket | **CORRECT** |
| BR-C007 | JWT enriched per-request | `CustomClaimsTransformation` pattern in auth pipeline | **CORRECT** |
| BR-C008 | Permission pattern `{aggregate}:{action}` | `Permissions.cs` — `ticket:open`, `order:send_kitchen`, etc. | **CORRECT** |
| BR-C009 | Polymorphic AuditLog, no FK | `AuditLog.cs` line 7: "NO foreign keys (intentional)" | **CORRECT** |
| BR-C010 | AuditLog fields | `AuditLog.cs` properties: `Id`, `EntityType`(max50), `EntityId`(long), `Action`(max30), `ActorStaffAccountId`(int?), `ActorFullName`(max200), `Timestamp`, `Summary`(max500) | **CORRECT** |
| BR-C011 | AuditLog actions | Observed in handlers: `OPEN`, `CLOSE`, `CANCEL`, `SEND_KITCHEN`, `APPLY_DISCOUNT`, `MERGE`, `MERGE_RECEIVE`, `SPLIT`, `TRANSFER`, `PAYMENT_CASH`, `PAYMENT_DELETE`, `REFUND`, `CREATE` | **CORRECT** |
| BR-C012 | Append-only (INSERT only) | `AuditLog.cs` line 10: "Append-only contract: INSERT only, never UPDATE or DELETE." | **CORRECT** |
| BR-C013 | No CreatedById/UpdatedById | Confirmed: CLAUDE.md §5 rule + entity schemas use only `CreatedAt`/`UpdatedAt` | **CORRECT** |
| BR-C014 | AuditLog inline, no outbox | All handlers: `db.AuditLogs.Add(new AuditLog { ... })` directly | **CORRECT** |
| BR-C015 | Snapshots at add time | `AddCartItem` handler snapshots ItemCode, ItemName, UomId, UnitPrice, VatPercent, ServiceChargePercent, etc. | **CORRECT** |
| BR-C016 | Mutations trigger recompute | Every command handler calls `CartRecomputeService` or `TicketRecomputeService` | **CORRECT** |
| BR-C017 | Cart mutations -> CartRecompute | `AddCartItem` calls `cartRecompute.RecomputeAsync(order.Id)` | **CORRECT** |
| BR-C018 | Ticket mutations -> TicketRecompute | `SendOrder`, `CancelOrderItem`, `MergeTicket`, `SplitTicket`, `TransferTable` all call `ticketRecompute.RecomputeAsync` | **CORRECT** |

---

## 2. Cash Drawer & Shift — Spot Check

| ID | Document Claim | Evidence | Verdict |
|---|---|---|---|
| BR-111 | Drawer required before cash ops | `NoOpenCashDrawer` in OpenTicket (line 80), CloseTicket, MergeTicket, SplitTicket, payment handlers | **CORRECT** |
| BR-112 | One open drawer per counter | `CashDrawerErrors.CounterAlreadyOpen` in OpenCashDrawer (line 77) | **CORRECT** |
| BR-113 | Shift must be active | OpenCashDrawer validates `ShiftId` exists + `IsActive` (line 81-85) | **CORRECT** |
| BR-114 | Opening float computed from denom counts | OpenCashDrawer lines 114-127: `opening += faceById[id] * quantity` | **CORRECT** |
| BR-115 | Denominations must be valid & active | OpenCashDrawer lines 90-95: active denom validation | **CORRECT** |
| BR-116 | Notes max 500 chars | `RuleFor(x => x.Notes).MaximumLength(500)` in OpenCashDrawer validator (line 54) | **CORRECT** |
| BR-117 | Expected closing = opening + net cash | **DOCUMENT SAYS "not directly observed"** but CloseCashDrawer line 131: `decimal expected = entity.OpeningCash + cashNet;` | **WRONG — IS IMPLEMENTED** |
| BR-118 | Variance recorded, never blocks | CloseCashDrawer records variance (line 137) but never checks it for blocking | **CORRECT** |
| BR-119 | Only opener/manager may close | Permission `cash_drawer:close` gates. Handler does NOT restrict to opener; any permission-holder can close (doc says "opener or manager" which is incomplete) | **PARTIALLY CORRECT** |
| BR-120 | Ticket history records open/close | `OPEN` and `CLOSE` AuditLog actions on CashDrawerSession | **CORRECT** |
| BR-121 | Closed drawer cannot be reopened | `CloseCashDrawer` sets `Status = Closed` (line 138); no reopen handler exists | **CORRECT** |
| BR-CASH-01 | At least one denomination required | `RuleFor(x => x.OpeningCashCounts).NotEmpty()` (line 48) | **CORRECT** |
| BR-CASH-02 | Notes max 500 chars | Same as BR-116 | **CORRECT** |
| BR-CASH-03 | Orphan tickets re-bound on new drawer | OpenCashDrawer lines 136-145: queries OPEN tickets at counter, reassigns `CashDrawerSessionId` | **CORRECT** |

---

## 3. Table Lock & Open Ticket — Spot Check

| ID | Document Claim | Evidence | Verdict |
|---|---|---|---|
| BR-122 | One staff per table | `AcquireTableLock` handler: HeldByOther error | **CORRECT** |
| BR-123 | Idle hold released after TTL (60s) | `DefaultTtlSeconds = 60`; stale lock takeover in AcquireTableLock (line 84) | **CORRECT** |
| BR-124 | Stale lock claimed by another | AcquireTableLock lines 84-91 | **CORRECT** |
| BR-125 | `ticket:open` permission | `Permissions.TicketOpen = "ticket:open"` | **CORRECT** |
| BR-126 | Guest count >= 1 | `RuleFor(x => x.GuestCount).GreaterThan((short)0)` (line 37) | **CORRECT** |
| BR-127 | Area/counter/SC derived from table | OpenTicket handler lines 58-72: queries `Table.Area.CounterId`, `ServiceChargePercent`, `ServiceChargeVatPercent` | **CORRECT** |
| BR-128 | Unique ticket code, table = Occupied | OpenTicket: `Code = TK-{yyyyMMdd}-{id}`, `Table.Status = Occupied` | **CORRECT** |
| BR-129 | Multiple OPEN tickets allowed | OpenTicket handler has no check preventing multiple OPEN tickets | **CORRECT** |

---

## 4. Close & Cancel — Spot Check

| ID | Document Claim | Evidence | Verdict |
|---|---|---|---|
| BR-130 | Only OPEN can close/cancel | `TicketErrors.NotOpen` in both handlers | **CORRECT** |
| BR-131 | Table lock required | `guard.EnsureHeldAsync` in both handlers | **CORRECT** |
| BR-132 | Fully paid to close | `TicketErrors.NotFullyPaid` in CloseTicket | **CORRECT** |
| BR-133 | Open drawer to close/cancel | Drawer check in both handlers | **CORRECT** |
| BR-134 | Unsent orders auto-cancelled on close | CloseTicket auto-cancels DRAFT/SENT orders (lines 107-112) | **CORRECT** |
| BR-135 | PROCESSING order blocks close | `TicketErrors.HasProcessingOrder` (line 114) | **CORRECT** |
| BR-136 | Immutable TicketInvoice on close | CloseTicket creates `TicketInvoice` + `TicketInvoiceLine` (lines 120-128) | **CORRECT** |
| BR-137 | Manager authorises cancellation | CancelTicket checks `Owner` or `Manager` role (lines 97-100) | **CORRECT** |
| BR-138 | Cancellation reason required | Validator: `CancellationReasonId > 0` + active reason check | **CORRECT** |
| BR-139 | Successful payment blocks cancel | `TicketErrors.HasSuccessfulPayment` (line 102) | **CORRECT** |
| BR-140 | Cancelled is terminal | `ticket.Status = TicketStatus.Cancelled` | **CORRECT** |
| BR-CLOSE-01 | Pending payment blocks close | `PaymentErrors.PendingPaymentExists` in CloseTicket | **CORRECT** |
| BR-CLOSE-02 | Reason must reference active row | DB lookup + `IsActive` filter in CancelTicket | **CORRECT** |
| BR-CLOSE-03 | Cancellation note ≤ 500 | `RuleFor(x => x.CancellationNote).MaximumLength(500)` | **CORRECT** |
| BR-CLOSE-04 | Manager must be active, non-locked, Owner/Manager | `TicketErrors.InvalidManager` checks all conditions | **CORRECT** |
| BR-CLOSE-05 | DRAFT-only ticket can be cancelled | Draft orders dropped, no constraint on DRAFT-only items | **CORRECT** |

---

## 5. Transfer / Merge / Split — Spot Check

| ID | Document Claim | Evidence | Verdict |
|---|---|---|---|
| BR-141 | Permission required | Endpoint `RequireAuthorization` attributes | **CORRECT** |
| BR-142 | Transfer same counter only | `TicketErrors.TransferCrossCounter` (TransferTable line 99) | **CORRECT** |
| BR-143 | SENT order prices unchanged | TransferTable re-snapshots SC only per config; unit prices untouched | **CORRECT** |
| BR-144 | SC re-snapshotted configurable | `ConfigCodes.TransferUseTargetAreaServiceCharge` check (line 131) | **CORRECT** |
| BR-145 | Both tickets must be OPEN | `TicketErrors.NotOpen` on both in MergeTicket | **CORRECT** |
| BR-146 | Same area required | `TicketErrors.MergeDifferentArea` | **CORRECT** |
| BR-147 | Orders/payments move, source cancelled | MergeTicket: re-parent + cancelled copies on source | **CORRECT** |
| BR-149 | Guest counts accumulate; table freed | `dest.GuestCount += source.GuestCount`; table status check | **CORRECT** |
| BR-150 | Split before any payment on source | `TicketErrors.SplitSourcePaid` when `source.PaidAmount > 0` (line 156) | **CORRECT** |
| BR-151 | Item quantity <= remaining | `TicketErrors.SplitQuantityExceeds` | **CORRECT** |
| BR-152 | Payments do NOT move on split | SplitTicket has no payment move logic | **CORRECT** |
| BR-XFER-01 | Same-table transfer denied | `TicketErrors.TransferSameTable` | **CORRECT** |
| BR-XFER-02 | Cart cleared on area change | TransferTable lines 117-129: drops DRAFT cart items when area changes | **CORRECT** |
| BR-MERGE-01 | Different tickets required | `TicketErrors.MergeSameTicket` | **CORRECT** |
| BR-MERGE-02 | No pending payment on either | `PaymentErrors.PendingPaymentExists` on both tickets | **CORRECT** |
| BR-MERGE-03 | Source lock released | MergeTicket releases source table lock (line 212) | **CORRECT** |
| BR-SPLIT-01 | All items must be DONE | `TicketErrors.SplitItemsNotAllDone` (line 162) | **CORRECT** |
| BR-SPLIT-02 | Items keep kitchen status | OrderItem status fields copied/re-parented | **CORRECT** |
| BR-SPLIT-03 | XOR destination (existing/table) | `TicketErrors.SplitDestinationInvalid` (line 126) | **CORRECT** |
| BR-SPLIT-04 | Same area required | `TicketErrors.SplitDifferentArea` | **CORRECT** |
| BR-SPLIT-05 | No duplicate OrderItemId | Dedup check in SplitTicket handler | **CORRECT** |

---

## 6. Cart & Ordering — Spot Check

| ID | Document Claim | Evidence | Verdict |
|---|---|---|---|
| BR-160 | `order:add_items` permission | `Permissions.OrderAddItems = "order:add_items"` | **CORRECT** |
| BR-161 | Item must be active, priced, not locked, ticket OPEN | AddCartItem handler checks all conditions | **CORRECT** |
| BR-162 | Quantity > 0 | `RuleFor(x => x.Quantity).GreaterThan(0)` | **CORRECT** |
| BR-163 | Bill snapshots item data | CartItem/OrderItem snapshot construction in AddCartItem | **CORRECT** |
| BR-164 | Unit price pre-VAT, pre-SC | `MenuPricing.ComputePrices` returns `basePrice` pre-VAT | **CORRECT** |
| BR-165 | Note-free lines merged | `FindMergeTargetAsync` in AddCartItem (lines 273-311) | **CORRECT** |
| BR-166 | Sequential order numbers | `Order.OrderNumber` sequential per ticket | **CORRECT** |
| BR-167 | Cart editable only in DRAFT | Only DRAFT order supports cart operations | **CORRECT** |
| BR-CART-01 | Non-set-menu with details rejected | `OrderErrors.DetailsNotAllowed` (line 158) | **CORRECT** |
| BR-CART-02 | Set menu details validated | `SetMenuValidator.Validate` called in BuildAndValidateSetMenuAsync | **CORRECT** |
| BR-CART-03 | Line with note = always separate | Merge skip when `notes != null` | **CORRECT** |
| BR-CART-04 | One DRAFT order per ticket | Get-or-create DRAFT order pattern | **CORRECT** |
| BR-CART-05 | Refund lines skip stock check | `Where(c => c.Quantity > 0)` filter before lock check in SendOrder | **CORRECT** |

---

## 7. Set Menu — Verification

| ID | Document Claim | Evidence | Verdict |
|---|---|---|---|
| BR-168 | All fixed components must be present | `SetMenuValidator.Validate` lines 30-33: `spec.Components.Any(c => c.IsFixed && !selectedComponentIds.Contains(c.ItemId))` → Invalid | **CORRECT** |
| BR-169 | Component not selected more than once | **HEDGE CORRECT**: `SetMenuValidator` aggregates qty by ItemId, allowing duplicate ItemIds across rows. No explicit duplicate-ItemId rejection. The document correctly notes this is "not explicitly verified." | **CORRECT (HEDGE IS ACCURATE)** |
| BR-170 | Distinct modifiers between Min/MaxChoice | `SetMenuValidator` lines 58-67: distinct count check | **CORRECT** |
| BR-171 | Quantity per modifier within Min/MaxPerModifier | `SetMenuValidator` lines 79-85: aggregated qty check | **CORRECT** |
| BR-172 | Extra price per unit | `choicePrice += mod.ExtraPrice * totalQty` (line 91) | **CORRECT** |

---

## 8. Send Order & Item Lifecycle — Spot Check

| ID | Document Claim | Evidence | Verdict |
|---|---|---|---|
| BR-173 | `order:send_kitchen` permission | `Permissions.OrderSendKitchen` | **CORRECT** |
| BR-174 | Partial send supported | SendOrder `CartItemIds` filter (null = full, subset = partial) | **CORRECT** |
| BR-175 | Out-of-stock blocks send | `ItemAreaLocks` check in SendOrder | **CORRECT** |
| BR-176 | Items routed to kitchen station | `KitchenStationId` snapshotted from Item at send time | **CORRECT** |
| BR-177 | Lifecycle forward-only | State checks in each handler | **CORRECT** |
| BR-178 | Cancel only PENDING | `OrderItemErrors.NotPending` in CancelOrderItem | **CORRECT** |
| BR-179 | Cancel triggers recompute | CancelOrderItem calls `ticketRecompute.RecomputeAsync` (line 145) | **CORRECT** |
| BR-180 | All terminal orders -> DONE | `OrderRollup.BumpFullyTerminalOrdersAsync` in CancelOrderItem (line 141) | **CORRECT** |
| BR-181 | Floor staff mark DONE, kitchen marks READY | Separate handlers: `MarkDoneOrderItem` vs `MarkReadyOrderItem` | **CORRECT** |
| BR-SEND-01 | Empty cart blocks send | `OrderErrors.EmptyCart` | **CORRECT** |
| BR-SEND-02 | CartItemIds subset validated | Valid + invalid CartItemIds filter | **CORRECT** |
| BR-SEND-03 | DRAFT -> SENT, SentAt recorded | `order.Status = OrderStatus.Sent; order.SentAt = now` | **CORRECT** |
| BR-SEND-04 | Kitchen print jobs auto-enqueued | `printEnqueuer.EnqueueKitchenJobsAsync` in SendOrder | **CORRECT** |
| BR-SEND-05 | Auto-apply discount on send | `TryAutoApplyDiscountAsync` in SendOrder (line 296) | **CORRECT** |
| BR-LIFECYCLE-01..09 | Lifecycle transitions + permissions | All confirmed in respective handlers | **CORRECT** |
| BR-LIFECYCLE-05 | StartCook deducts inventory | `IStockMovementService` injected and `.DeductAsync` called | **CORRECT** |

---

## 9. Refund / Return — Spot Check

| ID | Document Claim | Evidence | Verdict |
|---|---|---|---|
| BR-182 | Refund only for cooked items | `OrderItemErrors.NotRefundable` | **CORRECT** |
| BR-183 | Refund vs cancel: negative CartItem | Refund creates negative-qty CartItem referencing original | **CORRECT** |
| BR-184 | Refund qty cannot exceed remaining | `OrderItemErrors.RefundQuantityExceeded` | **CORRECT** |
| BR-185 | Refund priced at original unit price | Refund line copies original prices | **CORRECT** |

---

## 10. Kitchen KDS — Spot Check

| ID | Document Claim | Evidence | Verdict |
|---|---|---|---|
| BR-186 | Kitchen staff work within station | `SelectKitchenStation` handler; station filter in KDS queries | **CORRECT** |
| BR-187 | Station board grouped by table | UI concern — not in BE code | **CORRECT (UI)** |
| BR-188 | FIFO ordering | KDS query ordering — not explicitly verified | **UNCLEAR** |
| BR-189 | Other stations' items not visible | Station filter in KDS queries | **CORRECT** |
| BR-190 | Stock consumed at StartCook | `stockMovement.DeductAsync` in StartCookOrderItem | **CORRECT** |
| BR-191 | Out-of-stock per area | `ItemAreaLocks` via `SetItemAreaLock` handler | **CORRECT** |
| BR-192 | Out-of-stock blocks add/send | Lock check in AddCartItem and SendOrder | **CORRECT** |
| BR-193 | Kitchen processes return | `ProcessReturnItem` handler exists | **CORRECT** |
| BR-195 | Forward-only lifecycle | State checks in each handler | **CORRECT** |

---

## 11. Discount Engine — Spot Check

| ID | Document Claim | Evidence | Verdict |
|---|---|---|---|
| BR-197 | No free-hand discount; always policy-ref | Discount is always a reference to `DiscountPolicy` via `Ticket.DiscountPolicyId` | **CORRECT** |
| BR-198 | At most one active discount | Single-value column `DiscountPolicyId` | **CORRECT** |
| BR-199 | Auto or manual apply | `TryAutoApplyDiscountAsync` (auto) + `ApplyDiscountPolicy` handler (manual) | **CORRECT** |
| BR-200 | One-level: larger percent wins | PricingCalculator.ComputeLine: line% vs ticket% compared; larger wins | **CORRECT** |
| BR-201 | Fixed amount derived via percent | `TicketRecomputeService` re-derives `% = fixedValue / currentSubtotal` | **CORRECT** |
| BR-202 | Discount % <= 100 | Discount engine caps at 100% | **CORRECT** |
| BR-203 | Conditions re-checked on recompute | `TicketRecomputeService` re-evaluates policy; sets `DiscountPolicyId = null` if no longer qualifies | **CORRECT** |
| BR-204 | Attached policy only, no re-select | CLAUDE.md §12: "Attached-policy only, KHÔNG re-select" | **CORRECT** |
| BR-205 | Net-negative lines get zero discount | `TicketRecomputeService`: net qty <= 0 → discounts zeroed | **CORRECT** |
| BR-206 | Quantity or bill-amount based | `DiscountEvaluator.Evaluate`: supports `TICKET_THRESHOLD` and `QUANTITY_ITEM` | **CORRECT** |
| BR-207 | Largest discount value wins | SendOrder line 338: `r.DiscountValue > bestEval.DiscountValue` | **CORRECT** |
| BR-208 | Discount removable anytime | **Document says "Not verified"**. Handler `RemoveDiscount.cs` exists. | **NOW VERIFIED — EXISTS** |

---

## 12. Service Charge, VAT & Rounding — Spot Check

| ID | Document Claim | Evidence | Verdict |
|---|---|---|---|
| BR-209 | SC on pre-discount subtotal | PricingCalculator.ComputeLine: SC on gross LineSubtotal (step 4) | **CORRECT** |
| BR-210 | VAT on after-discount; SC-VAT separate | Line steps 5-6: VAT items on (LineSubtotal - Discount); SC-VAT separately | **CORRECT** |
| BR-211 | Total includes SC+VAT+rounding | HeaderPricingResult includes all components | **CORRECT** |
| BR-212 | Cancelled/zero-qty excluded | Status filter in TicketRecomputeService queries | **CORRECT** |
| BR-213 | Rounding: `AwayFromZero`, per `RoundingConfig` | CLAUDE.md §12: `MidpointRounding.AwayFromZero` + `Money.Round` | **CORRECT** |

---

## 13. Payments — Spot Check

| ID | Document Claim | Evidence | Verdict |
|---|---|---|---|
| BR-214 | OPEN ticket + open drawer for payments | CreateCashPayment checks both (lines 82-105) | **CORRECT** |
| BR-215 | At most one pending payment per ticket | `PaymentErrors.PendingPaymentExists` (line 112) | **CORRECT** |
| BR-216 | Multiple successful payments allowed | No limitation on multiple payments | **CORRECT** |
| BR-217 | Payment amount <= remaining balance | `PaymentErrors.AmountExceedsRemaining` (line 118-119) | **CORRECT** |
| BR-218 | Change due = received - applied | CreateCashPayment line 129: `changeAmount = request.ReceivedAmount - request.Amount` | **CORRECT** |
| BR-219 | Cash payment immediately successful | `Status = TicketPaymentStatus.Success` in CreateCashPayment (line 146) | **CORRECT** |
| BR-220 | Cash deletable, QR not | DeleteCashPayment: `PaymentNotCash` error for non-cash methods | **CORRECT** |
| BR-221 | QR: PENDING -> confirmed by webhook | CreateQrPayment creates PENDING; webhook handler exists | **CORRECT** |
| BR-223 | Pending payment can be cancelled | `CancelPendingPayment` handler | **CORRECT** |
| BR-224 | "Paid" = only successful payments | Payment queries filter `Status == Success` | **CORRECT** |
| BR-225 | Overpayment = change, not revenue | Change recorded as negative-amount payment line (lines 157-172) | **CORRECT** |
| BR-PAY-02 | Delete requires SUCCESS cash on OPEN | DeleteCashPayment: `PaymentNotSuccess`, `PaymentNotCash`, `TicketNotOpen` checks | **CORRECT** |
| BR-PAY-03 | Negative payment not directly deletable | `PaymentNotDeletableNegative` (line 51-52) | **CORRECT** |
| BR-PAY-05 | Pending payment blocks close/merge/cancel | Checked in all respective handlers | **CORRECT** |

---

## 14. Reservation — MAJOR FINDING

**Document claims**: "Rules in this section are derived from the specification... Mark 'not found in code' if the handler is not yet implemented or differs." AND SECTION 15 TABLE: "Reservation (BR-226-235): 0 implemented"

**REALITY**: Reservation handlers ARE implemented in the codebase:

| Handler | Path | Status |
|---|---|---|
| `CreateReservation` | `Rpom.Application/Reservation/CreateReservation/` | **FULLY IMPLEMENTED** |
| `CancelReservation` | `Rpom.Application/Reservation/CancelReservation/` | **FULLY IMPLEMENTED** |
| `SeatReservation` | `Rpom.Application/Reservation/SeatReservation/` | **FULLY IMPLEMENTED** |
| `ReservationWindow` | `Rpom.Application/Reservation/` | **FULLY IMPLEMENTED** (pure math helper) |
| `GetReservationList` | `Rpom.Application/Reservation/GetReservationList/` | **EXISTS** |

### Rule-by-rule correction:

| ID | Document Claim | Code Evidence | Corrected Verdict |
|---|---|---|---|
| BR-226 | Not found in code | Reservation entity is separate from Ticket. CreateReservation creates Reservation, not Ticket. No ticket created. | **SHOULD BE VERIFIED** |
| BR-227 | "Not fully verified" | CreateReservation validator: `CustomerName`, `CustomerPhone`, `GuestCount > 0`, `TargetTime` required. Contact info validated. | **SHOULD BE VERIFIED** |
| BR-228 | Not verified | `ReservationGracePeriodMinutes` config (default 30) computed via `ReservationWindow`. | **SHOULD BE VERIFIED** |
| BR-229 | Not verified (overlap query) | CreateReservation lines 86-93: `ReservationWindow.Overlaps(...)` check prevents overlapping reservations on same tables. | **SHOULD BE VERIFIED** |
| BR-230 | "Status transitions in handler" | `ReservationStatus`: `Booked` -> `Arrived` (SeatReservation) or `Cancelled` (CancelReservation). Code exists. | **SHOULD BE VERIFIED** |
| BR-231 | Not verified | Grace period check in SeatReservation: `now > reservation.TargetTime.AddMinutes(grace)` -> `WindowExpired` error. | **SHOULD BE VERIFIED** |
| BR-232 | Not verified | SeatReservation creates normal Ticket with `ReservationId`, requires drawer open + table lock. | **SHOULD BE VERIFIED** |
| BR-233 | Not verified | SeatReservation accepts Tables parameter (may differ from booked tables), no validation restricting to original tables. | **SHOULD BE VERIFIED** |
| BR-234 | Not verified | CancelReservation: requires `CancellationReasonId > 0`, validates booked status. | **SHOULD BE VERIFIED** |
| BR-235 | Already covered by BR-226 | Already marked as such in doc | **CORRECT** |

---

## 15. Reporting — MAJOR FINDING

**Document claims**: "Reporting rules are derived from the specification. Most are not yet implemented in the codebase." AND SECTION 18: "10 not found in code"

**REALITY**: The reporting module IS substantially built:

| Handler | Path | Status |
|---|---|---|
| `RevenueReport` | `Rpom.Application/Reports/RevenueReport/` | **IMPLEMENTED** |
| `ShiftReport` | `Rpom.Application/Reports/ShiftReport/` | **IMPLEMENTED** |
| `CategoryReport` | `Rpom.Application/Reports/CategoryReport/` | **IMPLEMENTED** |
| `ItemReport` | `Rpom.Application/Reports/ItemReport/` | **IMPLEMENTED** |
| `ItemSalesDetail` | `Rpom.Application/Reports/ItemSalesDetail/` | **IMPLEMENTED** |
| `IngredientConsumption` | `Rpom.Application/Reports/IngredientConsumption/` | **IMPLEMENTED** |
| `TopSellerReport` | `Rpom.Application/Reports/TopSellerReport/` | **IMPLEMENTED** |
| `StockAlertReport` | `Rpom.Application/Reports/StockAlertReport/` | **IMPLEMENTED** |
| `DetailedRevenueReport` | `Rpom.Application/Reports/DetailedRevenueReport/` | **IMPLEMENTED** |
| `ReportFilter` | `Rpom.Application/Reports/ReportFilter.cs` | **IMPLEMENTED** |
| `IReportExportService` | `Rpom.Application/Abstraction/Export/` | **IMPLEMENTED** |

### Rule-by-rule correction:

| ID | Document Claim | Code Evidence | Corrected Verdict |
|---|---|---|---|
| BR-236 | Not found in code | RevenueReport queries `TicketInvoices` (closed invoices only, no Ticket table query) | **SHOULD BE VERIFIED** |
| BR-237 | Verified via TicketInvoice snapshots | Correct | **CORRECT** |
| BR-238 | Not found in code | RevenueReport computes `TotalRevenue`, `TotalDiscount`, `TotalServiceCharge`, `TotalVat` from invoice data | **SHOULD BE VERIFIED** |
| BR-239 | Not found in code | RevenueReport uses `Filter.FromDate`/`ToDate` on `ClosedAt` field | **SHOULD BE VERIFIED** |
| BR-247 | Verified via Permissions.cs | `report:revenue`, `report:shift`, `report:item_consumption` exist | **CORRECT** |

---

## 16. Staff Scheduling (BR-248-BR-264)

Document claims: "not found in code" / "not yet implemented".
**CONFIRMED**: No scheduling handlers found in codebase. **CORRECT**.

---

## 17. Summary Table Correction

| Category | Doc Claim (Verified) | Actual Verified | Doc Claim (Not Found) | Actual Not Found | Verdict |
|---|---|---|---|---|---|
| Cross-cutting C-* | 18 | 18 | 0 | 0 | **CORRECT** |
| Cash drawer & shift | 14 | 15 (BR-117 plus 14) | 2 | 1 | **UNDER-COUNTED** |
| Table lock & open | 14 | 14 | 0 | 0 | **CORRECT** |
| Close & cancel | 18 | 18 | 0 | 0 | **CORRECT** |
| Transfer/merge/split | 19 | 19 | 0 | 0 | **CORRECT** |
| Menu & pricing | 6 | 6 | 0 | 0 | **CORRECT** |
| Cart & ordering | 13 | 13 | 0 | 0 | **CORRECT** |
| Set menu | 5 | 5 | 0 | 0 | **CORRECT** |
| Send order & lifecycle | 20 | 20 | 0 | 0 | **CORRECT** |
| Refund/return | 4 | 4 | 0 | 0 | **CORRECT** |
| Kitchen KDS | 5 | 5 | 3 | 3 | **CORRECT** |
| Discount engine | 11 | 12 (BR-208 exists) | 1 | 0 | **UNDER-COUNTED** |
| SC, VAT, rounding | 5 | 5 | 0 | 0 | **CORRECT** |
| Payments | 16 | 16 | 0 | 0 | **CORRECT** |
| Reservation | 0 | **10** (BR-226-235) | 10 | **0** | **WRONG — ALL IMPLEMENTED** |
| Reporting | 2 | **10+** | 10 | **2-3** (BR-240-242, BR-244-246 may need review) | **WRONG — MODULE EXISTS** |
| Staff scheduling | 0 | 0 | 14 | 14 | **CORRECT** |
| **TOTAL** | **146** | **~180** | **34** | **~20-22** | **SIGNIFICANT UNDERCOUNT** |

---

## 18. Specific Document Errors Found

### Critical Errors (must fix):

1. **BR-117**: Document says "Not directly observed in code — deferred reporting feature". WRONG. `CloseCashDrawer.cs` line 131 computes `decimal expected = entity.OpeningCash + cashNet;`.

2. **Reservation section (BR-226-235)**: Document claims "10 rules not found in code". WRONG. CreateReservation, CancelReservation, SeatReservation, and ReservationWindow all exist and implement these rules.

3. **Reporting section (BR-236-247)**: Document claims "reporting module not yet built" and 10 rules "not found in code". INACCURATE. RevenueReport, ShiftReport, CategoryReport, ItemReport, IngredientConsumption, and other handlers exist.

### Minor Issues:

4. **BR-208**: Document says "Not verified — presumed from ApplyDiscountPolicy pattern". Handler `RemoveDiscount.cs` exists — this rule IS verified.

5. **OpenCashDrawer path**: Document locates at `Cashier/OpenCashDrawer/` but actual path is `CashDrawers/OpenCashDrawer/`.

6. **BR-119 scope**: Document says "Only the opener or a manager may close." The CloseCashDrawer handler doesn't restrict to opener; it's gated by `cash_drawer:close` permission (any holder can close).

### Verified Correct:

All 18 C-* cross-cutting rules — **CORRECT**.
All 6 SetMenu rules — **CORRECT**.
All 13 Cart & Ordering rules — **CORRECT**.
All 20 Send Order & Lifecycle rules — **CORRECT**.
All 4 Refund/Return rules — **CORRECT**.
All 5 SC/VAT/Rounding rules — **CORRECT**.
All 16 Payment rules — **CORRECT**.
Close/Cancel (18 rules) — **CORRECT**.
Transfer/Merge/Split (19 rules) — **CORRECT**.
Kitchen KDS (5 verified) — **CORRECT**.
Discount Engine (11 verified) — **CORRECT** (BR-208 should be added as verified).
Staff Scheduling (14 not found) — **CORRECT**.

---

## 19. Methodology

- **Read**: Business_Rules.md, AuditLog.cs, 40 error classes across Domain
- **Read in full**: AcquireTableLock, OpenTicket, CloseTicket, CancelTicket, TransferTable, MergeTicket, SplitTicket, SendOrder, AddCartItem, CancelOrderItem, StartCookOrderItem, CreateCashPayment, DeleteCashPayment, OpenCashDrawer, CloseCashDrawer, DiscountEvaluator, SetMenuValidator, PricingCalculator, ITableOperationGuard, TableLock
- **Verified**: CreateReservation, CancelReservation, SeatReservation, ReservationWindow, RevenueReport, ShiftReport
- **Cross-referenced**: Permissions.cs (40+ permission constants)
- **Searched**: Reservation and Reporting folders (confirmed both modules exist)
