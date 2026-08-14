# Thiết kế cô lập ATC và các luồng vận hành bằng hai trạm bếp

## 1. Mục tiêu

Tích hợp phần trình bày ATC trực tiếp vào runbook bảo vệ 30 phút, đồng thời bảo đảm dữ liệu ATC không bị thay đổi bởi năm luồng nghiệp vụ còn lại.

Thiết kế sử dụng hai trạm bếp độc lập:

- `BN — Bếp Nóng`: trạm hiện có, giữ nguyên tên và chỉ dùng cho ATC.
- `BN2 — Bếp Nóng 2`: trạm mới, dùng cho Sale, Set Menu, xử lý món trả và dữ liệu báo cáo.

Không đổi tên `Bếp Nóng` thành `Bếp Nóng 1` trên hệ thống. Cụm “Bếp Nóng 1” chỉ là cách phân biệt trong trao đổi, không phải master data.

## 2. Phạm vi thay đổi

### Trong phạm vi

1. Đổi runbook từ năm phần trình bày thành sáu phần trong cùng 30 phút:
   - Sale end-to-end.
   - ATC trên KDS.
   - Cấu hình bán hàng.
   - Quản lý kho.
   - Ghép phiếu và trả món.
   - Báo cáo và AI.
2. Bổ sung hướng dẫn tạo toàn bộ dữ liệu của năm luồng nghiệp vụ bằng ERP/OMS.
3. Tạo và cấu hình `Bếp Nóng 2` bằng ERP.
4. Chuyển các món ngoài ATC được runbook sử dụng sang `Bếp Nóng 2`.
5. Giới hạn script lịch sử ATC chỉ còn chín món ATC.
6. Tạo hai phiên KDS riêng, mỗi phiên cố định một tài khoản và một trạm bếp.
7. Thêm checklist ngăn chín món ATC xuất hiện trong năm luồng còn lại.

### Ngoài phạm vi

- Không thay đổi công thức hoặc mã nguồn thuật toán ATC.
- Không tạo tính năng mới trên ERP/OMS.
- Không dùng SQL để dựng dữ liệu Sale, Set Menu, Kho, Ghép/Trả hoặc Báo cáo.
- Không đổi mã hoặc tên của trạm `BN — Bếp Nóng` hiện có.
- Không tự động xóa phiếu nghiệp vụ thật để làm sạch KDS.

## 3. Phương án được chọn

ATC là một phần trình bày độc lập đặt ngay sau Sale. Runbook được đổi thành sáu luồng thay vì nhúng ATC vào giữa thao tác xử lý bàn T01.

Lý do:

- Hội đồng nhìn thấy rõ Sale gửi món đến `Bếp Nóng 2`, còn ATC sử dụng hàng đợi riêng tại `Bếp Nóng`.
- Dữ liệu ATC không bị hiểu nhầm là dữ liệu vừa tạo bởi bàn T01.
- Có thể diễn tập hoặc reset ATC độc lập mà không làm mất phiếu của các luồng nghiệp vụ.
- Nếu ATC gặp lỗi, có thể bỏ qua phần đó mà không chặn Sale hoặc xử lý món trả.

## 4. Ranh giới dữ liệu trạm bếp

| Trạm | Code | Vai trò | Nguồn tạo dữ liệu |
|---|---|---|---|
| Bếp Nóng | `BN` | Chỉ trình bày ATC | Hai script ATC được kiểm soát |
| Bếp Nóng 2 | `BN2` | Năm luồng vận hành | ERP và OMS |
| Bếp Lạnh | `BL` | Đồ uống/món lạnh hiện có | ERP và OMS |

### 4.1. Danh sách độc quyền của ATC

| ID | Mã món | Tên món |
|---:|---|---|
| 5 | `KV_GOI_005` | Nộm sứa hoa chuối |
| 10 | `KV_GOI_010` | Gỏi tôm càng |
| 12 | `KV_GOI_012` | Gỏi gà xé phay |
| 42 | `MC_COM_042` | Cơm gà Hải Nam |
| 60 | `MC_PHO_060` | Phở gà |
| 62 | `MC_PHO_062` | Bún bò Huế |
| 76 | `MC_MI_076` | Mì xào hải sản |
| 89 | `LN_LAU_089` | Lẩu hải sản |
| 91 | `LN_LAU_091` | Lẩu riêu cua bắp bò |

Các món này phải:

- Giữ `Trạm bếp = BN — Bếp Nóng`.
- Không được order trong năm luồng nghiệp vụ.
- Không được dùng làm component hoặc modifier của Set Menu ngoài ATC.
- Không được dùng để tạo dữ liệu báo cáo bảy ngày.
- Không được bấm `Bắt đầu`, `Sẵn sàng` hoặc `Xong` ngoài phần ATC.
- Không bị chỉnh `PrepMinutes` trong lúc chuẩn bị năm luồng nghiệp vụ.

### 4.2. Danh sách vận hành tại Bếp Nóng 2

| ID | Mã món | Tên món | Nơi sử dụng |
|---:|---|---|---|
| 13 | `KV_CHIEN_013` | Chả giò rế | Sale, ghép/trả, báo cáo |
| 17 | `KV_CHIEN_017` | Mực chiên giòn | Báo cáo |
| 37 | `MC_COM_037` | Cơm gà xối mỡ | Set Menu, báo cáo |
| 57 | `MC_PHO_057` | Phở bò tái | Sale, ghép/trả, báo cáo |
| 63 | `MC_PHO_063` | Bún chả Hà Nội | Báo cáo |

Năm món này phải được chuyển sang `BN2 — Bếp Nóng 2` bằng ERP trước khi dựng phiếu.

`CB_TRUA_VAN_PHONG — Set cơm trưa văn phòng` là container Set Menu nên để `Trạm bếp = (Không)`. Component `Cơm gà xối mỡ` mới là dòng được gửi đến `Bếp Nóng 2`.

`Coca-Cola lon` và `Pepsi lon` tiếp tục thuộc `Bếp Lạnh`; không chuyển đồ uống sang bếp nóng.

### 4.3. Danh sách bàn độc quyền của ATC

| Bàn | Khu vực | Món hiển thị trên KDS |
|---|---|---|
| `T08` | Sảnh chính | Lẩu hải sản; Cơm gà Hải Nam |
| `T09` | Sảnh chính | Nộm sứa hoa chuối; Gỏi tôm càng |
| `T10` | Sảnh chính | Phở gà; Lẩu riêu cua bắp bò |
| `VIP3` | Khu VIP | Mì xào hải sản — Hối |
| `VIP4` | Khu VIP | Gỏi gà xé phay; Bún bò Huế — Ghim |

Năm bàn này chỉ làm ngữ cảnh hiển thị cho hàng đợi ATC. Sale tiếp tục dùng `T01`, cấu hình dùng `VIP1`, còn ghép/trả dùng `T04–T05` và dự phòng `T06–T07`. Script ATC không được tạo phiếu tại bất kỳ bàn vận hành nào.

## 5. Chuẩn bị master data bằng ERP

Mọi bước trong mục này dùng NextERP, tài khoản `owner / 123`.

### 5.1. Tạo Bếp Nóng 2

- Trang: Desktop ERP → `Bếp con`.
- Bấm `Tạo mới`.
- Nhập:
  - Code: `BN2`.
  - Tên hiển thị: `Bếp Nóng 2`.
  - Mô tả: `Bếp xử lý các luồng vận hành bán hàng`.
  - Thứ tự hiển thị: `2`.
  - Kích hoạt: có.
- Bấm `Lưu`.
- Tìm `BN2` trong danh sách và xác nhận trạng thái `Đang dùng`.

### 5.2. Chuyển món vận hành sang Bếp Nóng 2

Thực hiện lần lượt cho năm món ở mục 4.2:

- Trang: Desktop ERP → `Hàng hóa / Dịch vụ`.
- Chọn đúng nhóm món trong cây danh mục.
- Bấm vào dòng món để mở `Sửa Item`.
- Tab `Thông tin`.
- Trường `Trạm bếp`: chọn `BN2 — Bếp Nóng 2`.
- Bấm `Lưu`.
- Mở lại món và xác nhận giá trị đã được lưu.

### 5.3. Kiểm tra khóa dữ liệu ATC

Thực hiện tại Desktop ERP → `Hàng hóa / Dịch vụ`:

- Mở lần lượt chín món ở mục 4.1.
- Xác nhận `Trạm bếp = BN — Bếp Nóng`.
- Xác nhận `Thời gian nấu` đúng cột `PrepMinutes` trong bảng dữ liệu ATC của runbook. Không đối chiếu trường này với cột trung vị lịch sử vì hai giá trị được phép khác nhau.
- Không bấm `Lưu` nếu không có thay đổi cần thiết.

### 5.4. Tạo bàn dùng cho luồng nâng cao

- Trang: Desktop ERP → `Bàn / Phòng / Máy` → tab `Bàn`.
- Chọn `Quầy Trung Tâm` và `Sảnh chính`.
- Bấm `Tạo nhiều`.
- Nhập prefix `T0`, số bắt đầu `4`, số lượng `4`, số ghế `4`, kích hoạt.
- Kiểm tra dòng xem trước phải hiển thị `T04 → T07`. Nếu không đúng, không bấm lưu.
- Bấm `Lưu`.
- Xác nhận có `T04`, `T05`, `T06`, `T07` và không có mã trùng.

### 5.5. Tạo bàn độc quyền của ATC

- Trang: Desktop ERP → `Bàn / Phòng / Máy` → tab `Bàn`.
- Tại `Quầy Trung Tâm` và `Sảnh chính`, bấm `Tạo nhiều`.
- Nhập prefix `T`, số bắt đầu `8`, số lượng `3`, số ghế `4`, kích hoạt.
- Kiểm tra xem trước phải hiển thị `T08 → T10`, sau đó bấm `Lưu`.
- Chuyển sang `Quầy Trung Tâm` và `Khu VIP`, bấm `Tạo nhiều`.
- Nhập prefix `VIP`, số bắt đầu `3`, số lượng `2`, số ghế `6`, kích hoạt.
- Kiểm tra xem trước phải hiển thị `VIP3 → VIP4`, sau đó bấm `Lưu`.
- Xác nhận năm bàn không có phiếu mở trước khi chạy script ATC lần đầu.

### 5.6. Tạo hai máy POS

- Trang: Desktop ERP → `Bàn / Phòng / Máy` → tab `Máy POS bán hàng`.
- Bấm `Tạo máy mới`.
- Tạo `POS-QUAY-TRUNG-TAM-01`, bấm `Tạo`, sao chép token vào profile `CASHIER-01` tại OMS `/cau-hinh-may-pos`.
- Lặp lại với `POS-QUAY-TRUNG-TAM-02` cho profile `CASHIER-02`.
- Không dùng chung token cho hai profile.

## 6. Chuẩn bị dữ liệu từng luồng không dùng SQL

Runbook phải bổ sung bảng cho từng dữ liệu, gồm các cột: `Ứng dụng`, `Tài khoản`, `Trang`, `Thao tác`, `Kết quả/state cần đạt`.

### 6.1. Luồng Sale

- ERP `Hàng hóa / Dịch vụ`: xác nhận `Phở bò tái` và `Chả giò rế` thuộc `Bếp Nóng 2`.
- ERP `Chính sách giảm giá`: kiểm tra `GIAM10` đang active, tự động, ngưỡng bill 200.000đ.
- OMS Phục vụ bàn `order01`: kiểm tra T01 không có panel/khóa và không có phiếu mở.
- OMS Thu ngân `cashier02`: kiểm tra không có drawer đang mở.
- KDS vận hành: `kitchen02` đăng nhập `Bếp Nóng 2`.

### 6.2. Luồng cấu hình bán hàng

- ERP `Hàng hóa / Dịch vụ`: tạo trước `CB_TRUA_VAN_PHONG — Set cơm trưa văn phòng` dưới nhóm hàng bán, active, `Trạm bếp = (Không)`, chưa là Set Menu.
- ERP `Bảng giá bán`: gán giá mặc định 149.000đ cho item trên.
- ERP `Hàng hóa / Dịch vụ`: xác nhận `Cơm gà xối mỡ` thuộc `Bếp Nóng 2`.
- OMS Phục vụ bàn hoặc Thu ngân: mở sẵn phiếu VIP1, một khách, ghi chú `Khách lẻ khu VIP`, không payment.
- Các đối tượng được tạo trên sân khấu (`PV-VIP-UUDAI`, `Chọn nước dùng kèm`, `UUDAI_VIP5`) phải chưa tồn tại.

Phiếu VIP1 có thể tạo một dòng đang chờ tại `Bếp Nóng 2` sau khi gửi Set Menu. Dòng này không ảnh hưởng ATC vì khác trạm và khác item ID. Runbook phải yêu cầu tìm món trả của T05 theo đúng bàn trong Luồng 4, không dựa vào giả định KDS vận hành hoàn toàn trống.

### 6.3. Luồng kho

- ERP `Hàng hóa / Dịch vụ`: chọn nhóm nguyên vật liệu → `Tạo mới Item`.
- Tạo `NVL_GAO_ST25 — Gạo ST25`, ĐVT `kg`, bật `Quản kho`, `Trạm bếp = (Không)`, tắt `Có recipe`, active.
- Lưu và mở lại item → tab `Quy đổi đơn vị` → `Thêm quy đổi đầu tiên` hoặc `Thêm`.
- Chọn `g — Gam`, nhập `1 g = 0,001 kg`, kích hoạt → `Lưu`.
- ERP `Nhập/Xuất kho`: chọn Gạo ST25, loại `Nhập kho`, số lượng `10`, đơn vị `kg`, lý do `Tồn đầu phục vụ bảo vệ` → `Ghi nhập/xuất`.
- ERP `Tồn kho`: xác nhận tồn đúng `10 kg`.
- Không gắn Gạo ST25 vào BOM của bất kỳ món nào.

### 6.4. Luồng ghép phiếu và trả món

- ERP `Bàn / Phòng / Máy`: tạo T04–T07 theo mục 5.4.
- OMS Phục vụ bàn `order02`: mở T04 và T05.
- T04: order `Chả giò rế ×1`, gửi bếp.
- T05: order `Phở bò tái ×2`, gửi bếp.
- KDS `kitchen02` tại `Bếp Nóng 2`: bấm `Bắt đầu` rồi `Sẵn sàng` cho hai bàn.
- OMS Phục vụ bàn `order02`: `Chờ lên món` → `Đã lên món`.
- Đóng toàn bộ panel, đăng xuất `order02`.
- Xác nhận hai phiếu OPEN, không payment và các món DONE.

### 6.5. Dữ liệu báo cáo bảy ngày

Không backdate hoặc insert SQL. Dữ liệu phải được tạo bằng giao dịch thật trên OMS trong bảy ngày trước bảo vệ:

- Từ `D-7` đến `D-1`, mỗi ngày tạo và đóng ít nhất hai phiếu.
- Chỉ sử dụng: `Phở bò tái`, `Chả giò rế`, `Cơm gà xối mỡ`, `Mực chiên giòn`, `Bún chả Hà Nội`.
- Món bếp được xử lý tại `Bếp Nóng 2` bằng `kitchen02`.
- Mỗi ngày phải có doanh thu khác 0.
- Có cả thanh toán tiền mặt và ít nhất một phương thức không tiền mặt nếu hệ thống đã cấu hình.
- Trước ngày bảo vệ, ERP `Báo cáo` phải hiển thị đủ bảy điểm doanh thu và tối thiểu năm món.
- Không dùng chín món ATC trong các phiếu này.

## 7. Hai phiên KDS độc lập

| Phím | Cửa sổ/profile | Tài khoản | Trạm được chọn | Dùng cho |
|---|---|---|---|---|
| `Win+5` | `KITCHEN-OPS` | `kitchen02 / 123` | `Bếp Nóng 2` | Sale và món trả |
| `Win+6` | `KITCHEN-ATC` | `kitchen01 / 123` | `Bếp Nóng` | Chỉ ATC |
| `Win+7` | `CASHIER-OPS` | `cashier01 / 123` | Quầy Trung Tâm | Cấu hình và ghép/trả |

Hai phiên KDS phải dùng hai browser profile tách biệt để localStorage và JWT không ghi đè trạm bếp của nhau. Có thể dùng hai shortcut profile Chrome/Edge riêng nhưng phải ghim thành hai biểu tượng taskbar độc lập và kiểm tra `Win+5`, `Win+6` trước ngày bảo vệ.

## 8. Phạm vi script ATC

### 8.1. Script lịch sử

`Rpom-backend/scripts/atc_demo_seed.sql` phải:

- Chỉ tạo lịch sử cho chín item ID ở mục 4.1.
- Tạo đúng bảy mẫu/món, tổng cộng 63 dòng `__ATC_SEED__`.
- Không tạo lịch sử cho các món được chuyển sang `Bếp Nóng 2`.
- Kiểm tra cả ID, tên món và `kitchen_station.code = 'BN'` trước khi insert.
- Xóa và tạo lại chỉ những dòng có marker `__ATC_SEED__`.
- Giữ đúng `PrepMinutes` và trung vị đã chốt trong runbook ATC.

### 8.2. Script hàng đợi

`Rpom-backend/scripts/atc_demo_scenario.sql` phải:

- Chỉ tạo hàng đợi tại `BN — Bếp Nóng`.
- Chỉ dùng chín item ID ở mục 4.1.
- Chỉ tạo phiếu tại `T08`, `T09`, `T10`, `VIP3`, `VIP4`; không dùng `T01`, `VIP1` hoặc `T04–T07`.
- Chỉ lấy cash-drawer context thuộc `Quầy Trung Tâm`; không lấy session mới nhất của quầy khác.
- Tự xóa hàng đợi ATC cũ có marker `__ATC_KDS__` trước khi tạo lại.
- Dừng với lỗi rõ ràng nếu `Bếp Nóng` có món active ngoài tập ATC thay vì xóa món đó.
- Không đọc hoặc thay đổi hàng đợi tại `Bếp Nóng 2`.
- Sau mỗi lần chạy lại, tạo đúng 9 món PENDING và Top 8 cố định như runbook ATC.

### 8.3. Ngoại lệ duy nhất cho quy tắc không dùng SQL

Chỉ hai script trên được phép dùng để dựng ATC. Mọi master data và dữ liệu của năm luồng nghiệp vụ phải tạo bằng ERP/OMS.

## 9. Timeline 30 phút

| Thời gian | Phần trình bày | Trạm bếp |
|---|---|---|
| 00:00–00:30 | Giới thiệu sáu luồng | — |
| 00:30–09:30 | Luồng 1 — Sale end-to-end | Bếp Nóng 2 |
| 09:30–13:30 | Luồng 2 — ATC trên KDS | Bếp Nóng |
| 13:30–19:30 | Luồng 3 — Cấu hình bán hàng | Bếp Nóng 2 cho component nếu gửi |
| 19:30–22:00 | Luồng 4 — Kho và quy đổi | Không trạm bếp |
| 22:00–25:30 | Luồng 5 — Ghép phiếu và trả món | Bếp Nóng 2 |
| 25:30–29:30 | Luồng 6 — Báo cáo và AI | Dữ liệu lịch sử Bếp Nóng 2 |
| 29:30–30:00 | Kết luận | — |

Runbook phải đổi toàn bộ số thứ tự, mục lục, slide chuyển cảnh và câu kết luận từ năm luồng sang sáu luồng.

## 10. Luồng chuyển màn hình ATC

1. Kết thúc Sale và đóng panel T01.
2. `Win+1`: slide so sánh hai trạm bếp.
3. `Win+6`: KDS `kitchen01`, `Bếp Nóng`, tab `Chưa làm`.
4. Thực hiện kịch bản ATC bốn phút từ runbook riêng:
   - Chỉ món gửi sớm nhất `Lẩu hải sản` nhưng không thuộc Top 8.
   - Chỉ `Hối > Ghim > điểm ATC`.
   - Bấm chip Mì xào hải sản → `Bắt đầu`.
   - Bỏ ghim VIP4 để thấy tính lại thứ hạng.
   - Bấm món ATC tự nhiên đứng đầu → `Bắt đầu`.
   - Không bấm `Xong`.
5. `Win+1`: slide Luồng cấu hình.
6. Không chuyển profile `KITCHEN-ATC` sang `Bếp Nóng 2` trong suốt buổi bảo vệ.

## 11. Reset và diễn tập

### ATC

- Chạy lại script hàng đợi để xóa và tạo lại các phiếu `__ATC_KDS__`.
- Chạy lại script lịch sử khi cần phục hồi 63 mẫu.
- Khởi động lại API sau khi tạo lại lịch sử để xóa cache estimator.
- Không bấm `Xong` trong phần ATC.

### Năm luồng nghiệp vụ

- Không reset bằng SQL.
- Sale: đóng/hủy phiếu qua OMS và đưa drawer về trạng thái chuẩn qua nghiệp vụ vào/ra ca.
- Cấu hình: xóa/tắt đối tượng bằng đúng trang ERP nếu cần diễn tập lại; ưu tiên phục hồi snapshot ứng dụng.
- Kho: dùng movement bù, không xóa lịch sử.
- Ghép/trả: dùng T06–T07 hoặc phục hồi snapshot vì không đảo merge/refund bằng SQL.
- Báo cáo: giữ lịch sử thật; không xóa sau diễn tập.

## 12. Kiểm tra và tiêu chí chấp nhận

### Cổng cấu hình trước demo

- Backend env production từ `CapstoneProject\deploy-config\production\prod.env` phải được đặt trước khi khởi động `compose.prod.yaml`; NextERP env phải được copy trước khi build frontend.
- Chỉ nạp `deploy-config\local\db-config.sql` sau khi API health trả `200`, vì script chỉ `UPDATE` các row do `ConfigValueSeeder` tạo; chạy sau riêng `AccessSeeder` có thể cập nhật `0` row.
- Sau khi nạp SQL phải restart API và smoke-test Azure OpenAI, MInvoice và đăng nhập Print Service.
- Không demo tra cứu mã số thuế khi `einvoice.taxlookup_api_key` còn trống.

### Kiểm tra master data

- Có đúng `BN — Bếp Nóng`, `BN2 — Bếp Nóng 2`, `BL — Bếp Lạnh` đang active.
- Các tài khoản `owner`, `cashier02`, `cashier01`, `order01`, `order02`, `kitchen01`, `kitchen02` đều active và không bị khóa.
- Có `T08`, `T09`, `T10`, `VIP3`, `VIP4` active và dành riêng cho ATC.
- Chín món ATC thuộc BN.
- Năm món vận hành thuộc BN2.
- Đồ uống vẫn thuộc BL.

### Kiểm tra KDS

- Order `Phở bò tái` từ T01 chỉ xuất hiện trên KDS Bếp Nóng 2.
- Order `Chả giò rế` từ T01 chỉ xuất hiện trên KDS Bếp Nóng 2.
- KDS Bếp Nóng không hiển thị T01 hoặc T04/T05.
- KDS Bếp Nóng chỉ hiển thị các phiếu ATC tại T08/T09/T10/VIP3/VIP4.
- KDS Bếp Nóng 2 không hiển thị hàng đợi ATC.

### Kiểm tra lịch sử ATC

- Có đúng 63 dòng `__ATC_SEED__` cho chín item ID.
- Không có dòng `__ATC_SEED__` cho item ID 13, 17, 37, 57 hoặc 63.
- Trung vị chín món đúng bảng ATC.
- Chạy lại script không làm tăng tổng số dòng lịch sử quá 63.

### Kiểm tra hàng đợi ATC

- Có đúng 9 món PENDING tại BN.
- Năm phiếu ATC chỉ thuộc T08/T09/T10/VIP3/VIP4.
- Top 8 đúng thứ tự đã chốt.
- Lẩu hải sản nằm ngoài Top 8.
- Hàng đợi BN2 không thay đổi trước và sau khi reset ATC.

### Kiểm tra runbook

- Mỗi dữ liệu chuẩn bị đều ghi rõ ERP hay OMS, tài khoản, trang, nút và state cần đạt.
- Không có hướng dẫn SQL ngoài hai script ATC.
- Không có món ATC trong năm luồng nghiệp vụ hoặc dữ liệu báo cáo.
- Mọi bước KDS Sale/Return chỉ `Bếp Nóng 2` và `kitchen02`.
- Mọi bước KDS ATC chỉ `Bếp Nóng` và `kitchen01`.
- Timeline cộng đúng 30 phút.
