# KDS Cook-Suggestion (ATC) — Concept & Implementation Spec

**Ngày:** 2026-07-20
**Trạng thái:** Design spec — chưa implement.
**Phương án:** GP3 (ATC composite) triển khai theo **Cách 2 — dải "Gợi ý nấu tiếp" thuần cộng thêm (additive, zero-break)**.
**Tài liệu liên quan:**
- So sánh 3 giải pháp (cho hội đồng review): `2026-07-18-kds-cook-sequencing-research.md` — nguồn `[S1]–[S16]`, ví dụ số, phân tích tác động.
- Feature bếp hiện tại: `docs/07-features/08-kitchen-kds.md`.
**Ngôn ngữ:** narrative tiếng Việt; identifier/schema/code/công thức bằng English.

> **Cách đọc tài liệu này:**
> **PHẦN I** giải thích *bản chất thuật toán* — mô hình, công thức, hành vi — độc lập với RPOM. Đọc để **hiểu thuật toán là gì và vì sao chạy đúng**.
> **PHẦN II** là *spec kỹ thuật* — cách gắn thuật toán vào hệ thống RPOM. Đọc để **implement**.
> Ai chỉ cần nắm ý tưởng: đọc Phần I. Ai code: đọc cả hai.

---

## Mục lục

**PHẦN I — CONCEPT & MÔ HÌNH THUẬT TOÁN**
1. Bài toán: xếp thứ tự nấu = single-machine scheduling
2. Các quy tắc nền (dispatching rules) & giới hạn của chúng
3. Vì sao cần một composite rule → ATC
4. Công thức ATC — giải phẫu từng thành phần
5. Hai tham số `K` và `p̄`
6. Hành vi & tính chất của ATC
7. Ví dụ số minh họa (FIFO vs EDD vs ATC)
8. Giả định của mô hình & giới hạn
9. Độ phức tạp tính toán

**PHẦN II — ÁP DỤNG VÀO HỆ THỐNG RPOM**
10. Mục tiêu, phạm vi, nguyên tắc (invariants)
11. Nguồn dữ liệu & ánh xạ field
12. Ước lượng `p` — `ICookTimeEstimator`
13. Thuật toán triển khai (pseudocode)
14. Backend — query `GetCookSuggestions`
15. Backend — endpoint
16. Response schema
17. Overrides: rush / pin / late
18. Configuration
19. Ổn định hiển thị (anti-flicker)
20. Edge cases
21. Frontend — dải "Gợi ý nấu tiếp"
22. Non-functional
23. Testing & Definition of Done
24. Rollout / feature flag
25. Ngoài phạm vi (v2)
26. Tham chiếu

---

# PHẦN I — CONCEPT & MÔ HÌNH THUẬT TOÁN

## 1. Bài toán: xếp thứ tự nấu = single-machine scheduling

Ở một trạm bếp, tại một thời điểm, có nhiều món đang chờ nấu. Đầu bếp (hoặc một bếp) làm **tuần tự** — mỗi lúc tập trung nấu một món. Câu hỏi "nấu món nào tiếp theo?" chính là bài toán kinh điển trong Operations Research: **single-machine scheduling** — xếp N công việc (*job*) lên 1 máy (*machine*) sao cho tối ưu một mục tiêu.

**Ánh xạ khái niệm:**

| Scheduling | Trong bếp |
|---|---|
| Machine | Trạm bếp (xử lý 1 món/lúc) |
| Job `j` | Một món đang chờ |
| Release time `r_j` | Lúc món được gửi xuống bếp |
| Processing time `p_j` | Thời gian nấu món đó (phút) |
| Due date `d_j` | Hạn món "đáng lẽ phải xong" |
| Weight `w_j` | Độ quan trọng/ưu tiên của món |

**Các đại lượng dẫn xuất (tính tại thời điểm hiện tại `t`):**
- **Time-until-due** = `d_j − t` — còn bao lâu tới hạn (âm = đã quá hạn).
- **Slack (dư địa)** = `(d_j − t) − p_j` = `d_j − p_j − t` — còn được chờ bao lâu nữa mà **vẫn kịp** nấu xong đúng hạn. Slack ≤ 0 nghĩa là: nếu không bắt đầu **ngay bây giờ**, món chắc chắn trễ.
- **Lateness/Tardiness** của job = `max(0, completion_time − d_j)` — trễ bao nhiêu phút so với hạn.

**Mục tiêu tối ưu** (mỗi mục tiêu đòi một cách xếp khác nhau):
- Tối thiểu **tổng thời gian hoàn thành** (khách chờ trung bình ngắn) → *throughput*.
- Tối thiểu **độ trễ tối đa** (không món nào trễ quá nhiều) → *fairness*.
- Tối thiểu **tổng độ trễ có trọng số** (weighted tardiness) → *cân bằng, ưu tiên món quan trọng*. **Đây là mục tiêu ATC nhắm tới.**

---

## 2. Các quy tắc nền (dispatching rules) & giới hạn

"Dispatching rule" = quy tắc chấm điểm để chọn job tiếp theo. Ba viên gạch nền:

| Rule | Xếp theo | Tối ưu | Điểm yếu |
|---|---|---|---|
| **FIFO/FCFS** | `r_j` tăng (đến trước làm trước) | công bằng theo giờ tới | mù thời gian nấu & hạn → 1 món chậm chặn cả hàng |
| **SPT** (Shortest Processing Time) | `p_j` tăng (nhanh trước) | tổng thời gian hoàn thành (throughput) | bỏ rơi món chậm/quan trọng; mù hạn |
| **EDD** (Earliest Due Date) | `d_j` tăng (gần hạn trước) | **max lateness** (chứng minh tối ưu trên 1 máy) | mù thời gian nấu; cố chấp làm món "vô vọng" trước, hại phần còn lại |

**Biến thể theo dư địa:**
- **Slack rule (MST)**: xếp theo `slack` nhỏ nhất trước.
- **Critical Ratio**: `CR = (d_j − t) / p_j`; `CR < 1` ⇒ đang trễ tiến độ.

**Vấn đề cốt lõi:** mỗi rule đơn lẻ chỉ tối ưu **một** khía cạnh. SPT nhanh nhưng bỏ hạn; EDD giữ hạn nhưng phí thời gian cho món chậm; FIFO mù cả hai. Bếp thật cần **cân bằng**: vừa đừng để trễ, vừa đừng để nghẽn, vừa tôn trọng ưu tiên.

---

## 3. Vì sao cần một composite rule → ATC

Để cân bằng, ta cần một quy tắc **trộn** ba tín hiệu — *thời gian nấu (p)*, *hạn (d)*, *trọng số (w)* — vào **một chỉ số duy nhất**. Đó là **ATC — Apparent Tardiness Cost** (Vepsalainen & Morton, 1987 — `[S10]`), được nhiều nghiên cứu đánh giá là **một trong các heuristic tốt nhất cho bài toán weighted tardiness**, lại **đủ nhanh cho real-time** (chỉ là một phép tính đóng, không cần giải tối ưu).

Trực giác: ATC lấy ưu tiên kiểu SPT có trọng số (`w/p`) rồi **nhân với một hệ số khẩn cấp** phụ thuộc hạn — món càng gần/quá hạn thì hệ số càng lớn. Kết quả là một quy tắc **tự chuyển chế độ**: lúc rảnh thì hành xử như SPT (dọn món nhanh), lúc gần hạn thì hành xử như EDD (cứu món sắp trễ).

---

## 4. Công thức ATC — giải phẫu từng thành phần

Chỉ số ưu tiên của job `j` tại thời điểm `t` (job có **Index lớn nhất** được chọn nấu trước):

```
                w_j        ⎛     max( d_j − p_j − t , 0 ) ⎞
Index_j(t) =  ─────  · exp ⎜ −  ───────────────────────── ⎟
                p_j        ⎝            K · p̄            ⎠
```

Chia làm **2 nhân tử**:

**(A) `w_j / p_j` — nhân tử "hiệu suất" (WSPT term).**
- Đây là ưu tiên kiểu **Weighted Shortest Processing Time**: nếu bỏ qua hạn, xếp theo `w/p` giảm dần là tối ưu cho *tổng completion time có trọng số*.
- Món **nấu nhanh** (`p` nhỏ) hoặc **quan trọng** (`w` lớn) → nhân tử này lớn → được ưu tiên.
- Ý nghĩa thực tế: "dọn nhanh những món rẻ tiền để giải phóng bếp; ưu tiên món quan trọng".

**(B) `exp( − max(slack,0) / (K·p̄) )` — nhân tử "khẩn cấp" (urgency term).**
- Luôn nằm trong khoảng **(0, 1]**.
- `max(slack, 0)` = dư địa (clamp âm về 0). Với `slack = d_j − p_j − t`:
  - **slack lớn** (còn nhiều thời gian): số mũ rất âm → `exp → 0` → nhân tử nhỏ → **hạ ưu tiên** (chưa vội).
  - **slack = 0** (đúng điểm phải-bắt-đầu-ngay): `exp(0) = 1` → **ưu tiên tối đa** cho phần (A).
  - **slack < 0** (đã quá điểm không-thể-kịp): clamp về 0 → vẫn `exp(0)=1` → boost tối đa (không boost "âm").
- Hình học: hàm exp cho một đường cong "tắt dần êm" — món xa hạn bị dập ưu tiên từ từ (không phải bật/tắt đột ngột như EDD cứng), nhờ vậy thứ hạng mượt và ổn định.

**Kết hợp:** `Index = hiệu-suất × khẩn-cấp`. Một món được nấu trước khi nó **vừa nhanh/quan trọng (A cao) vừa gần hạn (B cao)**. Món chậm nhưng còn nhiều giờ → cả hai nhân tử đều kéo xuống → để sau.

---

## 5. Hai tham số `K` và `p̄`

**`p̄` (p-bar) — trung bình processing time của các job đang xét.**
- Vai trò: **chuẩn hoá slack** theo "một đơn vị thời gian nấu điển hình", để công thức không phụ thuộc đơn vị và chuyển được giữa các tình huống tải khác nhau.
- Slack được đo bằng "bao nhiêu lần một món điển hình", không phải phút tuyệt đối.

**`K` — lookahead parameter (hằng số cấu hình, thường 1–3).**
- Điều khiển **độ dốc** của nhân tử khẩn cấp = "nhìn xa bao nhiêu".
- **K nhỏ** → exp tắt nhanh → chỉ món **rất gần hạn** mới giữ ưu tiên → hành xử **thiên EDD** (bám hạn).
- **K lớn** → exp tắt chậm → hạn ít ảnh hưởng, `w/p` chi phối → hành xử **thiên SPT** (nhanh trước).
- K là **núm chỉnh cân bằng đúng-hẹn ↔ throughput**. Chọn bằng thực nghiệm (offline replay, §23) trên dữ liệu thật.

---

## 6. Hành vi & tính chất của ATC

- **Tự chuyển chế độ (adaptive):** tải nhẹ/đầu ca (mọi món dư địa lớn) → nhân tử (B) na ná nhau → `w/p` quyết → **giống SPT**. Tải nặng/gần giờ đóng (nhiều món gần hạn) → (B) của món khẩn ≈ 1 vượt hẳn món rảnh → **giống EDD**. Một công thức, hai hành vi tuỳ tình huống.
- **Không "hy sinh nhiều để cứu một":** với món *doomed* (p lớn hơn cả thời-gian-tới-hạn → chắc chắn trễ), EDD sẽ cắm đầu làm nó trước (vì hạn gần nhất), làm trễ lây nhiều món khác. ATC thì nhân tử (A)=`w/p` nhỏ (p lớn) kéo Index xuống ⇒ **không dồn lực cứu món vô vọng** ⇒ tối ưu **tổng** trễ tốt hơn.
- **Tôn trọng trọng số:** `w` cho phép món VIP/đông khách nổi lên mà không cần luật riêng.
- **Mượt & ổn định:** nhờ hàm exp liên tục, thứ hạng đổi từ từ khi `t` trôi (quan trọng cho UX — §19).

**Đánh đổi (nhược điểm chung của ATC):**
- Cần **`p` đáng tin** (ước lượng thời gian nấu). `p` sai → Index sai.
- Cần **tune `K`**.
- Khó giải thích cho người không chuyên hơn EDD ("nấu món gần trễ nhất") — nên ta bọc bằng UI advisory + badge lý do (Phần II).

---

## 7. Ví dụ số minh họa (FIFO vs EDD vs ATC)

Trạm Bếp Nóng, `t = 12:30`, 5 món chờ. `w = 1` (bỏ rush để thấy phần lõi). "Còn tới hạn" = `d − t`.

| Món | Gửi `r` | Nấu `p` | Budget | Hạn `d` | `d−t` |
|---|---|---|---|---|---|
| M1 Lẩu riêu | 12:20 | 15 | 30 | 12:50 | 20 |
| M2 Phở tái | 12:22 | 8 | 12 | 12:34 | 4 |
| M3 Gỏi cuốn | 12:24 | 3 | 10 | 12:34 | 4 |
| M4 Cơm chiên | 12:26 | 6 | 15 | 12:41 | 11 |
| M5 Canh chua | 12:28 | 2 | 8 | 12:36 | 6 |

**FIFO** (theo `r`): M1→M2→M3→M4→M5. Cộng dồn thời gian nấu:

| # | Món | Xong sau | Hạn còn | Trễ |
|---|---|---|---|---|
| 1 | M1 (15) | 15 | 20 | 0 |
| 2 | M2 (8) | 23 | 4 | 19 |
| 3 | M3 (3) | 26 | 4 | 22 |
| 4 | M4 (6) | 32 | 11 | 21 |
| 5 | M5 (2) | 34 | 6 | 28 |

→ **Tổng trễ 90', 1 món đúng hẹn.** (Khởi đầu bằng Lẩu 15' → cả hàng kẹt.)

**ATC** (`K=1`, `p̄ = (15+8+3+6+2)/5 = 6.8`, `slack = (d−t) − p`):

| Món | slack | max(slack,0) | `1/p` | `exp(−·/6.8)` | **Index** |
|---|---|---|---|---|---|
| M1 | 5 | 5 | 0.067 | 0.479 | 0.032 |
| M2 | −4 | 0 | 0.125 | 1.000 | 0.125 |
| M3 | 1 | 1 | 0.333 | 0.863 | **0.288** |
| M4 | 5 | 5 | 0.167 | 0.479 | 0.080 |
| M5 | 4 | 4 | 0.500 | 0.555 | 0.278 |

Xếp Index giảm dần → **M3 → M5 → M2 → M4 → M1**:

| # | Món | Xong sau | Hạn còn | Trễ |
|---|---|---|---|---|
| 1 | M3 (3) | 3 | 4 | 0 |
| 2 | M5 (2) | 5 | 6 | 0 |
| 3 | M2 (8) | 13 | 4 | 9 |
| 4 | M4 (6) | 19 | 11 | 8 |
| 5 | M1 (15) | 34 | 20 | 14 |

→ **Tổng trễ 31', 2 món đúng hẹn.**

**EDD** (theo `d`): M2→M3→M5→M4→M1 → **tổng trễ 40', 0 đúng hẹn** (dồn Phở p=8 lên trước vì trùng hạn, làm 2 món tí hon kẹt).

| Chỉ số | FIFO | EDD | **ATC** |
|---|---|---|---|
| Tổng phút trễ | 90 | 40 | **31** |
| Số món đúng hẹn | 1/5 | 0/5 | **2/5** |
| Trễ nặng nhất | 28' | 14' | 14' |

**Đọc bằng lời:** ATC dọn 2 món nhanh & gần hạn trước (Gỏi cuốn, Canh) → xong ngay, 0 trễ; để Lẩu (còn 20' budget) sau cùng. Cùng một hàng đợi, ATC kéo tổng trễ **90 → 31'**.

---

## 8. Giả định của mô hình & giới hạn

Cần nêu rõ để tránh áp dụng sai:

1. **Một máy, tuần tự (single-machine, non-preemptive):** coi mỗi trạm nấu 1 món/lúc, đã bắt đầu thì nấu cho xong. Thực tế bếp có thể nấu song song vài món — v1 chấp nhận đơn giản hoá (ATC dùng để *gợi ý thứ tự*, không ép năng lực song song). Non-preemptive khớp KDS (không huỷ sau khi PROCESSING).
2. **`p` biết trước & tất định:** thực tế `p` là biến ngẫu nhiên; ta thay bằng **median lịch sử** (§12). Sai số → chấp nhận vì đây là advisory.
3. **Job độc lập, không setup phụ thuộc thứ tự:** ATC lõi bỏ qua lợi ích gộp mẻ. Batching (setup-dependent) là **v2** — sẽ chồng lên ATC, không thay.
4. **Snapshot tĩnh mỗi lần tính:** ATC tính lại tại mỗi `t`; không lập lịch toàn cục cho tương lai. Đúng bản chất "dispatching" (quyết định tại thời điểm chọn job kế tiếp).

---

## 9. Độ phức tạp tính toán

- Tính Index cho `n` món: **O(n)** (một phép exp mỗi món).
- Sắp xếp: **O(n log n)**.
- `n` = số món PENDING của một trạm (thường vài–vài chục) → **không đáng kể**, chạy real-time thoải mái.

---

# PHẦN II — ÁP DỤNG VÀO HỆ THỐNG RPOM

## 10. Mục tiêu, phạm vi, nguyên tắc (invariants)

**Mục tiêu:** cung cấp cho đầu bếp danh sách **advisory "nên nấu món nào tiếp"** cho **trạm hiện tại**, xếp hạng bằng Index ATC (Phần I) tính từ dữ liệu vận hành lịch sử.

**Trong phạm vi:** query đọc mới `GetCookSuggestions`; abstraction `ICookTimeEstimator`; component FE "Gợi ý nấu tiếp"; config tham số.

**KHÔNG trong phạm vi (giữ nguyên):** board order-grouped + 2 tầng sort (`compareKitchenQueueOrders`, `buildOrderDisplayBlocks`, `GetKitchenOrders.cs` sort); vòng đời trạng thái; Pin/Rush write; `MarkLateOrderItemsJob`. Reorder tích hợp, Batching, predictive-prep, coursing đa-station → §25.

**Invariants:**

| # | Invariant | Lý do |
|---|---|---|
| I1 | **Read-only** — không ghi DB, không `AuditLog`, không bump version | chỉ gợi ý |
| I2 | **Advisory** — không tự đổi trạng thái/bump | "con người quyết định cuối" |
| I3 | **Additive** — không sửa hàm sort/board cũ | zero-break, giữ baseline A/B |
| I4 | **Per-station** — chỉ món của `currentStaff.KitchenStationId` | KDS đã định tuyến |
| I5 | **Chỉ PENDING, loại return line** | món đang nấu/đã xong/refund không cần gợi ý |
| I6 | **Fallback `p` an toàn** — median → `PrepMinutes` → default | không chia 0/NRE (Phần I §8.2) |
| I7 | **Ổn định** — không reshuffle mỗi 2s | tránh chóng mặt (§19) |

---

## 11. Nguồn dữ liệu & ánh xạ field

Tập ứng viên = **union** 2 nguồn (giống filter `GetKitchenOrders.cs:89-119`):

**(a) Món lẻ — `OrderItem`:**
```
WHERE oi.KitchenStationId == stationId
  AND oi.Status == 'PENDING'
  AND oi.OriginalOrderItemId == null            -- loại return line (I5)
  AND (oi.Order.Status == 'SENT' || 'PROCESSING')
  AND oi.Ticket.Status == 'OPEN'
```

**(b) Thành phần set — `OrderItemDetail`:**
```
WHERE d.KitchenStationId == stationId
  AND d.Status == 'PENDING'
  AND d.OrderItem.OriginalOrderItemId == null
  AND (d.OrderItem.Order.Status == 'SENT' || 'PROCESSING')
  AND d.OrderItem.Ticket.Status == 'OPEN'
```

Ánh xạ đại lượng Phần I → field RPOM:

| Đại lượng (Phần I) | Món lẻ `OrderItem` | Thành phần set `OrderItemDetail` |
|---|---|---|
| `r` | `oi.SentAt` | `d.OrderItem.SentAt` (component không có SentAt riêng — dùng của cha) |
| `ItemId` | `oi.ItemId` | `d.ItemId` |
| `PrepMinutes` | `Item(oi.ItemId).PrepMinutes` | `Item(d.ItemId).PrepMinutes` |
| `p` | `estimator.Get(oi.ItemId)` | `estimator.Get(d.ItemId)` |
| `d` (due) | `oi.SentAt + PrepMinutes` | `d.OrderItem.SentAt + PrepMinutes(component)` |
| `w` | rush/pin → §17 | kế thừa cờ `OrderItem` cha |
| identity | `oi.Id` (`isSetComponent=false`) | `d.Id` (`isSetComponent=true`, parent = `d.OrderItemId`) |

> `Quantity` **không** vào công thức lõi (mỗi dòng = 1 job). Gộp theo Quantity/ItemId = Batching (v2).

---

## 12. Ước lượng `p` — `ICookTimeEstimator` (NEW)

Đây là hiện thực của "`p` = median lịch sử" (Phần I §1, §8.2) — phần "học từ dữ liệu vận hành lịch sử".

**Định nghĩa:** `p(itemId)` = **median** của `cookMinutes = (ReadyAt − StartCookAt)` trên các dòng đã nấu xong (có đủ `StartCookAt` & `ReadyAt`), đúng `ItemId`.

**Fallback chain (I6):**
1. `≥ MinSamples` mẫu hợp lệ trong cửa sổ → `p = median(cookMinutes)`.
2. else → `p = Item.PrepMinutes` (nếu not null).
3. else → `p = kitchen.late_threshold_minutes` (config **dùng chung** với job đánh dấu trễ; mặc định 15). *(Cập nhật 2026-07-24: gộp về một fallback duy nhất toàn hệ thống, bỏ `kitchen.atc.default_prep_minutes`. Mẫu loại refund `OriginalOrderItemId != null`; `window_days` clamp `[1,90]`.)*
4. Luôn **clamp `p ≥ 1.0`** phút.

**Cửa sổ & lọc:** cửa sổ `WindowDays` (default 30); bỏ mẫu `cookMinutes ≤ 0`, null, hoặc `> OutlierCapMinutes` (default 240, loại quên-bấm-Ready); gộp mẫu từ **cả** `OrderItem` và `OrderItemDetail`.

**Interface (Application/Abstraction):**
```csharp
public interface ICookTimeEstimator
{
    double GetMedianMinutes(int itemId);                                   // luôn > 0
    IReadOnlyDictionary<int, double> GetMedianMinutes(IReadOnlyCollection<int> itemIds); // batch, tránh N+1
}
```

**Impl (Infrastructure) `CookTimeEstimator`:** cache kết quả `IMemoryCache` TTL = `RefreshMinutes` (default 10) — vì board poll 2s, **không** tính median mỗi request. Nạp cache bằng 1 query GROUP BY ItemId. (Materialized view + Quartz refresh là tuỳ chọn nâng cấp; v1 dùng cache + query gộp.)

> V1 chỉ theo `ItemId` (không theo station/khung giờ) — daypart/station-specific = v2.

---

## 13. Thuật toán triển khai (pseudocode)

```
Input : stationId, t = now, config
Output: List<Suggestion> (xếp hạng, Top-N)

1. candidates = query (a) ∪ (b)                 // §11: PENDING, non-return, ticket OPEN
2. if empty → return []
3. pMap = estimator.GetMedianMinutes(distinct itemIds)   // §12 (fallback)
4. for each j: j.p = pMap[j.ItemId]; j.due = j.SentAt + PrepMinutes(j.ItemId)
5. pBar = mean(j.p)                              // > 0 (p ≥ 1)
6. for each j:
       slack   = minutes(j.due - t) - j.p
       j.index = (j.w / j.p) * exp( - max(slack,0) / (K * pBar) )   // Phần I §4
7. sort by: isRushed desc, isPinned desc, index desc, SentAt asc     // §17 + tie-break
8. return take(candidates, TopN)
```

---

## 14. Backend — query `GetCookSuggestions` (NEW)

CQRS per-usecase (`Rpom-backend/CLAUDE.md` §2). File: `src/Rpom.Application/Kitchen/GetCookSuggestions/GetCookSuggestions.cs`

```csharp
public static class GetCookSuggestions
{
    public sealed record Query : IQuery<Response>;

    public sealed record Response(
        int KitchenStationId,
        string KitchenStationName,
        IReadOnlyList<Suggestion> Suggestions);

    public sealed record Suggestion(
        int Rank, bool IsSetComponent, long Id, long? ParentOrderItemId,
        long OrderId, long TicketId, string TicketCode, int? TableId, string? TableCode,
        int ItemId, string ItemName, decimal Quantity,
        DateTime SentAt, double EstCookMinutes, double DueInMinutes, double Score,
        bool IsRushed, bool IsLate, IReadOnlyList<string> Reasons);

    internal sealed class Handler(
        IDbContext db, ICurrentStaff currentStaff,
        ICookTimeEstimator estimator, IDateTimeProvider clock, IKitchenAtcOptions options)
        : IQueryHandler<Query, Response>
    {
        public async Task<Result<Response>> Handle(Query request, CancellationToken ct)
        {
            // 1) station guard (giống GetKitchenOrders.cs:78-85) → KitchenStationErrors.NotSelected/NotFound
            // 2) query (a) ∪ (b) → flat record (Id, ItemId, SentAt, PrepMinutes, IsRushed, IsPinned, ...)
            // 3) estimator batch → p; due; slack; index (§13)
            // 4) sort + take(TopN); gán Rank + Reasons
            // 5) Result.Success(new Response(...))
        }
    }
}
```

**Reasons (chỉ để FE render badge, KHÔNG ảnh hưởng thứ hạng ngoài §17):** `LATE` (IsLate || DueInMinutes<0), `NEAR_DUE` (0 ≤ slack ≤ NearDue), `QUICK` (p ≤ Quick), `RUSHED`.
**Permission:** `kds:view`.

---

## 15. Backend — endpoint (NEW)

File: `src/Rpom.Api/Endpoints/Kitchen/GetCookSuggestionsEndpoint.cs`

```csharp
internal sealed class GetCookSuggestionsEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app) =>
        app.MapGet("api/kitchen/cook-suggestions",
                async (ISender sender) => (await sender.Send(new GetCookSuggestions.Query())).MatchOk())
           .RequireAuthorization(Permissions.KdsView)   // = "kds:view"
           .WithTags("Kitchen")
           .WithName("GetCookSuggestions");
}
```
Station lấy từ JWT claim (`currentStaff.KitchenStationId`); không param. Poll cùng scope **`KITCHEN`**.

---

## 16. Response schema

| Field | Type | Ý nghĩa |
|---|---|---|
| `Rank` | int | 1 = nên nấu trước nhất |
| `IsSetComponent` | bool | `OrderItem` vs `OrderItemDetail` |
| `Id` | long | OrderItemId / OrderItemDetailId |
| `ParentOrderItemId` | long? | chỉ component |
| `OrderId` | long | để FE mở đúng card |
| `TicketId`/`TicketCode` | long/string | hiển thị + điều hướng |
| `TableId`/`TableCode` | int?/string? | "Bàn 5" |
| `ItemId`/`ItemName` | int/string | tên món trên chip |
| `Quantity` | decimal | số lượng |
| `SentAt` | DateTime | tie-break + "x phút trước" |
| `EstCookMinutes` | double | `p` đã dùng (transparency) |
| `DueInMinutes` | double | `d − t`; âm = quá hạn |
| `Score` | double | `index` (tooltip/debug) |
| `IsRushed`/`IsLate`/`IsPinned` | bool | badge + override |
| `Reasons` | string[] | nhãn giải thích (`RUSHED`/`PINNED`/`LATE`/`NEAR_DUE`/`QUICK`) |

---

## 17. Overrides: rush / pin / late

- **Rush (`IsRushed`) + Pin (order) = override CỨNG** → nổi lên đầu strip (sort key §13). Thứ tự: **`rush → pin → score → SentAt`** — tức **rush TRÊN pin** (quyết định 2026-07-24). Đây là **NGƯỢC** với board (board = `pin → rush`, xem feature doc §10.5). Có chủ đích: hối là lệnh "nấu ngay" tức thời của thu ngân, pin chỉ là ghim theo dõi. Cả `IsPinned` lẫn `IsRushed` được trả trong response + badge `PINNED`/`RUSHED` để món điểm-thấp-ở-rank-1 tự giải thích.
- **Late** không override cứng; tự nổi qua nhân tử khẩn cấp (slack ≤ 0 → boost, Phần I §4B). Badge `LATE`.
- **`w`** default `1.0`. Hook mở rộng (`RushWeight`, guest-count) chuyển rush sang soft-weight nếu muốn — **v1 giữ hard-override + w=1**.

---

## 18. Configuration

`ConfigCodes` + `ConfigValueSeeder`, đọc qua `IKitchenAtcOptions`:

| Config code | Default | Ý nghĩa |
|---|---|---|
| `kitchen.atc.k` | `2.0` | lookahead K (Phần I §5) |
| `kitchen.atc.top_n` | `5` | số gợi ý |
| `kitchen.atc.estimator.min_samples` | `5` | tối thiểu mẫu dùng median |
| `kitchen.atc.estimator.window_days` | `30` | cửa sổ lịch sử |
| `kitchen.atc.estimator.outlier_cap_minutes` | `240` | bỏ mẫu vượt ngưỡng |
| `kitchen.atc.estimator.refresh_minutes` | `10` | TTL cache estimator |
| `kitchen.atc.near_due_minutes` | `5` | badge NEAR_DUE |
| `kitchen.atc.quick_minutes` | `4` | badge QUICK |
| `kitchen.atc.enabled` | `true` | feature flag (§24) |

Đổi config không cần bump version; nên clear cache estimator khi đổi `window_days`/`min_samples`.

---

## 19. Ổn định hiển thị (anti-flicker) — I7

`Index` phụ thuộc `t`; board poll 2s → tránh strip nhảy loạn:
- **Cadence:** FE poll strip theo **KITCHEN version bump** + tối đa mỗi **30s** (coarse clock), **không** mỗi 2s.
- **Tie-break `SentAt`** cho thứ hạng deterministic giữa các lần tính gần nhau (đủ ổn cho v1). Hysteresis theo `epsilon` Score = tuỳ chọn v1.1.
- **Chỉ PENDING** trong strip (I5) → bấm Start Cook xong món rời strip ngay.

---

## 20. Edge cases

| Case | Xử lý |
|---|---|
| Hàng đợi rỗng | `Suggestions=[]`; FE ẩn strip |
| Chưa chọn trạm | `Result.Failure(KitchenStationErrors.NotSelected)` |
| Món mới chưa có `p` | fallback `PrepMinutes` → default (§12) |
| Tất cả đã trễ (slack ≤ 0) | mọi exp=1 → xếp theo `w/p` (nhanh/quan trọng trước) — hợp lý |
| `PrepMinutes` null & không lịch sử | default 15 |
| Component set | `SentAt` cha + `PrepMinutes` component (§11) |
| Return line | loại (I5) |
| `p̄`=0 | không xảy ra (`p ≥ 1`); guard vẫn clamp |
| Ties Index | tie-break `SentAt` asc |

---

## 21. Frontend — dải "Gợi ý nấu tiếp" (NEW)

**Component:** `src/pages/KitchenPage/CookSuggestionStrip.tsx`. **Vị trí:** đầu `KdsBoard`, trên thanh filter (`KdsBoard.tsx:1147`), full-width, thu gọn được.

**Data:** service `kitchenService.getCookSuggestions()` → `GET /api/kitchen/cook-suggestions`; `registerSyncReloader('KITCHEN', loadSuggestions)` nhịp ≤ 30s (§19); **không** tạo scope mới.

**Render chip (≤ TopN):**
```
[#1] Gỏi cuốn ×2 · Bàn 5 · 6' trước   [LATE] [QUICK]
```
Badge từ `Reasons`. **Bấm chip → mở/scroll tới card `OrderId`** (tái dùng `expandedKeys`+`toggle`, `KdsBoard.tsx:1068`), **không** đổi thứ tự board.

**Ràng buộc (I3):** KHÔNG import/sửa `compareKitchenQueueOrders`, `buildOrderDisplayBlocks`. Strip đọc data riêng; board render y cũ. `!enabled` hoặc rỗng → không render. Error → ẩn im lặng (phụ trợ, không chặn board).

---

## 22. Non-functional

- **Perf:** `n` < vài chục/trạm; O(n log n) + estimator cache. Không đáng kể (Phần I §9).
- **Security:** `kds:view`; station từ JWT, không nhận từ client.
- **Side-effects:** không (I1) — no AuditLog, no version bump, no write transaction.

---

## 23. Testing & Definition of Done

**Unit (`Rpom.Application.Tests`):** Index đúng trên bộ số (đối chiếu Phần I §7 → order M3,M5,M2,M4,M1); fallback `p` (median/PrepMinutes/default/clamp); sort (rush/pin đầu, tie-break SentAt); loại return, chỉ PENDING, đúng station; `p̄` guard; rỗng→[].
**Estimator:** median đúng; loại outlier/≤0/null; cửa sổ; cache TTL.
**Effectiveness (offline replay):** lấy 1 ca lịch sử, chạy FIFO vs ATC cùng chuỗi, xuất bảng metric (đúng hẹn %, tổng trễ, trễ nặng nhất) — dùng chọn `K`.

**DoD:**
- [ ] `ICookTimeEstimator` + impl + cache + config.
- [ ] `GetCookSuggestions` query + endpoint + `kds:view`.
- [ ] Response đủ field §16; Reasons đúng.
- [ ] FE strip: poll KITCHEN ≤30s, click→jump, KHÔNG sửa 2 hàm sort cũ.
- [ ] Config đủ §18; flag `kitchen.atc.enabled`.
- [ ] Unit tests xanh; offline-replay ra số before/after.
- [ ] Cập nhật `docs/07-features/08-kitchen-kds.md` (mục "Cook Suggestion") + `CHANGES.md`.

---

## 24. Rollout / feature flag

`kitchen.atc.enabled` (default true; đặt false ở demo để bật/tắt). Additive (I3) → tắt = strip biến mất, board FIFO nguyên vẹn ⇒ **rollback tức thời**. Cho phép **A/B**: false (baseline) vs true.

---

## 25. Ngoài phạm vi (v2)

- **Cách 1 — reorder tích hợp** (sort card theo roll-up MAX + sort dish theo ATC; sửa `compareKitchenQueueOrders` + `buildOrderDisplayBlocks` + BE).
- **Batching** (gộp `ItemId`, giảm setup 20–50% `[S12][S13]`) — chồng lên ATC.
- **`p` theo station + daypart.**
- **Predictive-prep** `[S5]`; **coursing đa-station** `[S2]`.
- **Soft-weight** rush/guest-count thay hard-override (§17).

---

## 26. Tham chiếu

- So sánh 3 giải pháp + nguồn `[S1]–[S16]`: `2026-07-18-kds-cook-sequencing-research.md` (ATC: `[S10][S11]`; SPT/EDD: `[S6]`).
- Filter/station/sort hiện tại: `GetKitchenOrders.cs:78-156`.
- Sort FE 2 tầng (KHÔNG sửa): `kitchenService.ts:827-843`, `kitchenOrderDisplay.ts:45-49`.
- Late/PrepMinutes nền: `docs/07-features/08-kitchen-kds.md` §10.
- Convention: `Rpom-backend/CLAUDE.md` (§2 CQRS, §3 Endpoint, §6 Permissions, §9 Version).
