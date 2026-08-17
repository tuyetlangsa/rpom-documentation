# RPOM Pricing & Tính tiền — Runtime Cheatsheet

Tài liệu này mô tả thứ tự xử lý thực tế trong backend từ cấu hình bảng giá đến Get Menu, Add Cart, Send Order, Apply Discount và Ticket Recompute.

## Bản trực quan

- [Infographic đầy đủ dạng PNG](../diagrams/RPOM_Pricing_Runtime_Full_Cheatsheet.png)
- [Infographic đầy đủ dạng SVG](../diagrams/RPOM_Pricing_Runtime_Full_Cheatsheet.svg)
- [Infographic tóm tắt 16:9](../diagrams/RPOM_Pricing_Runtime_Cheatsheet.png)

---

## 1. Bức tranh tổng thể

```text
CẤU HÌNH ERP
PriceTable → PriceVariant → PriceEntry
Item VAT → Area Service Charge → DiscountPolicy
                     │
                     ▼
GET MENU
MenuPriceResolver → BasePrice + DisplayPrice
                     │
                     ▼
ADD CART
Resolve giá lại → snapshot vào CartItem → CartRecompute
                     │
                     ▼
SEND ORDER
CartItem → OrderItem → TicketRecompute lần 1
                     │
                     ▼
AUTO DISCOUNT
Chọn policy phù hợp → gắn DiscountPolicyId
                     │
                     ▼
TICKET RECOMPUTE LẦN 2
OrderItem → TicketItemSum → Ticket totals
```

Chuỗi snapshot giá:

```text
Giá cấu hình
    ↓
BasePrice
    ↓ snapshot
CartItem.UnitPrice
    ↓ snapshot
OrderItem.UnitPrice
    ↓ dùng để tính tiền
TicketItemSum + Ticket
```

Sau khi đã thành `OrderItem`, hệ thống không quay lại bảng giá để lấy giá mới.

---

## 2. Hệ thống bảng giá

### 2.1. Cấu trúc dữ liệu

```text
PriceTable
└── PriceVariant
    ├── Khung giờ
    ├── Ngày trong tuần
    ├── Khu áp dụng
    └── PriceEntry
        ├── Item
        ├── Price
        └── IsVatIncluded
```

### 2.2. Thứ tự chọn giá

#### Bước 1: Chọn một PriceTable đang hiệu lực

Điều kiện:

```text
IsActive = true
BeginDate <= ngày hiện tại hoặc null
EndDate >= ngày hiện tại hoặc null
```

Nếu nhiều bảng giá cùng hiệu lực, ưu tiên:

```text
1. Bảng có BeginDate
2. BeginDate mới nhất
3. CreatedAt mới nhất
```

#### Bước 2: Lọc PriceVariant

Variant phải thỏa mãn:

```text
IsActive = true
Đúng PriceTable
Đúng khung giờ
Đúng ngày trong tuần
Áp dụng toàn bộ khu hoặc chứa Area hiện tại
```

`EndTime` là exclusive:

```text
BeginTime <= now < EndTime
```

#### Bước 3: Tính độ đặc hiệu

```text
Có điều kiện thời gian  +1
Có điều kiện ngày       +1
Chỉ định khu cụ thể     +1
```

Ví dụ:

| Variant | Thời gian | Ngày | Khu cụ thể | Spec |
|---|---:|---:|---:|---:|
| Giá mặc định | 0 | 0 | 0 | 0 |
| Giá khu VIP | 0 | 0 | 1 | 1 |
| Giá tối khu VIP | 1 | 0 | 1 | 2 |
| Giá cuối tuần tối khu VIP | 1 | 1 | 1 | 3 |

Hệ thống chọn:

```text
Spec cao nhất
→ nếu bằng nhau: CreatedAt mới nhất
```

Hệ thống không chọn variant dựa trên giá cao nhất hoặc thấp nhất.

#### Bước 4: Chuyển giá thô thành giá menu

Nếu `IsVatIncluded = true`:

```text
RawPrice     = giá đã bao gồm VAT
BasePrice    = RawPrice / (1 + VAT%)
DisplayPrice = RawPrice
```

Nếu `IsVatIncluded = false`:

```text
RawPrice     = giá chưa VAT
BasePrice    = RawPrice
DisplayPrice = RawPrice × (1 + VAT%)
```

Ý nghĩa:

- `RawPrice`: giá lấy trực tiếp từ `PriceEntry`.
- `BasePrice`: giá chưa VAT, dùng để snapshot vào đơn hàng.
- `DisplayPrice`: giá hiển thị menu, đã có VAT.
- Service Charge chưa nằm trong `DisplayPrice`.

---

## 3. Logic Get Menu

```text
Cashier chọn bàn
→ Hệ thống lấy Area của bàn
→ Lấy category và item hợp lệ
→ Resolve bảng giá
→ Kiểm tra tồn kho và khóa khu
→ Trả menu
```

### Thứ tự xử lý

1. Đọc bàn và khu của bàn.

2. Đọc category được hiển thị trong khu và bổ sung các ancestor còn thiếu.

3. Đọc item đang active thuộc các category đó.

4. Gọi `MenuPriceResolver` bằng:

   ```text
   AreaId của bàn
   Thời gian hiện tại
   Danh sách ItemId
   ```

5. Với mỗi item có giá:

   ```text
   RawPrice → BasePrice + DisplayPrice
   ```

6. Kiểm tra:

   ```text
   Tồn khả dụng = CurrentQty - ReservedQty
   Item có bị khóa tại khu hay không
   Set menu có component/modifier hợp lệ hay không
   Component/modifier có bị khóa khi áp dụng cho set menu hay không
   ```

7. Trả menu về cashier.

Nếu item không có `PriceEntry` phù hợp, item đó không xuất hiện trên menu.

`GetMenu` chỉ đọc dữ liệu, không ghi database.

---

## 4. Logic Add Cart

```text
Client chọn món
→ Backend không tin giá client
→ Resolve giá lại
→ Validate món/set menu
→ Snapshot vào CartItem
→ CartRecompute
```

### 4.1. Kiểm tra ticket

```text
Ticket tồn tại
Ticket đang OPEN
Nhân viên giữ operation lock của bàn
```

### 4.2. Kiểm tra item

```text
Item tồn tại
Item active
Không bị khóa tại Area của ticket
```

### 4.3. Resolve giá lại

Backend gọi lại `MenuPriceResolver` bằng `ticket.AreaId`, thời gian hiện tại và `ItemId` cần thêm.

Backend không tin `UnitPrice`, `RawPrice`, `BasePrice` hoặc `DisplayPrice` do frontend gửi lên.

Nếu không còn giá phù hợp:

```text
ItemNotPriced
```

### 4.4. Validate set menu

Nếu là set menu, backend kiểm tra:

```text
Main component bắt buộc
Choice category
MinChoice / MaxChoice
Modifier có thuộc choice category không
Min/Max quantity của modifier
Component có bị khóa tại khu không
```

Tính phụ phí lựa chọn:

```text
ChoicePricePerUnit =
    Σ Modifier.ExtraPrice × ModifierQuantity
```

Backend tự tính lại phụ phí và không tin `ExtraPrice` từ client.

### 4.5. Tìm hoặc tạo Draft Order

Mỗi ticket sử dụng draft order làm giỏ hàng chưa gửi xuống bếp.

### 4.6. Merge CartItem

- Món thường không có ghi chú: có thể gộp theo `ItemId`.
- Set menu: chỉ gộp khi toàn bộ main component, choice và modifier giống nhau.
- Có ghi chú: tạo dòng riêng.

Lưu ý: một món thường đã nằm trong draft và được gộp thêm có thể giữ `UnitPrice` snapshot cũ, kể cả variant giá vừa đổi.

### 4.7. Snapshot vào CartItem

```text
CartItem.UnitPrice             = BasePrice
CartItem.ChoicePricePerUnit    = phụ phí lựa chọn
CartItem.VatPercent            = VAT của item
CartItem.ServiceChargePercent  = SC của ticket
CartItem.ServiceChargeVatPercent
```

### 4.8. CartRecompute

Tính tạm dòng draft:

```text
LineSubtotal
ServiceChargeAmount
VatItemAmount
VatScAmount
VatAmount
LineTotal
```

Discount của cart draft luôn bằng `0`.

Add cart chưa làm thay đổi tổng tiền chính thức của `Ticket`. Tổng ticket chỉ dựa trên các `OrderItem` đã gửi.

---

## 5. Logic Send Order

```text
Draft CartItem
→ Validate lần cuối
→ Snapshot routing
→ Tạo OrderItem
→ Xóa CartItem đã gửi
→ TicketRecompute lần 1
→ Auto discount
→ TicketRecompute lần 2
```

### 5.1. Validate

```text
Ticket OPEN
Order đang DRAFT
Có table operation lock
Item không bị khóa
Set component không bị khóa
Đủ tồn kho cho phép gửi
```

Hệ thống có low-stock gate trước khi gửi. Partial send giữ các dòng gửi ngay trong batch hiện tại và chuyển các dòng còn lại sang draft order tiếp theo.

### 5.2. Snapshot kitchen routing

Hệ thống xác định và lưu:

```text
Bếp của món chính
Bếp của từng component trong set menu
```

Sau đó đổi cấu hình routing cũng không làm thay đổi routing của order đã gửi.

### 5.3. CartItem → OrderItem

Copy snapshot:

```text
Quantity
UnitPrice
ChoicePricePerUnit
VatPercent
ServiceChargePercent
ServiceChargeVatPercent
ItemName
UomName
Set menu details
Kitchen station snapshot
Original refund link nếu có
```

Trạng thái ban đầu:

```text
OrderItem.Status = PENDING
```

### 5.4. Hoàn tất batch gửi

```text
Xóa CartItem đã gửi
Order.Status = SENT
Tạo print job xuống bếp
```

### 5.5. TicketRecompute lần 1

Tính lại ticket dựa trên toàn bộ `OrderItem` hiện tại.

### 5.6. Auto discount

Hệ thống đọc:

```text
DiscountPolicy.IsActive = true
DiscountPolicy.IsAutoApply = true
```

Nếu `Ticket.IsDiscountManual = true`, auto discount không được ghi đè.

Với từng policy, hệ thống evaluate các condition phù hợp. Nếu nhiều policy phù hợp:

```text
Chọn policy có DiscountValue raw lớn nhất
```

Đây là so sánh raw `DiscountValue`, không phải số tiền giảm thực tế. Vì vậy nên tránh để nhiều policy khác đơn vị như `%` và `FIXED` cùng match.

### 5.7. TicketRecompute lần 2

Nếu auto policy được gắn:

```text
Ticket.DiscountPolicyId = policy được chọn
→ TicketRecompute lại
```

Nếu không có auto policy phù hợp thì không có lần recompute thứ hai.

---

## 6. Logic Apply Discount

### 6.1. Auto discount

```text
SendOrder
→ Recompute ticket lần 1
→ Lấy tất cả auto policy
→ Evaluate từng policy
→ Chọn DiscountValue raw lớn nhất
→ Gắn DiscountPolicyId
→ Recompute ticket lần 2
```

### 6.2. Manual discount

```text
Cashier chọn policy
→ Validate policy
→ Evaluate điều kiện
→ Gắn DiscountPolicyId
→ IsDiscountManual = true
→ TicketRecompute
```

Điều kiện cần thỏa:

```text
Ticket OPEN
Có table operation lock
Policy active
Đúng ngày
Đúng khu nếu có
Đạt subtotal hoặc quantity
```

Một ticket chỉ được gắn một policy.

Nếu ticket đã có `DiscountPolicyId`, manual apply trả `AlreadyApplied`. Phải remove discount cũ trước khi chọn policy mới.

Manual discount không bị auto discount ghi đè trong các lần Send Order tiếp theo khi `Ticket.IsDiscountManual = true`.

### 6.3. Hai loại điều kiện

#### Ticket threshold

```text
Ticket.Subtotal >= ThresholdAmount
```

Policy tác động toàn ticket:

```text
TicketDiscountPercent > 0
LineDiscountPercent   = 0
```

#### Quantity item

```text
NetQuantity của Item >= QuantityThreshold
```

Policy chỉ tác động item match:

```text
LineDiscountPercent   > 0
TicketDiscountPercent = 0
```

### 6.4. FIXED amount được chuyển thành percent

Ticket-level:

```text
Percent = FixedAmount / TicketSubtotal × 100
```

Item-level:

```text
Percent = FixedAmount / MatchedItemSubtotal × 100
```

Sau đó giới hạn tối đa `100%`.

---

## 7. Logic Ticket Recompute

`TicketRecomputeService` là trung tâm tính tiền chính thức của hệ thống.

```text
TicketRecompute
├── Đọc OrderItem
├── Re-evaluate policy đang gắn
├── Tính từng dòng
├── Rebuild TicketItemSum
└── Cộng lên Ticket header
```

### 7.1. Lấy OrderItem hợp lệ

```text
TicketId đúng
Status != Cancelled
Quantity != 0
```

`OrderItem` là nguồn sự thật của bill đã gửi. `CartItem` draft không được cộng vào `Ticket`.

### 7.2. Re-evaluate discount đang gắn

Nếu có `Ticket.DiscountPolicyId`:

```text
Load đúng policy đó
→ Kiểm tra policy còn active không
→ Tính subtotal/quantity hiện tại
→ Kiểm tra policy còn đạt điều kiện không
```

Nếu không còn đạt:

```text
Ticket.DiscountPolicyId = null
```

`TicketRecompute` chỉ kiểm tra policy đang gắn, không tự tìm policy tốt hơn. Việc lựa chọn auto policy nằm trong `SendOrder`.

### 7.3. Gán discount percent cho từng OrderItem

```text
Ticket-level → mọi item hợp lệ nhận TicketDiscountPercent
Item-level   → item match nhận LineDiscountPercent
```

Nếu tổng quantity của một item sau khi tính cả dòng trả hàng `<= 0`:

```text
LineDiscountPercent   = 0
TicketDiscountPercent = 0
```

### 7.4. Tính từng dòng

```text
Giá hiệu dụng =
    UnitPrice + ChoicePricePerUnit

LineSubtotal =
    Quantity × Giá hiệu dụng
```

Discount thô:

```text
LineDiscountRaw =
    LineSubtotal × LineDiscountPercent / 100

TicketDiscountRaw =
    LineSubtotal × TicketDiscountPercent / 100
```

Quy tắc một cấp:

```text
Nếu |LineDiscountRaw| >= |TicketDiscountRaw|
    LineDiscountAmount = round(LineDiscountRaw)
    TicketDiscountAmount = 0
Ngược lại
    LineDiscountAmount = 0
    TicketDiscountAmount = round(TicketDiscountRaw)
```

Trong flow discount hiện tại, resolver thông thường chỉ trả một trong hai loại discount. Phép so sánh trên đóng vai trò bảo vệ trong calculator.

Tiếp theo:

```text
TotalDiscountAmount =
    LineDiscountAmount + TicketDiscountAmount

ServiceChargeAmount =
    LineSubtotal × ServiceChargePercent / 100

VatItemAmount =
    (LineSubtotal - TotalDiscountAmount)
    × VatPercent / 100

VatScAmount =
    ServiceChargeAmount
    × ServiceChargeVatPercent / 100

VatAmount =
    VatItemAmount + VatScAmount

LineTotal =
    LineSubtotal
    - TotalDiscountAmount
    + ServiceChargeAmount
    + VatAmount
```

### 7.5. Ghi lại OrderItem

Các cột được cập nhật:

```text
LineSubtotal
LineDiscountAmount
TicketDiscountAmount
TotalDiscountAmount
ServiceChargeAmount
VatItemAmount
VatScAmount
VatAmount
LineTotal
```

`UnitPrice` không được resolve lại và vẫn giữ snapshot lúc Add Cart/Send Order.

### 7.6. Rebuild TicketItemSum

Các dòng được group theo:

```text
Item
UOM
UnitPrice
ChoicePricePerUnit
LineDiscountPercent
TicketDiscountPercent
VAT
ServiceCharge
ServiceChargeVAT
```

Hai dòng cùng item nhưng khác giá hoặc khác discount sẽ nằm ở hai bucket khác nhau. Bucket có net quantity bằng `0` bị loại.

### 7.7. Tính Ticket header

```text
Ticket.Subtotal             = Σ LineSubtotal
Ticket.LineDiscountTotal    = Σ LineDiscountAmount
Ticket.TicketDiscountTotal  = Σ TicketDiscountAmount
Ticket.DiscountAmount       = tổng hai loại discount
Ticket.ServiceChargeAmount  = Σ ServiceChargeAmount
Ticket.VatAmount            = Σ VatAmount
Ticket.TotalAmount          = Σ LineTotal
Ticket.RoundingAdjustment   = chênh lệch làm tròn
```

Nếu ticket đã có tiền thanh toán:

```text
Ticket.RefundAmount =
    max(0, PaidAmount - TotalAmount)
```

`TicketRecompute` không resolve lại `PriceTable`, `PriceVariant` hoặc `PriceEntry` và không tìm auto policy mới. Nó chỉ tính lại từ `OrderItem` snapshot và policy đang gắn.

---

## 8. Khi nào service nào được gọi?

| Thao tác | Service hoặc chuỗi xử lý |
|---|---|
| Get menu | `MenuPriceResolver` |
| Add cart | `MenuPriceResolver` → `CartRecomputeService` |
| Update cart | `CartRecomputeService` |
| Remove cart | `CartRecomputeService` |
| Add refund line vào draft | `CartRecomputeService` |
| Send order | `TicketRecomputeService` |
| Auto discount sau send | `TicketRecomputeService` lần hai |
| Apply manual discount | `TicketRecomputeService` |
| Remove discount | `TicketRecomputeService` |
| Cancel order item | `TicketRecomputeService` |
| Merge ticket | Recompute ticket nguồn và ticket đích |
| Split ticket | Recompute ticket nguồn và ticket đích |
| Transfer table | Recompute nếu Service Charge thay đổi |

---

## 9. Sáu nguyên tắc nhớ nhanh

1. `GetMenu` chỉ hiển thị giá, không snapshot.

2. `AddCart` resolve giá lại từ backend, không tin giá frontend.

3. `CartItem.UnitPrice` và `OrderItem.UnitPrice` là `BasePrice`, tức giá chưa VAT.

4. `SendOrder` là thời điểm biến draft thành giao dịch chính thức.

5. Thay đổi bảng giá không làm đổi giá của `OrderItem` đã gửi.

6. `TicketRecompute` không tìm lại bảng giá và không chọn auto policy mới; nó chỉ tính lại từ snapshot và policy đang gắn.

---

## 10. Source backend liên quan

| Thành phần | Source |
|---|---|
| Resolve PriceTable/PriceVariant/PriceEntry | `Rpom-backend/src/Rpom.Infrastructure/Pricing/MenuPriceResolver.cs` |
| Chuyển RawPrice thành BasePrice/DisplayPrice | `Rpom-backend/src/Rpom.Application/Cashier/GetMenu/MenuPricing.cs` |
| Get Menu | `Rpom-backend/src/Rpom.Application/Cashier/GetMenu/GetMenu.cs` |
| Add Cart | `Rpom-backend/src/Rpom.Application/Cashier/AddCartItem/AddCartItem.cs` |
| Cart Recompute | `Rpom-backend/src/Rpom.Infrastructure/Pricing/CartRecomputeService.cs` |
| Send Order và auto discount | `Rpom-backend/src/Rpom.Application/Cashier/SendOrder/SendOrder.cs` |
| Manual discount | `Rpom-backend/src/Rpom.Application/Cashier/ApplyDiscountPolicy/ApplyDiscountPolicy.cs` |
| Discount condition evaluation | `Rpom-backend/src/Rpom.Application/DiscountPolicies/DiscountEvaluator.cs` |
| Discount policy → line/ticket percent | `Rpom-backend/src/Rpom.Application/Cashier/Pricing/DiscountResolver.cs` |
| Ticket Recompute | `Rpom-backend/src/Rpom.Infrastructure/Pricing/TicketRecomputeService.cs` |
| Công thức line/header | `Rpom-backend/src/Rpom.Infrastructure/Pricing/PricingCalculator.cs` |
