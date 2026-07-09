# RPOM Pricing & Billing — Field Spec (LOCKED)

> **Status:** ✅ Implemented — feature present in source code (verified 2026-07-03). Dated design record; source code is the current truth.

**Version:** v1
**Date:** 2026-06-06
**Scope:** Cashier subsystem — pricing fields, VAT/SC/Discount computation, recompute pipeline. Based on F2 cherry-pick + RPOM scope simplification.

---

## 1. Locked Decisions

| # | Decision | Rationale |
|---|---|---|
| 1 | `Area.ServiceChargePercent` (decimal 5,2) — per-Area config | Glossary §3.11; no time-window/day-of-week (drop F2 RESSERVICECHARGE complexity) |
| 2 | `Area.ServiceChargeVatPercent` (decimal 5,2) — per-Area config | SC chịu VAT riêng (tách khỏi VAT của item) |
| 3 | `Ticket.ServiceChargePercent`, `Ticket.ServiceChargeVatPercent` snapshot từ Area lúc Open | Audit-immutable; transfer table → recompute snapshot mới |
| 4 | Discount **1 cấp**: Line + Ticket cùng compute, cái lớn thắng, cái thua zero | Đơn giản hơn F2 `S_DISCOUNTTOWLEVEL=1` (cộng dồn) |
| 5 | SC tính trên `LineSubtotal gốc` (option a), KHÔNG tính trên `Subtotal − Discount` | Khớp F2 default `B_ServiceChargeAfterDiscount=0` |
| 6 | `UnitPrice` lưu **pre-VAT, pre-SC** (cách F2 `RTKI_PRICE` thực sự) | Storage clean, no IsVatIncluded flag downstream |
| 7 | Rounding precision config qua `RoundingConfig` table (14 keys seeded). Default: VAT + LineTotal + TotalAmount round 0 chữ số TP (VND nguyên); Subtotal/SC/Discount giữ 2 chữ số TP | Owner đổi 1 row → recompute lần sau dùng precision mới |
| 8 | `Ticket.RoundingAdjustment` lưu sai số làm tròn | Khớp F2 `RETK_ROUND`; in dòng "Làm tròn ±X" trên bill |
| 9 | Recompute **eager** trong cùng transaction handler | Capstone single-tenant; recompute ~1ms với <20 lines/ticket |
| 10 | `Subtotal = gross` — chưa giảm giá, chưa SC, chưa VAT (convention A) | Khớp F2 và bill VN truyền thống |

### Cherry-pick from F2 (KEEP)
- `fn_RES_Round(money, key)` precision-config pattern — port thành `RoundingConfig` table + `IRoundingConfig.GetDigits(keyCode)` helper
- 3-step recompute (per-line → bucket → header) — RPOM split thành 2 C# service: `CartRecomputeService` + `TicketRecomputeService`
- Snapshot 14 cột giá trên line item (audit-immutable)
- `RoundingAdjustment` cột riêng minh bạch

### Hardcoded Configs (RPOM v1 không có config table — sửa code khi cần đổi)

Tương ứng config keys của F2 trong `RESCONFIGVALUE` — RPOM hardcode trong C# helper `Money.cs` + recompute service:

| Quy tắc | RPOM v1 | F2 tương đương |
|---|---|---|
| **Discount order** — Service Charge tính trước hay sau Discount | **SC trên LineSubtotal GỐC** (trước Discount) | `B_ServiceChargeAfterDiscount = 0` |
| **Discount order** — Line Discount tính trước hay sau SC | **Line Discount trên LineSubtotal GỐC** (không nhân với SC) | `B_DiscountItemAfterServicesCharge = 0` |
| **Discount order** — Ticket Discount tính trước hay sau SC | **Ticket Discount trên LineSubtotal GỐC** (không cộng SC vào base) | `B_DiscountTicketAfterServicesCharge = 0` |
| **Discount mode** — 1 cấp hay 2 cấp | **1 cấp** (cái lớn thắng, cái thua zero) | `S_DISCOUNTTOWLEVEL = 0` |
| **VAT của SC** — dùng VAT% items hay VAT% riêng | **VAT% riêng** (`Area.ServiceChargeVatPercent` snapshot vào Ticket) | `RETK_VATPERSERVICE` |
| **Price includes VAT** — cấp config | **Per-PriceEntry** (`PriceEntry.IsVatIncluded`); normalize tại GetMenu | `SP_ISVATINCLUDE` |
| **Price includes SC** — cấp config | **KHÔNG** — giá luôn pre-SC | `SP_ISSVC = 0` luôn |
| **Round VAT 2024 rebalance** | **KHÔNG** (RPOM skip Step 10 rebalance; sai số → `RoundingAdjustment` cấp Ticket) | `B_RoundVAT2024` — không port |
| **Recompute mode** | **Eager** (trong cùng transaction handler) | F2 lazy — RPOM bỏ |

### Rounding Configs — qua table `RoundingConfig` (Owner cấu hình được)

Bê pattern F2 `RESCONFIGVALUE` về RPOM. Đơn giản hơn (chỉ rounding, không lẫn logic config).

#### Schema

```sql
CREATE TABLE RoundingConfig (
  KeyCode     varchar(50)   NOT NULL PRIMARY KEY,
  Digits      smallint      NOT NULL,           -- 0 = round VND nguyên, 2 = round 2 chữ số TP
  Description nvarchar(200) NULL,
  CreatedAt   timestamp(3)  NOT NULL DEFAULT now(),
  UpdatedAt   timestamp(3)  NOT NULL DEFAULT now()
);
```

Mode: **NEAREST half-away-from-zero** (`MidpointRounding.AwayFromZero`) — hardcode, KHÔNG config. Nếu sau cần UP/DOWN → thêm cột `Mode` (defer v2).

#### Seeded keys (14 key — port từ F2 `I_ROUND*` đã verify)

| KeyCode | Digits | Áp dụng cho field |
|---|---|---|
| `I_ROUNDPRICEDETAIL` | 2 | `GetMenu.Response.MenuItem.BasePrice` |
| `I_ROUNDMENUDISPLAY` | 0 | `GetMenu.Response.MenuItem.DisplayPrice` |
| `I_ROUNDLINESUBTOTAL` | 2 | `CartItem.LineSubtotal`, `OrderItem.LineSubtotal` |
| `I_ROUNDLINEDISCOUNT` | 2 | `OrderItem.LineDiscountAmount`, `TicketDiscountAmount` |
| `I_ROUNDLINESC` | 2 | `*.ServiceChargeAmount` (line level) |
| `I_ROUNDLINEVATITEM` | 0 | `*.VatItemAmount` (VND nguyên) |
| `I_ROUNDLINEVATSC` | 0 | `*.VatScAmount` (VND nguyên) |
| `I_ROUNDLINETOTAL` | 0 | `*.LineTotal` (VND nguyên) |
| `I_ROUNDTICKETSUBTOTAL` | 2 | `Ticket.Subtotal` |
| `I_ROUNDTICKETDISCOUNT` | 2 | `Ticket.DiscountAmount` |
| `I_ROUNDTICKETSC` | 2 | `Ticket.ServiceChargeAmount` |
| `I_ROUNDTICKETVAT` | 0 | `Ticket.VatAmount` (VND nguyên) |
| `I_ROUNDTICKETTOTAL` | 0 | `Ticket.TotalAmount` (VND nguyên) |
| `I_ROUNDTICKETADJUST` | 2 | `Ticket.RoundingAdjustment` |

→ Owner đổi 1 row → recompute lần sau sẽ dùng precision mới. Bump scope `CONFIG` để FE biết refetch.

#### C# helper

```csharp
// Rpom.Application/Common/Money.cs
public interface IRoundingConfig
{
    /// <summary>
    /// Load all 14 keys vào IMemoryCache với TTL 5 phút.
    /// Read mỗi call qua TryGet — không hit DB nếu cache hot.
    /// </summary>
    int GetDigits(string keyCode);
}

public static class Money
{
    public static decimal Round(decimal value, IRoundingConfig config, string keyCode)
    {
        var digits = config.GetDigits(keyCode);
        return Math.Round(value, digits, MidpointRounding.AwayFromZero);
    }
}
```

#### Usage in RecomputeService

```csharp
public class TicketRecomputeService(IDbContext db, IRoundingConfig rc)
{
    public async Task RecomputeAsync(long ticketId, CancellationToken ct)
    {
        foreach (var o in orderItems)
        {
            o.LineSubtotal = Money.Round(
                o.Quantity * (o.UnitPrice + o.ChoicePricePerUnit),
                rc, "I_ROUNDLINESUBTOTAL");

            o.ServiceChargeAmount = Money.Round(
                o.LineSubtotal * o.ServiceChargePercent / 100m,
                rc, "I_ROUNDLINESC");

            o.VatItemAmount = Money.Round(
                (o.LineSubtotal - o.TotalDiscountAmount) * o.VatPercent / 100m,
                rc, "I_ROUNDLINEVATITEM");

            // ...
        }
    }
}
```

#### Trigger bump CONFIG scope

Khi Owner update `RoundingConfig` row → handler bump `VersionScopes.Config`. FE polling sẽ thấy đổi → reload menu / floor plan (vì giá hiển thị có thể đổi).

#### Cache invalidation

`IRoundingConfig` implementation đăng ký event listener:
```
OnConfigUpdated(keyCode) → MemoryCache.Remove(keyCode)
```

Trigger từ `UpdateRoundingConfig` handler (cùng transaction với SaveChanges).

#### Admin UI (defer Phase 2)

`WinRoundingConfig` window — list 14 row, inline edit Digits. Owner-only permission `Permissions.UpdateRoundingConfig`.

### Drop from F2 (out of RPOM v1 scope)
- Multi-currency (`RTKI_BASEPRICE`, `RTKI_CURRENCYRATE`, `CUR_AUTOID`)
- Excise tax (`RTKI_EXCISEPER`, `RTKI_EXCISE`)
- 3 cấu hình order cờ (`B_ServiceChargeAfterDiscount`, `B_DiscountItemAfterServicesCharge`, `B_DiscountTicketAfterServicesCharge`)
- Time-window/day-of-week SC config
- VIP card, customer-group discount, extra-condition function callback
- MAXQTY/MAXQTYDAY discount cap
- Lazy recompute pattern (lazy invariant check)
- 50-slot pivot (`PUBSALEPRICEDETAIL.clPrice1..50`) — RPOM dùng normalized PriceEntry

---

## 2. Schema Delta

### 2.1 Area (add 2 columns)

```sql
ALTER TABLE Area ADD ServiceChargePercent    decimal(5,2) NOT NULL DEFAULT 0;
ALTER TABLE Area ADD ServiceChargeVatPercent decimal(5,2) NOT NULL DEFAULT 0;
```

### 2.2 Ticket (add 4 columns)

```sql
ALTER TABLE Ticket ADD ServiceChargeVatPercent decimal(5,2)  NOT NULL DEFAULT 0;
ALTER TABLE Ticket ADD LineDiscountTotal       decimal(18,2) NOT NULL DEFAULT 0;
ALTER TABLE Ticket ADD TicketDiscountTotal     decimal(18,2) NOT NULL DEFAULT 0;
ALTER TABLE Ticket ADD RoundingAdjustment      decimal(18,2) NOT NULL DEFAULT 0;
```

(Giữ nguyên: `ServiceChargePercent`, `ServiceChargeAmount`, `DiscountPercent`, `DiscountAmount`, `Subtotal`, `VatAmount`, `TotalAmount`, `PaidAmount`)

### 2.3 CartItem (add 7 columns)

```sql
ALTER TABLE CartItem ADD VatPercent              decimal(5,2)  NOT NULL DEFAULT 0;
ALTER TABLE CartItem ADD ServiceChargePercent    decimal(5,2)  NOT NULL DEFAULT 0;
ALTER TABLE CartItem ADD ServiceChargeVatPercent decimal(5,2)  NOT NULL DEFAULT 0;
ALTER TABLE CartItem ADD ServiceChargeAmount     decimal(18,2) NOT NULL DEFAULT 0;
ALTER TABLE CartItem ADD VatItemAmount           decimal(18,2) NOT NULL DEFAULT 0;
ALTER TABLE CartItem ADD VatScAmount             decimal(18,2) NOT NULL DEFAULT 0;
ALTER TABLE CartItem ADD VatAmount               decimal(18,2) NOT NULL DEFAULT 0;
-- LineTotal đã có (rename từ existing nếu khác)
```

### 2.4 OrderItem (add 11 columns)

```sql
ALTER TABLE OrderItem ADD UnitPrice               decimal(18,2) NOT NULL DEFAULT 0;
ALTER TABLE OrderItem ADD ChoicePricePerUnit      decimal(18,2) NOT NULL DEFAULT 0;
ALTER TABLE OrderItem ADD VatPercent              decimal(5,2)  NOT NULL DEFAULT 0;
ALTER TABLE OrderItem ADD ServiceChargePercent    decimal(5,2)  NOT NULL DEFAULT 0;
ALTER TABLE OrderItem ADD ServiceChargeVatPercent decimal(5,2)  NOT NULL DEFAULT 0;
ALTER TABLE OrderItem ADD LineSubtotal            decimal(18,2) NOT NULL DEFAULT 0;
ALTER TABLE OrderItem ADD LineDiscountPercent     decimal(5,2)  NOT NULL DEFAULT 0;
ALTER TABLE OrderItem ADD LineDiscountAmount      decimal(18,2) NOT NULL DEFAULT 0;
ALTER TABLE OrderItem ADD TicketDiscountPercent   decimal(5,2)  NOT NULL DEFAULT 0;
ALTER TABLE OrderItem ADD TicketDiscountAmount    decimal(18,2) NOT NULL DEFAULT 0;
ALTER TABLE OrderItem ADD TotalDiscountAmount     decimal(18,2) NOT NULL DEFAULT 0;
ALTER TABLE OrderItem ADD ServiceChargeAmount     decimal(18,2) NOT NULL DEFAULT 0;
ALTER TABLE OrderItem ADD VatItemAmount           decimal(18,2) NOT NULL DEFAULT 0;
ALTER TABLE OrderItem ADD VatScAmount             decimal(18,2) NOT NULL DEFAULT 0;
ALTER TABLE OrderItem ADD VatAmount               decimal(18,2) NOT NULL DEFAULT 0;
ALTER TABLE OrderItem ADD LineTotal               decimal(18,2) NOT NULL DEFAULT 0;
```

### 2.5 TicketItemSum (bucket — align dimensions)

Bucket dimension (GROUP BY):
```
TicketId, ItemId, UomId, UnitPrice, ChoicePricePerUnit,
LineDiscountPercent, TicketDiscountPercent,
VatPercent, ServiceChargePercent, ServiceChargeVatPercent
```

Aggregate fields:
```
TotalQuantity decimal(22,3)
TotalLineSubtotal, TotalDiscount, TotalServiceCharge, TotalVat, TotalAmount  decimal(22,2)
MaxOrderItemId, DisplayOrder
```

---

## 3. Field-by-field Definitions

### 3.1 Area (master config)

| Field | Type | Input | Vai trò |
|---|---|---|---|
| `ServiceChargePercent` | decimal(5,2) | Owner WinArea form | SC% áp lên ticket khi order ở khu này |
| `ServiceChargeVatPercent` | decimal(5,2) | Owner WinArea form | VAT% áp lên ServiceChargeAmount |

### 3.2 Item (master config — không đổi)

| Field | Type | Vai trò |
|---|---|---|
| `VatPercent` | decimal(5,2) | VAT% mặc định của item |

### 3.3 PriceEntry (không đổi)

| Field | Type | Vai trò |
|---|---|---|
| `Price` | decimal(18,2) | Số Owner gõ — có thể all-in (đã VAT) hoặc pre-VAT |
| `IsVatIncluded` | bool | Cờ: `Price` có gồm VAT hay chưa |

### 3.4 GetMenu.Response.MenuItem (GetMenu API response)

API: `GET /api/cashier/menu?tableId=<id>` (chi tiết spec API ở doc khác)

| Field | Type | Cách tính |
|---|---|---|
| `ItemId, Code, Name, Description, ImageUrl, BaseUomId, UomCode, UomName, CategoryIds, KitchenStationId, IsSetMenu, IsStockable, IsAvailable` | (lookup) | `Item.*`, `Uom.*`, `ItemCategory.*` |
| `RawPrice` | decimal(18,2) | `PriceEntry.Price` (debug/audit) |
| `IsVatIncluded` | bool | `PriceEntry.IsVatIncluded` (debug) |
| `VatPercent` | decimal(5,2) | `Item.VatPercent` |
| `ServiceChargePercent` | decimal(5,2) | `Area.ServiceChargePercent` (resolve qua Table.AreaId) |
| `ServiceChargeVatPercent` | decimal(5,2) | `Area.ServiceChargeVatPercent` |
| **`BasePrice`** | decimal(18,2) | **Pre-VAT, pre-SC**:<br>`IF IsVatIncluded → Money.Round(Price / (1 + VatPercent/100), "I_ROUNDPRICEDETAIL")`<br>`ELSE → Price` |
| **`DisplayPrice`** | decimal(18,2) | **All-in (đã VAT, KHÔNG gồm SC)**:<br>`IF IsVatIncluded → Price`<br>`ELSE → Money.Round(Price × (1 + VatPercent/100), "I_ROUNDMENUDISPLAY")` |

**FE convention**:
- Hiển thị `DisplayPrice` trên menu UI (số khách thấy).
- Khi user Add → FE submit `BasePrice` cho BE.

### 3.5 CartItem

| Field | Type | Input/Compute | Cách tính |
|---|---|---|---|
| `OrderId, ItemId, ItemCode, ItemName, UomId, UomCode, UomName, Notes` | — | snapshot từ Item/Uom + FE | — |
| `Quantity` | decimal(18,3) | FE submit | — |
| `UnitPrice` | decimal(18,2) | FE submit | **Pre-VAT, pre-SC** (= `GetMenu.Response.MenuItem.BasePrice`). BE verify khớp resolved; lệch > 1 VND → 400 |
| `ChoicePricePerUnit` | decimal(18,2) | BE compute | `Σ CartItemDetail.ExtraPrice` per unit |
| `VatPercent` | decimal(5,2) | BE snapshot | `Item.VatPercent` lúc add |
| `ServiceChargePercent` | decimal(5,2) | BE snapshot | `Ticket.ServiceChargePercent` (= `Area.ServiceChargePercent` lúc open) |
| `ServiceChargeVatPercent` | decimal(5,2) | BE snapshot | `Ticket.ServiceChargeVatPercent` |
| `LineSubtotal` | decimal(18,2) | BE compute | `Money.Round(Quantity × (UnitPrice + ChoicePricePerUnit), "I_ROUNDLINESUBTOTAL")` |
| `ServiceChargeAmount` | decimal(18,2) | BE compute | `Money.Round(LineSubtotal × ServiceChargePercent / 100, "I_ROUNDLINESC")` |
| `VatItemAmount` | decimal(18,2) | BE compute | `Money.Round(LineSubtotal × VatPercent / 100, "I_ROUNDLINEVATITEM")` |
| `VatScAmount` | decimal(18,2) | BE compute | `Money.Round(ServiceChargeAmount × ServiceChargeVatPercent / 100, "I_ROUNDLINEVATSC")` |
| `VatAmount` | decimal(18,2) | BE compute | `VatItemAmount + VatScAmount` |
| `LineTotal` | decimal(18,2) | BE compute | `Money.Round(LineSubtotal + ServiceChargeAmount + VatAmount, "I_ROUNDLINETOTAL")` (all-in, đã VAT + SC) |

**KHÔNG có**: `LineDiscountPercent/Amount`, `TicketDiscountPercent/Amount`, `TotalDiscountAmount` — cart giai đoạn DRAFT không apply discount.

### 3.6 CartItemDetail (set menu component / modifier)

| Field | Type | Cách tính |
|---|---|---|
| `CartItemId, ChoiceCategoryId, ItemId, ItemName, ComponentType, Quantity, Notes` | — | snapshot |
| `ExtraPrice` | decimal(18,2) | snapshot từ `Modifier.ExtraPrice` lúc add (pre-VAT, per unit) |

### 3.7 Ticket (header)

| Field | Type | Input/Compute | Cách tính |
|---|---|---|---|
| `TableId, AreaId, CounterId, Status, OpenedAt` | — | open handler | — |
| `ServiceChargePercent` | decimal(5,2) | BE snapshot lúc open | `Area.ServiceChargePercent` |
| `ServiceChargeVatPercent` | decimal(5,2) | BE snapshot lúc open | `Area.ServiceChargeVatPercent` |
| `DiscountPolicyId` | int FK | Cashier chọn / auto-apply | — |
| `DiscountPercent` | decimal(5,2) | Cashier nhập / policy | Ticket-level discount % |
| `Subtotal` | decimal(18,2) | BE compute | `Money.Round(Σ OrderItem.LineSubtotal, "I_ROUNDTICKETSUBTOTAL")` (Status≠CANCELLED, Quantity≠0) — **gross trước Discount/SC/VAT** |
| `LineDiscountTotal` | decimal(18,2) | BE compute | `Money.Round(Σ OrderItem.LineDiscountAmount, "I_ROUNDTICKETDISCOUNT")` |
| `TicketDiscountTotal` | decimal(18,2) | BE compute | `Money.Round(Σ OrderItem.TicketDiscountAmount, "I_ROUNDTICKETDISCOUNT")` |
| `DiscountAmount` | decimal(18,2) | BE compute | `LineDiscountTotal + TicketDiscountTotal` |
| `ServiceChargeAmount` | decimal(18,2) | BE compute | `Money.Round(Σ OrderItem.ServiceChargeAmount, "I_ROUNDTICKETSC")` |
| `VatAmount` | decimal(18,2) | BE compute | `Money.Round(Σ OrderItem.VatAmount, "I_ROUNDTICKETVAT")` |
| `TotalAmount` | decimal(18,2) | BE compute | `Money.Round(Σ OrderItem.LineTotal, "I_ROUNDTICKETTOTAL")` |
| `RoundingAdjustment` | decimal(18,2) | BE compute | `Money.Round(TotalAmount − (Subtotal − DiscountAmount + ServiceChargeAmount + VatAmount), "I_ROUNDTICKETADJUST")` |
| `PaidAmount` | decimal(18,2) | BE compute | `Σ TicketPaymentDetail.Amount WHERE Status=SUCCESS` |
| `RefundAmount` | decimal(18,2) | BE compute | `MAX(0, PaidAmount − TotalAmount)` |
| `Version` | int | EF auto | Optimistic concurrency |

### 3.8 Order (batch gửi bếp)

Không lưu giá. Container cho CartItem (DRAFT) / OrderItem (SENT).

### 3.9 OrderItem (line đã gửi bếp)

| Field | Type | Input/Compute | Cách tính |
|---|---|---|---|
| `OrderId, TicketId, ItemId, ItemCode, ItemName, UomId, UomCode, UomName` | snapshot | từ CartItem | Audit-immutable |
| `Quantity` | decimal(18,3) | snapshot từ CartItem | — |
| `UnitPrice` | decimal(18,2) | snapshot từ CartItem | **Pre-VAT, pre-SC** |
| `ChoicePricePerUnit` | decimal(18,2) | snapshot từ CartItem | Pre-VAT |
| `VatPercent` | decimal(5,2) | snapshot từ CartItem | — |
| `ServiceChargePercent` | decimal(5,2) | snapshot từ Ticket | — |
| `ServiceChargeVatPercent` | decimal(5,2) | snapshot từ Ticket | — |
| `LineSubtotal` | decimal(18,2) | BE compute | `Money.Round(Quantity × (UnitPrice + ChoicePricePerUnit), "I_ROUNDLINESUBTOTAL")` — **gross line** |
| `LineDiscountPercent` | decimal(5,2) | Set bởi ApplyDiscount handler | % match từ policy item/category |
| `TicketDiscountPercent` | decimal(5,2) | Re-snapshot từ Ticket mỗi recompute | `Ticket.DiscountPercent` (refresh đầu loop để cập nhật khi cashier đổi) |
| `LineDiscountAmount` | decimal(18,2) | BE compute (1-cấp) | xem §4 Step 3 |
| `TicketDiscountAmount` | decimal(18,2) | BE compute (1-cấp) | xem §4 Step 3 |
| `TotalDiscountAmount` | decimal(18,2) | BE compute | `LineDiscountAmount + TicketDiscountAmount` |
| `ServiceChargeAmount` | decimal(18,2) | BE compute | `Money.Round(LineSubtotal × ServiceChargePercent / 100, "I_ROUNDLINESC")` |
| `VatItemAmount` | decimal(18,2) | BE compute | `Money.Round((LineSubtotal − TotalDiscountAmount) × VatPercent / 100, "I_ROUNDLINEVATITEM")` |
| `VatScAmount` | decimal(18,2) | BE compute | `Money.Round(ServiceChargeAmount × ServiceChargeVatPercent / 100, "I_ROUNDLINEVATSC")` |
| `VatAmount` | decimal(18,2) | BE compute | `VatItemAmount + VatScAmount` |
| `LineTotal` | decimal(18,2) | BE compute | `Money.Round(LineSubtotal − TotalDiscountAmount + ServiceChargeAmount + VatAmount, "I_ROUNDLINETOTAL")` |
| `Status, KitchenStationId, OriginalOrderItemId, Version, SentAt` | — | — | — |

### 3.10 OrderItemDetail (set menu component sent)

| Field | Type | Cách tính |
|---|---|---|
| `OrderItemId, ItemId, ItemName, Quantity, ComponentType, Notes` | snapshot từ CartItemDetail | — |
| `ExtraPrice` | decimal(18,2) | snapshot (pre-VAT, per unit) |

### 3.11 TicketItemSum (bucket aggregate)

Bucket dimension (UNIQUE):
```
TicketId, ItemId, UomId, UnitPrice, ChoicePricePerUnit,
LineDiscountPercent, TicketDiscountPercent,
VatPercent, ServiceChargePercent, ServiceChargeVatPercent
```

Aggregate:
```
TotalQuantity         = Σ OrderItem.Quantity
TotalLineSubtotal     = Σ OrderItem.LineSubtotal
TotalDiscount         = Σ OrderItem.TotalDiscountAmount
TotalServiceCharge    = Σ OrderItem.ServiceChargeAmount
TotalVat              = Σ OrderItem.VatAmount
TotalAmount           = Σ OrderItem.LineTotal
MaxOrderItemId        = MAX(OrderItem.Id)
DisplayOrder          = ROW_NUMBER() OVER (PARTITION BY TicketId ORDER BY MIN(OrderItem.SentAt))
```

DELETE-INSERT pattern mỗi recompute. Source of truth là `OrderItem`; `TicketItemSum` là view tổng hợp cho bill display.

---

## 4. Recompute Algorithm

### 4.1 Discount 1-cấp resolution

```
LineDiscountAmount_raw   = LineSubtotal × LineDiscountPercent / 100
TicketDiscountAmount_raw = LineSubtotal × TicketDiscountPercent / 100

IF |LineDiscountAmount_raw| >= |TicketDiscountAmount_raw|:
    LineDiscountAmount   = Money.Round(LineDiscountAmount_raw, "I_ROUNDLINEDISCOUNT")
    TicketDiscountAmount = 0
ELSE:
    LineDiscountAmount   = 0
    TicketDiscountAmount = Money.Round(TicketDiscountAmount_raw, "I_ROUNDLINEDISCOUNT")

TotalDiscountAmount = LineDiscountAmount + TicketDiscountAmount
```

### 4.2 TicketRecomputeService (eager, in-transaction)

```csharp
public class TicketRecomputeService(IDbContext db, IRoundingConfig rc, IDateTimeProvider clock)
{
    public async Task RecomputeAsync(long ticketId, CancellationToken ct)
    {
        var ticket = await db.Tickets
            .Include(t => t.OrderItems.Where(o => o.Status != "CANCELLED" && o.Quantity != 0))
            .FirstAsync(t => t.Id == ticketId, ct);

        foreach (var o in ticket.OrderItems)
        {
            // Step 0 — Re-snapshot từ Ticket header (catch cashier vừa đổi Ticket.DiscountPercent)
            o.TicketDiscountPercent   = ticket.DiscountPercent;
            o.ServiceChargePercent    = ticket.ServiceChargePercent;
            o.ServiceChargeVatPercent = ticket.ServiceChargeVatPercent;

            // Step 1 — Gross line
            o.LineSubtotal = Money.Round(
                o.Quantity * (o.UnitPrice + o.ChoicePricePerUnit),
                rc, "I_ROUNDLINESUBTOTAL");

            // Step 2 — Discount candidates
            var lineDiscRaw   = o.LineSubtotal * o.LineDiscountPercent / 100m;
            var ticketDiscRaw = o.LineSubtotal * o.TicketDiscountPercent / 100m;

            // Step 3 — 1-cấp: cái lớn thắng
            if (Math.Abs(lineDiscRaw) >= Math.Abs(ticketDiscRaw)) {
                o.LineDiscountAmount   = Money.Round(lineDiscRaw, rc, "I_ROUNDLINEDISCOUNT");
                o.TicketDiscountAmount = 0;
            } else {
                o.LineDiscountAmount   = 0;
                o.TicketDiscountAmount = Money.Round(ticketDiscRaw, rc, "I_ROUNDLINEDISCOUNT");
            }
            o.TotalDiscountAmount = o.LineDiscountAmount + o.TicketDiscountAmount;

            // Step 4 — Service Charge (trên LineSubtotal gốc)
            o.ServiceChargeAmount = Money.Round(
                o.LineSubtotal * o.ServiceChargePercent / 100m,
                rc, "I_ROUNDLINESC");

            // Step 5 — VAT items (sau Discount)
            o.VatItemAmount = Money.Round(
                (o.LineSubtotal - o.TotalDiscountAmount) * o.VatPercent / 100m,
                rc, "I_ROUNDLINEVATITEM");

            // Step 6 — VAT của SC
            o.VatScAmount = Money.Round(
                o.ServiceChargeAmount * o.ServiceChargeVatPercent / 100m,
                rc, "I_ROUNDLINEVATSC");

            // Step 7 — Total VAT
            o.VatAmount = o.VatItemAmount + o.VatScAmount;

            // Step 8 — Line total
            o.LineTotal = Money.Round(
                o.LineSubtotal - o.TotalDiscountAmount + o.ServiceChargeAmount + o.VatAmount,
                rc, "I_ROUNDLINETOTAL");

            o.UpdatedAt = clock.UtcNow;
        }

        // Step 9 — Rebuild TicketItemSum
        await RebuildBucketsAsync(ticketId, ct);

        // Step 10 — Rollup Ticket header
        ticket.Subtotal             = Money.Round(ticket.OrderItems.Sum(o => o.LineSubtotal),         rc, "I_ROUNDTICKETSUBTOTAL");
        ticket.LineDiscountTotal    = Money.Round(ticket.OrderItems.Sum(o => o.LineDiscountAmount),   rc, "I_ROUNDTICKETDISCOUNT");
        ticket.TicketDiscountTotal  = Money.Round(ticket.OrderItems.Sum(o => o.TicketDiscountAmount), rc, "I_ROUNDTICKETDISCOUNT");
        ticket.DiscountAmount       = ticket.LineDiscountTotal + ticket.TicketDiscountTotal;
        ticket.ServiceChargeAmount  = Money.Round(ticket.OrderItems.Sum(o => o.ServiceChargeAmount),  rc, "I_ROUNDTICKETSC");
        ticket.VatAmount            = Money.Round(ticket.OrderItems.Sum(o => o.VatAmount),            rc, "I_ROUNDTICKETVAT");
        ticket.TotalAmount          = Money.Round(ticket.OrderItems.Sum(o => o.LineTotal),            rc, "I_ROUNDTICKETTOTAL");

        ticket.RoundingAdjustment = Money.Round(
            ticket.TotalAmount - (ticket.Subtotal - ticket.DiscountAmount + ticket.ServiceChargeAmount + ticket.VatAmount),
            rc, "I_ROUNDTICKETADJUST");

        ticket.UpdatedAt = clock.UtcNow;
    }
}
```

### 4.3 CartRecomputeService (eager, in-transaction)

```csharp
public class CartRecomputeService(IDbContext db, IRoundingConfig rc, IDateTimeProvider clock)
{
    public async Task RecomputeAsync(long orderId, CancellationToken ct)
    {
        var cartItems = await db.CartItems.Where(c => c.OrderId == orderId).ToListAsync(ct);

        foreach (var c in cartItems)
        {
            c.LineSubtotal        = Money.Round(c.Quantity * (c.UnitPrice + c.ChoicePricePerUnit),     rc, "I_ROUNDLINESUBTOTAL");
            c.ServiceChargeAmount = Money.Round(c.LineSubtotal * c.ServiceChargePercent / 100m,        rc, "I_ROUNDLINESC");
            c.VatItemAmount       = Money.Round(c.LineSubtotal * c.VatPercent / 100m,                   rc, "I_ROUNDLINEVATITEM");
            c.VatScAmount         = Money.Round(c.ServiceChargeAmount * c.ServiceChargeVatPercent / 100m, rc, "I_ROUNDLINEVATSC");
            c.VatAmount           = c.VatItemAmount + c.VatScAmount;
            c.LineTotal           = Money.Round(c.LineSubtotal + c.ServiceChargeAmount + c.VatAmount,   rc, "I_ROUNDLINETOTAL");
            c.UpdatedAt           = clock.UtcNow;
        }
    }
}
```

### 4.4 Round helper

Định nghĩa duy nhất ở §1 "Rounding Configs > C# helper". KHÔNG có helper 2-arg riêng — mọi call đi qua `Money.Round(value, rc, keyCode)`.

---

## 5. Trigger Matrix

| Handler | Service nào |
|---|---|
| AddCartItem / UpdateCartItem / RemoveCartItem | `CartRecomputeService` |
| AddCartItemDetail / RemoveCartItemDetail | `CartRecomputeService` (vì `ChoicePricePerUnit` đổi) |
| **SendOrder** (Cart → OrderItem) | `TicketRecomputeService` (sau khi copy + delete cart) |
| CancelOrderItem | `TicketRecomputeService` |
| RefundOrderItem (negative qty) | `TicketRecomputeService` |
| ApplyDiscountPolicy (auto/manual) | `TicketRecomputeService` |
| UpdateTicketDiscountPercent (cashier nhập %) | `TicketRecomputeService` |
| TransferTable (đổi Area) | 1) Update `Ticket.AreaId/CounterId`. 2) Re-snapshot `Ticket.ServiceChargePercent/ServiceChargeVatPercent` từ new Area. 3) `TicketRecomputeService` — Step 0 trong loop sẽ tự propagate sang `OrderItem.ServiceChargePercent/ServiceChargeVatPercent` |
| MergeTickets / SplitTicket | `TicketRecomputeService` cho cả source + target |
| AddTicketPayment | KHÔNG recompute; chỉ `RefreshPaymentTotalsService.RefreshAsync(ticketId)` (update `PaidAmount`, `RefundAmount`) |
| **UpdateRoundingConfig** (Owner đổi precision 1 row) | KHÔNG recompute ngay (tránh recompute mọi ticket). Bump `VersionScopes.Config` + invalidate cache. Recompute lần sau (mutation kế tiếp) sẽ dùng precision mới |

---

## 6. Worked Example

**Setup**: Area VIP `ServiceChargePercent=10%, ServiceChargeVatPercent=10%`. Item Bia Tiger `VatPercent=10%, Price=55.000 (IsVatIncluded=true)`. Item Phở Bò `VatPercent=8%, Price=80.000 (IsVatIncluded=false)`. Policy: "≥ 200k giảm 5% ticket-level".

### GetMenu trả

```json
{
  "items": [
    {
      "itemId": 1, "name": "Bia Tiger",
      "rawPrice": 55000, "isVatIncluded": true,
      "vatPercent": 10, "serviceChargePercent": 10, "serviceChargeVatPercent": 10,
      "basePrice": 50000,
      "displayPrice": 55000
    },
    {
      "itemId": 2, "name": "Phở Bò",
      "rawPrice": 80000, "isVatIncluded": false,
      "vatPercent": 8, "serviceChargePercent": 10, "serviceChargeVatPercent": 10,
      "basePrice": 80000,
      "displayPrice": 86400
    }
  ]
}
```

### User add 2 Bia + 1 Phở → CartItem rows

| Field | Bia Tiger | Phở Bò |
|---|---|---|
| `UnitPrice` | 50.000 | 80.000 |
| `Quantity` | 2 | 1 |
| `VatPercent` | 10 | 8 |
| `ServiceChargePercent` | 10 | 10 |
| `ServiceChargeVatPercent` | 10 | 10 |
| `LineSubtotal` | 100.000 | 80.000 |
| `ServiceChargeAmount` | 10.000 | 8.000 |
| `VatItemAmount` | 10.000 | 6.400 |
| `VatScAmount` | 1.000 | 800 |
| `VatAmount` | 11.000 | 7.200 |
| `LineTotal` | 121.000 | 95.200 |

### Send Order → OrderItem rows (chưa apply discount)

Snapshot CartItem → OrderItem (cộng thêm 6 cột Discount = 0). Recompute giống Cart (vì discount = 0).

### ApplyDiscountPolicy ("≥ 200k giảm 5%")

```
Ticket.Subtotal = 100k + 80k = 180k < 200k → KHÔNG match
```

→ Không apply ticket-level. Bill final:

| Ticket field | Giá trị |
|---|---|
| `Subtotal` | 180.000 |
| `DiscountAmount` | 0 |
| `ServiceChargeAmount` | 18.000 |
| `VatAmount` | 18.200 |
| `TotalAmount` | 216.200 |
| `RoundingAdjustment` | 0 |

### Bill in ra cho khách

```
Bia Tiger × 2          110.000     (= 2 × 55.000 displayPrice)
Phở Bò × 1              86.400     (= 1 × 86.400 displayPrice)
─────────────────────────────────
Tiền hàng (Subtotal)   180.000
Phí phục vụ (10%)       18.000
VAT                     18.200
─────────────────────────────────
TỔNG CỘNG              216.200
```

Note: số khách thấy mỗi line (110k / 86.4k) khác `OrderItem.LineTotal` (121k / 95.2k) vì LineTotal đã cộng SC + VAT của SC, còn display per line không gồm SC (SC tính 1 dòng riêng cuối bill).

→ **Print service** khi render bill: hiển thị `Quantity × DisplayPrice` cho per-line, KHÔNG dùng `OrderItem.LineTotal`. SC + VAT tổng hiển thị riêng từ Ticket header.

---

## 7. Test Cases

| TC | Scenario | Expected |
|---|---|---|
| TC-01 | 1 line, VAT 10%, no SC, no Discount | `LineTotal = Qty × DisplayPrice` exact |
| TC-02 | 1 line, VAT 8%, no SC, no Discount | Cross-check `Qty × DisplayPrice ≈ LineTotal` (tolerance ±1 VND/line) |
| TC-03 | Multiple lines, SC 10%, VAT 10%, no Discount | `Subtotal + SC + VAT = TotalAmount`, `RoundingAdjustment = 0` |
| TC-04 | Line discount 10% + Ticket discount 5% on same line | 1-cấp: chỉ giữ Line (10% > 5%), Ticket zero |
| TC-05 | Line discount 5% + Ticket discount 10% on same line | 1-cấp: chỉ giữ Ticket (10% > 5%), Line zero |
| TC-06 | Refund (Quantity âm) | LineSubtotal âm, LineTotal âm, ticket Subtotal/Total âm chấp nhận |
| TC-07 | Add CartItem → CartItem.LineTotal khớp với Σ thành phần | invariant per line |
| TC-08 | Send Order → OrderItem snapshot khớp CartItem | snapshot integrity |
| TC-09 | Transfer Table (đổi Area SC%) → recompute mới | `Ticket.SC%/SCVAT%` đổi, `OrderItem.SC%/SCVAT%` đổi |
| TC-10 | RoundingAdjustment ≠ 0 khi VAT/SC sinh sai số nhỏ | `RoundingAdjustment` đúng = TotalAmount − raw sum |

---

## 8. Out of Scope (v1)

- Multi-currency
- Excise tax (TTĐB)
- Time-window SC config (SC theo giờ trong ngày)
- Day-of-week SC override
- 3 cờ Discount-vs-SC order (RPOM hardcode SC trên LineSubtotal gốc)
- VIP card, customer-group discount
- MAXQTY / MAXQTYDAY discount cap
- Extra-condition function callback
- Lazy recompute (RPOM v1 eager)
- Tip handling (`RETK_MONEYTIP` của F2)
- Deposit handling (`RETK_DEPOSITS` của F2)
- Hourly billing (karaoke, hotel)

Defer v2+ nếu có nhu cầu.
