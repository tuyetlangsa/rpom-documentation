# Pricing Runtime Full Cheatsheet Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Tạo một infographic dọc duy nhất chứa đầy đủ nội dung cheatsheet về bảng giá, Get Menu, Add Cart, Send Order, discount và Ticket Recompute; xuất đồng thời SVG editable và PNG độ phân giải cao.

**Architecture:** Một Node.js generator dựng SVG thuần từ dữ liệu nội dung có cấu trúc và các helper layout deterministic. Chính generator dùng Sharp đã có trong `NextERP/node_modules` để rasterize SVG thành PNG, sau đó tự kiểm tra kích thước và các heading bắt buộc; không dùng mô hình sinh ảnh để render chữ kỹ thuật.

**Tech Stack:** Node.js, SVG 1.1, Sharp hiện có tại `NextERP/node_modules/sharp`, shell verification (`file`, `rg`), Codex `view_image`.

## Global Constraints

- Giữ nguyên `docs/diagrams/RPOM_Pricing_Runtime_Cheatsheet.png`; không ghi đè bản 16:9.
- Tạo `RPOM_Pricing_Runtime_Full_Cheatsheet.svg` và `RPOM_Pricing_Runtime_Full_Cheatsheet.png` trong `docs/diagrams/`.
- Canvas rộng đúng 2400 px; chiều cao được tính từ nội dung và phải đủ để không cắt chữ, dự kiến 8000–12000 px.
- Giữ nguyên tên entity, service, field và công thức backend; tiếng Việt phải có dấu đầy đủ.
- Không thay đổi source backend, pricing behavior hoặc tài liệu pricing hiện có.
- Không dùng logo, watermark, nhân vật hoặc ảnh trang trí.

---

### Task 1: Xây generator SVG và hệ thống layout deterministic

**Files:**
- Create: `docs/scripts/generate_pricing_runtime_full_cheatsheet.js`
- Create: `docs/diagrams/RPOM_Pricing_Runtime_Full_Cheatsheet.svg`

**Interfaces:**
- Consumes: Node.js; `sharp` tại `../../NextERP/node_modules/sharp` tính từ thư mục `docs/scripts`.
- Produces: `renderCheatsheet(): string`, trả về một SVG hoàn chỉnh rộng 2400 px; CLI không tham số ghi SVG và PNG vào `docs/diagrams/`.

- [ ] **Step 1: Tạo validation đầu tiên cho bộ heading bắt buộc**

Tạo hằng số nội dung và validation ngay trong generator:

```js
const REQUIRED_TEXT = [
  '1. BỨC TRANH TỔNG THỂ',
  '2. HỆ THỐNG BẢNG GIÁ',
  '3. LOGIC GET MENU',
  '4. LOGIC ADD CART',
  '5. LOGIC SEND ORDER',
  '6. LOGIC APPLY DISCOUNT',
  '7. LOGIC TICKET RECOMPUTE',
  '8. KHI NÀO SERVICE NÀO ĐƯỢC GỌI?',
  '9. SÁU NGUYÊN TẮC NHỚ NHANH',
  'MenuPriceResolver',
  'CartItem.UnitPrice',
  'OrderItem.UnitPrice',
  'TicketItemSum',
  'RefundAmount'
];

function validateSvg(svg) {
  for (const text of REQUIRED_TEXT) {
    if (!svg.includes(escapeXml(text))) {
      throw new Error(`Missing required text: ${text}`);
    }
  }
}
```

- [ ] **Step 2: Chạy generator trước khi có implementation để xác nhận thất bại**

Run:

```bash
node docs/scripts/generate_pricing_runtime_full_cheatsheet.js
```

Expected: FAIL do `renderCheatsheet` hoặc helper layout chưa được định nghĩa.

- [ ] **Step 3: Implement design tokens và helper SVG**

Generator phải có các primitive sau:

```js
const WIDTH = 2400;
const PAGE_PADDING = 96;
const CONTENT_WIDTH = WIDTH - PAGE_PADDING * 2;
const COLORS = {
  navy: '#0B1F4D', blue: '#1769E0', violet: '#6D4CE8',
  cyan: '#EAF3FF', lavender: '#F2EEFF', green: '#138A5B',
  orange: '#E97922', ink: '#17233D', muted: '#5D6B85',
  border: '#C9D7EC', white: '#FFFFFF', background: '#F5F8FD'
};

function escapeXml(value) {
  return String(value)
    .replaceAll('&', '&amp;').replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;').replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');
}

function wrapWords(text, maxChars) {
  const words = String(text).split(/\s+/);
  const lines = [];
  let line = '';
  for (const word of words) {
    const candidate = line ? `${line} ${word}` : word;
    if (line && candidate.length > maxChars) {
      lines.push(line);
      line = word;
    } else {
      line = candidate;
    }
  }
  if (line) lines.push(line);
  return lines;
}

function roundedRect(x, y, width, height, { fill = COLORS.white, stroke = COLORS.border, radius = 28 } = {}) {
  return `<rect x="${x}" y="${y}" width="${width}" height="${height}" rx="${radius}" fill="${fill}" stroke="${stroke}" stroke-width="3"/>`;
}
```

`textLines`, `sectionHeader`, `flowPill`, `arrow`, `table` và `codeBlock` phải dùng cùng nguyên tắc: nhận tọa độ/kích thước rõ ràng, trả về `{ svg, height }`, tăng cursor theo `height + gap`, và không tự đặt phần tử bằng absolute coordinate ngoài card đang render. `textLines` tạo một `<tspan>` cho mỗi dòng từ `wrapWords`; `table` tính row height bằng số dòng lớn nhất trong row; `codeBlock` dùng font monospace và giữ nguyên mỗi dòng công thức.

Không dùng `<foreignObject>`; toàn bộ chữ phải là SVG `<text>` và `<tspan>` để Sharp render ổn định.

- [ ] **Step 4: Render header và phần 1 – Bức tranh tổng thể**

Header:

```text
PRICING & TÍNH TIỀN — FULL CHEATSHEET
Thứ tự xử lý thực tế trong backend RPOM
```

Flow phần 1:

```text
CẤU HÌNH ERP
PriceTable → PriceVariant → PriceEntry
Item VAT → Area Service Charge → DiscountPolicy

GET MENU
MenuPriceResolver → BasePrice + DisplayPrice

ADD CART
Resolve giá lại → Snapshot CartItem → CartRecompute

SEND ORDER
CartItem → OrderItem → TicketRecompute lần 1

AUTO DISCOUNT
Chọn policy phù hợp → Gắn DiscountPolicyId

TICKET RECOMPUTE LẦN 2
OrderItem → TicketItemSum → Ticket totals
```

Thêm flow snapshot cuối phần:

```text
Giá cấu hình → BasePrice → CartItem.UnitPrice → OrderItem.UnitPrice → TicketItemSum → Ticket
```

- [ ] **Step 5: Chạy generator và xác nhận SVG hợp lệ ở checkpoint đầu**

Run:

```bash
node docs/scripts/generate_pricing_runtime_full_cheatsheet.js
rg -n "BỨC TRANH TỔNG THỂ|PriceTable|CartItem.UnitPrice" docs/diagrams/RPOM_Pricing_Runtime_Full_Cheatsheet.svg
```

Expected: generator hoàn tất; `rg` tìm được cả ba cụm chữ.

- [ ] **Step 6: Commit generator nền và phần tổng quan**

```bash
git -C docs add scripts/generate_pricing_runtime_full_cheatsheet.js diagrams/RPOM_Pricing_Runtime_Full_Cheatsheet.svg
git -C docs commit -m "docs: scaffold full pricing cheatsheet generator"
```

---

### Task 2: Đưa đầy đủ pricing, menu, cart và send-order vào infographic

**Files:**
- Modify: `docs/scripts/generate_pricing_runtime_full_cheatsheet.js`
- Regenerate: `docs/diagrams/RPOM_Pricing_Runtime_Full_Cheatsheet.svg`

**Interfaces:**
- Consumes: helper layout và cursor `y` từ Task 1.
- Produces: section renderers `renderPriceTables`, `renderGetMenu`, `renderAddCart`, `renderSendOrder`; mỗi hàm nhận `y` và trả về `nextY`.

- [ ] **Step 1: Thêm phần 2 – Hệ thống bảng giá**

Phải có cấu trúc:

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

Thêm thứ tự chọn một PriceTable:

```text
IsActive = true
BeginDate <= ngày hiện tại hoặc null
EndDate >= ngày hiện tại hoặc null
Ưu tiên: có BeginDate → BeginDate mới nhất → CreatedAt mới nhất
```

Thêm variant matching:

```text
IsActive = true
Đúng PriceTable
BeginTime <= now < EndTime
Đúng ngày trong tuần
Áp dụng toàn bộ khu hoặc chứa Area hiện tại
```

Thêm bảng specificity:

```text
Giá mặc định | thời gian 0 | ngày 0 | khu 0 | Spec 0
Giá khu VIP | thời gian 0 | ngày 0 | khu 1 | Spec 1
Giá tối khu VIP | thời gian 1 | ngày 0 | khu 1 | Spec 2
Giá cuối tuần tối khu VIP | thời gian 1 | ngày 1 | khu 1 | Spec 3
```

Thêm giá VAT included/excluded:

```text
IsVatIncluded = true:
RawPrice = giá đã bao gồm VAT
BasePrice = RawPrice / (1 + VAT%)
DisplayPrice = RawPrice

IsVatIncluded = false:
RawPrice = giá chưa VAT
BasePrice = RawPrice
DisplayPrice = RawPrice × (1 + VAT%)
```

Ghi chú: `BasePrice` chưa VAT và dùng để snapshot; `DisplayPrice` đã VAT nhưng chưa Service Charge.

- [ ] **Step 2: Thêm phần 3 – Logic Get Menu**

Flow bắt buộc:

```text
Cashier chọn bàn → lấy Area → category/item active → MenuPriceResolver
→ kiểm tra tồn kho/area lock/set menu → trả menu
```

Danh sách xử lý phải đủ:

```text
1. Đọc bàn và khu của bàn.
2. Đọc category được hiển thị trong khu và ancestor còn thiếu.
3. Đọc item active thuộc category.
4. Resolve bằng AreaId, thời gian hiện tại và danh sách ItemId.
5. RawPrice → BasePrice + DisplayPrice.
6. Kiểm tra CurrentQty - ReservedQty, ItemAreaLock và set-menu locks.
7. Trả menu về cashier.
```

Badge cảnh báo:

```text
Không có PriceEntry phù hợp → item không xuất hiện trên menu.
GetMenu chỉ đọc dữ liệu, không ghi database.
```

- [ ] **Step 3: Thêm phần 4 – Logic Add Cart**

Flow bắt buộc:

```text
Client chọn món → Backend resolve giá lại → Validate món/set menu
→ Snapshot CartItem → CartRecompute
```

Nội dung phải có:

```text
Ticket tồn tại, OPEN và người dùng giữ table operation lock.
Item active và không bị khóa tại Area của ticket.
Backend không tin giá frontend; không còn giá → ItemNotPriced.
Set menu kiểm tra main component, choice category, MinChoice/MaxChoice,
modifier membership, modifier quantity và component area lock.
ChoicePricePerUnit = Σ ExtraPrice × ModifierQuantity.
```

Merge rules:

```text
Món thường không ghi chú: có thể gộp theo ItemId.
Set menu: chỉ gộp khi toàn bộ lựa chọn giống nhau.
Có ghi chú: tạo dòng riêng.
Món thường đã nằm trong draft có thể giữ UnitPrice snapshot cũ khi được gộp thêm.
```

Snapshot fields:

```text
CartItem.UnitPrice = BasePrice
CartItem.ChoicePricePerUnit
CartItem.VatPercent
CartItem.ServiceChargePercent
CartItem.ServiceChargeVatPercent
```

Kết luận: CartRecompute tính draft line với discount bằng 0; add cart chưa thay đổi tổng chính thức của Ticket.

- [ ] **Step 4: Thêm phần 5 – Logic Send Order**

Flow bắt buộc:

```text
Draft CartItem → Validate lần cuối → Snapshot routing → Tạo OrderItem
→ Xóa CartItem đã gửi → TicketRecompute → Auto discount → TicketRecompute lần nữa
```

Chi tiết:

```text
Validate Ticket OPEN, Order DRAFT, table lock, area locks và low-stock gate.
Snapshot bếp của item chính và từng component của set menu.
Copy Quantity, UnitPrice, ChoicePricePerUnit, VAT, SC, SC VAT,
ItemName, UomName, set details và kitchen station vào OrderItem.
OrderItem.Status = PENDING.
Xóa CartItem đã gửi, Order.Status = SENT và enqueue kitchen print jobs.
TicketRecompute lần 1 tính toàn bộ OrderItem hiện tại.
```

Auto discount:

```text
Đọc policy IsActive = true và IsAutoApply = true.
Nếu Ticket.IsDiscountManual = true thì không auto override.
Trong mỗi policy và giữa các policy, chọn DiscountValue raw lớn nhất.
Gắn Ticket.DiscountPolicyId rồi TicketRecompute lần 2.
```

Badge caveat: tránh cho nhiều policy khác đơn vị `%` và `FIXED` cùng match vì current selection so raw `DiscountValue`, không so tiền giảm thực tế.

- [ ] **Step 5: Regenerate và kiểm tra bốn phần**

Run:

```bash
node docs/scripts/generate_pricing_runtime_full_cheatsheet.js
for text in "HỆ THỐNG BẢNG GIÁ" "LOGIC GET MENU" "LOGIC ADD CART" "LOGIC SEND ORDER" "ItemNotPriced" "ChoicePricePerUnit"; do rg -q "$text" docs/diagrams/RPOM_Pricing_Runtime_Full_Cheatsheet.svg || exit 1; done
```

Expected: exit code 0.

- [ ] **Step 6: Commit pricing/menu/cart/send content**

```bash
git -C docs add scripts/generate_pricing_runtime_full_cheatsheet.js diagrams/RPOM_Pricing_Runtime_Full_Cheatsheet.svg
git -C docs commit -m "docs: add pricing and order runtime sections"
```

---

### Task 3: Đưa đầy đủ discount, recompute, trigger matrix và nguyên tắc vào infographic

**Files:**
- Modify: `docs/scripts/generate_pricing_runtime_full_cheatsheet.js`
- Regenerate: `docs/diagrams/RPOM_Pricing_Runtime_Full_Cheatsheet.svg`

**Interfaces:**
- Consumes: helper layout và section renderers từ Tasks 1–2.
- Produces: `renderDiscount`, `renderTicketRecompute`, `renderTriggerMatrix`, `renderPrinciples` và SVG đủ chín phần.

- [ ] **Step 1: Thêm phần 6 – Logic Apply Discount**

So sánh Auto/Manual:

```text
AUTO: SendOrder → Recompute lần 1 → evaluate auto policies
→ chọn DiscountValue lớn nhất → gắn DiscountPolicyId → Recompute lần 2.

MANUAL: Cashier chọn policy → validate điều kiện → gắn DiscountPolicyId
→ IsDiscountManual = true → TicketRecompute.
```

Quy tắc:

```text
Ticket OPEN, có table operation lock, policy active, đúng ngày/khu/điều kiện.
Một ticket chỉ gắn một policy.
Đã có DiscountPolicyId → AlreadyApplied; phải remove trước khi apply policy mới.
```

Hai apply type:

```text
TICKET_THRESHOLD: Ticket.Subtotal >= ThresholdAmount
→ TicketDiscountPercent > 0, LineDiscountPercent = 0.

QUANTITY_ITEM: NetQuantity của Item >= QuantityThreshold
→ LineDiscountPercent > 0, TicketDiscountPercent = 0.
```

FIXED conversion:

```text
Ticket-level percent = FixedAmount / TicketSubtotal × 100
Item-level percent = FixedAmount / MatchedItemSubtotal × 100
Percent tối đa = 100%
```

- [ ] **Step 2: Thêm phần 7 – Logic Ticket Recompute và toàn bộ công thức**

Flow:

```text
Đọc OrderItem → Re-evaluate policy đang gắn → Tính từng dòng
→ Rebuild TicketItemSum → Cộng Ticket header
```

Nguồn dòng:

```text
TicketId đúng
Status != Cancelled
Quantity != 0
```

Policy behavior:

```text
Chỉ load DiscountPolicyId đang gắn, không tự chọn policy khác.
Policy không active hoặc không còn đạt điều kiện → xóa DiscountPolicyId.
Ticket-level gán TicketDiscountPercent cho dòng hợp lệ.
Item-level gán LineDiscountPercent cho item match.
Net quantity của item <= 0 → cả hai discount percent bằng 0.
```

Code block công thức:

```text
Giá hiệu dụng = UnitPrice + ChoicePricePerUnit
LineSubtotal = Quantity × Giá hiệu dụng

LineDiscountRaw = LineSubtotal × LineDiscountPercent / 100
TicketDiscountRaw = LineSubtotal × TicketDiscountPercent / 100

Nếu |LineDiscountRaw| >= |TicketDiscountRaw|:
    giữ LineDiscountAmount
    TicketDiscountAmount = 0
Ngược lại:
    LineDiscountAmount = 0
    giữ TicketDiscountAmount

TotalDiscountAmount = LineDiscountAmount + TicketDiscountAmount
ServiceChargeAmount = LineSubtotal × ServiceChargePercent / 100
VatItemAmount = (LineSubtotal - TotalDiscountAmount) × VatPercent / 100
VatScAmount = ServiceChargeAmount × ServiceChargeVatPercent / 100
VatAmount = VatItemAmount + VatScAmount
LineTotal = LineSubtotal - TotalDiscountAmount + ServiceChargeAmount + VatAmount
```

OrderItem calculated fields:

```text
LineSubtotal, LineDiscountAmount, TicketDiscountAmount,
TotalDiscountAmount, ServiceChargeAmount, VatItemAmount,
VatScAmount, VatAmount, LineTotal
```

TicketItemSum group dimensions:

```text
Item, UOM, UnitPrice, ChoicePricePerUnit, LineDiscountPercent,
TicketDiscountPercent, VAT, ServiceCharge, ServiceChargeVAT
```

Ticket header:

```text
Subtotal = Σ LineSubtotal
LineDiscountTotal = Σ LineDiscountAmount
TicketDiscountTotal = Σ TicketDiscountAmount
DiscountAmount = tổng hai loại discount
ServiceChargeAmount = Σ ServiceChargeAmount
VatAmount = Σ VatAmount
TotalAmount = Σ LineTotal
RoundingAdjustment = chênh lệch làm tròn
RefundAmount = max(0, PaidAmount - TotalAmount)
```

Badge bắt buộc: `UnitPrice không được resolve lại trong TicketRecompute.`

- [ ] **Step 3: Thêm phần 8 – Trigger matrix**

Render bảng hai cột với đủ dòng:

```text
Get menu | MenuPriceResolver
Add cart | MenuPriceResolver → CartRecomputeService
Update cart | CartRecomputeService
Remove cart | CartRecomputeService
Add refund line vào draft | CartRecomputeService
Send order | TicketRecomputeService
Auto discount sau send | TicketRecomputeService lần hai
Apply manual discount | TicketRecomputeService
Remove discount | TicketRecomputeService
Cancel order item | TicketRecomputeService
Merge ticket | Recompute ticket nguồn và đích
Split ticket | Recompute ticket nguồn và đích
Transfer table | Recompute nếu Service Charge thay đổi
```

- [ ] **Step 4: Thêm phần 9 – Sáu nguyên tắc nhớ nhanh**

Render sáu numbered badges với nội dung nguyên văn:

```text
1. GetMenu chỉ hiển thị giá, không snapshot.
2. AddCart resolve giá lại từ backend, không tin giá frontend.
3. CartItem.UnitPrice và OrderItem.UnitPrice là BasePrice, tức giá chưa VAT.
4. SendOrder là thời điểm biến draft thành giao dịch chính thức.
5. Thay đổi bảng giá không làm đổi giá của OrderItem đã gửi.
6. TicketRecompute không tìm lại bảng giá và không chọn auto policy mới; nó chỉ tính lại từ snapshot và policy đang gắn.
```

- [ ] **Step 5: Regenerate và chạy coverage validation**

Run:

```bash
node docs/scripts/generate_pricing_runtime_full_cheatsheet.js
for n in 1 2 3 4 5 6 7 8 9; do rg -q "$n\." docs/diagrams/RPOM_Pricing_Runtime_Full_Cheatsheet.svg || exit 1; done
rg -q "RefundAmount = max(0, PaidAmount - TotalAmount)" docs/diagrams/RPOM_Pricing_Runtime_Full_Cheatsheet.svg
```

Expected: exit code 0 và generator báo đủ tất cả `REQUIRED_TEXT`.

- [ ] **Step 6: Commit discount và recompute content**

```bash
git -C docs add scripts/generate_pricing_runtime_full_cheatsheet.js diagrams/RPOM_Pricing_Runtime_Full_Cheatsheet.svg
git -C docs commit -m "docs: complete discount and recompute cheatsheet"
```

---

### Task 4: Xuất PNG, kiểm tra hình và bàn giao

**Files:**
- Modify: `docs/scripts/generate_pricing_runtime_full_cheatsheet.js`
- Regenerate: `docs/diagrams/RPOM_Pricing_Runtime_Full_Cheatsheet.svg`
- Create: `docs/diagrams/RPOM_Pricing_Runtime_Full_Cheatsheet.png`

**Interfaces:**
- Consumes: SVG hoàn chỉnh từ Task 3.
- Produces: PNG RGB rộng 2400 px và cùng tỷ lệ với SVG; generator exit code khác 0 nếu validation thất bại.

- [ ] **Step 1: Thêm Sharp export và metadata validation**

```js
const sharp = require(path.resolve(__dirname, '../../NextERP/node_modules/sharp'));

await sharp(Buffer.from(svg), { limitInputPixels: false })
  .png({ compressionLevel: 9, adaptiveFiltering: true })
  .toFile(PNG_PATH);

const metadata = await sharp(PNG_PATH, { limitInputPixels: false }).metadata();
if (metadata.width !== WIDTH || !metadata.height || metadata.height < 8000) {
  throw new Error(`Unexpected PNG size: ${metadata.width}x${metadata.height}`);
}
```

- [ ] **Step 2: Generate cả SVG và PNG**

Run:

```bash
node docs/scripts/generate_pricing_runtime_full_cheatsheet.js
file docs/diagrams/RPOM_Pricing_Runtime_Full_Cheatsheet.svg
file docs/diagrams/RPOM_Pricing_Runtime_Full_Cheatsheet.png
```

Expected:

```text
SVG Scalable Vector Graphics image
PNG image data, 2400 x <height>, 8-bit/color RGB hoặc RGBA
```

- [ ] **Step 3: Kiểm tra file và source không có lỗi cơ học**

Run:

```bash
git -C docs diff --check
rg -n "Shapshot|Recomput[^e]" docs/scripts/generate_pricing_runtime_full_cheatsheet.js docs/diagrams/RPOM_Pricing_Runtime_Full_Cheatsheet.svg
```

Expected: `git diff --check` không có output; `rg` không tìm thấy các typo đã biết.

- [ ] **Step 4: Kiểm tra trực quan PNG**

Mở `docs/diagrams/RPOM_Pricing_Runtime_Full_Cheatsheet.png` bằng `view_image` ở detail original và xác nhận:

```text
Đủ chín numbered sections
Không card nào chồng lên nhau
Không text tràn khỏi card
Công thức đọc từ trên xuống dưới
Các bảng có header và đường phân cách rõ
Footer kết thúc trọn vẹn, không bị crop
```

Nếu có lỗi, chỉ điều chỉnh spacing/font size ở generator rồi chạy lại Steps 2–4.

- [ ] **Step 5: Commit deliverables cuối**

```bash
git -C docs add scripts/generate_pricing_runtime_full_cheatsheet.js diagrams/RPOM_Pricing_Runtime_Full_Cheatsheet.svg diagrams/RPOM_Pricing_Runtime_Full_Cheatsheet.png
git -C docs commit -m "docs: publish full pricing runtime cheatsheet"
```

- [ ] **Step 6: Báo đường dẫn bàn giao**

Bàn giao hai file:

```text
docs/diagrams/RPOM_Pricing_Runtime_Full_Cheatsheet.svg
docs/diagrams/RPOM_Pricing_Runtime_Full_Cheatsheet.png
```

Kèm kích thước PNG thực tế và lệnh regenerate:

```bash
node docs/scripts/generate_pricing_runtime_full_cheatsheet.js
```
