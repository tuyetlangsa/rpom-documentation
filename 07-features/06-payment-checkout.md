# 06 — Payment & Checkout

> **Source-code verified 2026-08-15.** Every claim traces to a specific file:line.

## 1. Overview

- **Purpose**: Process payments for restaurant tickets (bills) — cashier accepts cash or QR bank transfer, optionally applies discounts, handles refunds/change, then closes the ticket and produces an immutable invoice snapshot. All money math (discount distribution, service charge, VAT, rounding) is computed server-side by `TicketRecomputeService`.
- **Actors**: Cashier (initiates payment), Customer (pays), Bank gateway / SePay (QR webhook callback), Manager (discount override — deferred).
- **Key Entities**: `Ticket`, `TicketPaymentDetail`, `PaymentTransaction`, `PaymentMethod`, `TicketInvoice`, `TicketInvoiceLine`, `EInvoice`, `DiscountPolicy`, `DiscountPolicyCondition`.

### Payment flow — end-to-end sequence

```
  Cashier                                    BE                                             SePay
    │                                         │                                               │
    ├─ Open ticket ──────────────────────────►│                                               │
    ├─ SendOrder (cart→kitchen) ─────────────►│                                               │
    │                                         ├─ auto-apply discount if IsAutoApply policy
    │                                         │   matches (SendOrder.cs:270-277)
    ├─ [Optional] manual ApplyDiscountPolicy ►│                                               │
    │                                         │
    ├─ Select Cash method ───────────────────►│                                               │
    │  POST /payments/cash                    ├─ validate: ticket OPEN, drawer OPEN,
    │   {amount, receivedAmount}              │   no pending payment, amount ≤ remaining
    │                                         ├─ create SUCCESS TicketPaymentDetail
    │                                         ├─ create negative change line if overpaid
    │                                         ├─ RefreshPaymentTotals (PaidAmount ↗)
    │                                         └─ return PaymentId, ChangeAmount ────────────►│
    │◄─ change given to customer              │                                               │
    │                                         │                                               │
    ├─ [Alternative] Select QR method ───────►│                                               │
    │  POST /payments/qr                      ├─ validate (same gate)
    │   {amount}                              ├─ create PENDING TicketPaymentDetail
    │                                         ├─ generate VietQR URL via SePay image renderer
    │                                         ├─ return QrImageUrl, ReferenceCode ──────────►│
    │◄─ show QR to customer ──────────────────┼─────────────────────────────────► Customer scans
    │                                         │                                               │
    │                                         │◄─ Customer transfers money via bank app
    │                                         │◄─ SePay sends Webhook ────────────────────────│
    │                                         ├─ HMAC-SHA256 verification
    │                                         ├─ match ReferenceCode -> PENDING payment
    │                                         ├─ validate TransferAmount == payment.Amount
    │                                         ├─ PaymentTransaction: UNMATCHED→MATCHED
    │                                         ├─ TicketPaymentDetail: PENDING→SUCCESS
    │                                         ├─ PaidAmount += amount
    │  GET /payments/{id}/status ◄────────────┤                                                 
    │   (polling loop until SUCCESS)          │                                               │
    │                                         │                                               │
    ├─ CloseTicket ──────────────────────────►│                                               │
    │  POST /tickets/{id}/close               ├─ validate: no pending payment, fully paid,
    │                                         │   no PROCESSING orders
    │                                         ├─ auto-cancel remaining DRAFT/SENT orders
    │                                         ├─ create TicketInvoice (immutable snapshot)
    │                                         ├─ Table → AVAILABLE (if no other open ticket)
    │                                         ├─ auto-print final bill if configured
    │                                         └─ Ticket: OPEN→CLOSED ────────────────────────►│
```

---

## 2. Entity Schema

### 2.1 TicketPaymentDetail

A single payment event against a Ticket. A ticket can have multiple rows (e.g. 200k cash + 100k QR = pay 300k in 2 txns). `Ticket.PaidAmount = Σ Amount WHERE Status=SUCCESS`.

| Field | Type | Constraints | Description | Source |
|---|---|---|---|---|
| `Id` | `long` | PK | Auto-increment identity | `TicketPaymentDetail.cs:13` |
| `TicketId` | `long` | FK → Ticket.Id, NOT NULL | Parent ticket | `TicketPaymentDetail.cs:14` |
| `PaymentMethodId` | `int` | FK → PaymentMethod.Id | CASH or QR | `TicketPaymentDetail.cs:15` |
| `Amount` | `decimal` | NOT NULL | Positive paid amount. Negative for change/refund lines | `TicketPaymentDetail.cs:18` |
| `Status` | `string` | NOT NULL, check constraint | PENDING \| SUCCESS \| CANCELLED \| DELETED | `TicketPaymentDetail.cs:21` |
| `ProcessedAt` | `DateTime?` | nullable | When transitioned to terminal status. NULL for INITIATED | `TicketPaymentDetail.cs:24` |
| `ProcessedByStaffId` | `int` | FK → StaffAccount.Id | Cashier who initiated the transaction | `TicketPaymentDetail.cs:27` |
| `TransactionRef` | `string?` | nullable, unique per ticket | Vendor transaction ID for QR/Card; NULL for Cash | `TicketPaymentDetail.cs:30` |
| `ExpiresAt` | `DateTime?` | nullable | TTL for pending QR codes. Upon expiration, customer display hides the QR and the polling loop auto-cancels | `TicketPaymentDetail.cs:37` |
| `PosTerminalId` | `int?` | FK → PosTerminal.Id | POS terminal that created this payment | `TicketPaymentDetail.cs:39` |
| `Notes` | `string?` | nullable | Free-text remark | `TicketPaymentDetail.cs:41` |
| `CreatedAt` | `DateTime` | NOT NULL | Audit timestamp | `TicketPaymentDetail.cs:42` |
| `UpdatedAt` | `DateTime` | NOT NULL | Poll cursor for async QR vendor callback updates | `TicketPaymentDetail.cs:45` |
| `ParentPaymentDetailId` | `long?` | FK → self, nullable | Links change/refund lines to their originating payment. When the parent is deleted, children are also soft-deleted | `TicketPaymentDetail.cs:47` |

**Navigation properties** (`TicketPaymentDetail.cs:49-53`):
- `Ticket` → `Ticket`
- `PaymentMethod` → `PaymentMethod`
- `ProcessedByStaff` → `StaffAccount`
- `ParentPaymentDetail` → `TicketPaymentDetail` (self-reference; `TicketPaymentDetailConfiguration.cs` has FK)
- `ChildPaymentDetails` → `ICollection<TicketPaymentDetail>`

**Status transitions** (`TicketPaymentStatus.cs:7-12`):
```
PENDING  ──→  SUCCESS     (cashier confirms / vendor callback)
PENDING  ──→  CANCELLED   (cashier cancels pending payment e.g. abandoned QR scan)
SUCCESS  ──→  DELETED     (cashier soft-deletes payment record for audit)
```

**EF Configuration** (`TicketPaymentDetailConfiguration.cs`):
- Check constraint on `Status` column (must be one of the four values)
- Unique filtered index on `(TicketId, TransactionRef) WHERE transaction_ref IS NOT NULL`
- FK from `ParentPaymentDetailId` to `Id` (self-join)

### 2.2 PaymentTransaction

Raw SePay webhook payload — independent from matched payments. Serves as the audit trail for all bank transfer events.

| Field | Type | Constraints | Description | Source |
|---|---|---|---|---|
| `Id` | `long` | PK | Auto-increment identity | `PaymentTransaction.cs:6` |
| `Gateway` | `string` | NOT NULL, default "SEPAY" | Payment gateway identifier | `PaymentTransaction.cs:8` |
| `GatewayTransactionId` | `long` | NOT NULL | SePay's unique transaction ID (idempotency key) | `PaymentTransaction.cs:10` |
| `BankBrand` | `string?` | nullable | Bank name (e.g. "VCB", "BIDV") | `PaymentTransaction.cs:12` |
| `AccountNumber` | `string?` | nullable | Target account number | `PaymentTransaction.cs:14` |
| `SubAccount` | `string?` | nullable | Optional sub-account; can be empty | `PaymentTransaction.cs:16` |
| `TransferType` | `string` | NOT NULL, default "in" | "in" (incoming) or "out" | `PaymentTransaction.cs:18` |
| `TransferAmount` | `decimal` | NOT NULL | Amount transferred from customer | `PaymentTransaction.cs:20` |
| `Accumulated` | `decimal` | NOT NULL, can be 0 | Accumulated balance from bank (may be 0 if bank didn't pay interest) | `PaymentTransaction.cs:22` |
| `Code` | `string?` | nullable | SePay transaction code (often empty — bank-specific) | `PaymentTransaction.cs:24` |
| `Content` | `string?` | nullable | Bank transfer memo/description; contains the `RPOM{paymentId}` reference | `PaymentTransaction.cs:26` |
| `ReferenceCode` | `string?` | nullable | SePay's own reference code | `PaymentTransaction.cs:28` |
| `Description` | `string?` | nullable | Additional description | `PaymentTransaction.cs:30` |
| `TransactionDate` | `DateTime` | NOT NULL | When the bank transfer occurred (UTC; converted from SePay's Vietnam time) | `PaymentTransaction.cs:32` |
| `RawPayload` | `string?` | nullable | Complete raw JSON body (for audit/replay verification) | `PaymentTransaction.cs:34` |
| `Status` | `string` | NOT NULL, default UNMATCHED | UNMATCHED \| MATCHED \| MISMATCH \| DUPLICATE \| IGNORED | `PaymentTransaction.cs:36` |
| `MatchedReferenceCode` | `string?` | nullable | The reference code that was matched (`RPOM{paymentId}`) | `PaymentTransaction.cs:38` |
| `MatchedPaymentDetailId` | `long?` | FK → TicketPaymentDetail.Id, nullable | NULL while unmatched | `PaymentTransaction.cs:40` |
| `CreatedAt` | `DateTime` | NOT NULL | — | `PaymentTransaction.cs:42` |
| `UpdatedAt` | `DateTime` | NOT NULL | — | `PaymentTransaction.cs:43` |

**Navigation**: `MatchedPaymentDetail` → `TicketPaymentDetail` (`PaymentTransaction.cs:45`)

**Status values** (`PaymentTransactionStatus.cs`):
| Status | Meaning |
|---|---|
| `UNMATCHED` | No pending payment found for this transfer (kept for manual reconciliation) |
| `MATCHED` | Successfully linked to a PENDING TicketPaymentDetail and settled it |
| `MISMATCH` | Payment found but transferred amount != expected amount |
| `DUPLICATE` | Gateway re-delivered a transaction already processed (idempotent no-op) |
| `IGNORED` | Irrelevant transaction (e.g. outbound transfer) |

### 2.3 PaymentMethod

Lookup table seeded at system setup. v1 supports CASH and QR only.

| Field | Type | Constraints | Description | Source |
|---|---|---|---|---|
| `Id` | `int` | PK | Auto-increment identity | `PaymentMethod.cs:11` |
| `Code` | `string` | NOT NULL | CASH \| QR \| CARD (future) | `PaymentMethod.cs:14` |
| `Name` | `string` | NOT NULL | Display name (e.g. "Ti?n m?t", "Qu?t m? QR") | `PaymentMethod.cs:16` |
| `Description` | `string?` | nullable | — | `PaymentMethod.cs:17` |
| `DisplayOrder` | `short` | NOT NULL | Sort key for UI | `PaymentMethod.cs:18` |
| `IsActive` | `bool` | default true | Soft disable | `PaymentMethod.cs:19` |

**Constants** (`PaymentMethodCodes.cs`):
- `Cash = "CASH"` 
- `Qr = "QR"`

### 2.4 TicketInvoice

**IMMUTABLE** snapshot of the final bill at ticket close time. Created ONCE by the CloseTicket handler when a ticket transitions `OPEN -> CLOSED`. Never updated or deleted after creation — source of truth for reports. 1:1 with Ticket.

| Field | Type | Notes | Source |
|---|---|---|---|
| `Id` | `long` | PK | `TicketInvoice.cs:13` |
| `TicketId` | `long` | FK → Ticket.Id (1:1) | `TicketInvoice.cs:16` |
| `TicketCode` | `string` | Snapshot from Ticket.Code | `TicketInvoice.cs:19` |
| `CounterId` | `int` | Denorm | `TicketInvoice.cs:20` |
| `AreaId` | `int` | — | `TicketInvoice.cs:21` |
| `ShiftId` | `int` | — | `TicketInvoice.cs:22` |
| `TableId` | `int` | — | `TicketInvoice.cs:23` |
| `TableCode` | `string` | Snapshot from Table.Code | `TicketInvoice.cs:24` |
| `GuestCount` | `short` | — | `TicketInvoice.cs:25` |
| `WaiterStaffId` | `int?` | Snapshot | `TicketInvoice.cs:26` |
| `WaiterName` | `string?` | Snapshot from StaffAccount.FullName | `TicketInvoice.cs:27` |
| `ClosedByStaffId` | `int?` | Cashier who closed | `TicketInvoice.cs:28` |
| `ClosedByName` | `string?` | Snapshot | `TicketInvoice.cs:29` |
| `Subtotal` | `decimal` | Money snapshot | `TicketInvoice.cs:32` |
| `DiscountAmount` | `decimal` | — | `TicketInvoice.cs:33` |
| `DiscountPercent` | `decimal` | — | `TicketInvoice.cs:34` |
| `ServiceChargeAmount` | `decimal` | — | `TicketInvoice.cs:35` |
| `ServiceChargePercent` | `decimal` | — | `TicketInvoice.cs:36` |
| `VatAmount` | `decimal` | — | `TicketInvoice.cs:37` |
| `TotalAmount` | `decimal` | — | `TicketInvoice.cs:38` |
| `RoundingAdjustment` | `decimal` | — | `TicketInvoice.cs:39` |
| `PaidAmount` | `decimal` | — | `TicketInvoice.cs:40` |
| `RefundAmount` | `decimal` | — | `TicketInvoice.cs:41` |
| `ChangeAmount` | `decimal` | — | `TicketInvoice.cs:42` |
| `OpenedAt` | `DateTime` | — | `TicketInvoice.cs:45` |
| `ClosedAt` | `DateTime` | — | `TicketInvoice.cs:46` |

**Navigation**: `Ticket` (parent), `Lines` → `ICollection<TicketInvoiceLine>` (`TicketInvoice.cs:50-51`)

### 2.5 TicketInvoiceLine

**IMMUTABLE** line item within a TicketInvoice. Each row corresponds to one `TicketItemSum` bucket at close time. Never updated or deleted after creation.

| Field | Type | Notes | Source |
|---|---|---|---|
| `Id` | `long` | PK | `TicketInvoiceLine.cs:12` |
| `TicketInvoiceId` | `long` | FK → TicketInvoice.Id | `TicketInvoiceLine.cs:13` |
| `ItemId` | `int` | — | `TicketInvoiceLine.cs:15` |
| `ItemCode` | `string` | Snapshot | `TicketInvoiceLine.cs:16` |
| `ItemName` | `string` | Snapshot | `TicketInvoiceLine.cs:17` |
| `UomCode` | `string` | Snapshot | `TicketInvoiceLine.cs:18` |
| `UomName` | `string` | Snapshot | `TicketInvoiceLine.cs:19` |
| `UnitPrice` | `decimal` | Pre-VAT, pre-SC | `TicketInvoiceLine.cs:20` |
| `ChoicePricePerUnit` | `decimal` | Modifier/choice upcharge | `TicketInvoiceLine.cs:21` |
| `Quantity` | `decimal` | Aggregated from TicketItemSum | `TicketInvoiceLine.cs:22` |
| `VatPercent` | `decimal` | Snapshot | `TicketInvoiceLine.cs:23` |
| `ServiceChargePercent` | `decimal` | Snapshot | `TicketInvoiceLine.cs:24` |
| `ServiceChargeVatPercent` | `decimal` | Snapshot | `TicketInvoiceLine.cs:25` |
| `LineDiscountPercent` | `decimal` | Per-item discount % | `TicketInvoiceLine.cs:26` |
| `TicketDiscountPercent` | `decimal` | Ticket-level discount % | `TicketInvoiceLine.cs:27` |
| `LineSubtotal` | `decimal` | Gross line total before discount/SC/VAT | `TicketInvoiceLine.cs:28` |
| `TotalDiscount` | `decimal` | Total discount applied (Line + Ticket, winner takes all) | `TicketInvoiceLine.cs:29` |
| `ServiceChargeAmount` | `decimal` | — | `TicketInvoiceLine.cs:30` |
| `VatAmount` | `decimal` | — | `TicketInvoiceLine.cs:31` |
| `TotalAmount` | `decimal` | Final line total | `TicketInvoiceLine.cs:32` |
| `DisplayOrder` | `int` | Sort key | `TicketInvoiceLine.cs:33` |

### 2.6 EInvoice

e-Invoice (Hoa don dien tu) request. 1:1 specialization of Ticket — PK = FK = TicketId. Existence of a row marks the Ticket as having a VAT invoice request. Buyer info is copied from Ticket's `BuyerXxx` fields at close time; a background worker publishes to the MInvoice provider after a grace window.

| Field | Type | Notes | Source |
|---|---|---|---|
| `TicketId` | `long` | PK = FK → Ticket.Id (1:1) | `EInvoice.cs:13` |
| `CustomerName` | `string` | NOT NULL | `EInvoice.cs:15` |
| `TaxCode` | `string?` | MST (10 or 13 characters) | `EInvoice.cs:18` |
| `Address` | `string?` | — | `EInvoice.cs:20` |
| `Email` | `string?` | For sending e-invoice | `EInvoice.cs:21` |
| `IssuedAt` | `DateTime?` | NULL while pending | `EInvoice.cs:24` |
| `ExternalInvoiceNumber` | `string?` | Assigned by provider (future), NULL in v1 | `EInvoice.cs:27` |
| `Notes` | `string?` | — | `EInvoice.cs:29` |
| `CreatedAt` | `DateTime` | Audit timestamp | `EInvoice.cs` (inherited) |
| `UpdatedAt` | `DateTime` | Poll cursor | `EInvoice.cs` (inherited) |
| `Status` | `string` | PENDING \| PUBLISHING \| PUBLISHED \| FAILED \| CANCELLED. See `EInvoiceStatus.cs` | `EInvoice.cs:32` |
| `BuyerType` | `string` | INDIVIDUAL \| COMPANY. Default INDIVIDUAL | `EInvoice.cs:33` |
| `PhoneNumber` | `string?` | Buyer phone (máy tính tiền) | `EInvoice.cs:35` |
| `Cccd` | `string?` | Buyer identity card (CCCD/CMND) | `EInvoice.cs:36` |
| `ScheduledPublishAt` | `DateTime?` | = ClosedAt + publish_delay_minutes. Worker publishes when now >= this | `EInvoice.cs:38` |
| `Mcqt` | `string?` | Mã cơ quan thuế (23 chars), assigned by provider | `EInvoice.cs:40` |
| `LookupCode` | `string?` | Số bảo mật / mã tra cứu, assigned by provider | `EInvoice.cs:41` |
| `InvoiceGuid` | `string?` | hoadon68_id from provider | `EInvoice.cs:42` |
| `InvoiceSeries` | `string?` | Ký hiệu snapshot | `EInvoice.cs:43` |
| `InvoiceNumber` | `int?` | Số hóa đơn (shdon) | `EInvoice.cs:44` |
| `RetryCount` | `int` | Number of publish attempts | `EInvoice.cs:46` |
| `LastError` | `string?` | Last error message from provider | `EInvoice.cs:47` |
| `PublishedAt` | `DateTime?` | When successfully published | `EInvoice.cs:48` |
| `Version` | `int` | Optimistic concurrency (worker vs manual button). EF IsConcurrencyToken | `EInvoice.cs:50` |

### 2.7 Ticket (payment-related fields)

| Field | Type | Notes | Source |
|---|---|---|---|
| `DiscountPolicyId` | `int?` | FK → DiscountPolicy.Id. NULL = no discount | `Ticket.cs:62` |
| `DiscountPercent` | `decimal` | Ticket-level discount % the cashier set / a policy resolved | `Ticket.cs:65` |
| `DiscountAmount` | `decimal` | Total discount applied (distributed across line items) | `Ticket.cs:68` |
| `LineDiscountTotal` | `decimal` | Σ OrderItem.LineDiscountAmount | `Ticket.cs:82` |
| `TicketDiscountTotal` | `decimal` | Σ OrderItem.TicketDiscountAmount | `Ticket.cs:85` |
| `ServiceChargePercent` | `decimal` | Snapshot from Area at open | `Ticket.cs:74` |
| `ServiceChargeAmount` | `decimal` | — | `Ticket.cs:76` |
| `ServiceChargeVatPercent` | `decimal` | Snapshot from Area | `Ticket.cs:79` |
| `VatAmount` | `decimal` | — | `Ticket.cs:90` |
| `TotalAmount` | `decimal` | Subtotal - DiscountAmount + SC + VAT | `Ticket.cs:93` |
| `RoundingAdjustment` | `decimal` | Rounding error: TotalAmount - (Subtotal - Discount + SC + VAT) | `Ticket.cs:106` |
| `PaidAmount` | `decimal` | Σ TicketPaymentDetail.Amount for SUCCESS rows | `Ticket.cs:109` |
| `RefundAmount` | `decimal` | MAX(0, PaidAmount - TotalAmount) — **still owed back** to the customer, not "already refunded". Returns to 0 once the refund is settled. Derived, never assigned per transaction | `Ticket.cs:112` |
| `ChangeAmount` | `decimal` | **Total** cash handed back over the ticket's life = |Σ negative SUCCESS payment rows| — change **and** refunds combined. Derived | `Ticket.cs:121` |
| `Version` | `int` | Optimistic concurrency | `Ticket.cs:138` |

### 2.7A Ticket Buyer Info (TicketBuyerInfo)

Buyer information stored directly on the Ticket entity. Set via `UpdateTicketBuyer` endpoint before close. At `CloseTicket` time, these fields are copied to the `EInvoice` snapshot. Only editable while the ticket is OPEN.

| Field | Type | Notes | Source |
|---|---|---|---|
| `BuyerCustomerName` | `string?` | Buyer name (individual) or company name. NULL = not set | `Ticket.cs` |
| `BuyerTaxCode` | `string?` | Tax code (MST). NULL = INDIVIDUAL, NOT NULL = COMPANY | `Ticket.cs` |
| `BuyerAddress` | `string?` | Company address (only when BuyerType = COMPANY) | `Ticket.cs` |
| `BuyerEmail` | `string?` | Email for e-invoice delivery | `Ticket.cs` |
| `BuyerPhoneNumber` | `string?` | Buyer phone number | `Ticket.cs` |
| `BuyerCccd` | `string?` | Buyer CCCD/CMND (identity card) | `Ticket.cs` |
| `BuyerType` | `string` | "INDIVIDUAL" \| "COMPANY" — derived from BuyerTaxCode. Default "INDIVIDUAL" | `Ticket.cs` |

### 2.8 DiscountPolicy

Discount rule definition. Two types: `TICKET_THRESHOLD` (triggered by total ticket subtotal) and `QUANTITY_ITEM` (triggered by quantity of a specific item). Each policy has 1..N condition rows. **BR-09: no ad-hoc cashier discount — all discounts come from a policy.**

| Field | Type | Notes | Source |
|---|---|---|---|
| `Id` | `int` | PK | `DiscountPolicy.cs:12` |
| `Code` | `string` | NOT NULL, unique | `DiscountPolicy.cs:13` |
| `Name` | `string` | — | `DiscountPolicy.cs:14` |
| `Description` | `string?` | — | `DiscountPolicy.cs:15` |
| `DiscountType` | `string` | TICKET_THRESHOLD \| QUANTITY_ITEM | `DiscountPolicy.cs:18` |
| `IsAutoApply` | `bool` | True = system auto-applies when conditions match (on SendOrder); false = cashier picks manually | `DiscountPolicy.cs:21` |
| `DaysOfWeek` | `string?` | Comma-separated 1=Mon..7=Sun; NULL = all days | `DiscountPolicy.cs:24` |
| `IsActive` | `bool` | Default true | `DiscountPolicy.cs:26` |

**Navigation**: `Conditions` → `ICollection<DiscountPolicyCondition>` (`DiscountPolicy.cs:30`)

### 2.9 DiscountPolicyCondition

Condition rows for a DiscountPolicy. Field usage depends on parent's `DiscountType`:
- `TICKET_THRESHOLD` → `ThresholdAmount` set, `ItemId`/`QuantityThreshold` NULL
- `QUANTITY_ITEM` → `ItemId` + `QuantityThreshold` set, `ThresholdAmount` NULL

| Field | Type | Notes | Source |
|---|---|---|---|
| `Id` | `int` | PK | `DiscountPolicyCondition.cs:16` |
| `DiscountPolicyId` | `int` | FK → DiscountPolicy.Id, cascade delete | `DiscountPolicyCondition.cs:19` |
| `ThresholdAmount` | `decimal?` | TICKET_THRESHOLD: ticket subtotal must be >= this | `DiscountPolicyCondition.cs:22` |
| `ItemId` | `int?` | QUANTITY_ITEM: which Item triggers the discount | `DiscountPolicyCondition.cs:25` |
| `QuantityThreshold` | `decimal?` | QUANTITY_ITEM: customer must buy >= this many | `DiscountPolicyCondition.cs:28` |
| `AreaId` | `int?` | Optional scope; NULL = all areas | `DiscountPolicyCondition.cs:31` |
| `ApplyType` | `string` | PERCENT \| FIXED | `DiscountPolicyCondition.cs:34` |
| `DiscountValue` | `decimal` | PERCENT: 0-100; FIXED: VND amount | `DiscountPolicyCondition.cs:37` |
| `DisplayOrder` | `short` | Sort for condition evaluation order | `DiscountPolicyCondition.cs:39` |

---

## 3. Cash Payment Flow

### 3.1 Create Cash Payment

**Endpoint**: `POST api/tickets/{ticketId:long}/payments/cash` (`CreateCashPaymentEndpoint.cs:13`)
**Permission**: `payment:cash` (`Permissions.PaymentCash`)
**Response**: 201 Created with `CreateCashPayment.Response`

**Handler**: `CreateCashPayment.cs` (lines 67-226)

**Validations** (`CreateCashPayment.cs:74-120`):
1. Ticket must exist and be OPEN (`PaymentErrors.TicketNotOpen`)
2. Table must exist and be active
3. CashDrawerSession must be OPEN at the ticket's counter (`PaymentErrors.CashDrawerSessionsNotOpen`)
4. No PENDING payment exists (`PaymentErrors.PendingPaymentExists`)
5. If Amount > 0 (normal payment): remaining must be > 0 (`PaymentErrors.NothingToPay`) and Amount must not exceed remaining (`PaymentErrors.AmountExceedsRemaining`)
6. `ReceivedAmount >= Amount` when `Amount > 0` (validator rule)
7. When `Amount == 0` (pure refund): `ReceivedAmount < 0` (validator rule)
8. PaymentMethod with Code="CASH" must exist (`PaymentErrors.PaymentMethodMissing`)

**Transaction logic** (`CreateCashPayment.cs:140-172`):

1. **Line 1** — `TicketPaymentDetail` with `Amount = ReceivedAmount` and `Status = SUCCESS` (immediate settlement).
2. **Line 2** — if `ReceivedAmount > Amount` (change due), a **second** `TicketPaymentDetail` with `Amount = -changeAmount` and `Status = SUCCESS`, linked via `ParentPaymentDetailId`. This negative line represents the cash given back to the customer (e.g. customer gave 500k for a 380k bill: line1=+500k, line2=-120k change).
3. Both lines are created in the same `SaveChangesAsync` call.
4. After save: `RefreshPaymentTotalsService.RefreshAsync` recalculates `Ticket.PaidAmount`, `Ticket.RefundAmount` **and** `Ticket.ChangeAmount` — all three are derived from the payment rows.

**Change calculation** (`RefreshPaymentTotalsService.cs:25-33`):
```
Ticket.ChangeAmount = |Σ Amount|  WHERE Status = SUCCESS AND Amount < 0
```
The handler's local `changeAmount = receivedAmount - amount` (`CreateCashPayment.cs:132`) is used only to create the paired negative line and to fill the response — it is **not** written to the ticket. Assigning per transaction used to break three ways: a later exact payment overwrote an earlier transaction's change, a QR payment left a stale cash figure behind, and deleting the payment left the field orphaned. Deriving it fixes all three, because a deleted row is no longer `SUCCESS`.

**Refund transaction** (`CreateCashPayment.cs:107-126`):
When `Amount = 0` and `ReceivedAmount < 0`, this is a pure refund transaction — the cashier hands cash back for an overpaid bill. Validator enforces the shape (`Amount >= 0`, and `ReceivedAmount < 0` exactly when `Amount = 0`), so **a negative `Amount` is rejected**: the refund goes in `ReceivedAmount`.

`isRefund` skips the `NothingToPay` and `AmountExceedsRemaining` guards — necessary, because an overpaid ticket has `TotalAmount - PaidAmount <= 0` and a normal payment would be rejected. It produces one negative `TicketPaymentDetail` with no `ParentPaymentDetailId`, which lowers `PaidAmount` and clears `RefundAmount`.

Two kinds of negative row therefore exist, distinguished by the parent link:

| Row | `ParentPaymentDetailId` | Meaning |
|---|---|---|
| Change | set (`CreateCashPayment.cs:170`) | cash back within one transaction |
| Refund | `null` | cash back for an overpaid bill |

Both count toward `ChangeAmount` — it is deliberately the merged total of cash handed back.

**Invariant the printed bill relies on.** On a closed ticket `PaidAmount == TotalAmount` exactly, because `CloseTicket` rejects both underpayment (`Ticket.NotFullyPaid`) and overpayment (`Ticket.RefundOutstanding`). Therefore:

```
(Σ positive payment rows) − TotalAmount == ChangeAmount
```

Asserted by `CreateCashPaymentChangeAmountTests.Refund_AddsToChangeAmount_AndNeverGoesNegative`. Note it holds only for a **settled** ticket — a provisional bill on an open ticket will not satisfy it. `GetPrintData` currently exposes `PaidAmount` (the net) and `ChangeAmount` but **not** the gross positive sum, so a template must add up the positive `PaymentLine[]` itself to print "khách đưa".

**Error codes** (`PaymentErrors.cs`):
- `Payment.TicketNotFound` — "Khong tim thay hoa don nay."
- `Payment.TicketNotOpen` — "Hoa don da dong hoac da huy -- khong the tao thanh toan."
- `Payment.AmountNotPositive` — "So tien thanh toan phai lon hon 0."
- `Payment.NothingToPay` — "Hoa don da duoc thanh toan du -- khong the tao them thanh toan."
- `Payment.AmountExceedsRemaining` — "So tien thanh toan vuot qua so tien con lai can thanh toan cua hoa don."
- `Payment.PaymentMethodMissing` — "Phuong thuc thanh toan chua duoc cau hinh trong he thong."
- `Payment.PendingPaymentExists` — "Hoa don dang co mot giao dich cho thanh toan. Vui long hoan tat hoac huy giao dich do truoc."
- `Payment.CashDrawerSessionsNotOpen` — "Quay mo ca tien mat dang dong. Hay thanh toan khi quay duoc mo."
- `Payment.ConcurrencyConflict` — "Hoa don vua duoc cap nhat boi thao tac khac -- vui long tai lai va thu lai."

### 3.2 Delete Cash Payment (Soft Delete)

**Endpoint**: `DELETE api/payments/{paymentId:long}` (`DeleteCashPaymentEndpoint.cs:13`)
**Permission**: `payment:delete_record` (`Permissions.PaymentDeleteRecord`)

**Handler**: `DeleteCashPayment.cs` (lines 34-116)

**Validations**:
1. Payment must exist (`PaymentErrors.PaymentNotFound`)
2. Must be `SUCCESS` status (`PaymentErrors.PaymentNotSuccess`) — cannot delete PENDING or already cancelled
3. Positive Amount only (cannot delete a negative change line directly) (`PaymentErrors.PaymentNotDeletableNegative`)
4. Cash method only (`PaymentErrors.PaymentNotCash`) — QR payments cannot be deleted (they're tracked via webhook)
5. Ticket must still be OPEN (`PaymentErrors.TicketNotOpen`)

**Logic** (`DeleteCashPayment.cs:54-84`):
1. Loads the payment **group**: the target payment + all children linked via `ParentPaymentDetailId` (i.e., the change line)
2. Sets each row's `Status = DELETED` (soft delete — data preserved for audit)
3. Calls `RefreshPaymentTotalsService.RefreshAsync` to recalculate PaidAmount

**Design decision**: change lines are not deleted independently — deleting the parent automatically cascades to the child. The error `Payment.PaymentNotDeletableNegative` enforces this: "Khong the xoa truc tiep dong tien am (tien thoi/hoan). Hay xoa dong thanh toan goc -- dong tien thoi se tu bi xoa theo."

---

## 4. QR Payment Flow

### 4.1 Create QR Payment

**Endpoint**: `POST api/tickets/{ticketId:long}/payments/qr` (`CreateQrPaymentEndpoint.cs:13`)
**Permission**: `payment:qr` (`Permissions.PaymentQr`)
**Response**: 201 Created with `CreateQrPayment.Response` containing `QrImageUrl`, `ReferenceCode`, account info

**Handler**: `CreateQrPayment.cs` (lines 59-212)

**Validations** (`CreateQrPayment.cs:70-135`):
1. Gateway must be configured (`PaymentErrors.QrGatewayUnavailable`) — checks `IQrPaymentGateway.IsConfigured`
2. Ticket must exist and be OPEN
3. Cash drawer must be OPEN at the ticket's counter
4. `remainingAmount > 0` (`PaymentErrors.NothingToPay`)
5. Existing PENDING payment: if expired (`ExpiresAt < now`), auto-cancel it; otherwise return `PaymentErrors.PendingPaymentExists`
6. Amount must not exceed remaining (`PaymentErrors.AmountExceedsRemaining`)
7. PaymentMethod with Code="QR" must exist and be active

**POS Terminal binding** (`CreateQrPayment.cs:135-144`):
If the request includes `X-Terminal-Token` header (from FE), the terminal is validated and `PosTerminalId` is set on the payment. Missing token is allowed (sync cash drawer). Invalid token returns `PosTerminalErrors.InvalidToken`.

**QR Code generation** (`CreateQrPayment.cs:148-182`):
1. `PaymentQrTtlSeconds` from config (default 300s = 5 minutes); `ExpiresAt = now + TTL`
2. Create `TicketPaymentDetail` with `Status = PENDING`
3. Save (need payment.Id)
4. Call `RefreshPaymentTotalsService.RefreshAsync` (updates PaidAmount but PENDING amounts are excluded — only SUCCESS rows count)
5. Build reference code: `"RPOM{paymentId}"` via `IQrPaymentGateway.BuildReferenceCode`
6. Build QR image URL via SePay image renderer: `https://qr.sepay.vn/img?bank=...&acc=...&amount=...&des=RPOM{id}&template=compact` (`SePayQrPaymentGateway.cs:56-73`)
7. Audit log: `PAYMENT_QR_INIT`

### 4.2 SePay Webhook

**Endpoint**: `POST api/webhooks/sepay` (`SePayWebhookEndpoint.cs:22`) — **anonymous** at framework level; authenticated inside handler via HMAC-SHA256.
**No permission**: the `AllowAnonymous()` is overridden by signature verification.

**Handler**: `HandleSePayWebhook.cs` (lines 38-189)

**Signature verification** (`HandleSePayWebhook.cs:47`):
- SePay signs `"{timestamp}.{raw_body}"` with HMAC-SHA256 using the configured `WebhookSecret`
- Header `X-SePay-Signature: sha256={hex}`, `X-SePay-Timestamp: {unix_seconds}`
- Anti-replay: timestamp must be within +/-5 minutes of server time (`SePayQrPaymentGateway.cs:84-88`)
- Timing-safe comparison via `CryptographicOperations.FixedTimeEquals` (`SePayQrPaymentGateway.cs:101-105`)

**Flow** (`HandleSePayWebhook.cs:49-168`):
1. **Idempotency check**: if `PaymentTransaction` with same `GatewayTransactionId` already exists → return as no-op (replay)
2. Create `PaymentTransaction` row with `Status = UNMATCHED`
3. Only "in" transfers settle payments — outbound transfers get `IGNORED` status
4. Parse `paymentId` from the bank memo using regex (`RPOM{id}`) via `IQrPaymentGateway.TryParsePaymentDetailId`
5. If no match → keep `UNMATCHED` (manual reconciliation later)
6. Look up the referenced `TicketPaymentDetail`
7. If payment doesn't exist or is not `PENDING` → `UNMATCHED` or `DUPLICATE`
8. **Amount must match exactly** (`HandleSePayWebhook.cs:122`): `request.TransferAmount != payment.Amount` → `MISMATCH`
9. **Settle**: payment → `SUCCESS`, set `TransactionRef`, `ProcessedAt`
10. `PaymentTransaction` → `MATCHED`
11. `ticket.PaidAmount += payment.Amount` (incremental)
12. Audit log: `PAYMENT_QR_SUCCESS`
13. Bump `FLOOR_PLAN` + `PRICING` versions

**PaymentTransaction status transitions**:
```
Webhook received → PaymentTransaction created (UNMATCHED)
    ├─ TransferType != "in" → IGNORED
    ├─ No matching PENDING payment → UNMATCHED (manual reconciliation)
    ├─ Payment found, already terminal → DUPLICATE
    ├─ Amount mismatch → MISMATCH
    └─ All checks pass → MATCHED (payment also settles to SUCCESS)
```

### 4.3 Payment Status Polling

**Endpoint**: `GET api/payments/{paymentId:long}/status` (`GetPaymentStatusEndpoint.cs:12`)
**Permission**: `ticket:view_detail` (`Permissions.TicketViewDetail`)

**Handler**: `GetPaymentStatus.cs` — read-only query returns the payment's current status, amounts, and ticket totals. Used by the FE polling loop to detect when a QR payment transitions from PENDING to SUCCESS.

### 4.4 Cancel Pending Payment

**Endpoint**: `POST api/payments/{paymentId:long}/cancel` (`CancelPendingPaymentEndpoint.cs:13`)
**Permission**: `payment:cancel_pending` (`Permissions.PaymentCancelPending`)

**Handler**: `CancelPendingPayment.cs` (lines 28-82)

**Validations**:
- Payment must exist (`PaymentErrors.PaymentNotFound`)
- Must be PENDING status (`PaymentErrors.PaymentNotPending` — "Giao dich thanh toan khong o trang thai cho -- khong the thao tac.")

**Logic**: Sets `Status = CANCELLED`, `ProcessedAt = now`. No payment total refresh needed since PENDING amounts don't count toward PaidAmount.

---

## 5. Get Ticket Payments (Read API)

**Endpoint**: `GET api/tickets/{ticketId:long}/payments` (`GetTicketPaymentsEndpoint.cs:12`)
**Permission**: `ticket:view_detail` (`Permissions.TicketViewDetail`)

**Handler**: `GetTicketPayments.cs` (lines 51-123)

Returns:
- Ticket totals: `TotalAmount`, `PaidAmount`, `RemainingAmount`, `RefundAmount`, `IsFullyPaid`

**`RemainingAmount` is clamped at 0 everywhere.** An overpaid ticket owes nothing more; the excess belongs to `RefundAmount`. The payment endpoints (`CreateCashPayment`, `CreateQrPayment`, `GetTicketPayments`, `DeleteCashPayment`) always clamped, but three read endpoints did not and returned a negative figure that the cashier screen rendered in red as if money were still due. Now clamped in `GetTicketDetails.cs:272`, `GetTicketsOnTable.cs:146`, `ListTickets.cs:147`.
- All `TicketPaymentDetail` rows (excluding `DELETED` soft-deleted ones)
- Each payment includes its matched `PaymentTransaction` rows (for QR payments — the bank transfer audit trail)

Used by both the FE payment screen (to display transaction history) and the CloseTicket validation.

### 5.1 Get Ticket Invoice Lines

**Endpoint**: `GET api/cashier/tickets/{ticketId:long}/invoice-lines`
**Permission**: `ticket:view_detail` (`Permissions.TicketViewDetail`)
**Handler**: `GetTicketInvoiceLines` — resolves the ticket's `TicketInvoice` snapshot, then returns its `TicketInvoiceLine` rows (`GetTicketInvoiceLines.cs:35-36`).

Reads the **frozen snapshot** written at CloseTicket (§2.5), not the live `TicketItemSum` buckets. That is the point: reprinting a closed bill must show what was billed at the time, even if the item has since been renamed or repriced. For an open ticket use `GetTicketDetails.itemDetails` instead.

---

## 5A. E-Invoice (MInvoice)

Vietnamese cash-register e-invoice issuance via the MInvoice provider. An `EInvoice` row (§2.6) is created at CloseTicket; a background worker then publishes it to MInvoice after a grace window. Config keys under `einvoice.*` (see `14-configuration-sync.md`).

### 5A.1 Status machine (`EInvoiceStatus.cs`)

```
PENDING ──────> PUBLISHING ──────> PUBLISHED   (trang_thai=4, has MCQT; locked)
  │                  │
  │                  └──────────────> FAILED    (trang_thai=5 / error; retryable → PUBLISHING)
  └──────────────────────────────────> CANCELLED (voided)
```
- **PENDING** — created at close, buyer info still editable.
- **PUBLISHING** — worker or manual publish sent to MInvoice.
- **PUBLISHED** — provider accepted; carries the tax-authority code (MCQT); locked.
- **FAILED** — provider/error; retried by the worker up to `einvoice.max_retry`.
- **CANCELLED** — voided.

### 5A.2 Publish worker

A background worker scans every `einvoice.poll_interval_seconds` (15s) and publishes PENDING invoices once `einvoice.publish_delay_minutes` (5) has elapsed since close — the grace window in which the cashier can still fix buyer details. Failed publishes retry up to `einvoice.max_retry` (5). Two switches, both default false: `einvoice.enabled` decides whether closing a bill creates the request, `einvoice.auto_publish_enabled` decides whether the worker publishes it. Neither gates manual issuing.

**Implementation**: Quartz `EInvoicePublishJob` (`ConfigureEInvoicePublishJob.cs:18` — simple schedule, 15s interval, repeat forever) sends `ProcessPendingEInvoices.Command`. The handler takes up to `BatchSize = 50` rows per tick, and also re-checks rows stuck in `PUBLISHING` for longer than `StuckThreshold = 2 minutes` — crash recovery, so an invoice whose publish died mid-flight is not left hanging in a non-terminal state forever.

### 5A.3 Endpoints (all under `api/cashier/einvoice*`)

| Method | Route | Permission | Handler |
|---|---|---|---|
| `GET` | `api/cashier/einvoices` | `einvoice:view` | `ListEInvoices` |
| `GET` | `api/cashier/einvoice/{ticketId}` | `einvoice:view` | `GetEInvoiceStatus` |
| `GET` | `api/cashier/einvoice/{ticketId}/detail` | `einvoice:view` | `GetEInvoiceDetail` |
| `GET` | `api/cashier/einvoice/{ticketId}/pdf` | `einvoice:view` | `GetEInvoicePdf` |
| `GET` | `api/cashier/einvoice/lookup` | `einvoice:update_buyer` | `LookupBuyerByTaxCode` (tax-code → buyer name/address) |
| `PUT` | `api/cashier/einvoice/{ticketId}/buyer` | `einvoice:update_buyer` | `UpdateEInvoiceBuyer` (only while PENDING) |
| `POST` | `api/cashier/einvoice/{ticketId}/publish` | `einvoice:publish` | `PublishEInvoiceNow` (skip the grace window) |
| `POST` | `api/cashier/einvoice/{ticketId}/cancel` | `einvoice:cancel` | `CancelEInvoice` |

**UpdateTicketBuyer** — buyer info on the Ticket entity (pre-close, copied to EInvoice at close):

| Method | Route | Permission | Handler |
|---|---|---|---|
| `PUT` | `api/cashier/tickets/{ticketId}/buyer` | `einvoice:update_buyer` | `UpdateTicketBuyer` |

Endpoint: `PUT api/cashier/tickets/{ticketId:long}/buyer` (`UpdateTicketBuyerEndpoint.cs`)
Handler: `Rpom.Application/Cashier/UpdateTicketBuyer/UpdateTicketBuyer.cs`
Request: `{ customerName, taxCode?, address?, email?, phoneNumber?, cccd? }` -> `Response(long TicketId, string BuyerType)`

Updates buyer fields on the Ticket entity. If `taxCode` is provided, `BuyerType` is set to `"COMPANY"`; otherwise `"INDIVIDUAL"`. Only allowed while ticket is OPEN. These fields are copied to the `EInvoice` snapshot at `CloseTicket` time. Distinct from `UpdateEInvoiceBuyer` which operates on the `EInvoice` row directly (for post-close corrections).

Errors: `EInvoiceErrors.cs` (§13 lists `TicketInvoiceErrors`; `EInvoice`-specific errors live in `EInvoiceErrors.cs`).

---

## 6. Discount Policy Flow

### 6.1 Discount Architecture

```
DiscountEngine (pure, no DB calls)
  ├── DiscountEvaluator.Evaluate() — finds the best-matching condition
  │     (gates: DaysOfWeek, AreaId, threshold/qty gates)
  ├── DiscountResolver.Resolve() — wraps evaluator, derives % from FIXED
  │     Returns %-based results for TicketRecomputeService
  └── PricingCalculator.ComputeLine() / ComputeHeader() — computes money
        using the resolved percents
```

**Key design**: discount is **1-c?p (single-level)**, not stackable. Per line, the larger of `|LineDiscount|` vs `|TicketDiscount|` (in raw VND) wins; the loser becomes zero (`PricingCalculator.cs:55-63`). This means a ticket can't have both a ticket-level discount AND a line-level discount on the same line simultaneously.

### 6.2 Discount Types

| DiscountType | When triggered | Distributes to |
|---|---|---|
| `TICKET_THRESHOLD` | Ticket subtotal >= threshold amount | Ticket-wide (all line items proportionally) |
| `QUANTITY_ITEM` | Customer buys >= N of a specific Item | Only the matched item's lines |

**ApplyType**:
| ApplyType | Behavior |
|---|---|
| `PERCENT` | DiscountValue = 0-100 percentage (applied as-is) |
| `FIXED` | DiscountValue = VND amount (converted to % by DiscountResolver against current subtotal) |

**FIXED to percent derivation** (`DiscountResolver.cs:42-57`):
- `TICKET_THRESHOLD` FIXED: `percent = discountValue / ticketSubtotal * 100%`
- `QUANTITY_ITEM` FIXED: `percent = discountValue / itemSubtotal * 100%`
- Cap at 100%

### 6.3 Auto-Apply on SendOrder

When `SendOrder` completes successfully, the handler calls `TryAutoApplyDiscountAsync` (`SendOrder.cs:296-367`):
1. Query all `IsAutoApply && IsActive` policies
2. Evaluate each against the current ticket (subtotal, area, items) via `DiscountEvaluator.Evaluate`
3. Pick the best match (highest `DiscountValue`)
4. Attach to ticket: `ticket.DiscountPolicyId = bestPolicy.Id`
5. **Do NOT recompute here** — `SendOrder` already calls `TicketRecomputeService.RecomputeAsync` after the auto-apply

### 6.4 Manual Apply

**Endpoint**: `POST api/cashier/tickets/{ticketId:long}/discount-policy` (`ApplyDiscountPolicyEndpoint.cs`)
**Permission**: `order:send_kitchen` (`Permissions.OrderSendKitchen`)

**Handler**: `ApplyDiscountPolicy.cs` (lines 29-137)

**Validations**:
1. Ticket exists and OPEN
2. Table lock held (multi-user safety)
3. No policy already applied (`DiscountErrors.AlreadyApplied` — "Mot chinh sach giam gia khac dang duoc ap dung. Bo no truoc.")
4. Policy exists and is active (`DiscountErrors.PolicyNotFound`)
5. DaysOfWeek gate check (`DiscountErrors.DaysOfWeekMismatch`)
6. `DiscountEvaluator` condition evaluation — returns `DiscountErrors.NotApplicable` if no condition matches

**Logic**:
1. Evaluate all conditions via `DiscountEvaluator`, pick best match
2. Attach `DiscountPolicyId` to ticket
3. Delegate all distribution math to `TicketRecomputeService.RecomputeAsync` (re-derives percents, computes line/header totals)
4. Audit: `APPLY_DISCOUNT`

### 6.5 Remove Discount

**Endpoint**: `DELETE api/cashier/tickets/{ticketId:long}/discount` (`RemoveDiscountEndpoint.cs`)
**Permission**: `order:send_kitchen` (`Permissions.OrderSendKitchen`)

**Handler**: `RemoveDiscount.cs` (lines 26-104)

Idempotent — OK if no discount is applied (returns current total). Clears `DiscountPercent`, `DiscountPolicyId`, and all line-level discount fields on `OrderItem`s, then calls `TicketRecomputeService.RecomputeAsync`.

### 6.6 Re-derive During Recompute

Every time `TicketRecomputeService.RecomputeAsync` runs (`TicketRecomputeService.cs:17-130`):
1. Look up the attached `DiscountPolicy` (if `IsActive` and conditions still match)
2. If policy was deleted/deactivated → detach it (`DiscountPolicyId = null`)
3. Re-evaluate conditions via `DiscountResolver.Resolve` — if no longer qualifies → detach
4. If still qualifies → compute `ticketDiscountPercent` and `lineDiscountPercentByItem`
5. Apply percents to each `OrderItem` via `PricingCalculator.ComputeLine`
6. Rebuild `TicketItemSum` buckets (delete + insert)
7. Compute header via `PricingCalculator.ComputeHeader`

**Key property**: automatically detaching when conditions no longer apply (e.g. bill subtotal drops below threshold after cancelling an item).

---

## 7. Close Ticket Flow

**Endpoint**: `POST api/cashier/tickets/{ticketId:long}/close` (`CloseTicketEndpoint.cs`)
**Permission**: `ticket:close` (`Permissions.TicketClose`)

**Handler**: `CloseTicket.cs` (lines 37-216)

**Validations** (`CloseTicket.cs:46-66`):
1. Ticket exists and is OPEN (`TicketErrors.NotFound`, `TicketErrors.NotOpen`)
2. Table lock held
3. Cash drawer is OPEN at the ticket's counter (`TicketErrors.NoOpenCashDrawer`)
4. No PENDING payments (`PaymentErrors.PendingPaymentExists`)
5. Not underpaid: `TotalAmount - PaidAmount > 0` → `TicketErrors.NotFullyPaid`
6. **Not overpaid**: `PaidAmount - TotalAmount > 0` → `TicketErrors.RefundOutstanding` — "Khách đã trả thừa so với tổng tiền hoá đơn — hãy hoàn lại phần chênh lệch cho khách trước khi đóng."
7. No PROCESSING orders (items cooking in kitchen) (`TicketErrors.HasProcessingOrder`)

Guards 5 and 6 together mean a ticket can close **only** when `PaidAmount == TotalAmount` exactly. Guard 6 closes a real hole: previously only underpayment was blocked, so applying a discount to an already-settled bill let the ticket close while the restaurant still owed the customer money, with nothing recording the debt (`RefundAmount` is only meaningful on an OPEN ticket). Covered by `CloseTicketEInvoiceTests.CloseTicket_WhenCustomerOverpaid_IsRejected`.

**Auto-cancel of remaining orders** (`CloseTicket.cs:80-105`):
- Any DRAFT or SENT (not yet PROCESSING) orders are auto-cancelled
- Their PENDING items go to CANCELLED
- Orders go to DELETED status

**Invoice snapshot creation** (`CloseTicket.cs:126-182`):
1. Load all `TicketItemSum` buckets (pre-aggregated by item+price+discount+vat)
2. Create `TicketInvoice` with all header money fields from `Ticket`
3. Create `TicketInvoiceLine` for each bucket (snapshot of item info, prices, quantities, discounts)
4. Both are ADD-only — never updated after creation
5. `TicketInvoiceErrors.AlreadyExists` prevents a ticket from being closed twice

**Table status** (`CloseTicket.cs:112-121`):
After closing, if the table has no other OPEN tickets, its status goes to `AVAILABLE`. Otherwise stays as-is.

**Auto-print** (`CloseTicket.cs:200-208`):
If `ConfigCodes.PrintAutoCloseAfterPayment` is "true", an auto-print job for the final bill is enqueued immediately.

**Audit**: `CLOSE` action on Ticket entity.

---

## 8. Refund Line (AddRefundLine)

**Endpoint**: `POST api/cashier/tickets/{ticketId:long}/order-items/{orderItemId:long}/refund-line` (`AddRefundLineEndpoint.cs`)
**Permission**: `order_item:refund_line` (`Permissions.OrderItemRefundLine`)

**Handler**: `AddRefundLine.cs` (lines 41-172)

**Purpose**: Handle damaged/returned dishes. Creates a negative-quantity DRAFT cart line that the cashier then sends through the normal SendOrder path.

**Validations**:
1. Ticket exists and OPEN
2. Original OrderItem must belong to this ticket (`OrderItemErrors.WrongTicket`)
3. Original must be non-zero qty and not itself a refund (`OrderItemErrors.CannotRefundRefund`)
4. Original status must be PROCESSING, READY, or DONE (not PENDING — PENDING items use Cancel instead) (`OrderItemErrors.NotRefundable`)
5. CancellationReason must exist and be active
6. Refund quantity cannot exceed remaining quantity (original - previously refunded) (`OrderItemErrors.RefundQuantityExceeded`)

**Logic**:
1. Calculate `remaining = original.Quantity - committedRefunded - draftRefunded` (accounting for both already-sent refund OrderItems and still-draft CartItems)
2. Find or create a DRAFT Order
3. Create `CartItem` with `Quantity = -request.Quantity`, linked via `OriginalOrderItemId`
4. Mirror set-menu components from original `OrderItemDetail` onto `CartItemDetail` (for per-component station tracking)
5. Recompute cart via `CartRecomputeService`
6. Cashier subsequently sends via SendOrder → kitchen sees a negative-qty order item → marks as processing throughput

---

## 9. Pricing & Money Math

### 9.1 Line Computation

`PricingCalculator.ComputeLine()` (`PricingCalculator.cs:43-90`) computes per-line money fields:

```
Step 1: LineSubtotal = Round(Qty × (UnitPrice + ChoicePricePerUnit), "I_ROUNDLINESUBTOTAL")
Step 2: LineDiscountRaw = LineSubtotal × LineDiscountPercent / 100
Step 3: TicketDiscountRaw = LineSubtotal × TicketDiscountPercent / 100
        Winner takes all (1-cap): if |Line| >= |Ticket|, line wins, ticket=0; else reverse
Step 4: ServiceCharge = Round(LineSubtotal × SC%, "I_ROUNDLINESC")
Step 5: VatItem = Round((LineSubtotal - TotalDiscount) × VAT%, "I_ROUNDLINEVATITEM")
Step 6: VatSc = Round(ServiceCharge × SCVat%, "I_ROUNDLINEVATSC")
Step 7: Vat = VatItem + VatSc
Step 8: LineTotal = Round(LineSubtotal - TotalDiscount + ServiceCharge + Vat, "I_ROUNDLINETOTAL")
```

### 9.2 Header Computation

`PricingCalculator.ComputeHeader()` (`PricingCalculator.cs:92-110`) rolls up lines:

```
Subtotal = Round(Σ LineSubtotal, "I_ROUNDTICKETSUBTOTAL")
LineDiscountTotal = Round(Σ LineDiscount, "I_ROUNDTICKETDISCOUNT")
TicketDiscountTotal = Round(Σ TicketDiscount, "I_ROUNDTICKETDISCOUNT")
DiscountAmount = LineDiscountTotal + TicketDiscountTotal
ServiceCharge = Round(Σ ServiceCharge, "I_ROUNDTICKETSC")
Vat = Round(Σ Vat, "I_ROUNDTICKETVAT")
Total = Round(Σ LineTotal, "I_ROUNDTICKETTOTAL")
RoundingAdjustment = Total - (Subtotal - DiscountAmount + ServiceCharge + Vat)  // Round("I_ROUNDTICKETADJUST")
```

### 9.3 Refresh Payment Totals

`RefreshPaymentTotalsService.RefreshAsync` (`RefreshPaymentTotalsService.cs:12-35`) — the single writer of all three derived money fields:
- Sets `Ticket.PaidAmount` = Σ `Amount` WHERE `Status = SUCCESS`
- Sets `Ticket.RefundAmount` = `Max(0, PaidAmount - TotalAmount)`
- Sets `Ticket.ChangeAmount` = \|Σ `Amount`\| WHERE `Status = SUCCESS AND Amount < 0`
- Called after every payment mutation: `CreateCashPayment`, `CreateQrPayment`, `DeleteCashPayment`

Two flows bypass it and must be kept in mind:
- `HandleSePayWebhook.cs:141` updates `PaidAmount` incrementally (`PaidAmount += payment.Amount`) instead of calling this service, so `RefundAmount` and `ChangeAmount` are not refreshed there. Harmless today because a webhook settles an exact-amount QR row and creates no negative row.
- `CancelPendingPayment` only flips a PENDING row to CANCELLED; PENDING rows never counted toward `PaidAmount`, so no refresh is needed.

**`RefundAmount` is also refreshed when the total moves, not just when payments move.** `TicketRecomputeService` recomputes it at the end of every recompute (`TicketRecomputeService.cs:136`) using `Max(0, PaidAmount - TotalAmount)` — the same formula, reading the already-loaded `PaidAmount` rather than re-summing. Without this, discounting an already-settled ticket dropped `TotalAmount` below `PaidAmount` while `RefundAmount` stayed pinned at 0, so the cashier got no signal that money was owed back. Every path that moves `TotalAmount` funnels through this one service — discount applied or removed, item cancelled, item added that triggers a larger discount, table transfer changing the service charge — so no per-case handling is needed. Covered by `TicketRecomputeIntegrationTests` and `PricingIntegrationTests.TotalDropsBelowPaidAmount_SurfacesRefundDue_WithoutMovingMoney`.

---

## 10. Rounding System

Rounding uses `RoundingConfig` table seeded with 14 keys. Every rounding call goes through `Money.Round(value, rc, "KEY")` — never hardcoded `Math.Round(value, N)`.

| Key | What it rounds | Default precision |
|---|---|---|
| `I_ROUNDLINESUBTOTAL` | Per-line subtotal (qty × price) | 0 (integer) |
| `I_ROUNDLINEDISCOUNT` | Per-line discount amount | 0 |
| `I_ROUNDLINESC` | Per-line service charge | 0 |
| `I_ROUNDLINEVATITEM` | Per-line VAT on items | 0 |
| `I_ROUNDLINEVATSC` | Per-line VAT on service charge | 0 |
| `I_ROUNDLINETOTAL` | Per-line total | 0 |
| `I_ROUNDTICKETSUBTOTAL` | Header subtotal | 0 |
| `I_ROUNDTICKETDISCOUNT` | Header discount total | 0 |
| `I_ROUNDTICKETSC` | Header SC total | 0 |
| `I_ROUNDTICKETVAT` | Header VAT total | 0 |
| `I_ROUNDTICKETTOTAL` | Header total | 0 |
| `I_ROUNDTICKETADJUST` | Rounding adjustment | 0 |

All use `MidpointRounding.AwayFromZero`. Rounding mode is NOT configurable in v1.

`Ticket.RoundingAdjustment` is the difference: `TotalAmount - (Subtotal - Discount + SC + VAT)`. This is printed on the bill as "Lam tron ±X".

---

## 11. UI Flow (Frontend)

### 11.1 CashPaymentScreen

The main payment UI component (`CashPaymentScreen.tsx`, ~632 lines) orchestrates:

1. **Method picker** — CASH vs QR tabs (`PaymentMethodPicker.tsx`)
2. **Discount voucher section** — lists manual-apply policies (`!isAutoApply`), allows select/remove (`PaymentVoucherSection.tsx`)
3. **Cash entry** — "Thanh toan" and "Khach dua" fields (`PaymentCashFields` in `PaymentEntryColumn.tsx`)
4. **Keypad** — numeric entry, quick amounts (10K/20K/50K/100K/200K/500K), "Con thu" fill-remaining button (`PaymentKeypad.tsx`)
5. **Summary sidebar** — bill breakdown (tien hang, giam gia, phi phuc vu, VAT, tong tien, **con phai thu, can hoan khach**, thanh toan, khach dua, tien thoi) (`PaymentSummarySidebar.tsx`)
6. **Action bar** — History, Print check, Print provisional, Finish, Print & finish (`PaymentActionBar.tsx`)

**"Còn phải thu" and "Cần hoàn khách" always render side by side**, showing an amount or 0 — never conditionally hidden, so the cashier can see at a glance which direction the ticket is out of balance. They are mutually exclusive because the backend clamps both at 0.

### 11.2 Refund mode

When the response carries `refundAmount > 0` the screen switches to refund entry (`CashPaymentScreen.tsx:192-206`), matching the backend contract `Amount = 0` + `ReceivedAmount < 0`:

| Field | Behaviour |
|---|---|
| Thanh toán | locked at **0**, read-only, not focusable |
| Khách đưa | relabelled **"Hoàn cho khách"**, the only editable field, value always **negative** |
| Tiền thối | locked at **0** |

The numeric keypad types digits only, so the input keeps the **magnitude** and the sign is applied when deriving the value (`-Math.abs(...)`). That makes a wrong sign impossible without adding a `±` key. The "Còn thu" quick button fills `refundDue` instead of `remaining`.

Two gotchas this mode had to work around:
- The accept button and keypad were disabled on `remaining <= 0`, which is *always* true in refund mode now that the backend clamps `remainingAmount`. They now key off `isRefundMode ? refundDue <= 0 : remaining <= 0`.
- Validation branches: refund requires `receivedAmount < 0` and caps at `refundDue`. The backend deliberately does **not** cap against `RefundAmount` (`CreateCashPayment.cs:122-126` — QR overpayments need manual reconciliation), so this cap is a UI safety net only.

Files: `CashPaymentScreen.tsx`, `PaymentSummarySidebar.tsx`, `PaymentEntryColumn.tsx`. `Phieu.refundAmount` was promoted to a top-level field (`TableBillPanel.tsx:84`, mapped in `mapTicketDetail.ts:272`) because it previously lived only inside `paymentSummary`, out of reach of the payment screen.

**Cash payment flow** in the UI (`CashPaymentScreen.tsx:354-452`):
1. Cashier enters "Thanh toan" amount and "Khach dua" amount via keypad
2. System computes `changeAmount`
3. Cashier taps "Chap nhan" (Accept)
4. POST `/api/tickets/{id}/payments/cash` with `{ amount, receivedAmount }`
5. Shows success/error message; if `isFullyPaid`, cashier can proceed to Finish (CloseTicket)

The FE used to re-acquire the table lock before step 4. That was removed on 2026-08-08:
`CreateCashPayment` runs `guard.EnsureHeldAsync`, which stamps `LastHeartbeatAt` itself,
so the extra call only bought a round trip — ~140ms on production, where the tunnel
dominates request time. A lapsed lock now surfaces as the write being rejected.

**Discount flow** in the UI (`CashPaymentScreen.tsx:218-292`):
1. Loads all active policies filtered by `!isAutoApply`
2. Cashier selects a policy → POST `ApplyDiscountPolicy`
3. Cashier deselects (clicks already-selected) → DELETE `RemoveDiscount`
4. `onRefresh` callback updates ticket totals after each operation

### 11.2 Payment Workspace Layout

The layout is a two-column design (`PaymentWorkspaceLayout.tsx`):
- **Main panel** (left, `flex-[2.35]`) — contains `PaymentSummarySidebar` with bill details + discount section + accept button
- **Sidebar** (right, 340px) — contains `PaymentMainPanel` with method picker + keypad
- **Action bar** (bottom) — print and finish buttons
- Supports `FoodCheckPrintModal` (in kiem mon) and `ProvisionalBillPrintModal` (in tam tinh)

### 11.3 Payment Method Tabs

Two variants exist:
- `PaymentMethodPicker` — modern pill-toggle style (for PaymentWorkspace)
- `PaymentMethodTabs` — dark toggle style (alternative design)

Both support two methods: `CASH` ("Tien mat") and `QR` ("Quet ma QR"). Both respect `canSelectCash` / `canSelectQr` based on the user's permissions.

### 11.4 Discount Picker on QR Screen (2026-08-08)

The discount picker (`PaymentVoucherSection`) is now available on the QR payment screen, not just the cash screen. Previously, the cashier could only apply a discount policy from the cash method tab; now the same picker renders inside the QR-specific sidebar during the **amount entry phase** only.

**Behaviour** (`QrPaymentScreen.tsx:183-268`):
1. On mount, the screen loads all active discount policies via `discountPolicyService.listDiscountPolicies` (`QrPaymentScreen.tsx:186-207`).
2. The cashier selects a policy → two-step Remove→Apply logic: if a different policy is already applied, it is removed first, then the new one is applied (`QrPaymentScreen.tsx:210-268`).
3. The picker renders inside `PaymentQrSummarySidebar` only in the `'amount'` phase (`QrPaymentScreen.tsx:762-781`). Once a QR code is created (waiting/polling phase), the picker is **hidden** to prevent the customer from scanning a stale QR total.

**Key design rule**: the voucher slot is locked once a QR is pending — changing the discount at that point would leave the customer scanning a stale amount. Comment at `QrPaymentScreen.tsx:778` documents this explicitly.

**Files**: `QrPaymentScreen.tsx`, `PaymentVoucherSection.tsx`, `PaymentQrSummarySidebar.tsx` (in `PaymentSummarySidebar.tsx:280-343`), `discountPolicyService.ts`, `cashierTicketService.ts:574-597`.

### 11.5 Ticket Audit Log Modal in Payment Screens (2026-08-08)

An audit log modal (`TicketAuditLogModal`) is now wired into both cash and QR payment screens, allowing the cashier to view the full history of actions on a ticket without leaving the payment flow.

**Component** (`TicketAuditLogModal.tsx`): A fixed overlay with a timeline UI that calls `getTicketAuditLog(ticketId)` on open. Maps 25+ action codes (OPEN, SEND_KITCHEN, CART_ADD, PAYMENT_CASH, PAYMENT_QR, etc.) to Vietnamese labels with colour-coded badges.

**Integration in payment screens**:
- Both `CashPaymentScreen.tsx:71,618-622` and `QrPaymentScreen.tsx:145,746-750` manage `showAuditLog` state and render the modal.
- The `onHistory` callback is passed through `PaymentWorkspaceLayout` → `PaymentActionBar` (`PaymentActionBar.tsx:42,97`).
- The "Lịch sử thao tác" button (label at `PaymentActionBar.tsx:16`, icon `forum`, orange badge) is permission-gated via `PERMISSIONS.TICKET_AUDIT_LOG` (`ticket:audit_log`, `PaymentActionBar.tsx:59,72`).

**Non-modal path**: the same audit data is also accessible as an "audit" tab in `TicketDetailPanel.tsx` on the TicketListPage, using a table layout with columns Thời gian / Thao tác / Người thực hiện / Tóm tắt.

**API**: `GET /api/cashier/tickets/{ticketId}/audit-log` → returns `TicketAuditLogEntry[]` (`cashierTicketService.ts:561-571`).

### 11.6 Block "In hóa đơn" Until Bill Is Settled (2026-08-10)

The print-invoice button in the action bar is now **disabled** until the ticket is fully paid. Previously, the cashier could print the final invoice even with an outstanding balance.

**Guard** (`CashPaymentScreen.tsx:74-77`, `QrPaymentScreen.tsx:148-151`):
```
billSettled = (isFullyPaid ?? remaining <= 0) && remainingAmount <= 0 && !hasPendingPayment
```
This mirrors the canonical check in `SharedTableLayout.tsx:108-113` (the `finishTicket` guard) to keep the "Kết thúc" and "In hóa đơn" buttons consistent.

**UI behaviour** (`PaymentActionBar.tsx:69-70,81-83`):
- When `billSettled = false`: button is disabled, tooltip shows "Phiếu chưa thanh toán đủ — không in được hoá đơn".
- When `billSettled = true`: button is enabled and clickable.

**Props chain**: `CashPaymentScreen`/`QrPaymentScreen` → `PaymentWorkspaceLayout` (`autoPrintOnClose`, `billSettled` props, `PaymentWorkspaceLayout.tsx:13-15,30-31,61-62`) → `PaymentActionBar`.

### 11.7 Rename "In kết thúc" to "In hóa đơn" + Auto-Print Hiding (2026-08-10)

The action bar button previously labelled **"In kết thúc"** (Print & finish) has been renamed to **"In hóa đơn"** (Print invoice) at `PaymentActionBar.tsx:21`.

**Auto-print hiding**: when the POS setting `autoPrintOnClose` is `true` (fetched from `GET /api/cashier/pos-settings`, `CashPaymentScreen.tsx:122-131`, `QrPaymentScreen.tsx:179-180`), closing a ticket already enqueues the final bill automatically. In that mode, the "In hóa đơn" button is **filtered out entirely** from the ACTIONS array (`PaymentActionBar.tsx:64`) so the cashier cannot print a duplicate.

**PosSettings contract** (`printService.ts:79-81`):
```ts
autoPrintOnClose: boolean
// When true, closing a ticket already enqueues the final bill —
// the POS then hides its standalone In hóa đơn button so the cashier cannot print a duplicate.
```

### 11.8 Cash Receipt / Payment Voucher Screen (2026-08-10)

A new standalone screen for managing cash receipts (Phiếu thu) and payment vouchers (Phiếu chi) has been added to the cashier module.

**Route**: `/phieu-thu-chi` (`routes.ts:31`, `CashierSubNav.tsx:10` — tab label "Phiếu thu/chi", icon `account_balance_wallet`).

**Page** (`CashDocumentPage.tsx`): List view with filters (direction, status, date range) and a totals bar showing receive/payment/net amounts (VOIDED documents excluded from totals). Includes a create modal (`CashDocumentModal.tsx`) that loads document types from `/api/lookups/document-types?direction=`, accepts amount (digits-only, VND), party name, and description.

**Service** (`cashDocumentService.ts`): 6 API functions — `listCashDocuments`, `getCashDocument`, `createReceive`, `createPayment`, `voidCashDocument`, `getDocumentTypes`. Types: `CashDocumentDirection` (RECEIVE/PAYMENT), `CashDocumentStatus` (ACTIVE/VOIDED), `CashDocument`, `DocumentTypeOption`, `CreateCashDocumentPayload`, `ListCashDocumentsParams`.

**Permissions** (`permissions.ts:50-53`):
| Permission | Code |
|---|---|
| View documents | `cash_document:view` |
| Create receipt (Phiếu thu) | `cash_document:create_receive` |
| Create voucher (Phiếu chi) | `cash_document:create_payment` |
| Void document | `cash_document:void` |

**Module access** (`moduleAccess.ts:36-37`): `CASHIER_CASH_DOCUMENTS` reuses the `cashier.cash_drawer` page code — documents are tied to the cash drawer session, same business group as clock-in/out.

**Shift review integration** (`ShiftReviewPanel.tsx:196-203`): The shift-end review table now shows "Phiếu thu" (+totalReceive, green) and "Phiếu chi" (−totalPayment, red) summary rows.

**Files**: `CashDocumentPage.tsx`, `CashDocumentModal.tsx`, `cashDocumentService.ts`, `routes.ts`, `CashierSubNav.tsx`, `moduleAccess.ts`, `ShiftReviewPanel.tsx`.

---

## 12. SePay QR Gateway Implementation

### 12.1 Configuration

`SePayOptions` (`SePayOptions.cs`) — bound from `appsettings.json` section `"SePay"`:

| Setting | Default | Description |
|---|---|---|
| `WebhookSecret` | (empty) | HMAC-SHA256 signing key |
| `AccountNumber` | (empty) | Restaurant's bank account number |
| `BankCode` | (empty) | Bank code (e.g. "VCB", "BIDV") |
| `AccountName` | (empty) | Account holder name |
| `ReferencePrefix` | "RPOM" | Prefix for payment reference codes |
| `QrImageBaseUrl` | "https://qr.sepay.vn/img" | SePay QR image renderer base URL |

### 12.2 Gateway Interface

`IQrPaymentGateway` (`IQrPaymentGateway.cs`):
- `IsConfigured` — returns true when account number and bank code are set
- `BuildReferenceCode(long paymentDetailId)` — returns `"RPOM{paymentDetailId}"` (`SePayQrPaymentGateway.cs:35-36`)
- `TryParsePaymentDetailId(string? code, string? content)` — regex matches `RPOM{id}` in either the SePay `code` field or the bank memo `content` field (`SePayQrPaymentGateway.cs:38-53`)
- `BuildQrCode(string referenceCode, decimal amount)` — builds a VietQR image URL (`SePayQrPaymentGateway.cs:55-73`)
- `VerifyWebhookSignature(string? rawBody, string? signatureHeader, string? timestampHeader)` — HMAC-SHA256 verification with anti-replay (`SePayQrPaymentGateway.cs:76-99`)

### 12.3 No Outbound HTTP

The QR gateway is **stateless** — no outbound HTTP call is needed to create a QR code. The image URL points to SePay's renderer (`https://qr.sepay.vn/img?bank=...&acc=...&amount=...&des=...`). The money confirmation arrives asynchronously via the webhook.

---

## 13. Error Codes Reference

### 13.1 PaymentErrors

| Code | HTTP | Vietnamese message |
|---|---|---|
| `Payment.TicketNotFound` | 404 | Khong tim thay hoa don nay. |
| `Payment.TicketNotOpen` | 409 | Hoa don da dong hoac da huy -- khong the tao thanh toan. |
| `Payment.AmountNotPositive` | 400 | So tien thanh toan phai lon hon 0. |
| `Payment.NothingToPay` | 409 | Hoa don da duoc thanh toan du -- khong the tao them thanh toan. |
| `Payment.AmountExceedsRemaining` | 409 | So tien thanh toan vuot qua so tien con lai can thanh toan cua hoa don. |
| `Payment.PaymentMethodMissing` | 500 | Phuong thuc thanh toan chua duoc cau hinh trong he thong. |
| `Payment.PaymentNotFound` | 404 | Khong tim thay giao dich thanh toan nay. |
| `Payment.PaymentNotPending` | 409 | Giao dich thanh toan khong o trang thai cho -- khong the thao tac. |
| `Payment.ConcurrencyConflict` | 409 | Hoa don vua duoc cap nhat boi thao tac khac -- vui long tai lai va thu lai. |
| `Payment.QrGatewayUnavailable` | 500 | Cong thanh toan QR (SePay) chua duoc cau hinh. |
| `Payment.WebhookUnauthorized` | 401 | Yeu cau webhook khong hop le -- sai API key. |
| `Payment.PendingPaymentExists` | 409 | Hoa don dang co mot giao dich cho thanh toan. Vui long hoan tat hoac huy giao dich do truoc. |
| `Payment.PaymentNotCash` | 400 | Chi co the xoa giao dich thanh toan bang tien mat. |
| `Payment.PaymentNotSuccess` | 409 | Chi co the xoa giao dich da thanh toan thanh cong (SUCCESS). |
| `Payment.PaymentNotDeletableNegative` | 400 | Khong the xoa truc tiep dong tien am (tien thoi/hoan). Hay xoa dong thanh toan goc -- dong tien thoi se tu bi xoa theo. |
| `Payment.CashDrawerSessionsNotOpen` | 409 | Quay mo ca tien mat dang dong. Hay thanh toan khi quay duoc mo. |

### 13.2 TicketErrors (payment-related)

| Code | HTTP | Vietnamese message |
|---|---|---|
| `Ticket.NotFound` | 404 | Phieu khong ton tai |
| `Ticket.NotOpen` | 409 | Phieu khong o trang thai mo (OPEN). |
| `Ticket.NotFullyPaid` | 409 | Hoa don chua thanh toan du -- khong the dong. |
| `Ticket.RefundOutstanding` | 409 | Khách đã trả thừa so với tổng tiền hoá đơn — hãy hoàn lại phần chênh lệch cho khách trước khi đóng. |
| `Ticket.HasPendingPayment` | 409 | Phieu con thanh toan dang cho. Hay xu ly thanh toan truoc khi huy phieu. |
| `Ticket.HasSuccessfulPayment` | 409 | Phieu da co thanh toan thanh cong nen khong the huy. |
| `Ticket.HasProcessingOrder` | 409 | Hoa don con item dot goi mon dang che bien (PROCESSING). Hay hoan tat (DONE) hoac huy cac mon/dot do truoc khi dong. |
| `Ticket.NoOpenCashDrawer` | 409 | Quay chua mo ca tien mat. Hay mo ca truoc khi mo ban. |

### 13.3 DiscountErrors

| Code | HTTP | Vietnamese message |
|---|---|---|
| `Discount.PolicyNotFound` | 404 | Discount policy not found or inactive. |
| `Discount.NotApplicable` | 409 | No policy condition matches the current ticket. |
| `Discount.DaysOfWeekMismatch` | 409 | Policy is not active on today's day of week. |
| `Discount.AlreadyApplied` | 409 | Another discount policy is already applied. Remove it first. |

### 13.4 TicketInvoiceErrors

| Code | HTTP | Message |
|---|---|---|
| `TicketInvoice.AlreadyExists` | 409 | Ticket already has an invoice snapshot -- each ticket can only be closed once. |

---

## 14. Design Decisions

### 14.1 Why separate PaymentTransaction (raw webhook) and TicketPaymentDetail (matched)?

These are two distinct concerns that happen to overlap in QR payments:

1. **PaymentTransaction** is the raw bank-transfer audit log — it records every SePay webhook event regardless of whether it matched a pending payment. Its lifecycle is driven by the external gateway, not by the cashier. It keeps the `RawPayload` for audit/reconciliation.

2. **TicketPaymentDetail** is the business-domain payment event on a ticket — created by the cashier (or by settlement). It has a `Status` (PENDING → SUCCESS/CANCELLED/DELETED) that reflects what the cashier sees.

**When they interact** (QR settlement only): the `PaymentTransaction` is created by the webhook; if it finds a matching PENDING `TicketPaymentDetail` via the reference code and the amounts match, it settles the payment detail to SUCCESS. The `MatchedPaymentDetailId` FK on `PaymentTransaction` is the bridge.

For **cash** payments, only `TicketPaymentDetail` is created (immediate SUCCESS). No `PaymentTransaction` exists.

This separation means:
- If a QR payment arrives after the ticket is already closed (e.g., customer scans during close), the `PaymentTransaction` is still recorded (`UNMATCHED`) for manual reconciliation.
- If SePay re-delivers a webhook, the `GatewayTransactionId` idempotency check prevents double-settlement.

### 14.2 Why is TicketInvoice an immutable snapshot?

Because closed tickets must remain **stable for reporting and legal purposes**:
1. **Reprint guarantee**: a bill printed 1 year later must show the exact same amounts as the day it was closed. If prices, discounts, or VAT rates change in the master data, the invoice must not change.
2. **Audit requirement**: immutable records satisfy Vietnamese tax authority requirements for hoa don.
3. **Simplicity**: no versioning, no "what did the bill look like at close time?" queries — just read the invoice.

Every money field on `TicketInvoice` is copied from `Ticket` at the exact moment of `CloseTicket`. Every line item is snapshotted from `TicketItemSum` (which is itself recomputed eagerly on every mutation). The snapshot includes `ItemCode`, `ItemName`, `UomCode`, `UomName`, `VatPercent` — even if the master data changes later, the invoice remains correct.

### 14.3 Why is discount 1-c?p (not stackable)?

1. **Simplicity**: no cascading discount interactions. The rule "the larger magnitude wins, the loser is zero" is deterministic and easy to explain to restaurant owners.
2. **Prevent abuse**: without stacking, a customer can't combine a TICKET_THRESHOLD 10% discount with a QUANTITY_ITEM 20% discount on the same line.
3. **Backwards compatibility with F2 system**: the percent-driven engine matches how F2 works, making migration easier.

### 14.4 Why are FIXED amounts converted to % on every recompute?

FIXED amounts are converted to a percentage against the current subtotal (`DiscountResolver.cs:42-57`). This means:
- **Elasticity**: if an item is refunded after a FIXED discount was applied, the discount auto-adjusts downward because the subtotal decreased and the % stays the same but now applies to a smaller base.
- **No frozen distribution**: there's no stored "we distributed 50k discount as 20k on line A + 30k on line B" — the distribution is re-derived each time. This avoids the "last line absorbs rounding" complexity from v1.

### 14.5 Why does cash create two TicketPaymentDetail rows (one positive, one negative)?

The `CreateCashPayment` handler creates:
- **Line 1**: `Amount = ReceivedAmount`, `Status = SUCCESS` (what the customer handed over)
- **Line 2**: `Amount = -changeAmount`, `Status = SUCCESS` (the change returned)

This keeps the accounting clear: `PaidAmount = Σ Amount` naturally reflects the net amount paid. If the customer gave 500k for a 380k bill, `PaidAmount = 500k - 120k = 380k`. When the parent is soft-deleted, the change line is also soft-deleted (by loading the group via `ParentPaymentDetailId`).

The alternative — storing only the net amount — would lose the "customer gave 500k" information needed for cash drawer reconciliation.

### 14.6 Why is PENDING payment a singleton per ticket?

The check `PaymentErrors.PendingPaymentExists` ensures only one PENDING QR payment exists at a time (`CreateQrPayment.cs:111-123`). Expired PENDING payments are auto-cancelled. This prevents:
- Multiple QR codes shown simultaneously (confusing for customer)
- Race conditions where two webhooks settle different QR payments against the same remaining balance
- The cashier creating a second QR while the first is still valid

### 14.7 Why is the SePay webhook anonymous at the framework level?

The webhook endpoint `AllowAnonymous()` delegates authentication to the HMAC-SHA256 signature verification inside the handler (`HandleSePayWebhook.cs:47`). This is because:
1. **No JWT possible**: SePay can't carry a JWT — it sends a fixed webhook payload.
2. **Deterministic verification**: HMAC-SHA256 over the raw body + timestamp provides both authentication and integrity.
3. **Anti-replay**: the timestamp window (+/-5 minutes) prevents replay attacks even if the body is captured.

---

## 15. Permissions

| Permission Code | Endpoint | UI Button |
|---|---|---|
| `payment:cash` | `POST /payments/cash` | "Tien mat" tab, Accept button |
| `payment:qr` | `POST /payments/qr` | "Quet ma QR" tab, Create QR button |
| `payment:cancel_pending` | `POST /payments/{id}/cancel` | Huy QR pending |
| `payment:delete_record` | `DELETE /payments/{id}` | Xoa giao dich TM |
| `ticket:view_detail` | `GET /payments`, `GET /payments/{id}/status` | Payment history view |
| `ticket:close` | `POST /tickets/{id}/close` | Ket thuc / In hóa đơn |
| `ticket:audit_log` | `GET /cashier/tickets/{id}/audit-log` | "Lịch sử thao tác" button in PaymentActionBar |
| `ticket:apply_discount` | `POST /discount-policy`, `DELETE /discount` | Ap dung/chinh sach giam (both cash & QR screens) |
| `cash_document:view` | `GET /cashier/cash-documents` | Phiếu thu/chi list view |
| `cash_document:create_receive` | `POST /cashier/cash-documents/receive` | Tạo phiếu thu |
| `cash_document:create_payment` | `POST /cashier/cash-documents/payment` | Tạo phiếu chi |
| `cash_document:void` | `POST /cashier/cash-documents/{id}/void` | Hủy phiếu thu/chi |
| `order_item:refund_line` | `POST /order-items/{id}/refund-line` | Tra hang (damaged dish) |
| `einvoice:view` | `GET /cashier/einvoices`, `/einvoice/{id}`, `/detail`, `/pdf` | E-invoice list / status / PDF |
| `einvoice:update_buyer` | `GET /cashier/einvoice/lookup`, `PUT /einvoice/{id}/buyer` | Tra MST / sua thong tin nguoi mua |
| `einvoice:publish` | `POST /cashier/einvoice/{id}/publish` | Phat hanh ngay |
| `einvoice:cancel` | `POST /cashier/einvoice/{id}/cancel` | Huy hoa don |

See §5A for the e-invoice flow.

---

## 16. Trigger Matrix

Every handler that mutates payment or discount data calls the appropriate service and bumps the matching version scopes:

| Operation | Mutation service | Version bumps | Source |
|---|---|---|---|
| CreateCashPayment | `RefreshPaymentTotalsService` | FLOOR_PLAN, PRICING | `CreateCashPayment.cs:183-210` |
| DeleteCashPayment | `RefreshPaymentTotalsService` | FLOOR_PLAN, PRICING | `DeleteCashPayment.cs:86-106` |
| CreateQrPayment | `RefreshPaymentTotalsService` | FLOOR_PLAN, PRICING | `CreateQrPayment.cs:178-200` |
| CancelPendingPayment | (none — PENDING not counted) | FLOOR_PLAN, PRICING | `CancelPendingPayment.cs:68-78` |
| HandleSePayWebhook (settle) | (PaidAmount += directly) | FLOOR_PLAN, PRICING | `HandleSePayWebhook.cs:156-166` |
| ApplyDiscountPolicy | `TicketRecomputeService` | PRICING | `ApplyDiscountPolicy.cs:129-130` |
| RemoveDiscount | `TicketRecomputeService` | PRICING | `RemoveDiscount.cs:96-97` |
| SendOrder (auto-apply) | `TicketRecomputeService` | FLOOR_PLAN, KITCHEN (+PRICING if discount) | `SendOrder.cs:279-284` |
| CloseTicket | (creates invoice snapshot) | FLOOR_PLAN (+KITCHEN if orders cancelled) | `CloseTicket.cs:210-212` |
| AddRefundLine | `CartRecomputeService` | FLOOR_PLAN | `AddRefundLine.cs:167` |
| TicketRecomputeService | (called by many) | (caller bumps) | `TicketRecomputeService.cs` |

---

## 17. Key Files Reference

| File | Path |
|---|---|
| TicketPaymentDetail entity | `Rpom-backend/src/Rpom.Domain/Sales/TicketPaymentDetail.cs` |
| PaymentTransaction entity | `Rpom-backend/src/Rpom.Domain/Sales/PaymentTransaction.cs` |
| PaymentMethod entity + codes | `Rpom-backend/src/Rpom.Domain/Sales/PaymentMethod.cs`, `PaymentMethodCodes.cs` |
| TicketInvoice entity | `Rpom-backend/src/Rpom.Domain/Sales/TicketInvoice.cs` |
| TicketInvoiceLine entity | `Rpom-backend/src/Rpom.Domain/Sales/TicketInvoiceLine.cs` |
| EInvoice entity | `Rpom-backend/src/Rpom.Domain/Sales/EInvoice.cs` |
| Ticket entity (payment fields) | `Rpom-backend/src/Rpom.Domain/Sales/Ticket.cs` |
| Payment status constants | `Rpom-backend/src/Rpom.Domain/Sales/TicketPaymentStatus.cs` |
| Transaction status constants | `Rpom-backend/src/Rpom.Domain/Sales/PaymentTransactionStatus.cs` |
| Payment errors | `Rpom-backend/src/Rpom.Domain/Sales/PaymentErrors.cs` |
| Ticket errors | `Rpom-backend/src/Rpom.Domain/Sales/TicketErrors.cs` |
| TicketInvoice errors | `Rpom-backend/src/Rpom.Domain/Sales/TicketInvoiceErrors.cs` |
| Discount errors | `Rpom-backend/src/Rpom.Domain/Sales/DiscountErrors.cs` |
| DiscountPolicy entity | `Rpom-backend/src/Rpom.Domain/Operations/DiscountPolicy.cs` |
| DiscountPolicyCondition entity | `Rpom-backend/src/Rpom.Domain/Operations/DiscountPolicyCondition.cs` |
| DiscountType constants | `Rpom-backend/src/Rpom.Domain/Operations/DiscountType.cs` |
| DiscountApplyType constants | `Rpom-backend/src/Rpom.Domain/Operations/DiscountApplyType.cs` |
| DiscountPolicy errors | `Rpom-backend/src/Rpom.Domain/Operations/DiscountPolicyErrors.cs` |
| Pricing calculator | `Rpom-backend/src/Rpom.Application/Abstraction/Pricing/PricingCalculator.cs` |
| Discount evaluator | `Rpom-backend/src/Rpom.Application/DiscountPolicies/DiscountEvaluator.cs` |
| Discount resolver | `Rpom-backend/src/Rpom.Application/Cashier/Pricing/DiscountResolver.cs` |
| Discount condition rules | `Rpom-backend/src/Rpom.Application/DiscountPolicies/DiscountConditionRules.cs` |
| CloseTicket handler | `Rpom-backend/src/Rpom.Application/Cashier/CloseTicket/CloseTicket.cs` |
| ApplyDiscountPolicy handler | `Rpom-backend/src/Rpom.Application/Cashier/ApplyDiscountPolicy/ApplyDiscountPolicy.cs` |
| RemoveDiscount handler | `Rpom-backend/src/Rpom.Application/Cashier/RemoveDiscount/RemoveDiscount.cs` |
| AddRefundLine handler | `Rpom-backend/src/Rpom.Application/Cashier/AddRefundLine/AddRefundLine.cs` |
| UpdateTicketBuyer handler | `Rpom-backend/src/Rpom.Application/Cashier/UpdateTicketBuyer/UpdateTicketBuyer.cs` |
| SendOrder handler (auto-apply discount) | `Rpom-backend/src/Rpom.Application/Cashier/SendOrder/SendOrder.cs` |
| CreateCashPayment handler | `Rpom-backend/src/Rpom.Application/Payments/CreateCashPayment/CreateCashPayment.cs` |
| DeleteCashPayment handler | `Rpom-backend/src/Rpom.Application/Payments/DeleteCashPayment/DeleteCashPayment.cs` |
| CreateQrPayment handler | `Rpom-backend/src/Rpom.Application/Payments/CreateQrPayment/CreateQrPayment.cs` |
| CancelPendingPayment handler | `Rpom-backend/src/Rpom.Application/Payments/CancelPendingPayment/CancelPendingPayment.cs` |
| GetTicketPayments handler | `Rpom-backend/src/Rpom.Application/Payments/GetTicketPayments/GetTicketPayments.cs` |
| GetPaymentStatus handler | `Rpom-backend/src/Rpom.Application/Payments/GetPaymentStatus/GetPaymentStatus.cs` |
| HandleSePayWebhook handler | `Rpom-backend/src/Rpom.Application/Payments/HandleSePayWebhook/HandleSePayWebhook.cs` |
| TicketRecomputeService | `Rpom-backend/src/Rpom.Infrastructure/Pricing/TicketRecomputeService.cs` |
| RefreshPaymentTotalsService | `Rpom-backend/src/Rpom.Infrastructure/Pricing/RefreshPaymentTotalsService.cs` |
| SePay gateway implementation | `Rpom-backend/src/Rpom.Infrastructure/Payments/SePayQrPaymentGateway.cs` |
| SePay options | `Rpom-backend/src/Rpom.Infrastructure/Payments/SePayOptions.cs` |
| IQrPaymentGateway interface | `Rpom-backend/src/Rpom.Application/Abstraction/Payments/IQrPaymentGateway.cs` |
| All endpoint files | `Rpom-backend/src/Rpom.Api/Endpoints/Cashier/Payments/*.cs`, `Rpom-backend/src/Rpom.Api/Endpoints/Cashier/Tickets/*.cs`, `Rpom-backend/src/Rpom.Api/Endpoints/System/Webhooks/SePayWebhookEndpoint.cs` |
| CashPaymentScreen (FE) | `Operations-Management-System-FE/src/components/CashPaymentScreen/CashPaymentScreen.tsx` |
| Payment workspace components (FE) | `Operations-Management-System-FE/src/components/PaymentWorkspace/*.tsx` |
| PaymentActionBar (FE) | `Operations-Management-System-FE/src/components/PaymentActionBar/PaymentActionBar.tsx` |
| TicketAuditLogModal (FE) | `Operations-Management-System-FE/src/components/TicketAuditLogModal/TicketAuditLogModal.tsx` |
| QrPaymentScreen (FE) | `Operations-Management-System-FE/src/components/QrPaymentScreen/QrPaymentScreen.tsx` |
| CashDocumentPage (FE) | `Operations-Management-System-FE/src/pages/CashDocumentPage/CashDocumentPage.tsx` |
| CashDocumentModal (FE) | `Operations-Management-System-FE/src/pages/CashDocumentPage/CashDocumentModal.tsx` |
| cashDocumentService (FE) | `Operations-Management-System-FE/src/services/cashDocumentService.ts` |
| PaymentVoucherSection (FE) | `Operations-Management-System-FE/src/components/PaymentWorkspace/PaymentVoucherSection.tsx` |
| PaymentQrSummarySidebar (FE) | `Operations-Management-System-FE/src/components/PaymentWorkspace/PaymentSummarySidebar.tsx` (lines 280-343) |
| printService / PosSettings (FE) | `Operations-Management-System-FE/src/services/printService.ts` |
| ShiftReviewPanel (FE) | `Operations-Management-System-FE/src/components/ClockInPanel/ShiftReviewPanel.tsx` |
