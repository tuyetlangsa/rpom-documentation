# RPOM — Conceptual ERD

**Project:** Restaurant POS and Operations Management Platform (RPOM)
**Date:** 2026-07-04
**Status:** Reconciled — source code is the truth.
**Scope:** **Conceptual** ERD chỉ — entities + relationships + cardinality. KHÔNG có attributes chi tiết, KHÔNG có PK/FK, KHÔNG có kiểu dữ liệu. Đó là việc của Logical ERD (`docs/02-domain/Logical_ERD.md`).

> **Reconciled 2026-07-04**. 72 tables across 11 domain areas (was 33 entities / 9 areas). Source code (`Rpom.Domain/`) is the truth; see Logical_ERD.md for per-table detail.

---

## 1. Cách đọc tài liệu này

| Section | Bước trong methodology |
|---|---|
| §2 Entity Catalog | Bước 1 (Identify) + Bước 2 (Filter & Classify) |
| §3 Relationships | Bước 3 (Identify Relationships) + Bước 4 (Cardinality) + Bước 5 (Participation) |
| §4 Visual ER Diagrams | Bước 6 (Draw) |

> **Quy tắc vàng:** Conceptual ERD chỉ trả lời "có những THỨ gì + liên quan ra sao". Nếu thấy attribute chi tiết, PK/FK, kiểu dữ liệu → đó đã là Logical/Physical.

---

## 2. Entity Catalog (72 tables, 11 domain areas)

> Entity counts **including junction/sub-detail tables** as modeled in `Rpom.Domain/`. Area G (Staff Scheduling) is planned but not yet implemented. See Logical_ERD.md for the full table list per area.

### 2.1 By Subject Area

| # | Area | Code folder | Entity count approx. |
|---|---|---|---|
| A | Access Control & Staff | `Rpom.Domain/Access/` | 8 |
| B | Restaurant Setup / Spatial | `Rpom.Domain/Restaurant/` | 4 |
| C | Menu & Catalog | `Rpom.Domain/Menu/` | 13 |
| D | Operational Config + Devices/Print/Notify | `Rpom.Domain/Operations/` | 15 |
| E | Sales Transaction / Operations Core | `Rpom.Domain/Sales/` | 17 |
| F | Reservation | `Rpom.Domain/Reservation/` | 2 |
| G | Staff Scheduling | *(planned — not yet in code)* | ~6-7 |
| H | Inventory & Recipe | `Rpom.Domain/Inventory/` | 4 |
| I | AI Operations Assistant | `Rpom.Domain/Ai/` | 5 |
| J | Configuration & Settings | `Rpom.Domain/Configuration/` | 2 |
| — | Audit / Cross-cutting | `Rpom.Domain/Audit/` + `Rpom.Domain/Common/DomainVersion.cs` | 2 |

#### 🟦 A — Access Control & Staff (8)
| Entity | Vai trò |
|---|---|
| **Role** | Label/category cho tài khoản — không carry permission trong schema |
| **Staff Account** | Tài khoản nhân viên — hub entity được tham chiếu bởi mọi area khác |
| **Permission** | Atomic action unit, seeded, không user-editable |
| **Permission Group** | UI grouping của permissions, seeded |
| **Staff Account Permission** | Junction — bảng runtime duy nhất quyết định effective permissions |
| **Module** | Module/page grouping cho page-level authorization |
| **Page** | UI page entity cho page-level access |
| **Staff Account Page Access** | Junction — account ↔ page access override |

#### 🟩 B — Restaurant Setup / Spatial (4)
| Entity | Vai trò |
|---|---|
| **Counter** | Quầy phục vụ — top spatial |
| **Area** | Khu vực — thuộc Counter |
| **Table** | Bàn — thuộc Area; có stored Status (AVAILABLE / OCCUPIED) cho poll efficiency |
| **Table Lock** | Pessimistic operation lock — 1 row per table, TTL 60s |

#### 🟨 C — Menu & Catalog (13)
| Entity | Vai trò |
|---|---|
| **Category** | Cây phân cấp (self-ref), purely organizational |
| **Item** | Universal master cho ALL restaurant items (hàng bán, NVL, SET_MENU...) |
| **Item Category** | Junction unified main + sub categorization với `IsMain` flag |
| **Choice Category** | Nhóm modifier tái dùng — có MinChoice / MaxChoice |
| **Modifier** | Junction ChoiceCategory ↔ Item (modifier IS an Item), với ExtraPrice |
| **Price Table** | Header chiến lược giá — có validity date window |
| **Price Variant** | "Cột giá" — child của PriceTable, điều kiện áp dụng (time, day, area) |
| **Price Entry** | Item × PriceVariant → Price (associative có attribute) |
| **Price Variant Area** | Junction variant ↔ area scope |
| **Set Menu** | 1:1 specialization — existence marks Item as SET_MENU |
| **Set Menu Detail** | DetailType discriminator (COMPONENT / CHOICE_CATEGORY) |
| **UoM** | Unit of Measurement lookup |
| **Area Menu Category** | Junction Area ↔ Category (menu visibility per area) |

#### 🟧 D — Operational Config + Devices/Print/Notify (15)
| Entity | Vai trò |
|---|---|
| **Shift** | Định nghĩa ca làm việc (BeginTime / EndTime) |
| **Kitchen Station** | Bếp con (Bếp Nóng, Bếp Lạnh, Bar...) |
| **Printer** | Máy in — XOR assignment (KITCHEN hoặc CASHIER) |
| **Discount Policy** | Chính sách giảm giá (TICKET_THRESHOLD / QUANTITY_ITEM) |
| **Discount Policy Condition** | Sub-detail — điều kiện tier cho DiscountPolicy |
| **Print Config** | Cấu hình in ấn |
| **Print Template** | Mẫu in (receipt, kitchen ticket) |
| **Print Job** | Queue in — có status lifecycle |
| **Pos Terminal** | Thiết bị POS |
| **Customer Display** | Màn hình khách hàng |
| **Staff Notification** | Notification nội bộ (real-time push) |
| **Notification Read State** | Trạng thái đã đọc của notification |
| **Item Area Lock** | Lock per (Item × Area) cho availability toggle |
| **Ingredient Lock** | System-wide stock-out lock trên nguyên liệu (materials) — không theo Area |
| **Kitchen Order Pin** | Ghim Order lên đầu KDS của một bếp — mỗi bếp ghim độc lập |

#### 🟥 E — Sales Transaction / Operations Core (17)
| Entity | Vai trò |
|---|---|
| **Ticket** | Hoá đơn — entity giao dịch trung tâm. Có Version int cho concurrency |
| **Order** | 1 đợt gửi bếp (batch) — DRAFT / SENT / PROCESSING / DONE / DELETED |
| **Cart Item** | Dòng món trong Order DRAFT (cart, mutable) |
| **Cart Item Detail** | SET_MENU picks trong cart (ComponentType discriminator) |
| **Order Item** | Dòng món sau khi gửi — có kitchen lifecycle (PENDING → PROCESSING → READY → DONE / CANCELLED) |
| **Order Item Detail** | SET_MENU picks sau SEND |
| **Ticket Item Sum** | Pre-aggregated bill display rows — bucket theo pricing dimensions |
| **Ticket Payment Detail** | Giao dịch thanh toán — multi-payment, có status lifecycle |
| **E Invoice** | 1:1 specialization — VAT invoice data capture |
| **Ticket Invoice** | (alternative invoice tracking) |
| **Ticket Invoice Line** | Dòng chi tiết invoice |
| **Payment Transaction** | Transaction log cho payment gateway |
| **Payment Method** | Lookup — CASH / QR |
| **Cancellation Reason** | Lookup — lý do huỷ |
| **Denomination** | Lookup — mệnh giá tiền cho cash count |
| **Cash Drawer Session** | Phiên quầy tiền mặt — 1 OPEN per Counter; có Version int cho concurrency |
| **Cash Drawer Cash Count** | Chi tiết đếm tiền theo mệnh giá — OPENING / CLOSING phase discriminator |

#### 🟪 F — Reservation (2)
| Entity | Vai trò |
|---|---|
| **Reservation** | Đặt bàn qua điện thoại — BOOKED → ARRIVED / CANCELLED |
| **Reservation Table** | Junction — multi-table booking |

#### 🟫 G — Staff Scheduling (planned, ~6-7)
*(Not yet in code. Planned entities: WorkPosition, ScheduleTemplate, ScheduleTemplateLine, Schedule, ScheduleAssignment, StaffWeeklyShiftPreference, ShiftSwapRequest.)*

#### 🟤 H — Inventory & Recipe (4)
| Entity | Vai trò |
|---|---|
| **Item UoM Conversion** | Per-item alternative units với factor về base unit |
| **Bom Line** | Recipe line — sellable Item → material Item (self-ref) |
| **Item Stock** | 1:1 với Item — current quantity + poll cursor |
| **Stock Movement** | Append-only ledger — 5 types (STOCK_IN / ADJUST_IN / ADJUST_OUT / DEDUCT / RETURN_IN) |

#### 🔵 I — AI Operations Assistant (5)
| Entity | Vai trò |
|---|---|
| **AI Conversation** | Session chat — ACTIVE → ENDED |
| **AI Message** | Weak entity — 1 turn trong Conversation |
| **AI Tool Call Log** | Sub-detail — trace mỗi tool invocation |
| **AI Notification** | Proactive push — LOW_STOCK / EOD_SUMMARY |
| **RAG Document Chunk** | Infrastructure chunk + embedding cho RAG |
| *(enums: ConversationStatus, MessageRole, NotificationType, NotificationStatus, ToolCallStatus, RagSourceType)* |

#### ⚙️ J — Configuration & Settings (2)
| Entity | Vai trò |
|---|---|
| **Config Value** | Key-value settings |
| **Rounding Config** | Cấu hình rounding precision |

#### 📋 Audit / Cross-cutting (2)
| Entity | Vai trò |
|---|---|
| **Audit Log** | Polymorphic — mọi business write đều ghi (EntityType, EntityId, Action, Actor, Timestamp, Summary) |
| **Domain Version** | Aggregate snapshot version per logical scope — FE poll cursor cho cross-row change detection |

### 2.2 By Classification

| Class | Count notes |
|---|---|
| **Strong entities** | Majority — each domain area has its own aggregates |
| **Weak / sub-detail** | CartItemDetail, OrderItemDetail, AiMessage, DiscountPolicyCondition, SetMenuDetail, CashDrawerCashCount |
| **Junction (associative)** | StaffAccountPermission, ItemCategory, Modifier, PriceEntry, PriceVariantArea, AreaMenuCategory, ReservationTable, StaffAccountPageAccess, ItemAreaLock |
| **1:1 Specialization** | SetMenu, ItemStock, EInvoice |
| **Append-only ledger** | StockMovement, AuditLog, AiMessage |
| **Lookup / enum-like** | PaymentMethod, CancellationReason, Denomination, UoM, Shift |
| **Cross-cutting** | AuditLog, DomainVersion, ConfigValue, RoundingConfig, NotificationReadState |

### 2.3 Notable design decisions (code-confirmed)

| Decision | Detail |
|---|---|
| **Item is universal master** | No ItemType enum — kind driven by `IsStockable` + `HasRecipe` flags |
| **Modifier IS an Item** | No standalone Modifier table — junction `Modifier` connects ChoiceCategory ↔ Item |
| **Role is label only** | Permissions assigned directly to accounts via `StaffAccountPermission` |
| **Centralized AuditLog** | No `CreatedById` / `UpdatedById` on entity tables |
| **Snapshot pattern** | OrderItem snapshots ItemCode/ItemName/UnitPrice at send time |
| **Polling, not WebSocket** | `UpdatedAt` cursor on transactional tables; no `Version` except Ticket + ScheduleAssignment |
| **SetMenu = 1:1 specialization** | Existence of `SetMenu` row marks Item as SET_MENU |
| **Stock movement service** | `StockMovementService` is sole writer to ItemStock + StockMovement |
| **Kitchen routing simplified** | Direct `Item.KitchenStationId` FK — no per-Area routing (v0.15) |
| **Pricing = 2-level** | PriceTable (strategy header) → PriceVariant ("cột giá" với conditions) → PriceEntry |
| **Configuration** | Separate area (J) — ConfigValue + RoundingConfig for system-wide settings |
| **Devices / print / notify** | Folded into Operations (D) — PosTerminal, CustomerDisplay, PrintConfig/Template/Job, StaffNotification, NotificationReadState |
| **Sales entity count** | Largest area (17) — Ticket hub with Order → CartItem/OrderItem → Payment → Invoice + Cash Drawer Session + Cash Count |

---

## 3. Relationships, Cardinality & Participation

### 3.1 Notation
- `1 : N` — one-to-many
- `N : 1` — many-to-one
- `M : N` — many-to-many (resolved via junction table)
- `0..1` — optional
- Mặc định: mandatory

### 3.2 Per Subject Area

#### 🟦 A — Access Control
| Relationship | Card | Note |
|---|---|---|
| Staff Account **assigned** Role | N : 1 | 1 account = 1 role label |
| Staff Account **grants** Permission | M : N | Via StaffAccountPermission junction |
| Permission **belongs to** Permission Group | N : 1 | System-seeded grouping |
| Staff Account **accesses** Page | M : N | Via StaffAccountPageAccess |

#### 🟩 B — Restaurant Setup
| Relationship | Card | Note |
|---|---|---|
| Counter **has** Areas | 1 : N | |
| Area **has** Tables | 1 : N | |
| Area **menu-shows** Categories | M : N | Via AreaMenuCategory junction |
| Table **locked by** Staff | 0..1 | Via TableLock — TTL 60s |

#### 🟨 C — Menu & Catalog
| Relationship | Card | Note |
|---|---|---|
| Category **parent of** Category | N : 1 | Self-ref tree; parent nullable for root |
| Item **categorized as** Category | M : N | Via ItemCategory junction (1 IsMain=true, 0..N sub) |
| Item (SET_MENU) **contains** Item (SINGLE) | M : N | Via SetMenuDetail (ComponentType = COMPONENT) |
| Item (SET_MENU) **attaches** ChoiceCategory | M : N | Via SetMenuDetail (DetailType = CHOICE_CATEGORY) |
| ChoiceCategory **contains** Modifier Items | M : N | Via Modifier junction |
| Item **priced in** PriceVariant | M : N | Via PriceEntry (assoc + price) |
| PriceTable **owns** PriceVariants | 1 : N | |
| PriceVariant **applies to** Area | M : N | Via PriceVariantArea junction |
| Item **has** UoM | N : 1 | BaseUomId |

#### 🟧 D — Operational Config + Devices
| Relationship | Card | Note |
|---|---|---|
| Printer **assigned to** KitchenStation | N : 0..1 | XOR: KITCHEN type |
| Printer **assigned to** Counter | N : 0..1 | XOR: CASHIER type |
| Item **routes to** KitchenStation | N : 0..1 | Direct FK Item.KitchenStationId |
| DiscountPolicy **has** Conditions | 1 : N | Tiered discount rows |
| PrintConfig **produces** PrintJobs | 1 : N | |
| PrintTemplate **used by** PrintConfig | N : 1 | |
| IngredientLock **locks** Item | 1 : 0..1 | PK = FK = ItemId — system-wide material lock |
| IngredientLock **cascades to** ItemAreaLock | 1 : N | Via IsIngredientLock flag |
| KitchenOrderPin **pins** Order to Station | M : N | Composite PK (KitchenStationId, OrderId) |

#### 🟥 E — Sales Transaction
| Relationship | Card | Note |
|---|---|---|
| Ticket **on** Table | N : 1 | |
| Ticket **scoped to** Counter | N : 1 | Denormalized from Table |
| Ticket **scoped to** Area | N : 1 | Denormalized from Table |
| Ticket **has** Orders | 1 : N | Nhiều đợt gửi |
| Order **has** CartItems | 1 : N | Lúc DRAFT |
| Order **has** OrderItems | 1 : N | Sau SEND |
| CartItem **refs** Item | N : 1 | |
| OrderItem **refs** Item | N : 1 | |
| OrderItem **routed to** KitchenStation | N : 0..1 | Snapshot from Item.KitchenStationId |
| OrderItem (refund) **refs** OrderItem | 0..1 | Self-ref OriginalOrderItemId cho damaged-dish refund |
| Ticket **has** TicketItemSum | 1 : N | Pre-aggregated bill rows |
| Ticket **has** TicketPaymentDetails | 1 : N | Multi-payment |
| Ticket **has** EInvoice | 1 : 0..1 | Optional VAT invoice |
| Ticket **has** TicketInvoice | 1 : 0..1 | Optional invoice |
| Cash Drawer Session **opened by** Staff Account | N : 1 | |
| Cash Drawer Session **at** Counter | N : 1 | |
| Ticket **via** Cash Drawer Session **of** Shift | N : 1 | |

#### 🟪 F — Reservation
| Relationship | Card | Note |
|---|---|---|
| Reservation **booked on** Table(s) | M : N | Via ReservationTable junction |
| Reservation **created by** Staff Account | N : 1 | |
| Reservation **links to** Ticket | N : 0..1 | Khi ARRIVED |

#### 🟫 G — Staff Scheduling *(planned)*
*(Entities not yet in code; relationships per Logical_ERD design.)*

#### 🟤 H — Inventory & Recipe
| Relationship | Card | Note |
|---|---|---|
| Item **has** ItemUomConversion | 1 : N | Per-item alternative units |
| Item (sellable) **defines BOM** Item (material) | M : N | Via BomLine với qty + uom |
| Item **has** ItemStock | 1 : 0..1 | Chỉ stockable items |
| ItemStock **logged by** StockMovement | 1 : N | Append-only ledger |
| StockMovement **references** OrderItem | N : 0..1 | Khi DEDUCT |

#### 🔵 I — AI Operations Assistant
| Relationship | Card | Note |
|---|---|---|
| Staff Account **opens** AI Conversation | 1 : N | |
| AI Conversation **contains** AI Message | 1 : N | Identifying relationship (weak entity) |
| AI Message **has** AI Tool Call Log | 1 : 0..N | Sub-detail |
| Staff Account **receives** AI Notification | 1 : N | |
| AI Notification **references** Item / Counter | N : 0..1 | Polymorphic, NO FK |

### 3.3 Cross-area Hub Entities

| Hub | Đến từ các area |
|---|---|
| **Staff Account** | A (Role), B (TableLock), E (Cash Drawer Session), F (Reservation creator), H (StockMovement creator), I (Conversation owner, Notification recipient) |
| **Item** | C (categories, modifiers, prices), D (KitchenStation routing), E (CartItem, OrderItem), H (ItemStock, ItemUomConversion, BomLine), I (Notification target) |
| **Ticket** | E (Order, Payment, Invoice, TicketItemSum), F (Reservation link), B (Table) |
| **Counter** | B (Area), E (Cash Drawer Session), D (Printer), I (Notification scope) |
| **Area** | B (Counter, Table), C (menu categories, price variants), E (via Table → Ticket) |

---

## 4. Visual ER Diagram — High-level View

> **Conceptual ERD diagram is intentionally high-level.** For the full Mermaid `erDiagram` with all ~70 entities and Crow's-foot notation, see `Logical_ERD.md` §4 and the canonical `.dbml` file.
>
> **Key structural groups:**
> - **Sales hub** (Ticket → Order → CartItem/OrderItem → TicketPaymentDetail) — largest cluster (~17 tables)
> - **Menu hub** (Item → Category/SetMenu/PriceEntry/Modifier) — most interconnected (~13 tables)
> - **Operations** (KitchenStation, Printer, DiscountPolicy, PrintConfig/Job, PosTerminal, StaffNotification, IngredientLock, KitchenOrderPin) — diverse device + config, ingredient locking, KDS pinning (15 tables)
> - **Access** (StaffAccount, Role, Permission, Module, Page) — RBAC core + page auth (~8 tables)
> - **Spatial chain** (Counter → Area → Table + TableLock) — linear hierarchy (~4 tables)
> - **Inventory + Recipe** (ItemStock, StockMovement, BomLine, ItemUomConversion) — append-only ledger + recipe graph (~4 tables)
> - **AI** (Conversation → Message → ToolCallLog, Notification, RagChunk) — chat + proactive push (5 domain tables)
> - **Configuration** (ConfigValue, RoundingConfig) — key-value settings (~2 tables)
> - **Audit** (AuditLog) — cross-cutting polymorphic (~1 table)
> - **Reservation** (Reservation + ReservationTable) — phone booking (~2 tables)
> - **Scheduling** (planned — ~6-7 tables)

### 4.1 Conceptual entity-relationship summary (simplified)

```
═══════════════════════════════════════════════════
  HIỆN THỰC (code-confirmed):
═══════════════════════════════════════════════════

A — Access
  Role ──1:N── StaffAccount ──M:N── Permission
                                    ──M:N── Page (page auth)

B — Spatial
  Counter ──1:N── Area ──1:N── Table ──1:0..1── TableLock

C — Menu
  Item ──M:N── Category          (qua ItemCategory)
       ──1:1── SetMenu ──1:N── SetMenuDetail (Component/Choice)
       ──M:N── ChoiceCategory    (qua Modifier)
       ──M:N── PriceVariant      (qua PriceEntry)
  PriceTable ──1:N── PriceVariant
  Area ──M:N── Category          (qua AreaMenuCategory)

D — Operations
  KitchenStation ──0..1── Printer (XOR)
  Counter         ──0..1── Printer (XOR)
  Item ──N:0..1── KitchenStation  (direct FK)
  DiscountPolicy ──1:N── DiscountPolicyCondition
  IngredientLock ──1:0..1── Item  (system-wide material stock-out; PK=FK)
  KitchenOrderPin ──M:N── (KitchenStation, Order)

E — Sales
  Table ──1:N── Ticket ──1:N── Order ──1:N── CartItem (DRAFT)
                                  ──1:N── OrderItem (SENT)
                            ──1:N── TicketItemSum
                            ──1:N── TicketPaymentDetail
                            ──1:0..1── EInvoice
  OrderItem ──0..1── OrderItem (refund self-ref)
  CashDrawerSession ──N:1── StaffAccount
  CashDrawerSession ──N:1── Counter
  CashDrawerSession ──1:N── CashDrawerCashCount

F — Reservation
  Reservation ──M:N── Table (qua ReservationTable)
              ──N:0..1── Ticket

H — Inventory
  Item ──1:0..1── ItemStock
       ──1:N── ItemUomConversion
       ──1:N── BomLine (self-ref)
  ItemStock ──1:N── StockMovement

I — AI
  StaffAccount ──1:N── AiConversation ──1:N── AiMessage
                                                     ──0..N── AiToolCallLog
  StaffAccount ──1:N── AiNotification

J — Config
  ConfigValue, RoundingConfig

— Audit
  AuditLog (polymorphic — no FK relationships)


═══════════════════════════════════════════════════
  PLANNED (not yet in code):
═══════════════════════════════════════════════════

G — Staff Scheduling (future)
  ScheduleTemplate ──1:N── Schedule
  Schedule ──1:N── ScheduleAssignment
  WorkPosition ──1:N── StaffAccount (default position)
  StaffAccount ──M:N── Shift (preference)
  ScheduleAssignment ──1:N── ShiftSwapRequest
```

---

## 5. Next Steps

1. **Logical ERD** (`docs/02-domain/Logical_ERD.md`) — full per-table rationale, all attributes, PK/FK, indexes, polling strategy, cross-area dependency matrix
2. **Physical schema** — SQL script, EF Core migrations, stored procedures
3. **Area G** — Staff Scheduling implementation (entities + business logic)

---

## Appendix — Mapping: Subject Area → Code Folder

| Subject Area | Domain folder | Count |
|---|---|---|
| A — Access Control | `Rpom.Domain/Access/` | 8 |
| B — Restaurant Setup / Spatial | `Rpom.Domain/Restaurant/` | 4 |
| C — Menu & Catalog | `Rpom.Domain/Menu/` | 13 |
| D — Operations Config + Devices | `Rpom.Domain/Operations/` | 15 |
| E — Sales Transaction | `Rpom.Domain/Sales/` | 17 |
| F — Reservation | `Rpom.Domain/Reservation/` | 2 |
| G — Staff Scheduling | *(planned)* | ~6-7 |
| H — Inventory & Recipe | `Rpom.Domain/Inventory/` | 4 |
| I — AI Operations Assistant | `Rpom.Domain/Ai/` | 5 |
| J — Configuration & Settings | `Rpom.Domain/Configuration/` | 2 |
| — Audit / Cross-cutting | `Rpom.Domain/Audit/` + `Rpom.Domain/Common/DomainVersion.cs` | 2 |

---

**Document Status:** Reconciled against source code — 2026-07-04
**Last Updated:** 2026-07-04 — Rewritten from 33 entities / 9 areas to 72 tables / 11 domain areas matching `Rpom.Domain` folder structure.
