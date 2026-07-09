# KF2 — Sales Operation

## User Stories & Use Cases per Actor

**Project:** Restaurant POS and Operations Management Platform (RPOM)
**Key Feature:** KF2 — Sales Operation (core operational flow across NextCashier, NextOrder, KDS — dine-in ordering, kitchen, payment, reservation)
**Document type:** Requirements artefact — feeds into Use Case Diagrams and implementation backlog
**Document version:** v4 — reconciled against source code

> **Reconciled 2026-07-04** against Application handlers + API endpoints. Source code is the truth.

---

## 1. Actor Overview

| Actor | Role / Scope in KF2 | Subsystem(s) used |
|---|---|---|
| **Manager** | Oversees daily operations, approves special discounts, monitors live dashboards, views audit logs and shift reports | ERP Web (primary); can also log into NextCashier |
| **Order Staff** | Front-of-house. Takes orders directly from dine-in customers at the tables; views floor plan; records phone reservations; generates customer QR for self-order | NextOrder |
| **Kitchen Staff** | Kitchen / back-of-house. Views orders on KDS, updates cooking status (StartCook → MarkReady → MarkDone), toggles item availability | KDS (`api/kitchen/*`) |
| **Cashier** | Counter operations: opens/closes shift with cash count, processes payments (cash/QR/multi), manages reservations, applies discounts, prints receipts. **Also has full Order Staff capabilities** (order-at-counter) | NextCashier (superset of NextOrder + payment) |
| **System** | Automated actor — routes orders to KDS via station routing, recalculates totals on every mutation, applies auto-discount policies, tracks preparation time, pushes real-time notifications, validates business rules, writes audit logs | All subsystems |
| **Guest** *(Customer Display only)* | Anonymous customer who views order status on a table-mounted display. Identified by device token. Scoped to CustomerDisplay register/activate flow | Customer Display terminal |

---

## 2. User Stories per Actor

### 2.1. Manager

| ID | User Story |
|---|---|
| US-MGR-01 | Là Manager, tôi muốn **xem dashboard real-time** với floor plan + active bills + doanh thu trong ngày + reservation sắp tới, để nắm tình hình kinh doanh tức thời. **[DEFERRED — no dashboard endpoint or UI in v1]** |
| US-MGR-02 | Là Manager, tôi muốn **duyệt discount đặc biệt** vượt mức cho phép của Cashier, để kiểm soát giảm giá ngoài policy. |
| US-MGR-03 | Là Manager, tôi muốn **xem shift report của Cashier khi đóng ca** kèm variance (chênh lệch tiền mặt), để phát hiện bất thường. |
| US-MGR-04 | Là Manager, tôi muốn **xem audit log của bất kỳ bill nào** (ai mở, ai sửa, discount nào áp, ai cancel item), để truy vết khi có vấn đề. |
| US-MGR-05 | Là Manager, tôi muốn **nhận notification khi có item out-of-stock** tại counter, để can thiệp kịp thời. |

### 2.2. Order Staff

| ID | User Story |
|---|---|
| US-OS-01 | Là Order Staff, tôi muốn **xem floor plan các bàn** trong counter của tôi với trạng thái (available/occupied/locked), để dẫn khách vào bàn trống. |
| US-OS-02 | Là Order Staff, tôi muốn **mở bill mới cho bàn** và nhập số khách, để bắt đầu phục vụ. |
| US-OS-03 | Là Order Staff, tôi muốn **duyệt menu theo category tree** (có ancestor categories) hoặc search theo tên/mã, để tìm món khách order nhanh chóng. |
| US-OS-04 | Là Order Staff, tôi muốn **thêm item vào bill** với số lượng, modifiers (size, độ ngọt...), notes (vd "ít cay"), để take order chính xác. |
| US-OS-05 | Là Order Staff, tôi muốn **configure SET_MENU components** — giữ/bỏ fixed components + chọn modifiers từ choice categories với validate min/max real-time, để cấu hình set theo yêu cầu khách. |
| US-OS-06 | Là Order Staff, tôi muốn **edit hoặc remove items trước khi gửi bếp**, để fix sai sót input. |
| US-OS-07 | Là Order Staff, tôi muốn **gửi order tới bếp** (toàn bộ cart hoặc subset — partial send), để bếp bắt đầu nấu ngay. |
| US-OS-08 | Là Order Staff, tôi muốn **xem real-time bill chi tiết** (subtotal, VAT, SC, discount, total) sau mỗi lần thêm món, để báo khách total tạm. |
| US-OS-09 | Là Order Staff, tôi muốn **cancel item sau khi đã gửi bếp** (kèm lý do từ CancellationReason master data) nếu khách đổi ý hoặc bếp báo hết, để cập nhật bill chính xác. |
| US-OS-10 | Là Order Staff, tôi muốn **transfer bill sang bàn khác** khi khách đổi bàn, để giữ continuity của session. |
| US-OS-11 | Là Order Staff, tôi muốn **merge nhiều bill** khi nhiều bàn cùng nhóm muốn trả chung, để đơn giản thanh toán. |
| US-OS-12 | Là Order Staff, tôi muốn **nhận notification real-time khi item bị mark out-of-stock** kèm danh sách bàn bị ảnh hưởng, để báo khách và cancel item kịp. |
| US-OS-13 | Là Order Staff, tôi muốn **acquire table lock** trước khi thao tác trên bàn, để tránh conflict với staff khác. |
| US-OS-14 | Là Order Staff, tôi muốn **tạo QR cho khách tự order** trên Ticket đang OPEN (1 nút, mỗi lần bấm sinh token mới, cũ invalidate), để khách tự order trên thiết bị của họ. **[DEFERRED — only Customer Display token exists]** |

### 2.3. Kitchen Staff

| ID | User Story |
|---|---|
| US-KS-01 | Là Kitchen Staff, tôi muốn **xem danh sách order** của station tôi được phân công (filter theo stationId), để biết cần nấu món gì. |
| US-KS-02 | Là Kitchen Staff, tôi muốn **xem chi tiết order** (số bàn, thời gian order, items + notes + modifiers), để nấu đúng yêu cầu. |
| US-KS-03 | Là Kitchen Staff, tôi muốn **update status item** từ PENDING → PROCESSING (StartCook) khi bắt đầu nấu, PROCESSING → READY (MarkReady) khi xong nấu, READY → DONE (MarkDone) khi món đã ra, để Order Staff biết khi nào ra món. |
| US-KS-04 | Là Kitchen Staff, tôi muốn **pin/unpin order** lên đầu KDS, để ưu tiên xử lý order gấp. |
| US-KS-05 | Là Kitchen Staff, tôi muốn **xem các item đã bị cancel** hiển thị rõ trên KDS, để dừng nấu hoặc bỏ thành phẩm. |
| US-KS-06 | Là Kitchen Staff, tôi muốn **toggle availability của item** (vd "Hết Bò Kobe"), để chặn order mới với item đó và notify FOH. |
| US-KS-07 | Là Kitchen Staff, tôi muốn **xem menu của station tôi** (chỉ items route tới station đó), để biết mình phụ trách món gì. |
| US-KS-08 | Là Kitchen Staff, tôi muốn **xem lịch sử order đã hoàn thành** trong ca, để rà soát khi cần. |

### 2.4. Cashier

**Note:** Cashier là *superset* của Order Staff — có toàn bộ capabilities của Order Staff cộng thêm payment & shift management.

#### Cashier-specific (payment, shift)

| ID | User Story |
|---|---|
| US-CSH-01 | Là Cashier, tôi muốn **mở cash drawer đầu ca** (đếm tiền theo mệnh giá, chọn Shift), để tracking opening cash chính xác. |
| US-CSH-02 | Là Cashier, tôi muốn **xem floor plan + list active bills** trong counter, click bàn để xem bill chi tiết, để chọn bill cần phục vụ tiếp. |
| US-CSH-03 | Là Cashier, tôi muốn **xem bill summary** (subtotal, VAT, SC, discount, total), để báo khách tổng tiền. |
| US-CSH-04 | Là Cashier, tôi muốn **apply discount policies** (auto-apply + manual choose), để áp dụng giảm giá theo policy. |
| US-CSH-05 | Là Cashier, tôi muốn **remove discount** khỏi bill nếu cần. |
| US-CSH-06 | Là Cashier, tôi muốn **initiate cash payment** — nhập số tiền nhận, hệ thống tính tiền thừa, để hoàn thành thanh toán tiền mặt. |
| US-CSH-07 | Là Cashier, tôi muốn **xử lý QR payment** với status check (Pending/Success/Failed), để hỗ trợ thanh toán không tiền mặt. |
| US-CSH-08 | Là Cashier, tôi muốn **xử lý multi-transaction** (vd: 1 phần cash + 1 phần QR) cho cùng 1 bill, để linh hoạt với khách. |
| US-CSH-09 | Là Cashier, tôi muốn **nhập thông tin khách hàng cho VAT invoice** khi khách yêu cầu, để xuất hoá đơn đỏ. |
| US-CSH-10 | Là Cashier, tôi muốn **confirm payment và close bill** sau khi đủ tiền, để giải phóng bàn. |
| US-CSH-11 | Là Cashier, tôi muốn **print/reprint official receipt** sau khi đóng bill, để giao cho khách. |
| US-CSH-12 | Là Cashier, tôi muốn **xem lịch sử thanh toán của bill** — list các transaction đã thực hiện (cash/QR, amount, status), để đối chiếu. |
| US-CSH-13 | Là Cashier, tôi muốn **đóng cash drawer cuối ca** — đếm tiền theo mệnh giá, hệ thống tính variance (Actual − Expected) và ghi nhận, để kết toán ca. |
| US-CSH-14 | Là Cashier, tôi muốn **soft-delete 1 payment record** (Status='DELETED') khi nhập sai và nhập lại, để sửa lỗi thanh toán. |

#### Cashier-also-Order-Staff (order at counter)

| ID | User Story |
|---|---|
| US-CSH-15 | Là Cashier, tôi muốn **xem floor plan + menu + thực hiện take order** giống Order Staff, để phục vụ khách walk-in order tại quầy. |
| US-CSH-16 | Là Cashier, tôi muốn **chuyển nhanh từ take order sang thanh toán** trên cùng 1 bill, để giảm thao tác khi khách order tại quầy + trả tiền liền. |

### 2.5. Reservation (Order Staff / Cashier)

| ID | User Story |
|---|---|
| US-RSV-01 | Là Order Staff/Cashier, tôi muốn **tạo reservation cho nhiều bàn** (multi-table) — nhập counter, giờ hẹn, tên khách, SĐT, số khách, ghi chú, danh sách bàn, để đặt bàn trước qua điện thoại. |
| US-RSV-02 | Là Cashier, tôi muốn **xem danh sách reservation** lọc theo counter, filter theo thời gian, để biết khách nào sắp tới. |
| US-RSV-03 | Là Order Staff/Cashier, tôi muốn **xem floor plan "chiếu" tới 1 thời điểm cụ thể** (bàn nào đã có reservation đè lên giờ đó), để biết bàn nào còn trống khi đặt. |
| US-RSV-04 | Là Cashier/Order Staff, khi khách đặt bàn tới nơi, tôi muốn **seat reservation** — mở bill ngay từ reservation, để bắt đầu phục vụ. |
| US-RSV-05 | Là Order Staff/Cashier, tôi muốn **huỷ reservation** khi khách gọi báo huỷ, kèm lý do. |
| US-RSV-06 | Là Cashier/Order Staff, khi mở bill trên bàn có reservation sắp tới, tôi muốn **hệ thống cảnh báo** "bàn này có đặt trước lúc HH:MM", để quyết định seat khách vãng lai hay không. |

### 2.6. System (Automated actor)

| ID | User Story (system as actor) |
|---|---|
| US-SYS-01 | System phải **tự route order tới đúng KDS station** theo category→station mapping, để bếp nhận đúng order. |
| US-SYS-02 | System phải **tự tính total** (subtotal + VAT + SC − discount) mỗi khi bill thay đổi qua `TicketRecomputeService`, để Cashier không phải tính tay. |
| US-SYS-03 | System phải **tự apply auto-discount policies** khi conditions match (vd bill ≥ 500k → giảm 50k) khi SendOrder. |
| US-SYS-04 | System phải **track preparation time** từ lúc gửi order tới khi Done, để ưu tiên xử lý. |
| US-SYS-05 | System phải **push real-time notification** tới các terminal (POS + Cashier + KDS) khi có event (item out-of-stock), để staff phản ứng kịp. |
| US-SYS-06 | System phải **validate business rules** trước khi thực hiện action (vd: không cancel Done item; không close shift nếu chưa close drawer), để đảm bảo integrity. |
| US-SYS-07 | System phải **ghi audit log** cho mọi action quan trọng (CREATE, UPDATE, DELETE, OPEN, CLOSE, SEND, CANCEL, APPLY_DISCOUNT...), để compliance và truy vết. |
| US-SYS-08 | System phải **acquire/release table lock** trước/sau mọi thao tác trên bàn (open ticket, add items, transfer), để tránh conflict. |
| US-SYS-09 | System phải **bump DomainVersion** sau mọi mutation — MENU, PRICING, FLOOR_PLAN, KITCHEN, ACCESS, CONFIG — để polling client biết refresh. |

### 2.7. Guest (Customer Display)

*Note: Guest self-order (QR-based full ordering flow) is NOT implemented. Only Customer Display (table-mounted screen showing order status) exists.*

| ID | User Story |
|---|---|
| US-GST-01 | Là khách hàng, tôi muốn **xem trạng thái order của bàn tôi** trên màn hình để bàn (Customer Display), để biết món nào đang nấu, món nào đã ra. |

---

## 3. Use Cases Catalog (organised by phase)

### Pre-shift
| UC | Name | Primary actor | Endpoint | Handler class |
|---|---|---|---|---|
| UC-CD-01 | Open Cash Drawer (cash count by denomination) | Cashier | `POST /api/cash-drawers` | `OpenCashDrawer.Command` |

### Floor Plan
| UC | Name | Primary actor | Endpoint | Handler class |
|---|---|---|---|---|
| UC-FP-01 | View Floor Plan (areas + tables + ticket summary) | Cashier / Order Staff | `GET /api/cashier/floor-plan?counterId=` | `GetFloorPlan.Query` |

### Menu Browsing
| UC | Name | Primary actor | Endpoint | Handler class |
|---|---|---|---|---|
| UC-MN-01 | View Menu Tree (with prices resolved for table) | Cashier / Order Staff | `GET /api/cashier/menu?tableId=` | `GetMenu.Query` |

### Table Lock
| UC | Name | Primary actor | Endpoint | Handler class |
|---|---|---|---|---|
| UC-TL-01 | Acquire Table Lock | Cashier / Order Staff | `POST /api/cashier/tables/{tableId:int}/lock` | `AcquireTableLock.Command` |
| UC-TL-02 | Release Table Lock | Cashier / Order Staff | `DELETE /api/cashier/tables/{tableId:int}/lock` | `ReleaseTableLock.Command` |

### Reservation
| UC | Name | Primary actor | Endpoint | Handler class |
|---|---|---|---|---|
| UC-RS-01 | Create Reservation (multi-table) | Order Staff / Cashier | `POST /api/reservations` | `CreateReservation.Command` |
| UC-RS-02 | View Reservation List | Cashier | `GET /api/reservations?counterId=&from=&to=` | `GetReservationList.Query` |
| UC-RS-03 | View Floor Plan Projected to Time | Order Staff / Cashier | `GET /api/reservations/projection?counterId=&targetTime=` | `GetReservationFloorPlanProjection.Query` |
| UC-RS-04 | Seat Reservation (→ OPEN ticket) | Cashier / Order Staff | `POST /api/reservations/{reservationId:long}/seat` | `SeatReservation.Command` |
| UC-RS-05 | Cancel Reservation | Order Staff / Cashier | `POST /api/reservations/{reservationId:long}/cancel` | `CancelReservation.Command` |

### Dine-in Ordering
| UC | Name | Primary actor | Endpoint | Handler class |
|---|---|---|---|---|
| UC-OD-01 | Open Bill on Table | Order Staff / Cashier | `POST /api/cashier/tickets` | `OpenTicket.Command` |
| UC-OD-02 | View Menu + Browse Categories | Order Staff / Cashier | `GET /api/cashier/menu?tableId=` | `GetMenu.Query` |
| UC-OD-03 | Add Cart Item (with modifiers, notes, set menu config) | Order Staff / Cashier | `POST /api/cashier/tickets/{ticketId:long}/cart-items` | `AddCartItem.Command` |
| UC-OD-04 | Update Cart Item | Order Staff / Cashier | `PUT /api/cashier/tickets/{ticketId:long}/cart-items/{cartItemId:long}` | `UpdateCartItem.Command` |
| UC-OD-05 | Remove Cart Item | Order Staff / Cashier | `DELETE /api/cashier/tickets/{ticketId:long}/cart-items/{cartItemId:long}` | `RemoveCartItem.Command` |
| UC-OD-06 | Send Order to Kitchen (full or partial cart) | Order Staff / Cashier | `POST /api/cashier/tickets/{ticketId:long}/send-order` | `SendOrder.Command` |
| UC-OD-07 | View Real-time Bill / Ticket Details | Order Staff / Cashier | `GET /api/cashier/tickets/{ticketId:long}` | `GetTicketDetails.Query` |
| UC-OD-08 | Cancel Item After Send (with reason) | Order Staff / Cashier | `POST /api/cashier/tickets/{ticketId:long}/order-items/cancel` | `CancelOrderItem.Command` |
| UC-OD-09 | Transfer Table | Order Staff / Cashier | `POST /api/cashier/tickets/{ticketId:long}/transfer-table` | `TransferTable.Command` |
| UC-OD-10 | Merge Bills | Order Staff / Cashier | `POST /api/cashier/tickets/merge` | `MergeTicket.Command` |
| UC-OD-11 | Split Bill (preview + execute) | Cashier | `POST /api/cashier/tickets/split/preview` + `POST /api/cashier/tickets/split` | `SplitTicketPreview.Command` + `SplitTicket.Command` |
| UC-OD-12 | View Tickets on Table | Order Staff / Cashier | `GET /api/cashier/tables/{tableId:int}/tickets` | `GetTicketsOnTable.Query` |
| UC-OD-13 | List All Tickets (filtered + paged) | Cashier / Manager | `GET /api/cashier/tickets` | `ListTickets.Query` |
| UC-OD-14 | Add Refund Line | Cashier | `POST /api/cashier/tickets/{ticketId:long}/order-items/{orderItemId:long}/refund-line` | `AddRefundLine.Command` |
| UC-OD-15 | Generate Customer QR for Ticket | Order Staff / Cashier | (FE generates token, no dedicated BE endpoint) | — |
| UC-OD-16 | Mark Done Component (set menu component READY→DONE) | Order Staff | `POST /api/cashier/tickets/{ticketId:long}/order-items-components/mark-done` | `MarkDoneComponent.Command` |

### Discount
| UC | Name | Primary actor | Endpoint | Handler class |
|---|---|---|---|---|
| UC-DC-01 | Apply Discount Policy (auto + manual) | Cashier | `POST /api/cashier/tickets/{ticketId:long}/discount-policy` | `ApplyDiscountPolicy.Command` |
| UC-DC-02 | Remove Discount from Ticket | Cashier | `DELETE /api/cashier/tickets/{ticketId:long}/discount` | `RemoveDiscount.Command` |

### Kitchen Operations (KDS)
| UC | Name | Primary actor | Endpoint | Handler class |
|---|---|---|---|---|
| UC-KT-01 | View Incoming Orders by Station | Kitchen Staff | `GET /api/kitchen/orders?stationId=` | `GetKitchenOrders.Query` |
| UC-KT-02 | View Kitchen Menu (items for station) | Kitchen Staff | `GET /api/kitchen/menu?areaId=` | `GetKitchenMenu.Query` |
| UC-KT-03 | View Kitchen Areas | Kitchen Staff | `GET /api/kitchen/areas?stationId=` | `GetKitchenAreas.Query` |
| UC-KT-04 | View Order History (completed) | Kitchen Staff | `GET /api/kitchen/order-history?stationId=&from=&to=` | `GetKitchenOrderHistory.Query` |
| UC-KT-05 | Start Cook (PENDING → PROCESSING) | Kitchen Staff | `POST /api/kitchen/order-items/start-cook` | `StartCookOrderItem.Command` |
| UC-KT-06 | Mark Ready (PROCESSING → READY) | Kitchen Staff | `POST /api/kitchen/order-items/mark-ready` | `MarkReadyOrderItem.Command` |
| UC-KT-07 | Mark Done (READY → DONE) | Order Staff | `POST /api/cashier/tickets/{ticketId:long}/order-items/mark-done` | `MarkDoneOrderItem.Command` |
| UC-KT-08 | Pin/Unpin Order on KDS | Kitchen Staff | `POST /api/kitchen/orders/{orderId}/pin` / `unpin` | `PinKitchenOrder.Command` / `UnpinKitchenOrder.Command` |
| UC-KT-09 | Toggle Item Availability (out-of-stock) | Kitchen Staff | `POST /api/kitchen/items/{itemId:int}/lock` + `POST /api/kitchen/items/{itemId:int}/unlock` | `LockItemArea.Command` / `UnlockItemArea.Command` |
| UC-KT-10 | Start Cook Component (set-menu PENDING→PROCESSING) | Kitchen Staff | `POST /api/kitchen/order-item-components/start-cook` | `StartCookComponent.Command` |
| UC-KT-11 | Mark Ready Component (set-menu PROCESSING→READY) | Kitchen Staff | `POST /api/kitchen/order-item-components/mark-ready` | `MarkReadyComponent.Command` |
| UC-KT-12 | Get Ingredient Locks | Kitchen Staff | `GET /api/kitchen/ingredient-locks` | `GetIngredientLocks.Query` |
| UC-KT-13 | View Ingredient Stock | Kitchen Staff | `GET /api/kitchen/ingredients` | `GetIngredients.Query` |
| UC-KT-14 | Lock Ingredient (global) | Kitchen Staff | `POST /api/kitchen/ingredients/{itemId:int}/lock` | `LockIngredient.Command` |
| UC-KT-15 | Unlock Ingredient (global) | Kitchen Staff | `POST /api/kitchen/ingredients/{itemId:int}/unlock` | `UnlockIngredient.Command` |
| UC-KT-16 | Process Return Item (refund + ingredient restocking) | Kitchen Staff | `POST /api/kitchen/order-items/{orderItemId:long}/process-return` | `ProcessReturnItem.Command` |
| UC-KT-17 | Get Return Ingredients (list ingredients for return) | Kitchen Staff | `GET /api/kitchen/order-items/{orderItemId:long}/return-ingredients` | `GetReturnIngredients.Query` |

### Payment Processing
| UC | Name | Primary actor | Endpoint | Handler class |
|---|---|---|---|---|
| UC-PM-01 | Create Cash Payment | Cashier | `POST /api/tickets/{ticketId:long}/payments/cash` | `CreateCashPayment.Command` |
| UC-PM-02 | Create QR Payment | Cashier | `POST /api/tickets/{ticketId:long}/payments/qr` | `CreateQrPayment.Command` |
| UC-PM-03 | Get Payment Status | Cashier | `GET /api/payments/{paymentId:long}/status` | `GetPaymentStatus.Query` |
| UC-PM-04 | Get Ticket Payments | Cashier | `GET /api/tickets/{ticketId:long}/payments` | `GetTicketPayments.Query` |
| UC-PM-05 | Delete Cash Payment (soft-delete) | Cashier | `DELETE /api/payments/{paymentId:long}` | `DeleteCashPayment.Command` |
| UC-PM-06 | Cancel Pending Payment | Cashier | `POST /api/payments/{paymentId:long}/cancel` | `CancelPendingPayment.Command` |
| UC-PM-07 | Close Ticket (confirm payment) | Cashier | `POST /api/cashier/tickets/{ticketId}/close` | `CloseTicket.Command` |
| UC-PM-08 | Cancel Ticket (void entire bill) | Cashier | `POST /api/cashier/tickets/{ticketId}/cancel` | `CancelTicket.Command` |

### Post-shift
| UC | Name | Primary actor | Endpoint | Handler class |
|---|---|---|---|---|
| UC-CD-03 | Close Cash Drawer (cash count + variance) | Cashier | `POST /api/cash-drawers/{id}/close` | `CloseCashDrawer.Command` |

### Printing
| UC | Name | Primary actor | Endpoint | Handler class |
|---|---|---|---|---|
| UC-PR-01 | Enqueue Print Job (bill / receipt) | Cashier | `POST /api/print/jobs` | `EnqueuePrintJob.Command` |
| UC-PR-02 | Get Counter Printers | Cashier | `GET /api/cashier/printers?counterId=` | `GetCounterPrinters.Query` |
| UC-PR-03 | Save Print Config | Cashier | `PUT /api/cashier/print-config` | `SavePrintConfig.Command` |

### Manager Oversight
| UC | Name | Primary actor | Endpoint | Handler class |
|---|---|---|---|---|
| UC-MG-01 | View Ticket Audit Log | Manager | `GET /api/cashier/tickets/{ticketId:long}/audit-log` | `GetTicketAuditLog.Query` |
| UC-MG-02 | View Shift Report | Manager | `GET /api/reports/shift` | `ShiftReport.Query` |
| UC-MG-03 | Receive Operational Alerts (notifications) | Manager | `GET /api/notifications` | `GetNotifications.Query` |
| UC-MG-04 | List All Tickets (management view) | Manager | `GET /api/cashier/tickets` | `ListTickets.Query` |

### Cross-cutting alerts
| UC | Name | Trigger | Notification endpoint |
|---|---|---|---|
| UC-AL-01 | Real-time Out-of-Stock Alert per Counter | Kitchen Staff toggles availability | `GET /api/notifications?counterId=&sinceId=` |

### System-automated
| UC | Name | Triggering event |
|---|---|---|
| UC-SY-01 | Auto-route Order to KDS Station | Order Staff sends order |
| UC-SY-02 | Calculate Bill Total (TicketRecomputeService) | Any bill mutation (add/remove/send/cancel/discount) |
| UC-SY-03 | Apply Auto-Discount at SendOrder | Send order when auto-policy conditions match |
| UC-SY-04 | Validate Business Rules | Before any state-changing action |
| UC-SY-05 | Write Audit Log | Any auditable action |
| UC-SY-06 | Bump DomainVersion (polling cursor) | After any mutation |

---

## 4. Permission Model

All permissions are flat string codes assigned per-account. See KF1 §4 for full catalog. KF2-relevant permissions:

| Permission Code | Group | Endpoint(s) |
|---|---|---|
| `ticket:open` | pos | `POST /api/cashier/tickets` |
| `ticket:view_detail` | pos | `GET /api/cashier/tickets/{ticketId}` |
| `ticket:transfer` | pos | `POST /api/cashier/tickets/{ticketId}/transfer` |
| `ticket:merge` | pos | `POST /api/cashier/tickets/{ticketId}/merge` |
| `ticket:split` | pos | `GET /api/cashier/tickets/{ticketId}/split/preview`, `POST .../split` |
| `ticket:cancel` | pos | `POST /api/cashier/tickets/{ticketId}/cancel` |
| `ticket:list` | pos | `GET /api/cashier/tickets` |
| `ticket:audit_log` | pos | `GET /api/cashier/tickets/{ticketId}/audit-log` |
| `order:add_items` | pos | `POST /api/cashier/tickets/{ticketId}/add-cart-item` |
| `order:send_kitchen` | pos | `POST /api/cashier/tickets/{ticketId}/send-order` |
| `order_item:cancel_pending` | pos | `POST /api/cashier/tickets/{ticketId}/order-items/{orderItemId}/cancel` |
| `order_item:refund_line` | pos | `POST /api/cashier/tickets/{ticketId}/refund` |
| `reservation:view` | pos | `GET /api/reservations` |
| `reservation:create` | pos | `POST /api/reservations` |
| `reservation:seat` | pos | `POST /api/reservations/{id}/seat` |
| `reservation:cancel` | pos | `POST /api/reservations/{id}/cancel` |
| `notification:view` | pos | `GET /api/notifications` |
| `kds:view` | kds | `GET /api/kitchen/*` |
| `order_item:start_cooking` | kds | `POST .../start-cook` |
| `order_item:mark_ready` | kds | `POST .../mark-ready` |
| `order_item:mark_done` | kds | `POST .../mark-done` |
| `item:toggle_availability` | kds | Toggle item availability |
| `cash_drawer:open` | cashier | `POST /api/cash-drawers` |
| `cash_drawer:close` | cashier | `POST /api/cash-drawers/{id}/close` |
| `payment:cash` | cashier | `POST .../payments/cash` |
| `payment:qr` | cashier | `POST .../payments/qr` |
| `payment:delete_record` | cashier | `DELETE .../payments/{paymentId}` |
| `payment:cancel_pending` | cashier | `POST .../payments/{paymentId}/cancel` |
| `ticket:apply_discount` | cashier | `POST .../apply-discount` |
| `ticket:close` | cashier | `POST .../close` |
| `e_invoice:issue` | cashier | (future VAT invoice) |
| `floor_plan:view_cashier` | cashier | `GET /api/cashier/floor-plan` |
| `ticket:view_cashier` | cashier | `GET /api/cashier/tickets` |
| `menu:view_cashier` | cashier | `GET /api/cashier/menu` |
| `print:trigger` | cashier | `POST /api/print/enqueue` |
| `print:config_manage` | cashier | `PUT /api/print/config` |

---

## 5. Subsystem URL Mapping

| URL | Subsystem | Pages (from `Pages.cs`) |
|---|---|---|
| `cashier.rpom.com` | NextCashier — order + payment + cash mgmt + reservation | `cashier.floor_plan`, `cashier.tickets`, `cashier.menu`, `cashier.payment`, `cashier.cash_drawer` |
| `order.rpom.com` | NextOrder — dine-in order + reservation | `order.floor_plan`, `order.tickets`, `order.menu` |
| `kds.rpom.com` | KDS | `kitchen.kds`, `kitchen.stations`, `kitchen.ingredients` |
| `admin.rpom.com` | ERP Web — reports, audit | `nexterp.reports` (future) |

---

## 6. Summary

| Actor | # User Stories | # Use Cases (owned) |
|---|---|---|
| Manager | 5 | 4 (UC-MG-01→04) |
| Order Staff | 14 | 12 (UC-OD-01→14, shared with Cashier) |
| Kitchen Staff | 8 | 17 (UC-KT-01→17) |
| Cashier | 14 cashier-specific + 2 order-also | 8 payment + reuses order UCs |
| Reservation (Order Staff/Cashier) | 6 | 5 (UC-RS-01→05) |
| System | 9 | 6 (UC-SY-01→06) |
| Guest (Customer Display) | 1 | — |
| **TOTAL** | **~59 user stories** | **~46 use cases** |

---

## 7. Open Items / TBD

- [ ] **Guest Self-Order (QR-based full ordering)** — NOT implemented. Customer Display (table-mounted screen) exists but guest cannot add/edit items or send to kitchen.
- [ ] **VAT Invoice (e-invoice)** — `e_invoice:issue` permission declared but no handler. Currently cashier can input customer info but no formal e-invoice integration.
- [ ] **Preparation time / SLA tracking** — item-level timestamps exist in OrderItem but no SLA alert threshold logic.
- [ ] **Auto-discount stacking rules** — currently 1-cấp discount only (largest wins), per pricing spec.

---

## 8. Domain Entities Summary (for reference)

| Entity | File | Key fields |
|---|---|---|
| `Ticket` | `Rpom.Domain/Sales/Ticket.cs` | Id, TableId, TicketCode, GuestCount, Status (OPEN/CLOSED/CANCELLED), Subtotal, Discount, ServiceCharge, Vat, TotalAmount, DiscountPolicyId, RoundingAdjustment, ShiftId, OpenedByStaffId |
| `Order` | `Rpom.Domain/Sales/Order.cs` | Id, TicketId, OrderNumber, Status (SENT/PROCESSING/DONE) |
| `CartItem` | `Rpom.Domain/Sales/CartItem.cs` | Id, OrderId, ItemId, Qty, UnitPrice, ModifierJson, Notes |
| `OrderItem` | `Rpom.Domain/Sales/OrderItem.cs` | Id, OrderId, CartItemId, ItemId, Status (PENDING/PROCESSING/READY/DONE/CANCELLED), StartedAt, ReadyAt, DoneAt |
| `TicketPaymentDetail` | `Rpom.Domain/Sales/TicketPaymentDetail.cs` | Id, TicketId, Amount, PaymentMethod (CASH/QR), Status (PENDING/SUCCESS/FAILED/DELETED) |
| `PaymentTransaction` | `Rpom.Domain/Sales/PaymentTransaction.cs` | Id, TicketPaymentDetailId, TransactionRef, ProviderResponse |
| `TicketInvoice` | `Rpom.Domain/Sales/TicketInvoice.cs` | Id, TicketId, CustomerName, CustomerTaxCode, CustomerAddress, CustomerEmail |
| `TicketItemSum` | `Rpom.Domain/Sales/TicketItemSum.cs` | Derived snapshot per ticket-item |
| `CancellationReason` | `Rpom.Domain/Sales/CancellationReason.cs` | Id, Code, Name, IsActive |
| `Reservation` | `Rpom.Domain/Reservation/Reservation.cs` | Id, CounterId, TargetTime, CustomerName, CustomerPhone, GuestCount, Status (PENDING/ARRIVED/CANCELLED), Note |
| `ReservationTable` | `Rpom.Domain/Reservation/ReservationTable.cs` | ReservationId, TableId |
| `CashDrawerSession` | `Rpom.Domain/Sales/CashDrawer/CashDrawerSession.cs` | Id, CounterId, ShiftId, OpeningCash, ActualClosingCash, Variance, Status (OPEN/CLOSED) |
| `CashDrawerCashCount` | `Rpom.Domain/Sales/CashDrawer/CashDrawerCashCount.cs` | SessionId, DenominationId, Quantity, Subtotal, Phase (OPENING/CLOSING) |

---

## 9. Next Steps

1. ✅ This file reconciled against source code
2. ⏭️ Render **Use Case Diagram** for KF2 (updated scope)
