# Kịch bản Demo — ATC Cook Suggestion

## Tổng quan

Kịch bản mô phỏng **giờ cao điểm trưa** tại nhà hàng RPOM với 10 bàn order gần đồng thời, tổng cộng 100 món PENDING chờ nấu ở Bếp Nóng (82 món) và Bếp Lạnh (18 món). Thuật toán ATC sẽ gợi ý **top 10 món nên nấu tiếp**, xếp hạng theo công thức composite cân bằng giữa thời gian nấu, hạn phải xong, và độ ưu tiên.

---

## Cách chạy demo

```bash
# 1. Seed data (chạy 1 lần)
docker exec -i rpom-postgres psql -U postgres -d rpom < scripts/seed-atc-demo-large.sql

# 2. Gọi API (login kitchen02/123, chọn bếp BN)
# GET /api/kitchen/cook-suggestions

# 3. Cleanup sau demo
docker exec -i rpom-postgres psql -U postgres -d rpom < scripts/cleanup-atc-demo.sql
```

---

## Phần 1: Data lịch sử (để CookTimeEstimator tính median p)

### Mục đích

CookTimeEstimator cần mẫu lịch sử (`ReadyAt - StartCookAt`) để tính **thời gian nấu thực tế** (median) cho từng món. Script seed 9 đơn cũ đã DONE, mỗi đơn có 3-5 món, trải 3 mốc thời gian (3 ngày, 2 ngày, 1 ngày trước).

### Bảng mẫu lịch sử

| Item | PrepMinutes (cấu hình) | Median lịch sử (ước tính) | Số mẫu |
|---|---|---|---|
| Gỏi gà bắp cải (id=1) | 5' | ~5 phút | 2 mẫu |
| Chả giò rế (id=13) | 8' | ~7.5 phút | 2 mẫu |
| Bánh tôm chiên (id=22) | 8' | ~8 phút | 2 mẫu |
| Gỏi tôm càng (id=10) | 5' | ~5 phút | 2 mẫu |
| Ba chỉ heo nướng (id=101) | 20' | ~19.5 phút | 2 mẫu |
| Bạch tuộc nướng (id=110) | 20' | ~19 phút | 2 mẫu |
| Bún bò Huế (id=62) | 12' | ~12 phút | 2 mẫu |
| Cơm tấm sườn nướng (id=39) | 15' | ~15 phút | 1 mẫu |
| Sườn nướng BBQ (id=103) | 20' | ~20 phút | 1 mẫu |
| Gỏi gà xé phay (id=12) | 5' | ~5 phút | 2 mẫu |
| Mì xào bò (id=75) | 10' | ~10 phút | 1 mẫu |
| Tôm chiên xù (id=18) | 8' | ~8 phút | 1 mẫu |
| Phở bò tái (id=57) | 12' | ~12 phút | 1 mẫu |
| Gà nướng muối ớt (id=104) | 20' | ~20 phút | 1 mẫu |
| Nộm sứa hoa chuối (id=5) | 5' | ~5 phút | 1 mẫu |

**Fallback chain:** Median ≥ 5 mẫu → `Item.PrepMinutes` → Default 15' → Clamp ≥ 1'.

Vì số mẫu < 5, estimator sẽ dùng `PrepMinutes` làm $p$.

---

## Phần 2: Data live — 10 bàn, 100 món PENDING

### Bảng tổng hợp

| Ticket | Bàn | Khu | Khách | Đợt 1 gửi | Đợt 2 gửi | Số món BN | Số món BL |
|---|---|---|---|---|---|---|---|
| LIVE-001 | T01 | Sảnh chính | 4 | 8 phút trước | 4 phút trước | 8 | 2 |
| LIVE-002 | T02 | Sảnh chính | 2 | 7 phút trước | 3 phút trước | 8 | 2 |
| LIVE-003 | T03 | Sảnh chính | 6 | 6 phút trước | 2 phút trước | 8 | 2 |
| LIVE-004 | VIP1 | Khu VIP | 8 | 10 phút trước | 3 phút trước | 8 | 2 |
| LIVE-005 | VIP2 | Khu VIP | 4 | 5 phút trước | 2 phút trước | 8 | 2 |
| LIVE-006 | T01 | Sảnh chính | 3 | 4 phút trước | 2 phút trước | 8 | 2 |
| LIVE-007 | T02 | Sảnh chính | 2 | 3 phút trước | 1 phút trước | 8 | 2 |
| LIVE-008 | T03 | Sảnh chính | 5 | 3 phút trước | 1 phút trước | 8 | 2 |
| LIVE-009 | VIP1 | Khu VIP | 4 | 2 phút trước | 1 phút trước | 8 | 2 |
| LIVE-010 | VIP2 | Khu VIP | 3 | 1 phút trước | 30 giây trước | 8 | 2 |

**Tổng:** 20 orders, 100 items (82 BN + 18 BL).

### Phân bổ món theo prep time (Bếp Nóng)

| Prep band | Số lượng | Ví dụ món |
|---|---|---|
| 5 phút (nhanh) | 19 | Gỏi gà, Gỏi tôm càng, Nộm sứa... |
| 8 phút (TB) | 20 | Chả giò, Khoai tây chiên, Gà popcorn... |
| 10-12 phút (TB-dài) | 17 | Mì xào bò, Phở bò tái, Bún riêu... |
| 15 phút (dài) | 14 | Cơm tấm sườn, Tôm hấp bia, Cá kho tộ... |
| 20 phút (rất dài) | 12 | Ba chỉ nướng, Bạch tuộc nướng, Bò nướng tảng... |

### Đặc điểm đặc biệt

| Feature | Chi tiết |
|---|---|
| **1 item RUSHED** | Gỏi gà xé phay (id=12) ở VIP1, `is_rushed=true` |
| **Không pin** | Không order nào được ghim — ATC ranking tự nhiên |
| **top_n = 10** | Gợi ý 10 món thay vì 5 |

---

## Phần 3: Kết quả ATC mong đợi

### Top 10 gợi ý (ước tính)

| Rank | Món | Bàn | Prep | Due | Lý do xếp hạng |
|---|---|---|---|---|---|
| #1 | Gỏi gà xé phay | VIP1 | 5' | Quá hạn | 🔴 **RUSHED** — override tuyệt đối |
| #2 | Gỏi gà bắp cải | T01 | 5' | Quá hạn | $1/p$ cao + slack ≤ 0 → urgency tối đa |
| #3 | Gỏi tôm càng | T02 | 5' | Quá hạn | $1/p$ cao + slack ≤ 0 |
| #4 | Gỏi đu đủ tôm thịt | T03 | 5' | Quá hạn | $1/p$ cao + slack ≤ 0 |
| #5 | Gỏi cá trích | VIP2 | 5' | Quá hạn | $1/p$ cao + slack ≤ 0 |
| #6 | Gỏi tôm càng | VIP1 | 5' | Quá hạn | $1/p$ cao + slack ≤ 0 |
| #7 | Gỏi ngó sen tôm thịt | T01 | 5' | Sắp hạn | $1/p$ cao + slack ≈ 0 |
| #8 | Nộm rau muống tai heo | T01 | 5' | Sắp hạn | $1/p$ cao + slack ≈ 0 |
| #9 | Gỏi xoài khô bò | T02 | 5' | Sắp hạn | $1/p$ cao + slack ≈ 0 |
| #10 | Gỏi mực chua cay | VIP1 | 5' | Sắp hạn | $1/p$ cao + slack ≈ 0 |

### Tại sao toàn món 5 phút?

Đây là **hành vi đúng** của ATC:

$$\text{Index} = \frac{1}{p} \times \exp\!\left(-\frac{\max(\text{slack}, 0)}{K \cdot \bar{p}}\right)$$

- Món 5 phút: $1/p = 0.200$ (rất cao)
- Món 20 phút: $1/p = 0.050$ (rất thấp)

→ ATC ưu tiên **giải phóng bếp nhanh** bằng cách nấu 5 món 5 phút (tổng 25 phút) thay vì 1 món 20 phút (chiếm bếp 20 phút, 4 món sau đều trễ).

**Đây chính là triết lý ATC:** "dọn nhanh trước, để chậm sau" — tối ưu **tổng** trễ, không phải từng món.

---

## Phần 4: Cách trình bày cho giáo viên

### Bước 1: Giải thích bài toán

"Bếp có 100 món chờ nấu, đầu bếp nấu tuần tự. Câu hỏi: nấu món nào tiếp? Hiện tại xếp FIFO (ai gửi trước nấu trước) — món nấu 20 phút gửi đầu tiên chặn cả hàng."

### Bước 2: Giới thiệu ATC

"ATC là composite rule trộn 3 tín hiệu: thời gian nấu ($p$), hạn phải xong ($d$), trọng số ($w$) vào 1 chỉ số. Tự chuyển chế độ: lúc rảnh → SPT (nhanh trước), lúc gần hạn → EDD (cứu trễ)."

### Bước 3: Demo API

Gọi `GET /api/kitchen/cook-suggestions`, chỉ vào kết quả:

- **#1 RUSHED**: "Thu ngân hối bếp → override lên đầu, ATC không cần tính"
- **#2-6 LATE**: "Món 5 phút đã quá hạn → urgency tối đa, nấu trước để giải phóng bếp"
- **#7-10 NEAR_DUE**: "Món 5 phút sắp tới hạn → nấu ngay sau món trễ"
- **Món 20 phút xếp cuối**: "$1/p = 0.05$ rất thấp → ATC không dồn lực cứu món chậm, ưu tiên dọn 4 món 5 phút trước"

### Bước 4: So sánh FIFO vs ATC

"FIFO: Ba chỉ heo nướng (20') nấu đầu → 9 món sau đều trễ. ATC: 5 món 5 phút nấu trước (tổng 25 phút) → giải phóng bếp nhanh, giảm tổng trễ."

### Bước 5: Nêu tính chất

1. **Tự chuyển chế độ**: tải nhẹ → SPT, tải nặng → EDD
2. **Không hy sinh nhiều để cứu 1**: món doomed bị kéo Index xuống
3. **Mượt & ổn định**: hàm exp liên tục, không nhảy đột ngột
4. **Read-only, advisory**: con người quyết định cuối

---

## Phần 5: Cleanup

```bash
docker exec -i rpom-postgres psql -U postgres -d rpom < scripts/cleanup-atc-demo.sql
```

Script xóa sạch data demo (tickets ≥ 1001, orders ≥ 2001, order_items ≥ 3001), reset sequences, không đụng data gốc.

---

## Tham chiếu

| Tài liệu | Nội dung |
|---|---|
| `docs/06-design-history/specs/2026-07-20-kds-atc-cook-suggestion-spec.md` | Spec đầy đủ: Phần I (concept) + Phần II (implementation) |
| `docs/06-design-history/specs/2026-07-18-kds-cook-sequencing-research.md` | Nghiên cứu 16 nguồn + so sánh 3 giải pháp |
| `Rpom-backend/src/Rpom.Application/Kitchen/CookSuggestions/CookSuggestionScorer.cs` | Code thuật toán ATC |
| `Rpom-backend/src/Rpom.Application/Kitchen/CookSuggestions/GetCookSuggestions.cs` | Handler query |
| `Rpom-backend/src/Rpom.Infrastructure/Kitchen/CookTimeEstimator.cs` | Estimator median cook time |
| `Rpom-backend/tests/Rpom.Application.Tests/Kitchen/AtcReplayHarness.cs` | Replay harness so sánh 4 policy |
| `atc-presentation.html` | Slide thuyết trình (16 slide) |
