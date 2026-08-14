# Thiết kế bootstrap tài khoản mặc định và phân quyền theo role

## 1. Mục tiêu

Tạo một bộ tài khoản đăng nhập cố định cho môi trường bảo vệ đồ án, đồng thời dùng duy nhất một nguồn khai báo permission/page mặc định cho cả seeder và chức năng “Áp dụng quyền mặc định theo role” trên NextERP.

Thiết kế phải bảo đảm:

- Có một Owner, một Admin và đúng hai tài khoản cho mỗi role nghiệp vụ.
- Tất cả tài khoản người dùng mặc định đăng nhập bằng mật khẩu `123`.
- Tài khoản đã tồn tại không bị seeder sửa password, role, permission hoặc page access khi API khởi động lại.
- Owner và Admin có toàn quyền.
- Manager chỉ được dùng Báo cáo, Kho và Lịch làm việc trên NextERP.
- Cashier, Order Staff và Kitchen Staff chỉ nhận quyền đúng với phân hệ của mình.
- Print Service chỉ có quyền kỹ thuật cần cho dịch vụ in Windows.
- Runbook sử dụng đúng các username được bootstrap.

Đây là cấu hình cho môi trường demo/bảo vệ, không phải bộ credential an toàn để triển khai cho nhà hàng thật.

## 2. Roster cố định

| Username | Mật khẩu | Họ tên | Role |
|---|---|---|---|
| `owner` | `123` | Chủ nhà hàng | `OWNER` |
| `admin` | `123` | Quản trị hệ thống | `ADMIN_VENDOR` |
| `manager01` | `123` | Nguyễn Minh Quân | `MANAGER` |
| `manager02` | `123` | Trần Thu Hà | `MANAGER` |
| `cashier01` | `123` | Lê Thảo Nguyên | `CASHIER` |
| `cashier02` | `123` | Phạm Ngọc Mai | `CASHIER` |
| `order01` | `123` | Nguyễn Hoàng Nam | `ORDER_STAFF` |
| `order02` | `123` | Trần Khánh Linh | `ORDER_STAFF` |
| `kitchen01` | `123` | Võ Đức Anh | `KITCHEN_STAFF` |
| `kitchen02` | `123` | Đặng Minh Khoa | `KITCHEN_STAFF` |

`print-service` tiếp tục là tài khoản kỹ thuật riêng, mang role `ADMIN_VENDOR` và lấy password từ `Bootstrap__PrintServicePassword`. Password này phải trùng với cấu hình của Windows Print Service.

## 3. Quy tắc create-once

Seeder xử lý độc lập theo username:

```text
Username chưa tồn tại
→ tạo StaffAccount
→ gắn role
→ hash password
→ gắn permission template
→ gắn page template

Username đã tồn tại
→ bỏ qua hoàn toàn username đó
→ không đổi password
→ không đổi role hoặc thông tin cá nhân
→ không thêm/thu hồi permission
→ không thêm/thu hồi page access
```

Nếu cần trở lại trạng thái mặc định, người vận hành xóa database volume rồi dựng database mới. API restart không phải là một thao tác reset quyền.

`BackfillRushPermissionAsync` bị loại khỏi startup. Quyền `order_item:rush` vẫn tồn tại trong catalog và được gắn trực tiếp vào các role template cần dùng.

## 4. Một nguồn permission và page access duy nhất

### 4.1. Permission

`RolePermissionDefaults` là nguồn duy nhất khai báo permission mặc định theo role.

- Bootstrap seeder đọc từ `RolePermissionDefaults`.
- API “Áp dụng quyền mặc định theo role” đọc từ cùng `RolePermissionDefaults`.
- `DemoStaffSeeder`, nếu còn được chạy ở môi trường development, không được giữ một `BuildRolePermissionMap` riêng.
- `OWNER` và `ADMIN_VENDOR` được đánh dấu là full-access role. Template của hai role này được resolve thành toàn bộ permission code đang có trong catalog, tránh thiếu quyền mới về sau.
- Role không được khai báo trả về template rỗng.

### 4.2. Page access

`RolePageDefaults` là nguồn duy nhất khai báo page mặc định theo role.

- Bootstrap seeder và API áp dụng page mặc định dùng chung nguồn này.
- `OWNER` và `ADMIN_VENDOR` được resolve thành toàn bộ page code đang có trong catalog.
- Role không được khai báo trả về template rỗng.

Full-access chỉ được tính lúc tạo account hoặc khi người quản trị chủ động bấm áp dụng default. Nó không tạo cơ chế đồng bộ lại account khi API restart.

## 5. Ma trận permission

### 5.1. Owner và Admin

`owner` và `admin` nhận toàn bộ permission đang có trong catalog.

- `owner` mang role `OWNER`.
- `admin` mang role `ADMIN_VENDOR`.
- Hai tài khoản có cùng khả năng truy cập ứng dụng.

### 5.2. Manager

Manager chỉ có các permission sau:

```text
staff:login

inventory:view
inventory:manage

report:revenue
report:shift
report:item_consumption
report:export_excel

schedule:template_manage
schedule:manage
schedule:view
schedule:view_own
swap:request
swap:approve
```

Manager không có `master_data:view` hoặc `master_data:manage`. Manager cũng không có quyền POS, Cashier, KDS, AI, cấu hình nhà hàng, tài khoản/phân quyền hoặc hóa đơn điện tử.

### 5.3. Cashier

Cashier nhận các permission sau:

```text
staff:login

floor_plan:view_cashier
ticket:view_cashier
menu:view_cashier

ticket:open
ticket:view_detail
ticket:transfer
ticket:merge
ticket:split
ticket:cancel
ticket:list
ticket:audit_log

order:add_items
order:send_kitchen
order_item:rush
order_item:cancel_pending
order_item:refund_line
order_item:mark_done

ticket:apply_discount
ticket:close

cash_drawer:open
cash_drawer:close
cash_drawer:view_summary

payment:cash
payment:qr
payment:cancel_pending
payment:delete_record

cash_document:create_receive
cash_document:create_payment
cash_document:void
cash_document:view

reservation:view
reservation:create
reservation:seat
reservation:cancel

print:trigger
print:config_manage

e_invoice:issue
einvoice:view
einvoice:update_buyer
einvoice:publish
einvoice:cancel

notification:view
schedule:view_own
swap:request
```

Cashier không có quyền master data, báo cáo, AI, quản trị tài khoản hoặc KDS.

### 5.4. Order Staff

Order Staff nhận các permission sau:

```text
staff:login

floor_plan:view_cashier
ticket:view_cashier
menu:view_cashier

ticket:open
ticket:view_detail
ticket:transfer
ticket:merge
ticket:split
ticket:cancel
ticket:list
ticket:audit_log

order:add_items
order:send_kitchen
order_item:rush
order_item:cancel_pending
order_item:refund_line
order_item:mark_done

reservation:view
reservation:create
reservation:seat
reservation:cancel

notification:view
schedule:view_own
swap:request
```

Các permission có namespace `cashier` ở nhóm đầu là quyền đọc API floor plan/ticket/menu dùng chung giữa hai ứng dụng, không cấp chức năng thanh toán cho Order Staff.

Order Staff không có quyền giảm giá, thanh toán, đóng phiếu, hóa đơn điện tử, kho, báo cáo, cấu hình hoặc KDS.

### 5.5. Kitchen Staff

Kitchen Staff nhận các permission sau:

```text
staff:login

kds:view
order_item:start_cooking
order_item:mark_ready
order_item:process_return
item:toggle_availability

print:config_manage

ai_lock_suggestion:view
ai_lock_suggestion:review

notification:view
schedule:view_own
swap:request
```

Kitchen Staff không có `order_item:mark_done`; mốc “Đã lên món” thuộc Order Staff/Cashier. Kitchen Staff không có quyền bán hàng, thanh toán, báo cáo hoặc quản trị.

### 5.6. Print Service

`print-service` có đúng một permission:

```text
print:service_access
```

Permission này bảo vệ đủ bốn API dịch vụ in Windows:

| API | Chức năng |
|---|---|
| `POST /api/print/printers/register` | Đăng ký/đồng bộ máy in Windows theo scope |
| `GET /api/print/jobs` | Poll lệnh in đang chờ |
| `GET /api/print/data` | Lấy payload cho mẫu in |
| `POST /api/print/jobs/{id}/status` | Báo kết quả `PRINTED` hoặc `FAILED` |

Print Service không có `print:trigger`, `print:config_manage`, permission nghiệp vụ hoặc page access.

## 6. Ma trận page access

### 6.1. Full access

Owner và Admin nhận toàn bộ page code đang có trong catalog.

### 6.2. Manager

Manager có đúng bốn page:

```text
nexterp.stock
nexterp.stock_movement
nexterp.reports
nexterp.schedule
```

`nexterp.schedule` phải được thêm vào page catalog vì `WinSchedule` đã tồn tại trên NextERP nhưng backend seeder hiện chưa tạo page này.

### 6.3. Cashier

```text
cashier.floor_plan
cashier.tickets
cashier.menu
cashier.payment
cashier.cash_drawer
```

### 6.4. Order Staff

```text
order.floor_plan
order.tickets
order.menu
```

### 6.5. Kitchen Staff

```text
kitchen.kds
kitchen.stations
kitchen.ingredients
```

### 6.6. Print Service

Không có page access.

## 7. Tách quyền Inventory khỏi Master Data

Backend bổ sung hai permission trong một nhóm Inventory riêng:

```text
inventory:view
inventory:manage
```

Các endpoint phục vụ đúng hai màn kho được bảo vệ như sau:

| Endpoint | Permission mới |
|---|---|
| Xem dashboard tồn kho | `inventory:view` |
| Xem lịch sử stock movement | `inventory:view` |
| Lookup item có quản lý kho | `inventory:view` |
| Đọc quy đổi đơn vị để nhập kho | `inventory:view` |
| Tạo nhập kho/điều chỉnh tăng/giảm | `inventory:manage` |

Manager không được cấp `master_data:view/manage` để mở màn Kho. Vì vậy token Manager không thể dùng quyền Kho để gọi API món, bàn, bảng giá hoặc master data khác.

Owner và Admin có toàn bộ permission nên các màn master data hiện tại không bị ảnh hưởng.

## 8. Quyền phụ trợ cho Schedule

Manager phải dùng được đầy đủ `WinSchedule` mà không nhận `staff_account:manage`.

Hiện UI Schedule dùng endpoint quản trị tài khoản để lấy role và ứng viên nhân viên. Thiết kế thay thế bằng lookup chỉ đọc dành riêng cho Schedule:

- Lookup role có thể phân ca, yêu cầu `schedule:manage`.
- Lookup nhân viên active theo role để phân ca, yêu cầu `schedule:manage`.
- NextERP `WinSchedule` chuyển sang hai lookup này.
- Các endpoint CRUD tài khoản hiện tại tiếp tục yêu cầu `staff_account:manage` và Manager không được gọi.

Lookup ca hiện chỉ yêu cầu đăng nhập và có thể tiếp tục được dùng. Mọi thao tác tạo template, tạo/sửa/publish/scrap lịch và duyệt đổi ca tiếp tục dùng các permission `schedule:*`/`swap:*` hiện có.

## 9. Cấu trúc seeder

Seeder được tách theo trách nhiệm:

1. Access catalog seeder:
   - Permission group.
   - Permission catalog.
   - Module.
   - Page catalog.
   - System role.
2. Bootstrap staff seeder:
   - Tạo 10 tài khoản người dùng trong roster.
   - Áp dụng permission/page từ nguồn default duy nhất.
   - Create-once theo username.
3. Print Service seeder:
   - Tạo `print-service` khi có password cấu hình.
   - Cấp đúng `print:service_access` và không có page.
   - Create-once theo username.

Access catalog vẫn được phép thêm permission/page catalog còn thiếu khi API restart. Việc bổ sung catalog không kéo theo thay đổi permission/page của account đã tồn tại.

## 10. Cập nhật runbook

Hai tài liệu runbook cô lập ATC và năm luồng nghiệp vụ phải được cập nhật đồng bộ:

- Thay toàn bộ `owner01 / 123` bằng `owner / 123`.
- Thay toàn bộ `cashier03 / 123` bằng `cashier01 / 123`.
- `cashier02` tiếp tục phục vụ luồng Sale chính.
- `cashier01` dùng cho preparation/lịch sử, Set Menu, ghép phiếu và trả món.
- `order01`, `order02`, `kitchen01`, `kitchen02` giữ nguyên.
- Checklist prerequisite chỉ liệt kê account thuộc roster mới.
- `kitchen01` tiếp tục chỉ dùng KDS tại `BN — Bếp Nóng` cho ATC.
- `kitchen02` tiếp tục chỉ dùng KDS tại `BN2 — Bếp Nóng 2` cho các luồng vận hành.

## 11. Kiểm thử bắt buộc

### Seeder

- Fresh database có đúng 10 tài khoản người dùng trong roster, cộng `print-service` khi có password cấu hình.
- Tất cả 10 tài khoản người dùng xác thực được bằng `123`.
- Mỗi username có đúng role và họ tên đã duyệt.
- Owner và Admin có toàn bộ permission/page.
- Mỗi role nghiệp vụ có đúng hai account.
- Permission/page của từng role bằng chính xác template, không thừa và không thiếu.
- Print Service có đúng một permission và không có page.
- Chạy seeder hai lần không tạo account/grant trùng.
- Sau khi chủ động xóa một grant khỏi account đã tồn tại rồi chạy lại seeder, grant không được tự thêm lại.
- Sau khi chủ động đổi password hoặc role của account đã tồn tại rồi chạy lại seeder, seeder không đổi ngược lại.

### Authorization

- Manager gọi được API xem/tạo stock movement, báo cáo và Schedule.
- Manager bị từ chối khi gọi API master data, POS, cấu hình, AI và quản trị account.
- Cashier, Order Staff và Kitchen Staff gọi được các endpoint chính của phân hệ mình và bị từ chối ở endpoint ngoài phân hệ.
- Print Service gọi được bốn API kỹ thuật in và bị từ chối ở API nghiệp vụ.

### Runbook

- Không còn `owner01` hoặc `cashier03` trong runbook đang sử dụng.
- Mọi username trong runbook đều nằm trong roster bootstrap.
- Phân tách `kitchen01/BN` và `kitchen02/BN2` không thay đổi.

## 12. Ngoài phạm vi

- Không seed menu, bàn, khu vực, quầy, ca, bảng giá, giảm giá, kho hoặc lịch sử giao dịch nhà hàng.
- Không chạy script dữ liệu ATC tự động khi API khởi động.
- Không đồng bộ quyền account cũ khi permission catalog thay đổi.
- Không đổi thuật toán ATC hoặc nội dung nghiệp vụ của sáu luồng demo.
- Không xóa database volume trong quá trình triển khai thay đổi này.
- Việc xóa chuỗi migration cũ và tạo baseline migration mới là một công việc riêng, phải hoàn tất trước khi người dùng nhập bộ dữ liệu demo thủ công.
