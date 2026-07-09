# TODO: Logical ERD Reconciliation

**Generated:** 2026-07-04 from `docs/verify/Logical_ERD-verify.md`
**Action:** Update `.dbml` and `.md` to match source code (`Rpom.Domain`)

---

## Priority 1 — MUST FIX (blocking accuracy)

### 1.1 Add missing columns to `Ticket` (dbml Area E)

Add these columns to `Table Ticket` (around line 1227, after `ChangeAmount`):

```dbml
  DiscountPercent        decimal(5,2)    [not null, default: 0, note: 'Ticket-level discount % the cashier set / a policy resolved']
  ServiceChargeVatPercent decimal(5,2)   [not null, default: 0, note: 'VAT% applied to the service-charge amount. Snapshot from Area at open']
  LineDiscountTotal      decimal(18,2)   [not null, default: 0, note: 'Σ OrderItem.LineDiscountAmount']
  TicketDiscountTotal    decimal(18,2)   [not null, default: 0, note: 'Σ OrderItem.TicketDiscountAmount']
  RoundingAdjustment     decimal(18,2)   [not null, default: 0, note: 'TotalAmount − (Subtotal − Discount + SC + VAT). Printed as "Làm tròn ±X"']
  RefundAmount          decimal(18,2)   [not null, default: 0, note: 'MAX(0, PaidAmount − TotalAmount) — overpay to be refunded']
  ReservationId         bigint          [ref: > Reservation.Id, note: 'Set when ticket opened from reservation seating. NULL for walk-ins.']
```

### 1.2 Add missing columns to `CartItem` (dbml Area E)

Add after `UnitPrice` (around line 1341):

```dbml
  ChoicePricePerUnit    decimal(18,2)   [not null, default: 0, note: 'Σ CartItemDetail.ExtraPrice per unit (pre-VAT)']
  VatPercent            decimal(5,2)    [not null, default: 0, note: 'Snapshot Item.VatPercent at add']
  ServiceChargePercent  decimal(5,2)    [not null, default: 0, note: 'Snapshot Ticket.ServiceChargePercent']
  ServiceChargeVatPercent decimal(5,2)  [not null, default: 0, note: 'Snapshot Ticket.ServiceChargeVatPercent']
  LineSubtotal          decimal(18,2)   [not null, default: 0, note: 'Quantity × (UnitPrice + ChoicePricePerUnit), rounded']
  ServiceChargeAmount   decimal(18,2)   [not null, default: 0, note: 'LineSubtotal × ServiceChargePercent / 100']
  VatItemAmount         decimal(18,2)   [not null, default: 0, note: 'LineSubtotal × VatPercent / 100']
  VatScAmount           decimal(18,2)   [not null, default: 0, note: 'ServiceChargeAmount × ServiceChargeVatPercent / 100']
  VatAmount             decimal(18,2)   [not null, default: 0, note: 'VatItemAmount + VatScAmount']
  // LineTotal already exists AFTER VatAmount in entity but before in dbml
  OriginalOrderItemId   bigint          [ref: > OrderItem.Id, note: 'Self-ref to original OrderItem this draft line refunds. NULL for normal lines.']
  CancellationReasonId  int             [ref: > CancellationReason.Id, note: 'Required when this is a refund line']
  CancellationNote      nvarchar(300)
```

### 1.3 Add missing columns to `OrderItem` (dbml Area E)

Add after `UnitPrice` (around line 1429):

```dbml
  ChoicePricePerUnit    decimal(18,2)   [not null, default: 0, note: 'Σ OrderItemDetail.ExtraPrice per unit']
  VatPercent            decimal(5,2)    [not null, default: 0]
  ServiceChargePercent  decimal(5,2)    [not null, default: 0]
  ServiceChargeVatPercent decimal(5,2)  [not null, default: 0]
  LineSubtotal          decimal(22,2)   [not null, default: 0, note: 'Quantity × (UnitPrice + ChoicePricePerUnit), rounded — gross line']
  LineDiscountPercent   decimal(9,6)    [not null, default: 0]
  LineDiscountAmount    decimal(18,2)   [not null, default: 0]
  TicketDiscountPercent decimal(9,6)    [not null, default: 0]
  TicketDiscountAmount  decimal(18,2)   [not null, default: 0]
  TotalDiscountAmount   decimal(18,2)   [not null, default: 0, note: 'LineDiscountAmount + TicketDiscountAmount (1-cấp: one is always 0)']
  ServiceChargeAmount   decimal(18,2)   [not null, default: 0]
  VatItemAmount         decimal(18,2)   [not null, default: 0]
  VatScAmount           decimal(18,2)   [not null, default: 0]
  VatAmount             decimal(18,2)   [not null, default: 0]
```

### 1.4 Add missing columns to `Area` (dbml Area B)

Add before `CreatedAt` (around line 244):

```dbml
  ServiceChargePercent    decimal(5,2)    [not null, default: 0, note: 'SC% applied to tickets opened in this area']
  ServiceChargeVatPercent decimal(5,2)    [not null, default: 0, note: 'VAT% applied to the service-charge amount']
```

### 1.5 Add missing entities to .dbml

Add two new table definitions:

**`IngredientLock`** (Area D / Operations):
```dbml
Table IngredientLock {
  ItemId          int           [pk, ref: > Item.Id, note: 'PK = FK to Item.Id (nguyên liệu bị khoá)']
  LockedByStaffId int           [not null, ref: > StaffAccount.Id]
  Note            nvarchar(500)
  LockedAt        datetime2(3)  [not null, default: `sysutcdatetime()`]
  Note: 'Khóa "hết hàng" nguyên liệu toàn hệ thống. Presence = locked. Cascade lock qua ItemAreaLock (IsIngredientLock=true) cho món HasRecipe dùng nguyên liệu này. (Operations/IngredientLock.cs)'
}
```

**`KitchenOrderPin`** (Area D / Operations):
```dbml
Table KitchenOrderPin {
  KitchenStationId int           [not null, ref: > KitchenStation.Id]
  OrderId          bigint        [not null, ref: > "Order".Id]
  PinnedAt         datetime2(3)  [not null, note: 'Pin timestamp — later pins appear above earlier ones']
  PinnedByStaffId  int           [not null, ref: > StaffAccount.Id]
  indexes {
    (KitchenStationId, OrderId) [pk, name: 'pk_kitchen_order_pins']
  }
  Note: 'Pin 1 order to top of KDS screen per kitchen station. Unpin = delete row. (Operations/KitchenOrderPin.cs)'
}
```

---

## Priority 2 — SHOULD FIX

### 2.1 Fix `OrderItemDetail` — add kitchen lifecycle fields

Add after `ExtraPrice`:
```dbml
  KitchenStationId    int             [ref: > KitchenStation.Id, note: 'Snapshot of component Item.KitchenStationId at SEND time; NULL = not kitchen-routed']
  Status              varchar(20)     [not null, default: 'PENDING', note: 'PENDING | PROCESSING | READY | DONE — per-component sub-lifecycle (Option B)']
  StartCookAt         datetime2(3)
  ReadyAt             datetime2(3)
  DoneAt              datetime2(3)
  UpdatedAt           datetime2(3)    [not null, default: `sysutcdatetime()`]
```

### 2.2 Fix `TicketItemSum` — align field names

Rename `DiscountPercent` → `LineDiscountPercent` + add `TicketDiscountPercent`.
Rename `Subtotal` → `TotalLineSubtotal` or add note.
Add `ServiceChargeVatPercent`.
Drop `TotalChoiceAmount` (not in entity).

### 2.3 Fix `StockMovement.Id` type

Change from `int` to `bigint` in dbml line 1994.

### 2.4 Fix `TicketPaymentDetail` — add missing fields

Add after `TransactionRef`:
```dbml
  ExpiresAt           datetime2(3)  [note: 'TTL for pending QR codes. NULL for cash/non-expiring payments.']
  PosTerminalId       int           [ref: > PosTerminal.Id]
  ParentPaymentDetailId bigint      [ref: > TicketPaymentDetail.Id, note: 'Self-ref for split/refund chains']
```

---

## Priority 3 — CLEANUP

### 3.1 Remove duplicate definitions

The reconciliation section (lines 2421-2687) duplicates `Table` (lines 2431-2442) and `Order` (lines 2454-2466) already defined in their area sections. Either:
- Remove the duplicates and keep single definitions (recommended), OR
- Remove the main section definitions and keep the reconciliation versions (if those are newer)

### 3.2 Move reconciliation tables into their proper area sections

Tables currently only in reconciliation (TableLock, Module, Page, StaffAccountPageAccess, ConfigValue, RoundingConfig, PosTerminal, CustomerDisplay, PrintConfig, PrintTemplate, PrintJob, StaffNotification, NotificationReadState, ItemAreaLock, PaymentTransaction, TicketInvoice, TicketInvoiceLine) should be moved to their respective area sections.

### 3.3 Update .md document

The `Logical_ERD.md` "Running total" claim of `51 tables` is outdated. Actual unique entity tables are ~67.

---

## Summary Table

| # | Item | File | Priority |
|---|---|---|---|
| 1.1 | Ticket: add 7 missing columns | .dbml Area E | HIGH |
| 1.2 | CartItem: add 12+ missing columns | .dbml Area E | HIGH |
| 1.3 | OrderItem: add 13+ missing columns | .dbml Area E | HIGH |
| 1.4 | Area: add 2 missing columns | .dbml Area B | HIGH |
| 1.5 | Add IngredientLock + KitchenOrderPin entities | .dbml new | HIGH |
| 2.1 | OrderItemDetail: add kitchen lifecycle fields | .dbml Area E | MEDIUM |
| 2.2 | TicketItemSum: fix field names | .dbml Area E | MEDIUM |
| 2.3 | StockMovement.Id: int → bigint | .dbml Area H | MEDIUM |
| 2.4 | TicketPaymentDetail: add 3 missing fields | .dbml Area E | LOW |
| 3.1 | Remove duplicate Table/Order definitions | .dbml reconciliation | LOW |
| 3.2 | Move reconciliation tables to proper areas | .dbml | LOW |
| 3.3 | Update 51-table count in .md | Logical_ERD.md | LOW |
