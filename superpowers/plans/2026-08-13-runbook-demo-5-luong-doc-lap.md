# Runbook demo bảo vệ RPOM — 6 luồng độc lập trong 30 phút

**Mục tiêu:** Trình bày sáu luồng trong một buổi liên tục 30 phút, nhưng mọi data state vẫn phục hồi độc lập. Sale và các luồng vận hành đi qua `BN2 — Bếp Nóng 2`; `BN — Bếp Nóng` chỉ dành cho ATC.

**Quy tắc khóa:** Không đổi tên `BN — Bếp Nóng`; không đưa món ATC sang `BN2`; không mở năm bàn ATC bằng OMS. Mọi preparation ngoài ATC thực hiện bằng UI NextERP/OMS, không dùng SQL.

---

## 1. Timeline khóa cứng

| Thời gian | Nội dung |
|---|---|
| 00:00–00:30 | Giới thiệu sáu luồng |
| 00:30–09:30 | Luồng 1 — Sale end-to-end tại Bếp Nóng 2 |
| 09:30–13:30 | Luồng 2 — ATC trên KDS Bếp Nóng |
| 13:30–19:30 | Luồng 3 — Cấu hình bán hàng và kiểm chứng trên POS |
| 19:30–22:00 | Luồng 4 — Kho và quy đổi đơn vị |
| 22:00–25:30 | Luồng 5 — Ghép phiếu và trả món |
| 25:30–29:30 | Luồng 6 — Báo cáo và AI |
| 29:30–30:00 | Kết luận |

Sáu đoạn là một phần trình bày liên tục; trạng thái dữ liệu của từng đoạn phải độc lập và có thể phục hồi mà không phá đoạn khác. ATC đứng ngay sau Sale để chứng minh hai hàng đợi bếp độc lập.

## 2. Cửa sổ Windows cố định

Đặt Windows ở chế độ `Duplicate`, ghim đúng bảy entry dưới đây, và đóng ứng dụng không dùng. Chỉ chuyển cảnh bằng `Win+1` đến `Win+7`; không dùng `Alt+Tab` vì thứ tự cửa sổ có thể thay đổi.

| Phím | Profile/cửa sổ | Tài khoản | Trạng thái đầu |
|---|---|---|---|
| `Win+1` | PowerPoint | — | Slide tổng quan sáu luồng |
| `Win+2` | Chrome `ERP-OWNER` | `owner / 123` | NextERP Desktop |
| `Win+3` | Edge `CASHIER-01` | `cashier02 / 123` | Màn hình Vào ca |
| `Win+4` | Firefox `ORDER-01` | `order01 / 123` | Sơ đồ bàn |
| `Win+5` | Brave `KITCHEN-OPS` | `kitchen02 / 123` | Bếp Nóng 2, tab Chưa làm |
| `Win+6` | Chrome/Edge profile `KITCHEN-ATC` | `kitchen01 / 123` | Bếp Nóng, tab Chưa làm |
| `Win+7` | Opera `CASHIER-OPS` | `cashier01 / 123` | Sơ đồ bàn, drawer đã mở |

- Khi rời một bàn OMS, bấm dấu `X` đóng panel trước khi đổi vai trò để giải phóng khóa bàn.
- Không dùng chung browser profile cho KDS: localStorage và JWT phải tách riêng giữa `KITCHEN-OPS`/`kitchen02`/`BN2` và `KITCHEN-ATC`/`kitchen01`/`BN`.
- Không đăng xuất trong lúc trình bày, trừ `cashier02` sau khi đã ra ca.

## 3. Ranh giới trạm bếp, món và bàn

| Phạm vi độc quyền | ID/món hoặc bàn | Ràng buộc |
|---|---|---|
| ATC / `BN — Bếp Nóng` | 5 Nộm sứa hoa chuối; 10 Gỏi tôm càng; 12 Gỏi gà xé phay; 42 Cơm gà Hải Nam; 60 Phở gà; 62 Bún bò Huế; 76 Mì xào hải sản; 89 Lẩu hải sản; 91 Lẩu riêu cua bắp bò | Chỉ ATC; giữ tại `BN`, không order, component, modifier, báo cáo hoặc thao tác KDS ở các luồng khác. |
| Operations / `BN2 — Bếp Nóng 2` | 13 Chả giò rế; 17 Mực chiên giòn; 37 Cơm gà xối mỡ; 57 Phở bò tái; 63 Bún chả Hà Nội | Chỉ dùng cho Sale, Set Menu, ghép/trả và báo cáo; `kitchen02` xử lý tại `BN2`. |
| ATC / bàn | `T08`, `T09`, `T10`, `VIP3`, `VIP4` | Active, không có operational ticket; không mở qua OMS; chỉ `atc_demo_scenario.sql` tạo presentation ticket có marker `__ATC_KDS__`. |
| Sale | `T01` | Chỉ dùng T01; nếu state sai, phục hồi T01 qua OMS hoặc snapshot đã chuẩn bị trước luồng. |
| Cấu hình | `VIP1` | Chỉ dùng VIP1. |
| Ghép-trả | `T04`, `T05`; dự phòng `T06`, `T07` | `T04`/`T05` là cặp chính; `T06`/`T07` chỉ là backup ghép-trả. |

Sau Luồng 3, `CB_TRUA_VAN_PHONG — Set cơm trưa văn phòng` là Set Menu container, nên `Trạm bếp = (Không)`; component `Cơm gà xối mỡ` mới route về `BN2`. Trước Luồng 3, nó là ordinary item với cùng `Trạm bếp = (Không)`. `Coca-Cola lon` và `Pepsi lon` vẫn ở `BL — Bếp Lạnh`.

### 3.1. Khóa `PrepMinutes` của ATC

| ID | Món | `PrepMinutes` phải giữ | Trạm |
|---:|---|---:|---|
| 5 | Nộm sứa hoa chuối | 5 | `BN` |
| 10 | Gỏi tôm càng | 5 | `BN` |
| 12 | Gỏi gà xé phay | 5 | `BN` |
| 42 | Cơm gà Hải Nam | 15 | `BN` |
| 60 | Phở gà | 12 | `BN` |
| 62 | Bún bò Huế | 12 | `BN` |
| 76 | Mì xào hải sản | 10 | `BN` |
| 89 | Lẩu hải sản | 25 | `BN` |
| 91 | Lẩu riêu cua bắp bò | 25 | `BN` |

### 3.2. Cổng cấu hình runtime và production bắt buộc

Bộ cấu hình thật nằm tại `CapstoneProject\deploy-config` trên máy Windows dùng để chuẩn bị demo:

- `deploy-config\production\prod.env`: biến môi trường backend production; đối chiếu và đặt tại `/etc/rpom/prod.env` **trước khi** chạy `compose.prod.yaml`.
- `deploy-config\production\nexterp.env.production`: copy thành `NextERP\.env.production` **trước khi** build NextERP.
- `deploy-config\local\db-config.sql`: nạp credential Azure OpenAI và MInvoice vào `config_values` **sau khi** toàn bộ essential seed hoàn tất.
- `deploy-config\local\apply-local.sh`: chỉ dùng cho Docker local qua Git Bash/WSL; script copy env frontend và nạp `db-config.sql`.

Không chạy `db-config.sql` ngay sau riêng `AccessSeeder`: file chỉ có lệnh `UPDATE`, trong khi các row `config_values` được tạo sau đó bởi `ConfigValueSeeder`. Thứ tự bắt buộc trên database production mới là:

1. Đặt backend/frontend env đúng môi trường; giữ `Seed__Demo=false`, tạm đặt `Seed__PresentationBaseline=true` trong `/etc/rpom/prod.env`.
2. Chạy `docker compose --env-file /etc/rpom/prod.env -f compose.prod.yaml up -d --build api`; backend tự chạy migration, essential seed rồi presentation baseline seed.
3. Kiểm tra log có `Presentation baseline seed completed.` và health trả `200`.
4. Đổi ngay `Seed__PresentationBaseline=false`, chạy lại `docker compose --env-file /etc/rpom/prod.env -f compose.prod.yaml up -d --force-recreate api`; từ đây không bật lại cờ sau khi đã tạo cấu hình live.
5. Chạy `docker exec -i rpom-postgres psql -U postgres -d rpom -v ON_ERROR_STOP=1 < ../deploy-config/local/db-config.sql` trên server triển khai; restart API để xóa cache cấu hình.
6. Trên Windows, đăng nhập `owner / 123`, mở `Cấu hình nhà hàng`, xác nhận Azure OpenAI và MInvoice đã có giá trị nhưng không hiển thị/đọc secret trên màn chiếu.
7. Test nhanh: AI trả lời được một câu; MInvoice mở được thao tác phát hành; `print-service` đăng nhập được bằng secret trong `Bootstrap__PrintServicePassword`.

`einvoice.taxlookup_api_key` chưa có trong bộ cấu hình này, nên không dùng nút tra cứu mã số thuế trong demo. File tham chiếu production cũ có thể còn `Bootstrap__OwnerPassword`; biến này đã lỗi thời và không còn được backend đọc. Tài khoản người dùng lấy từ bootstrap roster cố định, còn production chỉ cần giữ `Bootstrap__PrintServicePassword` cho Print Service.

Không bắt đầu mục 4 nếu cổng trên chưa đạt; đặc biệt không dùng việc đăng nhập được bằng tài khoản bootstrap để kết luận AI, hóa đơn điện tử và Print Service đã được cấu hình đầy đủ.

## 4. Xác nhận master data đã được presentation baseline seed

Không tạo lại các resource ở mục này. Dùng `owner / 123` để kiểm tra read-only trên NextERP sau khi cờ seed đã được trả về `false`.

### 4.1. Ba trạm bếp

| Ứng dụng | Tài khoản | Trang | Nút/thao tác | State cần đạt |
|---|---|---|---|---|
| NextERP | `owner / 123` | `Bếp con` | Tìm lần lượt `BN`, `BN2`, `BL`; chỉ mở xem, không bấm sửa | Có đúng `BN — Bếp Nóng`, `BN2 — Bếp Nóng 2`, `BL — Bếp Lạnh`, đều active. |

### 4.2. Route năm món vận hành

| Ứng dụng | Tài khoản | Trang | Nút/thao tác | State cần đạt |
|---|---|---|---|---|
| NextERP | `owner / 123` | `Hàng hóa / Dịch vụ` | Mở từng ID `13`, `17`, `37`, `57`, `63` → `Sửa Item` > `Thông tin`; chỉ kiểm tra, không bấm `Lưu` | Chả giò rế, Mực chiên giòn, Cơm gà xối mỡ, Phở bò tái, Bún chả Hà Nội đều route `BN2`. |

### 4.3. Khóa chín món ATC

| Ứng dụng | Tài khoản | Trang | Nút/thao tác | State cần đạt |
|---|---|---|---|---|
| NextERP | `owner / 123` | `Hàng hóa / Dịch vụ` | Mở từng item trong bảng 3.1 → `Sửa Item` > `Thông tin`; chỉ kiểm tra, không bấm `Lưu` | Đủ chín món ở `BN`, `PrepMinutes` đúng bảng 3.1, không món ATC nào ở `BN2`. Nếu sai, xóa volume DB và dựng baseline lại; không chữa tay. |

### 4.4. Bàn vận hành và bàn ATC

| Ứng dụng | Tài khoản | Trang | Nút/thao tác | State cần đạt |
|---|---|---|---|---|
| NextERP | `owner / 123` | `Bàn / Phòng / Máy` > `Quầy`, `Khu vực`, `Bàn` | Kiểm tra `Quầy Trung Tâm` quản lý `Sảnh chính`, `Khu VIP`; `Quầy Sân Vườn` quản lý `Khu Sân Vườn`, `Phòng Riêng`; đối chiếu mã bàn, không tạo/sửa | Có 2 quầy, 4 khu, 23 bàn: `T01–T10`, `VIP1–VIP4`, `SV01–SV05`, `PR01–PR04`; `T04/T05` dùng ghép-trả, `T06/T07` backup, `T08–T10/VIP3/VIP4` chỉ dành ATC. |

### 4.5. Thiết bị POS

| Ứng dụng | Tài khoản | Trang | Nút/thao tác | State cần đạt |
|---|---|---|---|---|
| NextERP; OMS | `owner / 123`; `cashier02 / 123`; `cashier01 / 123` | NextERP `Bàn / Phòng / Máy` > `Máy POS bán hàng`; OMS `/cau-hinh-may-pos` | Mở hai máy đã seed `POS-QUAY-TRUNG-TAM-01` và `POS-QUAY-TRUNG-TAM-02`; lấy token tương ứng và nhập vào hai browser profile `CASHIER-01`, `CASHIER-OPS` | Hai máy active; mỗi cashier profile có token riêng, không tạo POS mới và không dùng chung token. |
| OMS Thu ngân | `cashier01 / 123` | Chọn `Thu ngân` → `Quầy Trung Tâm` → `Vào ca` | Chọn ca khớp giờ bảo vệ; tại mệnh giá `500.000` nhập số lượng `2` (tiền đầu ca `1.000.000đ`) → `Vào ca` | Drawer `cashier01` OPEN; `CASHIER-OPS` đang ở `Sơ đồ bàn`, không có panel mở hoặc khóa bàn. |

### 4.6. Cấu hình ATC

| Ứng dụng | Tài khoản | Trang | Nút/thao tác | State cần đạt |
|---|---|---|---|---|
| NextERP | `owner / 123` | `Cấu hình nhà hàng` > `Bếp (KDS & ATC)` | Kiểm tra `kitchen.atc.enabled=true`, `kitchen.atc.k=2.0`, `kitchen.atc.top_n=8`, `kitchen.atc.estimator.window_days=30`, `kitchen.atc.estimator.min_samples=5`, `kitchen.atc.estimator.outlier_cap_minutes=240`, `kitchen.atc.estimator.refresh_minutes=10`, `kitchen.atc.near_due_minutes=5`, `kitchen.atc.quick_minutes=4`; chỉ bấm `Lưu thay đổi` khi có giá trị khác | Các khóa ATC có đúng giá trị; không ghi đè cấu hình khi không có thay đổi. |

### 4.7. Catalog, giá, giảm giá và BOM nền

| Ứng dụng | Tài khoản | Trang | Nút/thao tác | State cần đạt |
|---|---|---|---|---|
| NextERP | `owner / 123` | `Hàng hóa / Dịch vụ` | Lọc nhóm hàng bán; đối chiếu mã/tên và station, không sửa | Có 57 item bán: 9 item ATC chỉ ở `BN`, 5 item vận hành cố định ở `BN2`, danh mục mở rộng hợp ngữ nghĩa, đồ uống/tráng miệng phù hợp ở `BL`; `CB_TRUA_VAN_PHONG` chưa là Set Menu. |
| NextERP | `owner / 123` | `Bảng giá bán` | Mở `PT-NIEM-YET` → `PV-NIEM-YET`; xem grid giá, không sửa | Chỉ có một variant nền không giới hạn giờ/ngày/khu và đủ 57 ô giá; chưa có `PV-VIP-UUDAI`. |
| NextERP | `owner / 123` | `Chính sách giảm giá` | Tìm `GIAM10`, `GIAM100`, sau đó tìm `UUDAI_VIP5`; không sửa | Có đúng hai chính sách nền tự động: `GIAM10` có tầng 200.000đ/10% và 500.000đ/15%; `GIAM100` có tầng 1.000.000đ/100.000đ; `UUDAI_VIP5` chưa tồn tại. |
| NextERP | `owner / 123` | `Hàng hóa / Dịch vụ` > `Công thức`; `Tồn kho` | Mở mẫu `Phở bò tái`, `Chả giò rế`, nguyên liệu liên quan; chỉ kiểm tra | Mỗi món `Có recipe` có BOM active, nguyên liệu stockable không route bếp; tồn đầu có ledger, không có ticket/order/hóa đơn dựng sẵn. |

## 5. Chuẩn bị dữ liệu UI cho từng luồng không-ATC

Không tạo Sale, cấu hình, kho, ghép/trả hoặc báo cáo bằng SQL. Đóng mọi panel OMS bằng `X` sau từng thao tác bàn.

### 5.1. Sale

| Ứng dụng | Tài khoản | Trang | Nút/thao tác | State cần đạt |
|---|---|---|---|---|
| NextERP | `owner / 123` | `Hàng hóa / Dịch vụ` | Mở `Phở bò tái` và `Chả giò rế` → `Sửa Item` > `Thông tin` → kiểm tra `Trạm bếp = BN2 — Bếp Nóng 2` | Hai món Sale route `BN2`. |
| NextERP | `owner / 123` | `Chính sách giảm giá` | Tìm `GIAM10` → kiểm tra `Đang dùng`, `Tự động`, ngưỡng bill `200000` | `GIAM10` active/auto. |
| OMS Phục vụ bàn | `order01 / 123` | `Sơ đồ bàn` | Mở kiểm tra `T01`, không tạo phiếu; bấm `X` nếu panel mở. Nếu T01 còn phiếu, đóng/hủy qua OMS hoặc phục hồi snapshot ứng dụng/cơ sở dữ liệu đã chuẩn bị trước luồng, rồi kiểm tra lại chính T01; không đổi bàn | `T01` empty, không khóa, không phiếu mở; Sale chỉ bắt đầu sau khi cổng này đạt. |
| OMS Thu ngân | `cashier02 / 123` | `Vào ca` | Kiểm tra không có drawer mở, giữ ở màn hình `Vào ca` | Drawer `cashier02` closed. |
| OMS KDS | `kitchen02 / 123` | `Bếp Nóng 2` > `Chưa làm` | Chọn đúng `Bếp Nóng 2`, tab `Chưa làm` | `KITCHEN-OPS` sẵn sàng nhận chỉ món BN2. |

### 5.2. Cấu hình bán hàng

| Ứng dụng | Tài khoản | Trang | Nút/thao tác | State cần đạt |
|---|---|---|---|---|
| NextERP | `owner / 123` | `Hàng hóa / Dịch vụ` | Tìm `CB_TRUA_VAN_PHONG — Set cơm trưa văn phòng`; kiểm tra ordinary item, active, `Trạm bếp = (Không)`, chưa có Set Menu; không sửa | State đầu của Luồng 3 sẵn sàng để chuyển thành Set Menu trên sân khấu. |
| NextERP | `owner / 123` | `Bảng giá bán` | Chọn `PT-NIEM-YET — Bảng giá niêm yết nhà hàng` → `PV-NIEM-YET — Giá niêm yết` → tìm `CB_TRUA_VAN_PHONG`; chỉ kiểm tra | Giá nền `149.000đ`; chưa có variant `PV-VIP-UUDAI`. |
| NextERP | `owner / 123` | `Hàng hóa / Dịch vụ` | Mở `Cơm gà xối mỡ`, `Coca-Cola lon`, `Pepsi lon`; chỉ kiểm tra station | Cơm gà xối mỡ route BN2; Coca-Cola và Pepsi route BL. |
| OMS Phục vụ bàn | `order01 / 123` | `Sơ đồ bàn` | Chọn `VIP1` → `Mở phiếu`; nhập `1` khách, ghi chú `Khách lẻ khu VIP`; không thêm món, không payment → bấm `X` | `VIP1` OPEN, unpaid, không khóa. |
| NextERP | `owner / 123` | `Bảng giá bán`; `Loại lựa chọn`; `Chính sách giảm giá` | Tìm `PV-VIP-UUDAI`, `Chọn nước dùng kèm`, `UUDAI_VIP5`; không tạo các đối tượng này trong preparation | Cả ba absent trước phần trình bày. |

`VIP1` có thể có dòng BN2 chờ sau khi Set Menu được gửi trong luồng cấu hình. Khi xử lý trả món, luôn tìm ticket theo đúng bàn `T05`, không giả định KDS `BN2` trống.

### 5.3. Kho và quy đổi đơn vị

| Ứng dụng | Tài khoản | Trang | Nút/thao tác | State cần đạt |
|---|---|---|---|---|
| NextERP | `owner / 123` | `Hàng hóa / Dịch vụ` > `Sửa Item` > `Thông tin`, `Quy đổi đơn vị`; sau đó `Tồn kho` | Tìm `NVL_GAO_ST25 — Gạo ST25`; kiểm tra base `kg`, quản kho bật, không station/BOM; conversion `1 g = 0.001 kg`; chuyển `Tồn kho` kiểm tra số lượng; không ghi movement | Master data đã seed đúng và tồn đầu chính xác `10 kg`, sẵn sàng cho ba thao tác live `+2 kg`, `+500 g`, `-250 g`. |

### 5.4. Ghép phiếu và trả món

| Ứng dụng | Tài khoản | Trang | Nút/thao tác | State cần đạt |
|---|---|---|---|---|
| OMS Phục vụ bàn | `order02 / 123` | `Sơ đồ bàn` | Mở `T04`; thêm `Chả giò rế ×1` → `Xem đơn hàng` > `Đang order` > `Gửi đi` → `X`; mở `T05`; thêm `Phở bò tái ×2` → `Gửi đi` → `X` | Hai ticket OPEN/unpaid, sent về BN2. |
| OMS KDS | `kitchen02 / 123` | `Bếp Nóng 2` | Lọc/nhận diện đúng `T04` và `T05` → chọn ticket → `Bắt đầu`, sau đó `Sẵn sàng` cho mỗi ticket | Món tại BN2 đạt Ready. |
| OMS Phục vụ bàn | `order02 / 123` | `Sơ đồ bàn` > `Chờ lên món` | Mở đúng `T04`, chọn món → `Đã lên món` → `X`; lặp lại đúng `T05` → `Đã lên món` → `X`; đăng xuất `order02` | Chả giò rế ×1 và Phở bò tái ×2 DONE; cả hai ticket vẫn OPEN/unpaid, không khóa bàn. |

### 5.5. Báo cáo và AI

| Ứng dụng | Tài khoản | Trang | Nút/thao tác | State cần đạt |
|---|---|---|---|---|
| OMS Phục vụ bàn, Thu ngân và KDS | `order01 / 123`; `cashier01 / 123`; `kitchen02 / 123` | OMS `Sơ đồ bàn`/`Thanh toán`; KDS `Bếp Nóng 2` | Vào đúng ngày lịch thực tương ứng `D-7`, `D-6`, `D-5`, `D-4`, `D-3`, `D-2`, `D-1` (không backdate): `order01` tạo tối thiểu hai ticket OMS thật chỉ với ID `13`, `17`, `37`, `57`, `63` rồi `Gửi đi` → `kitchen02` bấm `Bắt đầu` rồi `Sẵn sàng` tại BN2 → `order01` bấm `Đã lên món` → `cashier01` chọn `Thanh toán`/`Kết thúc` để đóng ticket | Mỗi ngày có ít nhất hai ticket CLOSED mang ngày giao dịch OMS thực, doanh thu khác 0; không có món ATC. |
| OMS Thu ngân | `cashier01 / 123` | `Thanh toán` | Trong các ticket `D-7`–`D-1`, dùng cả `Tiền mặt` và ít nhất một phương thức không tiền mặt đã cấu hình → `Chấp nhận` → `Kết thúc` | Dải dữ liệu có cash và non-cash. |
| NextERP | `owner / 123` | `Báo cáo` | Lọc bảy ngày `D-7`–`D-1`; kiểm tra doanh thu và món | Đủ bảy điểm doanh thu khác 0 và xuất hiện cả năm món vận hành. |

## 6. Reset ATC duy nhất bằng PowerShell

Chỉ reset ATC bằng các lệnh PowerShell sau; thực hiện tại Windows trước khi trình bày, không dùng chúng để dựng data non-ATC.

```powershell
Set-Location .\Rpom-backend
Get-Content .\scripts\atc_demo_seed.sql -Raw | docker compose exec -T postgres psql -U postgres -d rpom
docker compose restart api
Get-Content .\scripts\atc_demo_scenario.sql -Raw | docker compose exec -T postgres psql -U postgres -d rpom
```

- `atc_demo_seed.sql` phục hồi 63 lịch sử đánh dấu `__ATC_SEED__` (bảy mẫu cho mỗi chín món ATC); `docker compose restart api` xóa estimator cache.
- `atc_demo_scenario.sql` tạo lại presentation tickets đánh dấu `__ATC_KDS__` tại `T08`, `T09`, `T10`, `VIP3`, `VIP4`; chạy nó ngay trước khi trình bày.
- Không di chuyển món ATC sang `BN2` và không dùng món ATC ở bất kỳ luồng nào khác.

## 7. Kịch bản sân khấu đúng 30 phút

### 7.1. Giới thiệu — `00:00–00:30`

| Thời gian | Màn hình / profile / tài khoản | Bấm chính xác | Nói nguyên văn | State phải nhìn thấy | Nếu lệch |
|---|---|---|---|---|---|
| `00:00–00:30` | `Win+1` / PowerPoint / không đăng nhập OMS | Bấm `Win+1`; để nguyên slide `Sáu luồng — hai trạm bếp`. | “Trong ba mươi phút, em trình bày sáu luồng độc lập: Sale, điều phối ATC, cấu hình bán hàng, kho, ghép phiếu và trả món, cuối cùng là báo cáo với AI. Món vận hành đi qua Bếp Nóng 2; Bếp Nóng được cô lập cho hàng đợi ATC.” | Slide hiện đủ sáu luồng, `BN2 — Bếp Nóng 2` cho vận hành và `BN — Bếp Nóng` cho ATC. | Nếu slide sai, dùng phím mũi tên về slide tổng quan; không kéo dài quá `00:30`. |

**Điểm dừng:** đúng `00:30`, chuyển sang `Win+3`; không giới thiệu thêm kiến trúc.

### 7.2. Luồng 1 — Sale end-to-end tại Bếp Nóng 2 — `00:30–09:30`

| Thời gian | Màn hình / profile / tài khoản | Bấm chính xác | Nói nguyên văn | State phải nhìn thấy | Nếu lệch |
|---|---|---|---|---|---|
| `00:30–01:10` | `Win+3` / Edge `CASHIER-01` / `cashier02 / 123` | `Win+3` → tại `Vào ca` chọn ca đúng giờ → mệnh giá `500.000` nhập `2` → kiểm tra tổng `1.000.000đ` → bấm `Vào ca`. | “Thu ngân cashier02 vào đúng ca với một triệu đồng tiền đầu ca. Số này là cơ sở đối soát quỹ khi em ra ca ở cuối luồng.” | OMS mở `Sơ đồ bàn`; drawer của `cashier02` là `OPEN`, tiền đầu ca `1.000.000đ`. | Nếu báo đã có ca, dừng Sale và dùng drawer sạch đã chuẩn bị; không đóng ca cũ trên sân khấu. |
| `01:10–02:35` | `Win+4` / Firefox `ORDER-01` / `order01 / 123` | `Win+4` → `Sảnh chính` → `T01` → nhập `Số khách = 4` → `Mở phiếu` → tìm `Phở bò tái`, đặt số lượng `3`, `Thêm món` → tìm `Chả giò rế`, đặt số lượng `1`, `Thêm món` → `Xem đơn hàng` → tab `Đang order` → `Gửi đi`. | “Phục vụ mở T01 cho bốn khách, gọi ba Phở bò tái và một Chả giò rế rồi bấm Gửi đi. Đây đều là món vận hành đã route sang Bếp Nóng 2, tách hoàn toàn khỏi hàng đợi ATC.” | Toast `Đã gửi bếp`; `T01` có bốn món sent, tab `Đang order` không còn dòng chưa gửi. | Nếu một món không tìm thấy, dùng tìm kiếm đúng nguyên văn. Nếu gửi lỗi, giữ panel để đọc lỗi và chỉ tiếp tục trên T01; nếu T01 không thể phục hồi ngay, dừng Sale và phục hồi T01 qua OMS hoặc snapshot đã chuẩn bị trước khi chạy lại luồng. |
| `02:35–03:20` | `Win+5` / Brave `KITCHEN-OPS` / `kitchen02 / 123` | `Win+5` → xác nhận `Bếp Nóng 2` → tab `Chưa làm` → tìm đúng `T01` → chọn các dòng `Phở bò tái` và `Chả giò rế` → bấm `Bắt đầu`. | “Trên Win cộng năm, kitchen02 nhận đúng phiếu T01 tại Bếp Nóng 2. Khi em bấm Bắt đầu, trạng thái chế biến đổi theo thời gian thực và hệ thống phát sinh trừ kho theo định mức.” | Dòng `T01` rời `Chưa làm` và xuất hiện tại `Đang làm`; không có thẻ ATC. | Nếu chưa thấy, bấm `Làm mới`, kiểm tra vẫn là `Bếp Nóng 2` và tìm theo bàn `T01`; không đổi trạm. |
| `03:20–03:55` | `Win+2` / Chrome `ERP-OWNER` / `owner / 123` | `Win+2` → mở `Nhập/Xuất kho` → bấm `Làm mới` → xem dòng mới nhất của `T01`, loại `Trừ kho`, nguồn `StartCook`. | “Ngay lúc bếp bắt đầu, NextERP ghi giao dịch Trừ kho có nguồn StartCook. Bán hàng, bếp và tồn kho vì vậy nối với nhau bằng cùng một sự kiện nghiệp vụ.” | Ledger có movement `Trừ kho` mới cho `T01`, thời gian khớp thao tác `Bắt đầu`. | Nếu danh sách chậm, bấm `Làm mới` một lần; sau đó chỉ vào thời điểm StartCook gần nhất và tiếp tục. |
| `03:55–04:25` | `Win+5` / Brave `KITCHEN-OPS` / `kitchen02 / 123` | `Win+5` → `Bếp Nóng 2` → tab `Đang làm` → mở `T01` → chọn các dòng → bấm `Sẵn sàng`. | “kitchen02 hoàn tất trách nhiệm bếp bằng nút Sẵn sàng; từ đây phục vụ nhận tín hiệu để giao món.” | Các dòng `T01` chuyển sang `Sẵn sàng` tại `Bếp Nóng 2`. | Nếu thẻ đã tự mở đúng bàn, chỉ chọn dòng và bấm `Sẵn sàng`; không thao tác thẻ bàn khác. |
| `04:25–04:55` | `Win+4` / Firefox `ORDER-01` / `order01 / 123` | `Win+4` → mở `T01` → tab `Chờ lên món` → chọn tất cả dòng sẵn sàng → bấm `Đã lên món` → bấm `X` đóng panel. | “Phục vụ xác nhận Đã lên món, tách mốc bếp hoàn thành khỏi mốc khách thực sự nhận món. Em đóng panel để bàn giao khóa T01 cho thu ngân.” | `Chờ lên món` trống; các dòng là `DONE`; panel `T01` đóng và khóa bàn được giải phóng. | Nếu thu ngân còn báo khóa, quay lại màn hình này và bấm `X` một lần nữa. |
| `04:55–06:15` | `Win+3` / Edge `CASHIER-01` / `cashier02 / 123` | `Win+3` → `Sơ đồ bàn` → `T01` → `Thanh toán` → chỉ vào `GIAM10` tự xuất hiện → `Thông tin HĐ` → chọn khách cá nhân → nhập `Nguyễn Minh Anh`, `0901234567`, `minhanh@gmail.com` → `Lưu` → `In tạm tính`. | “Thu ngân mở Thanh toán và GIAM10 tự xuất hiện vì hóa đơn đạt ngưỡng; không ai tính giảm giá bằng tay. Em lưu thông tin hóa đơn của Nguyễn Minh Anh, số 0901234567, email minhanh@gmail.com, rồi bấm In tạm tính để khách kiểm tra trước khi trả tiền.” | Có dòng `GIAM10`; thông tin người mua đã lưu; toast xác nhận tác vụ in tạm tính vào hàng đợi. | Nếu GIAM10 chưa hiện, bấm tính lại/làm mới phiếu một lần; không chọn chính sách thủ công thay cho bước tự động. |
| `06:15–07:15` | `Win+3` / Edge `CASHIER-01` / `cashier02 / 123` | Chọn `Tiền mặt` → nhập toàn bộ số `Còn phải thu` vào `Thanh toán` → nhập `Khách đưa = 500000` → chỉ số `Cần hoàn khách` → `Chấp nhận` → kiểm tra `Còn phải thu = 0` → bấm `Kết thúc` → xác nhận. | “Em ghi nhận toàn bộ số còn phải thu bằng Tiền mặt; khách đưa năm trăm nghìn đồng và hệ thống tự tính tiền cần hoàn. Khi thu đủ, thu ngân vẫn chủ động bấm Kết thúc; hệ thống đóng phiếu và tự tạo receipt job theo cấu hình in.” | `Còn phải thu = 0`; tiền hoàn khách đúng; `T01` là `CLOSED`; toast thanh toán thành công và toast/tác vụ in receipt tự động xuất hiện. | Nếu máy in vật lý chậm, chỉ vào toast hàng đợi in và tiếp tục; không bấm `Kết thúc` lần hai. |
| `07:15–08:20` | `Win+3` / Edge `CASHIER-01` / `cashier02 / 123` | `Danh sách phiếu` → chọn phiếu vừa đóng của `T01` → `Xuất hóa đơn tài chính` → tại modal kiểm tra `Thông tin hóa đơn VAT` và `Chi tiết hàng hóa đơn` → bấm `Xuất hóa đơn`. | “Từ phiếu đã đóng, thu ngân tái sử dụng đúng thông tin người mua, đối chiếu chi tiết hàng hóa và bấm Xuất hóa đơn. Hóa đơn điện tử được phát hành ngay trong luồng thu ngân, không nhập lại chứng từ.” | Modal báo phát hành thành công; phiếu `T01` có trạng thái hóa đơn điện tử thành công. | Nếu MInvoice chậm, dừng tại modal với dữ liệu đã chuẩn hóa; không bấm phát hành nhiều lần. |
| `08:20–09:20` | `Win+3` / Edge `CASHIER-01` / `cashier02 / 123` | Bấm `Ra ca` → nhập số đếm theo từng mệnh giá để `Tổng cộng` bằng `Kỳ vọng cuối ca` → bấm `Xem tổng kết` → tại `Đối chiếu két` kiểm tra `Thực tế đếm = Kỳ vọng cuối ca` và `Chênh lệch = 0đ` → bấm `Xác nhận ra ca →`. | “Cuối luồng, em đếm tiền theo mệnh giá để thực tế đúng bằng kỳ vọng cuối ca. Chênh lệch bằng không xác nhận tiền đầu ca, tiền bán và quỹ cuối ca đã được đối soát.” | Toast `Ra ca thành công`; session đóng, `Chênh lệch = 0đ`; `T01` trở lại bàn trống. | Nếu chênh lệch khác 0, bấm `← Quay lại sửa`, nhập lại số đếm theo mệnh giá; không xác nhận khi còn lệch. |
| `09:20–09:30` | `Win+1` / PowerPoint / không đăng nhập OMS | `Win+1` → chuyển slide `Hai hàng đợi bếp độc lập`. | “Sale vừa chạy tại Bếp Nóng 2. Bây giờ em chuyển sang hàng đợi ATC riêng tại Bếp Nóng.” | Slide đối chiếu `Win+5 / kitchen02 / Bếp Nóng 2` với `Win+6 / kitchen01 / Bếp Nóng`. | Nếu trễ, chỉ nói đúng hai câu này và chuyển `Win+6` ở `09:30`. |

**Điểm dừng:** `T01` đã đóng và trống, drawer `cashier02` đã đóng với chênh lệch 0; không giữ panel OMS nào mở.

### 7.3. Luồng 2 — ATC cô lập tại Bếp Nóng — `09:30–13:30`

Trong toàn bộ luồng này giữ `Win+6`, profile `KITCHEN-ATC`, tài khoản `kitchen01`, trạm `Bếp Nóng`, tab `Chưa làm`; chỉ các bàn `T08`, `T09`, `T10`, `VIP3`, `VIP4` được xuất hiện.

| Thời gian | Màn hình / profile / tài khoản | Bấm chính xác | Nói nguyên văn | State phải nhìn thấy | Nếu lệch |
|---|---|---|---|---|---|
| `09:30–10:15` | `Win+6` / profile `KITCHEN-ATC` / `kitchen01 / 123` | `Win+6` → xác nhận `Bếp Nóng`, tab `Chưa làm` → không bấm trạng thái; trỏ `Lẩu hải sản`, món gửi sớm nhất, rồi trỏ dải `Top 8`. | “Lẩu hải sản là món được gửi sớm nhất, nhưng cần khoảng ba mươi phút để nấu. Nếu chỉ theo FIFO thì bếp sẽ chọn món này trước. ATC cân bằng thời gian xử lý với hạn phục vụ, nên món này không nằm trong tám đề xuất đầu; các món ngắn và đang sát hạn được đưa lên trước. Trong ví dụ một bếp xử lý tuần tự, mười phút đầu có thể hoàn tất Nộm sứa hoa chuối và Gỏi tôm càng, mỗi món khoảng năm phút. Nếu bắt đầu bằng Lẩu hải sản thì sau mười phút vẫn chưa có món nào hoàn tất.” | Có đúng chín món ATC của `T08/T09/T10/VIP3/VIP4`; `Lẩu hải sản` ngoài Top 8. | Nếu số món hoặc Top 8 sai, dừng thao tác ATC; không sửa hàng đợi trên sân khấu. |
| `10:15–10:50` | `Win+6` / profile `KITCHEN-ATC` / `kitchen01 / 123` | Trỏ lần lượt badge `Hối`, `Ghim`, rồi một chip xếp theo điểm ATC; không bấm. | “Hạng một là Mì xào hải sản vì thu ngân đã gửi yêu cầu Hối. Hai món tiếp theo thuộc phiếu VIP4 đã được bếp Ghim. Sau các ưu tiên thủ công này, thuật toán mới xếp các món còn lại theo chỉ số ATC. Thứ tự override là Hối, sau đó Ghim, rồi mới đến điểm ATC.” | Chip `#1 Mì xào hải sản` có `Hối`; các món `VIP4` có `Ghim`; các chip còn lại theo điểm ATC. | Nếu tooltip che badge, đưa chuột ra ngoài rồi trỏ lại; không đổi trạng thái. |
| `10:50–11:35` | `Win+6` / profile `KITCHEN-ATC` / `kitchen01 / 123` | Bấm chip `#1 Mì xào hải sản` → tại đúng dòng được focus bấm `Bắt đầu` → chờ dải gợi ý tính lại. | “Khi bếp chọn gợi ý, hệ thống đưa thẳng đến đúng phiếu và đúng món. Tôi bắt đầu món này. Vì ATC chỉ xét các món còn ở trạng thái Chưa làm, Mì xào hải sản lập tức rời khỏi danh sách và toàn bộ thứ hạng được tính lại theo trạng thái mới.” | `Mì xào hải sản` rời tab `Chưa làm` và biến mất khỏi dải; Top 8 được xếp lại. | Nếu chip chưa focus đúng dòng, không bấm; chọn lại chip `#1` rồi mới `Bắt đầu`. |
| `11:35–12:15` | `Win+6` / profile `KITCHEN-ATC` / `kitchen01 / 123` | Mở thẻ `VIP4` → bấm biểu tượng ghim có tooltip `Bỏ ghim order` → chờ dải cập nhật. | “Ghim là quyền ưu tiên thủ công của bếp. Khi tôi bỏ ghim phiếu VIP4, hai món này không còn được cưỡng bức lên đầu. Danh sách quay về thứ tự điểm ATC tự nhiên: các món khoảng năm đến sáu phút và đang sát hạn đứng trước các món lẩu dài.” | Badge `Ghim` của `VIP4` biến mất; hai món VIP4 không còn bị cưỡng bức lên đầu. | Nếu đang mở nhầm bàn, đóng thẻ và chọn đúng `VIP4`; tuyệt đối không bỏ ghim bàn khác. |
| `12:15–12:45` | `Win+6` / profile `KITCHEN-ATC` / `kitchen01 / 123` | Không bấm; trỏ `Nộm sứa hoa chuối`, rồi `Gỏi tôm càng`, rồi các món dài hơn. | “Nộm sứa hoa chuối và Gỏi tôm càng đã đi lên trước các món dài hơn. Đây là thứ tự điểm ATC tự nhiên sau khi ưu tiên thủ công được gỡ.” | `Nộm sứa hoa chuối` và `Gỏi tôm càng` đứng trước các món lẩu/dài hơn. | Nếu dải còn đang tải, chờ spinner kết thúc trong mốc này; không làm mới trang. |
| `12:45–13:15` | `Win+6` / profile `KITCHEN-ATC` / `kitchen01 / 123` | Bấm chip ATC tự nhiên đang đứng `#1` → tại đúng dòng bấm `Bắt đầu`; giữ nguyên, không bấm `Xong`. | “Tôi tiếp tục nhận món đứng đầu theo điểm ATC. Hai món đã được bếp tiếp nhận, còn dải gợi ý tiếp tục đề xuất trên phần hàng đợi chưa làm. Như vậy ATC là một lớp xếp thứ tự động, phản ứng theo trạng thái thời gian thực nhưng không thay thế thao tác nghiệp vụ của nhân viên bếp. Tôi không bấm Xong trong kịch bản này.” | Món vừa chọn rời `Chưa làm`; hai món đã nhận nấu ở `Đang làm`; không món nào bị bấm `Xong`. | Nếu chọn nhầm chip, không bấm tiếp; dừng với trạng thái hiện tại để bảo toàn hàng đợi. |
| `13:15–13:30` | `Win+1` / PowerPoint / không đăng nhập OMS | `Win+1` → slide `Luồng 3 — Cấu hình bán hàng`. | “ATC vừa được chứng minh độc lập tại Bếp Nóng. Tiếp theo em cấu hình một Set Menu và kiểm chứng trực tiếp trên POS.” | Slide Luồng 3 hiện Set Menu container không có trạm và component đi `Bếp Nóng 2`. | Nếu trễ, chuyển thẳng slide và bắt đầu cấu hình đúng `13:30`. |

**Điểm dừng:** không bấm `Xong`; không mở các bàn ATC trong OMS; không chuyển `KITCHEN-ATC` khỏi `Bếp Nóng`.

### 7.4. Luồng 3 — Cấu hình bán hàng và kiểm chứng POS — `13:30–19:30`

| Thời gian | Màn hình / profile / tài khoản | Bấm chính xác | Nói nguyên văn | State phải nhìn thấy | Nếu lệch |
|---|---|---|---|---|---|
| `13:30–14:40` | `Win+2` / Chrome `ERP-OWNER` / `owner / 123` | `Win+2` → `Bảng giá bán` → chọn `Bảng giá niêm yết nhà hàng` → tab `Điều kiện áp dụng` → toolbar grid bấm `Add` → tại `Tạo variant mới` nhập code `PV-VIP-UUDAI`, tên `Giá ưu đãi VIP`, giữ `Cả ngày`, `Mọi ngày`, bỏ `Mọi khu`, tick `Khu VIP`, bật `Đang dùng` → `Lưu` → tab `Chi tiết giá` → tìm `CB_TRUA_VAN_PHONG` → tại cột `PV-VIP-UUDAI` nhập `159000` → `Lưu giá (1)`. | “Em tạo variant giá PV-VIP-UUDAI cho Khu VIP và gán Set cơm trưa văn phòng giá một trăm năm mươi chín nghìn đồng. Variant cho phép cùng một món có giá theo bối cảnh mà không nhân bản master item.” | Variant `PV-VIP-UUDAI` active cho `Khu VIP`; `CB_TRUA_VAN_PHONG` có giá `159.000đ` trong variant. | Nếu mã đã tồn tại, dừng luồng cấu hình và mở snapshot dự phòng; không sửa đối tượng cũ không rõ nguồn. |
| `14:40–15:50` | `Win+2` / Chrome `ERP-OWNER` / `owner / 123` | Đóng `Bảng giá bán` → mở `Loại lựa chọn` → `Tạo mới` → nhập tên `Chọn nước dùng kèm`, `Min = 1`, `Max = 1`, bật `Kích hoạt` → bấm grid `Update` → chọn dòng vừa tạo → `Thêm dòng` → chọn `Coca-Cola lon`; lặp lại `Thêm dòng` → chọn `Pepsi lon` → `Lưu modifier`. | “Loại lựa chọn Chọn nước dùng kèm bắt buộc khách chọn đúng một phương án. Em thêm Coca-Cola lon và Pepsi lon để POS kiểm tra ràng buộc lựa chọn ngay khi gọi Set.” | Loại lựa chọn active, Min/Max `1/1`, có đúng hai modifier Coca-Cola lon và Pepsi lon. | Nếu grid chưa lưu header, bấm `Update` trước khi thêm modifier; không tạo dòng tên khác. |
| `15:50–17:10` | `Win+2` / Chrome `ERP-OWNER` / `owner / 123` | Đóng `Loại lựa chọn` → mở `Set Menu` → tab `Chưa cấu hình` → tìm `CB_TRUA_VAN_PHONG` → chọn dòng → tick `Là Set Menu` → `Thêm component` → chọn `Cơm gà xối mỡ` → đặt `SL = 1`, tick `Cố định` → `Đính kèm` → double-click `Chọn nước dùng kèm` → bấm `Lưu`. | “Em biến item hiện có thành Set Menu, thêm Cơm gà xối mỡ là component cố định và đính kèm lựa chọn nước dùng. Container Set cơm trưa văn phòng không có trạm bếp; chỉ component Cơm gà xối mỡ route tới Bếp Nóng 2 khi được gửi.” | Toast `Đã lưu Set Menu`; một component cố định và một loại lựa chọn đính kèm; container vẫn `Trạm bếp = (Không)`. | Nếu component tự trỏ sai station, không sửa tại đây; dừng trước bước POS và mở cấu hình item để chỉ ra lỗi. |
| `17:10–18:15` | `Win+2` / Chrome `ERP-OWNER` / `owner / 123` | Đóng `Set Menu` → `Chính sách giảm giá` → `Tạo mới` → nhập mã `UUDAI_VIP5`, tên `Ưu đãi khách VIP 5%`, loại `Bill ≥ X → giảm`, cách áp dụng `Thu ngân tự chọn`, bật `Kích hoạt` → `Thêm dòng` → `Ngưỡng bill = 100000`, `Khu vực = Khu VIP`, `Loại giảm = Phần trăm`, `Giá trị = 5` → `Lưu`. | “Em tạo UUDAI_VIP5 giảm năm phần trăm cho hóa đơn từ một trăm nghìn tại Khu VIP. Chính sách này là thủ công, nên thu ngân phải chủ động chọn thay vì hệ thống tự áp dụng.” | Chính sách active, manual, khu `Khu VIP`, ngưỡng `100.000đ`, giảm `5%`. | Nếu điều kiện chưa hiện, bấm `Thêm dòng`; không đổi thành `Tự áp dụng`. |
| `18:15–18:55` | `Win+7` / Opera `CASHIER-OPS` / `cashier01 / 123` | `Win+7` → `VIP1` → mở phiếu hiện có → tìm `Set cơm trưa văn phòng` → kiểm tra giá `159.000đ` → `Thêm món` → tại lựa chọn chọn `Coca-Cola lon` → xác nhận thêm → `Xem đơn hàng` → `Đang order` → `Gửi đi`. | “Trên VIP1, POS nhận giá một trăm năm mươi chín nghìn của variant Khu VIP và bắt buộc em chọn một nước dùng kèm; em chọn Coca-Cola lon rồi gửi Set. Phiếu bán giữ container để tính giá, còn từng component được tách theo trạm chế biến.” | VIP1 có Set giá `159.000đ`, lựa chọn Coca-Cola lon; gửi thành công, container không tạo dòng bếp. | Nếu POS không hiện đúng giá hoặc không bắt chọn, dừng vì variant hay Min/Max chưa đúng; không gửi Set sai cấu hình. |
| `18:55–19:10` | `Win+5` / Brave `KITCHEN-OPS` / `kitchen02 / 123` | `Win+5` → xác nhận `Bếp Nóng 2` → `Chưa làm` → tìm `VIP1`; chỉ vào `Cơm gà xối mỡ`, không bấm trạng thái. | “Win cộng năm, kitchen02 tại Bếp Nóng 2 chỉ nhận component Cơm gà xối mỡ. Container Set cơm trưa văn phòng không có station nên không xuất hiện như một món bếp.” | `VIP1` có dòng `Cơm gà xối mỡ` tại `Bếp Nóng 2`; không có container Set và không có món ATC. | Nếu chưa thấy, bấm `Làm mới` và tìm `VIP1`; không chuyển sang `Win+6`. |
| `19:10–19:30` | `Win+7` / Opera `CASHIER-OPS` / `cashier01 / 123` | `Win+7` → trên `VIP1` bấm `Thanh toán` → mở danh sách chính sách thủ công → chọn `Ưu đãi khách VIP 5%`; không chọn phương thức thanh toán, không bấm `Kết thúc`. | “Ở Thanh toán, ưu đãi VIP năm phần trăm không tự xuất hiện; em chủ động chọn đúng chính sách thủ công. Em dừng trước thanh toán để giữ luồng này độc lập.” | Dòng `Ưu đãi khách VIP 5%` hiện trên bill; VIP1 vẫn `OPEN`, unpaid. | Nếu chính sách không có trong danh sách, kiểm tra bill đạt `100.000đ` và đúng `Khu VIP`; không thanh toán. |

**Điểm dừng:** `VIP1` vẫn mở và chưa thanh toán; không xử lý dòng component trên KDS.

### 7.5. Luồng 4 — Kho và quy đổi đơn vị — `19:30–22:00`

| Thời gian | Màn hình / profile / tài khoản | Bấm chính xác | Nói nguyên văn | State phải nhìn thấy | Nếu lệch |
|---|---|---|---|---|---|
| `19:30–20:10` | `Win+2` / Chrome `ERP-OWNER` / `owner / 123` / `Nhập/Xuất kho` | `Win+2` → đóng cửa sổ cũ → `Nhập/Xuất kho` → chọn `NVL_GAO_ST25 — Gạo ST25` → loại `Nhập kho` → số lượng `2` → đơn vị `kg` → bấm `Ghi nhập/xuất`. | “Tồn đầu là mười kilôgam. Em nhập thêm hai kilôgam bằng nút Ghi nhập/xuất, nên tồn mới phải là mười hai kilôgam.” | Toast ghi thành công; movement `+2 kg`; tồn chuyển `10 → 12 kg`. | Nếu tồn đầu không phải `10 kg`, dừng luồng kho; không dùng movement để che sai state chuẩn bị. |
| `20:10–20:50` | `Win+2` / Chrome `ERP-OWNER` / `owner / 123` / `Nhập/Xuất kho` | Giữ item `NVL_GAO_ST25` → loại `Điều chỉnh tăng` → số lượng `500` → đơn vị `g` → chỉ preview `+0.5 kg` → bấm `Ghi nhập/xuất`. | “Hệ thống quy đổi năm trăm gam thành cộng không phẩy năm kilôgam trước khi ghi. Sau Điều chỉnh tăng, tồn đi từ mười hai lên mười hai phẩy năm kilôgam.” | Preview `+0.5 kg`; movement ghi `500 g`; tồn `12 → 12.5 kg`. | Nếu preview không phải `+0.5 kg`, không bấm `Ghi nhập/xuất`; kiểm tra lại đơn vị `g`. |
| `20:50–21:30` | `Win+2` / Chrome `ERP-OWNER` / `owner / 123` / `Nhập/Xuất kho` | Giữ item `NVL_GAO_ST25` → loại `Hao hụt / hư hỏng` → số lượng `250` → đơn vị `g` → chỉ preview `-0.25 kg` → bấm `Ghi nhập/xuất`. | “Em ghi nhận hao hụt hai trăm năm mươi gam; preview là trừ không phẩy hai lăm kilôgam. Tồn vì vậy giảm từ mười hai phẩy năm xuống mười hai phẩy hai lăm kilôgam.” | Preview `-0.25 kg`; movement ghi `250 g`; tồn `12.5 → 12.25 kg`. | Nếu dấu preview là dương, không bấm `Ghi nhập/xuất`; chọn lại đúng `Hao hụt / hư hỏng`. |
| `21:30–22:00` | `Win+2` / Chrome `ERP-OWNER` / `owner / 123` / `Tồn kho` | Đóng `Nhập/Xuất kho` sau ba lần dùng `Ghi nhập/xuất` → mở `Tồn kho` → tìm `NVL_GAO_ST25`; không bấm lại `Ghi nhập/xuất`. | “Tồn kho xác nhận NVL_GAO_ST25 bằng mười hai phẩy hai lăm kilôgam. Ba movement giữ nguyên đơn vị người dùng nhập và quy đổi nhất quán về đơn vị gốc kilôgam.” | `NVL_GAO_ST25 — Gạo ST25` hiển thị chính xác `12.25 kg`. | Nếu lưới chưa cập nhật, bấm `Làm mới` một lần; không ghi movement thứ tư. |

**Điểm dừng:** ledger có đúng ba movement trên sân khấu; tồn cuối `12.25 kg`.

### 7.6. Luồng 5 — Ghép phiếu và trả món tại Bếp Nóng 2 — `22:00–25:30`

| Thời gian | Màn hình / profile / tài khoản | Bấm chính xác | Nói nguyên văn | State phải nhìn thấy | Nếu lệch |
|---|---|---|---|---|---|
| `22:00–22:40` | `Win+7` / Opera `CASHIER-OPS` / `cashier01 / 123` | `Win+7` → `Sơ đồ bàn` → mở `T04` → bấm `Ghép phiếu` → chọn phiếu đích `T05` → tại modal bấm `Ghép phiếu` để xác nhận. | “cashier01 ghép phiếu nguồn T04 vào phiếu đích T05. Hệ thống hợp nhất chi tiết bán hàng vào một phiếu đích và giữ dấu vết phiếu nguồn, không cộng tay hóa đơn.” | Toast ghép thành công; `T05` chứa dòng của cả hai phiếu; `T04` không còn là phiếu thanh toán độc lập. | Nếu `T05` không chọn được, đóng mọi panel bằng `X`; dùng cặp dự phòng `T06/T07` đã chuẩn bị bằng UI. |
| `22:40–23:30` | `Win+7` / Opera `CASHIER-OPS` / `cashier01 / 123` | Mở `T05` → tìm dòng `Phở bò tái` trạng thái `DONE` → bấm `Trả hàng` → đặt `Số lượng trả = 1` → chọn `Lý do trả = Chất lượng không đạt` → nhập `Ghi chú thêm = Khách phản hồi món` → bấm `Xác nhận trả hàng`. | “Từ dòng Phở bò tái đã DONE, em trả đúng một phần ăn. Em chọn lý do Chất lượng không đạt và ghi chú Khách phản hồi món, nên nghiệp vụ có đủ căn cứ và audit thay vì âm số lượng trực tiếp.” | Có dòng trả số lượng `-1` trong tab `Đang order`, liên kết món gốc, lý do `Chất lượng không đạt` và ghi chú `Khách phản hồi món`. | Nếu món không ở `DONE`, dừng; không dùng Hủy món thay cho Trả hàng. |
| `23:30–24:00` | `Win+7` / Opera `CASHIER-OPS` / `cashier01 / 123` | Trong `T05` → tab `Đang order` → chọn dòng trả `Phở bò tái -1` → bấm `Gửi đi` → chờ toast → bấm `X` đóng panel. | “Dòng trả chỉ đến bếp sau khi em bấm Gửi đi. Em đóng panel T05 để giải phóng khóa trước khi bếp xử lý quyết định hoàn nguyên liệu.” | Toast gửi thành công; return line rời `Đang order`; panel `T05` đóng. | Nếu gửi lỗi, giữ nguyên dòng để đọc lỗi; không chuyển sang KDS khi chưa có toast thành công. |
| `24:00–24:40` | `Win+5` / Brave `KITCHEN-OPS` / `kitchen02 / 123` | `Win+5` → xác nhận `Bếp Nóng 2` → tìm return của bàn `T05` → bấm `Xử lý` → trỏ lần lượt `Không hoàn NVL` và `Có hoàn NVL`; chưa xác nhận. | “Return của T05 chỉ xuất hiện trên Win cộng năm, kitchen02, Bếp Nóng 2. Bếp có hai quyết định minh bạch: Không hoàn NVL khi nguyên liệu không thể tái sử dụng, hoặc Có hoàn NVL khi nghiệp vụ cho phép nhập lại.” | Modal `Xử lý món trả lại` mở đúng `T05`, đúng `Phở bò tái ×1`, thấy cả hai lựa chọn restock. | Nếu thấy bàn khác, bấm `Huỷ` modal và tìm lại `T05`; không mở `Win+6`. |
| `24:40–25:30` | `Win+5` / Brave `KITCHEN-OPS` / `kitchen02 / 123` | Trong modal chọn `Có hoàn NVL` → chọn `Hoàn full` → chỉ danh sách nguyên liệu → bấm `Xác nhận xử lý`. | “Trong tình huống này em chọn Có hoàn NVL và Hoàn full theo định mức của một Phở bò tái. Nút Xác nhận xử lý hoàn tất return và sinh movement hoàn kho có truy vết.” | Toast xử lý thành công; return của `T05` rời hàng chờ; movement hoàn kho được tạo theo full BOM. | Nếu BOM không tải, không xác nhận tùy chỉnh; giữ modal và giải thích dữ liệu return đã đến đúng trạm. |

**Điểm dừng:** return được xử lý tại `Bếp Nóng 2`; không thao tác `Win+6`; `T06/T07` chỉ dùng khi cặp chính không thể tiếp tục.

### 7.7. Luồng 6 — Báo cáo và hai tương tác AI — `25:30–29:30`

Mười câu một dòng dưới đây phải nói đúng nhịp; tất cả đều ở `Win+2`, Chrome `ERP-OWNER`, `owner / 123`, cửa sổ `Báo cáo`, với bộ lọc bảy ngày giao dịch OMS thật `D-7` đến `D-1`.

| Thời gian | Màn hình / profile / tài khoản | Bấm chính xác | Nói nguyên văn | State phải nhìn thấy | Nếu lệch |
|---|---|---|---|---|---|
| `25:30–25:36` | `Win+2` / `ERP-OWNER` / `owner / 123` | `Win+2` → mở `Báo cáo` → tab `Báo cáo doanh thu tổng thể`. | “Doanh thu tổng thể gom KPI, xu hướng và cơ cấu doanh thu theo bộ lọc.” | KPI và biểu đồ có dữ liệu. | Nếu tab tải chậm, nói câu rồi chuyển tiếp. |
| `25:36–25:42` | `Win+2` / `ERP-OWNER` / `owner / 123` | Bấm tab `Doanh thu`. | “Doanh thu phân rã tiền hàng, giảm giá, thuế, phí và phương thức thanh toán theo thời gian.” | Bảng phân rã doanh thu hiện. | Không đổi bộ lọc. |
| `25:42–25:48` | `Win+2` / `ERP-OWNER` / `owner / 123` | Bấm tab `Danh sách phiếu`. | “Danh sách phiếu đối soát từng phiếu đã đóng và mở được chi tiết.” | Lưới phiếu bảy ngày hiện. | Không mở một phiếu trong nhịp này. |
| `25:48–25:54` | `Win+2` / `ERP-OWNER` / `owner / 123` | Bấm tab `Bán hàng`. | “Bán hàng cho thấy từng dòng món, số lượng, giá và giảm giá trong phiếu.” | Chi tiết dòng bán hiện. | Không drill-down. |
| `25:54–26:00` | `Win+2` / `ERP-OWNER` / `owner / 123` | Bấm tab `Danh mục`. | “Danh mục so sánh số lượng và doanh thu giữa các nhóm món.” | Biểu đồ/bảng theo danh mục hiện. | Không đổi quầy. |
| `26:00–26:06` | `Win+2` / `ERP-OWNER` / `owner / 123` | Bấm tab `Món hàng`. | “Món hàng tổng hợp số lượng, doanh thu, giảm giá và số phiếu của từng món.” | Lưới món vận hành hiện, không có món ATC. | Nếu thấy món ATC, dừng phần báo cáo. |
| `26:06–26:12` | `Win+2` / `ERP-OWNER` / `owner / 123` | Bấm tab `Top bán chạy`. | “Top bán chạy xếp hạng món theo doanh thu hoặc số lượng để hỗ trợ quyết định.” | Xếp hạng và biểu đồ thanh hiện. | Giữ mặc định xếp hạng. |
| `26:12–26:18` | `Win+2` / `ERP-OWNER` / `owner / 123` | Bấm tab `Ca làm việc`. | “Ca làm việc đối chiếu tiền đầu ca, doanh thu tiền mặt, tiền cuối ca và chênh lệch.” | Lưới ca có cột chênh lệch. | Không mở ca chi tiết. |
| `26:18–26:24` | `Win+2` / `ERP-OWNER` / `owner / 123` | Bấm tab `Nguyên liệu`. | “Nguyên liệu cho biết lượng tiêu thụ, tồn hiện tại và tỷ lệ sử dụng theo định mức.” | Lưới tiêu thụ nguyên liệu hiện. | Không chỉnh kho từ báo cáo. |
| `26:24–26:30` | `Win+2` / `ERP-OWNER` / `owner / 123` | Bấm tab `Tồn kho`. | “Tồn kho cảnh báo mặt hàng đủ, thấp hoặc âm so với ngưỡng.” | Badge trạng thái tồn hiện. | Không bật bộ lọc khác. |
| `26:30–27:25` | `Win+2` / `ERP-OWNER` / `owner / 123` | Quay lại `Báo cáo doanh thu tổng thể` → đặt từ `D-7` đến `D-1`, quầy `Quầy Trung Tâm`, khu/ca `Tất cả` → áp dụng → bấm `Phân tích bằng AI`. | “Bảy điểm trên báo cáo đến từ bảy ngày giao dịch OMS thật, mỗi ngày đều có doanh thu khác không và chỉ dùng năm món vận hành. Em bấm Phân tích bằng AI để gửi chính dữ liệu cùng bộ lọc đang xem vào trợ lý.” | Báo cáo có bảy ngày khác 0; panel AI mở và bắt đầu phân tích report hiện tại. | Nếu báo cáo trống, dừng AI; không đổi sang khoảng có dữ liệu ATC. |
| `27:25–28:00` | `Win+2` / `ERP-OWNER` / `owner / 123` | Chờ phản hồi đầu tiên → chỉ phần giải thích báo cáo trong panel. | “Tương tác thứ nhất giải thích trực tiếp KPI, xu hướng và dữ liệu của báo cáo hiện tại, nên nhận định luôn gắn với bộ lọc người quản lý đang xem.” | Phản hồi AI đầu tiên có diễn giải số liệu của report, không phải câu trả lời chung. | Nếu phản hồi chậm, mở hội thoại chạy thử trên cùng bộ lọc bảy ngày. |
| `28:00–28:20` | `Win+2` / `ERP-OWNER` / `owner / 123` | Trong panel bấm `+ Mới` → nhập `Phân tích doanh thu từng ngày trong 7 ngày gần nhất và bắt buộc trình bày bằng biểu đồ đường.` → bấm `Gửi`. | “Tương tác thứ hai là một yêu cầu mới: Phân tích doanh thu từng ngày trong bảy ngày gần nhất và bắt buộc trình bày bằng biểu đồ đường.” | Tin nhắn người dùng hiện đúng nguyên văn; trạng thái AI đang xử lý. | Nếu ô chưa sạch, bấm `+ Mới` lại trước khi nhập; không sửa câu hỏi. |
| `28:20–29:30` | `Win+2` / `ERP-OWNER` / `owner / 123` | Khi phản hồi xong, trỏ lần lượt phần nhận định, bảy ngày, chuỗi doanh thu, rồi biểu đồ đường render ngay trong chat. | “Trợ lý trả cả nhận định, bảy mốc ngày, chuỗi doanh thu và biểu đồ đường ngay trong hội thoại. Người quản lý có thể kiểm tra số liệu nền trước khi dùng phần diễn giải để ra quyết định.” | Chat có narrative, đủ bảy date labels, revenue series và line chart nội tuyến. | Nếu chart chưa render, giữ phần narrative và chuỗi số; mở hội thoại chạy thử cùng câu hỏi, không gửi lặp. |

**Điểm dừng:** giữ nguyên báo cáo và panel AI để làm nền cho kết luận; không xuất Excel trên sân khấu.

### 7.8. Kết luận — `29:30–30:00`

| Thời gian | Màn hình / profile / tài khoản | Bấm chính xác | Nói nguyên văn | State phải nhìn thấy | Nếu lệch |
|---|---|---|---|---|---|
| `29:30–30:00` | `Win+2` / Chrome `ERP-OWNER` / `owner / 123` | Không bấm; giữ báo cáo và biểu đồ AI. | “Em đã hoàn thành sáu luồng: Sale end-to-end, điều phối ATC, cấu hình bán hàng, kho và quy đổi, ghép phiếu với trả món, báo cáo và AI. ATC được cô lập tại Bếp Nóng, còn toàn bộ chế biến vận hành chạy tại Bếp Nóng 2. Các luồng dùng chung hệ thống nhưng tách bàn, món, tài khoản và trạng thái để có thể phục hồi độc lập. Phần trình bày của em xin kết thúc.” | Báo cáo bảy ngày và line chart AI vẫn hiện; đồng hồ chạm `30:00`. | Nếu còn dưới 10 giây, nói hai câu đầu và câu kết; dừng đúng `30:00`. |

## 8. Checklist khóa trước giờ bảo vệ

Sáu cổng rehearsal dưới đây đều là **PENDING — chưa được xác nhận** cho đến khi quan sát trực tiếp trong buổi diễn tập; không đánh dấu đạt chỉ từ kiểm tra tĩnh hoặc nội dung runbook.

- [ ] `Win+1` đến `Win+7` đều mở đúng profile/cửa sổ và tài khoản ghi ở mục 2.
- [ ] `kitchen01` bị khóa tại `BN — Bếp Nóng`; `kitchen02` bị khóa tại `BN2 — Bếp Nóng 2`.
- [ ] Chín món ATC vẫn thuộc `BN`; năm món vận hành thuộc `BN2`.
- [ ] `atc_demo_seed.sql` báo `63/9/PASS`.
- [ ] `atc_demo_scenario.sql` báo `9/9/1/PASS`.
- [ ] `T01` trống, không khóa và không có phiếu mở.
- [ ] `T04`/`T05` đều `OPEN`, món `DONE`, unpaid; cặp backup ghép-trả `T06`/`T07` chưa bị chạm.
- [ ] `T08`/`T09`/`T10`/`VIP3`/`VIP4` chỉ dành cho hàng đợi ATC có marker.
- [ ] Không món ATC nào xuất hiện trong Sale, Set Menu, trả món hoặc báo cáo bảy ngày.
- [ ] Hàng đợi ATC không chứa operational row không có marker.
- [ ] Báo cáo có đúng bảy ngày doanh thu khác 0 từ giao dịch OMS thật.
- [ ] `Win+5` chỉ thấy ticket vận hành tại `Bếp Nóng 2`; `Win+6` chỉ thấy chín món ATC tại `Bếp Nóng`.
- [ ] `GIAM10` active/auto; `PV-VIP-UUDAI`, `Chọn nước dùng kèm`, `UUDAI_VIP5` chưa tồn tại trước Luồng 3.
- [ ] API health `200`; backend/NextERP env đúng môi trường; `db-config.sql` đã nạp sau `ConfigValueSeeder`; API đã restart.
- [ ] Azure OpenAI, MInvoice và Print Service đã smoke-test; không dùng tra cứu MST vì `einvoice.taxlookup_api_key` chưa có.
- [ ] `NVL_GAO_ST25` bắt đầu đúng `10 kg`; `VIP1` open/unpaid; drawer `cashier01` đang mở.
- [ ] **PENDING rehearsal:** Top 8 ban đầu đúng chính xác: Mì xào hải sản; Gỏi gà xé phay; Bún bò Huế; Nộm sứa hoa chuối; Gỏi tôm càng; Phở gà; Cơm gà Hải Nam; Lẩu riêu cua bắp bò.
- [ ] **PENDING rehearsal:** `Lẩu hải sản` nhìn thấy trong hàng đợi nhưng không xuất hiện trong Top 8.
- [ ] **PENDING rehearsal:** `In tạm tính` tạo đúng bản in vật lý hoặc print job dự kiến, và thao tác đóng phiếu bằng `Kết thúc` tạo final receipt job.
- [ ] **PENDING rehearsal:** MInvoice trả đúng phản hồi `issued` hoặc `pending` đã chốt để dùng cho rehearsal fallback.
- [ ] **PENDING rehearsal:** `Phân tích bằng AI` giải thích đúng báo cáo hiện tại và bộ lọc đang hiển thị.
- [ ] **PENDING rehearsal:** Một AI chat mới trả lời đúng prompt `Phân tích doanh thu từng ngày trong 7 ngày gần nhất và bắt buộc trình bày bằng biểu đồ đường.` và render biểu đồ đường nội tuyến trong chat.

## 9. Bảng cứu hộ theo hợp đồng hai trạm

Không dùng SQL để cứu Sale, cấu hình, kho, ghép/trả hoặc báo cáo. Chỉ hai script mục 6 được phép phục hồi phần ATC.

| Sự cố | Cách cứu hộ ngay | Câu nói ngắn trên sân khấu |
|---|---|---|
| Hàng đợi `BN — Bếp Nóng` có operational row không marker | Xác định bàn của dòng; dùng đúng OMS/KDS để hoàn tất hoặc hủy operational row trước. Chỉ sau khi `BN` sạch mới chạy lại `atc_demo_scenario.sql`, làm mới `Win+6`, kiểm tra `9/9/1/PASS`. | “Em làm sạch giao dịch vận hành ngoài kịch bản rồi khôi phục snapshot ATC độc lập.” |
| Hàng đợi `BN2 — Bếp Nóng 2` có dòng lạ | Trên `Win+5`, tìm theo mã bàn; chỉ tiếp tục dòng dự kiến của `T01`, `T04` hoặc `T05`. Không xóa hàng loạt, không chạy script ATC, không chuyển sang `Win+6`. | “Em định vị đúng ticket vận hành theo bàn trước khi tiếp tục.” |
| `T01` không trống hoặc bị khóa | Đóng panel bằng `X`; hoàn tất/hủy phiếu qua OMS hoặc phục hồi snapshot ứng dụng/cơ sở dữ liệu đã chuẩn bị trước luồng. Kiểm tra lại T01 empty/unlocked rồi chạy lại Sale từ đầu trên chính T01; không đổi sang bàn khác. | “Em phục hồi đúng bàn Sale về trạng thái chuẩn rồi chạy lại luồng.” |
| `T04/T05` không thể ghép hoặc không còn `DONE` | Dùng cặp UI-prepared `T06/T07`; thực hiện lại ghép/trả hoàn toàn bằng OMS/KDS `Bếp Nóng 2`. | “Em chuyển sang cặp phiếu phục hồi có cùng trạng thái nghiệp vụ.” |
| GIAM10 không tự áp dụng | Kiểm tra lại ngưỡng và tổng tiền trên màn hình; làm mới phiếu một lần. Không chọn GIAM10 thủ công để giả lập tự động. | “Em giữ nguyên tiêu chí tự động và kiểm tra lại điều kiện của hóa đơn.” |
| Máy in không phản hồi | Chỉ vào toast/tác vụ print job rồi tiếp tục; không bấm nút in hoặc `Kết thúc` lặp lại. | “Hệ thống đã tạo tác vụ; thiết bị ngoại vi xử lý hàng đợi in.” |
| MInvoice không phản hồi | Dừng ở modal hóa đơn với thông tin người mua và dòng hàng; không bấm `Xuất hóa đơn` lần hai. | “Dữ liệu phát hành đã được chuẩn hóa và trạng thái tích hợp được theo dõi trên phiếu.” |
| Tồn kho không đúng mốc | Dừng trước `Ghi nhập/xuất`; đối chiếu ledger bằng UI. Sau buổi trình bày dùng movement bù, không xóa lịch sử. | “Em dừng trước khi ghi để bảo toàn sổ movement.” |
| AI phản hồi chậm | Giữ báo cáo hiện tại; mở hội thoại đã chạy thử với cùng bộ lọc và đúng câu hỏi biểu đồ đường. | “Đây là phân tích được tạo từ cùng bảy ngày giao dịch đang hiển thị.” |

## 10. Tự kiểm nhịp và ranh giới

- Tổng: `00:00–30:00 = 30 phút` đúng tuyệt đối.
- Giới thiệu `0:30`; Sale `9:00`; ATC `4:00`; cấu hình `6:00`; kho `2:30`; ghép/trả `3:30`; báo cáo/AI `4:00`; kết luận `0:30`.
- Mọi lần `Bắt đầu`/`Sẵn sàng`/xử lý return vận hành đều ở `Win+5` / `kitchen02` / `Bếp Nóng 2`.
- Mọi thao tác ATC đều ở `Win+6` / `kitchen01` / `Bếp Nóng`; ATC không bấm `Xong`.
- Sale chỉ dùng `T01`; cấu hình chỉ dùng `VIP1`; ATC chỉ dùng `T08/T09/T10/VIP3/VIP4`.
- Ghép/trả dùng `T04/T05`; `T06/T07` chỉ phục hồi ghép/trả.
