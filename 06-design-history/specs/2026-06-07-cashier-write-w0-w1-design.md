# Cashier Write — Complete Design Spec (W0 + W1 + W2)

> **Status:** ✅ Implemented — feature present in source code (verified 2026-07-03). Dated design record; source code is the current truth.

**Date:** 2026-06-07
**Status:** Implemented (W0, W1, W2 done — 103 tests).
**Branch:** `feature/cashier-write`

Scope: Backend cashier write subsystem — table lock (W0), ordering loop (W1), discount (W2).
Cancel (W3) needs CancellationReason admin (A); Close (W4) needs payment from another dev.

---

## Architecture Decisions (locked)

| # | Decision | Rationale |
|---|---|---|
| 1 | Every write handler calls `ITableOperationGuard.EnsureHeldAsync` first | Server-enforced table lock — FE cannot bypass |
| 2 | All `IBaseCommand` handlers auto-wrapped in a DB transaction via `TransactionPipelineBehavior` | Multiple SaveChanges = single atomic unit; no partial commits |
| 3 | `IMenuPriceResolver` shared between GetMenu and AddCartItem | Single source of truth for price resolution |
| 4 | Set-menu validation is server-side via pure `SetMenuValidator`; ChoicePricePerUnit = Σ ExtraPrice×qty | Client price never trusted |
| 5 | CartItem/OrderItem snapshot ItemCode, ItemName, UomCode, UomName, UnitPrice, VatPercent, SC% | Audit-immutable: master data changes don't affect old bills |
| 6 | `PricingCalculator.ComputeLine` is pure static — no DB, no clock | Testable without any mock |
| 7 | Discount auto-apply in SendOrder (server evaluates IsAutoApply=true policies) | FE doesn't need to know policy conditions |
| 8 | FIXED amount discount: distributed proportionally, last line absorbs rounding | Σ distributed = exact policy value, no rounding drift |
| 9 | 1-cấp discount: bigger magnitude wins, loser zero | Only one discount source active per line |
| 10 | Polling, not WebSocket | v1 simplicity; FE polls UpdatedAt cursor |

---

## Transaction Pipeline

```
Request đến
  ├─ ExceptionHandlingBehavior  (outermost)
  │   ├─ LoggingPipelineBehavior
  │   │   ├─ ValidationPipelineBehavior
  │   │   │   ├─ TransactionPipelineBehavior  (innermost)
  │   │   │   │   ├─ BEGIN TRANSACTION
  │   │   │   │   ├─ Handler (SaveChanges × N — all in 1 TX)
  │   │   │   │   ├─ COMMIT (ok) / ROLLBACK (throw)
```

**Key:** handler gọi SaveChanges nhiều lần (để lấy Id cho entity tiếp theo) → tất cả nằm trong 1 transaction. Gãy ở đâu → rollback hết. Không dữ liệu rác.

Added `DatabaseFacade Database { get; }` to `IDbContext` to support `BeginTransactionAsync`.

---

## W0 — Table Operation Lock

### Why
Two cashiers opening the same table → conflicting cart writes. Optimistic concurrency (Version column) doesn't help because AddCartItem inserts new rows (no row to conflict on). Need application-level pessimistic lock.

### Entity: `TableLock` (table `table_locks`)

| Column | Type | Purpose |
|---|---|---|
| `TableId` | int PK, FK→Table | Which table |
| `StaffAccountId` | int | Who holds the lock |
| `StaffName` | string | Denorm for display ("đang thao tác bởi X") |
| `AcquiredAt` | datetime2(3) | When lock was first acquired |
| `LastHeartbeatAt` | datetime2(3) | Last activity; TTL = 60s |

### Endpoints

**`POST api/cashier/tables/{tableId}/lock`** — AcquireTableLock (idempotent)
- No existing lock → INSERT (claim)
- My lock → UPDATE LastHeartbeatAt (heartbeat)
- Stale lock (LastHeartbeatAt + 60s < now) → UPDATE to me (takeover)
- Another's live lock → 409 `TableLock.HeldByOther("<staff name>")`
- On new acquisition: bump FLOOR_PLAN

**`DELETE api/cashier/tables/{tableId}/lock`** — ReleaseTableLock
- My lock → DELETE → bump FLOOR_PLAN
- No lock or not mine → no-op (safe for FE cleanup)

### Guard: `ITableOperationGuard`
```csharp
Task<Result> EnsureHeldAsync(int tableId, int staffId, CancellationToken ct);
```
- Called at the top of EVERY write handler (W1 + W2)
- Lock must exist, belong to staffId, not stale → else 409 `TableLock.NotHeld`
- Side effect: refreshes LastHeartbeatAt (active writes keep lock alive)

### GetFloorPlan integration
`TableDto` gains 3 nullable lock fields: `LockedByStaffId`, `LockedByName`, `LockedSince`.
Single query over `table_locks` for the area's tables, filtering stale rows in memory.

---

## W1 — Ordering Loop

### Flow overview

```
OpenTicket  →  AddCartItem*  →  SendOrder
                   ↕                    │
            UpdateCartItem         Auto-apply discount (W2)
            RemoveCartItem
```

Each ticket has multiple Orders (1 Order = 1 đợt gửi bếp "batch"). At any time, max 1 Order DRAFT (the current cart). SendOrder flips it to SENT; next AddCartItem creates a new DRAFT.

### 1. OpenTicket — `POST api/cashier/tickets`

**Permission:** `ticket:open`

**Flow:**
1. Guard lock on tableId
2. Table exists + active → derive areaId, counterId (table→area→counter)
3. Active OPEN CashDrawerSession at counterId → else `Ticket.NoOpenCashDrawer`
4. shiftId exists → else `Ticket.ShiftNotFound`
5. Create Ticket: Code="TK-PENDING", snapshot ServiceChargePercent/ServiceChargeVatPercent from Area, Status=OPEN, OpenedAt=now, WaiterStaffId=me
6. SaveChanges (lấy Id) → set Code = `TK-{yyyyMMdd}-{Id}`
7. Set Table.Status = Occupied
8. AuditLog "OPEN" → SaveChanges → bump FLOOR_PLAN

**Multiple tickets per table allowed** (split bill). Table goes back to Available only when ALL tickets on it are Closed/Cancelled (W3/W4).

**Response:** `{ ticketId, code }`

### 2. AddCartItem — `POST api/cashier/tickets/{ticketId}/cart-items`

**Permission:** `order:add_items`

**Flow:**
1. Guard lock → ticket OPEN
2. Load Item (IsActive) → not found → `Order.ItemNotFound`
3. Resolve price via `IMenuPriceResolver` (shared with GetMenu):

   ```
   1. Find active PriceTable for today (date window: BeginDate ≤ today ≤ EndDate)
   2. Tie-break: dated window > open-ended > newest BeginDate > newest CreatedAt
   3. Find PriceVariants matching the area (AppliesToAllAreas or explicit)
   4. For the item: find PriceEntry → most-specific variant wins (area-specific > all-areas)
   5. Return (BasePrice, IsVatIncluded) → normalize to pre-VAT BasePrice
   ```

   No price → `Order.ItemNotPriced`

4. **SINGLE item:** Details must be empty → else `Order.DetailsNotAllowed`
5. **SET_MENU item:** Load spec from DB (SetMenuDetails + ChoiceCategories + Modifiers):

   ```
   SetMenu
     └─ SetMenuDetail
          ├─ Component (MAIN_COMPONENT): ItemId, IsFixed
          └─ ChoiceCategory: CCId → Modifiers (ItemId, MinPer, MaxPer, ExtraPrice)
   ```

   → `SetMenuValidator.Validate(spec, selections)`:

   | Check | Fail → |
   |---|---|
   | All submitted components/modifiers exist in spec | Invalid |
   | All IsFixed=true components present | Invalid |
   | Distinct modifiers per CC ∈ [MinChoice, MaxChoice] | Invalid |
   | Each modifier qty ∈ [MinPerModifier, MaxPerModifier] | Invalid |
   | Modifier belongs to correct CC (membership) | Invalid |
   | Pass → ChoicePricePerUnit = Σ ExtraPrice × qty | |

6. **Get-or-create DRAFT Order** (OrderNumber = max existing + 1)
7. **Snapshot CartItem:** ItemCode, ItemName, UomCode, UomName, UnitPrice (pre-VAT), ChoicePricePerUnit, VatPercent, ServiceChargePercent, ServiceChargeVatPercent
8. Save → lưu CartItemDetail (component/modifier rows) → `CartRecomputeService.RecomputeAsync(orderId)` → Save → bump FLOOR_PLAN

**Response:** `{ cartItemId, orderId, lineTotal }`

### 3. UpdateCartItem — `PUT api/cashier/tickets/{ticketId}/cart-items/{cartItemId}`

**Permission:** `order:add_items`

**Three modes:**

| Mode | Input | Action |
|---|---|---|
| **Simple update** | qty > 0, details = null | Update qty + notes, keep existing details |
| **Modifier reconfig** | qty > 0, details = [...] | Diff incoming vs existing → match update / qty=0 delete / new insert → validate final state → apply → recompute ChoicePricePerUnit |
| **Remove** | qty = 0 | Delete cart item (details cascade) → recompute cart |

**Diff engine** (modifier reconfig):

```
1. Load existing CartItemDetails
2. Load SetMenuSpec from DB
3. Match by key (ChoiceCategoryId ?? 0, ItemId, ComponentType):
   existing              incoming
   ┌──────────────┐     ┌──────────────┐
   │ Comp 10 (fix) │────→│ Comp 10 (1)  │ → UPDATE
   │ Comp 11 (opt) │     │ Mod 20 (1)   │ → UPDATE
   │ Mod 20 (2)    │     │ Mod 21 (1)   │ → INSERT
   └──────────────┘     └──────────────┘
   Comp 11 not in incoming → DELETE
   Mod 20 qty 2→1 → UPDATE

4. Build final selection = (existing - deleted + updated + inserted)
5. SetMenuValidator.Validate(spec, finalSelection) → fail = rollback
6. Apply: update matched, delete marked, insert new
7. Update cartItem.ChoicePricePerUnit = Σ ExtraPrice × qty (from validator)
```

FE sends the complete desired modifier set in one call. BE determines what changed.

**`RemoveCartItem` (DELETE) still available** — RESTful alternative for explicit delete.

### 4. SendOrder — `POST api/cashier/tickets/{ticketId}/send-order`

**Permission:** `order:send_kitchen`

**Flow:**
1. Guard lock → ticket OPEN
2. Find DRAFT order → no cart → `Order.EmptyCart`
3. **Partition:**

   ```
   cartItemIds == null → whole send: selected = all, kept = []
   cartItemIds != null → partial send:
     - Unknown id → Order.CartItemNotFound
     - Selected = matching, kept = rest
   ```

4. **Partial send mechanics:**

   ```
   Before: Order #1 DRAFT = [A, B, C]
   Send [A, C]:
     → Create Order #2 DRAFT (OrderNumber = max + 1)
     → Move B → Order #2 (kept)
     → Order #1 = [A, C] → SENT (sent)
   
   Result: Order #1 SENT (đợt 1), Order #2 DRAFT (đợt 2)
   ```

   **Why move kept, not selected?** Order #1 has the earlier OrderNumber — must be the first batch sent.

5. **Copy CartItem → OrderItem:** snapshot all fields + KitchenStationId from Item at send time
6. **Copy CartItemDetail → OrderItemDetail**
7. Delete selected CartItems → flip order SENT (SentAt=now)
8. AuditLog "SEND_KITCHEN"
9. **TicketRecompute (lần 1)** — tính tiền chưa discount
10. **[W2] Auto-apply discount** (see below)
11. **TicketRecompute (lần 2)** — nếu discount được áp
12. Save → bump FLOOR_PLAN + KITCHEN (+ PRICING nếu auto-discount)

**Response:** `{ orderId, orderNumber, itemCount, totalAmount }`

---

## W2 — Discount

### Policy model (already built in admin)

```
DiscountPolicy
  ├─ Code (unique, ≤20), Name (≤150), Description? (≤500)
  ├─ DiscountType: TICKET_THRESHOLD | QUANTITY_ITEM
  ├─ IsAutoApply: true = server auto-applies on SendOrder; false = cashier picks manually
  ├─ DaysOfWeek?: CSV "1,2,3,4,5" (Mon=1..Sun=7); null = all days
  ├─ IsActive
  └─ Conditions[] (1..N)
       ├─ TICKET_THRESHOLD: ThresholdAmount (>0), ItemId/QuantityThreshold null
       ├─ QUANTITY_ITEM: ItemId + QuantityThreshold (>0), ThresholdAmount null
       ├─ AreaId? (optional scope)
       ├─ ApplyType: PERCENT | FIXED
       └─ DiscountValue: PERCENT 0..100 | FIXED VND ≥0
```

### DiscountEvaluator (pure static engine)

```csharp
DiscountEvaluator.Evaluate(
    discountType,      // TICKET_THRESHOLD | QUANTITY_ITEM
    daysOfWeek,        // CSV or null
    today,             // 1=Mon..7=Sun
    ticketSubtotal,    // current Ticket.Subtotal
    ticketAreaId,      // current Ticket.AreaId
    itemBuckets[],     // non-cancelled OrderItems grouped by ItemId (qty + subtotal)
    conditions[]       // policy's condition rows
) → Result? (ApplyType, DiscountValue, MatchedItemId)
```

**Evaluation order:**
1. DaysOfWeek gate: today must be in CSV (null = skip)
2. Area scope: condition.AreaId must match ticket.AreaId (null = skip)
3. Threshold check:
   - TICKET_THRESHOLD: ticketSubtotal ≥ condition.ThresholdAmount
   - QUANTITY_ITEM: Σ itemBuckets[condition.ItemId].TotalQuantity ≥ condition.QuantityThreshold
4. Pick condition with highest DiscountValue

### Auto-apply in SendOrder

```
TryAutoApplyDiscountAsync(ticketId):
  1. Load all DiscountPolicy where IsAutoApply=true AND IsActive=true
  2. For each policy → DiscountEvaluator.Evaluate(...)
  3. Pick best match (highest DiscountValue across all policies)
  4. Apply:
     PERCENT:
       TICKET_THRESHOLD → Ticket.DiscountPercent = value
       QUANTITY_ITEM   → OrderItem.LineDiscountPercent = value (matching ItemId)
     FIXED:
       Distribute amount proportionally by LineSubtotal,
       last line absorbs rounding error → Σ = exact policy value
  5. AuditLog "APPLY_DISCOUNT"
```

**FE doesn't call anything** — auto-apply is fully server-side.

### Manual apply — `POST api/cashier/tickets/{ticketId}/discount-policy`

**Permission:** `order:send_kitchen`

Cashier selects a policy (including IsAutoApply=false ones). Same evaluation + apply logic.
- Already has discount → 409 `Discount.AlreadyApplied` (remove first to switch)
- Policy not active/not found → 404 `Discount.PolicyNotFound`
- DaysOfWeek mismatch → 409 `Discount.DaysOfWeekMismatch`
- No condition matches → 409 `Discount.NotApplicable`

**Response:** `{ ticketId, discountAmount, totalAmount }`

### Remove discount — `DELETE api/cashier/tickets/{ticketId}/discount`

**Permission:** `order:send_kitchen`

Clears Ticket.DiscountPercent, Ticket.DiscountPolicyId, all OrderItem.Line/TicketDiscountPercent/Amount → TicketRecompute → AuditLog. **Idempotent** — OK to call with no discount applied.

**Response:** `{ ticketId, totalAmount }`

### PERCENT vs FIXED — how they flow through PricingCalculator

**PERCENT path:**
```
Handler sets:
  Ticket.DiscountPercent = 10  (TICKET_THRESHOLD)
  or OrderItem.LineDiscountPercent = 15 (QUANTITY_ITEM)

TicketRecompute copies:
  OrderItem.TicketDiscountPercent = Ticket.DiscountPercent

ComputeLine:
  lineDiscRaw = LineSubtotal × LineDiscountPercent / 100
  ticketDiscRaw = LineSubtotal × TicketDiscountPercent / 100
  → 1-cấp: bigger magnitude wins, loser = 0
  → Round each with "LineDiscount" key
```

**FIXED path:**
```
Handler distributes proportionally:
  affected = matching OrderItems
  totalAffected = Σ LineSubtotal
  For all but last:
    share = ROUND(FixedAmount × LineSubtotal / totalAffected, 2)
  Last:
    share = FixedAmount - Σ previous shares  (absorbs rounding)

Sets:
  OrderItem.TicketDiscountAmount = share  (TICKET_THRESHOLD)
  or OrderItem.LineDiscountAmount = share  (QUANTITY_ITEM)
  Percent fields = 0

TicketRecompute detects: percent=0 && amount>0 → forced amount

ComputeLine:
  hasForced = true
  → Use forced amount directly, skip percent calculation
  → Still 1-cấp: bigger of forced-line vs forced-ticket wins
```

**Why distribute FIXED proportionally (not convert to %)?**
- Converting 50,000đ → 6.666...% → round → 6.67% → multiply back → 49,995đ ≠ 50,000đ
- Direct distribution: Σ distributed = exact policy value, guaranteed

---

## PricingCalculator — All-in-one reference

### `ComputeLine(LinePricingInput, IRoundingConfig) → LinePricingResult`

```
Input: Quantity, UnitPrice, ChoicePricePerUnit, VatPercent,
       ServiceChargePercent, ServiceChargeVatPercent,
       LineDiscountPercent, TicketDiscountPercent,
       ForcedLineDiscountAmount?, ForcedTicketDiscountAmount?

Step 1 — LineSubtotal (GROSS):
  ROUND(Qty × (UnitPrice + ChoicePricePerUnit), "LineSubtotal")

Step 2 — Discount (1-cấp):
  IF forced amounts present → use directly (still 1-cấp on forced values)
  ELSE:
    lineDiscRaw   = LineSubtotal × LineDiscountPercent / 100
    ticketDiscRaw = LineSubtotal × TicketDiscountPercent / 100
    IF |line| >= |ticket| → line = ROUND(lineDiscRaw, "LineDiscount"), ticket = 0
    ELSE                  → ticket = ROUND(ticketDiscRaw, "LineDiscount"), line = 0
  totalDiscount = lineDiscount + ticketDiscount

Step 3 — Service Charge (on GROSS, before discount):
  ROUND(LineSubtotal × ServiceChargePercent / 100, "LineSc")

Step 4 — VAT of items (after discount):
  ROUND((LineSubtotal - totalDiscount) × VatPercent / 100, "LineVatItem")

Step 5 — VAT of service charge:
  ROUND(ServiceCharge × ServiceChargeVatPercent / 100, "LineVatSc")

Step 6 — Total VAT:
  VatItem + VatSc

Step 7 — LineTotal:
  ROUND(LineSubtotal - totalDiscount + ServiceCharge + Vat, "LineTotal")
```

### `ComputeHeader(IReadOnlyCollection<LinePricingResult>, IRoundingConfig) → HeaderPricingResult`

```
Subtotal        = ROUND(Σ LineSubtotal, "TicketSubtotal")
LineDiscTotal   = ROUND(Σ LineDiscountAmount, "TicketDiscount")
TicketDiscTotal = ROUND(Σ TicketDiscountAmount, "TicketDiscount")
DiscountAmount  = LineDiscTotal + TicketDiscTotal
SC              = ROUND(Σ ServiceChargeAmount, "TicketSc")
VAT             = ROUND(Σ VatAmount, "TicketVat")
TotalAmount     = ROUND(Σ LineTotal, "TicketTotal")
RoundingAdj     = TotalAmount - (Subtotal - Discount + SC + VAT)
```

### 14 Rounding Keys

| Key | Default digits | Used in |
|---|---|---|
| `I_ROUNDLINESUBTOTAL` | 2 | LineSubtotal |
| `I_ROUNDLINEDISCOUNT` | 2 | Discount per line |
| `I_ROUNDLINESC` | 2 | Service charge per line |
| `I_ROUNDLINEVATITEM` | 0 | VAT of items |
| `I_ROUNDLINEVATSC` | 0 | VAT of service charge |
| `I_ROUNDLINETOTAL` | 0 | Line total (what customer pays) |
| `I_ROUNDTICKETSUBTOTAL` | 2 | Ticket subtotal rollup |
| `I_ROUNDTICKETDISCOUNT` | 2 | Ticket discount rollup |
| `I_ROUNDTICKETSC` | 2 | Ticket SC rollup |
| `I_ROUNDTICKETVAT` | 0 | Ticket VAT rollup |
| `I_ROUNDTICKETTOTAL` | 0 | Total bill |
| `I_ROUNDTICKETADJUST` | 2 | Rounding adjustment |
| `I_ROUNDPRICEDETAIL` | 2 | BasePrice/DisplayPrice |
| `I_ROUNDMENUDISPLAY` | 0 | Menu display price |

All rounding via `Money.Round(value, rc, keyCode)` — MidpointRounding.AwayFromZero. Never `Math.Round` directly.

---

## Recompute Services

### `ICartRecomputeService.RecomputeAsync(orderId)`
- Called after: AddCartItem, UpdateCartItem, RemoveCartItem
- Recomputes every CartItem in the DRAFT order
- LineDiscountPercent = 0, TicketDiscountPercent = 0 (cart has no discount)
- Does NOT SaveChanges — caller owns the unit of work

### `ITicketRecomputeService.RecomputeAsync(ticketId)`
- Called after: SendOrder, ApplyDiscountPolicy, RemoveDiscount
- Three phases:
  1. Recompute each non-cancelled OrderItem (with discount percents/forced amounts)
  2. Rebuild TicketItemSum buckets (DELETE all + INSERT grouped by 9-field dimension key)
  3. Rollup Ticket header (ComputeHeader)
- Re-snapshots TicketDiscountPercent, ServiceChargePercent, ServiceChargeVatPercent from ticket header
- Does NOT SaveChanges

### `IRefreshPaymentTotalsService.RefreshAsync(ticketId)`
- Called after: AddTicketPayment, VoidPayment (other dev)
- Only refreshes PaidAmount + RefundAmount from SUCCESS payment rows
- No price recompute (payment doesn't change pricing)

---

## New Error Classes

### `TableLockErrors`
| Error | HTTP | When |
|---|---|---|
| `HeldByOther` | 409 | Another staff holds the lock (message includes name) |
| `NotHeld` | 409 | No lock held by caller (must acquire first) |

### `TicketErrors` (extended)
| Error | When |
|---|---|
| `NotOpen` | Ticket status != OPEN |
| `NoOpenCashDrawer` | No OPEN CashDrawerSession for the ticket's counter |
| `ShiftNotFound` | shiftId doesn't exist |

### `OrderErrors` (new)
| Error | When |
|---|---|
| `EmptyCart` | No DRAFT order or no cart items |
| `CartItemNotFound` | cartItemId not in ticket's DRAFT order |
| `ItemNotFound` | item doesn't exist or not active |
| `ItemNotPriced` | Item has no active price entry |
| `InvalidSetMenuSelection` | Set-menu validation failed |
| `DetailsNotAllowed` | SINGLE item received details |

### `DiscountErrors` (new)
| Error | When |
|---|---|
| `PolicyNotFound` | Policy doesn't exist or not active |
| `NotApplicable` | No condition matches the ticket |
| `DaysOfWeekMismatch` | Policy not active today |
| `AlreadyApplied` | Another discount already on ticket |

---

## Test Coverage (103 tests, 0 fail)

| Test file | Count | Scope |
|---|---|---|
| `OrderingLoopTests` | 8 | Full loop, no-lock, no-drawer, empty cart, remove, partial send, unknown item, qty=0 remove |
| `SetMenuValidatorTests` | 9 | Valid, missing fixed, unknown, min/max, modifier qty, not option, wrong CC, optional |
| `TableLockTests` | 8 | Acquire, heartbeat, blocked, stale, release, no-op, guard |
| `DiscountEvaluatorTests` | 11 | Threshold, qty item, area scope, days, FIXED, highest value |
| `DiscountIntegrationTests` | 6 | PERCENT, FIXED distribute, not active, already applied, remove, remove idempotent |
| `DiscountPolicyTests` | 12 | Admin CRUD integration |
| `DiscountPolicyValidatorTests` | 14 | Admin validator unit |
| Other existing | 35 | Cashier read, menu, areas, choice categories, set menus |

---

## Key files reference

| Layer | File | Purpose |
|---|---|---|
| Domain | `Sales/Ticket.cs` | Ticket entity — DiscountPercent, DiscountPolicyId, all money fields |
| Domain | `Sales/OrderItem.cs` | Line item — Line/Ticket discount percent + amount, all money fields |
| Domain | `Sales/CartItem.cs` | Cart line — pre-send snapshot |
| Domain | `Sales/CartItemDetail.cs` | Set-menu modifier/component selections in cart |
| Domain | `Sales/OrderItemDetail.cs` | Same, persisted after send |
| Domain | `Restaurant/TableLock.cs` | Per-table operation lock entity |
| Domain | `Operations/DiscountPolicy.cs` | Policy header |
| Domain | `Operations/DiscountPolicyCondition.cs` | Condition rows |
| Domain | `Sales/TicketErrors.cs`, `OrderErrors.cs`, `DiscountErrors.cs` | Error catalogs |
| Application | `Cashier/OpenTicket/OpenTicket.cs` | Handler |
| Application | `Cashier/AddCartItem/AddCartItem.cs` | Handler + BuildAndValidateSetMenuAsync |
| Application | `Cashier/AddCartItem/SetMenuValidator.cs` | Pure validation — 9 unit tests |
| Application | `Cashier/UpdateCartItem/UpdateCartItem.cs` | Handler + diff engine |
| Application | `Cashier/RemoveCartItem/RemoveCartItem.cs` | Handler |
| Application | `Cashier/SendOrder/SendOrder.cs` | Handler + TryAutoApplyDiscountAsync |
| Application | `Cashier/AcquireTableLock/AcquireTableLock.cs` | Handler |
| Application | `Cashier/ReleaseTableLock/ReleaseTableLock.cs` | Handler |
| Application | `Cashier/ApplyDiscountPolicy/ApplyDiscountPolicy.cs` | Handler — manual apply |
| Application | `Cashier/RemoveDiscount/RemoveDiscount.cs` | Handler — remove discount |
| Application | `DiscountPolicies/DiscountEvaluator.cs` | Pure evaluation engine — 11 unit tests |
| Application | `DiscountPolicies/DiscountConditionRules.cs` | Admin validation (discriminator, duplicate trigger) |
| Application | `Abstraction/Pricing/PricingCalculator.cs` | Pure pricing math |
| Application | `Abstraction/Pricing/Money.cs` | Single rounding entry point |
| Application | `Abstraction/Pricing/RoundingKeys.cs` | 14 rounding key constants |
| Application | `Abstraction/Pricing/ICartRecomputeService.cs` | Interface |
| Application | `Abstraction/Pricing/ITicketRecomputeService.cs` | Interface |
| Application | `Abstraction/Pricing/IMenuPriceResolver.cs` | Shared price resolver interface |
| Application | `Abstraction/Tables/ITableOperationGuard.cs` | Lock guard interface |
| Application | `Abstraction/Behaviors/TransactionPipelineBehavior.cs` | Auto-transaction for all commands |
| Infrastructure | `Pricing/CartRecomputeService.cs` | Cart recompute implementation |
| Infrastructure | `Pricing/TicketRecomputeService.cs` | Ticket recompute (3-phase) |
| Infrastructure | `Pricing/MenuPriceResolver.cs` | Price resolver implementation |
| Infrastructure | `Tables/TableOperationGuard.cs` | Lock guard implementation |
| Api | `Endpoints/Cashier/Tickets/*.cs` | 11 endpoint files |
