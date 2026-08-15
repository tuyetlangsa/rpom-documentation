# Runbook bảo vệ RPOM — 5 luồng trong 30 phút

**Ngày dữ liệu báo cáo cố định:** `01/07/2026–31/07/2026`

**Mật khẩu của toàn bộ tài khoản trình bày:** `123`

**Máy trình bày:** Windows, chuyển cửa sổ bằng `Win+1` đến `Win+7`.

## 1. Timeline khóa cứng

| Thời gian | Luồng |
|---|---|
| `00:00–00:30` | Mở đầu |
| `00:30–09:30` | 1 — Sale end-to-end, xen phần giới thiệu ATC |
| `09:30–17:30` | 2 — Choice Category, Set Menu, bảng giá theo khu, giảm giá manual |
| `17:30–21:30` | 3 — Trả một món DONE và hoàn nguyên liệu |
| `21:30–25:00` | 4 — Reservation và check-in mở phiếu |
| `25:00–29:30` | 5 — Báo cáo tháng 7 và AI |
| `29:30–30:00` | Kết luận |

Nếu chậm nhịp, không cắt Sale. Cắt bớt thao tác xem tab báo cáo theo thứ tự: `Ca làm việc`, `Danh mục`, `Danh sách phiếu`.

## 2. Những gì giữ nguyên và phần mới duy nhất

### Giữ nguyên toàn bộ master data đã seed

- Hai quầy: `Quầy Trung Tâm`, `Quầy Sân Vườn`.
- Bốn khu: `Sảnh chính`, `Khu VIP`, `Khu Sân Vườn`, `Phòng Riêng`.
- Ba trạm: `BN — Bếp Nóng`, `BN2 — Bếp Nóng 2`, `BL — Bếp Lạnh`.
- 57 món bán, nguyên liệu, BOM, tồn đầu, bảng giá `PT-NIEM-YET`, variant nền `PV-NIEM-YET`.
- Hai chính sách tự động `GIAM10`, `GIAM100`.
- Item `CB_TRUA_VAN_PHONG — Set cơm trưa văn phòng` giữ nguyên là món thường trước buổi demo để chuyển thành Set Menu trực tiếp trên sân khấu.
- Choice Category, variant VIP và chính sách manual không seed trước; đây là dữ liệu phải được tạo trực tiếp trong Luồng 2.

### Bổ sung mới duy nhất

- Bật một lần `Seed__PresentationReportHistory=true` để tạo lịch sử báo cáo cố định tháng 7/2026.
- Bộ lịch sử gồm `31 ngày`, `62 phiếu CLOSED`, thanh toán `CASH/QR`, chỉ dùng 5 món vận hành:
  - `Chả giò rế`;
  - `Mực chiên giòn`;
  - `Cơm gà xối mỡ`;
  - `Phở bò tái`;
  - `Bún chả Hà Nội`.
- Bộ lịch sử không tạo `Order` hoặc `OrderItem`, nên không xuất hiện trên KDS, không tham gia lịch sử chế biến ATC và không chiếm bàn đang hoạt động.
- Có movement tiêu hao tháng 7 để tab `Nguyên liệu` có số liệu; movement được cân bằng nên không thay đổi tồn kho hiện tại.

## 3. Hợp đồng cô lập dữ liệu

| Phạm vi | Tài nguyên độc quyền | Không được dùng ở nơi khác |
|---|---|---|
| ATC | `BN — Bếp Nóng`; món ID `5, 10, 12, 42, 60, 62, 76, 89, 91`; bàn `T08, T09, T10, VIP3, VIP4` | Không order các món này trong 5 luồng; không xử lý ATC bằng `kitchen02` |
| Sale | `T01`; `Phở bò tái`, `Chả giò rế`; `BN2` | Không dùng T01 cho luồng khác |
| Cấu hình | `VIP1`; `Set cơm trưa văn phòng`; `Cơm gà xối mỡ`; Coca-Cola/Pepsi | Không dùng VIP1 cho Sale, trả món hoặc Reservation |
| Trả món | `T04`; `Mực chiên giòn`; kiểm tra `NVL_MUC_ONG — Mực ống` | Không dùng T04 cho luồng khác |
| Reservation | `T02` | Không dùng T02 cho luồng khác |
| Báo cáo | Snapshot `RPT-202607-*`; 5 món vận hành | Không có món ATC và không tạo hàng đợi KDS |

`Bếp Nóng` chỉ hiển thị ATC. Tất cả món nóng phát sinh trực tiếp từ OMS trong 5 luồng phải route về `Bếp Nóng 2`.

## 4. Bố trí cửa sổ Windows

| Phím | Cửa sổ/profile | Tài khoản | Màn hình chờ trước demo |
|---|---|---|---|
| `Win+1` | PowerPoint | — | Slide 5 luồng |
| `Win+2` | Chrome `ERP-OWNER` | `owner / 123` | NextERP Desktop |
| `Win+3` | Edge `CASHIER-SALE` | `cashier02 / 123` | Màn hình `Vào ca` |
| `Win+4` | Firefox `ORDER-STAFF` | `order01 / 123` | `Sơ đồ bàn` |
| `Win+5` | Brave `KITCHEN-OPS` | `kitchen02 / 123` | `BN2 — Bếp Nóng 2`, tab `Chưa làm` |
| `Win+6` | Edge profile `KITCHEN-ATC` | `kitchen01 / 123` | `BN — Bếp Nóng`, tab `Chưa làm` |
| `Win+7` | Opera `CASHIER-OPS` | `cashier01 / 123` | Màn hình `Vào ca` |

Quy tắc chuyển màn hình:

- Chỉ dùng `Win+1…Win+7`; không dùng `Alt+Tab`.
- Trước khi rời một bàn, bấm `X` đóng panel để giải phóng khóa.
- `Win+5` mặc định luôn ở `BN2`; trong Luồng 2 được chuyển tạm sang `BL`, xử lý xong phải chuyển lại `BN2`.
- Không đổi station trên `Win+6` và không bấm xử lý/xong món ATC.

## 5. Chuẩn bị một lần sau khi tạo database

### 5.1. Runtime và seed

Trong `prod.env`, lần khởi động tạo dữ liệu đầu tiên đặt:

```env
Seed__Demo=false
Seed__PresentationBaseline=true
Seed__PresentationReportHistory=true
```

Khởi động API, chờ log có cả hai dòng:

```text
Presentation baseline seed completed.
Presentation July 2026 report history seeded: 31 days, 62 tickets.
```

Sau đó đổi ngay và giữ nguyên:

```env
Seed__Demo=false
Seed__PresentationBaseline=false
Seed__PresentationReportHistory=false
```

Recreate API. Không bật lại hai flag presentation sau khi đã bắt đầu tạo dữ liệu live.

Sau essential/presentation seed, chạy `deploy-config\local\db-config.sql`, restart API, rồi kiểm tra Azure OpenAI, MInvoice và Print Service.

### 5.2. Chuẩn bị ATC bằng script

Chạy trước giờ bảo vệ; đây là phần duy nhất ngoài lịch sử báo cáo được dựng bằng SQL:

```powershell
Set-Location .\Rpom-backend
Get-Content .\scripts\atc_demo_seed.sql -Raw | docker compose exec -T postgres psql -U postgres -d rpom
docker compose restart api
Get-Content .\scripts\atc_demo_scenario.sql -Raw | docker compose exec -T postgres psql -U postgres -d rpom
```

Kiểm tra script trả đúng kết quả đã chốt, sau đó mở `Win+6`, chọn `BN — Bếp Nóng`, tab `Chưa làm`. Không thao tác tiếp trên các ticket ATC.

### 5.3. Kiểm tra read-only trên ERP

Đăng nhập `owner / 123`:

1. `Bếp con`: xác nhận có `BN`, `BN2`, `BL` và đều active.
2. `Hàng hóa / Dịch vụ`: xác nhận 9 món ATC route `BN`; `Chả giò rế`, `Mực chiên giòn`, `Cơm gà xối mỡ`, `Phở bò tái`, `Bún chả Hà Nội` route `BN2`.
3. `Bảng giá bán`: `PT-NIEM-YET` chỉ có `PV-NIEM-YET`; chưa có `PV-KHU-VIP`.
4. `Chính sách giảm giá`: chỉ có hai policy nền `GIAM10`, `GIAM100`; chưa có `GIAM_SET_2`.
5. `Loại lựa chọn`: chưa có `Chọn nước uống kèm`.
6. `Set Menu`: `Set cơm trưa văn phòng` đang hiển thị `Không phải Set Menu`.
7. `Báo cáo`: lọc `01/07/2026–31/07/2026`, xác nhận có 31 ngày, 62 phiếu và không có món ATC.

## 6. Chuẩn bị state ngay trước khi trình bày

### 6.1. Ca và bàn

| State | Cách chuẩn bị |
|---|---|
| `cashier02` | Chưa có drawer OPEN; đứng ở màn `Vào ca` để Luồng 1 mở/đóng ca trực tiếp |
| `cashier01` | Không có drawer OPEN; đứng ở màn `Vào ca`. Sau Sale mới mở drawer tại Luồng 2 và giữ OPEN đến hết Luồng 4 |
| `T01` | Trống, không khóa, không reservation |
| `VIP1` | Trống, không khóa |
| `T02` | Trống, không khóa, không reservation trong ngày demo |
| `T04` | Có đúng một ticket OPEN/unpaid, `Mực chiên giòn ×1` đã ở trạng thái `DONE` |

### 6.2. Tạo trước ticket trả món bằng UI

1. `cashier01 / 123` mở tạm drawer tại `Quầy Trung Tâm`, tiền đầu ca `1.000.000đ`.
2. `order02 / 123` → `Sơ đồ bàn` → `T04` → `Mở phiếu` → `2` khách.
3. Thêm `Mực chiên giòn ×1` → `Xem đơn hàng` → tab `Đang order` → `Gửi đi` → đóng panel.
4. `kitchen02 / 123` → `BN2 — Bếp Nóng 2` → đúng ticket `T04` → `Bắt đầu` → `Sẵn sàng`.
5. `order02 / 123` → `Chờ lên món` → đúng `T04` → chọn món → `Đã lên món` → đóng panel.
6. NextERP `Tồn kho` → tìm `NVL_MUC_ONG — Mực ống` → ghi lại số tồn sau khi món đã DONE. Gọi giá trị này là `X kg`.
7. `cashier01 / 123` đóng drawer chuẩn bị. Backend cho phép ticket T04 tiếp tục OPEN qua ca và tự chuyển nó sang drawer kế tiếp của cùng quầy khi ca mới mở.

State bắt buộc: T04 vẫn OPEN, chưa thanh toán, món gốc DONE; tồn `Mực ống = X kg`.

## 7. Kịch bản thao tác trực tiếp

## Luồng 1 — Sale end-to-end + giới thiệu ATC (`00:30–09:30`)

| Thời gian | Màn hình | Bấm | Nói |
|---|---|---|---|
| `00:30–01:15` | `Win+3`, `cashier02` | `Thu ngân` → `Quầy Trung Tâm` → chọn ca đúng giờ → mệnh giá `500.000`, số lượng `2` → `Vào ca` | “Thu ngân bắt đầu ca tại Quầy Trung Tâm với một triệu đồng tiền đầu ca.” |
| `01:15–02:30` | `Win+4`, `order01` | `Sơ đồ bàn` → `T01` → `Mở phiếu` → `4` khách → thêm `Phở bò tái ×3`, `Chả giò rế ×1` | “Khách vãng lai vào bàn T01. Phục vụ mở phiếu và ghi nhận ba Phở bò tái cùng một Chả giò rế.” |
| `02:30–03:00` | `Win+4` | `Xem đơn hàng` → `Đang order` → chọn các dòng → `Gửi đi` → chờ toast → `X` | “Khi bấm Gửi đi, hệ thống chốt giá, route món và gửi thông báo đến đúng trạm bếp.” |
| `03:00–04:00` | `Win+6`, `kitchen01` | Chỉ trỏ station `BN — Bếp Nóng`, hàng đợi và Top 8 ATC; không bấm món | “Đây là Bếp Nóng dành riêng cho ATC. Dữ liệu lịch sử đã được dựng trước; thuật toán xếp ưu tiên theo thời hạn chế biến và thời gian còn lại. Sale đang phát sinh ở Bếp Nóng 2 nên không làm thay đổi tập lịch sử hay thứ tự ATC này.” |
| `04:00–05:20` | `Win+5`, `kitchen02` | Xác nhận station `BN2` → đúng ticket `T01` → `Bắt đầu` | “Ticket T01 tự động đến Bếp Nóng 2. Khi bếp bấm Bắt đầu, hệ thống trừ nguyên liệu theo BOM của đúng số lượng món.” |
| `05:20–06:00` | `Win+5` | Đúng ticket `T01` → `Sẵn sàng` | “Sau chế biến, bếp đánh dấu Sẵn sàng để phục vụ nhận món.” |
| `06:00–06:35` | `Win+4`, `order01` | `Chờ lên món` → `T01` → chọn tất cả → `Đã lên món` → `X` | “Phục vụ xác nhận món đã lên bàn; vòng đời món kết thúc ở trạng thái DONE.” |
| `06:35–07:15` | `Win+3`, `cashier02` | Mở `T01` → `Thanh toán` → chỉ chính sách `GIAM10` tự xuất hiện | “Tổng tiền hàng là 306.000 đồng, đủ ngưỡng của GIAM10. Chính sách tự động được áp dụng mà thu ngân không chọn thủ công.” |
| `07:15–07:45` | `Win+3` | `In tạm tính`; chờ toast tạo print job | “Thu ngân in tạm tính để khách kiểm tra trước khi trả tiền.” |
| `07:45–08:25` | `Win+3` | `Thông tin HĐ` → nhập `Nguyễn Minh Anh`, email `minhanh@example.com`, điện thoại `0909123456` → `Lưu`; chọn `Tiền mặt`, nhập đúng số tiền → `Thanh toán` | “Thông tin người mua được lưu trước khi đóng phiếu. Em ghi nhận thanh toán tiền mặt đủ số tiền phải trả.” |
| `08:25–08:55` | `Win+3` | Nếu cấu hình không auto-close: bấm `Kết thúc`; nếu không auto-print: bấm `In hóa đơn` đúng một lần | “Phiếu được đóng và hóa đơn bán hàng được đưa vào hàng đợi in. Em không bấm lặp để tránh in trùng.” |
| `08:55–09:15` | `Win+3` | Mở hóa đơn điện tử của phiếu → `Xuất hóa đơn` → chờ trạng thái phát hành | “Từ snapshot hóa đơn đã đóng, hệ thống gửi dữ liệu chuẩn hóa sang MInvoice và theo dõi trạng thái phát hành.” |
| `09:15–09:30` | `Win+3` | `Ra ca` → nhập tiền cuối ca theo số hệ thống → xác nhận | “Thu ngân kết thúc ca; doanh thu tiền mặt và chênh lệch được đối soát ở cấp drawer.” |

**Điểm dừng:** T01 CLOSED; hóa đơn đã in/phát hành; drawer `cashier02` CLOSED; `Win+6` vẫn giữ nguyên hàng đợi ATC.

## Luồng 2 — Cấu hình Set Menu, giá theo khu và giảm giá manual (`09:30–17:30`)

### A. Tạo Choice Category và Set Menu

| Thời gian | Màn hình | Bấm | Dữ liệu nhập / lời nói |
|---|---|---|---|
| `09:30–10:20` | `Win+2`, `owner` | `Loại lựa chọn` → `Tạo mới` | Tên `Chọn nước uống kèm`; Min `1`; Max `1`; thêm `Coca-Cola lon` giá thêm `0`, `Pepsi lon` giá thêm `0`; kích hoạt → `Lưu`. Nói: “Khách bắt buộc chọn đúng một loại nước, không thu thêm ngoài giá set.” |
| `10:20–11:35` | `Win+2` | `Set Menu` → tìm `CB_TRUA_VAN_PHONG — Set cơm trưa văn phòng` → tick `Là Set Menu` | `Thêm component` → `Cơm gà xối mỡ`, SL `1`, tick `Cố định`; `Đính kèm` → `Chọn nước uống kèm`; `Lưu`. Nói: “Cơm gà xối mỡ là main component cố định và route BN2; nước là lựa chọn bắt buộc do khách quyết định.” |

### B. Tạo variant giá riêng cho Khu VIP

| Thời gian | Màn hình | Bấm | Dữ liệu nhập / lời nói |
|---|---|---|---|
| `11:35–12:35` | `Win+2` | `Bảng giá bán` → chọn `PT-NIEM-YET` → tab `Điều kiện áp dụng` → `Thêm` | Mã `PV-KHU-VIP`; tên `Giá bán Khu VIP`; bỏ `Áp dụng mọi khu`; chọn duy nhất `Khu VIP`; không giới hạn ngày/giờ; kích hoạt → `Lưu`. Nói: “Variant chỉ áp dụng tại Khu VIP, khác Sảnh chính của Sale.” |
| `12:35–13:15` | `Win+2` | Tab `Chi tiết` → tìm `Set cơm trưa văn phòng` → cột `PV-KHU-VIP` nhập `159000` → `Lưu giá (1)` | “Cùng một item có giá 159.000 đồng khi mở phiếu tại Khu VIP; khu khác vẫn lấy giá niêm yết nền.” |

### C. Tạo chính sách giảm giá thủ công

| Thời gian | Màn hình | Bấm | Dữ liệu nhập / lời nói |
|---|---|---|---|
| `13:15–14:30` | `Win+2` | `Chính sách giảm giá` → `Tạo mới` → `Thêm dòng` | Mã `GIAM_SET_2`; tên `Mua 2 set giảm 30.000đ`; loại `Mua ≥ N món Y → giảm`; cách áp dụng `Thu ngân tự chọn`; món `Set cơm trưa văn phòng`; số lượng `2`; khu `Khu VIP`; loại giảm `Số tiền cố định`; giá trị `30000`; kích hoạt → `Lưu`. Nói: “Policy chỉ đủ điều kiện khi một phiếu VIP mua ít nhất hai set và thu ngân phải chủ động chọn.” |

### D. Kiểm chứng trên OMS

| Thời gian | Màn hình | Bấm | Nói |
|---|---|---|---|
| `14:30–15:25` | `Win+7`, `cashier01` | `Vào ca` → `Quầy Trung Tâm` → tiền đầu ca `1.000.000đ` → `Vào ca`; sau đó `Sơ đồ bàn` → khu `Khu VIP` → `VIP1` → `Mở phiếu`, `2` khách → thêm `Set cơm trưa văn phòng ×2`; set thứ nhất chọn Coca-Cola, set thứ hai chọn Pepsi → `Gửi đi` → `X` | “Sau khi ca Sale đã đóng, cashier01 mở ca vận hành tiếp theo. Tại VIP1, POS lấy đúng giá variant 159.000 đồng mỗi set và bắt buộc chọn nước cho từng set.” |
| `15:25–15:55` | `Win+5`, `kitchen02` | `BN2` → ticket `VIP1` → `Bắt đầu` → `Sẵn sàng`; đổi station sang `BL` → xử lý Coca-Cola/Pepsi của `VIP1` → đổi lại `BN2` | “Main component đến Bếp Nóng 2, nước đến Bếp Lạnh. Hai station xử lý độc lập nhưng cùng thuộc một set trên phiếu VIP1.” |
| `15:55–16:25` | `Win+4`, `order01` | `Chờ lên món` → `VIP1` → chọn tất cả → `Đã lên món` → `X` | “Phục vụ xác nhận đủ component và lựa chọn đã lên bàn.” |
| `16:25–17:10` | `Win+7`, `cashier01` | Mở `VIP1` → `Thanh toán` → mở danh sách chính sách → chọn `GIAM_SET_2` → `Áp dụng` | “Hệ thống không tự áp dụng policy này. Khi thu ngân chọn thủ công, điều kiện số lượng hai set được kiểm tra và giảm đúng 30.000 đồng.” |
| `17:10–17:30` | `Win+7` | Thanh toán tiền mặt đủ số tiền → để hệ thống close/print theo cấu hình; đóng panel | “Phiếu VIP1 hoàn tất với giá theo khu và chính sách manual vừa tạo.” |

**Điểm dừng:** VIP1 CLOSED; `PV-KHU-VIP`, `GIAM_SET_2` và `Chọn nước uống kèm` tồn tại; `Win+5` đã trở lại `BN2`; drawer `cashier01` tiếp tục OPEN.

## Luồng 3 — Trả món DONE và hoàn nguyên liệu (`17:30–21:30`)

| Thời gian | Màn hình | Bấm | Nói |
|---|---|---|---|
| `17:30–18:00` | `Win+2`, `owner` | `Tồn kho` → tìm `NVL_MUC_ONG — Mực ống` | “Sau khi Mực chiên giòn của T04 đã được nấu, tồn Mực ống hiện tại là X kilôgam. Đây là mốc trước khi hoàn.” |
| `18:00–19:05` | `Win+7`, `cashier01` | `Sơ đồ bàn` → `T04` → tab chi tiết → dòng `Mực chiên giòn` trạng thái DONE → `Trả hàng` → số lượng `1` → lý do `Chất lượng không đạt` → ghi chú `Khách phản hồi món` → xác nhận | “Chỉ món đã DONE mới đi vào luồng trả sau chế biến. Dòng trả giữ liên kết món gốc, số lượng, lý do và ghi chú.” |
| `19:05–19:35` | `Win+7` | Tab `Đang order` → chọn dòng trả `Mực chiên giòn -1` → `Gửi đi` → chờ toast → `X` | “Dòng trả chỉ tới bếp sau khi em bấm Gửi đi.” |
| `19:35–20:35` | `Win+5`, `kitchen02` | `BN2` → đúng return bàn `T04` → `Xử lý` → chỉ hai lựa chọn `Không hoàn NVL` và `Có hoàn NVL` → chọn `Có hoàn NVL` → `Hoàn full` → `Xác nhận xử lý` | “Bếp quyết định nguyên liệu có thể nhập lại hay không. Tình huống này em chọn Có hoàn NVL và Hoàn full theo BOM của một Mực chiên giòn.” |
| `20:35–21:30` | `Win+2`, `owner` | `Tồn kho` → `Làm mới` → tìm `NVL_MUC_ONG` → mở lịch sử movement nếu cần | “Mực chiên giòn dùng 0,18 kilôgam Mực ống cho một phần. Sau hoàn full, tồn chuyển từ X lên X cộng 0,18 kilôgam và có movement hoàn kho truy vết return.” |

**Điểm dừng:** return đã xử lý; `Mực ống = X + 0,18 kg`. Không thanh toán T04 trong phần demo.

Nếu muốn minh họa nhánh không hoàn nguyên liệu ở buổi khác, reset state T04 trước rồi chọn `Không hoàn NVL`; không thực hiện cả hai nhánh trên cùng một return.

## Luồng 4 — Reservation (`21:30–25:00`)

| Thời gian | Màn hình | Bấm | Nói |
|---|---|---|---|
| `21:30–22:10` | `Win+7`, `cashier01` | `Đặt bàn` → chọn ngày hiện tại → ca đúng giờ → mốc giờ cách hiện tại ít nhất `2 giờ` → `Tạo đặt bàn` | “Thu ngân xem lịch theo ngày, ca và mốc giờ. Cấu hình hiện tại yêu cầu đặt trước tối thiểu hai giờ.” |
| `22:10–23:10` | `Win+7` | Nhập tên `Lê Hoàng Nam`; điện thoại `0908123456`; số khách `4`; ghi chú `Khách đến sớm`; chọn bàn `T02` → `Xác nhận đặt bàn` | “Reservation giữ thông tin khách, thời điểm và bàn T02; bàn này không trùng T01, VIP1 hoặc T04.” |
| `23:10–23:40` | `Win+7` | `Danh sách đặt bàn` → tìm khách `Lê Hoàng Nam` → mở chi tiết | “Danh sách đặt bàn là nơi thu ngân theo dõi trạng thái BOOKED và bàn đã gán.” |
| `23:40–24:35` | `Win+7` | `Check-in khách` → xác nhận bàn `T02` → `Xác nhận check-in & mở bàn` | “Khách đến sớm. Check-in chuyển reservation sang trạng thái đã tiếp nhận và chỉ lúc này hệ thống mới mở ticket gắn với reservation.” |
| `24:35–25:00` | `Win+7` | Chỉ màn menu/ticket T02 → `X` đóng panel | “Từ đây T02 đi tiếp vào cùng luồng order tiêu chuẩn. Em dừng tại điểm mở phiếu để không tạo thêm hàng đợi bếp.” |

**Điểm dừng:** reservation đã check-in; T02 có ticket OPEN nhưng chưa có món; drawer `cashier01` vẫn OPEN.

## Luồng 5 — Báo cáo tháng 7 và AI (`25:00–29:30`)

| Thời gian | Màn hình | Bấm | Nói |
|---|---|---|---|
| `25:00–25:35` | `Win+2`, `owner` | `Báo cáo` → `Báo cáo doanh thu tổng thể` → từ `01/07/2026` đến `31/07/2026` → quầy `Quầy Trung Tâm`, khu/ca `Tất cả` → áp dụng | “Bộ dữ liệu cố định có 31 ngày và 62 phiếu đã đóng trong tháng 7/2026. Nó chỉ dùng năm món vận hành và không tạo order KDS.” |
| `25:35–26:10` | `Win+2` | Tab `Doanh thu` rồi `Danh sách phiếu` | “Doanh thu phân rã tiền hàng, giảm giá, VAT và phương thức thanh toán. Danh sách phiếu cho phép đối soát xuống từng snapshot đã đóng.” |
| `26:10–26:40` | `Win+2` | Tab `Món hàng` rồi `Top bán chạy` | “Báo cáo món tổng hợp số lượng, doanh thu và số phiếu; Top bán chạy xếp hạng các món vận hành. Không có món ATC trong tập này.” |
| `26:40–27:05` | `Win+2` | Tab `Nguyên liệu` | “Nguyên liệu lấy từ movement DEDUCT tháng 7, thể hiện mức tiêu hao thật theo BOM nhưng không làm thay đổi tồn hiện tại của ngày demo.” |
| `27:05–27:45` | `Win+2` | Quay lại `Báo cáo doanh thu tổng thể` → `Phân tích bằng AI` | “Nút Phân tích bằng AI gửi chính dữ liệu và bộ lọc đang xem vào một hội thoại mới, nên phần giải thích bám vào KPI tháng 7 thay vì trả lời chung.” |
| `27:45–28:10` | `Win+2` | Trong AI panel, chỉ phần tóm tắt, xu hướng và cảnh báo | “AI giải thích xu hướng doanh thu, ngày nổi bật và các điểm cần chú ý từ report hiện tại.” |
| `28:10–28:30` | `Win+2` | `+ Mới` → nhập prompt dưới đây → `Gửi` | “Em tạo một session độc lập để hỏi sâu bảy ngày cuối tháng và yêu cầu trực quan hóa.” |
| `28:30–29:30` | `Win+2` | Chỉ câu trả lời và biểu đồ nội tuyến | “Trợ lý trả nhận định, chuỗi doanh thu theo ngày và render biểu đồ đường ngay trong hội thoại để người quản lý kiểm tra.” |

Prompt cố định:

```text
Phân tích doanh thu từng ngày từ 25/07/2026 đến 31/07/2026, nêu ngày cao nhất, ngày thấp nhất và bắt buộc vẽ biểu đồ đường ngay trong đoạn chat.
```

**Điểm dừng:** giữ nguyên báo cáo và biểu đồ AI trên màn hình để kết luận.

## 8. Kết luận (`29:30–30:00`)

Không bấm thêm. Nói:

> “Em đã hoàn thành năm luồng: Sale end-to-end có điều phối ATC, cấu hình Set Menu với giá theo khu và giảm giá thủ công, trả món có quyết định hoàn nguyên liệu, Reservation, cùng báo cáo và AI. ATC được cô lập tại Bếp Nóng; toàn bộ vận hành trực tiếp đi Bếp Nóng 2; lịch sử tháng 7 không tạo hàng đợi bếp. Các luồng dùng bàn và state riêng nên có thể chuẩn bị, chạy và phục hồi độc lập.”

## 9. Checklist bắt buộc trước giờ bảo vệ

- [ ] `Win+1…Win+7` đúng profile, tài khoản và màn hình chờ.
- [ ] API health `200`; `db-config.sql` đã chạy; Azure OpenAI, MInvoice, Print Service đã smoke-test.
- [ ] `Seed__Demo=false`, `Seed__PresentationBaseline=false`, `Seed__PresentationReportHistory=false` sau lần seed đầu.
- [ ] Báo cáo `01/07/2026–31/07/2026` có 31 ngày, 62 phiếu, CASH và QR.
- [ ] Báo cáo tháng 7 chỉ có 5 món vận hành, không có 9 món ATC.
- [ ] Database không có `Order`/`OrderItem` mang mã `RPT-202607-*`; KDS không có ticket báo cáo.
- [ ] `Win+6` là `kitchen01`, station `BN`; ATC Top 8 hiển thị đúng rehearsal; không có operational row.
- [ ] `Win+5` là `kitchen02`, station `BN2`; không có ticket lạ trước Sale.
- [ ] T01, VIP1, T02 trống và không khóa.
- [ ] T04 OPEN/unpaid; `Mực chiên giòn ×1` DONE; đã ghi lại `X kg` Mực ống.
- [ ] Trước khi bắt đầu Luồng 1, cả drawer `cashier02` và `cashier01` đều CLOSED; T04 vẫn OPEN để được tự chuyển sang drawer kế tiếp.
- [ ] `Set cơm trưa văn phòng` chưa là Set Menu.
- [ ] Chưa có `Chọn nước uống kèm`, `PV-KHU-VIP`, `GIAM_SET_2`.
- [ ] `GIAM10` active và auto; tổng Sale `Phở bò tái ×3 + Chả giò rế ×1 = 306.000đ` trước VAT/giảm giá.
- [ ] In tạm tính, auto-close/auto-print và MInvoice đã được rehearsal đúng một lần, không in/phát hành lặp.
- [ ] Reservation tạo được ở thời điểm cách hiện tại ít nhất 2 giờ và check-in mở được T02 bằng drawer `cashier01`.
- [ ] Prompt AI cố định đã chạy thử và render biểu đồ đường trong chat.

## 10. Cứu hộ nhanh

| Sự cố | Xử lý |
|---|---|
| ATC sai thứ tự hoặc thiếu dữ liệu | Dừng thao tác `Win+6`; chạy lại đúng hai script ATC; kiểm tra output rồi refresh KDS. Không sửa món ATC qua OMS. |
| Sale đi nhầm `BN` | Dừng demo Sale; kiểm tra route của đúng món. Không xử lý operational row trên màn ATC. |
| T01/VIP1/T02 bị khóa | Đóng tất cả panel bằng `X`, chờ poll/refresh; không đổi sang bàn thuộc luồng khác. |
| `GIAM10` không tự áp dụng | Kiểm tra subtotal 306.000đ và trạng thái policy; không chọn GIAM10 thủ công để giả lập. |
| Variant VIP không lên giá 159.000đ | Kiểm tra ticket đúng `VIP1/Khu VIP`, `PV-KHU-VIP` active và giá đã bấm `Lưu giá (1)`. |
| `GIAM_SET_2` không đủ điều kiện | Kiểm tra phiếu có đúng `Set cơm trưa văn phòng ×2`, policy manual, khu VIP và fixed amount 30.000đ. |
| Return không xuất hiện | Kiểm tra dòng âm đã bấm `Gửi đi`, món gốc DONE và đang xem `BN2`, đúng bàn T04. |
| Tồn không tăng 0,18 kg | Mở lịch sử movement, kiểm tra đã chọn `Có hoàn NVL` + `Hoàn full`; không tạo điều chỉnh tay để che lỗi. |
| Reservation không tạo được | Chọn mốc giờ cách hiện tại ít nhất 2 giờ; kiểm tra T02 trống. |
| Reservation check-in không mở phiếu | Kiểm tra drawer `cashier01` còn OPEN tại Quầy Trung Tâm. |
| Báo cáo tháng 7 trống | Kiểm tra flag report history đã chạy một lần và filter đúng `01/07/2026–31/07/2026`; không bật `Seed__Demo`. |
| AI chậm | Giữ report hiện tại; mở hội thoại rehearsal có cùng bộ lọc và đúng prompt cố định. |
