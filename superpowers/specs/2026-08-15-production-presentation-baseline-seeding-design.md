# Thiết kế production presentation baseline cho kịch bản bảo vệ

## 1. Mục tiêu

Tạo một lớp seed có điều kiện dành riêng cho database dùng trong buổi bảo vệ đồ án. Lớp này dựng toàn bộ master data và opening stock chắc chắn cần cho năm luồng vận hành cùng luồng KDS ATC, nhưng không dựng sẵn các giao dịch mà người trình bày phải thực hiện qua OMS.

Thiết kế phải bảo đảm:

- Database mới có đủ hai quầy, bốn khu, bàn, ba bếp, menu, routing, bảng giá, chính sách giảm giá, BOM và tồn đầu kỳ.
- Hai quầy độc lập; mỗi quầy sở hữu đúng hai khu.
- `BN — Bếp Nóng` chỉ phục vụ chín món ATC.
- `BN2 — Bếp Nóng 2` phục vụ món nóng ngoài ATC và toàn bộ luồng vận hành chính.
- `BL — Bếp Lạnh` phục vụ món nguội, tráng miệng và đồ uống.
- Hai script ATC hiện tại không thay đổi.
- Chín món ATC giữ nguyên `item_id`, `item_code`, tên và station mà script đang kiểm tra.
- Mọi recipe là dữ liệu khai báo cố định, đúng ngữ nghĩa; không gán BOM ngẫu nhiên.
- Seeder không tạo ticket, order, ca thu ngân đang mở, payment, invoice hoặc doanh thu lịch sử.
- Dữ liệu chỉ được tạo khi người triển khai chủ động bật flag một lần.

## 2. Phạm vi và ranh giới

### 2.1. Presentation baseline được phép tạo

- Ca làm việc.
- Quầy, khu vực và bàn.
- Trạm bếp.
- UOM.
- Lý do hủy/trả/ghép phiếu.
- Category và mapping menu theo khu.
- 57 item bán, gồm 14 món cố định, 40 món bổ sung, hai nước ngọt và một item Set Menu ở trạng thái thường.
- Nguyên vật liệu, quy đổi UOM và BOM.
- Một bảng giá, một variant mặc định và giá đầy đủ cho mọi item bán.
- Hai chính sách giảm giá tự động.
- Opening stock và low-stock threshold.
- Hai máy POS với token cố định cho browser profile Windows.

### 2.2. Không thuộc presentation baseline

- `CashDrawerSession` đang mở.
- Ticket `VIP1`, `T04`, `T05` hoặc bất kỳ ticket nào khác.
- Order, OrderItem, trạng thái KDS, return line hoặc movement hoàn kho.
- Payment, hóa đơn thường, hóa đơn điện tử.
- Bảy ngày doanh thu báo cáo.
- Lịch sử thời gian nấu và hàng đợi ATC.
- Printer/PrintConfig phụ thuộc tên Windows Print Spooler.
- `PV-VIP-UUDAI`, `Chọn nước dùng kèm`, `UUDAI_VIP5` hoặc Set Menu specialization của `CB_TRUA_VAN_PHONG`.

Các state trên tiếp tục được dựng bằng OMS/NextERP theo runbook. Riêng lịch sử và scenario ATC tiếp tục dùng hai SQL script hiện tại.

## 3. Kích hoạt trên production

Flag nguồn nằm trong `/etc/rpom/prod.env`:

```env
Seed__PresentationBaseline=true
```

`compose.prod.yaml` truyền flag vào API:

```yaml
environment:
  Seed__PresentationBaseline: ${Seed__PresentationBaseline:-false}
```

.NET đọc giá trị dưới key `Seed:PresentationBaseline`.

Quy trình triển khai:

1. Trên database mới, đặt flag thành `true`.
2. Chạy `docker compose --env-file /etc/rpom/prod.env -f compose.prod.yaml up -d --build`.
3. Xác nhận log báo presentation baseline hoàn tất.
4. Đổi flag về `false`.
5. Recreate API bằng `docker compose --env-file /etc/rpom/prod.env -f compose.prod.yaml up -d --force-recreate api`.

Chỉ restart container không đủ vì container sẽ giữ environment cũ.

`Seed:Demo` tiếp tục là `false` và tiếp tục bị cấm trong Production. Presentation baseline là pipeline riêng, không mở đường cho full demo seeder chạy trên Production.

## 4. Kiến trúc seeder

Orchestrator mới:

```text
PresentationBaselineSeeder
├── PresentationRestaurantSeeder
├── PresentationMenuSeeder
├── PresentationPricingSeeder
├── PresentationInventorySeeder
└── PresentationValidationSeeder
```

Thứ tự thực thi:

1. Essential seed hiện có chạy trước.
2. Policy kiểm tra `Seed:PresentationBaseline`.
3. Preflight kiểm tra xung đột natural key và chín ID ATC.
4. Mở một database transaction.
5. Chạy bốn seeder tạo dữ liệu.
6. Đồng bộ identity sequence của `Items` lên `MAX(id)`.
7. Chạy post-validation.
8. Commit transaction.

Nếu bất kỳ bước nào thất bại, toàn bộ presentation baseline rollback. Essential seed đã hoàn tất trước đó không bị rollback.

Không mở rộng `DemoDataSeeder` thành nhiều mode và không đưa dữ liệu nhà hàng vào essential seed.

## 5. Topology nhà hàng

Quan hệ domain phải là `Counter → Area → Table`.

| Quầy | Khu | Phí phục vụ | VAT phí phục vụ | Bàn |
|---|---|---:|---:|---|
| Quầy Trung Tâm | Sảnh chính | 0% | 0% | `T01–T10` |
| Quầy Trung Tâm | Khu VIP | 5% | 8% | `VIP1–VIP4` |
| Quầy Sân Vườn | Khu Sân Vườn | 0% | 0% | `SV01–SV05` |
| Quầy Sân Vườn | Phòng Riêng | 10% | 8% | `PR01–PR04` |

Mọi bàn active và bắt đầu ở trạng thái `AVAILABLE`.

Phân bổ runbook tại Quầy Trung Tâm:

- Sale: `Sảnh chính/T01`.
- Cấu hình Set Menu: `Khu VIP/VIP1`.
- Ghép/trả: `T04/T05`; `T06/T07` là cặp dự phòng.
- ATC: `T08/T09/T10` và `VIP3/VIP4`.
- `T02/T03/VIP2` là bàn dự phòng chưa chạm.

Quầy Sân Vườn không tham gia luồng demo chính. Nó tồn tại để thể hiện multi-counter và dữ liệu menu/khu hợp lệ.

## 6. Trạm bếp và quy tắc routing

| Code | Tên | Sử dụng |
|---|---|---|
| `BN` | Bếp Nóng | Chỉ chín món ATC |
| `BN2` | Bếp Nóng 2 | Món nóng ngoài ATC và năm luồng vận hành |
| `BL` | Bếp Lạnh | Gỏi bổ sung, tráng miệng, đồ uống |

Không item ATC nào được dùng trong năm luồng còn lại. Không món vận hành nào được tạo lịch sử ATC.

## 7. Category và menu theo khu

Hai root category:

- `HANG_BAN — Hàng bán`.
- `NGUYEN_VAT_LIEU — Nguyên vật liệu`.

Tám leaf category bán hàng:

1. `KV_GOI — Gỏi & Nộm`.
2. `KV_CHIEN — Món chiên`.
3. `MC_COM — Cơm`.
4. `MC_PHO — Phở & Bún`.
5. `MC_MI — Mì & Miến`.
6. `LN_LAU — Lẩu`.
7. `DOUONG_NGOT — Nước ngọt & Nước suối`.
8. `TM_TRANGMIENG — Tráng miệng`.

Category `CB_SET — Combo & Set Menu` chứa item trình diễn Set Menu.

Root `HANG_BAN` được gắn vào cả bốn area bằng `AreaMenuCategory`. Read-side bung subtree theo `Category.Path`, vì vậy không seed lặp tám mapping leaf cho từng area.

Mỗi item có đúng một `ItemCategory` với `IsMain=true`.

## 8. Hợp đồng ID cố định

Các ID dưới đây là hợp đồng bất biến với SQL ATC và runbook:

| ID | Code | Tên | Station | Prep |
|---:|---|---|---|---:|
| 5 | `KV_GOI_005` | Nộm sứa hoa chuối | `BN` | 5 phút |
| 10 | `KV_GOI_010` | Gỏi tôm càng | `BN` | 5 phút |
| 12 | `KV_GOI_012` | Gỏi gà xé phay | `BN` | 5 phút |
| 42 | `MC_COM_042` | Cơm gà Hải Nam | `BN` | 15 phút |
| 60 | `MC_PHO_060` | Phở gà | `BN` | 12 phút |
| 62 | `MC_PHO_062` | Bún bò Huế | `BN` | 12 phút |
| 76 | `MC_MI_076` | Mì xào hải sản | `BN` | 10 phút |
| 89 | `LN_LAU_089` | Lẩu hải sản | `BN` | 25 phút |
| 91 | `LN_LAU_091` | Lẩu riêu cua bắp bò | `BN` | 25 phút |

Năm món vận hành cũng giữ ID cũ để runbook dễ đối chiếu:

| ID | Code | Tên | Station | Prep |
|---:|---|---|---|---:|
| 13 | `KV_CHIEN_013` | Chả giò rế | `BN2` | 8 phút |
| 17 | `KV_CHIEN_017` | Mực chiên giòn | `BN2` | 8 phút |
| 37 | `MC_COM_037` | Cơm gà xối mỡ | `BN2` | 15 phút |
| 57 | `MC_PHO_057` | Phở bò tái | `BN2` | 12 phút |
| 63 | `MC_PHO_063` | Bún chả Hà Nội | `BN2` | 12 phút |

Preflight phải dừng với lỗi rõ ràng nếu một ID cố định đã bị item khác chiếm hoặc code đã tồn tại dưới ID khác. Seeder không di chuyển hoặc update item có sẵn để che xung đột.

Sau khi seed toàn bộ item, sequence được set về giá trị lớn nhất đang có để item tạo từ ERP không đụng ID seed.

## 9. Catalog 40 món bổ sung

ID bổ sung bắt đầu từ 101 để không lấp khoảng ID thuộc hợp đồng ATC.

| ID | Code | Tên | UOM | Station | Prep | Giá trước VAT |
|---:|---|---|---|---|---:|---:|
| 101 | `KV_GOI_101` | Gỏi ngó sen tôm thịt | đĩa | `BL` | 8 | 109.000đ |
| 102 | `KV_GOI_102` | Gỏi xoài khô bò | đĩa | `BL` | 8 | 89.000đ |
| 103 | `KV_GOI_103` | Gỏi bò bóp thấu | đĩa | `BL` | 8 | 119.000đ |
| 104 | `KV_GOI_104` | Nộm rau muống tai heo | đĩa | `BL` | 8 | 89.000đ |
| 105 | `KV_GOI_105` | Gỏi mực chua cay | đĩa | `BL` | 8 | 119.000đ |
| 106 | `KV_CHIEN_106` | Khoai tây chiên | đĩa | `BN2` | 8 | 49.000đ |
| 107 | `KV_CHIEN_107` | Nem chua rán | đĩa | `BN2` | 10 | 69.000đ |
| 108 | `KV_CHIEN_108` | Cánh gà chiên mắm | đĩa | `BN2` | 15 | 89.000đ |
| 109 | `KV_CHIEN_109` | Tôm chiên xù | đĩa | `BN2` | 12 | 119.000đ |
| 110 | `KV_CHIEN_110` | Đậu hũ chiên sả | đĩa | `BN2` | 10 | 59.000đ |
| 111 | `MC_COM_111` | Cơm sườn bì chả | phần | `BN2` | 15 | 89.000đ |
| 112 | `MC_COM_112` | Cơm tấm sườn nướng | phần | `BN2` | 15 | 85.000đ |
| 113 | `MC_COM_113` | Cơm chiên Dương Châu | phần | `BN2` | 12 | 79.000đ |
| 114 | `MC_COM_114` | Cơm chiên hải sản | phần | `BN2` | 15 | 99.000đ |
| 115 | `MC_COM_115` | Cơm bò lúc lắc | phần | `BN2` | 15 | 109.000đ |
| 116 | `MC_PHO_116` | Phở bò chín | tô | `BN2` | 12 | 79.000đ |
| 117 | `MC_PHO_117` | Phở bò tái nạm | tô | `BN2` | 12 | 85.000đ |
| 118 | `MC_PHO_118` | Bún riêu cua | tô | `BN2` | 15 | 75.000đ |
| 119 | `MC_PHO_119` | Bún thịt nướng | tô | `BN2` | 15 | 89.000đ |
| 120 | `MC_PHO_120` | Hủ tiếu Nam Vang | tô | `BN2` | 15 | 95.000đ |
| 121 | `MC_MI_121` | Mì xào bò | tô | `BN2` | 12 | 89.000đ |
| 122 | `MC_MI_122` | Mì Quảng | tô | `BN2` | 15 | 95.000đ |
| 123 | `MC_MI_123` | Miến xào cua | tô | `BN2` | 15 | 119.000đ |
| 124 | `MC_MI_124` | Mì vịt tiềm | tô | `BN2` | 20 | 109.000đ |
| 125 | `MC_MI_125` | Mì hoành thánh | tô | `BN2` | 15 | 95.000đ |
| 126 | `LN_LAU_126` | Lẩu Thái tom yum | phần | `BN2` | 25 | 399.000đ |
| 127 | `LN_LAU_127` | Lẩu gà lá é | phần | `BN2` | 25 | 359.000đ |
| 128 | `LN_LAU_128` | Lẩu bò nhúng giấm | phần | `BN2` | 25 | 389.000đ |
| 129 | `LN_LAU_129` | Lẩu nấm chay | phần | `BN2` | 25 | 329.000đ |
| 130 | `LN_LAU_130` | Lẩu cá kèo | phần | `BN2` | 25 | 379.000đ |
| 131 | `DOUONG_NGOT_131` | 7Up lon | lon | `BL` | 1 | 20.000đ |
| 132 | `DOUONG_NGOT_132` | Sprite lon | lon | `BL` | 1 | 20.000đ |
| 133 | `DOUONG_NGOT_133` | Fanta cam lon | lon | `BL` | 1 | 20.000đ |
| 134 | `DOUONG_NGOT_134` | Lavie chai 500ml | chai | `BL` | 1 | 15.000đ |
| 135 | `DOUONG_NGOT_135` | Aquafina chai 500ml | chai | `BL` | 1 | 15.000đ |
| 136 | `TM_TRANGMIENG_136` | Bánh flan | phần | `BL` | 5 | 35.000đ |
| 137 | `TM_TRANGMIENG_137` | Rau câu dừa | phần | `BL` | 5 | 39.000đ |
| 138 | `TM_TRANGMIENG_138` | Panna cotta chanh dây | phần | `BL` | 8 | 49.000đ |
| 139 | `TM_TRANGMIENG_139` | Chè khúc bạch | ly | `BL` | 8 | 45.000đ |
| 140 | `TM_TRANGMIENG_140` | Sữa chua nếp cẩm | ly | `BL` | 5 | 39.000đ |

Ba item hỗ trợ:

| ID | Code | Tên | State ban đầu | Giá |
|---:|---|---|---|---:|
| 141 | `DOUONG_NGOT_141` | Coca-Cola lon | stockable, không recipe, `BL` | 20.000đ |
| 142 | `DOUONG_NGOT_142` | Pepsi lon | stockable, không recipe, `BL` | 20.000đ |
| 143 | `CB_TRUA_VAN_PHONG` | Set cơm trưa văn phòng | item thường, không stock, không recipe, không station | 149.000đ |

Món ăn dùng VAT 8%; nước đóng lon/chai dùng VAT 10%. Giá entry là giá trước VAT.

## 10. UOM và nguyên vật liệu

UOM được seed:

```text
phan, to, dia, chai, lon, ly, con, suat, qua, kg, g, l, ml
```

Nguyên vật liệu chia theo các nhóm con của `NGUYEN_VAT_LIEU`:

- `NVL_THIT_GIA_CAM — Thịt & gia cầm`.
- `NVL_HAI_SAN — Hải sản`.
- `NVL_RAU_CU — Rau, củ & nấm`.
- `NVL_TINH_BOT — Gạo, bún, phở & mì`.
- `NVL_GIA_VI — Gia vị & nước sốt`.
- `NVL_NUOC_DUNG — Nước dùng & nguyên liệu chế biến`.
- `NVL_TRANG_MIENG — Nguyên liệu tráng miệng`.
- `NVL_KHO_DEMO — Vật tư kho trình diễn`.

Quy tắc:

- Nguyên liệu khối lượng dùng base `kg`; conversion `g` có `FactorToBase=0.001`.
- Nguyên liệu chất lỏng dùng base `l`; conversion `ml` có `FactorToBase=0.001`.
- Trứng dùng base `quả` và không có conversion khối lượng giả.
- Mọi nguyên liệu active, stockable, không recipe và không station.
- Mọi món chế biến active, không stockable và có recipe.
- Nước đóng lon/chai active, stockable, không recipe; bị trừ trực tiếp theo lon/chai.

Nguyên vật liệu phải dùng tên cụ thể, ví dụ `Thịt bò thăn`, `Bắp bò`, `Đùi gà`, `Tôm sú`, `Mực ống`, `Bánh phở tươi`, `Nước dùng bò`; không dùng các tên chung chung kiểu `Nguyên liệu 1`.

## 11. BOM cố định

Mỗi số lượng dưới đây là định mức cho một đơn vị bán. `g/ml` được converter đổi về base trước khi tạo stock movement.

### 11.1. Năm món vận hành

| Món | BOM |
|---|---|
| Chả giò rế | Bánh tráng rế 80g; thịt heo xay 100g; tôm sú 50g; khoai môn 40g; dầu ăn 30ml |
| Mực chiên giòn | Mực ống 180g; bột chiên giòn 60g; dầu ăn 40ml; tương ớt 20ml |
| Cơm gà xối mỡ | Gạo thơm Jasmine 150g; đùi gà 280g; dầu ăn 30ml; nước tương 20ml; dưa leo 50g |
| Phở bò tái | Bánh phở tươi 200g; thịt bò thăn 120g; nước dùng bò 500ml; hành tây 20g; rau thơm 20g |
| Bún chả Hà Nội | Bún tươi 220g; thịt vai heo 150g; thịt heo xay 80g; nước mắm pha 40ml; rau sống 70g |

### 11.2. Chín món ATC

| Món | BOM |
|---|---|
| Nộm sứa hoa chuối | Sứa sơ chế 120g; hoa chuối 100g; cà rốt 30g; đậu phộng 20g; nước trộn gỏi 30ml |
| Gỏi tôm càng | Tôm càng 180g; ngó sen 80g; cà rốt 30g; rau thơm 20g; nước trộn gỏi 30ml |
| Gỏi gà xé phay | Thịt gà 150g; bắp cải 100g; hành tây 30g; rau thơm 20g; nước trộn gỏi 30ml |
| Cơm gà Hải Nam | Gạo Jasmine 150g; thịt gà 250g; nước dùng gà 250ml; gừng 10g; dưa leo 50g |
| Phở gà | Bánh phở tươi 200g; thịt gà 120g; nước dùng gà 500ml; hành tây 20g; rau thơm 20g |
| Bún bò Huế | Bún tươi 220g; bắp bò 100g; giò heo 100g; nước dùng bò 500ml; sả 15g |
| Mì xào hải sản | Mì trứng 180g; tôm sú 70g; mực ống 70g; rau củ thập cẩm 80g; dầu ăn 20ml |
| Lẩu hải sản | Tôm sú 150g; mực ống 150g; cá phi lê 150g; nấm tươi 100g; nước lẩu hải sản 1.2l; rau ăn lẩu 300g |
| Lẩu riêu cua bắp bò | Bắp bò 200g; riêu cua 150g; đậu hũ 150g; cà chua 100g; nước lẩu riêu 1.2l; rau ăn lẩu 300g |

### 11.3. Gỏi & Nộm bổ sung

| Món | BOM |
|---|---|
| Gỏi ngó sen tôm thịt | Ngó sen 100g; tôm sú 70g; thịt vai heo 70g; cà rốt 30g; rau thơm 20g; nước trộn gỏi 30ml |
| Gỏi xoài khô bò | Xoài xanh 120g; khô bò 60g; cà rốt 20g; đậu phộng 20g; rau thơm 20g; nước trộn gỏi 30ml |
| Gỏi bò bóp thấu | Thịt bò thăn 120g; hành tây 50g; cà rốt 30g; rau thơm 20g; đậu phộng 20g; nước trộn gỏi 30ml |
| Nộm rau muống tai heo | Rau muống 120g; tai heo 100g; cà rốt 30g; đậu phộng 20g; nước trộn gỏi 30ml |
| Gỏi mực chua cay | Mực ống 150g; hành tây 40g; cà rốt 30g; rau thơm 20g; nước trộn gỏi 35ml |

### 11.4. Món chiên bổ sung

| Món | BOM |
|---|---|
| Khoai tây chiên | Khoai tây 250g; dầu ăn 40ml |
| Nem chua rán | Nem chua 200g; dầu ăn 30ml; tương ớt 20ml |
| Cánh gà chiên mắm | Cánh gà 300g; nước mắm pha 30ml; tỏi 15g; dầu ăn 30ml |
| Tôm chiên xù | Tôm sú 180g; bột chiên giòn 70g; dầu ăn 40ml; tương ớt 20ml |
| Đậu hũ chiên sả | Đậu hũ 250g; sả 20g; dầu ăn 30ml; nước tương 20ml |

### 11.5. Cơm bổ sung

| Món | BOM |
|---|---|
| Cơm sườn bì chả | Gạo tấm 150g; sườn heo 180g; bì heo 50g; chả trứng 80g; dưa leo 50g |
| Cơm tấm sườn nướng | Gạo tấm 150g; sườn heo 200g; nước mắm pha 40ml; dưa leo 50g |
| Cơm chiên Dương Châu | Gạo Jasmine 180g; trứng gà 2 quả; lạp xưởng 50g; đậu Hà Lan 40g; tôm sú 40g; dầu ăn 20ml |
| Cơm chiên hải sản | Gạo Jasmine 180g; tôm sú 70g; mực ống 70g; rau củ thập cẩm 80g; dầu ăn 20ml |
| Cơm bò lúc lắc | Gạo Jasmine 150g; thịt bò thăn 150g; ớt chuông 60g; hành tây 40g; nước tương 25ml |

### 11.6. Phở & Bún bổ sung

| Món | BOM |
|---|---|
| Phở bò chín | Bánh phở tươi 200g; nạm bò 120g; nước dùng bò 500ml; hành tây 20g; rau thơm 20g |
| Phở bò tái nạm | Bánh phở tươi 200g; thịt bò thăn 60g; nạm bò 70g; nước dùng bò 500ml; hành tây 20g; rau thơm 20g |
| Bún riêu cua | Bún tươi 220g; riêu cua 120g; đậu hũ 80g; cà chua 80g; nước dùng riêu 500ml |
| Bún thịt nướng | Bún tươi 220g; thịt vai heo 180g; nước mắm pha 40ml; rau sống 70g; đậu phộng 15g |
| Hủ tiếu Nam Vang | Hủ tiếu 220g; thịt vai heo 80g; tôm sú 60g; thịt heo xay 40g; nước dùng heo 500ml; rau thơm 20g |

### 11.7. Mì & Miến bổ sung

| Món | BOM |
|---|---|
| Mì xào bò | Mì trứng 180g; thịt bò thăn 120g; rau củ thập cẩm 100g; nước tương 25ml; dầu ăn 20ml |
| Mì Quảng | Mì Quảng 200g; thịt gà 120g; tôm sú 50g; nước dùng gà 300ml; đậu phộng 15g; rau sống 30g |
| Miến xào cua | Miến dong 180g; thịt cua 80g; rau củ thập cẩm 80g; nước tương 20ml; dầu ăn 20ml |
| Mì vịt tiềm | Mì trứng 200g; thịt vịt 180g; nước dùng vịt 500ml; nấm tươi 50g |
| Mì hoành thánh | Mì trứng 180g; hoành thánh 150g; nước dùng heo 500ml; cải thìa 60g |

### 11.8. Lẩu bổ sung

| Món | BOM |
|---|---|
| Lẩu Thái tom yum | Tôm sú 120g; mực ống 120g; cá phi lê 120g; nấm tươi 100g; nước lẩu tom yum 1.2l; rau ăn lẩu 300g |
| Lẩu gà lá é | Thịt gà 400g; nấm tươi 100g; lá é 100g; nước lẩu gà lá é 1.2l |
| Lẩu bò nhúng giấm | Thịt bò thăn 350g; hành tây 100g; rau ăn lẩu 300g; nước lẩu nhúng giấm 1.2l; bún tươi 200g |
| Lẩu nấm chay | Nấm tươi 300g; đậu hũ 200g; rau ăn lẩu 300g; nước lẩu nấm 1.2l |
| Lẩu cá kèo | Cá kèo 400g; rau ăn lẩu 300g; cà chua 100g; nước lẩu cá kèo 1.2l; bún tươi 200g |

### 11.9. Tráng miệng

| Món | BOM |
|---|---|
| Bánh flan | Trứng gà 2 quả; sữa tươi 150ml; sữa đặc 50ml; đường 30g |
| Rau câu dừa | Bột rau câu 10g; nước cốt dừa 150ml; đường 50g |
| Panna cotta chanh dây | Kem sữa 120ml; sữa tươi 80ml; chanh dây 50g; gelatin 5g; đường 25g |
| Chè khúc bạch | Sữa tươi 100ml; kem sữa 100ml; gelatin 8g; hạnh nhân 10g; vải 50g |
| Sữa chua nếp cẩm | Sữa chua 150g; nếp cẩm 80g; nước cốt dừa 30ml; đường 20g |

Không tạo BOM cho nước lon/chai hoặc `CB_TRUA_VAN_PHONG`.

## 12. Opening stock

Opening stock được tạo qua `IStockMovementService`, không ghi thẳng `ItemStock` hoặc `BalanceAfter`.

Profile tồn đầu:

- Gạo, bún, phở, mì và rau dùng thường xuyên: 20kg/item.
- Thịt và gia cầm: 15kg/item.
- Hải sản: 12kg/item.
- Rau củ đặc thù, nấm, đậu hũ: 10kg/item.
- Gia vị khô và nguyên liệu tráng miệng: 8kg/item.
- Nước dùng: 30l/item.
- Dầu, sốt và gia vị lỏng: 10l/item.
- Coca-Cola, Pepsi, 7Up, Sprite, Fanta: 48 lon/item.
- Lavie và Aquafina: 48 chai/item.

Mỗi stockable item có low-stock threshold bằng 20% opening stock của chính item.

Opening movement chỉ được tạo khi item chưa có bất kỳ stock movement nào. Rerun không được nhập bù hoặc reset tồn kho.

`NVL_GAO_ST25 — Gạo ST25` là ngoại lệ có chủ đích:

- Base UOM `kg`.
- Conversion `1 g = 0.001 kg`.
- Opening stock đúng `10kg`.
- Không nằm trong BOM nào.
- Không station, không recipe.

Việc tách `NVL_GAO_ST25` bảo đảm Sale, Set Menu và ghép/trả không làm lệch state đầu của luồng kho. Trên sân khấu, ba movement đưa tồn từ `10 → 12 → 12.5 → 12.25kg`.

## 13. Bảng giá và giảm giá

Bảng giá:

- Code `PT-NIEM-YET`.
- Tên `Bảng giá niêm yết nhà hàng`.
- Hiệu lực từ `2026-01-01`, không có ngày kết thúc.
- Active.

Variant duy nhất trước demo:

- Code `PV-NIEM-YET`.
- Tên `Giá niêm yết`.
- Không giới hạn time/day.
- `AppliesToAllAreas=true`.

Không seed `PV-HAPPY` hoặc `PV-VIP`; chúng có thể gây overlap với variant tạo trực tiếp. Mọi item bán có đúng một `PriceEntry` trong variant mặc định. Giá khai báo cố định trong catalog, không tính từ item ID.

Hai chính sách seed:

### `GIAM10 — Ưu đãi hóa đơn`

- `TICKET_THRESHOLD`.
- Auto apply.
- Mọi ngày, mọi area.
- Từ 200.000đ: giảm 10%.
- Từ 500.000đ: giảm 15%.

Sale dùng `Phở bò tái ×3 + Chả giò rế ×1`, subtotal 306.000đ trước VAT/charge theo price entry, nên khớp tier 10% và chưa chạm tier 15%.

### `GIAM100 — Ưu đãi hóa đơn lớn`

- `TICKET_THRESHOLD`.
- Auto apply.
- Mọi ngày, mọi area.
- Từ 1.000.000đ: giảm cố định 100.000đ.

`UUDAI_VIP5` phải absent trước demo. Người trình bày tạo policy này ở chế độ manual và scope `Khu VIP`.

## 14. State Set Menu ban đầu

`CB_TRUA_VAN_PHONG — Set cơm trưa văn phòng`:

- Active.
- Base UOM `suat`.
- Thuộc `CB_SET`.
- Không stockable.
- Không recipe.
- Không kitchen station.
- Giá niêm yết 149.000đ.
- Không có row `SetMenu`.
- Không có `SetMenuDetail`.

`Cơm gà xối mỡ`, Coca-Cola và Pepsi đã tồn tại để làm component/modifier.

Các đối tượng sau phải absent:

- `PV-VIP-UUDAI`.
- Choice category `Chọn nước dùng kèm`.
- Discount policy `UUDAI_VIP5`.

Khi người trình bày bật Set Menu, container vẫn không có station. Main component `Cơm gà xối mỡ` mới route về `BN2`.

## 15. Dữ liệu vận hành phụ trợ

Ca làm việc:

| Code | Tên | Thời gian |
|---|---|---|
| `MORN` | Ca Sáng | 06:00–14:00 |
| `AFTER` | Ca Chiều | 14:00–22:00 |
| `NIGHT` | Ca Đêm | 22:00–06:00 ngày sau |

Lý do:

- `CUS_CHANGE_MIND — Khách thay đổi nhu cầu`.
- `OUT_OF_STOCK — Hết nguyên liệu`.
- `WRONG_DISH — Gọi nhầm món`.
- `FOREIGN_OBJECT — Món có dị vật`.
- `QUALITY — Chất lượng không đạt`.
- `OTHER — Lý do khác`.
- `MERGE — Hệ thống ghép phiếu`.

`QUALITY` phục vụ return flow. `MERGE` bắt buộc vì `MergeTicket` tìm reason active theo code này để ghi audit cho source ticket.

Hai POS terminal:

| Tên | DeviceToken |
|---|---|
| `POS-THU-NGAN-01` | `rpom-pos-thu-ngan-01-2026` |
| `POS-THU-NGAN-02` | `rpom-pos-thu-ngan-02-2026` |

POS terminal không bind Counter trong domain. Counter được chọn lúc login/vào ca. Runbook map mỗi token vào một browser profile Windows riêng.

Các dữ liệu sau đã do essential seed quản lý và không được presentation baseline tạo lại:

- Role, account, permission, page access.
- Print Service account.
- `CASH`, `QR`.
- Mệnh giá tiền mặt.
- Loại chứng từ thu/chi.
- ConfigValue và rounding config.

## 16. Máy in

Không seed `Printer` hoặc `PrintConfig` bằng tên giả. Tên printer phải trùng tuyệt đối tên Windows Print Spooler và được Windows Print Service đăng ký.

Precondition thủ công trước demo:

1. Chạy Windows Print Service bằng Print Service account.
2. Xác nhận printer thật đã đăng ký vào đúng Counter/KitchenStation.
3. Trong NextERP cấu hình `TAM_TINH`, `KET_THUC`, `KIEM_MON` nếu dùng và `BEP` cho `BN2` nếu cần.
4. In thử trước buổi bảo vệ.

## 17. Create-once và xử lý xung đột

Mỗi master row dùng natural key tương ứng:

- Station/UOM/Shift/Category/Item/PriceTable/PriceVariant/DiscountPolicy: code.
- Counter/Area: tên trong scope cha.
- Table: `(AreaId, Code)`.
- PriceEntry: `(PriceVariantId, ItemId)`.
- BOM: `(SellableItemId, MaterialItemId)`.
- AreaMenuCategory: `(AreaId, CategoryId)`.
- POS terminal: name và token.

Quy tắc:

```text
Không tồn tại → tạo.
Đã tồn tại và đúng contract → giữ nguyên.
Đã tồn tại nhưng sai contract → throw + rollback.
Không tự update, không tự xóa, không tự reset state.
```

Riêng opening stock: nếu item đã có movement, skip hoàn toàn vì balance là dữ liệu nghiệp vụ đã biến đổi hợp lệ.

Nếu cần trở lại baseline tuyệt đối, xóa database volume và dựng lại; không dùng startup seeder như công cụ reset.

## 18. Validation bắt buộc

Post-validation phải kiểm tra tối thiểu:

- Có đúng hai Counter và mỗi Counter có đúng hai Area theo contract.
- Có đủ 23 bàn, đúng area và đều active/available trên database mới.
- Có `BN`, `BN2`, `BL` active.
- Chín item ATC đúng ID/code/name/station/prep.
- Năm item vận hành đúng ID/code/name/station/prep.
- Không item ngoài chín item ATC route `BN`.
- Không item ATC route `BN2` hoặc `BL`.
- Có đúng 40 món bổ sung và ba item hỗ trợ.
- Mọi món recipe có ít nhất một BOM; nước đóng lon/chai và Set Menu container không có BOM.
- Mỗi BOM UOM là base UOM của material hoặc có conversion active.
- Mọi material trong BOM stockable, không recipe, không station.
- Mọi item bán có price entry mặc định dương.
- Chỉ có một default/unbounded variant trong bảng giá.
- Có đúng hai auto discount policy đã duyệt.
- Ba đối tượng tạo trên sân khấu đều absent.
- `NVL_GAO_ST25` có conversion gram và opening stock 10kg trên lần dựng mới.
- Hai POS token unique và active.
- Item identity sequence lớn hơn hoặc bằng `MAX(items.id)`.

Validation tuyệt đối không kiểm tra queue/history ATC vì phần đó thuộc script riêng.

## 19. Isolation với ATC

Hai script được giữ nguyên:

- `scripts/atc_demo_seed.sql` tạo 63 history row đánh dấu `__ATC_SEED__`.
- `scripts/atc_demo_scenario.sql` tạo queue tại `T08/T09/T10/VIP3/VIP4` và `BN`.

Presentation baseline chỉ tạo prerequisites tĩnh mà script cần:

- `Quầy Trung Tâm`.
- `Sảnh chính`, `Khu VIP`.
- Năm bàn ATC.
- `BN`.
- Chín item đúng ID/code/name/station.

Script scenario vẫn cần context giao dịch thật:

- Một cash drawer session tại Quầy Trung Tâm.
- Ít nhất một non-ATC OrderItem làm template context.

Runbook tiếp tục mở ca và chuẩn bị T04/T05 bằng OMS trước khi chạy scenario SQL. Baseline không tạo context giả.

## 20. Tác động tới runbook

Các bước chuẩn bị bằng ERP được loại bỏ:

- Tạo `BN2`.
- Tạo thêm bàn.
- Reroute năm món vận hành.
- Tạo `CB_TRUA_VAN_PHONG` và gán giá 149.000đ.
- Tạo `NVL_GAO_ST25`, conversion gram và nhập tồn đầu 10kg.
- Tạo POS terminal.
- Kiểm tra/tạo hai auto discount policy.

Các bước vẫn giữ:

- Nhập token POS vào từng browser profile Windows một lần.
- Cấu hình máy in thật.
- Mở ca thu ngân.
- Mở VIP1.
- Dựng T04/T05 và đưa món tới DONE bằng OMS/KDS.
- Tạo bảy ngày doanh thu thật qua OMS.
- Tạo `PV-VIP-UUDAI`, `Chọn nước dùng kèm`, Set Menu specialization và `UUDAI_VIP5` trên sân khấu.
- Chạy hai SQL ATC theo thứ tự hiện tại.

## 21. Kiểm thử dự kiến

- Unit test policy: flag false không chạy; flag true được phép trong Production; `Seed:Demo=true` vẫn bị cấm.
- Integration test trên database trống: đủ topology, catalog, pricing, BOM và opening stock.
- Idempotency test: chạy baseline hai lần không tăng số row hoặc opening stock.
- Conflict test: chiếm trước một ATC ID bằng code khác thì baseline fail và rollback.
- Contract test: chín ATC ID/code/name/station đúng với hai SQL script.
- Routing test: chỉ chín item ATC ở `BN`; năm món vận hành ở `BN2`.
- Inventory test: bắt đầu một món vận hành tạo DEDUCT đúng định mức; full return tạo RETURN_IN đúng định mức.
- UOM test: `500g → 0.5kg`, `250g → 0.25kg` cho `NVL_GAO_ST25`.
- Price test: order Sale có subtotal 306.000đ và `GIAM10` tự áp dụng tier 10%.
- Set Menu precondition test: item container tồn tại nhưng row SetMenu/choice/variant/manual policy chưa tồn tại.
- Sequence test: tạo item mới sau baseline nhận ID lớn hơn 143.

## 22. Tiêu chí hoàn tất

Thiết kế được coi là triển khai đúng khi database mới sau essential seed, presentation baseline và `db-config` có thể đi thẳng vào phần chuẩn bị OMS của runbook mà không cần tạo tay lại master data; đồng thời hai SQL ATC chạy nguyên trạng và queue `BN` hoàn toàn tách khỏi `BN2`.
