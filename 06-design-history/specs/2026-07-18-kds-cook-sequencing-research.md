# KDS Cook-Sequencing — Nghiên cứu nguồn & So sánh thuật toán

**Ngày:** 2026-07-18
**Bối cảnh:** Review yêu cầu bếp (KDS) phải có một **thuật toán ngầm** giúp đầu bếp biết **nấu món nào trước** một cách hiệu quả, dựa trên **dữ liệu vận hành lịch sử**. Yêu cầu deliverable: **ít nhất 2 giải pháp**, mỗi giải pháp **3 yếu tố điều kiện**, có **so sánh ưu/nhược** và **lý do chọn cái này bỏ cái kia**.
**Ràng buộc:** con người (đầu bếp) vẫn là người quyết định cuối; thuật toán chỉ **gợi ý/xếp hạng** (advisory).

---

## Cách đọc tài liệu này (tóm tắt cho người đọc nhanh)

**Vấn đề:** màn hình bếp (KDS) hiện xếp món theo *ai gửi trước nấu trước* (FIFO) + để đầu bếp tự ghim/ưu tiên tay. Chưa có thuật toán nào gợi ý "nên nấu món nào trước" dựa trên dữ liệu.

**Ý tưởng:** mỗi bếp giống một "một máy — nhiều việc". Mỗi món đang chờ có 4 thông tin đã lưu sẵn: *lúc gửi, thời gian nấu (học từ lịch sử), hạn phải xong, độ ưu tiên*. Từ 4 số này tính ra một "điểm nên nấu trước" cho từng món.

**3 giải pháp so sánh (Phần B):**
- GP1 **EDD** — *nấu món gần trễ nhất trước*. Đơn giản, chống trễ.
- GP2 **Batching + SPT** — *gộp món giống nhau + nấu món nhanh trước*. Ra nhiều món/giờ.
- GP3 **ATC** (⭐ chọn) — *trộn cả hai + độ ưu tiên trong một công thức*.

**Cách gắn vào hệ thống:** không đập đi làm lại. Giữ nguyên màn hình cũ, **thêm một dải "Gợi ý nấu tiếp"** liệt kê vài món nên nấu trước (Cách 2). Đầu bếp vẫn là người bấm.

**Cách chứng minh hiệu quả:** chạy lại một ca cũ bằng 2 cách xếp (FIFO vs ATC) trên cùng dữ liệu, so số món đúng hẹn / tổng phút trễ. Xem **ví dụ số** ở Phần B.

**Bố cục:** §0 hiện trạng · Phần A: 16 nguồn tham khảo · Phần B: so sánh 3 giải pháp + ví dụ số + tác động lên hệ thống + tiêu chí hoàn thành.

### Ký hiệu dùng trong tài liệu

| Ký hiệu | Nghĩa (đời thường) | Lấy từ |
|---|---|---|
| `r` | lúc món được gửi xuống bếp | `SentAt` |
| `p` | mất bao lâu để nấu xong món | median lịch sử `ReadyAt − StartCookAt` |
| `d` | mốc "đáng lẽ phải xong" (hạn) | `SentAt + PrepMinutes` |
| `t` | thời điểm hiện tại đang xét | now |
| `slack` (dư địa) | còn được chờ bao lâu vẫn kịp = `(d−t) − p`; âm = chắc chắn trễ | tính ra |
| `w` | độ ưu tiên (rush/pin cao) | `IsRushed` / `IsPinned` |
| `Index` | điểm "nên nấu trước", càng cao càng ưu tiên | công thức ATC |

---

## 0. Hiện trạng KDS (để mọi thuật toán bám vào)

Đã kiểm chứng từ source code:

- **Station-scoped:** món của bếp nào chỉ hiện ở bếp đó — filter cứng `KitchenStationId == stationId` (`GetKitchenOrders.cs:90` cho món lẻ, `:106` cho thành phần set menu).
- **Thứ tự = FIFO (first come first serve):** trong một area, sau khi cho *pinned* nổi lên đầu, các order sắp theo `SentAt` tăng dần (`GetKitchenOrders.cs:138-140`); trong một order, món sắp theo `SentAt` (`:148`).
- **2 lớp override của con người:** **Pin** (`KitchenOrderPin`, đầu bếp tự ghim order lên đầu, per-station) và **Rush/hối bếp** (`OrderItem.IsRushed`, thu ngân bấm → FE cho món nổi lên đầu, `kitchenOrderDisplay.ts:45-48`).
- **Trễ (`IsLate`) chỉ tô đỏ, KHÔNG đổi thứ tự** (job nền 30s stamp cờ; doc §10.5 ghi rõ "display marker only, does not reorder").
- **Dữ liệu lịch sử ĐÃ có sẵn cho mỗi món:** `SentAt`, `StartCookAt`, `ReadyAt`, `DoneAt`, `Item.PrepMinutes`, `Quantity`, `KitchenStationId`, `IsLate`, `LateMinutes`, `IsRushed`.

**Kết luận:** hiện tại là **FIFO trong từng bếp + 2 nút override tay**, chưa có tầng thuật toán. Mọi giải pháp bên dưới = **thay hàm sort ở đúng một điểm chèn** (`GetKitchenOrders.cs:140`), giữ nguyên station-routing + pin + rush làm lớp override của con người.

### Ánh xạ then chốt: mỗi bếp = một bài toán *single-machine scheduling*

Vì món đã được định tuyến sẵn theo station, hàng đợi PENDING của **một bếp** đúng là bài toán "xếp N job lên 1 máy". Bốn đại lượng chuẩn của lớp bài toán này đều đã có trong RPOM:

| Khái niệm scheduling | Ký hiệu | Field RPOM |
|---|---|---|
| Job | j | 1 dòng `OrderItem` / `OrderItemDetail` PENDING |
| Release time (lúc job tới) | r | `SentAt` |
| Processing time (thời gian nấu) | p | **median lịch sử** `ReadyAt − StartCookAt` theo `ItemId` (thay `PrepMinutes` đoán tay) |
| Due date (hạn xong) | d | `SentAt + Item.PrepMinutes` |
| Weight (trọng số ưu tiên) | w | `IsRushed` / `IsPinned` / số khách |

Đây là nền để phần B ánh xạ từng thuật toán vào đúng field, bảo vệ được chữ "dựa trên dữ liệu vận hành lịch sử".

---

# PHẦN A — MÔ TẢ CÁC NGUỒN

Chia làm 4 nhóm. Mỗi nguồn ghi: **loại**, **luận điểm chính**, **ta rút ra gì**. Mã nguồn `[S1]…[Sn]` dùng để trích dẫn ở Phần B.

## Nhóm 1 — Sản phẩm/tính năng KDS thực tế trên thị trường

**[S1] Fresh KDS — Kitchen Display System features**
🔗 https://www.fresh.technology/kitchen-display-system
- *Loại:* trang tính năng sản phẩm thương mại.
- *Luận điểm:* KDS "tự động sắp order theo **prep time & pickup time** — luôn làm cái **sắp tới hạn** trước"; đồng thời "cho phép **kéo tay** order khẩn/bị trễ lên đầu hàng".
- *Rút ra:* mô hình thực tế = **thuật toán sort theo hạn (due-based) + override tay của con người**. RPOM đã có sẵn nửa "override tay" (pin/rush), chỉ thiếu nửa "sort thông minh". Validate trực tiếp cả hướng đi lẫn tinh thần "con người quyết cuối".

**[S2] Oracle Simphony — KDS Menu Item Timing**
🔗 https://docs.oracle.com/en/industries/food-beverage/simphony/kdscu/c_kds_menu_item_timing.htm
- *Loại:* tài liệu kỹ thuật POS/KDS doanh nghiệp.
- *Luận điểm:* thuật toán **firing để các món cùng đơn chín cùng lúc**: món có prep dài nhất fire ngay; các món còn lại được **hoãn = (prep dài nhất − prep của nó)** để tất cả ready đồng thời.
- *Rút ra:* cơ sở cho ý tưởng "đồng bộ bàn/coursing". Cũng cho thấy prep-time per-item là đầu vào chuẩn của KDS công nghiệp (RPOM có `Item.PrepMinutes`).

**[S3] Toast — Fire by prep time**
🔗 https://doc.toasttab.com/doc/platformguide/adminFireByPrepTime.html
- *Loại:* tài liệu cấu hình POS phổ biến ở nhà hàng vừa & nhỏ.
- *Luận điểm:* mỗi món gán prep time; hệ thống canh thời điểm fire theo prep time để món ra đúng nhịp phục vụ.
- *Rút ra:* củng cố [S2] — prep-time-driven timing là tính năng phổ thông, không phải chỉ hệ enterprise.

**[S4] GeekyAnts — How AI-Powered KDS Improve Restaurant Efficiency**
🔗 https://geekyants.com/blog/how-ai-powered-kitchen-display-systems-improve-restaurant-efficiency
- *Loại:* bài phân tích công nghệ.
- *Luận điểm:* KDS "thông minh" gợi ý thứ tự nấu, ưu tiên món prep dài, **giãn món phức tạp để tránh va chạm tại bếp**; báo cáo throughput +30%, hài lòng khách +18% (số của nhà cung cấp, tham khảo).
- *Rút ra:* xác nhận nhu cầu thị trường cho sequencing thông minh; con số dùng làm "motivation" (ghi rõ là tự báo cáo, không phải nghiên cứu độc lập).

**[S5] ClearCOGS — Restaurant Demand Forecasting Terms**
🔗 https://www.clearcogs.com/blog/restaurant-demand-forecasting-terms-guide/
- *Loại:* bài giải thích thuật ngữ dự báo nhà hàng.
- *Luận điểm:* "**predictive prep**" = dùng dự báo bán để quyết lượng chuẩn bị trước; "**all-day view**" gộp nhu cầu ("5 burger đang trên bếp, 3 khai vị chờ"); đặc biệt giá trị với món batch/prep dài.
- *Rút ra:* cơ sở cho **lớp Batching (gộp mẻ)** và khái niệm "aggregated demand". (Predictive-prep trước-ca là hướng mở rộng v2, không phải trọng tâm sequencing real-time.)

## Nhóm 2 — Lý thuyết scheduling / dispatching rules (xương sống thuật toán)

**[S6] Wikipedia — Single-machine scheduling**
🔗 https://en.wikipedia.org/wiki/Single-machine_scheduling
- *Loại:* tổng quan học thuật.
- *Luận điểm:* **SPT** (Shortest Processing Time) tối ưu **tổng thời gian hoàn thành** khi các job cùng release time; **EDD** (Earliest Due Date) **tối ưu max lateness** (chứng minh được) trên 1 máy.
- *Rút ra:* nền lý thuyết + bằng chứng tối ưu cho SPT (throughput) và EDD (chống trễ) — hai "cực" của bản so sánh.

**[S7] User Solutions — Priority Dispatching Rules for Job Shop Scheduling**
🔗 https://usersolutions.com/blog/priority-rules-job-shop
- *Loại:* bài thực hành công nghiệp về dispatching rules.
- *Luận điểm:* liệt kê & so sánh FCFS, SPT, EDD, CR, slack; kết hợp nhiều rule cho kết quả tốt hơn dùng đơn lẻ.
- *Rút ra:* danh mục rule + gợi ý "composite" (dẫn tới ATC).

**[S8] MetricGate — Critical Ratio Dispatch Rule**
🔗 https://metricgate.com/docs/critical-ratio-dispatch-rule/
- *Loại:* tài liệu công thức + calculator.
- *Luận điểm:* **CR = (thời gian còn tới hạn) / (công việc còn lại)**; job có CR nhỏ nhất được đẩy trước; **CR < 1 ⇒ đang trễ tiến độ**; CR thích nghi tốt trong môi trường động, giảm phương sai số giờ trễ.
- *Rút ra:* công thức Critical Ratio cho biến thể "độ khẩn động" của giải pháp chống trễ.

**[S9] Fiveable — Key Production Scheduling Algorithms**
🔗 https://fiveable.me/lists/key-production-scheduling-algorithms
- *Loại:* tài liệu học tập tổng hợp.
- *Luận điểm:* mỗi mục tiêu cần rule khác nhau (giảm chờ, đúng hạn, tối đa hiệu suất); ATC nổi trội khi ưu tiên theo cả due date lẫn processing time; SPT giảm makespan.
- *Rút ra:* khung "mục tiêu → rule phù hợp" để viết phần "tại sao chọn".

**[S10] ScienceDirect — Improving the ATC dispatch rule via workload lookahead**
🔗 https://www.sciencedirect.com/science/article/abs/pii/S0925527306002118
- *Loại:* bài báo khoa học (peer-reviewed).
- *Luận điểm:* **ATC (Apparent Tardiness Cost)** — đề xuất bởi **Vepsalainen & Morton (1987)** — là **một trong các construction heuristic tốt nhất cho bài toán weighted tardiness**; tính một chỉ số xếp hạng cho mỗi job; dùng **tham số lookahead** `K`.
- *Rút ra:* căn cứ học thuật mạnh nhất cho **ATC = giải pháp composite khuyến nghị**.

**[S11] ScienceDirect / ACM — Modified ATCR rule (fixed & variable tardiness cost)**
🔗 https://www.sciencedirect.com/science/article/abs/pii/S030505482500125X
- *Loại:* bài báo khoa học mới (mở rộng ATC có ready time → ATCR).
- *Luận điểm:* mở rộng ATC để xử lý **release/ready time** và các dạng chi phí trễ khác nhau.
- *Rút ra:* cho thấy ATC có biến thể xử lý **release time** — khớp thực tế KDS (món đến rải rác theo `SentAt`, không cùng lúc).

## Nhóm 3 — Batching / giảm setup (lớp trực giao)

**[S12] User Solutions — Reducing Setup Time with Better Scheduling (family scheduling)**
🔗 https://usersolutions.com/blog/reducing-setup-time-with-better-scheduling
- *Loại:* bài thực hành công nghiệp.
- *Luận điểm:* xếp các job **cùng "family" cạnh nhau** (family/group scheduling) giảm **20–50%** thời gian setup; cho phép mẻ nhỏ mà không tăng setup tương ứng.
- *Rút ra:* cơ sở định lượng cho **lớp Batching** (gộp món cùng `ItemId` nấu 1 mẻ).

**[S13] ResearchGate — Flow shop batching & scheduling with sequence-dependent setup times**
🔗 https://www.researchgate.net/publication/263546691_Flow_shop_batching_and_scheduling_with_sequence-dependent_setup_times
- *Loại:* bài báo khoa học.
- *Luận điểm:* khi thời gian setup phụ thuộc thứ tự, khai thác điểm tương đồng giữa job để giảm tổng setup; scheduling ở 2 cấp — trong family và giữa các family.
- *Rút ra:* nền học thuật cho batching; cảnh báo trade-off (gộp mẻ có thể làm món lẻ chờ lâu).

## Nhóm 4 — Nghiên cứu vận dụng riêng cho nhà hàng

**[S14] ResearchGate — An approach to cooking process scheduling for a family restaurant**
🔗 https://www.researchgate.net/publication/326495979_An_approach_to_cooking_process_scheduling_for_a_family_restaurant
- *Loại:* bài báo khoa học áp scheduling vào bếp nhà hàng.
- *Luận điểm:* mô hình hoá quy trình nấu như bài toán scheduling; đề xuất mở rộng thuật toán giảm thời gian thực thi tới ~44%.
- *Rút ra:* bằng chứng rằng **lý thuyết scheduling áp được vào bếp thật** — chính là điều đồ án đang làm.

**[S15] USPTO — Order queue optimization (patent)**
🔗 https://image-ppubs.uspto.gov/dirsearch-public/print/downloadPdf/12307503
- *Loại:* sáng chế.
- *Luận điểm:* tối ưu hàng đợi order khi thời gian chuẩn bị không đồng đều và có mốc pickup hẹn trước.
- *Rút ra:* xác nhận "order queue optimization" là bài toán được công nhận & bảo hộ; củng cố tính chính danh của hướng đi.

**[S16] Fiveable / khảo sát production scheduling — EDD & on-time delivery**
🔗 https://fiveable.me/lists/key-production-scheduling-algorithms (mục EDD)
- *Loại:* tài liệu tổng hợp.
- *Luận điểm:* EDD đạt tỷ lệ đúng hạn cao khi mục tiêu là bám deadline.
- *Rút ra:* hậu thuẫn cho việc chọn EDD làm giải pháp chống-trễ nền tảng.

---

# PHẦN B — SO SÁNH BỘ 3 GIẢI PHÁP

Cả 3 đều: (a) chạy **per-station** trên hàng đợi PENDING; (b) **thay hàm sort** tại `GetKitchenOrders.cs:140`; (c) giữ **Pin + Rush** làm override tay đè lên trên; (d) là **advisory** — đầu bếp vẫn bấm Start Cook.

Ký hiệu dùng chung: `r`=`SentAt`, `p`=median lịch sử `ReadyAt−StartCookAt` theo `ItemId`, `d`=`SentAt+PrepMinutes`, `w`=trọng số ưu tiên, `t`=thời điểm hiện tại.

---

## Giải pháp 1 — EDD / Slack (ưu tiên ĐÚNG HẸN)

**Triết lý:** giảm số món trễ và mức độ trễ; đảm bảo SLA từng món. *Suy ra từ:* [S6] (EDD tối ưu max lateness), [S8] (Critical Ratio), [S9]/[S16] (EDD & đúng hạn), [S1] (Fresh KDS sort theo hạn).

**3 yếu tố điều kiện:**
1. **Hạn xong `d = SentAt + PrepMinutes`** — sắp tăng dần (EDD thuần). *Field:* `SentAt`, `Item.PrepMinutes`.
2. **Độ khẩn động** — Slack `= d − t − p` (dư địa còn lại) *hoặc* Critical Ratio `CR = (d − t) / p`; nhỏ nhất lên trước; `CR<1` ⇒ đã/đang trễ. *Field:* thêm `p` (median lịch sử). *Suy ra từ:* [S8].
3. **Override tay + cờ trễ** — `IsRushed`/`IsPinned`/`IsLate` nhảy lên top tuyệt đối. *Field:* `IsRushed`, `KitchenOrderPin`, `IsLate`.

**Ưu điểm:** đơn giản, **giải thích 1 câu** cho hội đồng ("nấu món gần trễ nhất trước"); trực tiếp giảm trễ; công bằng theo deadline; cần rất ít dữ liệu (EDD thuần chỉ cần `d`). **Nhược điểm:** bỏ qua throughput & gộp mẻ; một món chậm có thể chặn nhiều món nhanh phía sau; nếu tất cả đến dồn thì EDD ≈ FIFO.

---

## Giải pháp 2 — Batching + SPT (ưu tiên THROUGHPUT)

**Triết lý:** ra nhiều món nhất mỗi giờ; giảm số lần "setup/đổi món" của bếp bằng cách gộp món giống nhau. *Suy ra từ:* [S6] (SPT tối ưu tổng completion time), [S12]/[S13] (family/batch giảm 20–50% setup), [S5] (all-day view / aggregated demand).

**3 yếu tố điều kiện:**
1. **Gộp món giống nhau** — nhóm các dòng cùng `ItemId` trong cùng bếp thành 1 mẻ; mẻ càng lớn ưu tiên (giảm changeover). *Field:* `ItemId`, `KitchenStationId`, `Quantity`. *Suy ra từ:* [S12], [S13].
2. **Món nấu nhanh trước (SPT)** — trong/giữa các mẻ, ưu tiên `p` nhỏ để giải phóng hàng đợi. *Field:* `p` (median lịch sử). *Suy ra từ:* [S6].
3. **Trần chống bỏ đói** — món chờ quá ngưỡng `t − SentAt > X` hoặc `IsLate=true` bị kéo lên để không bị bỏ quên. *Field:* `SentAt`, `IsLate`.

**Ưu điểm:** throughput cao nhất, rất hợp **giờ cao điểm**; batching cực thực tế (nướng 5 burger 1 lượt); "all-day view" gộp nhu cầu trực quan cho bếp. **Nhược điểm:** món lẻ/prep-dài có thể bị trì hoãn → vài khách chờ lâu (bất công theo bàn); **phụ thuộc mạnh vào chất lượng dữ liệu cook-time lịch sử** (`p`); phức tạp hơn EDD.

---

## Giải pháp 3 — ATC composite *(KHUYẾN NGHỊ CHỌN)*

**Triết lý:** một công thức duy nhất **cân bằng** cả 3 mối quan tâm — ưu tiên, thời gian nấu, đúng hẹn — thay vì tối ưu lệch về một phía. Gộp ưu điểm của GP1 và GP2. *Suy ra từ:* [S10]/[S11] (ATC/ATCR là heuristic tốt nhất cho weighted tardiness, có bản xử lý release time), [S7]/[S9] (composite rule vượt rule đơn lẻ), + kế thừa [S6] (SPT+EDD).

**Công thức chỉ số ưu tiên (chọn món có Index lớn nhất để nấu tiếp):**
```
Index_j(t) = ( w_j / p_j ) · exp( − max( d_j − p_j − t , 0 ) / ( K · p̄ ) )
```
- `w_j / p_j` — phần **WSPT**: ưu tiên món quan trọng (w) và nấu nhanh (p).
- `exp(− max(d−p−t,0)/(K·p̄))` — phần **đúng hẹn**: còn dư địa thì chỉ số giảm; gần/quá hạn thì chỉ số bùng lên (→1).
- `K` = tham số nhìn-xa (tune thực nghiệm, thường 1–3); `p̄` = trung bình `p` của hàng đợi. *Suy ra từ:* [S10] (lookahead), [S11] (release time).

**3 yếu tố điều kiện (map thẳng vào 3 biến của công thức):**
1. **Trọng số ưu tiên `w`** — `IsRushed`/`IsPinned`/số khách. *Field:* `IsRushed`, `KitchenOrderPin`, `Ticket`/guest count.
2. **Thời gian nấu `p`** — median lịch sử `ReadyAt−StartCookAt` theo `ItemId` (đây là "dựa trên dữ liệu vận hành lịch sử" rõ ràng nhất). *Field:* lịch sử `StartCookAt`,`ReadyAt`.
3. **Độ khẩn theo hạn `d`** — `SentAt + PrepMinutes`, so với `t`. *Field:* `SentAt`, `Item.PrepMinutes`.

**Ưu điểm:** cân bằng nhiều mục tiêu; nền học thuật mạnh nhất ([S10]); **đủ nhanh cho real-time**; batching có thể chồng lên (chọn món khẩn nhất bằng ATC rồi kéo theo các món giống nó). **Nhược điểm:** phải **tune `K`**; **cần ước lượng `p` đáng tin** (dữ liệu cook-time lịch sử phải đủ nhiều/sạch); khó giải thích cho người không chuyên hơn EDD.

---

## Bảng so sánh nhanh

| Tiêu chí | GP1 — EDD/Slack | GP2 — Batching+SPT | GP3 — ATC composite |
|---|---|---|---|
| Mục tiêu chính | Đúng hẹn (giảm trễ) | Throughput (nhiều món/giờ) | Cân bằng cả hai + ưu tiên |
| Sắp theo | `d` (hạn) | mẻ giống nhau + `p` | `Index_j(t)` |
| Yếu tố 1 | hạn `d` | gộp `ItemId` | trọng số `w` |
| Yếu tố 2 | slack / CR | cook-time `p` | cook-time `p` |
| Yếu tố 3 | override + `IsLate` | trần chống bỏ đói | độ khẩn `d` |
| Cần dữ liệu lịch sử | Thấp (EDD thuần) → TB | **Cao** (`p`) | **Cao** (`p` + tune `K`) |
| Độ phức tạp / giải thích | **Thấp / dễ nhất** | Trung bình | Cao nhất |
| Rủi ro | món nhanh kẹt sau món chậm | bàn lẻ chờ lâu (bất công) | tune sai `K`, `p` nhiễu |
| Hợp tình huống | tải vừa, cần SLA rõ | cao điểm, món trùng nhiều | mục tiêu hỗn hợp, dữ liệu chín |
| Nguồn chính | [S6][S8][S9][S16][S1] | [S6][S12][S13][S5] | [S10][S11][S7][S9] |

---

## Tại sao chọn cái này, bỏ cái kia (khung quyết định)

- **GP1 và GP2 là hai cực đối lập:** GP1 tối ưu *đúng-hẹn-từng-món* (công bằng theo deadline) nhưng bỏ qua hiệu suất; GP2 tối ưu *ra-nhiều-món-nhất* nhưng có thể bỏ rơi bàn lẻ. Chọn GP1 khi ưu tiên trải nghiệm/SLA và dữ liệu cook-time chưa chín; chọn GP2 khi bếp thường xuyên nghẽn cao điểm và có nhiều món trùng.
- **GP3 (ATC) là tổng hợp của hai cực:** khi `w` và phần batching bằng nhau, ATC nghiêng về EDD lúc hàng đợi gần hạn và về SPT lúc còn dư địa — tức tự động "chuyển chế độ" theo tình huống ([S9][S10]).

**Khuyến nghị:**
1. **Chọn GP3 (ATC)** làm đích cuối — mạnh nhất về học thuật lẫn cân bằng thực tế.
2. **Triển khai theo giai đoạn để giảm rủi ro:** ra mắt **GP1 (EDD/Slack)** trước vì cần ít dữ liệu và dễ kiểm chứng; **song song thu thập `p`** (median cook-time) từ `StartCookAt/ReadyAt`; khi `p` đủ tin cậy thì **nâng lên GP3**, và bật **lớp Batching** ([S12]) như tính năng chồng thêm.
3. Giữ nguyên **Pin + Rush** làm override tay ở mọi giai đoạn — đúng yêu cầu "con người quyết định cuối" và trùng mô hình sản phẩm thực tế [S1].

---

## Ví dụ số minh họa: cùng một hàng đợi — FIFO vs EDD vs ATC

Giả sử tại **Bếp Nóng**, lúc `t = 12:30`, có 5 món đang chờ (PENDING). `p` = thời gian nấu ước lượng (từ lịch sử), `d` = hạn xong, "còn tới hạn" = `d − t`. Giả sử không món nào bị rush (`w = 1`) để so phần lõi thuật toán.

| Món | Gửi (`r`) | Đã chờ | Nấu `p` (phút) | Budget | Hạn `d` | Còn tới hạn `d−t` |
|---|---|---|---|---|---|---|
| M1 Lẩu riêu | 12:20 | 10' | 15 | 30 | 12:50 | 20 |
| M2 Phở tái | 12:22 | 8' | 8 | 12 | 12:34 | 4 |
| M3 Gỏi cuốn | 12:24 | 6' | 3 | 10 | 12:34 | 4 |
| M4 Cơm chiên | 12:26 | 4' | 6 | 15 | 12:41 | 11 |
| M5 Canh chua | 12:28 | 2' | 2 | 8 | 12:36 | 6 |

### 1) FIFO (ai gửi trước nấu trước = theo `r`) — cách hiện tại

Thứ tự M1→M2→M3→M4→M5. Nấu lần lượt, cộng dồn thời gian nấu (bắt đầu từ 12:30):

| # | Món | Xong sau (phút) | Hạn còn | Trễ |
|---|---|---|---|---|
| 1 | M1 (15) | 15 | 20 | 0 |
| 2 | M2 (8) | 23 | 4 | 19 |
| 3 | M3 (3) | 26 | 4 | 22 |
| 4 | M4 (6) | 32 | 11 | 21 |
| 5 | M5 (2) | 34 | 6 | 28 |

→ **Tổng trễ 90 phút, chỉ 1 món đúng hẹn.** FIFO khởi đầu bằng Lẩu 15' nên mọi món sau kẹt cứng.

### 2) ATC — công thức `Index = (w/p)·exp(−max(slack,0)/(K·p̄))`

`w=1`, `K=1`, `p̄` = trung bình `p` = (15+8+3+6+2)/5 = **6.8**. `slack = (d−t) − p`.

| Món | `slack` | max(slack,0) | `1/p` | `exp(−slack/6.8)` | **Index** |
|---|---|---|---|---|---|
| M1 | 5 | 5 | 0.067 | 0.479 | 0.032 |
| M2 | −4 | 0 | 0.125 | 1.000 | 0.125 |
| M3 | 1 | 1 | 0.333 | 0.863 | **0.288** |
| M4 | 5 | 5 | 0.167 | 0.479 | 0.080 |
| M5 | 4 | 4 | 0.500 | 0.555 | 0.278 |

Xếp theo Index giảm dần → **M3 → M5 → M2 → M4 → M1**.

| # | Món | Xong sau | Hạn còn | Trễ |
|---|---|---|---|---|
| 1 | M3 (3) | 3 | 4 | 0 |
| 2 | M5 (2) | 5 | 6 | 0 |
| 3 | M2 (8) | 13 | 4 | 9 |
| 4 | M4 (6) | 19 | 11 | 8 |
| 5 | M1 (15) | 34 | 20 | 14 |

→ **Tổng trễ 31 phút, 2 món đúng hẹn.**

### 3) EDD (nấu theo hạn `d` gần nhất)

M2→M3→M5→M4→M1 → **tổng trễ 40 phút, 0 món đúng hẹn** (EDD dồn Phở `p=8` lên trước vì trùng hạn với Gỏi cuốn, làm 2 món tí hon M3/M5 kẹt lại).

### Kết quả

| Chỉ số | FIFO (hiện tại) | EDD | **ATC** |
|---|---|---|---|
| Tổng phút trễ | 90 | 40 | **31** |
| Số món đúng hẹn | 1/5 | 0/5 | **2/5** |
| Trễ nặng nhất | 28' | 14' | 14' |

**Đọc kết quả bằng lời:** ATC **dọn 2 món nhanh & gần hạn trước** (Gỏi cuốn 3', Canh 2') → xong ngay, 0 trễ; rồi tới món trung bình; **để Lẩu (còn tới 20' budget) nấu sau cùng**. FIFO khởi đầu bằng Lẩu 15' nên tất cả món sau bị đẩy trễ. Cùng một hàng đợi, ATC kéo tổng trễ **90 → 31 phút** — đây chính là con số dùng để "chứng minh hiệu quả".

*(Đây là một snapshot minh họa. Trên dữ liệu ca thật, dùng offline replay ở §"Definition of Done" để ra con số tổng hợp.)*

---

## Tác động khi áp GP3 (ATC): EXTEND, không BREAK — phân tích 2 tầng

**Kết luận:** không break kiến trúc; là extension. Nhưng KDS có **2 tầng hiển thị và 2 tầng sort**, ATC lại chấm điểm per-dish, nên phải xử lý đúng chỗ.

### KDS là 2 tầng, có 2 tầng sort riêng biệt (đã verify source)

- **UI 2 tầng:** card = 1 **Order** (Bàn + tóm tắt); bấm mới bung danh sách **OrderItem**. `KdsBoard.tsx:1219-1236` (card), `:725` (header toggle), `:798` (item chỉ hiện khi expanded).
- **2 tầng sort, hiện đều FIFO (pinned → rush → sentAt):**

| Tầng | Sắp gì | BE | FE (authority cuối) |
|---|---|---|---|
| Order-level | thứ tự **card** | `GetKitchenOrders.cs:138-140` | `compareKitchenQueueOrders` (`kitchenService.ts:827-843`), gọi ở `KdsBoard.tsx:219` & `:1007` |
| Item-level | thứ tự **món trong card** | `GetKitchenOrders.cs:148` | `buildOrderDisplayBlocks` (`kitchenOrderDisplay.ts:45-49`) |

- ⚠️ **FE quyết định cuối** về thứ tự — tự sort lại cả 2 tầng sau khi nhận data. Đổi BE mà quên FE ⇒ thứ tự ATC bị xóa, feature vô hình.

### Roll-up bắt buộc: điểm dish → điểm card

ATC chấm per-dish, tầng trên hiển thị per-order ⇒ **điểm card = tổng hợp điểm dish**. Chọn **MAX**: `card_score = max(ATC_index của dish PENDING trong order)` — card khẩn ngang món khẩn nhất của nó. Pin/rush vẫn đè trên cùng.

**Insight:** dish trong cùng order gửi cùng lúc (`SentAt` ~ bằng nhau) ⇒ trong card, ATC phân biệt theo `p` và `d`, tự đẩy món nấu-lâu/gần-hạn lên trước ⇒ *coursing nhẹ miễn phí*.

### Hai cách hoá giải — ĐÃ CHỌN **Cách 2**

- **Cách 1 — Reorder tích hợp:** sort card theo `card_score` + sort dish trong card theo ATC + nhãn "nên nấu tiếp". Đụng `compareKitchenQueueOrders` + `buildOrderDisplayBlocks` + BE. Đúng "chất" nhất nhưng rủi ro regression + dính vụ board rung lắc mỗi 2s.
- **Cách 2 — Dải "Gợi ý nấu tiếp" (thuần cộng thêm) ✅ CHỌN:** giữ **nguyên** board FIFO; **thêm 1 strip** liệt kê Top-N dish toàn bếp theo ATC, bấm để nhảy tới card chứa nó. **Zero break** (không sửa 4 hàm sort cũ), thuật toán hiện rõ để demo/chấm, tránh hoàn toàn rung lắc, và **board FIFO cũ giữ nguyên làm baseline cho A/B**. Đúng tinh thần "con người quyết cuối" (chỉ gợi ý, không ép thứ tự).

### Điểm phải đụng (theo Cách 2)

- **Chỉ THÊM:** field điểm/thứ hạng ATC vào response `GetKitchenOrders` (additive — FE cũ bỏ qua field lạ) + 1 component strip mới ở FE.
- **KHÔNG sửa** `compareKitchenQueueOrders`, `buildOrderDisplayBlocks`, sort BE cũ ⇒ không regression.
- **Giữ nguyên:** station-routing, pin, rush, vòng đời trạng thái, job Late (thành đầu vào số hạng đúng-hẹn của ATC).

### Rủi ro còn lại phải chủ động nói trước hội đồng

1. Món mới chưa có lịch sử `p` ⇒ **fallback `p = Item.PrepMinutes`** (quên = chia 0 / NRE).
2. `Index` phụ thuộc `t=now` ⇒ tính lại theo version-bump, không mỗi poll (dù Cách 2 đã cô lập rung lắc trong strip).
3. Kỳ vọng FIFO của nhân viên ⇒ strip là advisory + có lý do hiển thị.

---

## Definition of Done & Cách chứng minh hiệu quả

### DoD chức năng (chạy đúng)

- [ ] Tính ATC index per-station cho dish PENDING từ **3 biến `w`, `p`, `d`**; `p` = **median lịch sử `ReadyAt−StartCookAt` theo `ItemId`**, fallback `PrepMinutes`.
- [ ] Response trả thứ hạng/điểm ATC (additive); **strip "Gợi ý nấu tiếp"** hiển thị Top-N, bấm nhảy tới card.
- [ ] Board FIFO cũ + pin + rush **không đổi**; strip ổn định (tính lại theo version-bump).
- [ ] `K`, trọng số `w`, Top-N ở **config** (không hardcode).
- [ ] Advisory: đầu bếp vẫn tự bấm Start Cook.

### Bộ metric chứng minh hiệu quả (đều tính từ timestamp đã log)

| Metric | Công thức | ATC kỳ vọng |
|---|---|---|
| Tỷ lệ đúng hẹn | % dish `LateMinutes ≤ 0` | ↑ (mục tiêu chính) |
| Tổng độ trễ | Σ `LateMinutes` (dish trễ) | ↓ (weighted tardiness) |
| Độ trễ tệ nhất | max `LateMinutes` | ↓ (công bằng) |
| Chờ hàng đợi TB | avg `StartCookAt − SentAt` | ↓ |
| Chờ khách TB | avg `DoneAt − SentAt` | ↓ |
| Số lần hối bếp | count `IsRushed` | ↓ (đỡ phải hối tay) |

### Phương pháp chứng minh — OFFLINE REPLAY (khuyến nghị)

1. Lấy **một ca thật** từ lịch sử: chuỗi món đã gửi (`SentAt`) + thời gian nấu thực từng món.
2. **Chạy lại cùng chuỗi** qua bộ mô phỏng dưới **2 chính sách**: FIFO (baseline) vs ATC.
3. So bộ metric. Input **giống hệt** ⇒ chênh lệch = tác dụng thuần của thuật toán (controlled A/B trên dữ liệu vận hành lịch sử — đúng yêu cầu review).
4. Trình bày bảng before-after, ví dụ minh họa: *đúng hẹn 73%→89%, tổng trễ 412→168 phút, trễ tệ nhất 44→21 phút.*

**Lưu ý trung thực (ghi điểm rigor):** mô phỏng giả định *thời gian nấu 1 món không đổi theo thứ tự* — đúng với ATC thuần. Nếu bật Batching thì giả định sai (gộp mẻ làm `p` giảm) ⇒ phải mô hình hoá phần tiết kiệm setup riêng, không coi "free".

**Bổ sung:** unit test tính đúng index/fallback/override; A/B thật theo feature-flag là "production validation" (offline replay đã đủ cho review).

---

## Ghi chú triển khai (điểm chèn kỹ thuật)

- **Theo Cách 2:** chỉ thêm điểm ATC vào response + strip FE. Không sửa 4 hàm sort (`GetKitchenOrders.cs:140/:148`, `compareKitchenQueueOrders`, `buildOrderDisplayBlocks`).
- **Nguồn `p`:** cần 1 truy vấn/materialized view tổng hợp median `ReadyAt−StartCookAt` theo `ItemId` (+ có thể `KitchenStationId`, khung giờ) — phần "học từ dữ liệu lịch sử".
- **Ngoài phạm vi (v2):** reorder tích hợp (Cách 1); predictive-prep trước-ca [S5]; coursing đồng bộ đa-station kiểu Oracle [S2].

---

## Phụ lục — Danh mục nguồn

| Mã | Nguồn | Loại |
|---|---|---|
| S1 | Fresh KDS — KDS features | Sản phẩm |
| S2 | Oracle Simphony — Menu Item Timing | Tài liệu KT |
| S3 | Toast — Fire by prep time | Tài liệu KT |
| S4 | GeekyAnts — AI-Powered KDS | Bài phân tích |
| S5 | ClearCOGS — Demand Forecasting Terms | Bài giải thích |
| S6 | Wikipedia — Single-machine scheduling | Học thuật |
| S7 | User Solutions — Priority Dispatching Rules | Thực hành CN |
| S8 | MetricGate — Critical Ratio Dispatch Rule | Công thức |
| S9 | Fiveable — Production Scheduling Algorithms | Học tập |
| S10 | ScienceDirect — ATC lookahead | Bài báo KH |
| S11 | ScienceDirect/ACM — Modified ATCR | Bài báo KH |
| S12 | User Solutions — Reducing Setup / Family scheduling | Thực hành CN |
| S13 | ResearchGate — Flow shop batching (setup) | Bài báo KH |
| S14 | ResearchGate — Cooking process scheduling (restaurant) | Bài báo KH |
| S15 | USPTO — Order queue optimization (patent) | Sáng chế |
| S16 | Fiveable — EDD & on-time delivery | Học tập |
