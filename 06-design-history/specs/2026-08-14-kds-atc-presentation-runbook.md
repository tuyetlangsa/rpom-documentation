# Kịch bản trình bày thuật toán ATC chỉ bằng màn hình KDS

## 1. Phạm vi

- Thời lượng: 4–5 phút.
- Chỉ trình chiếu trình duyệt KDS trên máy Windows.
- Không mở terminal, Swagger, database hoặc màn hình thu ngân khi đang trình bày.
- Chứng minh trực tiếp bốn hành vi:
  1. ATC không đơn thuần chọn món được gửi sớm nhất.
  2. Lệnh `Hối` được ưu tiên cao nhất.
  3. Lệnh `Ghim` của bếp được ưu tiên sau `Hối`.
  4. Danh sách được tính lại khi bếp bấm `Bắt đầu` hoặc bỏ ghim.

KDS chỉ chứng minh chất lượng quyết định trên một hàng đợi có kiểm soát. Không dùng màn hình này để tuyên bố một tỷ lệ giảm trễ trong thực tế nếu chưa có kết quả replay hoặc benchmark riêng.

## 2. Tài khoản và màn hình

| Hạng mục | Giá trị cần chuẩn bị |
|---|---|
| Thiết bị trình chiếu | Máy Windows |
| Trình duyệt | Chrome hoặc Edge |
| Tài khoản | `kitchen01` |
| Mật khẩu | `123` |
| Trạm bếp | `Bếp Nóng` |
| Tab KDS ban đầu | `Chưa làm` |
| Khu vực | `Tất cả khu` |
| Tên dải gợi ý | `Gợi ý nấu tiếp` |
| Số gợi ý | 8 |

Trước khi lên sân khấu, đăng nhập sẵn và mở toàn màn hình bằng `F11`. Không để trình duyệt hiện tab quản trị hoặc terminal.

## 3. Cấu hình ATC bắt buộc

| Khóa cấu hình | Giá trị |
|---|---:|
| `kitchen.atc.enabled` | `true` |
| `kitchen.atc.k` | `2.0` |
| `kitchen.atc.top_n` | `8` |
| `kitchen.atc.estimator.window_days` | `30` |
| `kitchen.atc.estimator.min_samples` | `5` |
| `kitchen.atc.estimator.outlier_cap_minutes` | `240` |
| `kitchen.atc.estimator.refresh_minutes` | `10` |
| `kitchen.atc.near_due_minutes` | `5` |
| `kitchen.atc.quick_minutes` | `4` |

## 4. Dữ liệu lịch sử cần chuẩn bị

`D` là ngày chạy script chuẩn bị. Mỗi món có 7 lần nấu hoàn tất từ `D-7` đến `D-1`, đều nằm trong cửa sổ 30 ngày. Con số trong bảng là số phút từ `StartCookAt` đến `ReadyAt`.

`PrepMinutes` là thời gian cam kết/cấu hình của món. `Trung vị` là thời gian nấu thực tế mà estimator học được và dùng làm `p`; hai giá trị này được phép khác nhau.

| ID | Món | PrepMinutes | D-7 | D-6 | D-5 | D-4 | D-3 | D-2 | D-1 | Trung vị `p` |
|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 5 | Nộm sứa hoa chuối | 5 | 4 | 5 | 5 | 5 | 6 | 6 | 7 | 5 |
| 10 | Gỏi tôm càng | 5 | 4 | 4 | 5 | 5 | 5 | 6 | 6 | 5 |
| 12 | Gỏi gà xé phay | 5 | 6 | 6 | 7 | 7 | 7 | 8 | 9 | 7 |
| 42 | Cơm gà Hải Nam | 15 | 7 | 7 | 8 | 8 | 8 | 9 | 10 | 8 |
| 60 | Phở gà | 12 | 5 | 5 | 6 | 6 | 6 | 7 | 8 | 6 |
| 62 | Bún bò Huế | 12 | 7 | 7 | 8 | 8 | 8 | 9 | 9 | 8 |
| 76 | Mì xào hải sản | 10 | 6 | 7 | 8 | 8 | 8 | 9 | 10 | 8 |
| 89 | Lẩu hải sản | 25 | 27 | 28 | 29 | 30 | 31 | 32 | 34 | 30 |
| 91 | Lẩu riêu cua bắp bò | 25 | 25 | 26 | 27 | 28 | 29 | 30 | 32 | 28 |

### Cấu trúc của từng bản ghi lịch sử

Với mỗi ô thời lượng trong bảng, tạo một `order_items` có:

- `status = 'DONE'`;
- `sent_at = start_cook_at - 10 phút`;
- `start_cook_at = thời điểm hiện tại - N ngày`;
- `ready_at = start_cook_at + số phút trong bảng`;
- `done_at = start_cook_at + 40 phút`;
- `notes = '__ATC_SEED__'` để có thể chạy lại và dọn dữ liệu;
- đúng `item_id`, `kitchen_station_id` và đơn vị tính của món thật.

Ví dụ bản ghi gần nhất của `Mì xào hải sản`:

- `start_cook_at = D-1`;
- `ready_at = start_cook_at + 10 phút`;
- thời lượng được estimator đọc là 10 phút.

Estimator sắp xếp cả 7 thời lượng và lấy phần tử giữa. Với `Mì xào hải sản`, dãy sau khi sắp xếp là `6, 7, 8, 8, 8, 9, 10`, nên `p = 8 phút`.

Không tạo lịch sử bằng cách bấm `Bắt đầu` rồi `Xong` ngay trong buổi trình bày. Việc đó sẽ sinh mẫu thời gian nấu vài giây và làm bẩn dữ liệu ước lượng.

## 5. Snapshot hàng đợi trước khi trình bày

Tạo 5 phiếu đang mở, gồm 8 lượt gửi bếp và 9 món dưới đây. Tất cả lượt gọi ở trạng thái `SENT`; tất cả món ở trạng thái `PENDING`, không phải món trả và được chuyển đến `Bếp Nóng`.

| Bàn | Món | Đã gửi cách hiện tại | Trạng thái đặc biệt |
|---|---|---:|---|
| T01, lượt 1 | Lẩu hải sản | 12 phút | Không hối, không ghim |
| T01, lượt 2 | Cơm gà Hải Nam | 9 phút | Không hối, không ghim |
| VIP2 | Gỏi gà xé phay | 7 phút | Phiếu được ghim |
| VIP2 | Bún bò Huế | 6 phút | Cùng phiếu được ghim |
| T03, lượt 1 | Phở gà | 5 phút | Không hối, không ghim |
| VIP1 | Mì xào hải sản | 4 phút | Hối |
| T02, lượt 1 | Nộm sứa hoa chuối | 3 phút | Không hối, không ghim |
| T03, lượt 2 | Lẩu riêu cua bắp bò | 2 phút | Không hối, không ghim |
| T02, lượt 2 | Gỏi tôm càng | 1 phút | Không hối, không ghim |

Không để món `PENDING` nào khác tại `Bếp Nóng`, vì món ngoài kịch bản có thể chen vào thứ tự gợi ý.

### Thứ tự phải nhìn thấy lúc bắt đầu

| Hạng | Món | Dấu hiệu trên KDS |
|---:|---|---|
| 1 | Mì xào hải sản | `Hối`, `Sắp tới hạn` |
| 2 | Gỏi gà xé phay | `Ghim`, `Trễ` |
| 3 | Bún bò Huế | `Ghim`, `Sắp tới hạn` |
| 4 | Nộm sứa hoa chuối | `Sắp tới hạn` |
| 5 | Gỏi tôm càng | `Sắp tới hạn` |
| 6 | Phở gà | `Sắp tới hạn` |
| 7 | Cơm gà Hải Nam | `Sắp tới hạn` |
| 8 | Lẩu riêu cua bắp bò | `Sắp tới hạn` |

`Lẩu hải sản` là món được gửi sớm nhất nhưng phải nằm ngoài Top 8. Đây là đối chứng trực quan với cách chỉ ưu tiên theo thời điểm gửi.

## 6. Chuẩn bị trên Windows trước giờ trình bày

Thực hiện tại thư mục `Rpom-backend` bằng PowerShell, không trình chiếu các lệnh này:

```powershell
Get-Content .\scripts\atc_demo_seed.sql -Raw | docker compose exec -T postgres psql -U postgres -d rpom
docker compose restart api
```

Sau khi API hoạt động ổn định, tạo snapshot hàng đợi ngay trước lượt trình bày:

```powershell
Get-Content .\scripts\atc_demo_scenario.sql -Raw | docker compose exec -T postgres psql -U postgres -d rpom
```

Script lịch sử chứa chính xác 7 mẫu của 9 món trong bảng và đặt đúng `PrepMinutes`, vì database seed mặc định dùng thời gian khác cho một số món. Script hàng đợi tự tạo phiếu tại các bàn thật `T01`, `T02`, `T03`, `VIP1`, `VIP2`; không còn phụ thuộc vào `order_id` hoặc `ticket_id` cũ.

Sau khi chạy snapshot:

1. Mở KDS sau cùng hoặc nhấn `Ctrl+R` để tải lại dữ liệu.
2. Chọn `Bếp Nóng` → `Chưa làm` → `Tất cả khu`.
3. Đếm đủ 9 món chờ.
4. Đối chiếu đủ 8 chip theo đúng thứ tự ở mục 5.
5. Nhấn `F11`.
6. Không thao tác thêm cho đến lúc trình bày.

## 7. Kịch bản thao tác và lời nói

### Bước 1 — Giới thiệu hàng đợi, 0:00–0:35

**Màn hình:** KDS, tab `Chưa làm`.

**Thao tác:** Chưa bấm gì; chỉ chuột vào các thẻ món và dải `Gợi ý nấu tiếp`.

**Lời nói:**

> Đây là hàng đợi hiện tại của Bếp Nóng. Các món vẫn được giữ nguyên theo phiếu để nhân viên theo dõi, còn dải Gợi ý nấu tiếp là lớp hỗ trợ quyết định của ATC. Thuật toán không tự đổi trạng thái món và bếp vẫn là người quyết định cuối cùng.

### Bước 2 — Chứng minh ATC khác chọn món cũ nhất, 0:35–1:20

**Thao tác:** Trỏ vào `Lẩu hải sản` của bàn T01, lượt 1, sau đó trỏ lên dải gợi ý.

**Lời nói:**

> Lẩu hải sản đã chờ 12 phút, là món được gửi sớm nhất, nhưng cần khoảng 30 phút để nấu. Nếu chỉ theo thời điểm gửi thì bếp sẽ chọn món này trước. ATC cân bằng thời gian xử lý với hạn phục vụ, nên món này không nằm trong tám đề xuất đầu; các món ngắn và đang sát hạn được đưa lên trước.

> Trong ví dụ một bếp xử lý tuần tự, 10 phút đầu có thể hoàn tất Nộm sứa hoa chuối và Gỏi tôm càng, mỗi món khoảng 5 phút. Nếu bắt đầu bằng Lẩu hải sản thì sau 10 phút vẫn chưa có món nào hoàn tất. Đây là hiệu quả về thông lượng mà thứ tự ATC đang hướng tới trên cùng một hàng đợi.

### Bước 3 — Chứng minh quy tắc ưu tiên nghiệp vụ, 1:20–2:00

**Thao tác:** Trỏ lần lượt vào ba chip đầu.

**Lời nói:**

> Hạng một là Mì xào hải sản vì thu ngân đã gửi yêu cầu Hối. Hai món tiếp theo thuộc phiếu VIP2 đã được bếp Ghim. Sau các ưu tiên thủ công này, thuật toán mới xếp các món còn lại theo chỉ số ATC. Thứ tự override là Hối, sau đó Ghim, rồi mới đến điểm ATC.

Giữ chuột trên một chip khoảng một giây để tooltip hiện `~N' nấu`. Đây là `p` lấy từ trung vị lịch sử ở mục 4, không phải thời gian người trình bày tự nhập trong lúc chạy KDS.

### Bước 4 — Chứng minh gợi ý liên kết đúng món và tự tính lại, 2:00–2:45

**Thao tác:**

1. Bấm chip `#1 Mì xào hải sản`.
2. KDS đưa người dùng đến đúng phiếu VIP1 và đúng dòng món.
3. Bấm `Bắt đầu` tại dòng `Mì xào hải sản`.
4. Chờ dải gợi ý cập nhật.

**Lời nói:**

> Khi bếp chọn gợi ý, hệ thống đưa thẳng đến đúng phiếu và đúng món. Tôi bắt đầu món này. Vì ATC chỉ xét các món còn ở trạng thái Chưa làm, Mì xào hải sản lập tức rời khỏi danh sách và toàn bộ thứ hạng được tính lại theo trạng thái mới.

**Kết quả bắt buộc:** `Mì xào hải sản` biến mất khỏi dải; hai món của VIP2 lên đầu.

### Bước 5 — Chứng minh bếp có quyền can thiệp, 2:45–3:35

**Thao tác:**

1. Bấm chip gợi ý đầu tiên của phiếu VIP2 để mở đúng thẻ.
2. Bấm biểu tượng ghim có tooltip `Bỏ ghim order`.
3. Chờ dải gợi ý cập nhật.

**Lời nói:**

> Ghim là quyền ưu tiên thủ công của bếp. Khi tôi bỏ ghim phiếu VIP2, hai món này không còn được cưỡng bức lên đầu. Danh sách quay về thứ tự điểm ATC tự nhiên: các món khoảng 5–6 phút và đang sát hạn đứng trước các món lẩu 28–30 phút.

**Kết quả bắt buộc:** `Nộm sứa hoa chuối` và `Gỏi tôm càng` đi lên trước các món dài hơn.

### Bước 6 — Chốt luồng, 3:35–4:30

**Thao tác:**

1. Bấm chip tự nhiên đang đứng đầu.
2. Bấm `Bắt đầu` cho món đó.
3. Chuyển sang tab `Đang làm`.

**Lời nói:**

> Tôi tiếp tục nhận món đứng đầu theo điểm ATC. Tab Đang làm xác nhận hai món đã được bếp tiếp nhận, còn dải gợi ý tiếp tục đề xuất trên phần hàng đợi chưa làm. Như vậy ATC là một lớp xếp thứ tự động, phản ứng theo trạng thái thời gian thực nhưng không thay thế thao tác nghiệp vụ của nhân viên bếp.

Không bấm `Xong` trong kịch bản này.

## 8. Tiêu chí pass/fail trước khi lên sân khấu

| Kiểm tra | Pass khi |
|---|---|
| Danh sách ứng viên | Đúng 9 món, không có món ngoài kịch bản |
| Top N | Hiển thị đúng 8 chip |
| Đối chứng | Lẩu hải sản 12 phút không nằm trong Top 8 |
| Hối | Mì xào hải sản đứng hạng 1 |
| Ghim | Hai món VIP2 đứng ngay sau món Hối |
| Chọn chip | KDS cuộn/mở đúng phiếu và đúng món |
| Bắt đầu | Món vừa bắt đầu biến mất khỏi gợi ý |
| Bỏ ghim | Hai món VIP2 mất ưu tiên cưỡng bức |
| Tab Đang làm | Hiện các món vừa nhận nấu |

Nếu bất kỳ tiêu chí nào không đạt, không dùng snapshot đó để trình bày. Chạy lại dữ liệu trên database sạch, làm mới trang và kiểm tra lại từ đầu.

## 9. Câu kết luận được phép sử dụng

> Trên cùng một snapshot hàng đợi, ATC tránh việc khóa bếp vào món lâu chỉ vì món đó đến sớm; nó ưu tiên các món có tỷ lệ giữa thời gian nấu và độ khẩn cấp tốt hơn, đồng thời vẫn tôn trọng lệnh Hối và Ghim. Khi trạng thái bếp thay đổi, thứ tự được tính lại ngay.

Không dùng câu “ATC giảm X% thời gian chờ” hoặc “ATC tối ưu hơn X%” nếu không trình bày kèm benchmark độc lập có cùng dữ liệu đầu vào và cùng giả định năng lực bếp.
