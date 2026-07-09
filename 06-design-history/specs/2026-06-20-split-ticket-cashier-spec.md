# Split Ticket — Cashier FE Spec (+ BE Preview Endpoint)

> **Status:** ✅ Implemented — feature present in source code (verified 2026-07-03). Dated design record; source code is the current truth.

**Version:** v1
**Date:** 2026-06-20
**Scope:** Màn hình Tách hoá đơn (NextCashier) — chọn món + số lượng tách sang phiếu đích (có sẵn hoặc mở mới trên bàn), preview tiền real-time, commit qua API.
**Related:**
- Backend đã có: `src/Rpom.Application/Cashier/SplitTicket/SplitTicket.cs`, `POST /api/cashier/tickets/split`.
- `RPOM_Business_Flows.md` §E4 (Split Bill).
- Money rules: `CLAUDE.md §12` (FE **không** tính tiền, server tính qua `Money.Round`).

---

## 1. Mục tiêu & nguyên tắc

Cho phép cashier tách các món đã gửi bếp từ **phiếu nguồn** sang **phiếu đích** (cùng khu vực), để khách thanh toán riêng. Giao diện 2 cột giống POS truyền thống.

**3 nguyên tắc chốt (đã brainstorm):**

1. **Stage-then-commit.** FE chỉ thao tác số lượng trên client. **Không** mutate DB cho tới khi bấm **Xác nhận** → gọi `POST /api/cashier/tickets/split` **một lần** với toàn bộ danh sách món. Bỏ ngang (Quay về / Làm lại) → DB không đổi.
2. **FE không tính tiền.** Mọi con số tiền lấy từ server. Tổng "sau khi tách" hiển thị live qua **endpoint preview dry-run** (mục §7); số cuối cùng lấy từ response của `/split` sau commit.
3. **1 phiếu đích / phiên.** Mỗi lần tách chỉ nhắm 1 phiếu đích. Muốn tách sang phiếu khác → làm phiên tách mới.

**Permission:** `ticket:split` (`Permissions.TicketSplit`). FE chỉ hiện nút Tách khi user có quyền này.

---

## 2. Tiền đề (preconditions) để mở màn Split

Vào từ màn **Bill Detail của phiếu nguồn** (`GET /api/cashier/tickets/{sourceId}`). Nút **"Tách hoá đơn"** chỉ enable khi:

- `Info.Status == "OPEN"`
- `Info.PaidAmount == 0` → nếu > 0: disable + tooltip *"Hoá đơn đã có thanh toán, không thể tách"* (BE chặn bằng `Ticket.SplitSourcePaid`).
- Không có payment PENDING (FE biết qua `Payment` section / `HasPendingPayment`).

Phiếu nguồn này = **source** của cả phiên.

---

## 3. Luồng chọn đích (table → ticket)

Sau khi bấm "Tách hoá đơn":

```
[Bill Detail nguồn] --(Tách)--> [Chọn BÀN đích]  (Floor Plan, lọc cùng AreaId nguồn)
        │
        │  GET /api/cashier/tables/{tableId}/tickets  → đếm phiếu OPEN trên bàn
        │
        ├─ 0 phiếu OPEN ────────────────────────────────┐
        │     → mode "Phiếu mới"                          │
        │                                                 │
        ├─ đúng 1 phiếu OPEN ────────────────────────────┤──> [Màn 2-pane editor]
        │     → mode "Phiếu có sẵn" (auto chọn phiếu đó)  │
        │                                                 │
        └─ ≥2 phiếu OPEN ──> [Chọn 1 phiếu từ list] ──────┘
              → mode "Phiếu có sẵn"
```

### 3.1 Chọn bàn đích
- Hiển thị Floor Plan (`GET /api/cashier/floor-plan`).
- **Chỉ cho chọn bàn cùng `AreaId`** với phiếu nguồn (khác area BE trả `SplitDifferentArea`). FE disable/ẩn bàn khác area.
- Bàn đang bị NV khác giữ lock → khi chọn hiện cảnh báo (BE sẽ trả `TableLock.HeldByOther` lúc commit nếu vẫn cố).
- Được chọn **cùng bàn với nguồn** miễn là phiếu đích khác phiếu nguồn (BE chỉ chặn cùng `ticketId` bằng `SplitSameTicket`).

### 3.2 Logic theo số phiếu trên bàn (dùng `GetTicketsOnTable.Tickets`)
> **Luôn loại `sourceTicketId` khỏi danh sách** trước khi đếm (tránh tự chọn chính phiếu nguồn → `SplitSameTicket`). `n` dưới đây = số phiếu OPEN còn lại **sau khi loại nguồn**.
- **`n == 0`** → mode **Phiếu mới**: vào editor luôn, pane phải rỗng (header "Phiếu mới", chưa có mã). Commit gửi `destinationTableId`.
- **`n == 1`** → mode **Phiếu có sẵn**: auto chọn phiếu đó, load chi tiết `GET /api/cashier/tickets/{ticketId}` đổ vào pane phải. Commit gửi `destinationTicketId`.
- **`n >= 2`** → hiện danh sách phiếu (mã, tên khách/waiter, số món, tổng tiền — từ `TicketDto`) cho cashier chọn 1 → rồi vào editor như mode "Phiếu có sẵn".

### 3.3 Nút "+" (xanh, giữa trên cùng của editor)
- Ở mode **Phiếu có sẵn**, nút "+" cho phép **chuyển sang mở phiếu mới trên cùng bàn** làm đích thay vì đẩy vào phiếu có sẵn → đổi payload từ `destinationTicketId` sang `destinationTableId`. Pane phải reset về rỗng.
- Vòng tròn cạnh "+" hiển thị **mã/số bàn đích** (nhãn nhận diện).

---

## 4. Màn editor 2-pane — layout & data binding

```
┌─ Phiếu GỐC  [bàn]  {sourceCode} ───────────────┐ [bàn][+] ┌─ Phiếu ĐÍCH [tên] {destCode|"Phiếu mới"} ─┐
│ SL │ Tên hàng │ ĐVT │  SL tách   │ Giảm │ Đơn giá │        │ Tên hàng │ ĐVT │ SL │ Đơn giá          │
│  1 │ Thịt kho │ Phần│ [-] 0 [+]  │  0   │  25K    │        │ Gỏi cá   │ Phần│ 1  │ 25K              │
│ ...các dòng OrderItem của nguồn...             │        │ ...(món sẵn có đích) + (món staged)...   │
├────────────────────────────────────────────────┼──────────┼──────────────────────────────────────────┤
│ Tổng (nguồn sau tách)        {từ preview}       │          │ Tổng (đích sau nhận)   {từ preview}      │
└────────────────────────────────[ Xác nhận ][ Làm lại ][ Tách hết ][ Quay về ]──────────────────────────┘
```

### 4.1 Pane trái (Phiếu gốc) — nguồn dữ liệu
`GET /api/cashier/tickets/{sourceId}` → `OrderedItems[].Items` (mỗi dòng = `OrderedItem`). Mỗi row map:

| Cột UI | Field | Ghi chú |
|---|---|---|
| SL | `Quantity` | Số lượng hiện có ("tồn") của dòng |
| Tên hàng | `ItemName` (+ `Components` modifier) | |
| ĐVT | `UomName` | |
| SL tách | client state `splitQty ∈ [0, Quantity]` | stepper [-]/[+] |
| Giảm | số tiền giảm của dòng — **từ server, FE không tự tính** | `GetTicketDetails.OrderedItem` hiện **chưa** expose field này → BE bổ sung `TotalDiscountAmount` (= line + ticket discount, 1-cấp) vào `OrderedItem` (đã có sẵn trên entity `OrderItem:63`). Nếu chưa có thì cột hiển thị "0". |
| Đơn giá | `DisplayPrice` | hiển thị, không dùng để tính tổng |
| (ẩn) | `OrderItemId` | dùng cho payload |
| (ẩn) | `Status` | badge màu + filter |
| (ẩn) | `OriginalOrderItemId` | nhận biết dòng refund |

**Dòng KHÔNG tách được — FE disable stepper (giữ hiển thị, không cho chỉnh):**
- `Status == "CANCELLED"` (BE: `SplitItemInvalid`).
- `Quantity <= 0` — dòng refund âm (`OriginalOrderItemId != null`, qty âm) (BE: `SplitItemInvalid`).

> Các status PENDING/PROCESSING/READY/DONE đều tách được (xem §10). Hiển thị badge màu theo convention F8: PENDING xám · PROCESSING cam · READY xanh dương · DONE xanh lá.

### 4.2 Pane phải (Phiếu đích)
- **Mode Phiếu có sẵn:** load `GET /api/cashier/tickets/{destId}` → render `OrderedItems[].Items` của đích (read-only, màu thường).
- **Mode Phiếu mới:** bắt đầu rỗng.
- **Phủ lên trên:** các dòng **staged** = mỗi dòng nguồn có `splitQty > 0` hiển thị `ItemName × splitQty` (highlight vàng như ảnh). Đây là client-render, chưa persist.

### 4.3 Tổng 2 pane
- **KHÔNG client-math.** Lấy từ endpoint preview (§7): `sourceTotalAmount`, `destinationTotalAmount`.
- Khi `splitQty` toàn bộ = 0 (chưa stage gì): hiển thị tổng hiện tại của 2 phiếu (từ `GetTicketDetails.Info.TotalAmount`), preview chưa cần gọi.

---

## 5. Tương tác (footer + stepper)

| Control | Hành vi |
|---|---|
| **[-] / [+]** (mỗi dòng nguồn) | Tăng/giảm `splitQty` trong `[0, Quantity]`. Đổi tức thì: re-render dòng staged ở pane phải + **debounce gọi preview** (§7) cập nhật tổng 2 bên. |
| **Xác nhận** | Validate client → `POST /api/cashier/tickets/split` 1 lần. 200 → refresh + thoát (§8). Disable nút khi tổng `splitQty == 0`. |
| **Làm lại** | Reset mọi `splitQty = 0`, clear dòng staged. Không gọi API. Tổng về trạng thái ban đầu. |
| **Tách hết** | Set `splitQty = Quantity` cho **mọi dòng hợp lệ** (không Cancelled, qty > 0). Cho phép phiếu gốc rỗng sau tách. Vẫn phải bấm Xác nhận để commit. |
| **Quay về** | Thoát màn, không gọi API, DB không đổi. Nếu có `splitQty > 0` chưa commit → confirm "Bỏ thay đổi?". |

**Không còn nút "Tách" riêng** — stepper [-]/[+] trực tiếp là thao tác stage.

---

## 6. Submit — mapping sang `POST /api/cashier/tickets/split`

### Request body
```jsonc
{
  "sourceTicketId": 123,            // phiếu nguồn
  "destinationTicketId": 456,       // mode "Phiếu có sẵn" (null nếu mode mới)
  "destinationTableId": null,       // mode "Phiếu mới" (null nếu mode có sẵn)
  "guestCount": 2,                  // chỉ mode "Phiếu mới" (optional, default 1)
  "items": [                        // chỉ các dòng splitQty > 0
    { "orderItemId": 99,  "quantity": 2 },
    { "orderItemId": 101, "quantity": 1 }
  ]
}
```
- **Đúng 1 trong** `destinationTicketId` / `destinationTableId` (cả hai hoặc không có → `SplitDestinationInvalid`).
- `items[]` không trùng `orderItemId`; mỗi `quantity > 0` và `≤ Quantity` của dòng.

### Response (200)
```jsonc
{
  "sourceTicketId": 123,
  "destinationTicketId": 456,
  "destinationTicketCode": "TK-20260620-456",
  "destinationCreated": true,        // true nếu vừa mở phiếu đích mới
  "movedItemCount": 2,
  "sourceTotalAmount": 25000,        // SỐ THẬT sau tách
  "destinationTotalAmount": 234511785
}
```

### Sau 200
- Toast: *"Đã tách {movedItemCount} món sang {destinationTicketCode}"* (+ *"(phiếu mới)"* nếu `destinationCreated`).
- Refresh: Bill Detail cả 2 phiếu + Floor Plan (BE đã bump `FLOOR_PLAN` → polling tự bắt). Thoát về Bill Detail nguồn hoặc Floor Plan.

---

## 7. BE work bắt buộc — Endpoint Preview (dry-run)

FE cần tổng "sau khi tách" chính xác mà **không** mutate DB. Thêm 1 slice BE.

### 7.1 Endpoint
```
POST /api/cashier/tickets/split/preview
Body: y hệt SplitTicket request (sourceTicketId, destinationTicketId?, destinationTableId?, guestCount?, items[])
Perm: ticket:split
```

### 7.2 Response (shape THẬT — đã build)
```jsonc
{
  "sourceTotalAmount": 25000,         // tổng phiếu nguồn SAU khi tách
  "destinationTotalAmount": 234511785, // tổng phiếu đích SAU khi nhận
  "movedItemCount": 1                  // số dòng được tách (theo payload)
}
```
> **Không** trả line-level (`sourceLines`/`destinationLines`). Theo design đã chốt, FE tự render dòng (tên + SL + đơn giá snapshot có sẵn từ `GetTicketDetails`); server chỉ cung cấp 2 **tổng** vì đó là thứ FE không tự tính được (VAT/SC/discount re-derive). Nếu sau này cần "thành tiền sau giảm" từng dòng ở pane, mở rộng response — hiện chưa cần.

### 7.3 Cách triển khai — dry-run rollback (KHÔNG temp table)
- Tạo `SplitTicketPreview` command + handler **dùng lại y hệt** logic của `SplitTicket.Handler` + `TicketRecomputeService` để số preview == số commit tuyệt đối.
- Chạy toàn bộ trong **1 transaction**; cuối cùng **ROLLBACK** (không commit) → không persist gì.
- **Guardrails (bắt buộc):**
  - **Không** gọi `versionService.BumpAsync`.
  - **Không** ghi `AuditLog`.
  - **Không** đẩy domain event / outbox.
  - Validate giống `/split` (trả cùng error code) để FE biết payload hợp lệ chưa.
  - Chỉ đọc 2 tổng (+ line totals) ra rồi rollback.
- **Lưu ý:** dry-run vẫn chạy INSERT/UPDATE trong transaction → giữ write-lock ngắn trên 2 ticket; với debounce FE thì chấp nhận được.
- **Cân nhắc transaction pipeline:** `TransactionPipelineBehavior` tự bọc transaction cho mọi Command. Preview command cần **tự quản transaction + rollback** (không để pipeline commit). Hoặc đánh dấu command này để pipeline bỏ qua auto-commit. (Quyết định kỹ thuật ở stage implement plan.)

### 7.4 FE gọi preview
- Debounce **~300ms** sau khi ngừng nhấn [-]/[+].
- Nếu payload chưa hợp lệ (vd `splitQty` toàn 0, hoặc chưa chọn đích) → **không** gọi, hiển thị tổng gốc.
- Preview trả lỗi (vd `SplitQuantityExceeds`) → hiển thị inline cảnh báo tại dòng, không chặn cứng (cashier vẫn chỉnh tiếp).

---

## 8. Error handling — map error code → message

Áp cho cả `/split` (commit) và `/split/preview`.

| Error code | HTTP | Message gợi ý (VI) |
|---|---|---|
| `Ticket.SplitSourcePaid` | 409 | Hoá đơn nguồn đã thanh toán, không thể tách |
| `Payment.PendingPaymentExists` | 409 | Còn giao dịch chờ xác nhận — xử lý xong mới tách được |
| `Ticket.NoOpenCashDrawer` | 409 | Quầy chưa mở ca, vui lòng mở ca tiền mặt |
| `TableLock.HeldByOther` | 409 | Bàn đích đang được {tên NV} thao tác |
| `Ticket.SplitDifferentArea` | 409 | Chỉ tách được trong cùng khu vực |
| `Ticket.SplitQuantityExceeds` | 409 | Số lượng tách vượt quá số món hiện có |
| `Ticket.SplitItemInvalid` | 409/400 | Có món không hợp lệ để tách (đã huỷ / không thuộc phiếu / trùng) |
| `Ticket.SplitDestinationInvalid` | 400 | Phải chọn đúng 1 đích: phiếu có sẵn hoặc bàn mới |
| `Ticket.SplitSameTicket` | 400 | Phiếu đích phải khác phiếu nguồn |
| `Ticket.SplitNoItems` | 400 | Chọn ít nhất 1 món để tách |
| `Ticket.NotOpen` | 409 | Hoá đơn không ở trạng thái mở |
| `Ticket.NotFound` / `Table.NotFound` | 404 | Không tìm thấy hoá đơn / bàn |

---

## 9. State machine màn hình

```
[Bill Detail nguồn] --(Tách, nếu OPEN & PaidAmount=0)-->
[Chọn bàn đích (cùng area)] -->
   ├─ 0 phiếu  → mode Phiếu mới ─────────────┐
   ├─ 1 phiếu  → mode Phiếu có sẵn ──────────┤--> [Editor 2-pane]
   └─ ≥2 phiếu → [Chọn phiếu] → có sẵn ───────┘
        │
[Editor] -- [-]/[+] đổi splitQty --(debounce)--> POST /split/preview → cập nhật tổng
        │
        ├─ Làm lại  → reset splitQty=0
        ├─ Tách hết → splitQty=Quantity mọi dòng hợp lệ
        ├─ "+"      → đổi đích sang "Phiếu mới" trên bàn
        ├─ Quay về  → confirm nếu có staged → thoát (DB không đổi)
        └─ Xác nhận → POST /split
                ├─ 200 → toast + refresh 2 phiếu + floor plan → thoát
                └─ 4xx → hiển thị lỗi (§8), giữ nguyên lựa chọn
```

---

## 10. Edge cases & quy tắc

- **Tách hết → phiếu gốc rỗng:** cho phép. Sau commit phiếu gốc OPEN, Tổng=0. Cashier tự Huỷ phiếu gốc sau nếu muốn (không auto-cancel). *(Gợi ý UX: nếu mục đích là gộp toàn bộ thì nên dùng Merge thay vì Tách hết — có thể nhắc nhẹ, không chặn.)*
- **Món giữ nguyên trạng thái bếp:** PENDING/PROCESSING/READY/DONE đều tách; trạng thái không reset (BE copy `Status` + `SentAt/StartCookAt/ReadyAt/DoneAt`).
- **Tách một phần (`splitQty < Quantity`):** BE giảm dòng nguồn, tạo dòng mới ở đích (copy cả modifier/`OrderItemDetails`). FE chỉ cần gửi `quantity`.
- **Tách toàn bộ dòng (`splitQty == Quantity`):** BE re-parent nguyên dòng. (Không có case `> Quantity` — đã chặn validation.)
- **Discount:** do percent-engine BE re-derive mỗi recompute; FE không lo. Nếu sau tách subtotal tụt dưới ngưỡng policy → BE tự gỡ discount (số phản ánh trong preview/commit).
- **Payment không di chuyển:** chỉ món. Phiếu đích nếu đã có payment của riêng nó vẫn giữ.
- **Concurrency:** nếu phiếu/bàn đổi giữa lúc preview và commit (vd NV khác thao tác) → commit trả lỗi tương ứng; FE hiển thị + cho cashier reload.

---

## 11. Out of scope (v1)

- In phiếu tạm sau tách (nút chỉ "Xác nhận", không "& in"). In là spec riêng sau.
- Nhiều phiếu đích trong 1 phiên (split-N-bills kiểu F2).
- Tách theo số tiền / theo đầu khách (chỉ tách theo món + số lượng).
- Gộp ngược (đã có Merge — E3).
- Kéo-thả (drag-drop) món giữa 2 pane — v1 dùng stepper.

---

## 12. Tóm tắt việc cần làm

**Backend — ✅ ĐÃ XONG (commit `6ce0c65`):**
- ✅ `SplitTicketPreview` Query + handler (dry-run rollback, không side-effect) — §7.3.
- ✅ Endpoint `POST /api/cashier/tickets/split/preview`, perm `ticket:split` — §7.1.
- ✅ `TotalDiscountAmount` vào `GetTicketDetails.OrderedItem` (cột "Giảm") — §4.1.
- ✅ `IDbContext.ChangeTracker` (retry-safety). +2 integration test, full suite 177 pass.
- (Không sửa `SplitTicket` hiện có.)

**Frontend (NextCashier) — chưa làm:**
- Entry guard ở Bill Detail (§2).
- Flow chọn bàn → 0/1/N phiếu (§3).
- Editor 2-pane + stepper + footer (§4, §5).
- Tích hợp preview debounce (§7.4) + commit (§6) + error map (§8).
- Contract chính xác từng endpoint ở §13.

---

## 13. API Contract Reference (khớp code thật)

> Tất cả shape dưới đây lấy trực tiếp từ source. FE chỉ cần các endpoint trong mục này cho màn Split.

### 13.0 Envelope chung

**Success (HTTP 200):** mọi response bọc trong `ApiResult<T>`:
```jsonc
{ "isSuccess": true, "data": { /* T — shape cụ thể từng API bên dưới */ } }
```

**Failure (HTTP 400/404/409/401):** RFC7807 ProblemDetails. **Mã lỗi nằm ở `title`** (FE map theo §8):
```jsonc
{
  "title": "Ticket.SplitSourcePaid",        // = error code → dùng để map message §8
  "detail": "Hoá đơn nguồn đã có thanh toán — không thể tách...",
  "status": 409,
  "type": "https://tools.ietf.org/html/rfc7231#section-6.5.8"
}
```
Status mapping: Validation/Problem → 400, NotFound → 404, Conflict → 409, UnAuthorized → 401.
Lỗi validation (FluentValidation) còn kèm extension `errors: [{ code, description }]`.

**Auth:** mọi endpoint cần header `Authorization: Bearer <JWT>`. Các endpoint split cần permission `ticket:split`.

---

### 13.1 `GET /api/cashier/floor-plan?counterId={counterId}`
Chọn bàn đích. FE lọc bàn **cùng `areaId`** với phiếu nguồn; dùng `openTicketCount` để quyết định luồng 0/1/N (§3); `lockedByStaffId`/`lockedByName` để cảnh báo bàn bị giữ.
```typescript
data: {
  counterId: number; counterName: string; serverTime: string; // ISO
  areas: {
    areaId: number; areaName: string; displayOrder: number; serviceChargePercent: number;
    tables: {
      tableId: number; tableCode: string; seatCount: number;
      status: "AVAILABLE" | "OCCUPIED";
      openTicketCount: number;
      latestTicket: { ticketId: number; ticketCode: string; guestCount: number;
        waiterName: string | null; openedAt: string; durationMinutes: number;
        subtotal: number; totalAmount: number; hasUnsentItems: boolean } | null;
      upcomingReservation: { /* ... */ } | null;
      lockedByStaffId: number | null;   // null = trống/đã hết hạn lock
      lockedByName: string | null;
      lockedSince: string | null;
    }[];
  }[];
}
```

### 13.2 `GET /api/cashier/tables/{tableId}/tickets`
Khi bàn có phiếu — đếm/chọn phiếu đích. **FE loại `sourceTicketId` khỏi list** trước khi áp logic 0/1/N (§3.2).
```typescript
data: {
  tableId: number; tableCode: string; areaId: number; areaName: string;
  tickets: {
    ticketId: number; ticketCode: string; guestCount: number;
    waiterStaffId: number | null; waiterName: string | null;
    openedAt: string; durationMinutes: number;
    orderItemCount: number; pendingOrderItemCount: number; cartItemCount: number;
    subtotal: number; discountAmount: number; serviceChargeAmount: number;
    vatAmount: number; totalAmount: number; paidAmount: number; remainingAmount: number;
    hasUnsentItems: boolean; hasPendingPayment: boolean; hasGuestQrToken: boolean;
    status: string; // "OPEN"
  }[];
}
```

### 13.3 `GET /api/cashier/tickets/{ticketId}`
Đổ dữ liệu 2 pane. Pane trái = phiếu nguồn; pane phải mode "có sẵn" = phiếu đích. Món tách lấy từ `orderedItems[].items` (đã SendOrder). Các field FE dùng cho màn split (record `OrderedItem`):
```typescript
data: {
  info: {
    ticketId: number; ticketCode: string; tableId: number; tableCode: string;
    areaId: number; areaName: string; guestCount: number;
    status: string;            // "OPEN" — guard entry
    paidAmount: number;        // == 0 mới cho tách (guard entry)
    totalAmount: number;       // tổng hiện tại (hiển thị khi chưa stage)
    /* ...nhiều field tổng khác: subtotal, discountAmount, serviceChargeAmount, vatAmount... */
  };
  orderedItems: {              // các đợt đã gửi bếp (Order batches)
    orderId: number; orderNumber: number; status: string; notes: string | null;
    items: {
      orderItemId: number;     // ← gửi trong payload split
      itemId: number; itemCode: string; itemName: string;
      uomCode: string; uomName: string;
      quantity: number;        // = "tồn" của dòng
      unitPrice: number; choicePricePerUnit: number;
      lineSubtotal: number;
      totalDiscountAmount: number;  // ← cột "Giảm" (mới thêm)
      lineTotal: number;
      status: "PENDING" | "PROCESSING" | "READY" | "DONE" | "CANCELLED";
      originalOrderItemId: number | null; // != null → dòng refund (qty âm) → KHÔNG tách
      components: { itemId: number; itemName: string; componentType: string;
        quantity: number; extraPrice: number; notes: string | null }[];
      /* ...kitchenStationName, sentAt, ... */
    }[];
  }[];
  /* ...itemDetails, orderingItems, payment... (không cần cho màn split) */
}
```
**FE disable stepper khi:** `status == "CANCELLED"` HOẶC `quantity <= 0` (dòng refund).

### 13.4 `POST /api/cashier/tickets/split/preview`  *(dry-run — KHÔNG ghi DB)*
Gọi debounce ~300ms mỗi khi `splitQty` đổi (chỉ khi payload hợp lệ). Lấy tổng để hiển thị 2 pane.
```typescript
// Request body
{
  sourceTicketId: number;
  destinationTicketId: number | null;   // mode "phiếu có sẵn"
  destinationTableId: number | null;    // mode "phiếu mới" — đúng 1 trong 2
  guestCount: number | null;            // chỉ mode "phiếu mới"
  items: { orderItemId: number; quantity: number }[];  // chỉ dòng splitQty > 0
}
// Response data
{ sourceTotalAmount: number; destinationTotalAmount: number; movedItemCount: number }
```
Lỗi có thể trả: như §8 (cùng bộ với /split). Preview lỗi → cảnh báo inline, không chặn cứng.

### 13.5 `POST /api/cashier/tickets/split`  *(commit thật)*
Body **giống hệt** preview. Gọi 1 lần khi bấm "Xác nhận".
```typescript
// Request body: identical to 13.4
// Response data
{
  sourceTicketId: number;
  destinationTicketId: number;
  destinationTicketCode: string;   // vd "TK-20260620-456"
  destinationCreated: boolean;     // true → vừa mở phiếu đích mới
  movedItemCount: number;
  sourceTotalAmount: number;       // SỐ THẬT sau tách
  destinationTotalAmount: number;
}
```
200 → toast + refresh Bill Detail 2 phiếu + floor plan (poll `GET /api/sync/versions?scopes=FLOOR_PLAN`). 4xx → map lỗi §8.
