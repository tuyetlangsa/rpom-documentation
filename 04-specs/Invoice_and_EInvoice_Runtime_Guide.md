# Hóa đơn và hóa đơn điện tử trong RPOM

> Mục đích: tài liệu học và thuyết trình về toàn bộ vòng đời tính tiền, hóa đơn nội bộ,
> bản in và hóa đơn điện tử của RPOM.
>
> Phạm vi đối chiếu: source code hiện tại tại ngày 2026-08-17. Khi tài liệu cũ khác với
> hành vi trong code, source code là nguồn sự thật.

## 1. Mô hình cần nhớ

Trong RPOM, từ "hóa đơn" có thể đang được dùng để nói về nhiều đối tượng khác nhau.
Không nên đồng nhất phiếu bán hàng, bản in tạm tính, snapshot tài chính và hóa đơn điện tử.

```text
Ticket đang mở
   │
   ├── In TAM_TINH
   │     └── Đọc Ticket và TicketItemSum hiện tại
   │
   ├── Thanh toán tiền mặt/QR
   │
   └── CloseTicket
         │
         ├── Đóng Ticket
         ├── Tạo TicketInvoice + TicketInvoiceLine bất biến
         ├── In KET_THUC từ TicketInvoice
         └── Tạo hoặc cho phép tạo EInvoice
               │
               ├── Bổ sung thông tin người mua
               ├── Gửi MInvoice
               ├── Nhận số hóa đơn, MCQT và mã tra cứu
               └── Tải PDF hóa đơn điện tử
```

Câu dễ nhớ:

> `Ticket` là dữ liệu đang bán → `TicketInvoice` là dữ liệu tài chính đã chốt →
> `EInvoice` là quá trình phát hành hóa đơn điện tử hợp pháp.

## 2. Phân biệt các thành phần

| Thành phần | Ý nghĩa | Khả năng thay đổi | Thời điểm tạo hoặc sử dụng |
|---|---|---|---|
| `Ticket` | Phiếu đang phục vụ và tính tiền | Có | Khi mở bàn hoặc mở phiếu |
| `TAM_TINH` | Bản in tạm tính để khách kiểm tra | Đọc dữ liệu live | Có thể in trước thanh toán |
| `TicketInvoice` | Snapshot hóa đơn nội bộ sau khi chốt phiếu | Không | Khi `CloseTicket` |
| `KET_THUC` | Bản in hóa đơn cuối cùng | Không đổi vì đọc snapshot | Sau khi đóng phiếu |
| `EInvoice` | Hồ sơ vòng đời phát hành hóa đơn điện tử qua MInvoice | Thay đổi theo state machine | Tự tạo lúc đóng hoặc tạo thủ công |
| PDF hóa đơn điện tử | Chứng từ do MInvoice cung cấp | Không | Sau khi phát hành thành công |

### 2.1. Ticket

`Ticket` là phiếu bán hàng đang hoạt động. Trong lúc khách gọi thêm món, trả món, áp dụng
giảm giá hoặc thanh toán, các tổng tiền của Ticket vẫn có thể được tính lại.

Ticket không phải snapshot cuối cùng và không nên được dùng làm nguồn báo cáo lịch sử sau
khi phiếu đã đóng.

### 2.2. Bản in TAM_TINH

Khi in tạm tính, hệ thống đọc trực tiếp:

- `Ticket` hiện tại.
- `TicketItemSum` hiện tại.
- Tổng tiền, giảm giá, VAT và service charge hiện tại.

Nếu sau đó người dùng thêm món hoặc áp dụng lại giảm giá, lần in tạm tính tiếp theo có thể khác.
In `TAM_TINH` không đóng Ticket và không tạo `TicketInvoice`.

### 2.3. TicketInvoice

Khi đóng phiếu thành công, hệ thống sao chép kết quả tài chính cuối cùng thành:

- `TicketInvoice`.
- Các `TicketInvoiceLine`.

Đây là snapshot bất biến và là nguồn chuẩn cho:

- Báo cáo doanh thu.
- Danh sách hóa đơn.
- In và in lại hóa đơn `KET_THUC`.
- Xây dựng payload hóa đơn điện tử.
- Đối soát dữ liệu lịch sử.

Domain được định nghĩa tại
[TicketInvoice.cs](../../Rpom-backend/src/Rpom.Domain/Sales/TicketInvoice.cs) và
[TicketInvoiceLine.cs](../../Rpom-backend/src/Rpom.Domain/Sales/TicketInvoiceLine.cs).

### 2.4. EInvoice

`EInvoice` không sao chép lại toàn bộ dòng món. Entity này lưu dữ liệu phục vụ cho vòng đời
phát hành:

- Thông tin người mua.
- Trạng thái và lịch phát hành.
- Số lần retry và lỗi gần nhất.
- Ký hiệu và số hóa đơn điện tử.
- MCQT và mã tra cứu.
- ID hóa đơn tại MInvoice.

Danh sách món và các số tiền pháp lý được đọc từ `TicketInvoice` và `TicketInvoiceLine`.

## 3. Luồng đóng phiếu và tạo hóa đơn nội bộ

Khi cashier thực hiện `CloseTicket`, backend kiểm tra:

1. Ticket tồn tại và đang `OPEN`.
2. Người thao tác đang giữ table lock.
3. Quầy có ca thu ngân đang mở.
4. Không còn payment `PENDING`.
5. Khách đã thanh toán đủ.
6. Không tồn tại số tiền thanh toán dư chưa xử lý.
7. Không còn order đang `PROCESSING`.
8. Các order hoặc item chưa hoàn tất được xử lý theo quy tắc đóng phiếu.

Sau khi vượt qua validation, hệ thống:

1. Chuyển Ticket sang `CLOSED`.
2. Ghi `ClosedAt`.
3. Giải phóng bàn nếu không còn Ticket mở khác.
4. Đọc các `TicketItemSum`.
5. Tạo một `TicketInvoice`.
6. Tạo các `TicketInvoiceLine`.
7. Có thể tạo sẵn yêu cầu hóa đơn điện tử.
8. Có thể enqueue job in `KET_THUC`.

Logic chính nằm tại
[CloseTicket.cs](../../Rpom-backend/src/Rpom.Application/Cashier/CloseTicket/CloseTicket.cs).

### 3.1. Quan hệ giữa thanh toán và đóng phiếu

Thanh toán thành công chưa đồng nghĩa với đã tạo `TicketInvoice`.

```text
Payment thành công
→ Ticket đã nhận đủ tiền
→ CloseTicket
→ TicketInvoice mới được tạo
```

Nếu `pos.auto_close_on_full_payment=true`, frontend có thể tự gọi `CloseTicket` sau khi thanh toán
đủ. Nếu cấu hình này là `false`, cashier phải bấm đóng phiếu theo luồng thủ công.

## 4. Dữ liệu tiền trong TicketInvoice

`TicketInvoice` giữ snapshot tổng quát của phiếu:

| Trường | Ý nghĩa |
|---|---|
| `Subtotal` | Tổng tiền hàng trước giảm giá và các khoản cộng |
| `DiscountAmount` | Tổng số tiền được giảm |
| `DiscountPercent` | Phần trăm giảm giá snapshot ở cấp phiếu |
| `ServiceChargeAmount` | Tổng phí phục vụ |
| `ServiceChargePercent` | Phần trăm phí phục vụ |
| `VatAmount` | Tổng VAT |
| `TotalAmount` | Số tiền cuối cùng khách phải trả |
| `RoundingAmount` | Chênh lệch do làm tròn |
| `PaidAmount` | Tổng đã thanh toán |
| `RefundAmount` | Tổng hoàn trả |
| `ChangeAmount` | Tiền thừa trả lại khách |

Mỗi `TicketInvoiceLine` giữ snapshot của một dòng tính tiền:

- Item và đơn vị tính.
- Số lượng.
- `UnitPrice`.
- Phụ phí lựa chọn trên một đơn vị.
- Phần trăm VAT.
- Phần trăm service charge.
- Phần trăm giảm giá.
- Thành tiền dòng.
- Giảm giá dòng.
- Giảm giá phân bổ từ cấp Ticket.
- Phí phục vụ.
- VAT.
- Tổng cuối cùng của dòng.

Sau khi snapshot được tạo, hệ thống không recompute nó theo bảng giá hoặc chính sách hiện tại.
Ví dụ, nếu hôm nay đổi giá món từ 100.000 thành 120.000 thì hóa đơn đã đóng hôm qua vẫn giữ
giá 100.000.

## 5. In tạm tính và in kết thúc

### 5.1. In TAM_TINH

Nguồn dữ liệu:

```text
Ticket hiện tại
+ TicketItemSum hiện tại
+ các tổng tiền live
```

Mục đích:

- Cho khách kiểm tra món và số lượng.
- Kiểm tra giảm giá.
- Kiểm tra số tiền cần thanh toán.

### 5.2. In KET_THUC

Nguồn dữ liệu:

```text
TicketInvoice
+ TicketInvoiceLine
+ các payment thành công
```

Do đọc snapshot nên:

- In lần đầu và in lại cho cùng kết quả tài chính.
- Dữ liệu thống nhất với báo cáo.
- Không bị ảnh hưởng nếu bảng giá hoặc công thức thay đổi sau đó.

Logic dựng dữ liệu in nằm tại
[GetPrintData.cs](../../Rpom-backend/src/Rpom.Application/Printing/GetPrintData/GetPrintData.cs).

### 5.3. Thứ tự bắt buộc khi in hóa đơn kết thúc

Endpoint tạo print job chỉ đưa công việc in vào hàng đợi, không tự đóng Ticket. Thứ tự đúng là:

```text
Thanh toán đủ
→ CloseTicket
→ TicketInvoice được tạo
→ In KET_THUC
```

Không nên enqueue `KET_THUC` trước `CloseTicket`, vì lúc đó chưa có `TicketInvoice` để dựng dữ liệu.
Comment trong frontend nói rằng `KET_THUC` tự đóng phiếu phía server là comment cũ và không phản ánh
đúng backend hiện tại.

## 6. Hai cách tạo hóa đơn điện tử

### 6.1. Tự tạo yêu cầu khi đóng Ticket

Khi:

```text
einvoice.enabled = true
```

`CloseTicket` tạo sẵn một `EInvoice` ở trạng thái `PENDING`.

Thông tin mặc định:

- Tên khách lấy từ buyer trên Ticket.
- Nếu không có tên thì dùng `Khách lẻ`.
- Có mã số thuế thì buyer là `COMPANY`.
- Không có mã số thuế thì buyer là `INDIVIDUAL`.
- `ScheduledPublishAt` được tính theo thời gian trì hoãn cấu hình.

### 6.2. Tạo thủ công sau khi Ticket đã đóng

Ngay cả khi:

```text
einvoice.enabled = false
```

cashier vẫn có thể mở một Ticket đã đóng và yêu cầu xuất hóa đơn điện tử thủ công.

Điều kiện:

- Ticket phải là `CLOSED`.
- Phải tồn tại `TicketInvoice`.
- Người dùng phải có permission tương ứng.

Khi mới mở chi tiết, backend có thể dựng một draft chỉ đọc mà chưa ghi database. Khi người dùng
lưu thông tin buyer hoặc bấm phát hành, hệ thống mới tạo `EInvoice` nếu chưa tồn tại.

Logic này nằm tại
[ManualEInvoiceRequest.cs](../../Rpom-backend/src/Rpom.Application/EInvoicing/ManualEInvoiceRequest.cs).

## 7. Hai feature flag hoạt động độc lập

| Cấu hình | Ý nghĩa |
|---|---|
| `einvoice.enabled` | Có tự tạo EInvoice `PENDING` khi đóng Ticket hay không |
| `einvoice.auto_publish_enabled` | Worker có tự lấy EInvoice đến hạn để gửi MInvoice hay không |

Các tổ hợp:

| `enabled` | `auto_publish` | Kết quả |
|---:|---:|---|
| `false` | `false` | Không tạo sẵn; chỉ xuất thủ công |
| `true` | `false` | Tạo `PENDING`; chờ cashier bấm phát hành |
| `true` | `true` | Tạo `PENDING`; worker tự phát hành khi đến hạn |
| `false` | `true` | Không tự tạo request; request thủ công không tự có lịch phát hành |

Với môi trường demo, cấu hình dễ kiểm soát là:

```text
einvoice.enabled = true
einvoice.auto_publish_enabled = false
```

Khi đóng phiếu, request đã sẵn sàng nhưng chỉ gọi MInvoice khi người demo bấm `Phát hành`.

## 8. Vòng đời EInvoice

```text
PENDING
   │
   ├── Bấm phát hành hoặc worker xử lý
   ▼
PUBLISHING
   │
   ├── Thành công ───────────────→ PUBLISHED
   │
   └── Thất bại ────────────────→ FAILED
                                      │
                                      └── Retry → PUBLISHING

PENDING hoặc FAILED
   └── Hủy cục bộ → CANCELLED

PUBLISHED
   └── Hủy qua MInvoice → CANCELLED nếu nhà cung cấp chấp nhận
```

| Trạng thái | Ý nghĩa |
|---|---|
| `PENDING` | Đang chờ phát hành |
| `PUBLISHING` | Backend đang hoặc vừa gửi sang MInvoice |
| `PUBLISHED` | Đã được xác nhận phát hành |
| `FAILED` | Phát hành thất bại và có thể retry |
| `CANCELLED` | Đã hủy |

## 9. Thông tin người mua

Hệ thống phân loại buyer như sau:

```text
Có mã số thuế    → COMPANY
Không mã số thuế → INDIVIDUAL
```

Các trường có thể lưu:

- Tên cá nhân hoặc tên công ty.
- Mã số thuế.
- Địa chỉ.
- Email.
- Số điện thoại.
- CCCD.
- Loại người mua.

Chỉ được sửa buyer khi EInvoice đang `PENDING` hoặc `FAILED`. Sau khi đã `PUBLISHED`, thông tin
không còn được sửa trực tiếp.

RPOM tra cứu mã số thuế qua QuickMasterAPI để lấy thông tin doanh nghiệp. QuickMasterAPI là dịch vụ
tra cứu buyer; MInvoice là dịch vụ phát hành hóa đơn.

## 10. Công thức payload gửi MInvoice

Payload được dựng hoàn toàn từ snapshot:

```text
TicketInvoice
+ TicketInvoiceLine
```

Hệ thống không lấy bảng giá hiện tại và không recompute Ticket.

Ở từng dòng:

```text
AmountWithoutVat = LineTotalAmount - LineVatAmount
TotalAmount      = AmountWithoutVat + LineVatAmount
```

Ở toàn hóa đơn:

```text
AmountWithoutVat = InvoiceTotalAmount - InvoiceVatAmount
TotalAmount      = AmountWithoutVat + InvoiceVatAmount
```

Hệ thống cố ý tính ngược số tiền trước VAT từ tổng tiền snapshot. VAT, giảm giá và service charge
có thể được làm tròn ở từng bước; nếu tính xuôi lại từ subtotal thì có thể lệch khoảng một đồng.

MInvoice yêu cầu đẳng thức:

```text
AmountWithoutVat + VatAmount = TotalAmount
```

Do đó snapshot cuối cùng là nguồn chuẩn. Service charge đã nằm trong tổng trước VAT thông qua cách
suy ngược này.

Logic nằm tại
[EInvoicePayloadBuilder.cs](../../Rpom-backend/src/Rpom.Application/EInvoicing/EInvoicePayloadBuilder.cs).

## 11. Phát hành và chống gửi trùng

Khi phát hành, hệ thống:

1. Load `EInvoice`.
2. Nếu đã `PUBLISHED` hoặc `CANCELLED` thì không gửi lại.
3. Nếu đang `PUBLISHING` và chưa quá hai phút thì không cho tiến trình khác gửi trùng.
4. Load `TicketInvoice` và các dòng snapshot.
5. Đổi trạng thái thành `PUBLISHING` và lưu.
6. Dựng payload.
7. Gọi `SaveSign` của MInvoice.
8. Lưu trạng thái cùng các mã MInvoice trả về.
9. Thành công thì đặt `PublishedAt` và xóa lỗi cũ.
10. Thất bại thì tăng `RetryCount` và lưu `LastError`.

Các lớp bảo vệ gửi trùng:

- `Version` optimistic concurrency.
- Trạng thái `PUBLISHING`.
- Khoảng bảo vệ hai phút.
- `KeyApi = TicketId` làm idempotency key.
- Khi MInvoice trả mã trùng `88`, backend tra cứu lại bằng `KeyApi` để reconcile thay vì tạo hóa đơn thứ hai.

Logic phát hành nằm tại
[EInvoicePublishService.cs](../../Rpom-backend/src/Rpom.Application/EInvoicing/PublishEInvoice/EInvoicePublishService.cs).

## 12. Dữ liệu MInvoice trả về

Khi thành công, hệ thống có thể lưu:

| Trường | Ý nghĩa |
|---|---|
| `InvoiceSeries` | Ký hiệu hóa đơn điện tử |
| `InvoiceNumber` | Số hóa đơn do MInvoice cấp |
| `Mcqt` | Mã của cơ quan thuế |
| `LookupCode` | Mã để khách tra cứu hóa đơn |
| `InvoiceGuid` | Định danh hóa đơn tại MInvoice |
| `PublishedAt` | Thời điểm RPOM ghi nhận phát hành thành công |

Không được nhầm các mã sau:

| Trường | Ý nghĩa |
|---|---|
| `Ticket.Code` | Mã phiếu nội bộ nhà hàng |
| `TicketInvoice.TicketCode` | Snapshot mã phiếu nội bộ |
| `InvoiceSeries` | Ký hiệu hóa đơn điện tử |
| `InvoiceNumber` | Số hóa đơn điện tử |
| `Mcqt` | Mã cơ quan thuế |
| `LookupCode` | Mã khách dùng tra cứu |

Gateway MInvoice nằm tại
[MInvoiceGateway.cs](../../Rpom-backend/src/Rpom.Infrastructure/EInvoicing/MInvoiceGateway.cs).

### 12.1. Điều kiện đánh dấu PUBLISHED

Trong mô hình hóa đơn khởi tạo từ máy tính tiền, RPOM đánh dấu `PUBLISHED` khi:

- MInvoice trả trạng thái phát hành hoàn tất; hoặc
- Response đã có MCQT.

MCQT có thể đã tồn tại trong khi trạng thái nội bộ của MInvoice vẫn chưa chuyển sang giá trị cuối
của một loại hóa đơn thông thường. Vì vậy, với dòng hóa đơn máy tính tiền, sự hiện diện của MCQT là
tín hiệu hoàn thành quan trọng.

## 13. Worker tự động phát hành

Worker định kỳ lấy:

- `PENDING` đã đến `ScheduledPublishAt`.
- `FAILED` chưa vượt quá số lần retry.
- `PUBLISHING` bị treo quá hai phút.

Mỗi batch xử lý tối đa 50 bản ghi. Một hóa đơn lỗi không chặn những hóa đơn còn lại.

Worker chỉ thực hiện phát hành khi:

```text
einvoice.auto_publish_enabled = true
```

Quartz hiện được lập lịch cố định khoảng 15 giây. Mặc dù có config
`einvoice.poll_interval_seconds`, lịch Quartz hiện tại chưa thực sự đọc động giá trị này.

Logic worker nằm tại
[ProcessPendingEInvoices.cs](../../Rpom-backend/src/Rpom.Application/EInvoicing/ProcessPendingEInvoices/ProcessPendingEInvoices.cs).

## 14. Hủy hóa đơn và lấy PDF

### 14.1. Hủy trước khi phát hành

Nếu EInvoice đang `PENDING` hoặc `FAILED`, hệ thống đổi trạng thái cục bộ thành `CANCELLED`.
Chưa có hóa đơn chính thức trên MInvoice nên không cần gọi API hủy của nhà cung cấp.

### 14.2. Hủy sau khi phát hành

Nếu EInvoice đã `PUBLISHED`:

- Phải có `InvoiceGuid`.
- Backend gọi API hủy hóa đơn của MInvoice.
- MInvoice có thể chấp nhận hoặc từ chối tùy trạng thái pháp lý của hóa đơn.

Không nên dùng thao tác hủy hóa đơn đã phát hành làm bước demo chính nếu chưa smoke-test chính xác
trên tenant production.

### 14.3. Lấy PDF

Chỉ lấy được PDF khi:

- EInvoice đang `PUBLISHED`.
- Có `InvoiceGuid`.

PDF được tải từ MInvoice, không được frontend tự dựng.

`KET_THUC` và PDF hóa đơn điện tử là hai tài liệu khác nhau. Bản in `KET_THUC` hiện không tự bổ sung
MCQT hoặc mã tra cứu sau khi hóa đơn điện tử được phát hành.

## 15. Permission liên quan

| Permission | Mục đích |
|---|---|
| `einvoice:view` | Xem danh sách và chi tiết hóa đơn điện tử |
| `einvoice:update_buyer` | Sửa thông tin người mua khi còn được phép |
| `einvoice:publish` | Phát hành hoặc retry |
| `einvoice:cancel` | Hủy yêu cầu hoặc hóa đơn |

Cashier cần các permission này nếu trực tiếp thực hiện quy trình xuất hóa đơn cho khách.

## 16. Luồng thao tác end-to-end

```text
Cashier mở Ticket
→ Gọi món
→ Gửi món xuống bếp
→ Món hoàn thành
→ Áp dụng giảm giá
→ Ticket recompute
→ In TAM_TINH
→ Khách thanh toán Cash/QR
→ Payment thành công
→ Cashier bấm CloseTicket
→ Tạo TicketInvoice bất biến
→ In KET_THUC
→ Mở chi tiết hóa đơn điện tử
→ Nhập hoặc tra cứu thông tin người mua
→ Lưu thông tin
→ Bấm Phát hành
→ Backend gửi MInvoice
→ Trạng thái PUBLISHED
→ Hiển thị số hóa đơn, MCQT và mã tra cứu
→ Xem hoặc tải PDF
```

## 17. Cấu hình cần có trên môi trường phát hành thật

Các cấu hình quan trọng gồm:

- `einvoice.enabled`.
- `einvoice.auto_publish_enabled`.
- `einvoice.minvoice_base_url`.
- `einvoice.username`.
- `einvoice.password`.
- `einvoice.ma_dvcs`.
- `einvoice.invoice_series`.
- `einvoice.payment_method_name`.
- `einvoice.publish_delay_minutes`.
- `einvoice.max_retry`.
- `einvoice.taxlookup_quickmaster_url`.
- `einvoice.taxlookup_api_key` nếu proxy yêu cầu.

Muốn phát hành và tải PDF thật thì backend phải kết nối được tới MInvoice và sử dụng đúng tenant,
tài khoản, mã đơn vị cơ sở và ký hiệu hóa đơn.

## 18. Checklist demo

Trước khi demo:

- Có một Ticket có thể hoàn tất toàn bộ sale flow.
- Cashier đang có ca mở và giữ quyền thao tác trên quầy/khu tương ứng.
- Cashier có đủ bốn permission `einvoice:*` cần thiết.
- `print.auto_print_on_close=true` nếu muốn tự in sau khi đóng phiếu.
- `einvoice.enabled=true` để tạo sẵn request khi đóng phiếu.
- `einvoice.auto_publish_enabled=false` để chủ động thời điểm bấm phát hành.
- Config MInvoice đã được nạp và kiểm tra.
- Máy in/PrintService hoạt động nếu demo bản in thật.
- Tenant MInvoice đã được thử `SaveSign` và tải PDF trước ngày bảo vệ.
- Không lấy thao tác hủy hóa đơn đã phát hành làm đường demo chính.

Trong lúc demo:

1. Cho thấy `TAM_TINH` được in khi Ticket còn mở.
2. Thanh toán đủ và đóng Ticket.
3. Giải thích thời điểm này `TicketInvoice` mới được đóng băng.
4. In `KET_THUC` từ snapshot.
5. Mở modal hóa đơn điện tử.
6. Tra cứu hoặc nhập thông tin buyer.
7. Bấm phát hành.
8. Chỉ rõ số hóa đơn, MCQT, mã tra cứu và PDF sau khi thành công.
9. Nhấn mạnh báo cáo, bản in kết thúc và e-invoice cùng đọc một snapshot tài chính.

## 19. Các lưu ý quan trọng

- Thanh toán chưa đồng nghĩa với đã tạo `TicketInvoice`; bước quyết định là `CloseTicket`.
- Không in `KET_THUC` trước khi đóng phiếu.
- Báo cáo lấy từ `TicketInvoice`, không lấy từ `EInvoice`.
- Hóa đơn điện tử lấy tiền từ `TicketInvoice`, nên thống nhất với báo cáo và bản in kết thúc.
- `einvoice.enabled=false` vẫn cho phép xuất thủ công sau khi Ticket đã đóng.
- `einvoice.auto_publish_enabled=false` giúp chủ động bấm phát hành khi demo.
- `PUBLISHED` là trạng thái terminal đối với worker hiện tại; hệ thống không tiếp tục poll hóa đơn đã phát hành.
- Không có webhook từ MInvoice; trạng thái được xử lý theo cơ chế gọi API và reconcile.
- Bản in `KET_THUC` không phải PDF hóa đơn điện tử.
- Hủy hóa đơn đã phát hành phụ thuộc vào việc MInvoice có chấp nhận trạng thái đó hay không.
- Config `einvoice.poll_interval_seconds` hiện chưa điều khiển lịch Quartz động.

## 20. Tóm tắt một màn hình

```text
TAM_TINH
= bản xem trước từ dữ liệu live

KET_THUC
= bản in cuối từ snapshot nội bộ

TicketInvoice
= nguồn dữ liệu tài chính bất biến

EInvoice
= hồ sơ phát hành pháp lý qua MInvoice

PDF EInvoice
= chứng từ cuối do MInvoice cung cấp
```

```text
Ticket live
→ thanh toán đủ
→ CloseTicket
→ TicketInvoice được đóng băng
→ KET_THUC và báo cáo dùng snapshot
→ EInvoice dùng cùng snapshot để phát hành qua MInvoice
```
