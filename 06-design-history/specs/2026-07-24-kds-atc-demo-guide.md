# KDS Cook-Suggestion (ATC) — Demo Guide & Seed Data

**Ngày:** 2026-07-24
**Mục đích:** dữ liệu seed để demo, các kịch bản mong đợi (kèm output thật đã capture), và số liệu chứng minh hiệu quả (offline replay). Dùng làm kịch bản khi trình bày với hội đồng.
**Feature:** xem `2026-07-20-kds-atc-cook-suggestion-spec.md` + `docs/07-features/08-kitchen-kds.md` §15.

---

## 0. Chuẩn bị demo (2 script)

Hai script ở `Rpom-backend/scripts/`. Chạy theo thứ tự:

```bash
# 1) Seed lịch sử — NON-DESTRUCTIVE, an toàn, chạy 1 lần (hoặc bất cứ lúc nào)
docker compose exec -T postgres psql -U postgres -d rpom < scripts/atc_demo_seed.sql

# 2) Dựng màn hình demo — chạy NGAY TRƯỚC khi demo (timing tính theo now())
docker compose exec -T postgres psql -U postgres -d rpom < scripts/atc_demo_scenario.sql

# 3) Restart API để estimator nạp lại cache cook-time (TTL 10')
#    (nếu không restart, chờ ≤10' cache tự hết hạn)
```

**Hoàn tác:**
```sql
DELETE FROM order_items WHERE notes='__ATC_SEED__';   -- xoá lịch sử giả lập
DELETE FROM order_items WHERE notes='__ATC_DEMO__';    -- xoá dòng demo
DELETE FROM kitchen_order_pins WHERE order_id=5 AND kitchen_station_id=1;
UPDATE config_values SET value='5' WHERE code='kitchen.atc.top_n';
-- Junk cũ đã bị Step A cancel — đó là dữ liệu test 15 ngày, để nguyên là đúng.
```

---

## 1. Các loại dữ liệu seed

### 1.1 `PrepMinutes` — backfill theo nhóm món (script 1, Part 1)

Gán cho món đang NULL, giá trị **ngẫu-nhiên-tất-định trong khoảng** (hash theo item id → tản đều trong nhóm). Chỉ gán món có category chính là "món nấu"; **bỏ** nguyên vật liệu và combo container.

| Nhóm | Trạm | Khoảng (phút) | Nhóm | Trạm | Khoảng |
|---|---|---|---|---|---|
| Bia, Nước ngọt | BL | 1–2 | Cơm | BN | 8–13 |
| Cà phê, Trà, Chè, Bánh/Kem | BL | 3–6 | Tôm, Món chiên | BN | 10–16 |
| Cuốn nguội | BL | 4–7 | Nướng/BBQ, Cá & Mực | BN | 12–20 |
| Gỏi & Nộm | BN | 5–9 | Cua & Ghẹ | BN | 15–25 |
| Phở/Bún, Mì, Món chay | BN | 6–12 | Lẩu | BN | 20–30 |

Kết quả: **258/299 món** có PrepMinutes (41 NULL = nguyên liệu + combo). Spread 1–30, trung bình ~9.7.

### 1.2 Cook-time lịch sử (script 1, Part 2)

Với **mọi** món kitchen-routed có PrepMinutes: **7 mẫu** `(ReadyAt − StartCookAt)`, thời lượng = `PrepMinutes × (0.7…1.3)` → **median ≈ PrepMinutes**. Đánh dấu `notes='__ATC_SEED__'`, status DONE (không lên KDS live).

Kết quả: **1806 dòng lịch sử, 258 món có ≥5 mẫu** → nhánh **median** của estimator active toàn menu (không chỉ nhánh fallback PrepMinutes).

### 1.3 Hàng đợi demo (script 2)

Step A cancel junk PENDING cũ (cả `order_items` **lẫn** `order_item_details` set-menu > 1 ngày) để màn hình sạch. Step B chèn dòng demo `notes='__ATC_DEMO__'` timed theo now(). Step C ghim order 5. Step D đặt `top_n=8`.

---

## 2. Kịch bản demo + kết quả mong đợi (output THẬT đã capture)

### 2.1 Trạm BN (Bếp Nóng) — thể hiện `rush > pin > score`

```
GET /api/kitchen/cook-suggestions  (station BN)

#1  Mì xào hải sản      p=8   score=0.125  rush=T  [RUSHED, NEAR_DUE]   ← rush override
#2  Gỏi gà xé phay      p=7   score=0.143  pin=T   [PINNED, LATE]       ← pin override
#3  Bún bò Huế          p=8   score=0.125  pin=T   [PINNED, LATE]       ← pin override
#4  Nộm sứa hoa chuối   p=5   score=0.200          [LATE]               ┐
#5  Gỏi tôm càng        p=5   score=0.200          [NEAR_DUE]           │ xếp thuần
#6  Phở gà              p=6   score=0.167          [LATE]               │ theo score
#7  Cơm gà Hải Nam      p=8   score=0.125          [LATE]               ┘
#8  Lẩu riêu cua        p=28  score=0.036          [NEAR_DUE]           ← món chậm, chìm đáy
    (Lẩu hải sản p30 — gửi SỚM NHẤT 12' trước — bị đẩy KHỎI top-8)
```

**Điểm cần nói khi demo:**
- **Rush thắng score:** Mì xào score chỉ 0.125 nhưng bị "hối" → nhảy #1, vượt cả món score 0.200. Badge `RUSHED` giải thích vì sao.
- **Pin thắng score, nhưng dưới rush:** 2 món ghim (score 0.125–0.143) đứng trên món score 0.200. Badge `PINNED`. Đây là bằng chứng sống của quyết định **rush > pin** (ngược board — xem §10.5).
- **Học từ lịch sử:** món nhanh (Nộm p5) nổi trên món chậm.
- **FIFO sẽ sai:** Lẩu hải sản gửi sớm nhất (12') → FIFO nấu #1. ATC biết nó còn 30' budget nên đẩy xuống, thậm chí ra khỏi top-8. **Đây là điểm khác biệt cốt lõi với hàng đợi cũ.**

### 2.2 Trạm BL (Bếp Lạnh) — trạm nhanh

```
#1  Sprite lon          p=1   score=1.000  [LATE, QUICK]
#2  Bia Sapporo         p=1   score=1.000  [LATE, QUICK]
#3  Bia Saigon Special  p=2   score=0.500  [LATE, QUICK]
```

**Điểm cần nói:** cùng thuật toán, trạm đồ uống ra score cao (p nhỏ → 1/p lớn), tất cả `QUICK`. So với BN (score 0.03–0.2), thấy rõ ATC **phân biệt theo thời gian nấu thật** thay vì mọi món như nhau.

---

## 3. Chứng minh hiệu quả bằng số — Offline Replay

Harness: `tests/Rpom.Application.Tests/Kitchen/AtcReplayHarness.cs`. Chạy **một ca** (12 món, 1 trạm) qua 4 chính sách, cùng thời gian nấu — chỉ khác thứ tự chọn món. Thứ tự ATC do **chính `CookSuggestionScorer` production** quyết (không phải reimplement).

```bash
dotnet test --filter "FullyQualifiedName~AtcReplayHarness" --logger "console;verbosity=detailed"
```

**Kết quả (ca tải vừa):**

| Chính sách | Tổng phút trễ | Đúng hẹn | Trễ nặng nhất |
|---|---|---|---|
| FIFO (cũ) | 120.0 | 1/12 | 17.0 |
| SPT | 74.0 | 7/12 | 40.0 |
| EDD | 102.0 | 1/12 | 15.0 |
| **ATC (chọn)** | **71.0** | 6/12 | 40.0 |

**Đọc kết quả (trung thực):**
- **ATC có tổng trễ thấp nhất** trong cả 4 → thắng FIFO **120 → 71 phút (−41%)**, thắng cả SPT (74) và EDD (102). Đúng lý thuyết: ATC tối ưu *weighted tardiness*.
- ATC **không** thắng mọi chỉ số: EDD giỏi nhất "trễ nặng nhất" (15'), SPT nhiều "đúng hẹn" nhất (7/12). ATC **cân bằng** — đây là điểm bán hàng, và việc nói ra cả điểm yếu chứng tỏ không cherry-pick.
- Nếu hội đồng hỏi "khi nào ATC = FIFO/SPT?": khi ca **quá tải** (mọi món chắc chắn trễ) thì số hạng đúng-hẹn bão hoà, ATC suy về SPT. Ca tải vừa mới là lúc ATC toả sáng.

---

## 4. Kịch bản trình bày (walkthrough gợi ý)

1. **Mở màn:** "Hàng đợi bếp cũ xếp theo giờ gửi (FIFO) + để đầu bếp tự quyết. Món gửi sớm nấu trước, kể cả khi nó không gấp."
2. **Chạy replay** (§3) → chiếu bảng số. "Cùng một ca, chỉ đổi thứ tự chọn món: FIFO trễ 120 phút, thuật toán của em 71 phút — giảm 41%."
3. **Mở KDS trạm BN** (đã seed §2.1): "Đây là gợi ý real-time. Món bị hối lên đầu (badge Hối), món ghim kế tiếp (badge Ghim), rồi mới tới xếp theo độ ưu tiên tính từ dữ liệu."
4. **Chỉ Lẩu:** "Món lẩu gửi sớm nhất — FIFO sẽ nấu đầu tiên — nhưng thuật toán biết nó còn nhiều thời gian nên đẩy xuống cuối, nhường món sắp trễ."
5. **Chỉ badge:** "Con người vẫn quyết: đây chỉ là gợi ý, đầu bếp bấm nút nấu. Hối/ghim là quyền của người, thuật toán tôn trọng."
6. **Nguồn dữ liệu:** "p = thời gian nấu học từ lịch sử `ReadyAt − StartCookAt` của chính món đó; hạn = giờ gửi + thời gian nấu chuẩn của món."

---

## 5. Caveat (nên chủ động nói)

- **Cần dữ liệu:** không có `PrepMinutes` và không có ≥5 mẫu lịch sử → ATC suy về FIFO. Seed script lo phần này cho demo; thực tế cần vận hành tích luỹ hoặc nhập `PrepMinutes` (đã bắt buộc khi tạo/sửa món).
- **Ca quá tải → ATC ≈ SPT** (mọi món đã trễ). Muốn demo thấy chiều "đúng hạn", dùng ca tải vừa (replay §3 đã chọn sẵn) hoặc order còn hạn.
- **Cache 10':** đổi `PrepMinutes`/thêm lịch sử không phản ánh ngay — restart API hoặc chờ TTL.
- Số replay là **ca đại diện** (synthetic, có kiểm soát) để cô lập tác dụng của chính sách; không phải trung bình toàn hệ thống.
