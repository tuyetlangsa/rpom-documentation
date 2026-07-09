# RPOM Cashier APIs — Design Spec

> **Status:** ✅ Implemented — feature present in source code (verified 2026-07-03). Dated design record; source code is the current truth.

**Version:** v1
**Date:** 2026-06-06
**Scope:** 6 read APIs cho NextCashier subsystem để load floor plan, ticket detail, menu.
**Related:** `2026-06-06-pricing-billing-spec.md` (pricing/billing field reference)

---

## Overview

| # | Endpoint | Purpose | Polling pair |
|---|---|---|---|
| 1 | `GET /api/cashier/floor-plan` | Load sơ đồ bàn của Counter đang chọn + ticket summary mỗi bàn | với #2 |
| 2 | `GET /api/sync/versions?scopes=FLOOR_PLAN` | Check version để FE biết khi nào refetch #1 | (sẵn có từ Versioning Spec) |
| 3 | `GET /api/cashier/tables/{tableId}/tickets` | List open tickets trên 1 bàn (basic info) | per-row UpdatedAt (defer) |
| 4 | `GET /api/cashier/tickets/{ticketId}` | Detail 1 ticket (5 sub-sections: Info, ItemDetails, Ordered, Ordering, Payment) | per-row UpdatedAt (defer) |
| 5 | `GET /api/cashier/menu?tableId={tableId}` | Menu hiển thị cho bàn (category tree + items có giá) | với #6 |
| 6 | `GET /api/sync/versions?scopes=MENU,PRICING` | Check version refetch menu | (sẵn có) |

**Polling strategy** (theo `RPOM_Versioning_Strategy.md`):
- Floor plan: 3s (operational tight)
- Menu: 30s (Owner ít edit)
- Ticket detail: per-row poll defer v2 (cashier mở 1 ticket 1 lúc, không tight realtime)

---

## 1. GET /api/cashier/floor-plan

### Request
```
GET /api/cashier/floor-plan?counterId={counterId}
Authorization: Bearer <jwt>
```

| Param | Type | Required | Vai trò |
|---|---|---|---|
| `counterId` | int | ✅ | Counter cashier đang scope (lấy từ JWT counter_id hoặc query param) |

### Response — `GetFloorPlan.Response`

```typescript
{
  counterId: int,
  counterName: string,
  serverTime: string,                 // ISO datetime — FE dùng để tính hold window reservation
  areas: GetFloorPlan.Response.Area[]
}

GetFloorPlan.Response.Area {
  areaId: int,
  areaCode: string,
  areaName: string,
  displayOrder: smallint,
  serviceChargePercent: decimal,      // hiển thị "khu này SC 10%"
  tables: GetFloorPlan.Response.Table[]
}

GetFloorPlan.Response.Table {
  tableId: int,
  tableCode: string,
  tableName: string,
  seatCount: smallint,
  displayOrder: smallint,
  status: "AVAILABLE" | "OCCUPIED",   // derived: có ticket OPEN nào trên bàn?
  openTicketCount: int,               // số ticket OPEN trên bàn (bình thường 1, có thể N nếu khách chia ticket)
  latestTicket: GetFloorPlan.Response.TicketBrief?,      // ticket mới nhất (Max OpenedAt) — null nếu AVAILABLE
  upcomingReservation: GetFloorPlan.Response.ReservationBrief?  // reservation đang trong hold window
}

GetFloorPlan.Response.TicketBrief {
  ticketId: bigint,
  ticketCode: string,
  guestCount: smallint,
  waiterName: string?,
  openedAt: string,                   // ISO
  durationMinutes: int,               // computed: now − openedAt
  subtotal: decimal,                  // Ticket.Subtotal (gross)
  totalAmount: decimal,               // Ticket.TotalAmount (đã VAT + SC + làm tròn)
  hasUnsentItems: bool                // có CartItem trong Order DRAFT
}

GetFloorPlan.Response.ReservationBrief {
  reservationId: bigint,
  customerName: string,
  customerPhone: string,
  guestCount: smallint,
  targetTime: string,                 // ISO
  status: "BOOKED" | "ARRIVED"        // chỉ trả về nếu hold window covers now
}
```

### Logic

```
1. Load Counter + verify exists + active
2. Load Areas WHERE CounterId = X AND IsActive=true ORDER BY DisplayOrder
3. Load Tables WHERE AreaId IN areas AND IsActive=true ORDER BY AreaId, DisplayOrder
4. For each Table — query bulk:
   a. Open tickets:
        SELECT TicketId, Code, GuestCount, WaiterStaffId, OpenedAt, Subtotal, TotalAmount,
               EXISTS(SELECT 1 FROM Order WHERE TicketId=X AND Status='DRAFT' AND EXISTS(CartItem)) AS HasUnsentItems
        FROM Ticket
        WHERE TableId = X AND Status = 'OPEN'
        ORDER BY OpenedAt DESC
   b. openTicketCount = COUNT(*)
   c. latestTicket = TOP 1
   d. status = openTicketCount > 0 ? "OCCUPIED" : "AVAILABLE"
   e. upcomingReservation:
        SELECT ... FROM Reservation
        WHERE TableId = X
          AND Status = 'BOOKED'
          AND TargetTime - INTERVAL pre_buffer_minutes <= NOW
          AND NOW <= TargetTime + INTERVAL grace_period_minutes
        ORDER BY TargetTime LIMIT 1
5. Return assembled DTO
```

**Permissions**: `RequireAuthorization` (chỉ cần login — staff đã chọn Counter trong shift session).

**Performance note**: 1 counter ~5 areas × ~20 tables = 100 tables. Bulk query 4a với `WHERE TableId IN (1,2,...)` rồi group ở app layer — 1 round-trip DB.

---

## 2. GET /api/sync/versions?scopes=FLOOR_PLAN

Đã spec ở `RPOM_Versioning_Strategy.md` §7.1. Không spec lại.

FE pattern:
```typescript
useDomainVersion(["FLOOR_PLAN"], () => floorPlan.reload(), 3000);
```

Backend bump scope `FLOOR_PLAN` ở:
- `OpenTicket` / `CloseTicket` / `CancelTicket` / `TransferTicketTable`
- `CreateReservation` / `MarkReservationArrived` / `CancelReservation` (nếu BeginAt < 24h)
- `CreateTable` / `UpdateTable` / `DeleteTable`
- `CreateArea` / `UpdateArea` / `DeleteArea`

---

## 3. GET /api/cashier/tables/{tableId}/tickets

### Request
```
GET /api/cashier/tables/{tableId}/tickets
```

### Response — `GetTicketsOnTable.Response`

```typescript
{
  tableId: int,
  tableCode: string,
  tableName: string,
  areaId: int,
  areaName: string,
  tickets: GetTicketsOnTable.Response.Ticket[]
}

GetTicketsOnTable.Response.Ticket {
  ticketId: bigint,
  ticketCode: string,
  guestCount: smallint,
  waiterStaffId: int?,
  waiterName: string?,
  openedAt: string,
  durationMinutes: int,

  // Counts
  orderItemCount: int,               // Σ OrderItem chưa cancelled
  pendingOrderItemCount: int,        // OrderItem Status=PENDING (chưa nấu)
  cartItemCount: int,                // CartItem trong Order DRAFT (chưa send)

  // Money
  subtotal: decimal,
  discountAmount: decimal,
  serviceChargeAmount: decimal,
  vatAmount: decimal,
  totalAmount: decimal,
  paidAmount: decimal,
  remainingAmount: decimal,          // TotalAmount − PaidAmount

  // Status flags
  hasUnsentItems: bool,              // còn CartItem chưa send
  hasPendingPayment: bool,           // có TicketPaymentDetail Status=PENDING
  hasGuestQrToken: bool              // QR active

  status: "OPEN"
}
```

### Logic

```
1. Verify Table exists
2. Load all Ticket WHERE TableId = X AND Status = 'OPEN' ORDER BY OpenedAt DESC
3. For each Ticket, bulk-load:
   - orderItemCount + pendingOrderItemCount: COUNT/SUM từ OrderItem
   - cartItemCount: COUNT CartItem qua Order(Status=DRAFT)
   - hasPendingPayment: EXISTS TicketPaymentDetail Status=PENDING
4. Compute durationMinutes, remainingAmount
5. Return
```

**Use case**: Cashier bấm vào bàn → hiển thị list tickets (thường 1, nhưng có thể N nếu bàn lớn chia bill). Chọn 1 để mở chi tiết (API #4).

---

## 4. GET /api/cashier/tickets/{ticketId}

### Request
```
GET /api/cashier/tickets/{ticketId}
```

### Response — `GetTicketDetails.Response`

5 sections theo yêu cầu user:

```typescript
{
  info: GetTicketDetails.Response.Info,
  itemDetails: GetTicketDetails.Response.ItemDetail[],     // tab "Chi tiết" — bucket aggregate cho bill display
  orderedItems: GetTicketDetails.Response.OrderBatch[],       // tab "Đã order" — group by Order batch (đợt 1, đợt 2)
  orderingItems: GetTicketDetails.Response.OrderingItem[],    // tab "Đang order" — CartItem trong DRAFT Order
  payment: GetTicketDetails.Response.Payment            // tab "Thanh toán"
}
```

#### 4.1 `GetTicketDetails.Response.Info` (header info — đã computed sẵn)

```typescript
{
  ticketId: bigint,
  ticketCode: string,

  // Spatial
  tableId: int,
  tableCode: string,
  tableName: string,
  areaId: int,
  areaName: string,
  counterId: int,
  counterName: string,

  // Customer
  guestCount: smallint,

  // Staff
  waiterStaffId: int?,
  waiterName: string?,
  managerStaffId: int?,
  managerName: string?,

  // Lifecycle
  status: "OPEN",
  openedAt: string,
  durationMinutes: int,

  // SC + VAT snapshots
  serviceChargePercent: decimal,
  serviceChargeVatPercent: decimal,

  // Discount
  discountPolicyId: int?,
  discountPolicyName: string?,
  discountPercent: decimal,
  discountReason: string?,

  // Money (đã computed bởi TicketRecomputeService)
  subtotal: decimal,
  lineDiscountTotal: decimal,
  ticketDiscountTotal: decimal,
  discountAmount: decimal,
  serviceChargeAmount: decimal,
  vatAmount: decimal,
  totalAmount: decimal,
  roundingAdjustment: decimal,
  paidAmount: decimal,
  remainingAmount: decimal,
  refundAmount: decimal,

  // VAT invoice
  hasEInvoiceRequest: bool,

  // QR self-order
  hasGuestQrToken: bool,

  // Versioning
  version: int,                          // Ticket.Version cho optimistic concurrency
  updatedAt: string                      // poll cursor
}
```

#### 4.2 `GetTicketDetails.Response.ItemDetail[]` (tab "Chi tiết bill" — đã gom bucket)

```typescript
GetTicketDetails.Response.ItemDetail {
  ticketItemSumId: bigint,
  itemId: int,
  itemCode: string,
  itemName: string,                      // có thể có "#modifier1, modifier2" cho set menu
  uomCode: string,
  uomName: string,

  unitPrice: decimal,
  choicePricePerUnit: decimal,
  totalQuantity: decimal,

  vatPercent: decimal,
  serviceChargePercent: decimal,
  serviceChargeVatPercent: decimal,
  lineDiscountPercent: decimal,
  ticketDiscountPercent: decimal,

  totalLineSubtotal: decimal,
  totalDiscount: decimal,
  totalServiceCharge: decimal,
  totalVat: decimal,
  totalAmount: decimal,

  displayPrice: decimal,                 // computed: unitPrice × (1 + vatPercent/100), round 0
                                          // FE in bill: "Bia Tiger × 5 × 55.000 = 275.000"
  displayLineTotal: decimal              // = totalQuantity × displayPrice (number khách thấy per line)
}
```

**Source**: `TicketItemSum` table (đã được rebuild bởi RecomputeService).

#### 4.3 `GetTicketDetails.Response.OrderBatch[]` (tab "Đã order" — chi tiết từng đợt gửi bếp)

```typescript
GetTicketDetails.Response.OrderBatch {
  orderId: bigint,
  orderNumber: smallint,                // "Đợt 1", "Đợt 2"
  status: "SENT" | "PROCESSING" | "DONE",
  sentAt: string,
  createdByStaffId: int?,
  createdByStaffName: string?,
  notes: string?,

  items: GetTicketDetails.Response.OrderedItem[]
}

GetTicketDetails.Response.OrderedItem {
  orderItemId: bigint,
  itemId: int,
  itemCode: string,
  itemName: string,
  uomCode: string,
  uomName: string,
  quantity: decimal,
  unitPrice: decimal,
  choicePricePerUnit: decimal,
  lineSubtotal: decimal,
  lineTotal: decimal,                    // đã VAT + SC

  status: "PENDING" | "PROCESSING" | "READY" | "DONE" | "CANCELLED",
  kitchenStationId: int?,
  kitchenStationName: string?,
  sentAt: string,
  startCookAt: string?,
  readyAt: string?,
  doneAt: string?,
  cancellationReasonId: int?,
  cancellationReasonName: string?,
  cancellationNote: string?,

  notes: string?,

  // Set menu components
  components: GetTicketDetails.Response.OrderItemComponent[]
}

GetTicketDetails.Response.OrderItemComponent {
  itemId: int,
  itemName: string,
  componentType: "MAIN_COMPONENT" | "MODIFIER",
  quantity: decimal,
  extraPrice: decimal,
  notes: string?
}
```

**Filter**: chỉ Order với Status ≠ DRAFT (đã send). Lấy hết OrderItem (cả CANCELLED) cho audit trail. UI tô đỏ row CANCELLED.

#### 4.4 `GetTicketDetails.Response.OrderingItem[]` (tab "Đang order" — CartItem chưa send)

```typescript
GetTicketDetails.Response.OrderingItem {
  cartItemId: bigint,
  orderId: bigint,                       // Order Status=DRAFT
  itemId: int,
  itemCode: string,
  itemName: string,
  uomCode: string,
  uomName: string,
  quantity: decimal,
  unitPrice: decimal,
  choicePricePerUnit: decimal,

  lineSubtotal: decimal,
  serviceChargeAmount: decimal,
  vatItemAmount: decimal,
  vatScAmount: decimal,
  vatAmount: decimal,
  lineTotal: decimal,                    // all-in tạm tính

  notes: string?,
  createdAt: string,
  updatedAt: string,

  components: GetTicketDetails.Response.CartItemComponent[]
}

GetTicketDetails.Response.CartItemComponent {
  cartItemDetailId: int,
  itemId: int,
  itemName: string,
  componentType: "MAIN_COMPONENT" | "MODIFIER",
  quantity: decimal,
  extraPrice: decimal,
  notes: string?
}
```

**Filter**: Order Status=DRAFT (cart đang chỉnh). Bình thường 1 ticket có ≤ 1 Order DRAFT cùng lúc.

#### 4.5 `GetTicketDetails.Response.Payment` (tab "Thanh toán")

```typescript
GetTicketDetails.Response.Payment {
  totalAmount: decimal,                  // = info.totalAmount (replicated cho convenience)
  paidAmount: decimal,
  remainingAmount: decimal,
  refundAmount: decimal,
  isFullyPaid: bool,                     // paidAmount >= totalAmount
  hasPendingPayment: bool,

  payments: GetTicketDetails.Response.PaymentLine[]
}

GetTicketDetails.Response.PaymentLine {
  ticketPaymentDetailId: bigint,
  paymentMethodId: int,
  paymentMethodCode: string,
  paymentMethodName: string,
  amount: decimal,
  status: "PENDING" | "SUCCESS" | "CANCELLED" | "DELETED",
  processedAt: string?,
  processedByStaffId: int,
  processedByStaffName: string,
  transactionRef: string?,
  notes: string?,
  createdAt: string,
  updatedAt: string
}
```

**Filter**: ALL payments (kể cả DELETED — UI mờ + ghi chú "đã xóa"). Audit trail.

### Logic API #4

```
1. Load Ticket + verify exists + Status ∈ {OPEN, CLOSED} (cashier có thể xem ticket vừa close để reprint)
2. Trigger NO recompute (eager đã đảm bảo state luôn synced)
3. Bulk-load 5 sections song song qua 5 query:
   - Info: Ticket + joins (Table/Area/Counter/Staff/DiscountPolicy)
   - ItemDetails: TicketItemSum + Item/Uom snapshot
   - Ordered: Order (Status≠DRAFT) + OrderItem + OrderItemDetail
   - Ordering: Order (Status=DRAFT) + CartItem + CartItemDetail
   - Payment: TicketPaymentDetail + PaymentMethod + StaffAccount
4. Assemble + return
```

**Performance**: 5 queries. Có thể consolidate trong 1 stored proc nếu cần, nhưng EF Core với `Include()` + `Select()` đủ.

**Permissions**: `Permissions.CashierViewTicket` (custom).

---

## 5. GET /api/cashier/menu?tableId={tableId}

### Request
```
GET /api/cashier/menu?tableId={tableId}
```

| Param | Required | Vai trò |
|---|---|---|
| `tableId` | ✅ | Để resolve `Area` → `ServiceChargePercent`, `AreaMenuCategory` filter |

### Response — `GetMenu.Response`

```typescript
{
  tableId: int,
  areaId: int,
  areaName: string,

  // Snapshot config Area
  serviceChargePercent: decimal,
  serviceChargeVatPercent: decimal,

  // Pricing context (snapshot lúc query)
  priceTableId: int?,                    // Active PriceTable
  priceTableName: string?,
  resolvedAt: string,                    // ISO — used to consistency check

  categories: GetMenu.Response.Category[],         // tree, nested
  items: GetMenu.Response.MenuItem[]                   // flat list — FE tự group qua categoryIds
}

GetMenu.Response.Category {
  categoryId: int,
  code: string,
  name: string,
  parentId: int?,
  path: string,                          // semicolon-terminated subtree
  displayOrder: smallint,
  itemCount: int                         // số item trong subtree (cho UI badge)
}

GetMenu.Response.MenuItem {
  itemId: int,
  code: string,
  name: string,
  description: string?,
  imageUrl: string?,
  baseUomId: int,
  uomCode: string,
  uomName: string,
  categoryIds: int[],                    // all junction (main + sub)
  kitchenStationId: int?,
  kitchenStationName: string?,
  isSetMenu: bool,
  isStockable: bool,
  isAvailable: bool,                     // computed: IsActive AND (!IsStockable OR ItemStock.IsAvailable)

  // Pricing — theo Pricing Spec
  rawPrice: decimal,                     // PriceEntry.Price
  isVatIncluded: bool,                   // PriceEntry.IsVatIncluded
  vatPercent: decimal,                   // Item.VatPercent
  basePrice: decimal,                    // pre-VAT pre-SC — FE submit khi Add
  displayPrice: decimal,                 // all-in (đã VAT, KHÔNG gồm SC) — FE hiển thị

  // Set menu spec (chỉ khi isSetMenu=true)
  setMenu: GetMenu.Response.SetMenuSpec?
}

GetMenu.Response.SetMenuSpec {
  mainComponents: GetMenu.Response.SetMenuMainComponent[],    // các món thành phần
  choiceCategories: GetMenu.Response.ChoiceCategorySpec[]
}

GetMenu.Response.SetMenuMainComponent {
  itemId: int,
  itemName: string,
  quantity: decimal,
  isFixed: bool,                          // true = bắt buộc, false = optional (default tick)
  uomCode: string,
  uomName: string
}

GetMenu.Response.ChoiceCategorySpec {
  choiceCategoryId: int,
  name: string,
  minChoice: smallint,
  maxChoice: smallint?,
  displayOrder: smallint,
  modifiers: GetMenu.Response.ModifierSpec[]
}

GetMenu.Response.ModifierSpec {
  modifierId: int,                        // = Item.Id (modifier IS an item, per Glossary §3.9)
  itemId: int,
  name: string,
  extraPrice: decimal,                    // pre-VAT
  minPerModifier: smallint,
  maxPerModifier: smallint?,
  displayOrder: smallint
}
```

### Logic

```
1. Load Table → AreaId, Area
2. Resolve visible Categories:
     SELECT DISTINCT c.Id, c.Code, c.Name, c.ParentId, c.Path, c.DisplayOrder
     FROM Category c
     JOIN AreaMenuCategory amc ON c.Path LIKE amc.CategoryPath || '%'
     WHERE amc.AreaId = X
3. Load Items có:
     a. Belongs to a visible category (ItemCategory)
     b. IsActive = true
     c. Has resolved price in active PriceTable
4. Resolve price per Item (Pricing Spec §13 algorithm):
     - Most-specific-wins variant
     - Filter by (Time, Day, Area) match
     - JOIN PriceEntry
5. Compute BasePrice + DisplayPrice per Item (Pricing Spec §3.4)
6. For each SET_MENU item:
     - Load SetMenuMainComponent + Item ref
     - Load SetMenuChoiceCategory + ChoiceCategory + Modifier list
7. Resolve isAvailable:
     - IsActive
     - IF IsStockable: check ItemStock.IsAvailable (latest snapshot)
     - ELSE: true
8. Compute itemCount per Category (for UI badge)
9. Build category tree (parent-child)
10. Return assembled DTO
```

**Filter visibility per Glossary §3.5.1**:
```
Item visible nếu:
  - IsActive = true
  - Category (qua ItemCategory) ∈ visible categories
  - Có price trong active PriceTable
  - isAvailable = true (qua ItemStock check)
```

**Performance**:
- 1 query CTE giống Pricing Spec §13.1 (Postgres) cho item + price resolution
- 1 query separate cho set menu spec (chỉ items có isSetMenu)
- 1 query separate cho category tree

Total ~3-4 queries. Response có thể lớn (~100 items × ~500B = 50KB) — chấp nhận được cho menu load 1 lần.

**Cache hint**: `Cache-Control: no-cache` (vì polling pair với version).

**Permissions**: `RequireAuthorization` (login đủ).

---

## 6. GET /api/sync/versions?scopes=MENU,PRICING

Đã spec ở `RPOM_Versioning_Strategy.md`. Không spec lại.

FE pattern:
```typescript
useDomainVersion(["MENU", "PRICING"], () => menu.reload(), 30_000);
```

---

## 7. Permissions Catalog (cần seed)

| Permission | Áp dụng cho endpoint |
|---|---|
| `Permissions.CashierFloorPlan` (`floor_plan:view_cashier`) | #1 |
| `Permissions.CashierViewTicket` (`ticket:view_cashier`) | #3, #4 |
| `Permissions.CashierViewMenu` (`menu:view_cashier`) | #5 |

(Versioning sync endpoint `RequireAuthorization` đủ — không cần permission cụ thể)

---

## 8. Error Cases

| Endpoint | Error code | HTTP | Message |
|---|---|---|---|
| #1 | `Counter.NotFound` | 404 | "Quầy không tồn tại" |
| #1 | `Counter.NotAccessible` | 403 | "Bạn không có quyền truy cập quầy này" (nếu Counter ID khác Cashier shift counter) |
| #3 | `Table.NotFound` | 404 | "Bàn không tồn tại" |
| #4 | `Ticket.NotFound` | 404 | "Phiếu không tồn tại" |
| #4 | `Ticket.NotAccessible` | 403 | "Bạn không có quyền xem phiếu này" (nếu khác Counter) |
| #5 | `Table.NotFound` | 404 | — |
| #5 | `Menu.NoActivePriceTable` | 409 | "Chưa có bảng giá hoạt động — gọi Owner" |

---

## 9. Test Cases

### #1 GetFloorPlan
- TC-F1: Counter có 3 areas × 5 tables, 2 tables OCCUPIED → response đúng cấu trúc + status đúng
- TC-F2: Table có 2 open tickets (chia bill) → `openTicketCount=2`, `latestTicket` là cái mới nhất
- TC-F3: Table có reservation BOOKED trong hold window → `upcomingReservation` non-null
- TC-F4: Table có Order DRAFT với 1+ CartItem → `hasUnsentItems=true`

### #3 GetTicketsOnTable
- TC-T1: Bàn có 1 OPEN ticket → 1 row trả về
- TC-T2: Bàn AVAILABLE → empty list
- TC-T3: Bàn có CLOSED ticket → KHÔNG trả về (chỉ OPEN)
- TC-T4: Ticket có Σ paidAmount = totalAmount → `remainingAmount = 0`

### #4 GetTicketDetails
- TC-D1: Ticket vừa open, chưa add món → `itemDetails=[]`, `orderedItems=[]`, `orderingItems=[]`
- TC-D2: Ticket có Order DRAFT + 3 CartItem → `orderingItems` có 3 row, mỗi row computed đầy đủ
- TC-D3: Ticket có 2 Order đã SENT + 5 OrderItem → `orderedItems` có 2 batch, items grouped đúng
- TC-D4: Ticket có TicketItemSum aggregated (5 OrderItem → 3 bucket) → `itemDetails` có 3 row
- TC-D5: SET_MENU item → `components` có MAIN_COMPONENT + MODIFIER

### #5 GetMenu
- TC-M1: Area có AreaMenuCategory junction cover Category A → items thuộc A + descendants
- TC-M2: Item không có PriceEntry trong active PriceTable → KHÔNG xuất hiện
- TC-M3: Item.IsActive=false → KHÔNG xuất hiện
- TC-M4: Item IsStockable=true + ItemStock.IsAvailable=false → `isAvailable=false` (still xuất hiện cho cashier)
- TC-M5: Set menu item → response có `setMenu.mainComponents` + `setMenu.choiceCategories`
- TC-M6: PriceEntry IsVatIncluded=true, Price=55k, VAT 10% → `basePrice=50000`, `displayPrice=55000`
- TC-M7: PriceEntry IsVatIncluded=false, Price=50k, VAT 10% → `basePrice=50000`, `displayPrice=55000`
- TC-M8: Area.ServiceChargePercent=10 → `serviceChargePercent=10` trong response root

---

## 10. Implementation Plan

### Phase 1 — Pricing/Billing schema migrate (foundation)
1. Migration: Area +2 cột, Ticket +4 cột, CartItem +7 cột, OrderItem +11 cột, **`RoundingConfig` table** (14 row seed)
2. Domain entities + EF config update
3. `Money.cs` helper + `IRoundingConfig` (IMemoryCache TTL 5 phút) + `UpdateRoundingConfigHandler` (bump `VersionScopes.Config` + invalidate cache)
4. `TicketRecomputeService` + `CartRecomputeService` (theo Pricing Spec §4)
5. `RefreshPaymentTotalsService` (chỉ refresh `PaidAmount/RefundAmount` từ `TicketPaymentDetail`)
6. Unit tests cho 10 test case ở Pricing Spec §7

### Phase 2 — Read APIs (5 endpoints — versioning đã sẵn)
6. `GetFloorPlanQuery` + endpoint
7. `GetTicketsOnTableQuery` + endpoint
8. `GetTicketDetailsQuery` + endpoint (5 sub-queries)
9. `GetMenuQuery` + endpoint (port Pricing Spec §13 CTE)
10. Smoke test 4 endpoint với seed data

### Phase 3 — FE wiring (defer — sau khi BE ready)
11. `cashierApi.ts` — 5 endpoint
12. `WinCashierFloorPlan` window với polling `FLOOR_PLAN` 3s
13. `WinCashierTicket` window với 4 tabs (Detail, Ordered, Ordering, Payment)
14. `WinCashierMenu` panel với polling `MENU+PRICING` 30s

---

## 11. Out of Scope (defer v2+)

- Multi-area floor plan zoom/drag-drop
- Floor plan visual editor cho Owner
- Per-row UpdatedAt polling cho Ticket Detail (v1 manual refresh nếu cần)
- Reservation list trong floor plan (chỉ show upcoming, không edit ở đây)
- Bill print preview
