# KF3 — Restaurant Configuration & Reports

## User Stories & Use Cases per Actor

**Project:** Restaurant POS and Operations Management Platform (RPOM)
**Key Feature:** KF3 — Restaurant Configuration (master data) + Reports + AI Operations Assistant
**Document type:** Requirements artefact — feeds into Use Case Diagrams and implementation backlog
**Document version:** v3 — reconciled against source code

> **Reconciled 2026-07-04** against Application handlers + API endpoints. Source code is the truth.

---

## 1. Actor Overview

| Actor | Role / Scope in KF3 | Subsystem(s) used |
|---|---|---|
| **Owner** *(restaurant owner — primary user)* | Setup toàn bộ master data ban đầu + duy trì khi có thay đổi. Là người "chủ" nhà hàng hoặc người được uỷ quyền cao nhất trong nội bộ nhà hàng. **Owner có toàn bộ permissions của Manager** + full master data manage + access control. | ERP Web (`admin.rpom.com`) |
| **Manager** | Xem báo cáo + **AI Operations Assistant** (chat sidebar, hỏi câu hỏi operational, nhận proactive AI notifications — low-stock alert, end-of-day summary) + có thể sửa master data hạn chế nếu được Owner grant. Manager là subset điển hình của Owner. | ERP Web — reports section + AI sidebar + limited master data |
| **Admin (vendor)** *(software vendor)* | Provision tenant mới, support khách, configure hardware-level. **Admin có Owner permissions + Platform permissions (vendor-only)**. Trong daily flow KF3 KHÔNG xuất hiện — chỉ ở bước onboarding. | Platform Admin Portal *(riêng, không phải `admin.rpom.com`)* |
| **System** | Validate dependencies (không cho xoá category có items), aggregate data cho reports, generate charts, route AI requests, run proactive AI triggers, write audit log, enforce master-data integrity constraints | All ERP Web flows |
| **AI Operations Assistant** *(LLM agent — integrated)* | Nhận natural-language question từ Manager/Owner, sử dụng whitelisted tool layer (~10 tools) cho live data + RAG layer (pgvector trên Glossary/BR/Process Playbook), trả lời multi-turn. Được kích hoạt từ cron triggers cho proactive notifications. Spec đầy đủ: file spec riêng ở `04-specs/`. | AI service endpoint + tool layer (API server) + vector DB (pgvector) |

### Role Hierarchy (from code — `Roles.cs`)

Role là **label only** — không carry permissions. Permissions assigned per-account via `StaffAccountPermission`.

| Code | Name | System role |
|---|---|---|
| `OWNER` | Owner | Yes |
| `MANAGER` | Manager | Yes |
| `ADMIN_VENDOR` | Admin Vendor | Yes |
| *(custom)* | Custom roles | No |

---

## 2. User Stories per Actor

### 2.1. Owner *(primary master data user)*

#### 2.1.1. Spatial Layout (Counter / Area / Table)

| ID | User Story |
|---|---|
| US-OWN-LT-01 | Là Owner, tôi muốn **CRUD Counters** (Quầy) — top-level service stations, để định nghĩa các điểm phục vụ (Lễ Tân, VIP, Sân vườn, Bar). |
| US-OWN-LT-02 | Là Owner, tôi muốn **CRUD Areas (Khu)** và attach vào Counter khi tạo, để duy trì hierarchy Counter → Area → Table. |
| US-OWN-LT-03 | Là Owner, tôi muốn **configure ServiceChargePercent + ServiceChargeVatPercent cho từng Area** riêng biệt, để áp dụng phí dịch vụ + VAT trên SC phù hợp từng khu. **[PARTIAL — data model exists (seeder-only), no API/UI for Owner management yet]** |
| US-OWN-LT-04 | Là Owner, tôi muốn **assign menu_path cho Area** — chọn Categories sẽ hiển thị khi order trong khu đó (AreaMenuCategory), để filter menu theo khu vực. |
| US-OWN-LT-05 | Là Owner, tôi muốn **CRUD Tables** với code, seat count, area, để quản lý chỗ ngồi. |
| US-OWN-LT-06 | Là Owner, tôi muốn **batch create tables** cùng lúc, để tạo nhanh nhiều bàn trong 1 area. |

#### 2.1.2. Menu Setup

| ID | User Story |
|---|---|
| US-OWN-MN-01 | Là Owner, tôi muốn **CRUD Categories** dạng cây phân cấp (parent → child) với Path denormalized, không giới hạn độ sâu, để tổ chức menu. |
| US-OWN-MN-02 | Là Owner, tôi muốn **CRUD Units of Measurement** (Tô, Đĩa, Ly, Kg...), để gán cho items. |
| US-OWN-MN-03 | Là Owner, tôi muốn **CRUD Menu Items** với basic info (code, name, base_uom, vat%, kitchen_station, is_stockable, has_recipe), **main_category + nhiều sub_categories**, để build catalog món. |
| US-OWN-MN-04 | Là Owner, tôi muốn **toggle item type -> SET_MENU**, hệ thống unlock configure section (Main Components + Choice Categories), để define combo/set. |
| US-OWN-MN-05 | Là Owner khi configure SET_MENU, tôi muốn **thêm Main Components** (chọn items khác, qty + is_fixed flag), để định nghĩa thành phần có trong set. |
| US-OWN-MN-06 | Là Owner khi configure SET_MENU, tôi muốn **attach Choice Categories** reusable (vd attach "Sốt" + "Đồ uống kèm"), để khách order set được chọn modifier. |
| US-OWN-MN-07 | Là Owner, tôi muốn **CRUD Choice Categories** (min_choice, max_choice cấp group), để định nghĩa rule lựa chọn. |
| US-OWN-MN-08 | Là Owner trong Choice Category, tôi muốn **CRUD Modifiers** — inline-editable rows (ItemId, extra_price, min/max per modifier, display order), để define lựa chọn cụ thể. |
| US-OWN-MN-09 | Là Owner, tôi muốn **toggle is_active cho item** — disable item toàn hệ thống (không xuất hiện ở bất kỳ subsystem nào, history cũ giữ nguyên), để retire item vĩnh viễn. |

#### 2.1.3. Pricing

| ID | User Story |
|---|---|
| US-OWN-PR-01 | Là Owner, tôi muốn **CRUD Price Tables** (vd "Bảng giá thường", "Happy Hour", "Lễ Tết"), để hỗ trợ nhiều chiến lược pricing. |
| US-OWN-PR-02 | Là Owner trong 1 Price Table, tôi muốn **CRUD Price Variants** — mỗi variant có time slot (BeginTime/EndTime), DayMask (bitmask ngày trong tuần), area scope (PriceVariantArea), để pricing tự đổi theo điều kiện. |
| US-OWN-PR-03 | Là Owner trong 1 Price Variant, tôi muốn **upsert Price Entries** — gán giá cho từng item, để có giá cụ thể cho variant đó. |
| US-OWN-PR-04 | Là Owner, tôi muốn **activate/deactivate Price Tables / Price Variants**, để bật/tắt theo mùa hoặc campaign. |

#### 2.1.4. Tax & Service Charge

| ID | User Story |
|---|---|
| US-OWN-TX-01 | Là Owner, tôi muốn **set VAT% per Item** (`Item.VatPercent`), để config thuế riêng từng món. |
| US-OWN-TX-02 | Là Owner, tôi muốn **configure ServiceChargePercent + ServiceChargeVatPercent per Area**, để control SC theo khu. |

#### 2.1.5. Payment Methods

| ID | User Story |
|---|---|
| US-OWN-PY-01 | Là Owner, tôi muốn **manage Payment Methods** (Cash/QR), để control kênh thanh toán. |

> **Ghi chú:** Payment Method CRUD endpoints (List/Get/Update) chưa implemented trong v1. Entity `PaymentMethod.cs` và `PaymentMethodCodes.cs` tồn tại trong Domain, nhưng chưa có handler hoặc endpoint nào cho Owner quản lý payment method. Payment methods hiện tại được hardcoded/seeded. Xem Open Items §8. [DEFERRED]

#### 2.1.6. Shifts (master data definition)

| ID | User Story |
|---|---|
| US-OWN-SH-01 | Là Owner, tôi muốn **CRUD Shifts** (code: S_MORNING/S_AFTERNOON/S_NIGHT, BeginTime, EndTime, IsNextDay), để define ca làm việc. |

#### 2.1.7. Kitchen Stations

| ID | User Story |
|---|---|
| US-OWN-KS-01 | Là Owner, tôi muốn **CRUD Kitchen Stations** (Bếp Nóng, Bếp Lạnh, Bar...), để phân loại khu vực nấu. |

#### 2.1.8. Printers & Print Templates

| ID | User Story |
|---|---|
| US-OWN-PT-01 | Là Owner, tôi muốn **register POS Terminals** cho từng Counter (PosTerminal), để hệ thống biết thiết bị POS vật lý. |
| US-OWN-PT-02 | Là Owner, tôi muốn **register Customer Displays** (màn hình khách) gắn với PosTerminal, để hiển thị thông tin bàn. |
| US-OWN-PT-03 | Là Owner, tôi muốn **upload/list/delete Print Templates** (.repx) cho mỗi print type, để tuỳ chỉnh hoá đơn. |
| US-OWN-PT-04 | Là Owner, tôi muốn **xem device status** (online/offline) của PosTerminal + CustomerDisplay. |

#### 2.1.9. Cancellation Reasons

| ID | User Story |
|---|---|
| US-OWN-CR-01 | Là Owner, tôi muốn **CRUD Cancellation Reasons** (code, name) dùng chung cho cancel order item + cancel reservation, để standardize lý do huỷ. |

#### 2.1.10. Discount Policies

| ID | User Story |
|---|---|
| US-OWN-DC-01 | Là Owner, tôi muốn **CRUD Discount Policies** với multiple conditions (TICKET_THRESHOLD / QUANTITY_ITEM), để áp dụng giảm giá theo bill hoặc theo item. |
| US-OWN-DC-02 | Là Owner, tôi muốn **config policy** với `IsAutoApply`, `DaysOfWeek`, `IsActive`, để control khi nào policy có hiệu lực. |
| US-OWN-DC-03 | Là Owner, tôi muốn **config condition** với applyType = PERCENT hoặc FIXED, với threshold amount / item qty threshold / area scope, để linh hoạt điều kiện. |

#### 2.1.11. Ingredient / BOM / Stock

| ID | User Story |
|---|---|
| US-OWN-IV-01 | Là Owner, tôi muốn **mark Item is_stockable** và set `LowStockThreshold`, để khai báo NVL cần track tồn kho. |
| US-OWN-IV-02 | Là Owner, tôi muốn **định nghĩa BOM** — liệt kê material + qty + uom cho sellable item has_recipe=true, để hệ thống tự trừ kho khi món được nấu. |
| US-OWN-IV-03 | Là Owner, tôi muốn **CRUD ItemUomConversion** — đơn vị quy đổi (vd 1 bao = 25 kg) cho từng item, để nhập/xuất bằng đơn vị nào cũng được. |
| US-OWN-IV-04 | Là Owner, tôi muốn **nhập kho thủ công** (STOCK_IN) — nhập số lượng, chọn uom, hệ thống tự convert về base unit. |
| US-OWN-IV-05 | Là Owner, tôi muốn **điều chỉnh tồn** (ADJUST_IN / ADJUST_OUT) kèm lý do bắt buộc, để xử lý hao hụt / kiểm kê. |
| US-OWN-IV-06 | Là Owner, tôi muốn **xem stock dashboard** — current_qty, low_stock_threshold, last movement, filter low stock, để biết cần nhập thêm NVL nào. |
| US-OWN-IV-07 | Là Owner, tôi muốn **xem lịch sử StockMovement** — paginated, filter by item / movement type / date range, để audit trail. |

#### 2.1.12. Config

| ID | User Story |
|---|---|
| US-OWN-CF-01 | Là Owner, tôi muốn **xem và sửa ConfigValues** (system-wide configuration codes), để tuỳ chỉnh hệ thống. |
| US-OWN-CF-02 | Là Owner, tôi muốn **sửa RoundingConfig** (số chữ số làm tròn cho từng keyCode), để control precision tính tiền. |

### 2.2. Manager *(Reports + AI Operations Assistant)*

| ID | User Story |
|---|---|
| US-MGR-RPT-01 | Là Manager, tôi muốn **xem Overall Revenue Report** với 6 metric groups (revenue, volume, discount, payment, operational, comparison) + breakdown by day/week/month, để nắm doanh thu tổng quan. |
| US-MGR-RPT-02 | Là Manager, tôi muốn **xem Detailed Revenue Report** — danh sách bills đã hoàn thành (paged, sortable), để xem từng giao dịch. |
| US-MGR-RPT-03 | Là Manager, tôi muốn **xem Item Report** — qty sold + revenue per item, để biết món nào bán chạy/chậm. |
| US-MGR-RPT-04 | Là Manager, tôi muốn **xem Category Report** — revenue by category (bar/pie chart), để hiểu cơ cấu doanh thu. |
| US-MGR-RPT-05 | Là Manager, tôi muốn **xem Top Seller Report** — ranked by revenue hoặc quantity, % of total, để focus marketing/inventory. |
| US-MGR-RPT-06 | Là Manager, tôi muốn **xem Item Sales Detail** — drill-down vào từng bill có chứa item cụ thể, để xem lịch sử bán của item. |
| US-MGR-RPT-07 | Là Manager, tôi muốn **xem Shift Report** — per CashDrawerSession (opening/expected/actual cash, variance, total bills), để đánh giá ca thu ngân. |
| US-MGR-RPT-08 | Là Manager, tôi muốn **apply common filters** (date range, counter, area, shift, category) cho mọi report, để slice data. |
| US-MGR-RPT-09 | Là Manager, tôi muốn **export Report ra Excel hoặc PDF** giữ nguyên filter context, để gửi báo cáo. |
| US-MGR-RPT-10 | Là Manager, tôi muốn **xem Ingredient Consumption Report** — total DEDUCT của mỗi ingredient, filter by item/category, để biết NVL nào tiêu thụ nhiều. |
| US-MGR-RPT-11 | Là Manager, tôi muốn **xem Stock Alert Dashboard** — stockable items với current_qty, highlight items dưới threshold và items âm tồn. |
| US-MGR-RPT-12 | Là Manager, tôi muốn **mở AI Operations Assistant chat sidebar** từ bất kỳ ERP Web screen nào (icon chat), để hỏi AI câu hỏi vận hành. **[DEFERRED]** |
| US-MGR-RPT-13 | Là Manager, tôi muốn **đặt câu hỏi natural language tiếng Việt**, AI gọi tool phù hợp (getSalesByPeriod, getStockLevel...) để lấy live data + trả lời có dẫn nguồn. **[DEFERRED]** |
| US-MGR-RPT-14 | Là Manager, tôi muốn **follow-up multi-turn** — AI giữ context conversation qua AiConversation + AiMessage. **[DEFERRED]** |
| US-MGR-RPT-15 | Là Manager, tôi muốn **AI từ chối câu hỏi ngoài scope** — nếu không có data, AI nói rõ thay vì hallucinate. **[DEFERRED]** |
| US-MGR-RPT-16 | Là Manager, tôi muốn **nhận proactive low-stock alert** từ AI — cron 30 phút/lần: AI quét stock, phân tích consumption rate, predict stockout, push AiNotification. **[DEFERRED]** |
| US-MGR-RPT-17 | Là Manager, tôi muốn **nhận end-of-day summary** từ AI vào 18:00 — tóm tắt doanh thu, top sellers, anomalies, forecast. **[DEFERRED]** |
| US-MGR-RPT-18 | Là Manager, tôi muốn **AI tôn trọng RBAC** — tool layer check permission của calling user trước khi trả data (AiToolCallLog.Status = REJECTED_PERMISSION). **[DEFERRED]** |

### 2.3. Admin (vendor) *(peripheral, only at onboarding)*

| ID | User Story |
|---|---|
| US-VAD-01 | Là Admin (vendor), tôi muốn **provision restaurant tenant mới** — seed Permission Catalog, Groups, Predefined Roles, Default configs, để Owner có sẵn structure khi nhận bàn giao. |
| US-VAD-02 | Là Admin (vendor), tôi muốn **tạo Owner account đầu tiên** khi onboard, để Owner login + setup master data. |

### 2.4. System (automated)

| ID | User Story |
|---|---|
| US-SYS-K3-01 | System phải **validate dependencies trước delete** (category có items, counter có areas, item có price entries → block delete). |
| US-SYS-K3-02 | System phải **validate business rules** (SetMenu không reference chính nó, ChoiceCategory min_choice ≤ max_choice, modifier min ≤ max, price không âm). |
| US-SYS-K3-03 | System phải **query + aggregate data realtime** cho mỗi báo cáo dựa trên filter, để Manager xem chart luôn fresh. |
| US-SYS-K3-04 | System phải **render charts** ở client, để Manager interact (zoom, hover). |
| US-SYS-K3-05 | System phải **generate Excel/PDF export files** via `IReportExportService`, để Manager download. |
| US-SYS-K3-06 | System phải **write audit log** cho mọi master data change (CREATE, UPDATE, DELETE), để compliance. |
| US-SYS-K3-07 | System phải **enforce permission check ở mọi endpoint** — use `Permissions.cs` codes with `.RequireAuthorization()`. |
| US-SYS-K3-08 | System phải **seed Permission Catalog + Permission Groups + Predefined Roles** khi deploy lần đầu (AccessSeeder). |
| US-SYS-K3-09 | System phải **bump DomainVersion** (Menu, Pricing, FloorPlan, Config...) sau mọi mutation, để polling client biết refresh. |
| US-SYS-K3-10 | System phải **route AI request** — nhận question, gọi LLM, check permissions via tool layer, return response. |
| US-SYS-K3-11 | System phải **re-index RAG vector store** — lưu RagDocumentChunk với pgvector embedding cho semantic search. |

---

## 3. Use Cases Catalog (organised by category)

### A. Spatial Layout — Counters
| UC | Name | Endpoint | Handler class |
|---|---|---|---|
| UC-LT-01 | List Counters | `GET /api/counters` | `ListCounters.Query` |
| UC-LT-02 | Get Counter | `GET /api/counters/{id:int}` | `GetCounter.Query` |
| UC-LT-03 | Create Counter | `POST /api/counters` | `CreateCounter.Command` |
| UC-LT-04 | Update Counter | `PUT /api/counters/{id:int}` | `UpdateCounter.Command` |
| UC-LT-05 | Delete Counter | `DELETE /api/counters/{id:int}` | `DeleteCounter.Command` |

### B. Spatial Layout — Areas
| UC | Name | Endpoint | Handler class |
|---|---|---|---|
| UC-LT-06 | List Areas | `GET /api/areas` | `ListAreas.Query` |
| UC-LT-07 | Get Area | `GET /api/areas/{id:int}` | `GetArea.Query` |
| UC-LT-08 | Create Area | `POST /api/areas` | `CreateArea.Command` |
| UC-LT-09 | Update Area (SC% + VAT on SC) | `PUT /api/areas/{id:int}` | `UpdateArea.Command` |
| UC-LT-10 | Delete Area | `DELETE /api/areas/{id:int}` | `DeleteArea.Command` |
| UC-LT-11 | Get Area Menu Categories | `GET /api/areas/{areaId:int}/menu-categories` | `GetAreaMenuCategories.Query` |
| UC-LT-12 | Set Area Menu Categories | `PUT /api/areas/{areaId:int}/menu-categories` | `SetAreaMenuCategories.Command` |

### C. Spatial Layout — Tables
| UC | Name | Endpoint | Handler class |
|---|---|---|---|
| UC-LT-13 | List Tables | `GET /api/tables` | `ListTables.Query` |
| UC-LT-14 | Get Table | `GET /api/tables/{id:int}` | `GetTable.Query` |
| UC-LT-15 | Create Table | `POST /api/tables` | `CreateTable.Command` |
| UC-LT-16 | Update Table | `PUT /api/tables/{id:int}` | `UpdateTable.Command` |
| UC-LT-17 | Delete Table | `DELETE /api/tables/{id:int}` | `DeleteTable.Command` |
| UC-LT-18 | Batch Create Tables | `POST /api/tables/batch` | `BatchCreateTables.Command` |

### D. Menu — Categories
| UC | Name | Endpoint | Handler class |
|---|---|---|---|
| UC-MN-01 | List Categories | `GET /api/categories` | `ListCategories.Query` |
| UC-MN-02 | Get Category | `GET /api/categories/{id:int}` | `GetCategory.Query` |
| UC-MN-03 | Create Category | `POST /api/categories` | `CreateCategory.Command` |
| UC-MN-04 | Update Category | `PUT /api/categories/{id:int}` | `UpdateCategory.Command` |
| UC-MN-05 | Delete Category | `DELETE /api/categories/{id:int}` | `DeleteCategory.Command` |

### E. Menu — Units of Measurement
| UC | Name | Endpoint | Handler class |
|---|---|---|---|
| UC-MN-06 | List UoMs | `GET /api/uoms` | `ListUoms.Query` |
| UC-MN-07 | Get UoM | `GET /api/uoms/{id:int}` | `GetUom.Query` |
| UC-MN-08 | Create UoM | `POST /api/uoms` | `CreateUom.Command` |
| UC-MN-09 | Update UoM | `PUT /api/uoms/{id:int}` | `UpdateUom.Command` |
| UC-MN-10 | Delete UoM | `DELETE /api/uoms/{id:int}` | `DeleteUom.Command` |

### F. Menu — Items
| UC | Name | Endpoint | Handler class |
|---|---|---|---|
| UC-MN-11 | List Items (paged, filter category/search/active) | `GET /api/items` | `ListItems.Query` |
| UC-MN-12 | Get Item | `GET /api/items/{id:int}` | `GetItem.Query` |
| UC-MN-13 | Create Item | `POST /api/items` | `CreateItem.Command` |
| UC-MN-14 | Update Item | `PUT /api/items/{id:int}` | `UpdateItem.Command` |
| UC-MN-15 | Delete Item | `DELETE /api/items/{id:int}` | `DeleteItem.Command` |

### G. Menu — Choice Categories & Modifiers
| UC | Name | Endpoint | Handler class |
|---|---|---|---|
| UC-MN-16 | List Choice Categories | `GET /api/choice-categories` | `ListChoiceCategories.Query` |
| UC-MN-17 | Get Choice Category | `GET /api/choice-categories/{id:int}` | `GetChoiceCategory.Query` |
| UC-MN-18 | Create Choice Category | `POST /api/choice-categories` | `CreateChoiceCategory.Command` |
| UC-MN-19 | Update Choice Category | `PUT /api/choice-categories/{id:int}` | `UpdateChoiceCategory.Command` |
| UC-MN-20 | Delete Choice Category | `DELETE /api/choice-categories/{id:int}` | `DeleteChoiceCategory.Command` |
| UC-MN-21 | Set Modifiers (replace-all) | `PUT /api/choice-categories/{id:int}/modifiers` | `SetModifiers.Command` |

### H. Menu — Set Menu
| UC | Name | Endpoint | Handler class |
|---|---|---|---|
| UC-MN-22 | Get Set Menu config | `GET /api/items/{itemId:int}/set-menu` | `GetSetMenu.Query` |
| UC-MN-23 | Upsert Set Menu (components + choice categories) | `PUT /api/items/{itemId:int}/set-menu` | `UpsertSetMenu.Command` |
| UC-MN-24 | Delete Set Menu | `DELETE /api/items/{itemId:int}/set-menu` | `DeleteSetMenu.Command` |

### I. Pricing
| UC | Name | Endpoint | Handler class |
|---|---|---|---|
| UC-PR-01 | List Price Tables | `GET /api/price-tables` | `ListPriceTables.Query` |
| UC-PR-02 | Get Price Table | `GET /api/price-tables/{id:int}` | `GetPriceTable.Query` |
| UC-PR-03 | Create Price Table | `POST /api/price-tables` | `CreatePriceTable.Command` |
| UC-PR-04 | Update Price Table | `PUT /api/price-tables/{id:int}` | `UpdatePriceTable.Command` |
| UC-PR-05 | Delete Price Table | `DELETE /api/price-tables/{id:int}` | `DeletePriceTable.Command` |
| UC-PR-06 | List Price Variants (per table) | `GET /api/price-tables/{priceTableId:int}/variants` | `ListPriceVariants.Query` |
| UC-PR-07 | Create Price Variant (with areas + time slot) | `POST /api/price-tables/{priceTableId:int}/variants` | `CreatePriceVariant.Command` |
| UC-PR-08 | Update Price Variant | `PUT /api/price-variants/{id:int}` | `UpdatePriceVariant.Command` |
| UC-PR-09 | Delete Price Variant | `DELETE /api/price-variants/{id:int}` | `DeletePriceVariant.Command` |
| UC-PR-10 | List Price Entries (per variant) | `GET /api/price-variants/{priceVariantId:int}/entries` | `ListPriceEntries.Query` |
| UC-PR-11 | Upsert Price Entries (replace-all per variant) | `PUT /api/price-variants/{priceVariantId:int}/entries` | `UpsertPriceEntries.Command` |

### J. Discount Policies
| UC | Name | Endpoint | Handler class |
|---|---|---|---|
| UC-DC-01 | List Discount Policies | `GET /api/discount-policies` | `ListDiscountPolicies.Query` |
| UC-DC-02 | Get Discount Policy | `GET /api/discount-policies/{id:int}` | `GetDiscountPolicy.Query` |
| UC-DC-03 | Create Discount Policy (with conditions) | `POST /api/discount-policies` | `CreateDiscountPolicy.Command` |
| UC-DC-04 | Update Discount Policy | `PUT /api/discount-policies/{id:int}` | `UpdateDiscountPolicy.Command` |
| UC-DC-05 | Delete Discount Policy | `DELETE /api/discount-policies/{id:int}` | `DeleteDiscountPolicy.Command` |

### K. Kitchen Stations
| UC | Name | Endpoint | Handler class |
|---|---|---|---|
| UC-KS-01 | List Kitchen Stations | `GET /api/kitchen-stations` | `ListKitchenStations.Query` |
| UC-KS-02 | Get Kitchen Station | `GET /api/kitchen-stations/{id:int}` | `GetKitchenStation.Query` |
| UC-KS-03 | Create Kitchen Station | `POST /api/kitchen-stations` | `CreateKitchenStation.Command` |
| UC-KS-04 | Update Kitchen Station | `PUT /api/kitchen-stations/{id:int}` | `UpdateKitchenStation.Command` |
| UC-KS-05 | Delete Kitchen Station | `DELETE /api/kitchen-stations/{id:int}` | `DeleteKitchenStation.Command` |

### L. Shifts (master data)
| UC | Name | Endpoint | Handler class |
|---|---|---|---|
| UC-SH-01 | List Shifts | `GET /api/shifts` | `ListShifts.Query` |
| UC-SH-02 | Create / Update / Delete Shift | `POST/PUT/DELETE /api/shifts[/{id}]` | `CreateShift` / `UpdateShift` / `DeleteShift` |

### M. Devices (PosTerminals + CustomerDisplays)
| UC | Name | Endpoint | Handler class |
|---|---|---|---|
| UC-DV-01 | List / Register / Update PosTerminals | `GET/POST/PUT/DELETE /api/pos-terminals[/{id}]` | CRUD handlers |
| UC-DV-02 | List / Register / Update CustomerDisplays | `GET/POST/PUT/DELETE /api/customer-displays[/{id}]` | CRUD handlers |
| UC-DV-03 | Get Device Status (all devices online/offline) | `GET /api/devices/status` | `GetDeviceStatus.Query` |

### N. Print Templates

> Handler directory: `Rpom.Application/Printing/` (not `PrintTemplates` — endpoint and class names already match code)

| UC | Name | Endpoint | Handler class |
|---|---|---|---|
| UC-PT-01 | List Print Templates | `GET /api/erp/print-templates` | `ListPrintTemplates.Query` |
| UC-PT-02 | Upload Print Template (.repx) | `POST /api/erp/print-templates` | `UploadPrintTemplate.Command` |
| UC-PT-03 | Delete Print Template | `DELETE /api/erp/print-templates/{id:int}` | `DeletePrintTemplate.Command` |

### O. Cancellation Reasons
| UC | Name | Endpoint | Handler class |
|---|---|---|---|
| UC-CR-01 | CRUD Cancellation Reasons | `GET/POST/PUT/DELETE /api/cancellation-reasons[/{id}]` | CRUD handlers |

### P. Inventory / BOM
| UC | Name | Endpoint | Handler class |
|---|---|---|---|
| UC-IV-01 | Create Stock Movement (STOCK_IN/ADJUST_IN/ADJUST_OUT) | `POST /api/stock-movements` | `CreateStockMovement.Command` |
| UC-IV-02 | Get Stock Dashboard (current qty, low stock filter) | `GET /api/inventory/stock` | `GetStockDashboard.Query` |
| UC-IV-03 | List Stock Movements (paginated, filtered) | `GET /api/stock-movements` | `ListStockMovements.Query` |
| UC-IV-04 | CRUD BOM Lines (per item) | `GET/POST/PUT/DELETE /api/items/{itemId:int}/bom[/{id}]` | CRUD handlers |
| UC-IV-05 | CRUD UoM Conversions (per item) | `GET/POST/PUT/DELETE /api/items/{itemId:int}/uom-conversions[/{id}]` | CRUD handlers |

### Q. Reports
| UC | Name | Endpoint | Handler class |
|---|---|---|---|
| UC-RP-01 | View Overall Revenue Report | `GET /api/reports/revenue` | `RevenueReport.Query` |
| UC-RP-02 | View Detailed Revenue Report | `GET /api/reports/revenue/detail` | `DetailedRevenueReport.Query` |
| UC-RP-03 | View Item Report | `GET /api/reports/items` | `ItemReport.Query` |
| UC-RP-04 | View Category Report | `GET /api/reports/categories` | `CategoryReport.Query` |
| UC-RP-05 | View Top Seller Report | `GET /api/reports/top-sellers` | `TopSellerReport.Query` |
| UC-RP-06 | View Item Sales Detail (drill-down per item) | `GET /api/reports/items/detail` | `ItemSalesDetail.Query` |
| UC-RP-07 | View Shift Report | `GET /api/reports/shift` | `ShiftReport.Query` |
| UC-RP-08 | View Ingredient Consumption Report | `GET /api/reports/ingredient-consumption` | `IngredientConsumption.Query` |
| UC-RP-09 | View Stock Alert Report | `GET /api/reports/stock-alert` | `StockAlertReport.Query` |
| UC-RP-10 | Export Report to Excel / PDF | `GET /api/reports/{reportType}/export` | Universal export handler |

### R. AI Operations Assistant
| UC | Name | Primary actor | Status |
|---|---|---|---|
| UC-AI-01 | Open AI Chat Sidebar | Manager / Owner | DEFERRED |
| UC-AI-02 | Ask Operational Question (NL → tool call → answer) | Manager / Owner | DEFERRED |
| UC-AI-03 | Multi-turn Conversation (context retained) | Manager / Owner | DEFERRED |
| UC-AI-04 | Receive Proactive Low-Stock Alert (cron 30-min) | System → Manager | DEFERRED |
| UC-AI-05 | Receive End-of-Day Summary (cron 18:00) | System → Manager | DEFERRED |
| UC-AI-06 | View AI Notifications (notification center) | Manager / Owner | DEFERRED |

### S. Configuration
| UC | Name | Endpoint | Handler class |
|---|---|---|---|
| UC-CF-01 | Get Config Values | `GET /api/config` | `GetConfigValues.Query` |
| UC-CF-02 | Update Config Value | `PUT /api/config` | `UpdateConfigValue.Command` |
| UC-CF-03 | Update Rounding Config | `PUT /api/rounding-config` | `UpdateRoundingConfig.Command` |

### T. Notifications (operational alerts)
| UC | Name | Endpoint | Handler class |
|---|---|---|---|
| UC-NF-01 | Get Notifications (poll by counter + cursor) | `GET /api/notifications` | `GetNotifications.Query` |
| UC-NF-02 | Get Unread Notification Count | `GET /api/notifications/unread-count` | `GetUnreadNotificationCount.Query` |
| UC-NF-03 | Mark Notifications Read | `POST /api/notifications/mark-read` | `MarkNotificationsRead.Command` |

### U. System Lookups
| UC | Name | Endpoint |
|---|---|---|
| UC-LK-01 | Get Cancellation Reasons (lookup) | `GET /api/lookups/cancellation-reasons` |
| UC-LK-02 | Get Counters (lookup) | `GET /api/lookups/counters` |
| UC-LK-03 | Get Denominations (lookup) | `GET /api/lookups/denominations` |
| UC-LK-04 | Get Kitchen Stations (lookup) | `GET /api/lookups/kitchen-stations` |
| UC-LK-05 | Get Shifts (lookup) | `GET /api/lookups/shifts` |
| UC-LK-06 | Get Stockable Items (lookup) | `GET /api/lookups/stockable-items` |
| UC-LK-07 | Get BOM Materials (lookup) | `GET /api/lookups/bom-materials` |

---

## 4. Permission Model

All permissions are flat string codes assigned per-account via `StaffAccountPermission`. See KF1 §4 for full catalog. KF3-relevant permissions:

| Permission Code | Group | Endpoint(s) |
|---|---|---|
| `master_data:view` | master_data | All `GET /api/*` ERP endpoints |
| `master_data:manage` | master_data | All `POST/PUT/DELETE /api/*` ERP endpoints |
| `report:revenue` | reporting | Revenue/Detail/Category/Item/TopSeller/ItemSalesDetail reports |
| `report:shift` | reporting | Shift report |
| `report:item_consumption` | reporting | Ingredient Consumption, Stock Alert, Top Seller |
| `report:export_excel` | reporting | `GET /api/reports/{type}/export` |
| `ai:ask` | ai | AI Operations Assistant |
| `ai:view_notifications` | ai | AI notification center |
| `config:view` | access | `GET /api/config` |
| `config:manage` | access | `PUT /api/config` |
| `rounding_config:update` | access | `PUT /api/rounding-config` |
| `notification:view` | pos | `GET /api/notifications` |

### Role Defaults for KF3 (via `RolePermissionDefaults.cs`)

| Role | KF3 permissions granted (default) |
|---|---|
| **Owner** | `master_data:view`, `master_data:manage`, `report:*`, `ai:*`, `config:*`, `rounding_config:update`, `notification:view` |
| **Manager** | `report:*`, `ai:*`, `master_data:view`, `notification:view` |
| **Admin Vendor** | Owner permissions + platform-level (seeded via `ADMIN_VENDOR` role) |

> Owner có thể clone Manager role và grant thêm master data permissions tuỳ ý.

---

## 5. Subsystem URL Mapping

| URL | Section | Page code (from `Pages.cs`) |
|---|---|---|
| `admin.rpom.com` | ERP Web | NextERP module |
| `admin.rpom.com/layout/counters` | Counters | `nexterp.counters` |
| `admin.rpom.com/layout/areas` | Areas (+ menu category config) | `nexterp.areas`, `nexterp.area_menu_category` |
| `admin.rpom.com/layout/tables` | Tables | `nexterp.tables` |
| `admin.rpom.com/menu/items` | Items (+ SetMenu, Categories) | `nexterp.items` |
| `admin.rpom.com/menu/uoms` | Units of Measurement | `nexterp.uom` |
| `admin.rpom.com/menu/uom-conversions` | UoM Conversions | `nexterp.uom_conversion` |
| `admin.rpom.com/menu/choice-categories` | Choice Categories + Modifiers | `nexterp.choice_categories` |
| `admin.rpom.com/menu/set-menus` | Set Menu config | `nexterp.set_menu` |
| `admin.rpom.com/kitchen-stations` | Kitchen Stations | `nexterp.kitchen_stations` |
| `admin.rpom.com/inventory/stock` | Stock Dashboard | `nexterp.stock` |
| `admin.rpom.com/inventory/movements` | Stock Movements | `nexterp.stock_movement` |
| `admin.rpom.com/pricing` | Pricing (Tables + Variants + Entries) | `nexterp.pricing` |
| `admin.rpom.com/discounts` | Discount Policies | `nexterp.discount_policies` |
| `admin.rpom.com/shifts` | Shifts (master data) | `nexterp.shifts` |
| `admin.rpom.com/cancellation-reasons` | Cancellation Reasons | `nexterp.cancellation_reasons` |
| `admin.rpom.com/staff` | Staff Accounts | `nexterp.staff_accounts` |
| `admin.rpom.com/reports/...` | Reports suite | `nexterp.reports` (future) |
| `admin.rpom.com/*` (chat sidebar) | AI Operations Assistant | `nexterp.ai` (future) |
| *(future)* | Floor Plan editor | `nexterp.floor_plan` (future) |
| *(future)* | Service Charge config | `nexterp.service_charge` (future) |
| *(future)* | Schedule | `nexterp.schedule` (future) |
| *(future)* | Config | `nexterp.config` (future) |

---

## 6. Summary

| Actor | # User Stories | # Use Cases (owned) |
|---|---|---|
| **Owner** | ~35 | ~40 (all CRUD + config + inventory use cases) |
| **Manager** | 18 (reports + AI + inventory consumption) | 10 (reports) + 4 (AI) |
| **Admin (vendor)** *(peripheral)* | 2 | — (onboarding only) |
| **System** | 11 | — (infrastructure) |
| **AI** *(automated)* | — | 6 (AI use cases) |
| **TOTAL** | **~66 user stories** | **~60 use cases** |

---

## 7. Domain Entities Summary (for reference)

### Menu
| Entity | File | Key fields |
|---|---|---|
| `Item` | `Rpom.Domain/Menu/Item.cs` | Id, Code, Name, BaseUomId, VatPercent, KitchenStationId, IsStockable, HasRecipe, LowStockThreshold, IsActive |
| `Category` | `Rpom.Domain/Menu/Category.cs` | Id, Code, Name, ParentId, Path (denormalized), Level, DisplayOrder |
| `ItemCategory` | `Rpom.Domain/Menu/ItemCategory.cs` | Junction: ItemId, CategoryId, IsMain |
| `ChoiceCategory` | `Rpom.Domain/Menu/ChoiceCategory.cs` | Id, Name, MinChoice, MaxChoice, DisplayOrder |
| `Modifier` | `Rpom.Domain/Menu/Modifier.cs` | ChoiceCategoryId, ItemId (FK→Item), ExtraPrice, MinPerModifier, MaxPerModifier |
| `SetMenu` | `Rpom.Domain/Menu/SetMenu.cs` | ItemId (PK/FK 1:1), Description |
| `SetMenuDetail` | `Rpom.Domain/Menu/SetMenuDetail.cs` | Id, SetMenuItemId, DetailType (COMPONENT/CHOICE_CATEGORY), ComponentItemId/ChoiceCategoryId, Quantity, IsFixed |
| `Uom` | `Rpom.Domain/Menu/Uom.cs` | Id, Code, Name, IsActive |
| `PriceTable` | `Rpom.Domain/Menu/PriceTable.cs` | Id, Code, Name, BeginDate, EndDate, IsActive |
| `PriceVariant` | `Rpom.Domain/Menu/PriceVariant.cs` | Id, PriceTableId, Code, Name, BeginTime, EndTime, DayMask, AppliesToAllAreas |
| `PriceVariantArea` | `Rpom.Domain/Menu/PriceVariantArea.cs` | Junction: PriceVariantId, AreaId |
| `PriceEntry` | `Rpom.Domain/Menu/PriceEntry.cs` | Id, PriceVariantId, ItemId, Price, IsVatIncluded |
| `AreaMenuCategory` | `Rpom.Domain/Menu/AreaMenuCategory.cs` | AreaId, CategoryId |

### Restaurant
| Entity | Key fields |
|---|---|
| `Counter` | Id, Name, DisplayOrder, IsActive |
| `Area` | Id, CounterId, Name, ServiceChargePercent, ServiceChargeVatPercent, IsActive |
| `Table` | Id, AreaId, Code, SeatCount, Status (AVAILABLE/OCCUPIED) |
| `TableLock` | TableId (PK/FK), StaffAccountId, AcquiredAt, LastHeartbeatAt |

### Operations
| Entity | Key fields |
|---|---|
| `KitchenStation` | Id, Code, Name, IsActive |
| `Shift` | Id, Code, Name, BeginTime, EndTime, IsNextDay |
| `DiscountPolicy` | Id, Code, Name, DiscountType, IsAutoApply, DaysOfWeek, IsActive |
| `DiscountPolicyCondition` | Id, DiscountPolicyId, ThresholdAmount, ItemId, QuantityThreshold, AreaId, ApplyType, DiscountValue |
| `Printer` | Id, Code, Name, Type (KITCHEN/CASHIER), KitchenStationId, CounterId, IpAddress |
| `PrintConfig` | Id, CounterId, KitchenStationId, PrintType, PrinterName |
| `PrintJob` | Id, EntityType, EntityId, PrinterName, Status |
| `PrintTemplate` | Id, PrintType, Name, FileContent (byte[]), Version |
| `PosTerminal` | Id, CounterId, Name, DeviceToken, IsActive |
| `CustomerDisplay` | Id, PosTerminalId (1:1), Name, DeviceToken, ActivatedClientId, IsActive |
| `StaffNotification` | Id, CounterId, Type (ITEM_OUT_OF_STOCK / ITEM_BACK_IN_STOCK), Title, Body, RefItemId |
| `KitchenOrderPin` | KitchenStationId + OrderId (composite PK), PinnedAt |

### Inventory
| Entity | Key fields |
|---|---|
| `ItemStock` | ItemId (PK/FK), CurrentQty, ReservedQty |
| `StockMovement` | Id, ItemId, MovementType, QtyInBase, BalanceAfter, ReferenceType, ReferenceId, Reason |
| `BomLine` | Id, SellableItemId, MaterialItemId, Quantity, UomId |
| `ItemUomConversion` | Id, ItemId, UomId, FactorToBase |

### AI
| Entity | Key fields |
|---|---|
| `AiConversation` | Id, OwnerStaffId, Title, Status (ACTIVE/ENDED), MessageCount |
| `AiMessage` | Id, ConversationId, Role (USER/ASSISTANT/TOOL_CALL/SYSTEM), Content, SequenceNumber, TokenCount |
| `AiNotification` | Id, RecipientStaffId, Type (LOW_STOCK/EOD_SUMMARY), Title, Body, Status, RefItemId |
| `AiToolCallLog` | Id, MessageId, ToolName, InputJson, OutputJson, Status, LatencyMs |
| `RagDocumentChunk` | Id, SourceType, SourceRef, ChunkText, Embedding (pgvector 1536-dim) |

### Configuration
| Entity | Key fields |
|---|---|
| `ConfigValue` | Code (PK), Value, ValueType, Description |
| `RoundingConfig` | KeyCode (PK), Digits, Description |

---

## 8. Open Items / TBD

- [ ] **AI model** integration — **DEFERRED.** Domain entities exist (AiConversation, AiMessage, AiNotification, AiToolCallLog, RagDocumentChunk) but LLM integration endpoints/handlers not in v1 scope.
- [ ] **Payment Method CRUD** — **DEFERRED.** `PaymentMethod.cs` entity và `PaymentMethodCodes.cs` enum tồn tại trong Domain, nhưng chưa có handler/endpoint cho Owner quản lý (List/Get/Update). Payment methods hiện tại được hardcoded/seeded.
- [ ] **PDF export template** — print template system exists but PDF styling per restaurant profile TBD.
- [ ] **Floor Plan visual editor** — `nexterp.floor_plan` declared but not seeded.
- [ ] **Service Charge config page** — `nexterp.service_charge` declared but not seeded.
- [ ] **Config page** — `nexterp.config` declared but not seeded.

---

## 9. Next Steps

1. ✅ This file reconciled against source code
2. ⏭️ Render **Use Case Diagram** for KF3
