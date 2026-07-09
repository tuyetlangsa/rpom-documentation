# TODO: System_Overview.md Corrections

**Source:** `/Users/tuyetlangsa/CapstoneProject/docs/05-architecture/System_Overview.md`
**Based on:** Verification report at `docs/verify/System_Overview-verify.md`
**Priority:** P0 = must fix (inaccurate), P1 = should fix (incomplete)

---

## P0 — Sai su that / Over-stated

### 1. AI Operations Assistant (Sections 4.1, 5.3)

**Van de:** Toan bo section 5.3 mo ta AI data flow nhu feature da implement (Manager chat sidebar, LLM tool calling, database query). Nhung thuc te:
- Domain entities co (`AiConversation`, `AiMessage`, ...) nhung **chua co endpoint, chua co UI**
- Features_and_Screens: **DEFERRED**
- CLAUDE.md $21: *"no implementation in v1 -- endpoints and UI deferred"*

**Sua:**
- Section 4.1: Doi "AI Operations Assistant (chat)" thanh "AI Operations Assistant (DEFERRED)" hoac "AI Operations Assistant (entities only -- endpoints + UI deferred)"
- Section 4.1 bang table: Doi `| AI Assistant | (chat sidebar) |` thanh `| AI Assistant | (deferred -- domain entities exist) |`
- Section 5.3: Xoa toan bo sequence diagram va mo ta. Thay bang: *"AI Operations Assistant: domain entities exist (AiConversation, AiMessage, AiToolCallLog, AiNotification, RagDocumentChunk) but endpoints and UI are deferred to v2. See Features_and_Screens.md for status."*

---

## P0 — Thong tin sai

### 2. WinCategory (Section 4.1)

**Van de:** Doc liet ke "WinCategory" nhu mot NextERP Master Data window. Khong co file `WinCategory.tsx` nao ton tai trong `NextERP/components/windows/`. Quan ly category duoc thuc hien trong WinItem.

**Sua:** Xoa "WinCategory" khoi danh sach Master Data windows.

### 3. Guest endpoint location (Section 4.2)

**Van de:** Doc ghi Guest la "(under Cashier/Tickets)". Thuc te: `Endpoints/Guest/CustomerDisplay/` -- co folder rieng.

**Sua:** Thay bang `| **Guest** | \`Endpoints/Guest/\` | CustomerDisplay | POS |`

---

## P1 -- Thieu / Chua day du

### 4. Report types under-counted (Section 4.1 + 4.5)

**Van de:** Doc ghi "6 loai" + StockAlert. Code thuc te co 9 report tabs: Revenue, DetailedRevenue, Item, Category, TopSeller, Shift, Ingredient Consumption, Stock Alert, ItemSalesDetail.

**Sua:** Cap nhat thanh "9 loai" hoac liet ke day du: Revenue, DetailedRevenue, Item, Category, TopSeller, Shift, Ingredient Consumption, Stock Alert, ItemSalesDetail. Bo "Stock Dashboard + Stock Movements" vao Inventory section.

### 5. Thieu WinAreaMenuCategory (Section 4.1)

**Van de:** `NextERP/components/windows/WinAreaMenuCategory.tsx` ton tai nhung khong co trong danh sach Master Data windows.

**Sua:** Them WinAreaMenuCategory vao Master Data list.

### 6. Missing Devices (Section 4.2, 4.4)

**Van de:** `Endpoints/Erp/Devices/` va `Application/Devices/` ton tai trong code nhung khong duoc liet ke.

**Sua:** Them Erp persona: `| Devices | \`Endpoints/Erp/Devices/\` | Devices | NextERP |`. Them Application folder: `Devices -- Device management`.

### 7. Sales table count (Section 6, Database Schema Overview)

**Van de:** Doc ghi "14 tables" nhung liet ke 15 entity names. TicketInvoiceLine la entity thu 15.

**Sua:** Doi "14 tables" thanh "15 tables" (hoac kiem tra lai entity nao khong phai table). Dem lai so entity file trong Sales: Ticket, TicketItemSum, Order, CartItem, CartItemDetail, OrderItem, OrderItemDetail, PaymentMethod, PaymentTransaction, TicketPaymentDetail, Denomination, EInvoice, CancellationReason, TicketInvoice, TicketInvoiceLine, CashDrawerSession = 16+. Can verify bang EF config nao thuc su la DbSet.

### 8. "Unit" -> "Uom" (Section 6, Database Schema Overview)

**Van de:** Doc viet "Unit" nhung entity trong code la `Uom.cs`.

**Sua:** Doi "Unit" thanh "Uom" de match ten entity thuc te.

---

## P2 -- Khyen nghi (Optional)

### 9. Missing CONFIG scope (Section 5.2)

Them scope `CONFIG` vao bang sync scopes. CLAUDE.md $9 liet ke 6 scopes: MENU, PRICING, FLOOR_PLAN, KITCHEN, ACCESS, CONFIG.

### 10. Application/Abstraction folder name (Section 3)

Doc ghi "Abstractions/" (co 's') nhung ten folder thuc te la "Abstraction/" (khong 's'). Khong can sua tru phi nguoi doc bi nham lan.

---

## Cach thuc hien

1. Mo `/Users/tuyetlangsa/CapstoneProject/docs/05-architecture/System_Overview.md`
2. Fix P0 items truoc (AI Assistant, WinCategory, Guest location)
3. Fix P1 items (report count, missing folders)
4. Optional P2 items

Sau khi sua, chay lai verify de dam bao consistency.
