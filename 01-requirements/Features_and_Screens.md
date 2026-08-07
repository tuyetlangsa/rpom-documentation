# RPOM — Functional Requirements & Screen List

**Project:** Restaurant POS and Operations Management Platform (RPOM)
**Document version:** v2 — 2026-07-04 Reconciled against source code

> **Reconciled 2026-07-04** against FE routes + API endpoints. Source code is the truth.

---

## Subsystem Map

| # | Subsystem | Primary user | Implemented FE windows / screens | Status |
|---|---|---|---|---|
| 0 | Common / Shared | All roles | ModuleSelection, Login, Forbidden, ClockIn/CashDrawer | Implemented |
| 1 | Master Data Management (incl. Inventory) | Owner | 18 NextERP windows (WinCounter, WinArea, WinAreaMenuCategory, WinTable, WinItem, WinUom, WinUomConversion, WinChoice, WinSetMenu, WinKitchenStation, WinPricing, WinDiscountPolicy, WinShift, WinCancellationReason, WinStock, WinStockMovement, WinStaffAccount, WinReports) | Implemented |
| 2 | POS / Order Management | Order Staff, Cashier | Floor plan, menu order, bill, reservations via 3 FE layouts (SharedTableLayout, OrderStaffLayout) | Implemented |
| 3 | KDS (Kitchen Display) | Kitchen Staff | KitchenPage (KDS board, menu lock, ingredient views, return processing) | Implemented |
| 4 | Cashier / Payment | Cashier | Cash drawer (ClockInPage), floor plan, payments (multi-transaction), receipt printing | Implemented |
| 5 | Reporting & Analytics | Manager, Owner | WinReports (9 report tabs including Stock Alert and Ingredient Consumption) | Implemented |
| 6 | Staff Scheduling | Owner, Manager, Staff | *(Not implemented — DEFERRED)* | DEFERRED |
| 7 | NextGuest (Customer Self-Order) | Guest *(customer)* | *(Not implemented — DEFERRED)* | DEFERRED |

> **Note on scheduling:** Staff Scheduling subsystem (Work Position, Schedule Template, Schedule Assignment, Shift Swap) is **deferred** — no domain entities, no endpoints, no UI exist in v1.
>
> **Note on NextGuest:** Customer Self-Order via QR (anonymous guest app) is **deferred**. No guest QR token generation, no self-order endpoints, no guest FE app exist in v1. QR payment is handled by Cashier (in-person scanning). Guests interact with the system through staff.

> **Note on Audit Log:** Audit logging is a cross-cutting concern. Every state-changing operation records an `AuditLog` row. A dedicated audit-log endpoint exists for tickets (`GET /api/cashier/tickets/{id}/audit-log`). There is no cross-cutting embedded audit panel on every entity screen in v1 — audit visibility is limited to the ticket level.

> **Note on Counter (Quay):** The spatial hierarchy is **Counter > Area > Table**. A Counter is the top-level service station; each Area is attached to exactly one Counter; each Table belongs to one Area. After authentication, every operational user selects a Counter during login — all subsequent screens are scoped to that Counter.

> **Note on version sync:** FE uses **polling-based version sync** (not WebSocket). FE polls `GET /api/sync/versions?scopes=...` every 2-60s. Only payload is fetched when the version changes.

---

# Part 1 — Functional Requirements

## Subsystem 0 — Common / Shared

| Code | Feature | Status |
|---|---|---|
| FE-01 | User authentication (login/logout with role-based redirect and Counter selection). | Implemented |
| FE-02 | Reset password (via ResetPasswordEndpoint; no self-service "forgot password" flow — Owner-initiated). | Implemented |
| FE-03 | View personal profile (name, role code, permissions). | Implemented |
| FE-04 | Open cash drawer session with cash count input by denomination (500k, 200k, 100k, 50k, 20k, 10k, 5k, 2k, 1k). Scoped to selected Counter. | Implemented |
| FE-05 | Close cash drawer session with cash count by denomination, variance calculation (variance is logged only; no block). | Implemented |
| FE-64 | **Audit Log** — every state-changing operation records an entry (immutable, append-only). Retrievable via `GET /api/cashier/tickets/{id}/audit-log`. NOT a cross-cutting embedded panel on every screen in v1. | Implemented (partial — ticket-level only) |
| FE-65 | **Counter Selection at Login** — user picks a Counter during the login flow. Session scopes all subsequent screens. To change counters, user logs out and back in. | Implemented |

## Subsystem 1 — Master Data Management (Owner)

> **Actor note:** Primary user is **Owner** (restaurant owner). **Admin (vendor)** has all Owner permissions + additional Platform/Hardware permissions, but appears only at onboarding and support. Owner can delegate subsets of master data permissions to Manager or other staff via the permission system.

| Code | Feature | Status |
|---|---|---|
| FE-06 | Manage restaurant profile (name, address, etc.) — NOT implemented (no dedicated window). Config values stored in `ConfigValue` table. | DEFERRED |
| FE-66 | Manage counters (Quay) — create, edit, enable/disable. Counter is the top-level grouping in the spatial hierarchy. | Implemented |
| FE-07 | Manage areas (create, edit, delete, enable/disable). Each Area must be attached to a Counter. Service charge percent and service-charge VAT percent configured per area. Menu visibility controllable per area via `AreaMenuCategory` junction. | Implemented |
| FE-07b | **Menu by Area** — assign which Categories appear in each Area's POS menu (via `AreaMenuCategory`). Including a parent Category implicitly includes all descendants. | Implemented |
| FE-08 | Manage tables (code, seat count, status, enable/disable). Batch-create support. | Implemented |
| FE-09 | Manage categories — flexible hierarchical tree with two seeded roots: `Hang ban` (sellable) and `Nguyen vat lieu` (raw materials). | Implemented |
| FE-10 | Manage units of measurement (code, name, description). No `type` discriminator in codebase. | Implemented |
| FE-11 | Manage menu items — code, name, image, base UoM, VAT%, stockable flag (`IsStockable`), recipe flag (`HasRecipe`), kitchen station assignment, active flag (`IsActive` = soft-delete). Item type SINGLE/SET_MENU is **derived**: an Item is a SET_MENU iff a `SetMenu` row exists. | Implemented |
| FE-11b | **Item multi-category** — each Item has exactly 1 main category (`ItemCategory.IsMain=true`) and 0..N sub-categories. | Implemented |
| FE-12 | Manage choice categories — reusable master data with `MinChoice`/`MaxChoice` group constraints and a list of modifier options (each with `ExtraPrice`, `MinPerModifier`, `MaxPerModifier`). | Implemented |
| FE-13 | Configure set menu structure — attach `SetMenu` 1:1 marker to an Item, define main components (`ComponentItemId`, `Quantity`, `IsFixed`) and attach choice categories from the catalog (via `DetailType = COMPONENT | CHOICE_CATEGORY`). | Implemented |
| FE-14 | Manage pricing — two-level: `PriceTable` (strategy container) owns 1..N `PriceVariant` ("price columns"). Each variant has its own `PriceEntry` (Item x Price) rows, time window, day-of-week bitmask (Mon=1..Sun=64), optional Area scope, and `Specificity` for conflict resolution. | Implemented |
| FE-15 | Tax and service charge — per-area `ServiceChargePercent` and `ServiceChargeVatPercent`. Per-item `VatPercent`. No separate Tax entity. Service charge config window NOT implemented. | Partial (data model exists, no config UI) |
| FE-16 | Manage payment methods (enable/disable CASH, QR; CARD deferred). | Partial (data model exists) |
| FE-17 | Manage shifts (code, name, begin/end time, `IsNextDay` flag for night shifts). | Implemented |
| FE-18 | Printer management — registration is automatic, not a manual ERP task: the Windows Print Service enumerates its host machine's printers and registers them on startup (`POST /api/print/printers/register`), tagged CASHIER (Counter scope) or KITCHEN (KitchenStation scope). Per-print-type printer assignment (`TAM_TINH`/`KET_THUC`/`KIEM_MON` at the cashier, `BEP` at the KDS) is a staff pick from that registered list, saved via `PUT /api/cashier/print-config`. Both picker screens are now built: the cashier one opens from the clock-in screen (`/vao-ca`, `ClockInPanel.tsx`), the KDS one from the kitchen header (`KitchenHeader.tsx`) — see `07-features/12-printing-devices.md` §6.5. Backend and FE are both complete, but **no Windows Print Service instance has actually been deployed anywhere yet** — no printer has ever registered itself, so the picker's dropdown has nothing to show and nothing physically prints. `.repx` templates ship on disk with the Print Service; there is no upload flow. **No NextERP printer window exists or is planned** — printer config is a cashier/KDS runtime concern, not a back-office one (see `Rpom-backend/docs/superpowers/specs/2026-08-06-print-decisions-design.md`). | Partial (backend + FE code complete; blocked on Windows Print Service deployment — nothing physically prints yet) |
| FE-19 | View Permission Catalog — read-only listing of all Permission Groups and Permissions, seeded by developers. Implemented via BE `AccessSeeder` + `ListRolesEndpoint`. | Implemented |
| FE-20 | Manage Roles — system roles (seeded, non-deletable) and custom roles (CRUD). Role is a **label only** — permissions are assigned directly to accounts. | Implemented |
| FE-21 | Manage staff accounts (create, update, reset password, lock/unlock). Each account has a `RoleId` for label and default permission seeding. | Implemented |
| FE-22 | Assign permissions to a staff account — tick/untick individual permissions and page accesses for the account, on top of role-based defaults. | Implemented |
| FE-23 | Manage discount policies — two types (`TICKET_THRESHOLD` and `QUANTITY_ITEM`), `IsActive` flag, `IsAutoApply` flag, day-of-week applicability. No ad-hoc cashier discounts. | Implemented |
| FE-81 | Manage raw-material items (Nguyen vat lieu category) — CRUD for ingredient items, set base unit, configure low-stock threshold. | Implemented |
| FE-82 | Configure per-item unit conversion — for any stockable item, define alternative units with a factor back to base unit. | Implemented |
| FE-83 | Mark a sellable item as cooked-from-recipe (`HasRecipe = true`) and define its BOM — list of ingredients with quantity and unit (unit must be in ingredient's conversion table). | Implemented |
| FE-84 | Manual stock adjustment — `STOCK_IN`, `ADJUST_IN`, `ADJUST_OUT`; pick item, enter qty in any configured unit, mandatory reason for ADJUST_*. | Implemented |
| FE-85 | View Ingredient Consumption report — total qty consumed per ingredient over a date range; filter by item/category. | Implemented |
| FE-86 | View Stock Level Alert dashboard — current stock per stockable item; highlight items below `low_stock_threshold` and items in negative stock. | Implemented |
| FE-87 | **Cancellation Reasons** — manage predefined cancellation reason codes (CUS_CHANGE_MIND, OUT_OF_STOCK, WRONG_DISH, FOREIGN_OBJECT, QUALITY, ALLERGY, OTHER). | Implemented |
| FE-88 | **Kitchen Stations** — manage kitchen sub-areas for item routing. Each Item can be assigned to one Kitchen Station. | Implemented |

## Subsystem 2 — POS / Order Management (Order Staff)

| Code | Feature | Status |
|---|---|---|
| FE-24 | View table layout (floor plan), filter by area, see current table status (AVAILABLE, OCCUPIED, LOCKED, derived RESERVED), and who is operating on each table (via polling version sync). | Implemented |
| FE-25 | Acquire table lock (60s TTL, heartbeat), then open a ticket on the table, set guest count. | Implemented |
| FE-26 | Browse menu by category tree or search by name/code. Menu scoped to the table's Area via `AreaMenuCategory`. | Implemented |
| FE-27 | Take orders with quantity, modifiers, and notes. For SET_MENU items: configure main components (skip/keep via `IsFixed` flag) and select from choice categories with default-tick logic and real-time validation. | Implemented |
| FE-28 | Edit or remove cart items while the order is DRAFT (before sending to kitchen). | Implemented |
| FE-29 | Send orders to the kitchen — transition DRAFT > SENT. Supports **partial send** (selected CartItemIds only; kept items move to new DRAFT order). On send: auto-apply discount policies, create OrderItems with pricing snapshots, create PrintJob for kitchen printer. | Implemented |
| FE-30 | View current ticket details in real time (via polling version sync). | Implemented |
| FE-31 | Cancel items after sending (PENDING state only) with reason. Also: **damaged-dish refund** — add a negative-qty OrderItem referencing the original DONE item. | Implemented |
| FE-32 | Receive out-of-stock notifications when kitchen toggles item availability (via `StaffNotification` polling). | Implemented |
| FE-33 | Transfer table — move a ticket to another table. Counter/Area denorm re-snapshot on transfer. | Implemented |
| FE-34 | Merge bills — move all Orders + Payments from source OPEN ticket to destination OPEN ticket (same Area). Source > CANCELLED with reason MERGE. Guest counts summed. | Implemented |
| FE-35 | Split bill — transfer selected OrderItems (full or partial quantity) to another OPEN ticket or new ticket on another table in same Area. Items keep kitchen status and pricing. | Implemented |

### Reservation *(shared by Order Staff & Cashier)*

| Code | Feature | Status |
|---|---|---|
| FE-67 | Create a table reservation from a phone call — pick target time, view Floor Plan projected to that time (hold-window overlap shown), select one or more tables (same Counter), enter name/phone/guest count/note. Booking rejected if < `min_advance_minutes` ahead. | Implemented |
| FE-68 | View the Reservation List — scoped to current Counter, sorted by time, HOLDING rows highlighted. No-show set to `NOT_ARRIVED` lazily on read (no cron). | Implemented |
| FE-69 | **Seat a customer from a reservation** — open one Ticket per selected table (actual seated tables). Reservation status > ARRIVED. `Ticket.ReservationId` FK set. | Implemented |
| FE-70 | Cancel a reservation with reason required. Walk-in on a held table shows warning but is allowed (non-blocking hold). | Implemented |

### Customer Self-Order *(staff side of NextGuest)*

| Code | Feature | Status |
|---|---|---|
| ~~FE-94~~ | Generate Customer Self-Order QR for an OPEN Ticket | DEFERRED |

## Subsystem 7 — NextGuest *(Customer Self-Order via QR)*

> All Guest self-order features are **DEFERRED**. No guest QR token, no self-order endpoints, no guest FE app in v1. Guests interact through staff.

| Code | Feature | Status |
|---|---|---|
| ~~FE-95~~ | View menu for the Ticket's Area | DEFERRED |
| ~~FE-89~~ | Add/edit/remove items in shared draft Order | DEFERRED |
| ~~FE-90~~ | Send draft Order to kitchen | DEFERRED |
| ~~FE-91~~ | View current bill total | DEFERRED |
| ~~FE-92~~ | Token revocation / closed page | DEFERRED |

## Subsystem 3 — KDS (Kitchen Staff)

| Code | Feature | Status |
|---|---|---|
| FE-36 | View incoming orders in real time (via KITCHEN scope polling). | Implemented |
| FE-37 | View order details (table, time, items, notes, ingredients per item). | Implemented |
| FE-38 | Receive notifications when new orders arrive (poll-based refresh). | Implemented |
| FE-39 | Update item status (PENDING > PROCESSING [deducts stock via BOM] > READY > DONE). Per-component status for SET_MENU items. | Implemented |
| FE-39b | **Pin/unpin** orders for prioritization on the KDS. | Implemented |
| FE-40 | View cancelled items, clearly marked. | Implemented |
| FE-41 | Derive late orders at read time (PROCESSING items exceeding expected duration). Highlighted on KDS. | Implemented |
| FE-42 | View completed orders history (per shift). | Implemented |
| FE-43 | Toggle item availability per area — lock/unlock `ItemAreaLock`. Raises `StaffNotification` polled by POS/Cashier. Kitchen does NOT cancel orders themselves — Order Staff/Cashier cancel via E1. | Implemented |
| FE-43b | **Process ingredient returns** — return ingredients to stock when an item is returned after cooking. | Implemented |

## Subsystem 4 — Cashier / Payment

| Code | Feature | Status |
|---|---|---|
| FE-44 | View all active tickets in the current cash drawer session. | Implemented |
| FE-45 | Open and review ticket details (subtotal, VAT, service charge, discount, total). | Implemented |
| FE-46 | Apply discount policies (auto-applied + manually selectable from policies; switch requires remove-first). | Implemented |
| FE-47 | Print a temporary bill (provisional receipt) via PrintJob queue. | Implemented |
| FE-48 | Initiate payment transactions (multi-transaction support per ticket — cash + QR mix). | Implemented |
| FE-49 | Process cash payment (input received amount, calculate change). | Implemented |
| FE-50 | Process QR payment (generate QR code via SePay, track transaction status). | Implemented |
| FE-51 | Cancel pending QR transactions. | Implemented |
| FE-52 | Input customer information for VAT invoice (name, tax code, address, email) — data stored in `EInvoice` table. Provider integration out of scope. | Implemented |
| FE-53 | Confirm payment and close ticket (OPEN > CLOSED). Blocked until paid >= total. | Implemented |
| FE-54 | Print official (final) receipt via the PrintJob queue, plus reprint. Three paths now exist, split 2026-08-07: (1) **print on close** — the "Kết thúc" button calls `closeTicket` (`SharedTableLayout.tsx:101`), and `CloseTicket` enqueues the `KET_THUC` job itself because `print.auto_print_on_close` (renamed from `print.auto_close_after_payment`) is seeded `true`; (2) **manual print** — a new "In kết thúc" button on the payment screen (`PaymentActionBar.tsx`, wired via `onPrintFinal` in `CashPaymentScreen.tsx`/`QrPaymentScreen.tsx`) enqueues `KET_THUC` without closing; this button existed before but was dead — its `onClick` fell through to `undefined`; (3) **reprint** — a new "In lại" button in `TicketDetailPanel.tsx` (`TicketListPage`) enqueues the same `KET_THUC` job against a `CLOSED` ticket, which now works because `POST /api/print/jobs` no longer closes the ticket first. All three verified end-to-end 2026-08-07 against ticket 10029 (`{"printJobId":3,"printerName":"EPSON_QUAY1"}` for the reprint call). **Status is "Implemented" for the FE/backend code path, but nothing physically prints yet** — no Windows Print Service instance has been deployed (see FE-18), so every enqueued job sits `PENDING` forever with no consumer. | Implemented (all three FE/backend paths complete; blocked on Windows Print Service deployment per FE-18 — nothing physically prints yet) |
| FE-55 | View ticket history (closed, cancelled, merged). | Implemented |
| ~~FE-56~~ | *(Reopen a closed bill — removed. CLOSED and CANCELLED are hard terminal.)* | Removed |

> **Note on `KIEM_MON` (item-check slip):** fully implemented end to end — backend `PrintType`/`PrintConfig`/`PrintJob` support plus an FE trigger ("In kiểm món" button on the cashier payment screen, `CashPaymentScreen.tsx`/`QrPaymentScreen.tsx` → `POST /api/print/jobs`) and printer assignment (cashier config panel on `/vao-ca`) — but it has **no FE code in this table**. It doesn't fit FE-47 (provisional bill) or FE-54 (final receipt); it's a separate slip with no money on it. Flagged here so a code can be assigned on the next revision, rather than inventing one now. See `07-features/12-printing-devices.md` §2.2, §6.5.

## Subsystem 5 — Reporting & Analytics (Manager)

| Code | Feature | Status |
|---|---|---|
| FE-57 | View overall revenue report (numerical data + chart, filterable by date/area/counter/shift). | Implemented |
| FE-58 | View detailed revenue report with list of completed bills (drill-down). | Implemented |
| FE-59 | View item sales detail report (quantity sold and revenue per item, per-order breakdown). | Implemented |
| FE-60 | View revenue by item category. | Implemented |
| FE-61 | View top-selling items by quantity or revenue. | Implemented |
| FE-63 | Export reports to Excel or PDF with filters preserved. | Implemented |
| FE-85 | Ingredient Consumption report (filter date/item/category). | Implemented |
| FE-86 | Stock Level Alert dashboard (list of stockable items with `current_qty`, threshold, status: OK / LOW / NEGATIVE). | Implemented |
| FE-93 | Shift Report — opening/expected/actual cash, variance, and transaction summary per cash drawer session. | Implemented |
| ~~FE-62~~ | AI Operations Assistant — chat sidebar | DEFERRED |
| ~~FE-96~~ | AI proactive notifications | DEFERRED |

## Subsystem 6 — Staff Scheduling (Owner · Manager · Staff)

> All Staff Scheduling features are **DEFERRED**. No WorkPosition, ScheduleTemplate, ScheduleAssignment, ShiftSwap, or Schedule entities exist in source code. No endpoints, no UI.

| Code | Feature | Status |
|---|---|---|
| ~~FE-71~~ | Manage Work Positions | DEFERRED |
| ~~FE-72~~ | Assign default_position to staff | DEFERRED |
| ~~FE-73~~ | Manage Schedule Templates | DEFERRED |
| ~~FE-74~~ | Weekly Shift Preference (staff self-service) | DEFERRED |
| ~~FE-75~~ | Generate Schedule draft from template | DEFERRED |
| ~~FE-76~~ | Review, edit, publish or scrap Schedule | DEFERRED |
| ~~FE-77~~ | View My Schedule (staff) | DEFERRED |
| ~~FE-78~~ | Schedule-change notifications | DEFERRED |
| ~~FE-79~~ | Shift Swap request/respond | DEFERRED |
| ~~FE-80~~ | Shift Swap manager approval | DEFERRED |

---

# Part 2 — Screen / Window List

## Subsystem 0 — Common / Shared (6 screens + 2 static pages)

| Code | Screen / Route | Maps to | Status |
|---|---|---|---|
| SC-001 | Login Page (`/login`) | FE-01 | Implemented |
| SC-002 | Module Selection (`/chon-phan-he`) | FE-01 | Implemented |
| SC-003 | Forbidden / 403 (`/403`) | — | Implemented |
| SC-004 | Clock In — Open Cash Drawer (`/vao-ca`) | FE-04 | Implemented |
| SC-005 | Clock Out — Close Cash Drawer (`/vao-ca?mode=close`) | FE-05 | Implemented |
| SC-006 | User Profile (via GET /api/auth/me) | FE-03 | Implemented |

> Note: Password reset is handled by Owner via Staff Account screen (SC-132), not a public forgot-password flow. No dedicated Forgot Password / Reset Password FE screens.

## Subsystem 1 — Master Data Management (18 NextERP windows)

### Layout
| Code | Screen (NextERP Window) | Maps to | Status |
|---|---|---|---|
| SC-101 | **WinCounter** — Counter list & create/edit | FE-66 | Implemented |
| SC-102 | **WinArea** — Area list & create/edit (with service charge config, Counter selection) | FE-07 | Implemented |
| SC-103 | **WinAreaMenuCategory** — assign Categories to Areas for menu visibility | FE-07b | Implemented |
| SC-104 | **WinTable** — Table list (filter by area) & create/edit (code, seat count, enable/disable, batch create) | FE-08 | Implemented |

### Menu
| Code | Screen (NextERP Window) | Maps to | Status |
|---|---|---|---|
| SC-105 | **WinItem** — Item list & create/edit (Name, Code, Image, BaseUoM, VAT%, kitchen station, IsStockable, HasRecipe, IsActive; embedded BOM tab + UoM conversion tab) | FE-11, FE-81, FE-82, FE-83 | Implemented |
| SC-106 | **WinUom** — Unit-of-measure list & create/edit | FE-10 | Implemented |
| SC-107 | **WinUomConversion** — Per-item alternative units with conversion factor | FE-82 | Implemented |
| SC-108 | **WinChoice** — Choice category list & create/edit (group min/max + modifiers table with ExtraPrice) | FE-12 | Implemented |
| SC-109 | **WinSetMenu** — Set menu configuration (main components + choice category attachment) | FE-13 | Implemented |
| SC-110 | **WinKitchenStation** — Kitchen station list & create/edit (for item routing targeting) | FE-88 | Implemented |

### Pricing
| Code | Screen (NextERP Window) | Maps to | Status |
|---|---|---|---|
| SC-111 | **WinPricing** — Price Table list + 3-tab detail: (1) header info, (2) PriceEntry grid (Items x Variants, batch upsert), (3) variant conditions (time/day/area) | FE-14 | Implemented |
| SC-112 | **WinDiscountPolicy** — Discount policy list & create/edit (TICKET_THRESHOLD and QUANTITY_ITEM tabs; Active/Auto-apply flags; day-of-week) | FE-23 | Implemented |

### Operations Config
| Code | Screen (NextERP Window) | Maps to | Status |
|---|---|---|---|
| SC-113 | **WinShift** — Shift list & create/edit (name, begin/end time, IsNextDay) | FE-17 | Implemented |
| SC-114 | **WinCancellationReason** — Cancellation reason list & create/edit | FE-87 | Implemented |
| SC-115 | **WinStaffAccount** — Staff account list & create/edit (Role assignment, permission override panel for both Permission Groups and individual Permissions, page access overrides) | FE-19, FE-20, FE-21, FE-22 | Implemented |

### Inventory
| Code | Screen (NextERP Window) | Maps to | Status |
|---|---|---|---|
| SC-116 | **WinStock** — Stock dashboard (current qty per stockable item, low-stock threshold, status OK/LOW/NEGATIVE) | FE-86 | Implemented |
| SC-117 | **WinStockMovement** — Stock movement ledger list & create (STOCK_IN/ADJUST_IN/ADJUST_OUT; filter by date/item/type) | FE-84, FE-85 | Implemented |

### Reports
| Code | Screen (NextERP Window) | Maps to | Status |
|---|---|---|---|
| SC-118 | **WinReports** — Multi-tab report viewer with: Revenue, Detailed Revenue, Item Sales Detail, Revenue by Category, Top Seller, Shift Report, Item Report, Ingredient Consumption, Stock Alert. Shared filter bar (date/area/counter/shift). Export to Excel/PDF. | FE-57..61, FE-63, FE-85, FE-86, FE-93 | Implemented |

### Windows NOT implemented (subsystem defined with `win: null` = "coming soon")
| Screen | Maps to | Reason |
|---|---|---|
| Floor Plan Editor (drag-drop) | FE-08 | DEFERRED |
| Service Charge Config | FE-15 | DEFERRED (data model exists) |
| Restaurant Profile / Config | FE-06 | DEFERRED |
| Staff Scheduling | FE-71..80 | DEFERRED |
| AI Operations Assistant | FE-62 | DEFERRED |

## Subsystem 2 — POS / Order Management (FE routes)

| Code | Screen / Route | Maps to | Status |
|---|---|---|---|
| SC-201 | Floor Plan / Table Layout (`/so-do-ban`, `/order`) | FE-24 | Implemented |
| SC-202 | New Ticket Modal (guest count, warns if reservation exists) | FE-25, FE-70 | Implemented |
| SC-203 | Active Bills List (left panel on floor plan) | FE-24 | Implemented |
| SC-204 | Order Taking Screen (`/so-do-ban/goi-mon`, `/order/goi-mon`) | FE-26, FE-27 | Implemented |
| SC-205 | Item Detail Modal (SET_MENU components + choice categories with default-tick) | FE-27 | Implemented |
| SC-206 | Order Review / Cart Panel (modify items before Send) | FE-28 | Implemented |
| SC-207 | Bill Detail Panel (real-time, on floor plan side panel) | FE-30 | Implemented |
| SC-208 | Cancel Item Modal (with Cancellation Reason) | FE-31 | Implemented |
| SC-209 | Out of Stock Alert Banner (polled from StaffNotification) | FE-32 | Implemented |
| SC-210 | Transfer Table action | FE-33 | Implemented |
| SC-211 | Merge Bills screen (pick source ticket, preview, confirm) | FE-34 | Implemented |
| SC-212 | Split Bill screen (pick items + qty, select destination) | FE-35 | Implemented |
| SC-213 | Reservation List (counter-scoped, time-sorted) | FE-68 | Implemented |
| SC-214 | Create Reservation (time picker + projected floor plan + customer info) | FE-67 | Implemented |
| SC-215 | Reservation Detail (Seat > opens Bill / Cancel) | FE-69, FE-70 | Implemented |
| SC-216 | Bill View for Order Staff (`/order/phieu`) | FE-30 | Implemented |

## Subsystem 3 — KDS (Kitchen Staff)

| Code | Screen / Route | Maps to | Status |
|---|---|---|---|
| SC-301 | KDS Main Board (`/kitchen`) | FE-36 | Implemented |
| SC-302 | Order Detail Card (table, time, items, notes, ingredients) | FE-37 | Implemented |
| SC-303 | New Order Notification (poll-based refresh trigger) | FE-38 | Implemented |
| SC-304 | Status Update Controls (Start Cook, Mark Ready, Mark Done, per-component) | FE-39 | Implemented |
| SC-305 | Cancelled Items View (clearly marked, remains visible) | FE-40 | Implemented |
| SC-306 | Delayed Orders Highlight (derived at read time) | FE-41 | Implemented |
| SC-307 | Completed Orders History | FE-42 | Implemented |
| SC-308 | Item Availability Toggle per Area (lock/unlock, pushes notification to POS/Cashier) | FE-43 | Implemented |
| SC-309 | Process Return Modal (ingredient return flow) | FE-43b | Implemented |
| SC-310 | Ingredient / Stock Lock Board | FE-43 | Implemented |

## Subsystem 4 — Cashier / Payment (shared FE with Subsystem 2)

Cashier uses the same floor plan and menu screens as Subsystem 2, plus:
| Code | Screen | Maps to | Status |
|---|---|---|---|
| SC-401 | Active Bills List (same as SC-203) | FE-44 | Implemented |
| SC-402 | Bill Review (subtotal, VAT, SC, discount, total, multi-payment tracker) | FE-45 | Implemented |
| SC-403 | Apply Discount (auto + manual selection; one policy at a time) | FE-46 | Implemented |
| SC-404 | Temporary Bill Preview / Print | FE-47 | Implemented |
| SC-405 | Payment Method Selection (Cash / QR) | FE-48 | Implemented |
| SC-406 | Cash Payment (input received, calculate change) | FE-49 | Implemented |
| SC-407 | QR Payment (generate QR via SePay, display on screen) | FE-50 | Implemented |
| SC-408 | QR Transaction Status (track pending/success/failed; cancel pending) | FE-51 | Implemented |
| SC-409 | Multi-Transaction Tracker | FE-48 | Implemented |
| SC-410 | VAT Invoice Info Form (name, tax code, address, email) | FE-52 | Implemented |
| SC-411 | Payment Confirmation & Close | FE-53 | Implemented |
| SC-412 | Receipt Print / Reprint — print-on-close ("Kết thúc"), manual print ("In kết thúc" on the payment screen), and reprint ("In lại" on the ticket detail panel) | FE-54 | Implemented (code complete on all three paths; blocked on Windows Print Service deployment — see FE-54, FE-18) |
| SC-413 | Ticket History List | FE-55 | Implemented |
| SC-414 | Out of Stock Alert Banner (same as SC-209) | FE-32 | Implemented |

---

# Part 3 — Design Decisions Log

## Decided (Confirmed against code)

1. **Item model:** SINGLE / SET_MENU is **derived** — an Item is SET_MENU iff a `SetMenu` 1:1 row exists. No `Type` column.
2. **Set Menu structure:** Main Components (with `IsFixed` flag per component) + Choice Categories (reusable, attached via `SetMenuDetail`).
3. **Choice Category:** contains Modifiers (which ARE Items, not a separate entity). Only used for SET_MENU items.
4. **Default-tick logic at order time:** auto-tick modifiers from top down up to `MaxChoice` when `MinChoice > 0`.
5. **Roles & Permissions:** Role is a **label only** — permissions assigned directly to accounts. Developer-seeded permission catalog. Owner creates custom Roles (labels) and assigns permissions per account at two levels: Permission Group (UI grouping only) and individual Permission.
6. **Discount Policies:** Two types (TICKET_THRESHOLD + QUANTITY_ITEM). Active flag + Auto-apply flag. Day-of-week applicability. No ad-hoc cashier discounts. 1-cap rule (line gets at most one discount source).
7. **AI Operations Assistant:** Domain entities exist (AiConversation, AiMessage, AiToolCallLog, AiNotification, RagDocumentChunk) but **no implementation** in v1 — endpoints and UI deferred.
8. **VAT Invoice:** Full data model in dedicated `EInvoice` table. Collection-only — provider integration out of scope.
9. **Cash Drawer Management:** Open/close cash count by denomination. Variance is logged only (no block, no escalation).
10. **Item availability sync:** Kitchen locks/unlocks per Area via `ItemAreaLock`. `StaffNotification` polled by POS/Cashier. Kitchen does NOT cancel orders.
11. **Audit Log:** Append-only `AuditLog` table. **Not** a cross-cutting embedded panel — only ticket-level audit can be retrieved via API.
12. **Counter (Quay):** Top-level spatial entity (Counter > Area > Table). Operational users select at login. Session scoped to selected counter.
13. **Category tree:** Two seeded roots (`Hang ban`, `Nguyen vat lieu`). Free-form hierarchy. Menu visibility via `AreaMenuCategory` junction (not a `menu_path` field). Item appears in POS menu when: main category (or ancestor) in `AreaMenuCategory`, price set, `IsActive=true`, no `ItemAreaLock`.
14. **Multi-category for Items:** Each item has exactly 1 `IsMain=true` category + 0..N sub-categories.
15. **Table Reservation:** Phone bookings by Order Staff/Cashier. Counter-scoped. May book multiple tables (junction). Hold is derived (non-blocking). State: `BOOKED > ARRIVED / CANCELLED / NOT_ARRIVED` (lazy on read). Seat opens one Ticket per table linked via `Ticket.ReservationId`.
16. **Staff Scheduling:** Deferred entirely — no code in v1.
17. **Customer Self-Order (NextGuest):** Deferred entirely — no code in v1.
18. **Real-time sync:** Polling-based version sync (`DomainVersion` table, 5 scopes). NO WebSocket/SignalR.
19. **Authentication:** JWT token-based with BCrypt password hashing. NO session-based auth.

## TBD (Defer to Detail Design)

| ID | Topic |
|---|---|
| TBD-01 | Discount stacking rule when multiple policies match the same bill. |
| TBD-02 | Apply Discount UX at the Cashier screen (depends on TBD-01). |
| TBD-03 | Quantity-based discount scope (qualifying items vs threshold count vs whole bill). |
| TBD-04 | *(AI Analytics — deferred)* |
| TBD-05 | VAT invoice integration approach (collection-only vs mock e-invoice generation). |
| TBD-06 | Discount x VAT interaction — applied before or after VAT calculation. |
| TBD-07 | Service charge x Discount interaction — does discount reduce the base for service charge calculation. |

## Out of Scope (Explicit)

- Multi-branch / chain support.
- Customer / loyalty database.
- Multi-warehouse inventory — 1 implicit warehouse.
- Batch / Lot tracking for ingredients.
- Expiry date tracking + FIFO.
- Cost / COGS calculation.
- Supplier / Purchase Order management.
- Guest self-payment from phone.
- Guest self-cancellation of sent items.
- Guest discount / voucher application.
- Guest authenticated identity (no phone OTP).
- Pre-order (ordering food before arrival).
- 3rd-party delivery integration (Grab, ShopeeFood, Baemin, etc.) — dine-in only.
- Refund / void after ticket is CLOSED — open a NEW Ticket.
- E-invoice integration with tax authority providers (VNPT/MISA/Viettel).
- Free gift item discount type.
- Customer/customer-group discount targeting.
- Approval flow for discount policies.
- Staff scheduling (all aspects deferred).
- Multi-currency.
- Agent / delivery-order tracking.

---

# Part 4 — Cross-Reference Matrix (FE to Business Flow)

| FE | Business Flow |
|---|---|
| FE-01 > FE-03 | F1, F2 (login required for all roles) |
| FE-04, FE-05 | F4 (Open / Close Cash Drawer) |
| FE-06 > FE-23 | F1 (System Configuration — Master Data) |
| FE-24 > FE-31 | F2 Phase 1-4 (Dining — Seating, Ordering, Kitchen) |
| FE-32 | F5 (Out-of-Stock Notification) — receive side |
| FE-33 | E2 (Transfer Table) |
| FE-34 | E3 (Merge Bills) |
| FE-35 | E4 (Split Bill) |
| FE-36 > FE-42 | F2 Phase 3 (Kitchen Preparation) |
| FE-43 | F5 (Out-of-Stock Notification) — trigger side |
| FE-44 > FE-55 | F2 Phase 5-6 (Payment, Closing) |
| FE-55 | All flows — ticket history (read-only) |
| FE-57 > FE-63 | F3 (Reporting & Analytics) |
| FE-64 | All flows (cross-cutting audit logging). Every state-changing operation records an audit entry retrievable for tickets. |
| FE-65 | Login flow — Counter selection after authentication |
| FE-66 > FE-16 | F1 (System Configuration) — spatial hierarchy, menu, pricing, access |
| FE-67 > FE-70 | F6 (Table Reservation) |
| FE-81 > FE-88 | F1 (Inventory, BOM, Stock, Cancellation Reasons, Kitchen Stations) |
| FE-87, FE-88 | F1 (Operational config extensions) |
