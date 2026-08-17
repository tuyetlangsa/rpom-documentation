# 100 câu hỏi bảo vệ đồ án RPOM và câu trả lời mẫu

> Dùng để luyện trả lời trực tiếp trước hội đồng. Nội dung được đối chiếu với source code và
> tài liệu hiện hành ngày 2026-08-17. Nếu tài liệu cũ khác code, code là nguồn sự thật.

## Cách sử dụng

- Đọc phần **Trả lời mẫu** thành tiếng; mục tiêu là trả lời gọn trong 30–60 giây.
- Chỉ mở phần **Nếu hội đồng hỏi sâu** khi bị truy vấn tiếp.
- Phần **Tránh** nhắc những cách nói dễ bị bắt lỗi.
- Không học thuộc từng chữ. Hãy nhớ chuỗi: quyết định business → cơ chế hệ thống → giới hạn hiện tại.

---

## Nhóm 1 — Bài toán, giá trị nghiệp vụ và phạm vi (Câu 001–008)

### Câu 001 — RPOM giải quyết bài toán gì, khác một phần mềm POS thông thường ở đâu?

**Câu hỏi:** RPOM thực sự giải quyết vấn đề gì cho nhà hàng?

**Trả lời mẫu:** RPOM không chỉ ghi nhận bán hàng. Hệ thống nối một giao dịch xuyên suốt từ cấu hình
menu và giá, mở ca, mở bàn, gọi món, KDS chế biến, trừ kho, thanh toán, hóa đơn, báo cáo đến hỗ trợ AI.
Giá trị chính là dùng cùng một nguồn dữ liệu cho front-of-house, bếp và back-office, giảm nhập lại,
giảm sai lệch giữa doanh thu, tồn kho và vận hành.

**Nếu hội đồng hỏi sâu:** Điểm kết nối quan trọng là snapshot giá khi order, trừ BOM lúc bắt đầu nấu,
`TicketInvoice` khi đóng phiếu và báo cáo đọc snapshot này. Vì vậy mỗi phân hệ không tự duy trì một
con số doanh thu riêng.

**Tránh:** Đừng trả lời RPOM chỉ là “ứng dụng quản lý nhà hàng có AI”; câu đó không nêu được chuỗi
nghiệp vụ và giá trị tích hợp.

### Câu 002 — Tại sao phải có cả POS, KDS và ERP thay vì gom vào một màn hình?

**Câu hỏi:** Tách ba giao diện có làm hệ thống phức tạp không?

**Trả lời mẫu:** Ba nhóm người dùng có mục tiêu và nhịp thao tác khác nhau. POS tối ưu tốc độ phục vụ
và thanh toán; KDS tối ưu hàng đợi chế biến, nút lớn và trạng thái món; ERP tối ưu cấu hình, kho và
báo cáo. Tách giao diện giảm nhiễu và giảm nguy cơ người dùng thấy chức năng không thuộc trách nhiệm,
nhưng backend và quyền truy cập vẫn dùng chung.

**Nếu hội đồng hỏi sâu:** POS React/Vite phục vụ Cashier, Order Staff và Kitchen; ERP Next.js phục vụ
quản trị/back-office. API được nhóm theo persona nhưng cùng đi qua Application và Domain.

**Tránh:** Đừng nói tách ứng dụng chỉ vì nhóm phát triển chia việc; lý do chính phải là persona và
đặc tính vận hành.

### Câu 003 — Đối tượng người dùng chính của hệ thống là ai?

**Câu hỏi:** Hệ thống phân biệt Owner, Admin, Manager, Cashier, Order Staff và Kitchen Staff thế nào?

**Trả lời mẫu:** Role mô tả vai trò tổ chức, còn quyền thực tế được cấp bằng permission và page access.
Owner/Admin quản trị hệ thống; Manager tập trung báo cáo, kho và lịch; Cashier xử lý ca, thanh toán và
hóa đơn; Order Staff phục vụ bàn và order; Kitchen Staff xử lý KDS. Một tài khoản chỉ nhìn thấy trang
được cấp và chỉ gọi được action có permission.

**Nếu hội đồng hỏi sâu:** Page access điều khiển khả năng nhìn và vào trang; permission bảo vệ hành
động ở backend. Hai lớp này tách nhau nên ẩn nút trên UI không bao giờ được xem là biện pháp bảo mật.

**Tránh:** Đừng khẳng định role tự động kế thừa mọi quyền; RPOM dùng permission phẳng gắn trực tiếp.

### Câu 004 — Nếu nhà hàng có nhiều khu, nhiều quầy và nhiều bếp thì RPOM quản lý thế nào?

**Câu hỏi:** Mô hình không gian của RPOM có đáp ứng nhiều khu phục vụ không?

**Trả lời mẫu:** Nhà hàng được mô hình bằng Counter, Area, Table và KitchenStation. Quầy quản lý phạm
vi khu/bàn phục vụ; bảng giá và menu có thể phụ thuộc Area; món hoặc component được route tới đúng
KitchenStation. Vì vậy cùng một nhà hàng có thể có hai quầy quản lý các khu riêng và nhiều bếp theo
chức năng mà không cần tách database.

**Nếu hội đồng hỏi sâu:** Counter context xuất hiện trong mở ca, floor plan, reservation và báo cáo.
Area context ảnh hưởng pricing, service charge, item availability và transfer table.

**Tránh:** Đừng nói mỗi khu là một tenant độc lập; phạm vi hiện tại là một nhà hàng dùng chung hệ thống.

### Câu 005 — Nếu quy trình thực tế khác luồng chuẩn thì hệ thống có linh hoạt không?

**Câu hỏi:** RPOM có ép nhà hàng phải chạy đúng một quy trình cứng không?

**Trả lời mẫu:** Hệ thống có state machine và business gate để bảo vệ dữ liệu, nhưng cho phép các
nhánh vận hành như partial send, gọi thêm món, chuyển bàn, ghép/tách phiếu, nhiều lần thanh toán,
trả món và reservation. Những thao tác thay đổi tài chính đều quay về cùng cơ chế recompute và audit,
nên linh hoạt nhưng không bỏ qua tính toàn vẹn.

**Nếu hội đồng hỏi sâu:** Các thao tác chỉ hợp lệ khi Ticket còn OPEN, người dùng giữ table lock và
đúng permission. Trạng thái món quyết định thao tác hủy hay trả món.

**Tránh:** Đừng nói hệ thống cho phép sửa trực tiếp mọi trạng thái; trạng thái chỉ chuyển qua use case.

### Câu 006 — Vì sao hệ thống cần lưu AuditLog?

**Câu hỏi:** Nếu đã có dữ liệu hiện tại rồi, AuditLog còn cần thiết không?

**Trả lời mẫu:** Dữ liệu hiện tại chỉ cho biết kết quả, AuditLog cho biết ai làm gì, lúc nào và vì sao.
Trong nhà hàng, các thao tác như giảm giá, điều chỉnh kho, hủy món, trả món, đóng ca hoặc phát hành hóa
đơn có ảnh hưởng tiền và trách nhiệm. AuditLog hỗ trợ truy vết sai lệch và giải trình khi vận hành.

**Nếu hội đồng hỏi sâu:** RPOM dùng một bảng audit đa hình với action nghiệp vụ và summary. Các read-only
query không ghi audit; các mutation quan trọng ghi audit trong cùng transaction nghiệp vụ.

**Tránh:** Đừng đồng nhất AuditLog với application log; application log phục vụ kỹ thuật, AuditLog phục
vụ truy vết nghiệp vụ.

### Câu 007 — Phạm vi nào được chủ động không làm trong phiên bản hiện tại?

**Câu hỏi:** Vì sao đồ án không triển khai mọi tính năng của một ERP nhà hàng hoàn chỉnh?

**Trả lời mẫu:** Nhóm ưu tiên vertical slice có thể chạy end-to-end: sale, KDS, kho, pricing, thanh
toán, hóa đơn, reservation, báo cáo và AI hỗ trợ vận hành. Một số khả năng nâng cao như offline
e-invoice, điều chỉnh/thay thế hóa đơn điện tử, predictive ATC phức tạp, batching món và một số mở rộng
guest-order được để ngoài phạm vi để giữ hệ thống có thể kiểm chứng.

**Nếu hội đồng hỏi sâu:** Việc deferred được ghi rõ trong feature docs. Nhóm không trình bày chức năng
deferred như đã hoàn tất và giữ interface/state để có thể mở rộng sau.

**Tránh:** Đừng nói “do không đủ thời gian” là lý do duy nhất; hãy nói về quản lý scope và độ tin cậy.

### Câu 008 — Làm sao chứng minh hệ thống tạo giá trị thay vì chỉ chạy được demo?

**Câu hỏi:** Tiêu chí nào cho thấy RPOM hữu ích trong thực tế?

**Trả lời mẫu:** Có thể đo bằng thời gian từ order đến ready, tỷ lệ món trễ, sai lệch tiền ca, độ khớp
giữa doanh thu và hóa đơn, độ chính xác tồn kho, số thao tác thủ công và khả năng truy vết. Riêng ATC
có baseline FIFO để so sánh; pricing và báo cáo có workbook/test; các luồng tiền dùng snapshot và
ledger để đối soát.

**Nếu hội đồng hỏi sâu:** Demo chứng minh tính liên thông, còn đánh giá sản phẩm nên dùng dữ liệu qua
nhiều ca hoạt động và so sánh KPI trước/sau hoặc A/B.

**Tránh:** Đừng dùng “có nhiều tính năng” làm thước đo giá trị.

---

## Nhóm 2 — Vai trò, phân quyền và cấu hình (Câu 009–016)

### Câu 009 — Tại sao tách page access và permission?

**Câu hỏi:** Một người đã không thấy trang thì có cần permission nữa không?

**Trả lời mẫu:** Có. Page access là trải nghiệm điều hướng, permission là kiểm soát hành động ở server.
Người dùng có thể tự gọi API dù UI ẩn, nên backend vẫn bắt buộc kiểm tra permission. Ngược lại, có
permission nhưng không có page access có thể dùng cho integration hoặc tác vụ không cần trang đó.

**Nếu hội đồng hỏi sâu:** Frontend lọc menu/route theo page code và disable action theo permission;
Minimal API dùng `RequireAuthorization` với mã permission tương ứng.

**Tránh:** Đừng nói ẩn menu là đủ an toàn.

### Câu 010 — Tại sao permission không được nhúng hết vào JWT?

**Câu hỏi:** Query permission mỗi request có lãng phí không?

**Trả lời mẫu:** JWT chủ yếu giữ identity; permission được resolve từ database theo request để thay đổi
quyền có hiệu lực mà không phải chờ token hết hạn. Đổi quyền sẽ bump ACCESS version, frontend refresh
menu/quyền, còn backend luôn dùng dữ liệu hiện hành.

**Nếu hội đồng hỏi sâu:** Đây là trade-off giữa một truy vấn/cache authorization và khả năng thu hồi
quyền nhanh. `CustomClaimsTransformation` bổ sung claims quyền cho request.

**Tránh:** Đừng nói JWT hoàn toàn không chứa claim; nó vẫn chứa identity và có thể chứa context như
kitchen station.

### Câu 011 — Nếu một tài khoản có role Manager nhưng được cấp thêm quyền ngoài role thì sao?

**Câu hỏi:** Role có phải nguồn quyền bắt buộc không?

**Trả lời mẫu:** Role là nhãn và template mặc định; quyền thực tế nằm ở các assignment trực tiếp cho
tài khoản. Admin có thể áp dụng bộ mặc định rồi tinh chỉnh. Điều này phù hợp nhà hàng nhỏ, nơi cùng
một chức danh có thể kiêm nhiệm, nhưng mọi thay đổi phải được audit và quản lý chặt.

**Nếu hội đồng hỏi sâu:** Thiết kế cố ý không có role inheritance để tránh suy luận quyền nhiều tầng.
Bootstrap seeder dùng cùng catalog role/page/permission làm nguồn nhất quán.

**Tránh:** Đừng khẳng định mọi Manager luôn có quyền giống nhau nếu dữ liệu cho phép override.

### Câu 012 — Nếu vừa thu hồi quyền khi nhân viên đang đăng nhập thì chuyện gì xảy ra?

**Câu hỏi:** Họ có tiếp tục thao tác bằng token cũ không?

**Trả lời mẫu:** Backend resolve permission hiện hành nên request tiếp theo sẽ bị từ chối dù token chưa
hết hạn. Frontend poll ACCESS version khoảng 60 giây để refresh menu và nút; nếu nhận 401 thì auth store
đăng xuất. Do đó UI có thể cập nhật trễ ngắn, nhưng server không phụ thuộc UI để bảo vệ action.

**Nếu hội đồng hỏi sâu:** Cần phân biệt 401 xác thực không hợp lệ và 403 không đủ quyền; UX nên thông
báo và refresh access khi scope thay đổi.

**Tránh:** Đừng nói phải chờ đăng nhập lại thì quyền mới có hiệu lực.

### Câu 013 — Vì sao Kitchen Staff phải chọn bếp khi đăng nhập?

**Câu hỏi:** Tại sao không truyền stationId trong mỗi request KDS?

**Trả lời mẫu:** Sau khi chọn bếp, backend phát token mới có `kitchen_station_id`. KDS lấy station từ
claim chứ không tin stationId do client gửi, nên nhân viên chỉ thấy và xử lý hàng đợi của bếp đã chọn.
Điều này vừa giảm tham số vừa tránh đổi ID để thao tác sang bếp khác.

**Nếu hội đồng hỏi sâu:** Endpoint `select-station` kiểm tra station hợp lệ và quyền; cook suggestion
cũng lấy station từ current staff claim.

**Tránh:** Đừng nói station chỉ là filter UI.

### Câu 014 — Tại sao Manager chỉ có báo cáo, kho và schedule trên ERP?

**Câu hỏi:** Manager không nên được quản lý cả giá và tài khoản sao?

**Trả lời mẫu:** Hệ thống áp dụng least privilege theo trách nhiệm đã chốt. Manager được xem báo cáo,
thực hiện đầy đủ nghiệp vụ kho và quản lý lịch; cấu hình nhạy cảm như account, pricing và master data
thuộc Owner/Admin. Nếu mô hình nhà hàng khác, Admin có thể cấp thêm quyền có chủ đích.

**Nếu hội đồng hỏi sâu:** Page access và permission của Manager đều bị giới hạn cùng phạm vi; không chỉ
ẩn trang mà endpoint cũng yêu cầu permission.

**Tránh:** Đừng trả lời Manager “không có quyền” nói chung; họ có toàn bộ thao tác kho đã được chấp nhận.

### Câu 015 — Nếu seeder chạy lại trên production thì có ghi đè tài khoản và dữ liệu demo không?

**Câu hỏi:** Cơ chế seed production có an toàn không?

**Trả lời mẫu:** Seeder được tách thành dữ liệu hệ thống thiết yếu và dữ liệu trình diễn có feature flag.
Bootstrap account dùng cơ chế bỏ qua tài khoản đã tồn tại, catalog được insert missing/idempotent. Dữ liệu
nhà hàng/demo chỉ chạy khi flag cho phép, nên production bình thường không tự ghi đè dữ liệu vận hành.

**Nếu hội đồng hỏi sâu:** Nếu cần khôi phục hoàn toàn bộ account demo, quy trình đã chọn là xóa volume DB
và bootstrap lại, không sửa password âm thầm trên database đang dùng.

**Tránh:** Đừng nói mọi seeder đều chạy vô điều kiện hoặc mọi seeder đều an toàn chỉ vì dùng upsert.

### Câu 016 — ConfigValue khác biến môi trường như thế nào?

**Câu hỏi:** Vì sao không đặt mọi cấu hình trong `.env`?

**Trả lời mẫu:** `.env` dùng cho cấu hình khởi động/deployment và secret ở tầng host; `ConfigValue` dùng
cho rule vận hành cần đọc hoặc thay đổi runtime như ATC, pricing behavior, e-invoice flags. ConfigValue
được quản lý bằng catalog, permission và seed mặc định. Secret production vẫn phải được kiểm soát, không
được hardcode vào source.

**Nếu hội đồng hỏi sâu:** Một số integration hiện đọc credential từ ConfigValue theo thiết kế dự án;
script deployment nạp giá trị thật sau bootstrap. Thay đổi config có thể bump CONFIG scope cho frontend.

**Tránh:** Đừng nói file `prod.env` tự insert ConfigValue; đó là hai bước cấu hình khác nhau.

---

## Nhóm 3 — Menu, set menu, pricing và discount (Câu 017–031)

### Câu 017 — Mô hình bảng giá ba lớp hoạt động thế nào?

**Câu hỏi:** Vì sao cần PriceTable, PriceVariant và PriceEntry?

**Trả lời mẫu:** `PriceTable` xác định bộ giá hiệu lực theo khoảng ngày; `PriceVariant` mô tả điều kiện
thời gian, ngày trong tuần và khu; `PriceEntry` gắn giá cụ thể của item vào variant. Tách ba lớp giúp
một bảng giá chứa giá mặc định cùng các biến thể VIP, happy hour hoặc theo ca mà không nhân bản menu.

**Nếu hội đồng hỏi sâu:** `PriceVariantArea` là junction cho phạm vi nhiều Area. Runtime chọn một active
PriceTable rồi resolve variant tốt nhất trên từng Item.

**Tránh:** Đừng gọi variant là một cột giá thuần túy; nó còn chứa điều kiện áp dụng.

### Câu 018 — Nếu một món match nhiều variant thì variant nào thắng?

**Câu hỏi:** Code nào đảm bảo chọn điều kiện cụ thể nhất?

**Trả lời mẫu:** Resolver lọc các variant active thỏa time, day và area, sau đó trên từng item sắp theo
`Specificity` giảm dần và `CreatedAt` giảm dần. Variant có nhiều chiều điều kiện cụ thể hơn thắng. Ví dụ
VIP + weekday + happy hour có spec 3 sẽ thắng default spec 0.

**Nếu hội đồng hỏi sâu:** Logic nằm trong `MenuPriceResolver.ResolveAsync`. `Specificity` được suy ra từ
số chiều Time/Day/Area được giới hạn, không dựa vào giá cao hay thấp.

**Tránh:** Đừng nói chọn variant “mới nhất” trước; `CreatedAt` chỉ là tie-break sau specificity.

### Câu 019 — Nếu hai variant cùng specificity và cùng match thì sao?

**Câu hỏi:** Có kết quả ngẫu nhiên không?

**Trả lời mẫu:** Hệ thống ngăn ambiguity ở lúc lưu cấu hình. Hai variant cùng specificity chỉ hợp lệ
khi disjoint ít nhất một chiều time, day hoặc area. Nếu có khả năng cùng match một context thì validator
reject. Runtime vẫn có tie-break deterministic, nhưng validator là lớp bảo vệ business chính.

**Nếu hội đồng hỏi sâu:** `NULL` được xem là wildcard. Hai khoảng `[14:00,17:00)` và `[17:00,22:00)`
không overlap vì EndTime exclusive.

**Tránh:** Đừng dựa vào `CreatedAt` để hợp thức hóa hai cấu hình mơ hồ cùng spec.

### Câu 020 — Nếu không có bảng giá active hoặc item không có PriceEntry thì sao?

**Câu hỏi:** Hệ thống lấy BasePrice làm fallback chứ?

**Trả lời mẫu:** Nếu không có PriceTable active, resolver trả lỗi `NoActivePriceTable`. Nếu bảng giá có
nhưng một item không có entry match, item đó không xuất hiện trong dictionary giá và `GetMenu` ẩn món.
Điều này buộc Owner cấu hình giá đầy đủ thay vì âm thầm bán theo một giá không kiểm soát.

**Nếu hội đồng hỏi sâu:** BasePrice có thể xuất hiện trong master data/UI nhưng giá bán runtime đi qua
price resolver. Backend không nên tin giá do frontend gửi.

**Tránh:** Đừng nói luôn fallback về BasePrice nếu code hiện tại không làm vậy.

### Câu 021 — Nếu bảng giá thay đổi sau khi món đã được thêm vào giỏ thì giá có đổi không?

**Câu hỏi:** Khách có bị đổi giá giữa lúc gọi món không?

**Trả lời mẫu:** Khi add cart, backend resolve giá theo context và snapshot `UnitPrice` cùng các thành
phần giá vào CartItem; khi send order, snapshot tiếp sang OrderItem. Giá master thay đổi sau đó không
làm thay đổi order đã gửi. Đây là nguyên tắc audit và bảo vệ kỳ vọng giá của giao dịch.

**Nếu hội đồng hỏi sâu:** Recompute thay đổi các số tiền dẫn xuất như discount/VAT/total, không quay lại
master để thay `UnitPrice` của OrderItem đã snapshot.

**Tránh:** Đừng nói mọi cột tiền đều bất biến; `UnitPrice` snapshot, còn computed money có thể recompute.

### Câu 022 — Nếu chuyển bàn sang khu có bảng giá khác thì sao?

**Câu hỏi:** Giá món đang gọi có được giữ nguyên không?

**Trả lời mẫu:** Order đã gửi giữ snapshot giá. Draft cart chưa gửi có thể bị xóa khi transfer sang Area
khác để tránh mang giá resolve từ khu cũ sang khu mới. Người dùng phải chọn lại món trong context menu
và pricing của khu đích.

**Nếu hội đồng hỏi sâu:** Đây là lựa chọn nhất quán hơn việc tự đổi giá trong giỏ mà người phục vụ không
nhận biết. Transfer cũng yêu cầu lock và kiểm tra bàn đích.

**Tránh:** Đừng khẳng định toàn bộ phiếu được repricing theo khu mới.

### Câu 023 — Set menu được mô hình như thế nào?

**Câu hỏi:** Main component và choice category có vai trò gì?

**Trả lời mẫu:** Set menu là item bán ra có cấu hình các component. Main component là thành phần bắt
buộc; choice category định nghĩa nhóm lựa chọn và số lượng lựa chọn hợp lệ. Khi order, khách chọn option,
hệ thống snapshot component/detail để bếp xử lý độc lập nhưng bill vẫn thể hiện set menu là dòng bán.

**Nếu hội đồng hỏi sâu:** Component có thể route sang nhiều KitchenStation khác nhau; parent chỉ DONE
khi các component cần thiết hoàn tất theo rollup.

**Tránh:** Đừng mô tả set menu chỉ là category chứa nhiều món; nó có cấu trúc và validation riêng.

### Câu 024 — Nếu cashier không chọn đủ lựa chọn bắt buộc của set menu thì sao?

**Câu hỏi:** Frontend hay backend chịu trách nhiệm validate?

**Trả lời mẫu:** Frontend hướng dẫn số lựa chọn, nhưng backend kiểm tra choice category, min/max hoặc số
lượng yêu cầu, option hợp lệ và cấu hình set menu. Request thiếu hoặc chọn quá số lượng bị từ chối; hệ
thống không tạo một set menu không thể chế biến.

**Nếu hội đồng hỏi sâu:** Snapshot `CartItemDetail`/`OrderItemDetail` giữ item, quantity và pricing của
component, không phụ thuộc cấu hình bị sửa về sau.

**Tránh:** Đừng nói chỉ cần disable nút trên UI là đủ validation.

### Câu 025 — Phụ phí của choice được tính vào giá như thế nào?

**Câu hỏi:** Giá set menu chỉ là giá parent hay cộng cả lựa chọn?

**Trả lời mẫu:** Mỗi line có `UnitPrice` của item chính và `ChoicePricePerUnit` tổng hợp từ lựa chọn.
`LineSubtotal = Quantity × (UnitPrice + ChoicePricePerUnit)`. Sau đó hệ thống mới xử lý discount,
service charge, VAT và rounding.

**Nếu hội đồng hỏi sâu:** Giá lựa chọn cũng phải được snapshot để việc thay modifier sau này không làm
đổi hóa đơn lịch sử.

**Tránh:** Đừng cộng choice sau VAT nếu công thức hiện tại đưa nó vào line subtotal.

### Câu 026 — Chính sách giảm giá có những loại điều kiện nào?

**Câu hỏi:** Hệ thống hỗ trợ discount theo phiếu và theo món ra sao?

**Trả lời mẫu:** Hai loại chính là `TICKET_THRESHOLD`, đủ tổng tiền phiếu, và `QUANTITY_ITEM`, đủ số
lượng một item. Condition có thể giới hạn Area, ngày trong tuần và áp dụng phần trăm hoặc fixed amount.
Evaluator chọn condition thỏa tốt nhất trong policy.

**Nếu hội đồng hỏi sâu:** Với nhiều condition cùng match, `DiscountEvaluator` chọn condition có
`DiscountValue` cao nhất. Validator ngăn discriminator/trigger sai và condition trùng.

**Tránh:** Đừng nói hệ thống tự cộng mọi condition cùng match.

### Câu 027 — Auto discount được chọn và áp dụng vào lúc nào?

**Câu hỏi:** Thêm món vào cart có tự áp dụng discount ngay không?

**Trả lời mẫu:** Auto-apply chạy trong `SendOrder`, sau khi CartItem chuyển thành OrderItem và Ticket đã
có trạng thái bán thực tế. Hệ thống đánh giá các policy active có `IsAutoApply=true`, chọn policy match
tốt nhất, attach vào Ticket rồi recompute lần nữa.

**Nếu hội đồng hỏi sâu:** Add cart chỉ recompute giỏ; không tự chọn policy mới. Auto-attached policy có
thể được chọn lại ở lần SendOrder sau nếu cashier chưa chuyển sang manual control.

**Tránh:** Đừng nói policy auto được chọn lại ở mọi recompute.

### Câu 028 — Manual discount khác auto discount như thế nào?

**Câu hỏi:** Nếu cashier áp dụng tay thì auto policy có ghi đè không?

**Trả lời mẫu:** Manual apply đánh giá đúng policy cashier chọn; nếu đủ điều kiện thì attach policy và
đặt `IsDiscountManual=true`. Các lần SendOrder sau thấy cờ này sẽ không auto override. Khi remove discount,
hệ thống xóa policy, reset cờ manual và lần SendOrder sau có thể auto-apply lại.

**Nếu hội đồng hỏi sâu:** Ticket phải OPEN, giữ table lock và chưa có policy khác; action được audit và
recompute ngay.

**Tránh:** Đừng nói manual discount bỏ qua condition; nó vẫn phải đủ điều kiện.

### Câu 029 — Nếu policy fixed amount nhưng tổng tiền thay đổi thì sao?

**Câu hỏi:** Giảm cố định 50.000 có bị sai khi gọi thêm hoặc trả món không?

**Trả lời mẫu:** `DiscountResolver` quy đổi fixed amount thành phần trăm trên base hiện tại trước khi vào
calculator. Mỗi recompute sẽ tính lại tỷ lệ, nên bill tăng thì phần trăm giảm nhưng số tiền vẫn xấp xỉ
50.000; bill giảm thì phần trăm tăng và được cap 100%.

**Nếu hội đồng hỏi sâu:** Ticket threshold dùng ticket subtotal làm base; quantity-item dùng subtotal
của item match. Decimal precision và rounding kiểm soát sai số.

**Tránh:** Đừng nói phần trăm được đóng băng lúc attach policy.

### Câu 030 — Nếu một line đồng thời nhận discount cấp món và cấp Ticket thì sao?

**Câu hỏi:** Hệ thống có cộng chồng hai discount không?

**Trả lời mẫu:** Không. `PricingCalculator.ComputeLine` tính hai raw amount, so sánh trị tuyệt đối và giữ
khoản lớn hơn; khoản còn lại bằng 0. Đây là quy tắc one-cap để discount dễ giải thích, không vượt ngân
sách và không phát sinh thứ tự compounding.

**Nếu hội đồng hỏi sâu:** Sau comparison, header cộng `LineDiscountAmount` và `TicketDiscountAmount` của
các line; tổng có vẻ là phép cộng nhưng trên một line chỉ một phía khác 0.

**Tránh:** Đừng nói việc so sánh nằm trong `DiscountEvaluator`; nó nằm trong pricing calculator.

### Câu 031 — Thứ tự tính tiền của một line là gì?

**Câu hỏi:** Service charge, discount và VAT được tính theo thứ tự nào?

**Trả lời mẫu:** Trước hết tính `LineSubtotal = Qty × (UnitPrice + ChoicePricePerUnit)`. Sau đó tính và
one-cap discount. Service charge tính trên gross subtotal; VAT món tính trên subtotal sau discount;
VAT của service charge tính riêng theo tỷ lệ cấu hình. Cuối cùng cộng line total và roll up header,
ghi nhận rounding adjustment.

**Nếu hội đồng hỏi sâu:** Công thức trung tâm là
`LineTotal = Subtotal - Discount + ServiceCharge + VAT`. Item VAT-included có nhánh xử lý theo cờ snapshot.

**Tránh:** Đừng tự đổi thứ tự vì nghĩ “thông thường” phải như vậy; hãy theo calculator hiện tại.

---

## Nhóm 4 — Sale end-to-end, Ticket, Order, bàn và ca (Câu 032–046)

### Câu 032 — Vì sao phải mở ca trước khi bán hàng?

**Câu hỏi:** Không mở cash drawer có order được không?

**Trả lời mẫu:** Ca gắn trách nhiệm nhân viên, quầy, tiền đầu ca và dữ liệu đối soát. Những action tài
chính và mở Ticket tại quầy yêu cầu cash drawer session OPEN, nhờ đó mọi doanh thu thuộc một phiên cụ
thể. Nếu không có ca mở, backend từ chối use case thay vì chỉ cảnh báo UI.

**Nếu hội đồng hỏi sâu:** Một quầy chỉ có một open session hợp lệ; entity có optimistic concurrency để
chống hai cashier mở đồng thời.

**Tránh:** Đừng nói mở ca chỉ để hiển thị tên thu ngân.

### Câu 033 — Nếu hai thu ngân cùng mở ca trên một quầy thì sao?

**Câu hỏi:** Chỉ check trước khi insert có đủ không?

**Trả lời mẫu:** Không đủ nếu hai request cùng đọc trạng thái trống. Hệ thống dùng ràng buộc business,
transaction và optimistic concurrency/DB constraint liên quan để chỉ một open session tồn tại. Request
thua nhận conflict và phải reload trạng thái quầy.

**Nếu hội đồng hỏi sâu:** Đây là race trên một tài nguyên xác định, khác race add cart nên không dùng
một cơ chế cho mọi trường hợp.

**Tránh:** Đừng nói frontend disable nút là cơ chế chống race.

### Câu 034 — TableLock giải quyết vấn đề gì?

**Câu hỏi:** Ticket đã có Version rồi, sao còn cần pessimistic table lock?

**Trả lời mẫu:** Nhiều thao tác trên bàn tạo row mới như CartItem, Order hoặc Ticket, nên optimistic
version của một row không bảo vệ toàn bộ check-act. `TableLock` đảm bảo một nhân viên giữ quyền thao tác
bàn trong TTL; mọi write handler quan trọng gọi guard. Người khác nhận 409 thay vì ghi xen kẽ.

**Nếu hội đồng hỏi sâu:** Acquire idempotent khi bàn free, lock của mình hoặc lock stale; lock sống của
người khác thì bị từ chối. Heartbeat gia hạn TTL.

**Tránh:** Đừng gọi TableLock là khóa row database giữ suốt phiên UI; nó là entity lock nghiệp vụ có TTL.

### Câu 035 — Nếu nhân viên mất mạng khi đang giữ khóa bàn thì bàn có bị khóa vĩnh viễn không?

**Câu hỏi:** Cơ chế phục hồi lock là gì?

**Trả lời mẫu:** TableLock có thời hạn. Khi client ngừng heartbeat, lock trở thành stale và nhân viên
khác có thể acquire lại. Release của người không giữ lock là no-op hoặc bị guard theo action, vì vậy
không phụ thuộc tuyệt đối vào client gửi logout/release.

**Nếu hội đồng hỏi sâu:** TTL cân bằng giữa tránh giành bàn quá nhanh và tránh lock chết. Server time,
không phải clock client, quyết định stale.

**Tránh:** Đừng nói database tự rollback lock sau 60 giây như transaction lock.

### Câu 036 — Khách vãng lai vào nhà hàng thì Ticket được mở thế nào?

**Câu hỏi:** Có bắt buộc tạo Customer trước không?

**Trả lời mẫu:** Không. Order Staff/Cashier chọn quầy, acquire bàn trống và mở Ticket OPEN. Buyer có thể
để mặc định khách lẻ; chỉ bổ sung thông tin khi cần hóa đơn điện tử. Ticket snapshot Area, Table,
service charge và context cần thiết cho giao dịch.

**Nếu hội đồng hỏi sâu:** OpenTicket kiểm tra table state, cash drawer, lock và không để tạo open ticket
không hợp lệ trên bàn.

**Tránh:** Đừng biến customer master thành điều kiện bắt buộc cho walk-in.

### Câu 037 — CartItem, OrderItem và TicketItemSum khác nhau thế nào?

**Câu hỏi:** Tại sao không dùng một bảng chi tiết duy nhất?

**Trả lời mẫu:** CartItem là phần chưa gửi, còn sửa/xóa; OrderItem là món đã gửi và có lifecycle bếp;
TicketItemSum là bucket tính bill được rebuild từ các dòng order/refund để đọc nhanh. Tách chúng phản
ánh ba trách nhiệm: soạn order, vận hành bếp và tổng hợp tài chính.

**Nếu hội đồng hỏi sâu:** SendOrder snapshot CartItem sang OrderItem và xóa/chuyển phần đã gửi. Refund
dùng dòng âm liên kết `OriginalOrderItemId` nhưng TicketItemSum tính net quantity.

**Tránh:** Đừng gọi TicketItemSum là source lịch sử; lịch sử nằm ở OrderItem, hóa đơn đóng ở TicketInvoiceLine.

### Câu 038 — Partial Send hoạt động như thế nào?

**Câu hỏi:** Nếu nhân viên chỉ muốn gửi một số món xuống bếp thì sao?

**Trả lời mẫu:** Request chọn các CartItem cần gửi. Backend tạo một Order mới chứa đúng các dòng được
chọn, snapshot dữ liệu rồi chuyển Order sang SENT; các CartItem còn lại vẫn là draft để chỉnh tiếp.
Mỗi lần gửi có thể tạo order batch mới nhưng cùng thuộc Ticket.

**Nếu hội đồng hỏi sâu:** Việc tách Order giúp bếp biết mốc SentAt của từng batch và giữ audit. Auto
discount được đánh giá sau mỗi SendOrder.

**Tránh:** Đừng nói partial send thay đổi một Order SENT cũ.

### Câu 039 — Nếu cùng một món được thêm nhiều lần thì hệ thống merge cart thế nào?

**Câu hỏi:** Có luôn cộng quantity vào một dòng không?

**Trả lời mẫu:** Chỉ merge khi cùng item, UoM, giá snapshot, lựa chọn/component và các thuộc tính ảnh
hưởng chế biến/tính tiền tương đương. Khác lựa chọn hoặc note cần giữ thành dòng riêng. Backend quyết
định merge, không dựa vào cách frontend đang render.

**Nếu hội đồng hỏi sâu:** Quy tắc bucket tương tự giúp TicketItemSum không gộp các dòng có cấu hình giá
khác nhau dù tên món giống nhau.

**Tránh:** Đừng merge chỉ bằng `ItemId`.

### Câu 040 — Nếu món chưa gửi và món đã gửi bị hủy thì xử lý có giống nhau không?

**Câu hỏi:** Hủy món ở trạng thái nào được phép?

**Trả lời mẫu:** Món chưa gửi là CartItem nên có thể remove mà không đi qua bếp. OrderItem đã gửi phải
theo state và cancellation use case, ghi lý do/audit và thông báo bếp khi cần. Nếu món đã DONE và khách
trả, đó không còn là cancel mà là refund line âm và quy trình return.

**Nếu hội đồng hỏi sâu:** State machine ngăn chuyển ngược tùy tiện; PENDING, PROCESSING, READY, DONE có
action hợp lệ khác nhau.

**Tránh:** Đừng dùng từ “xóa database” cho order đã phát sinh nghiệp vụ.

### Câu 041 — Ticket recompute chạy khi nào và để làm gì?

**Câu hỏi:** Vì sao không chỉ tính tiền ở frontend lúc thanh toán?

**Trả lời mẫu:** Mọi mutation ảnh hưởng bill như send, cancel, refund, apply/remove discount đều gọi
recompute ở backend. Service đọc state hiện tại, re-derive policy đã attach, chạy pricing calculator,
cập nhật OrderItem, Ticket và rebuild TicketItemSum. Nhờ vậy mọi màn hình đọc cùng con số authoritative.

**Nếu hội đồng hỏi sâu:** Frontend chỉ hiển thị; không được tự quyết số tiền. Recompute không tự chọn
policy mới ngoại trừ trigger auto-apply riêng trong SendOrder.

**Tránh:** Đừng nói recompute lấy lại giá master cho OrderItem đã snapshot.

### Câu 042 — Nếu hai người cùng sửa một Ticket thì hệ thống xử lý thế nào?

**Câu hỏi:** Có thể xảy ra lost update không?

**Trả lời mẫu:** Lớp đầu là table operation lock để chỉ một staff thao tác bàn. Lớp sau là `Version`
optimistic concurrency trên các entity có nguy cơ, transaction pipeline và state validation. Nếu state
đã đổi, request thua nhận conflict/invalid transition và phải reload.

**Nếu hội đồng hỏi sâu:** Không phải race nào cũng dùng `SELECT FOR UPDATE`. Insert-child race cần table
lock; single-row edit phù hợp optimistic token; stock balance cần khóa row/update atomically.

**Tránh:** Đừng trả lời chung chung “database tự xử lý”.

### Câu 043 — Chuyển bàn được xử lý ra sao nếu bàn đích đang có khách?

**Câu hỏi:** Có thể ghi đè Ticket của bàn đích không?

**Trả lời mẫu:** Transfer yêu cầu lock bàn nguồn và đích, xác thực Ticket OPEN và trạng thái bàn đích.
Bàn đích không hợp lệ hoặc có open ticket sẽ bị từ chối; hệ thống không ghi đè. Sau transfer, liên kết
bàn và floor-plan version được cập nhật cùng transaction.

**Nếu hội đồng hỏi sâu:** Nếu chuyển khác Area, draft cart được xử lý để tránh mang giá khu cũ; order
đã gửi giữ snapshot.

**Tránh:** Đừng nói transfer chỉ đổi `TableId` mà không kiểm tra context.

### Câu 044 — Ghép phiếu xử lý dữ liệu như thế nào?

**Câu hỏi:** Nếu hai bàn muốn thanh toán chung thì sao?

**Trả lời mẫu:** Người dùng chọn Ticket nguồn và đích hợp lệ, giữ lock các bàn liên quan. Backend chuyển
hoặc hợp nhất các order/item vào Ticket đích, xử lý trạng thái Ticket nguồn, recompute bill đích và cập
nhật floor plan trong một transaction. Snapshot line vẫn giữ nguồn giá đã bán.

**Nếu hội đồng hỏi sâu:** Phải kiểm tra ca/quầy, trạng thái OPEN, payment hiện hữu và các điều kiện không
thể merge để tránh làm mất đối soát.

**Tránh:** Đừng nói chỉ cộng `TotalAmount` của hai Ticket; bill phải được rebuild từ dòng nghiệp vụ.

### Câu 045 — Tách phiếu khác chia phương thức thanh toán thế nào?

**Câu hỏi:** Vì sao cần SplitTicket nếu đã hỗ trợ multi-payment?

**Trả lời mẫu:** Multi-payment là một Ticket được trả bằng nhiều phương thức hoặc nhiều lần; split bill
tạo các Ticket riêng bằng cách phân bổ item/quantity để mỗi nhóm có bill và lifecycle thanh toán độc
lập. Backend cung cấp preview rồi validate tổng quantity, không làm mất hoặc nhân đôi dòng.

**Nếu hội đồng hỏi sâu:** Sau split, mỗi Ticket được recompute. Không nên split khi có payment hoặc state
không cho phép vì sẽ phá đối soát.

**Tránh:** Đừng gọi split bill là chia `TotalAmount` theo tỷ lệ nếu use case chia theo item.

### Câu 046 — Nếu cashier đóng ca nhưng vẫn còn Ticket mở thì sao?

**Câu hỏi:** Hệ thống chặn hay cho đóng?

**Trả lời mẫu:** Hệ thống hiện cảnh báo về các Ticket còn mở để cashier xử lý trước khi xác nhận đóng ca.
Đối soát ca chỉ đáng tin khi giao dịch thuộc ca đã ở trạng thái phù hợp; người dùng không nên bỏ qua
cảnh báo trong demo. Việc đóng ca tính expected cash theo payment của invoice đã đóng trong session,
cộng thu và trừ chi tiền mặt.

**Nếu hội đồng hỏi sâu:** Công thức được dùng chung bởi summary, close drawer và shift report để không
có ba cách tính khác nhau. QR và Ticket còn OPEN không được tính vào cash expected.

**Tránh:** Đừng nói doanh thu của mọi Ticket mở đã được ghi nhận vào báo cáo ca.

---

## Nhóm 5 — KDS, vòng đời món và thuật toán ATC (Câu 047–058)

### Câu 047 — Món được route xuống đúng bếp bằng cách nào?

**Câu hỏi:** Nếu một order có món nóng, nước uống và component set menu thì sao?

**Trả lời mẫu:** Routing được cấu hình ở item/component với KitchenStation. Khi SendOrder tạo snapshot,
mỗi OrderItem hoặc OrderItemDetail mang station tương ứng. KDS đăng nhập tại một station chỉ query các
dòng thuộc station đó, nên một order có thể được chia tới nhiều bếp nhưng vẫn roll up về cùng Order.

**Nếu hội đồng hỏi sâu:** Station lấy từ JWT claim của Kitchen Staff. Set menu component có lifecycle và
station riêng; parent dùng rollup để phản ánh tiến độ chung.

**Tránh:** Đừng nói bếp tự lọc theo category ở frontend.

### Câu 048 — Vòng đời một món trên KDS là gì?

**Câu hỏi:** Ai được chuyển từng trạng thái?

**Trả lời mẫu:** Sau SendOrder, món ở `PENDING`. Kitchen Staff bấm Start Cook để sang `PROCESSING`, sau đó
Mark Ready sang `READY`. Order Staff/Cashier xác nhận đã lên món để sang `DONE`. Phân quyền theo vai trò
phản ánh ranh giới giữa chế biến và phục vụ.

**Nếu hội đồng hỏi sâu:** State machine reject transition sai; status Order được derive/rollup từ các item,
không nên cập nhật tùy ý từ frontend.

**Tránh:** Đừng nói bếp trực tiếp đánh dấu DONE cho khách nếu flow hiện tại dành MarkDone cho FOH.

### Câu 049 — Tại sao trừ nguyên liệu lúc Start Cook, không phải lúc SendOrder?

**Câu hỏi:** Gửi món xuống bếp đã xác nhận bán rồi, sao chưa trừ kho?

**Trả lời mẫu:** SendOrder mới tạo nhu cầu, còn Start Cook là thời điểm nguyên liệu bắt đầu được sử dụng
vật lý. Nếu trừ lúc gửi, món bị cancel trước chế biến vẫn phải tạo reversal không cần thiết. Gắn DEDUCT
với transition PENDING→PROCESSING phản ánh đúng vận hành và tạo reference rõ tới OrderItem.

**Nếu hội đồng hỏi sâu:** Với recipe, service bung BOM và trừ từng material; với item stockable không có
recipe thì trừ chính item. Status và stock movement nằm trong transaction nghiệp vụ.

**Tránh:** Đừng nói trừ kho lúc thanh toán; lúc đó nguyên liệu đã tiêu thụ từ lâu.

### Câu 050 — Nếu hai đầu bếp cùng bấm Start Cook một món thì sao?

**Câu hỏi:** Có bị trừ kho hai lần không?

**Trả lời mẫu:** Cả hai request đều kiểm tra state và entity version trong transaction. Chỉ request
chuyển được PENDING sang PROCESSING mới tạo DEDUCT; request còn lại gặp concurrency conflict hoặc invalid
state. Stock movement còn có reference nghiệp vụ để hỗ trợ idempotency/đối soát.

**Nếu hội đồng hỏi sâu:** Đây là kết hợp state transition, optimistic concurrency và transaction; không
thể chỉ disable nút vì hai thiết bị khác nhau vẫn có thể gửi đồng thời.

**Tránh:** Đừng hứa “không bao giờ có duplicate” chỉ nhờ frontend debounce.

### Câu 051 — Set menu có nhiều component ở nhiều bếp thì khi nào parent hoàn thành?

**Câu hỏi:** Một component ready có làm cả set menu ready không?

**Trả lời mẫu:** Không. Mỗi OrderItemDetail có trạng thái riêng tại station của nó. `SetComponentRollup`
tính trạng thái parent từ toàn bộ component cần thiết; chỉ khi các component đạt điều kiện ready thì
parent mới phản ánh READY, và FOH chỉ MarkDone khi gate của set menu thỏa.

**Nếu hội đồng hỏi sâu:** Quantity component thực tế bằng quantity parent nhân quantity cấu hình; trừ kho
và ATC estimator dùng đúng lượng này.

**Tránh:** Đừng route cả set menu về một bếp chỉ vì parent là một item bill.

### Câu 052 — KDS đồng bộ gần real-time mà không dùng WebSocket thế nào?

**Câu hỏi:** Polling hai giây có làm tải lớn không?

**Trả lời mẫu:** Frontend poll `DomainVersion` của scope KITCHEN. Chỉ khi version thay đổi mới tải lại
payload hàng đợi, nên request version nhỏ và giảm số lần query lớn. Write thành công cũng gọi sync-after-write
để màn hình hiện tại cập nhật nhanh.

**Nếu hội đồng hỏi sâu:** Đây là lựa chọn v1 đơn giản, tự phục hồi sau mất kết nối và dễ deploy. Khi scale
lớn có thể chuyển notification layer sang WebSocket/SSE nhưng vẫn giữ version làm cơ chế invalidation.

**Tránh:** Đừng nói KDS reload toàn bộ orders vô điều kiện mỗi hai giây.

### Câu 053 — Món trễ và món được hối bếp khác nhau thế nào?

**Câu hỏi:** `IsLate` có tự động làm món thành rushed không?

**Trả lời mẫu:** `IsLate` là dấu vết hệ thống: job phát hiện món vượt PrepMinutes/threshold và set true
một lần. `IsRushed` là override có chủ đích từ FOH để yêu cầu ưu tiên. Hai cờ được hiển thị riêng; một
món trễ không tự động trở thành lệnh hối.

**Nếu hội đồng hỏi sâu:** LateMinutes được freeze cho báo cáo; IsLate sticky. Rush có permission và gate
trạng thái để tránh hối món không còn actionable.

**Tránh:** Đừng đồng nhất cảnh báo SLA với quyết định ưu tiên của nhân viên.

### Câu 054 — Thuật toán ATC giải quyết vấn đề gì?

**Câu hỏi:** Vì sao FIFO chưa đủ cho bếp?

**Trả lời mẫu:** FIFO chỉ nhìn thời điểm gửi và có thể để nhiều món nhanh chờ sau một món rất lâu. ATC
cân bằng thời gian chế biến ước lượng và mức khẩn cấp theo due time. Khi còn nhiều slack nó gần SPT để
giải phóng món nhanh; khi gần trễ nó gần EDD để cứu deadline.

**Nếu hội đồng hỏi sâu:** Mỗi station được mô hình như single-machine scheduling; ATC chỉ xếp hạng các
candidate PENDING của station, không thay đổi state.

**Tránh:** Đừng nói ATC tối ưu toàn cục nhiều bếp hoặc tự động điều khiển đầu bếp.

### Câu 055 — Công thức ATC của hệ thống là gì?

**Câu hỏi:** Các đại lượng trong công thức lấy từ đâu?

**Trả lời mẫu:** Chỉ số là
`(w/p) × exp(-max(d-p-t,0)/(K×p̄))`. `p` là thời gian nấu ước lượng; `d = SentAt + PrepMinutes`;
`t` là thời điểm hiện tại; `K` là lookahead config; `p̄` là mean p của queue; v1 dùng `w=1`. Score
càng cao thì gợi ý nấu trước.

**Nếu hội đồng hỏi sâu:** Ordering cuối là Rush giảm dần, Pin giảm dần, ATC score giảm dần rồi SentAt
tăng dần để tie-break deterministic.

**Tránh:** Đừng gọi K là trọng số độ ưu tiên của món; nó điều chỉnh trade-off urgency/processing time.

### Câu 056 — Thời gian nấu ước lượng được học từ lịch sử thế nào?

**Câu hỏi:** Tại sao dùng median thay vì average?

**Trả lời mẫu:** Estimator lấy `ReadyAt - StartCookAt` của cả OrderItem và component cùng ItemId trong
cửa sổ lịch sử, loại refund, duration không dương và outlier quá cap. Nếu đủ min samples thì lấy median,
vì median ít bị kéo bởi ca đầu bếp quên bấm Ready. Nếu thiếu mẫu thì fallback PrepMinutes, sau đó tới
late-threshold, luôn clamp ít nhất một phút.

**Nếu hội đồng hỏi sâu:** Query được batch theo item để tránh N+1 và cache theo TTL vì KDS refresh thường
xuyên. Window days được clamp 1–90.

**Tránh:** Đừng nói ATC dùng dữ liệu doanh thu để suy ra cook time.

### Câu 057 — Nếu món mới không có lịch sử hoặc dữ liệu lịch sử xấu thì ATC có hỏng không?

**Câu hỏi:** Cold start được xử lý ra sao?

**Trả lời mẫu:** Không. Dữ liệu chưa đủ min samples sẽ không được tin. Hệ thống dùng `Item.PrepMinutes`;
nếu vẫn thiếu mới dùng fallback toàn hệ thống. Sample không hợp lệ và outlier bị loại nên một thao tác
quên bấm không chi phối ranking.

**Nếu hội đồng hỏi sâu:** Feature flag có thể tắt ATC; lỗi API suggestion được FE nuốt và KDS FIFO vẫn
hoạt động vì đây là tính năng additive/advisory.

**Tránh:** Đừng khẳng định estimator “AI tự học” nếu thực chất là thống kê median có fallback.

### Câu 058 — Làm sao demo và chứng minh ATC hiệu quả mà không làm lệch các luồng khác?

**Câu hỏi:** Nếu bếp đang có order thật hoặc dữ liệu demo thay đổi thì sao?

**Trả lời mẫu:** Dùng dataset lịch sử cố định và queue ATC riêng trên Bếp nóng hiện có dành cho ATC;
các món của năm luồng khác route sang Bếp nóng 2. Món ATC không được tái sử dụng ở luồng khác. Khi demo,
chạy script reset/insert ATC rồi chỉ mở KDS station ATC, so ranking ATC với FIFO baseline và giải thích
score, p, due time.

**Nếu hội đồng hỏi sâu:** Đánh giá ngoài demo nên đo mean tardiness, tỷ lệ on-time và throughput trên
cùng workload. Seed deterministic chứng minh lặp lại, không tự nó chứng minh hiệu quả ngoài thực tế.

**Tránh:** Đừng trộn order demo sale vào station ATC hoặc nói một ảnh ranking là bằng chứng thống kê đủ.

---

## Nhóm 6 — Kho, BOM, UoM và trả món (Câu 059–068)

### Câu 059 — Vì sao vừa có ItemStock vừa có StockMovement?

**Câu hỏi:** Hai nguồn số lượng có gây dư thừa dữ liệu không?

**Trả lời mẫu:** `StockMovement` là ledger append-only và nguồn audit; `ItemStock.CurrentQty` là snapshot
materialized để dashboard/menu đọc O(1). Mỗi movement và cập nhật ItemStock xảy ra trong cùng transaction,
nên bình thường chúng nhất quán; nếu snapshot hỏng có thể rebuild bằng replay ledger.

**Nếu hội đồng hỏi sâu:** `BalanceAfter` trên movement hỗ trợ kiểm tra số dư từng thời điểm. Không tính SUM
toàn ledger ở mỗi lần GetMenu vì chi phí tăng theo lịch sử.

**Tránh:** Đừng gọi ItemStock là source of truth duy nhất.

### Câu 060 — Nếu hai món cùng trừ một nguyên liệu đồng thời thì sao?

**Câu hỏi:** Có lost update trên CurrentQty không?

**Trả lời mẫu:** Đây là một concurrency gap cần trả lời trung thực. `StockMovementService` hiện đọc
`BalanceAfter` cuối rồi upsert `ItemStock` nhưng chưa có `SELECT FOR UPDATE`, concurrency token hay atomic
increment cho số dư. Transaction giữ movement và snapshot cùng commit, nhưng ở isolation mặc định nó
không ngăn hai request cùng đọc một balance cũ. Cách sửa đúng là khóa row stock theo item hoặc dùng atomic
update/serializable transaction, kèm idempotency reference.

**Nếu hội đồng hỏi sâu:** Thiết kế ERD đã đề xuất `FOR UPDATE`, nhưng source hiện tại chưa triển khai.
Pessimistic row-level lock phù hợp vì contention nằm trên một số dư nóng; đồng thời phải xử lý trường hợp
`ItemStock` chưa có row bằng upsert/unique key an toàn.

**Tránh:** Đừng tuyên bố hệ thống đã có row lock kho chỉ vì tài liệu thiết kế có ghi; code hiện tại là
nguồn sự thật.

### Câu 061 — Tại sao UoM conversion phải theo từng item?

**Câu hỏi:** Không thể định nghĩa toàn cục “1 thùng = 24 chai” sao?

**Trả lời mẫu:** Cùng tên UoM nhưng quy đổi phụ thuộc mặt hàng: thùng bia có thể 24 chai, thùng nguyên
liệu khác có số lượng khác; một chai nước mắm và chai dầu cũng khác ml. Vì vậy catalog UoM là global,
nhưng factor quy đổi về BaseUom nằm trên `ItemUomConversion` theo item.

**Nếu hội đồng hỏi sâu:** Request nhập kho lưu quantity/UoM người dùng nhập để giải thích, nhưng ledger
ghi signed quantity theo base UoM để cộng trừ thống nhất.

**Tránh:** Đừng dùng conversion khối lượng↔thể tích nếu không có mật độ theo item.

### Câu 062 — STOCK_IN, ADJUST_IN và ADJUST_OUT khác nhau thế nào?

**Câu hỏi:** Sao không dùng một movement có số âm/dương?

**Trả lời mẫu:** STOCK_IN ghi nhận nhập hàng thông thường; ADJUST_IN/OUT sửa chênh lệch kiểm kê và bắt
buộc lý do. API nhận quantity dương, backend tự ký dấu theo movement type, tránh người dùng vừa chọn OUT
vừa nhập số âm gây đảo nghĩa.

**Nếu hội đồng hỏi sâu:** DEDUCT và RETURN_IN là loại system-only, không cho form manual giả lập tiêu
thụ hoặc trả món.

**Tránh:** Đừng cho phép adjustment không có reason; đó là mất audit nghiệp vụ.

### Câu 063 — BOM được thiết kế thế nào và vì sao không có Recipe entity?

**Câu hỏi:** Một món có công thức được lưu ở đâu?

**Trả lời mẫu:** `BomLine` nối `SellableItemId` với `MaterialItemId`, quantity và UoM. Trong v1, tập các
BomLine active của một sellable item chính là recipe, nên không cần header Recipe khi chưa hỗ trợ version
công thức hay nhiều công thức thay thế.

**Nếu hội đồng hỏi sâu:** Validator ngăn self-loop và không cho material lại là recipe gây cycle; cycle
phức tạp được bảo vệ ở application thay vì CHECK constraint.

**Tránh:** Đừng nói BOM là dữ liệu lịch sử bất biến; cấu hình BOM hiện là master data live.

### Câu 064 — Nếu món không có BOM thì Start Cook trừ gì?

**Câu hỏi:** Món không cấu hình recipe có bị lỗi không?

**Trả lời mẫu:** Nếu item `HasRecipe=true`, service bung BOM. Nếu `HasRecipe=false` nhưng `IsStockable=true`,
hệ thống trừ chính item, phù hợp đồ đóng chai/bán nguyên đơn vị. Nếu item không stockable và không recipe,
không có deduction.

**Nếu hội đồng hỏi sâu:** Đây là lý do seed menu phải đúng semantics: nguyên liệu stockable, món chế biến
có recipe hợp lý, đồ đóng gói có thể tự trừ.

**Tránh:** Đừng tạo BOM món trỏ vào chính nó để giải quyết đồ đóng chai.

### Câu 065 — Nếu kho không đủ nguyên liệu thì có chặn Start Cook không?

**Câu hỏi:** Hệ thống có cho tồn kho âm không?

**Trả lời mẫu:** Thiết kế hiện thiên về ghi nhận vận hành và có thể biểu diễn `NEGATIVE`; stock alert và
ingredient/item lock giúp nhân viên chủ động ngừng bán. Không nên âm thầm bỏ DEDUCT chỉ vì số dư thiếu,
vì món có thể thực tế đã được nấu và chênh lệch cần xuất hiện để kiểm kê.

**Nếu hội đồng hỏi sâu:** Hard-stop tại bếp có thể làm gián đoạn khi dữ liệu kho chưa cập nhật. AI lock
suggestion và manual lock là lớp quyết định bán, còn ledger ghi sự thật tiêu thụ.

**Tránh:** Đừng khẳng định hệ thống luôn chặn âm nếu current code chỉ cảnh báo/lock.

### Câu 066 — Tại sao không xóa DEDUCT khi khách trả món?

**Câu hỏi:** Trả lại nguyên liệu có phải rollback transaction cũ không?

**Trả lời mẫu:** Không. Ledger là append-only và nguyên liệu đã từng được dùng. Nếu bếp thu hồi được thì
tạo movement `RETURN_IN` bù với reference tới refund; nếu không thì chỉ giữ DEDUCT. Chuỗi “đã trừ rồi
nhập lại” phản ánh đúng lịch sử hơn việc xóa quá khứ.

**Nếu hội đồng hỏi sâu:** Báo cáo consumption có thể phân biệt gross DEDUCT và net sau RETURN_IN tùy metric.
Movement bù hỗ trợ audit ai quyết định restock.

**Tránh:** Đừng cập nhật BalanceAfter của movement cũ.

### Câu 067 — Luồng trả một món đã DONE diễn ra thế nào?

**Câu hỏi:** Tại sao dùng quantity âm?

**Trả lời mẫu:** FOH chọn OrderItem gốc đã phục vụ, tạo refund line âm với quantity, reason và note rồi
SendOrder. KDS nhận dòng return, xem breakdown nguyên liệu và chọn không nhập, nhập toàn bộ hoặc nhập một
phần trong cap BOM. Khi confirm, refund DONE, Ticket recompute và nếu chọn restock thì tạo RETURN_IN.

**Nếu hội đồng hỏi sâu:** `OriginalOrderItemId` liên kết refund với dòng gốc; quantity trả không được vượt
lượng hợp lệ. Refund lines bị loại khỏi ATC/cook-time history vì không phải món nấu mới.

**Tránh:** Đừng nói trả món chỉ là xóa OrderItem gốc.

### Câu 068 — Nếu bếp bấm xử lý trả món hai lần thì có nhập kho hai lần không?

**Câu hỏi:** Cơ chế idempotency return là gì?

**Trả lời mẫu:** Không. Restock service kiểm tra đã tồn tại `RETURN_IN` theo cặp `ReferenceType` và
`ReferenceId` của refund. Lần gọi lặp trở thành no-op; state transition và version cũng ngăn xử lý lại
một dòng đã DONE.

**Nếu hội đồng hỏi sâu:** Set-menu component return dùng reference type riêng để không đụng key của
single item. Partial restock validate từng quantity không vượt BOM-derived cap.

**Tránh:** Đừng chỉ dựa vào việc modal đóng sau lần bấm đầu.

---

## Nhóm 7 — Payment, hóa đơn và hóa đơn điện tử (Câu 069–080)

### Câu 069 — Hệ thống hỗ trợ thanh toán nhiều lần hoặc nhiều phương thức thế nào?

**Câu hỏi:** Một Ticket vừa tiền mặt vừa QR có được không?

**Trả lời mẫu:** Mỗi lần thanh toán tạo `TicketPaymentDetail`; Ticket tính PaidAmount từ các dòng SUCCESS.
Cash và QR có thể cùng đóng góp tới remaining amount. Ticket chỉ đóng khi không còn pending, remaining
bằng 0 và không có số tiền hoàn/thừa chưa xử lý.

**Nếu hội đồng hỏi sâu:** Payment method không thay đổi TotalAmount; nó chỉ thanh toán liability đã được
pricing engine tính. Multi-payment khác split bill.

**Tránh:** Đừng set trực tiếp Ticket.PaidAmount từ số nhập cuối cùng mà bỏ ledger payment.

### Câu 070 — Vì sao thanh toán cash tạo hai dòng?

**Câu hỏi:** Khách đưa 500.000 cho bill 380.000 được lưu thế nào?

**Trả lời mẫu:** Hệ thống tạo một dòng +500.000 là tiền nhận và một dòng -120.000 là tiền thối liên kết
parent. Tổng payment là 380.000, đồng thời vẫn giữ được thông tin cashier thực nhận và trả ra để đối soát
cash drawer.

**Nếu hội đồng hỏi sâu:** Nếu xóa mềm payment parent, change child cùng group cũng bị xóa mềm; không xóa
vật lý audit.

**Tránh:** Đừng chỉ lưu net 380.000 vì sẽ mất cash movement thực tế.

### Câu 071 — Tại sao mỗi Ticket chỉ có một QR payment PENDING?

**Câu hỏi:** Nếu cashier tạo hai QR cùng lúc thì sao?

**Trả lời mẫu:** Backend từ chối pending thứ hai. Nhiều QR active gây khách quét nhầm và hai webhook có
thể cùng settle một remaining amount. Pending hết hạn được cancel rồi mới tạo QR mới.

**Nếu hội đồng hỏi sâu:** Đây là business singleton; vẫn cần transaction/concurrency để hai request tạo
đồng thời không vượt check.

**Tránh:** Đừng dựa vào UI chỉ hiển thị một mã QR.

### Câu 072 — Nếu SePay gửi webhook hai lần thì sao?

**Câu hỏi:** Có cộng tiền hai lần không?

**Trả lời mẫu:** `GatewayTransactionId` là idempotency key. Webhook đầu tạo `PaymentTransaction` và settle
pending detail nếu match; lần giao lại thấy transaction đã tồn tại nên trả no-op/duplicate, không tăng
PaidAmount lần nữa.

**Nếu hội đồng hỏi sâu:** PaymentTransaction lưu raw external event; TicketPaymentDetail là payment business.
Tách hai entity cho phép lưu cả webhook unmatched để reconcile.

**Tránh:** Đừng dùng reference text không unique làm idempotency key duy nhất.

### Câu 073 — Webhook anonymous có phải lỗ hổng bảo mật không?

**Câu hỏi:** Vì sao endpoint SePay không yêu cầu JWT?

**Trả lời mẫu:** SePay không có JWT của nhân viên nên endpoint framework-level là anonymous, nhưng handler
xác thực HMAC-SHA256 trên raw body và timestamp. Chữ ký kiểm tra authenticity/integrity; cửa sổ thời gian
chống replay. Request sai chữ ký bị từ chối trước khi cập nhật payment.

**Nếu hội đồng hỏi sâu:** Idempotency GatewayTransactionId là lớp chống duplicate, không thay thế HMAC;
hai lớp giải quyết hai nguy cơ khác nhau.

**Tránh:** Đừng nói anonymous nghĩa là không xác thực.

### Câu 074 — Nếu webhook đúng reference nhưng sai số tiền thì sao?

**Câu hỏi:** Hệ thống có tự nhận một phần không?

**Trả lời mẫu:** Transaction ngoài vẫn được lưu để audit nhưng chỉ settle TicketPaymentDetail khi reference,
trạng thái và amount match theo rule. Sai số tiền trở thành unmatched/failed reconciliation thay vì tự
điều chỉnh bill, tránh ghi nhận nhầm thanh toán.

**Nếu hội đồng hỏi sâu:** Cashier có thể kiểm tra transaction và pending state; hệ thống không tạo nhiều
pending QR để “ghép đoán” webhook.

**Tránh:** Đừng bỏ qua sai số vì nội dung chuyển khoản đúng.

### Câu 075 — Phân biệt Ticket, TAM_TINH, TicketInvoice, KET_THUC và EInvoice?

**Câu hỏi:** Đâu mới là “hóa đơn” trong hệ thống?

**Trả lời mẫu:** Ticket là phiếu live; TAM_TINH đọc Ticket/TicketItemSum trước khi đóng; `TicketInvoice`
là snapshot tài chính bất biến tạo khi CloseTicket; KET_THUC là bản in từ snapshot; `EInvoice` là hồ sơ
phát hành pháp lý qua MInvoice và PDF do nhà cung cấp trả về.

**Nếu hội đồng hỏi sâu:** Báo cáo và payload e-invoice cùng đọc TicketInvoice, nên không lệch do master
data thay đổi.

**Tránh:** Đừng gọi bản tạm tính là hóa đơn điện tử.

### Câu 076 — Tại sao thanh toán đủ chưa đồng nghĩa với đóng Ticket?

**Câu hỏi:** Khi nào TicketInvoice được tạo?

**Trả lời mẫu:** Payment chỉ cập nhật số đã trả. `CloseTicket` mới kiểm tra không pending, trả đủ, không dư
chưa xử lý và không còn món PROCESSING, rồi chuyển Ticket CLOSED và tạo snapshot. Nếu cấu hình auto-close
bật, frontend gọi CloseTicket sau full payment; nếu không, cashier xác nhận thủ công.

**Nếu hội đồng hỏi sâu:** In KET_THUC phải sau CloseTicket vì `GetPrintData` cần TicketInvoice. Endpoint
enqueue print không tự đóng Ticket.

**Tránh:** Đừng nói nút “In hóa đơn” tự động đảm bảo Ticket đã đóng nếu không qua CloseTicket.

### Câu 077 — Vì sao TicketInvoice phải bất biến?

**Câu hỏi:** Sao không report trực tiếp từ Ticket?

**Trả lời mẫu:** Sau một năm, giá, tên món, VAT hoặc policy có thể đổi nhưng bill đã bán phải giữ nguyên.
CloseTicket snapshot header và line, cho phép reprint, report và e-invoice cùng một sự thật tại thời điểm
đóng. Nếu đọc Ticket/master live, lịch sử tài chính có thể drift.

**Nếu hội đồng hỏi sâu:** TicketInvoiceLine snapshot cả code/name/UoM, giá, quantity, discount, SC, VAT,
total; không chỉ snapshot TotalAmount.

**Tránh:** Đừng cập nhật TicketInvoice khi chỉnh bảng giá.

### Câu 078 — Hóa đơn điện tử được tạo và phát hành tự động hay thủ công?

**Câu hỏi:** Hai config e-invoice có ý nghĩa gì?

**Trả lời mẫu:** `einvoice.enabled` quyết định CloseTicket có pre-create request PENDING; nó không cấm
manual issue. `einvoice.auto_publish_enabled` quyết định worker có tự gửi request đến hạn. Trong demo nên
bật enabled nhưng tắt auto-publish để request có sẵn và người trình bày chủ động bấm Phát hành.

**Nếu hội đồng hỏi sâu:** Ticket đóng khi flag off vẫn có thể tạo EInvoice thủ công nếu có TicketInvoice.
Manual-created request không tự có lịch auto publish chỉ vì mở modal.

**Tránh:** Đừng đồng nhất hai flag thành một công tắc.

### Câu 079 — Nếu MInvoice mất kết nối lúc khách thanh toán thì có chặn đóng phiếu không?

**Câu hỏi:** External service failure được cô lập thế nào?

**Trả lời mẫu:** Không chặn. CloseTicket commit sale và snapshot nội bộ trước; phát hành e-invoice là luồng
bất đồng bộ. Request ở PENDING/FAILED và worker hoặc cashier retry khi dịch vụ phục hồi. POS không giữ khách
chờ một VAN bên ngoài.

**Nếu hội đồng hỏi sâu:** Publish dùng PUBLISHING guard, Version optimistic concurrency và `KeyApi=TicketId`.
MInvoice code duplicate 88 được reconcile bằng status lookup thay vì tạo hóa đơn mới.

**Tránh:** Đừng nói RPOM hỗ trợ offline e-invoice hoàn chỉnh; hiện chỉ không chặn sale và retry khi có mạng.

### Câu 080 — Nếu hai tiến trình cùng phát hành một EInvoice thì sao?

**Câu hỏi:** Có tạo hai hóa đơn pháp lý không?

**Trả lời mẫu:** Service kiểm tra trạng thái, chuyển sang PUBLISHING có optimistic `Version`, và coi một
PUBLISHING còn mới là đang được xử lý. Ngoài hệ thống, `key_api=TicketId` là idempotency key của MInvoice.
Nếu provider báo duplicate, RPOM query lại invoice cũ và lưu số/MCQT thay vì submit mới.

**Nếu hội đồng hỏi sâu:** PUBLISHING treo quá hai phút được worker retry; thành công lưu InvoiceNumber,
InvoiceSeries, MCQT, LookupCode, InvoiceGuid và PublishedAt. PDF chỉ tải khi PUBLISHED và có InvoiceGuid;
hủy PENDING/FAILED là local, còn hủy PUBLISHED phải gọi MInvoice và có thể bị nhà cung cấp từ chối.

**Tránh:** Đừng nói chỉ có database unique constraint là đủ để chống duplicate ở hệ thống ngoài.

---

## Nhóm 8 — Reservation, báo cáo và AI Assistant (Câu 081–089)

### Câu 081 — Reservation giữ bàn bằng dữ liệu nào?

**Câu hỏi:** Hệ thống có tạo sẵn Ticket hoặc đổi trạng thái Table khi đặt bàn không?

**Trả lời mẫu:** Không. Reservation lưu TargetTime và danh sách ReservationTable; khoảng giữ được derive
tại read time từ `[TargetTime - preBuffer, TargetTime + gracePeriod]`. Không tạo placeholder Ticket và
không lưu trạng thái HOLDING cố định, tránh dữ liệu dẫn xuất bị stale khi config thay đổi.

**Nếu hội đồng hỏi sâu:** UI phase như pending/holding/expired được tính từ server time và window. Floor
plan có thể project trạng thái tại một thời điểm tương lai.

**Tránh:** Đừng nói Reservation khóa vật lý bàn ngay từ lúc tạo.

### Câu 082 — Nếu hai reservation cùng chọn một bàn và thời gian gần nhau thì sao?

**Câu hỏi:** Chỉ so sánh TargetTime bằng nhau có đủ không?

**Trả lời mẫu:** Không. Backend so overlap của hai hold interval trên từng bàn. Hai TargetTime khác nhau
vẫn conflict nếu pre-buffer/grace làm cửa sổ giao nhau. Tất cả bàn trong một reservation còn phải cùng
Counter để phục vụ và check-in nhất quán.

**Nếu hội đồng hỏi sâu:** Overlap là `startA < endB && startB < endA` theo boundary rule hiện tại. Query
chỉ xét reservation BOOKED có khả năng giữ bàn.

**Tránh:** Đừng chỉ kiểm tra cùng ngày và cùng giờ hiển thị.

### Câu 083 — Nếu khách walk-in ngồi vào bàn đang ở trạng thái HOLDING thì sao?

**Câu hỏi:** Reservation có chặn OpenTicket không?

**Trả lời mẫu:** Theo business rule đã chọn, hold là cảnh báo không blocking. OpenTicket hiển thị warning
nhưng vẫn cho walk-in, vì nhà hàng có thể chủ động quyết định sử dụng bàn trong thời gian đệm. Khi khách
đặt đến, staff có thể chọn bàn thực tế khác còn trống lúc seat.

**Nếu hội đồng hỏi sâu:** Đây là trade-off vận hành. Hệ thống vẫn chặn seat vào bàn đã occupied để không
tạo hai Ticket trên cùng tài nguyên.

**Tránh:** Đừng nói reservation là hard lock nếu current rule cố ý non-blocking.

### Câu 084 — Nếu hai nhân viên cùng check-in một reservation thì sao?

**Câu hỏi:** Vì sao SeatReservation dùng pessimistic lock?

**Trả lời mẫu:** Seat là check-act nhiều tài nguyên: reservation, nhiều table và các Ticket sẽ tạo. Staff
phải acquire lock trên toàn bộ bàn được chọn; backend kiểm tra reservation còn BOOKED, chưa hết window,
bàn chưa occupied rồi tạo một Ticket trên mỗi bàn và chuyển reservation ARRIVED trong một transaction.

**Nếu hội đồng hỏi sâu:** Cancel là single-row edit phù hợp Version optimistic; Seat cần pessimistic
table locks vì nó tạo nhiều row và một Version không bảo vệ toàn bộ tập bàn.

**Tránh:** Đừng nói chỉ lock row Reservation là đủ.

### Câu 085 — No-show và ca qua đêm được xử lý thế nào?

**Câu hỏi:** Có cron đúng thời điểm để chuyển NOT_ARRIVED không?

**Trả lời mẫu:** No-show được lazy-expire khi tải danh sách: mọi BOOKED đã qua window end chuyển
`NOT_ARRIVED` bằng update idempotent. Scheduler reservation lấy slot đã gắn ngày thực từ server; phần
sau nửa đêm của ca đêm thuộc ngày kế tiếp, tránh ghép sai `01:00` vào ngày bắt đầu ca.

**Nếu hội đồng hỏi sâu:** Date filter dùng business local date; serverNow giúp bù clock terminal. Rule
min advance vẫn được backend enforce tại CreateReservation, UI gating chỉ hỗ trợ trải nghiệm.

**Tránh:** Đừng dùng UTC date trực tiếp để giải thích ngày vận hành Việt Nam.

### Câu 086 — Báo cáo lấy dữ liệu từ đâu và tại sao?

**Câu hỏi:** Vì sao không tổng hợp trực tiếp từ Ticket hoặc frontend?

**Trả lời mẫu:** Báo cáo tài chính đọc `TicketInvoice`/line của Ticket đã đóng vì đó là snapshot bất biến.
Kho đọc `StockMovement` và `ItemStock` theo loại báo cáo. Backend aggregate theo filter và trả DTO; frontend
chỉ render/export để công thức, quyền và timezone thống nhất.

**Nếu hội đồng hỏi sâu:** Date input là ngày; `ResolveFrom/ResolveTo` chuyển thành inclusive boundaries và
gắn UTC kind đúng cho PostgreSQL. `toDate` bao gồm cả ngày cuối, không phải 00:00 đầu ngày.

**Tránh:** Đừng trộn doanh thu Ticket OPEN vào realized revenue.

### Câu 087 — Vì sao seed dữ liệu báo cáo tháng 7 và dữ liệu đó cần trạng thái gì?

**Câu hỏi:** Chỉ insert Ticket có đủ để dashboard có số không?

**Trả lời mẫu:** Không. Báo cáo đọc invoice snapshot nên seed phải tạo Ticket CLOSED, TicketInvoice,
TicketInvoiceLine, payment SUCCESS và các relation item/category/counter/shift hợp lệ. Chọn tháng 7 giúp
demo một giai đoạn lịch sử ổn định, không bị thay đổi bởi các luồng live trong ngày bảo vệ.

**Nếu hội đồng hỏi sâu:** Seed cần deterministic và idempotent, dùng business-local dates đúng filter.
Dữ liệu report tách khỏi Ticket demo đang OPEN để các flow độc lập.

**Tránh:** Đừng chỉ sửa TotalAmount trên Ticket hoặc insert bảng biểu đồ giả.

### Câu 088 — AI chatbot trả lời doanh thu mà không hallucinate số liệu bằng cách nào?

**Câu hỏi:** LLM có được query database tự do không?

**Trả lời mẫu:** Không. `AgentService` cung cấp bộ tool báo cáo có schema giới hạn; LLM chọn tool và tham
số, backend chạy query đã kiểm soát rồi trả dữ liệu. Khi vẽ biểu đồ, `presentReport` dùng `dataRef` trỏ
tới kết quả tool đã tồn tại thay vì để model tự bịa lại các con số.

**Nếu hội đồng hỏi sâu:** Tool loop có giới hạn round-trip, trace message/tool-call và permission. Query
vẫn do report handler server-side thực thi, không cho model sinh SQL tùy ý.

**Tránh:** Đừng nói AI “đọc trực tiếp toàn bộ database”.

### Câu 089 — Nếu Azure OpenAI lỗi hoặc AI đề xuất sai thì hệ thống có dừng không?

**Câu hỏi:** AI có quyền tự thay đổi vận hành không?

**Trả lời mẫu:** AI Assistant trả lỗi/degraded response nhưng không ảnh hưởng sale, KDS hay report gốc.
ATC là thuật toán OR read-only; AI lock suggestion cũng cần Kitchen Staff review/approve trước khi gọi
use case khóa món. Khi LLM lock advisor thiếu config, hệ thống giữ phương án OR và đánh dấu chưa qua AI.

**Nếu hội đồng hỏi sâu:** Lock pipeline có gate feature, dedup/supersede, minimum gain và safety ratio;
LLM-added item được validate với catalog để chống hallucinated ID. Trace lưu input/output cho audit.

**Tránh:** Đừng gọi mọi thuật toán là AI generative hoặc cho rằng model có quyền ghi DB trực tiếp.

---

## Nhóm 9 — Kiến trúc, coding, concurrency, security, testing và deployment (Câu 090–100)

### Câu 090 — Kiến trúc tổng thể của backend là gì?

**Câu hỏi:** Vì sao chọn Clean Architecture kết hợp CQRS per use case?

**Trả lời mẫu:** Backend tách Domain, Application, Infrastructure và API/Worker. Mỗi use case có command/
query, validator và response riêng. Domain giữ entity/rule độc lập framework; Application orchestration
qua abstraction; Infrastructure hiện thực DB/integration; API chỉ map transport. Cấu trúc này giúp test
business logic và giới hạn dependency.

**Nếu hội đồng hỏi sâu:** Dependency hướng vào trong: Domain không tham chiếu tầng ngoài; Application
tham chiếu Domain; Infrastructure triển khai abstraction; host compose dependency injection.

**Tránh:** Đừng nói CQRS nghĩa là hệ thống bắt buộc có hai database read/write.

### Câu 091 — Tại sao không dùng chung một DTO cho Create, Update, List và Detail?

**Câu hỏi:** Việc tạo nhiều record có dư thừa không?

**Trả lời mẫu:** Mỗi use case có input/output và quyền khác nhau. DTO riêng tránh over-posting, tránh
response thay đổi dây chuyền và làm contract rõ. Ví dụ list cần dữ liệu gọn/phân trang, detail cần line,
create không được nhận các cột server-owned như TotalAmount hay status.

**Nếu hội đồng hỏi sâu:** Chỉ các input thật sự chung như `ReportFilter` mới được chia sẻ có chủ đích;
response DTO không dùng như domain entity.

**Tránh:** Đừng expose EF entity trực tiếp qua API.

### Câu 092 — Validation, transaction và error handling được tổ chức thế nào?

**Câu hỏi:** Handler có phải tự mở transaction và try/catch mọi nơi không?

**Trả lời mẫu:** FluentValidation xử lý shape/range trước handler; handler kiểm tra state và relation cần
DB; command được transaction pipeline wrap để các thay đổi commit/rollback cùng nhau. Expected failure
trả `Result.Failure` với error code, API map sang HTTP phù hợp; exception dành cho lỗi bất ngờ và được
logging middleware xử lý.

**Nếu hội đồng hỏi sâu:** Audit, version bump, snapshot và ledger của cùng use case phải nằm trong cùng
transaction để không có trạng thái nửa vời.

**Tránh:** Đừng throw exception cho mọi validation thông thường.

### Câu 093 — Hệ thống dùng những kỹ thuật nào để xử lý race condition?

**Câu hỏi:** Tại sao không dùng một loại lock cho tất cả?

**Trả lời mẫu:** RPOM chọn theo dạng contention: TableLock nghiệp vụ có TTL cho nhiều thao tác trên bàn;
optimistic `Version` cho edit một row như Ticket/Reservation/EInvoice; filtered unique index cho một cash
drawer OPEN; idempotency key cho webhook/e-invoice; state machine và transaction cho transition. Riêng số
dư kho hiện còn thiếu row lock/atomic update nên đó là gap cần bổ sung, không phải kỹ thuật đã hoàn thành.

**Nếu hội đồng hỏi sâu:** Pessimistic phù hợp check-act nhiều row hoặc hot balance; optimistic phù hợp
conflict hiếm; idempotency giải request được giao lại chứ không thay thế isolation.

**Tránh:** Đừng dùng các từ `SELECT FOR UPDATE`, pessimistic và optimistic như đồng nghĩa.

### Câu 094 — DomainVersion polling hoạt động thế nào và có mất update không?

**Câu hỏi:** Nếu version tăng nhiều lần giữa hai lượt poll thì sao?

**Trả lời mẫu:** Mỗi scope giữ một số version tăng atomic sau write. Frontend chỉ so version mới với bản
đã biết; dù tăng một hay mười lần, khác nhau là đủ để reload state mới nhất, nên không cần nhận từng event.
Đây là invalidation, không phải event log.

**Nếu hội đồng hỏi sâu:** Scope gồm FLOOR_PLAN, MENU, PRICING, KITCHEN, ACCESS, CONFIG. Poll nhỏ thường
xuyên cho vận hành, chậm hơn cho access/config.

**Tránh:** Đừng dùng DomainVersion để audit thứ tự mọi mutation; AuditLog/ledger làm việc đó.

### Câu 095 — Domain Event và Outbox dùng để làm gì?

**Câu hỏi:** Tại sao không gọi side effect ngoài ngay trong transaction?

**Trả lời mẫu:** Aggregate phát domain event; interceptor lưu OutboxMessage cùng transaction. Quartz xử
lý sau commit, nên nếu transaction rollback thì không có side effect ma, và nếu worker lỗi có thể retry.
Phù hợp email/thông báo hoặc integration không cần chặn response.

**Nếu hội đồng hỏi sâu:** Handler side effect cần idempotent vì outbox có thể giao lại. Những thao tác cần
nhất quán ngay như pricing snapshot và stock ledger vẫn thực hiện trong transaction chính.

**Tránh:** Đừng gọi outbox là message broker; hiện nó là bảng DB và background dispatcher.

### Câu 096 — Hệ thống bảo vệ authentication và authorization ra sao?

**Câu hỏi:** Nếu attacker sửa role/page ở frontend thì sao?

**Trả lời mẫu:** Password được hash BCrypt; login phát JWT identity; endpoint backend kiểm tra permission
hiện hành; page access chỉ điều hướng UI. Context nhạy cảm như staff, counter/station được resolve/validate
server-side. Sửa localStorage hoặc request body không cấp được quyền backend.

**Nếu hội đồng hỏi sâu:** Webhook external dùng HMAC thay JWT; credential/config không được log; audit ghi
actor cho mutation quan trọng. Production cần HTTPS và secret management phù hợp.

**Tránh:** Đừng đưa password hardcode demo `123` thành thiết kế bảo mật production.

### Câu 097 — Vì sao chọn PostgreSQL và EF Core?

**Câu hỏi:** Hệ thống có tận dụng gì ngoài CRUD không?

**Trả lời mẫu:** PostgreSQL cung cấp transaction, constraint, index, row-level locking, JSON khi cần và
pgvector cho RAG. EF Core hỗ trợ mapping, migration, LINQ, optimistic concurrency và transaction pipeline,
nhưng các query/report/hot path vẫn phải được thiết kế index và tránh N+1.

**Nếu hội đồng hỏi sâu:** Database duy nhất phù hợp capstone và giữ transaction xuyên sales/inventory;
khi scale có thể tách read replica/reporting nhưng phải giải quyết consistency.

**Tránh:** Đừng nói ORM tự tối ưu mọi truy vấn.

### Câu 098 — Chiến lược kiểm thử của dự án là gì?

**Câu hỏi:** Làm sao biết business rule phức tạp không bị regression?

**Trả lời mẫu:** Pure logic như PricingCalculator, DiscountEvaluator, ATC scorer, forecast/scarcity,
reservation window được unit test theo boundary. Handler/service có tests với state và dependency giả;
integration tests kiểm tra DB, concurrency, idempotency và flow quan trọng. Demo script/seeder được kiểm
tra chạy lặp không nhân dữ liệu.

**Nếu hội đồng hỏi sâu:** Edge cases cần test gồm time boundary exclusive, fixed discount precision,
duplicate webhook, double restock, concurrent transition, overnight slot và MInvoice duplicate reconcile.

**Tránh:** Đừng dùng việc “demo chạy được một lần” thay cho regression test.

### Câu 099 — Đưa hệ thống lên production cần những bước dữ liệu và cấu hình nào?

**Câu hỏi:** Có thể chỉ chạy application rồi demo ngay không?

**Trả lời mẫu:** Cần database schema, essential bootstrap seed cho catalog/quyền/account, chạy script
deploy config để upsert ConfigValue/secret integration, bật presentation baseline flag nếu cần dữ liệu
demo, rồi chạy riêng script ATC. Sau đó smoke-test account/page/permission, routing bếp, print service,
SePay/MInvoice, timezone và report date.

**Nếu hội đồng hỏi sâu:** Demo baseline phải idempotent và tách ATC khỏi operations station. Seeder dữ
liệu trình diễn không được chạy ở production trừ khi flag presentation được chủ động bật cho môi trường
bảo vệ đã kiểm soát.

**Tránh:** Đừng commit credential thật hoặc giả định `prod.env` tự tạo toàn bộ master data.

### Câu 100 — Hạn chế lớn nhất hiện tại và hướng mở rộng là gì?

**Câu hỏi:** Nếu số chi nhánh, thiết bị hoặc dữ liệu tăng mạnh thì hệ thống thay đổi thế nào?

**Trả lời mẫu:** Phiên bản hiện phù hợp một nhà hàng/single database và polling. Khi scale cần tenant/branch
isolation rõ hơn, cache và index quan sát bằng metric, read replica/report warehouse, push channel cho
realtime lớn, secret vault và HA worker. ATC cần đánh giá dữ liệu thật, batching/multi-station; e-invoice
cần smoke-test tenant và bổ sung adjustment/replacement/offline theo pháp lý.

**Nếu hội đồng hỏi sâu:** Hướng mở rộng phải giữ invariant hiện tại: snapshot tài chính bất biến, ledger
append-only, idempotent integration và authorization server-side. Scale không nên đánh đổi correctness.

**Tránh:** Đừng tuyên bố hệ thống đã sẵn sàng cho chuỗi hàng nghìn chi nhánh nếu chưa load-test và thiết
kế multi-tenant.

---

## Bản ghi nhớ 10 câu then chốt

1. RPOM nối sale, KDS, kho, payment, invoice và report bằng cùng dữ liệu nghiệp vụ.
2. `UnitPrice` được snapshot; các số tiền dẫn xuất được recompute khi Ticket còn mở.
3. Price variant cụ thể nhất thắng; ambiguity cùng specificity bị chặn lúc cấu hình.
4. TableLock, optimistic Version, row lock và idempotency key giải các loại race khác nhau.
5. Trừ nguyên liệu ở Start Cook; trả món tạo movement bù, không xóa ledger cũ.
6. ATC chỉ gợi ý; FIFO/KDS lifecycle vẫn là fallback và con người quyết định.
7. Payment thành công chưa tạo invoice snapshot; `CloseTicket` mới tạo `TicketInvoice`.
8. Report, reprint KET_THUC và e-invoice payload cùng đọc `TicketInvoice`.
9. AI chỉ gọi tool được kiểm soát và không được tự ghi database vận hành.
10. Khi nói về giới hạn, trình bày trade-off và hướng mở rộng thay vì che giấu.

## Tài liệu nguồn để học sâu

- [Business Flows](../03-processes/Business_Flows.md)
- [Business Rules](Business_Rules.md)
- [Pricing](Pricing.md)
- [Pricing Runtime Cheatsheet](Pricing_Runtime_Cheatsheet.md)
- [Invoice and E-Invoice Runtime Guide](Invoice_and_EInvoice_Runtime_Guide.md)
- [System Overview](../05-architecture/System_Overview.md)
- [Access and Authorization](../07-features/01-access-authorization.md)
- [Ordering and Table Operations](../07-features/05-ordering-table-ops.md)
- [Payment and Checkout](../07-features/06-payment-checkout.md)
- [Shift and Cash Drawer](../07-features/07-shift-cash-drawer.md)
- [Kitchen and KDS](../07-features/08-kitchen-kds.md)
- [Discount Policies](../07-features/09-discount-policies.md)
- [Inventory](../07-features/10-inventory.md)
- [Reservation](../07-features/11-reservation.md)
- [Reports and Analytics](../07-features/13-reports-analytics.md)
- [AI Lock Suggestion](../07-features/15-ai-lock-suggestion.md)
- [AI Operations Assistant](../07-features/16-ai-operations-assistant.md)
