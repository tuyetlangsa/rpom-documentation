# RPOM — Business Flows

**Project:** Restaurant POS and Operations Management Platform (RPOM)
**Document version:** v4 — *Reconciled 2026-07-05 (fix 3 — cross-doc consistency fixes)*
**Scope:** End-to-end business flows including main operational flows, auxiliary flows, and exception flows.

> **Reconciled 2026-07-04** against Application handlers + API endpoints. Source code is the truth. Part A and Part B have been deduplicated — each business flow appears once. Previously separate "Part B" content has been merged into the relevant flow sections below.

---

## Flow Overview

| # | Flow | Type | Status in code |
|---|---|---|---|
| **F1** | System Configuration | Main | Implemented (Erp endpoints) |
| **F2** | Dining Experience (end-to-end) | Main | Implemented (Cashier endpoints) |
| **F3** | Reporting & Analytics | Main | Partially implemented (reports only; AI Assistant deferred) |
| **F4** | Open / Close Shift | Auxiliary | Implemented (CashDrawer) |
| **F5** | Item Out-of-Stock (per Area) | Auxiliary | Implemented (Kitchen LockItemArea) |
| **F6** | Table Reservation | Main | Implemented (Reservation handlers) |
| **F7** | Staff Scheduling | Main | **[NOT IMPLEMENTED]** — no code exists |
| **F8** | Order Item Lifecycle | Operational | Implemented (StartCook/MarkReady/MarkDone/Cancel) |
| **F9** | Partial Send Order | Operational | Implemented (SendOrder cartItemIds) |
| **F10** | Damaged-Dish Refund (negative-qty) | Exception | Implemented (AddRefundLine) |
| **E1** | Cancel Item After Send to Kitchen | Exception | Implemented (CancelOrderItem) |
| **E2** | Transfer Table | Exception | Implemented (TransferTable) |
| **E3** | Merge Bills | Exception | Implemented (MergeTicket) |
| **E4** | Split Bill (item transfer to another ticket) | Exception | Implemented (SplitTicket + SplitTicketPreview) |
| ~~**E5**~~ | ~~Reopen Bill~~ | ~~Exception~~ | *(removed — CLOSED/CANCELLED are terminal)* |

---

## F1 — System Configuration

**Trigger:** Owner opens the system for the first time after deployment (after Admin vendor has provisioned the tenant and handed over credentials), or needs to update master data.

**Actors:** Owner · System *(Admin vendor's role ends at tenant provisioning + handover; not involved in daily setup.)*

**Pre-condition:** The system has been installed; the Owner account has been created by Admin vendor with full Master Data permissions.

### Main Flow

After logging in, the Owner is directed to the **Restaurant Profile Settings** screen to configure restaurant information (name, address, tax code, hotline, logo, default language and currency). This is a one-time setup step performed during deployment for the customer.

Next, the Owner accesses the **Master Data Setup Dashboard** and configures the data groups in dependency order:

**Stage 1 — Layout.** The Owner first creates **Counters** (Quay) via `POST /api/counters` — the top-level service stations such as "Main Counter", "VIP Counter", or "Garden Counter". Then the Owner creates **Areas** via `POST /api/areas`, attaching each Area to its parent Counter (an Area cannot exist without a Counter) and configuring its `menu_path` via `PUT /api/areas/{id}/menu-categories` — the list of Categories that should appear in the POS menu when ordering at this Area (including a parent Category implicitly includes its descendants). The `menu_path` can be set immediately or revisited after Stage 2 (Menu) when categories exist. Next, the Owner adds **Tables** to each Area via `POST /api/tables` with capacity and status information, and configures the visual layout (position, size, shape) via coordinate input — a drag-and-drop visual editor is deferred to v2. The full hierarchy is **Counter → Area → Table**. The loop continues until all counters, areas, and tables are created.

**Stage 2 — Menu.** The Owner creates Categories (parent and child) via `POST /api/categories`, Units of Measurement via `POST /api/uoms`, and then creates SINGLE items via `POST /api/items` with basic information (name, description, image, category, unit, VAT, availability). Next, the Owner creates Choice Categories via `POST /api/choice-categories` — these are separate, reusable master data, where each Choice Category has min/max group rules and a list of Modifiers (each Modifier has its own per-modifier min/max and extra_price). Finally, the Owner creates SET_MENU items via `PUT /api/items/{itemId}/set-menu` and uses the Set Menu Configurator to assign Main Components (item references + quantity + the `is_fixed` flag) and to attach Choice Categories from the catalog.

**Stage 3 — Pricing.** The Owner creates Price Tables via `POST /api/price-tables`, creates Price Variants (time/area conditions) via `POST /api/price-tables/{priceTableId}/variants`, assigns prices to each item/combo via `PUT /api/price-variants/{priceVariantId}/entries`, and activates the Price Table.

**Stage 4 — Tax & Service Charge.** The Owner sets the default VAT on each Item, configures the service charge percentage for each Area, and enables/disables automatic service charge.

**Stages 5–7 — Operations.** The Owner enables payment methods (Cash/QR — Card is deferred to v2) and configures providers, defines shifts via `POST /api/shifts` (start time, end time), creates Kitchen Stations via `POST /api/kitchen-stations`, registers printers via `POST /api/print/printers/register` and assigns them to Kitchen or Cashier via `PUT /api/cashier/print-config`.

**Stage 8 — Access Control.** The Owner reviews the **Permission Catalog** (read-only, seeded data — both individual Permissions and Permission Groups grouped by subsystem for UI navigation). Then creates **Staff Accounts** via `POST /api/access/staff-accounts` by entering basic info and picking a **Role** from the dropdown (Owner / Manager / Cashier / Order Staff / Kitchen Staff, or custom). On account creation, the system auto-populates the account with that role's default permission set (from seeder code). Owner can then customise per-account by ticking/unticking individual permissions via `PUT /api/access/staff-accounts/{id}/permissions`. *(Role is a label only — does not carry permissions in the schema. See CLAUDE.md §6.)*

**Stage 9 — Discount Policies.** The Owner creates Discount Policies via `POST /api/discount-policies` in two types — Bill-level (threshold-based) and Quantity-based (item + quantity threshold) — and sets the Active flag, Auto-apply flag, and day-of-week applicability.

After completion, the system validates setup completeness. If complete, the system is "ready for operation". If incomplete, the Owner returns to the Dashboard.

### Business Rules
- Counters must be created before Areas; an Area cannot exist without a parent Counter (`AreaErrors.CounterNotFound`).
- The spatial hierarchy is `Counter → Area → Table`.
- Each Area is configured with a `menu_path` that defines which Categories appear on its POS menu. Including a parent category implicitly includes all descendants (ancestor extraction in `GetMenu` handler — see CLAUDE.md §26).
- Categories form a flexible tree with no enforced type — Owner decides their own organization.
- An Item is visible on the POS menu only when its Category (or an ancestor) is in the Area's `menu_path`, the active Price Table has a price, and the Item is `is_available = true`. Additionally, the item must not be locked via `ItemAreaLock` for that Area (F5).
- Tax/Service Charge must be configured after Areas and Items exist.
- Choice Categories must be created before configuring SET_MENU items.
- Permissions are seeded data; Owner cannot CRUD them.
- Predefined system roles cannot be deleted; only custom roles can (`Role.IsSystemRole` flag).

---

## F2 — Dining Experience (End-to-End)

**Trigger:** A customer enters the restaurant.

**Actors:** Customer · Order Staff · Kitchen Staff · Cashier · System

**Pre-condition:** The system is fully set up; staff are logged in, have selected a Counter, and Cashier has opened a CashDrawerSession on that Counter.

### Phase 1 — Seating

The customer enters. The Order Staff opens the **Floor Plan** on the POS (`GET /api/cashier/floor-plan?counterId=`) — note that the Floor Plan is scoped to the staff's currently selected **Counter**, so only Areas attached to that Counter are visible. Each table shows its current status (Available/Occupied) and who is operating on it (via the table lock display). After choosing an empty table, the Order Staff taps to acquire the **table lock** (`POST /api/cashier/tables/{id}/lock`) — this ensures only one staff member can operate on the table. The lock has a 60-second TTL, refreshed by any write action. The Order Staff creates a new Ticket (`POST /api/cashier/tickets` with `{ tableId, guestCount }`). The system derives the Area and Counter from the table, checks that an OPEN CashDrawerSession exists at that counter, snapshots the Area's ServiceCharge% and ServiceChargeVat%, creates a new Ticket (Code = `TK-yyyyMMdd-Id`), and marks the table as "Occupied". The customer is escorted to the table.

### Phase 2 — Ordering

The customer reviews the menu and decides on items. The Order Staff browses the menu on the POS by category or searches by name/code (`GET /api/cashier/menu?tableId=`). The menu shown is **filtered by the current Area's `menu_path`** — only items whose Category (or an ancestor Category) is in the path are visible. Additionally, items must have a price configured in the **active Price Table**, be marked `is_available = true`, and not be locked via `ItemAreaLock` (F5); if any of these conditions fail, the item is silently hidden. When an item is selected, the **Item Detail Modal** opens with different UI depending on `type`:

- **If SINGLE:** The Order Staff inputs quantity, adds notes (e.g., less spicy, no sugar), and confirms.
- **If SET_MENU:** The modal displays two sections. The Main Components section lists fixed and optional components — components with `is_fixed=true` appear locked, while components with `is_fixed=false` appear checked-by-default but can be un-ticked to skip. The Choice Categories section displays each attached CC as a collapsible group with its modifiers. When the modal opens, the system auto-ticks modifiers from top down up to `max_choice` of the CC (when `min_choice > 0`). The Order Staff can adjust selections but must respect both group-level and per-modifier min/max rules (`SetMenuValidator` — see CLAUDE.md §28). The set price updates dynamically: `base_price + sum(ExtraPrice of selected modifiers)`.

Each item added calls `POST /api/cashier/tickets/{id}/cart-items` — the server validates the set-menu selection (fixed components, min/max choices, modifier quantities), resolves the item's price via the shared `MenuPricing.ComputePrices`, snapshots all fields (ItemCode, ItemName, Uom, UnitPrice, VAT%, SC%), and triggers `CartRecomputeService` to recompute the cart totals.

The Order Staff can edit items (`PUT /api/cashier/tickets/{id}/cart-items/{cartItemId}` — qty, notes, or reconfigure modifiers) or remove items (`DELETE /api/cashier/tickets/{id}/cart-items/{cartItemId}` or qty=0). Once ready, they tap **Send Order** (`POST /api/cashier/tickets/{id}/send-order`). The system copies CartItems → OrderItems (snapshotting KitchenStationId), supports **partial send** — select a subset via `cartItemIds` (kept items move to a new DRAFT Order preserving batch numbering, see F9), flips the Order DRAFT→SENT, recomputes the ticket via `TicketRecomputeService`, and auto-evaluates discount policies.

### Phase 3 — Kitchen Preparation

The KDS (`GET /api/kitchen/orders`) displays the new order. The Kitchen Staff views the details: table number, time, item list with notes. The Kitchen updates status from **New (PENDING) → PROCESSING** when cooking starts via `POST /api/kitchen/order-items/start-cook` (this also deducts stock via BOM). When done, the Kitchen updates status **→ READY** via `POST /api/kitchen/order-items/mark-ready`. The Order Staff marks the item as **→ DONE** via `POST /api/cashier/tickets/{id}/order-items/mark-done` (or the Kitchen can use `MarkReadyComponent` for set menu components). The KDS detects delayed items via polling — any item exceeding expected prep time is flagged LATE. **NOTE: This is PARTIAL — the BE config key `kitchen.late_threshold_minutes` (default 15) exists but is NOT consumed by handlers. The FE hardcodes a 30-minute threshold instead, creating a known BE/FE mismatch.** The LATE flag is derived at read time on the FE, not stored server-side.

### Phase 4 — Customer Dining

The customer eats. During this phase, two events may occur:
- The customer wants to order more → return to Phase 2 (add CartItems to the same OPEN Ticket, then Send Order again).
- An item already sent needs to be cancelled → trigger **Exception E1**.

When finished, the customer requests payment.

### Phase 5 — Payment Processing

The Cashier opens the active bill on the Cashier terminal (`GET /api/cashier/tickets/{id}`). The system displays the **Bill Review Screen** with subtotal, VAT, service charge, discount, and total.

**Discount handling:** Discount policies with `IsAutoApply = true` are already evaluated and applied server-side during SendOrder — the Cashier does nothing. If a manual discount is needed, the Cashier taps "Apply Discount" and picks from the list of active policies (`GET /api/discount-policies`), then confirms (`POST /api/cashier/tickets/{ticketId}/discount-policy` with `{ discountPolicyId: int }` in body). The server evaluates conditions against the current ticket (DaysOfWeek gate, Area scope, threshold check), picks the best match, and applies it. Percent-based discount engine re-derives from attached policy each recompute. Only one policy at a time — the Cashier must remove the current discount (`DELETE /api/cashier/tickets/{id}/discount`) before applying a different one.

The Cashier prints a temporary bill for the customer to verify. Then the Cashier initiates the payment transaction.

The Cashier selects the payment method:
- **Cash:** `POST /api/cashier/tickets/{id}/payments/cash` with received amount.
- **QR:** `POST /api/cashier/tickets/{id}/payments/qr` — the system creates a QR via SePay API and polls status. If Pending → keep checking; if Failed/Cancelled → cancel via `POST /api/cashier/tickets/{id}/payments/{paymentId}/cancel` and return to method selection; if Success → continue.

The system tracks total received via `GetPaymentStatus`. Comparison:
- **Received < Total:** display the missing amount and return to method selection (multi-transaction flow).
- **Received > Total:** the Cashier calculates and returns change.
- **Received = Total:** continue.

### Phase 6 — Closing

The system asks whether the customer requests a VAT invoice. If yes, the Cashier inputs the customer information (name, tax code, address, email) — the data is stored in the dedicated `EInvoice` table (ready for future integration).

The Cashier confirms payment and closes the bill via `POST /api/cashier/tickets/{id}/close`. Ticket status → **CLOSED** (not CLOSDED — note the spelling `TicketStatus.Closed`). The table is marked as available. The customer leaves the restaurant.

### Business Rules
- The ticket (bill) is the unit that spans the customer session, from "open table" to "close bill".
- Each ticket is OPEN.
- An item can only be cancelled when its status is PENDING (not PROCESSING / READY / DONE) — see E1. For PROCESSING+ items, use the refund pattern (F10).
- A single bill can have multiple payment transactions (cash + QR mix).
- VAT invoice is the customer's independent option, not tied to overpayment.
- Service charge is automatically computed based on the table's area rule (snapshotted at ticket open).
- KDS status flows linearly: PENDING → PROCESSING → READY → DONE (no rollback).
- A table only becomes available when its ticket is fully closed and no other OPEN tickets remain on it.
- Auto-apply discounts are applied immediately when conditions match, with no Cashier action required.

---

## F3 — Reporting & Analytics

**Trigger:** A manager opens the Reporting Dashboard (daily/weekly/monthly).

**Actors:** Manager · System

**Pre-condition:** The manager has a role with Reporting permissions.

### Main Flow

The manager logs in and opens the Reporting Dashboard in NextERP. The system shows an overview with quick stats. The manager picks one of nine report types:

| Report | Endpoint |
|---|---|
| Revenue Report | `GET /api/reports/revenue` |
| Detailed Revenue Report | `GET /api/reports/revenue/detail` |
| Item Report | `GET /api/reports/items` |
| Item Sales Detail | `GET /api/reports/items/detail` |
| Category Report | `GET /api/reports/categories` |
| Top Seller Report | `GET /api/reports/top-sellers` |
| Shift Report | `GET /api/reports/shift` |
| Stock Alert Report | `GET /api/reports/stock-alert` |
| Ingredient Consumption | `GET /api/reports/ingredient-consumption` |

The manager applies common filters (date range, area, shift, category). The system queries data and renders a chart + table. If no data is found, the system shows an empty state and lets the manager change filters.

The manager views the chart and numerical data. They can drill down to see the underlying bills or line items (especially for Detailed Revenue).

**AI Operations Assistant is DEFERRED** — see Requirements.md FR-MGR-03. No code exists for this feature in the current release.

Finally, the manager can export the report to Excel or PDF (`GET /api/reports/{type}/export`). The export preserves filter context. The manager can then choose another report or close the dashboard.

### Business Rules
- Only users with a role containing Reporting permissions can access this flow.
- Reports are read-only.
- Export preserves filter context (it does not expose data outside the applied filter).

---

## F4 — Open / Close Shift (Cashier)

**Trigger:** The cashier starts or ends a shift.

**Actors:** Cashier · System

**Pre-condition:** The cashier has an active account with a role that has shift permissions.

### Main Flow — Open Shift

The cashier logs in. After authentication, the system presents the **Counter Selection Screen** — the cashier picks the Counter where they will work for this shift (e.g., "Main Counter", "VIP Counter"). The shift session is scoped to this Counter, meaning all bills, transactions, and the eventual shift report belong to that Counter context.

The system then asks which shift to open. The cashier physically counts the cash in the drawer, then opens the **Open Shift Cash Count Screen** and inputs the bill quantities by denomination (500,000d, 200,000d, 100,000d, 50,000d, 20,000d, 10,000d, 5,000d, 2,000d, 1,000d). The system automatically computes the total opening cash.

The cashier confirms via `POST /api/cash-drawers/open` with `{ shiftId, openingCash }`. The system marks the CashDrawerSession as OPEN (status OPEN). From this point onward, the cashier can process bills for tables in Areas belonging to the selected Counter.

### Main Flow — Close Shift

At the end of the shift, the cashier requests close shift via `POST /api/cash-drawers/close`. The cashier counts the physical cash again and inputs the closing amounts by denomination (same as opening).

The system computes (`CloseCashDrawer` handler):
- **Expected closing** = Opening + sum of cash transactions during the shift
- **Actual closing** = Cashier's input
- **Variance** = Actual − Expected (can be positive, negative, or zero)

The system displays the variance — it is only logged, not blocking (per the design decision: "just record; managers will detect later via reports").

The system generates the Shift Report with full information: opening/closing cash breakdown by denomination, list of cash and QR transactions, discounts applied, voids, and variance. The cashier prints the Shift Report. The system closes the session (status CLOSED), and the cashier logs out.

### Business Rules
- The cashier cannot process bills without opening a CashDrawerSession first.
- A cashier can only have one OPEN CashDrawerSession at a time (enforced by handler).
- Variance is recorded for every shift, no manager approval required.
- The Shift Report must be printed before closing the shift (audit purpose).
- All operational endpoints look up the OPEN CashDrawerSession for the current staff/counter at runtime (`ICurrentStaff`).
- Pending QR transactions block shift close — "Resolve pending QR first."

---

## F5 — Item Out-of-Stock (per Area)

**Trigger:** The kitchen detects that an ingredient is out of stock, or needs to pause an item per area.

**Actors:** Kitchen Staff · System · Order Staff / Cashier

**Pre-condition:** The item is currently active and may have pending orders.

### Main Flow

The Kitchen Staff toggles **Item Availability** on the KDS via `POST /api/kitchen/items/{itemId}/lock-area` (or unlocks via `POST /api/kitchen/items/{itemId}/unlock-area`). This creates/deletes an `ItemAreaLock` record — the lock is **per-area**, not global. The kitchen can lock:
- A specific item in specific areas (list of `AreaIds`)
- All serving areas for the item (`AllServingAreas = true`)
- Optionally cascade to SET_MENU items that contain the locked item (`LockContainingSetMenus = true`)

The system writes `StaffNotification` records for affected counters (polled by the POS frontend — see G.2). The effect on the POS:

1. **Blocks new orders:** the POS menu (`GetMenu`) filters out items locked for that Area — the item is hidden.
2. **Affects existing drafts:** if a CartItem exists for a now-locked item, the FE shows a warning before Send Order.

The Kitchen can toggle the item back to available via `POST /api/kitchen/items/{itemId}/unlock-area` at any time (e.g., when a new ingredient batch arrives).

### Business Rules
- The kitchen does **not** cancel orders themselves. The kitchen only signals the out-of-stock condition; the responsibility to communicate with the customer and cancel items belongs to the Order Staff / Cashier via E1.
- Item availability is per-area, not global. An item locked in Garden Area can still be ordered at VIP Area.
- Locking a component item (e.g., beef) can cascade to SET_MENU items that include it.

---

## F6 — Table Reservation

**Trigger:** A customer phones the restaurant to book a table for a future time.

**Actors:** Customer *(by phone — not a system user)* · Order Staff / Cashier · System

**Pre-condition:** The system is fully set up; staff are logged in and have selected a Counter.

### Main Flow — Create Reservation

The customer calls. The staff member opens the **Reservation** screen and first picks the target time. The system shows the **Floor Plan projected to that time** (`GET /api/cashier/reservations/floor-plan-projection?targetTime=`) — any table whose hold window would overlap the new booking is shown unavailable, with the overlapping reservations overlaid. The staff ticks one or more tables (a large party may book several, all in the same Counter), enters name, phone, guest count, and an optional note, then saves via `POST /api/cashier/reservations`. The system creates a **Reservation** (status **BOOKED**) with a `ReservationTable` row per booked table. Booking must be at least `min_advance_minutes` ahead (configurable, default 120) — else rejected; this also blocks past times.

The tables are **not** blocked. A table is only "held" while now falls inside a BOOKED reservation's **hold window** `[target - pre_buffer, target + grace_period]`, computed at read time. **No placeholder bill, no lock.**

### Main Flow — Seat the Customer

When a reserved customer arrives, the Cashier opens the **Reservation List** (`GET /api/cashier/reservations` — scoped to the current Counter, time-sorted, BOOKED rows highlighted), finds the reservation and taps **"Seat"** (`POST /api/cashier/reservations/{id}/seat`). The seat screen shows the **realtime** floor plan with the booked tables **auto-selected but editable** (staff may swap to other free tables). On confirm, the system opens **one independent Ticket per selected table** (linked via `Ticket.ReservationId`, on the **actual seated** tables), sets the reservation **→ ARRIVED**, and marks those tables **Occupied**. Flow continues as **F2** from Phase 2.

### Alternative — No-show

If the customer never arrives, the reservation remains BOOKED. After `target + grace_period`, the hold window expires — the table is available for walk-ins. The staff can manually cancel the reservation as "khong den" (no-show). There is **no** automatic NO_SHOW status or nightly cron — the system computes hold windows at read time only.

### Alternative — Cancellation

If the customer phones to cancel before the booking time, the staff cancels via `PUT /api/cashier/reservations/{id}/cancel` (status **→ CANCELLED**, reason required).

### Walk-in conflict

Opening a walk-in bill on a table with an upcoming/active reservation shows a warning ("This table has a reservation at HH:MM") but **allows** it — hold never blocks.

### Business Rules
- A reservation holds a table only while `status = BOOKED` and `now` is inside the hold window. No placeholder bill, no lock.
- On each table, two BOOKED reservations may not have overlapping hold windows. All tables in a reservation share one Counter.
- Walk-in bills on a reserved table are warned but allowed.
- Past `target + grace_period`, a BOOKED reservation's hold window expires; no automatic state change.
- Seat opens one Ticket per actual selected table; Create/Cancel don't lock tables, only Seat does.
- `pre_buffer`, `grace_period`, `min_advance_minutes` are restaurant-wide config (`ConfigValue`).

---

## F7 — Staff Scheduling

**[NOT IMPLEMENTED]**

No code exists in the current codebase for Staff Scheduling. The following features are absent:
- No `Schedule`, `ScheduleAssignment`, `WorkPosition`, `ShiftSwap` domain entities
- No Schedule handler directory in `Rpom.Application`
- No Schedule endpoint in `Rpom.Api`

**Status:** Deferred. If implemented in a future version, the design can reference the previous spec in the archived design documents.

---

## F8: Order Item Lifecycle

### Flow

```
SendOrder → OrderItem.status = PENDING
    │
    ├── Kitchen: StartCook → PROCESSING (Order SENT→PROCESSING)
    │       │
    │       └── Kitchen: MarkReady → READY
    │               │
    │               └── Order Staff: MarkDone → DONE
    │
    └── Order Staff: Cancel (only from PENDING) → CANCELLED
            │
            └── TicketRecompute (recalculate totals without cancelled items)
```

### Endpoints

| Action | Endpoint | Who |
|---|---|---|
| StartCook | `POST /api/kitchen/order-items/start-cook` | Kitchen (Cashier version `POST /api/cashier/tickets/{id}/order-items/start-cook` is inactive — commented out) |
| MarkReady | `POST /api/kitchen/order-items/mark-ready` | Kitchen (Cashier version `POST /api/cashier/tickets/{id}/order-items/mark-ready` is inactive — commented out) |
| MarkDone | `POST /api/cashier/tickets/{id}/order-items/mark-done` | Order Staff |
| Cancel | `POST /api/cashier/tickets/{ticketId}/order-items/cancel` | Order Staff / Cashier |

All endpoints accept `{ orderItemIds: long[] }` for multi-item batch operations.

### Side effects
- **StartCook:** Order SENT→PROCESSING, deduct stock via BOM (`StockMovement` per material, reference `ORDER_DISH`).
- **Cancel:** Calls `TicketRecomputeService` — removes cancelled items from Subtotal/VAT/Total.
- **MarkDone/Cancel:** If all OrderItems on a ticket are DONE or CANCELLED → Order → DONE.
- All actions require table lock + ticket OPEN.

### Status colors (FE convention)
| PENDING | PROCESSING | READY | DONE | CANCELLED |
|---|---|---|---|---|
| Gray | Orange | Blue | Green | Red |

---

## F9: Partial Send Order

### Flow
```
AddCartItem x 3 → Cart [A, B, C]
    │
    ├── SendOrder { cartItemIds: [A, B] }
    │       ├── A, B → OrderItem (SENT), cart cleared
    │       ├── C → new DRAFT order (next batch number)
    │       └── TicketRecompute (totals from sent items A+B only)
    │
    └── SendOrder { cartItemIds: null } (send all)
            ├── C → OrderItem (SENT), cart cleared
            └── TicketRecompute (totals from all items A+B+C)
```

### Rules
- `cartItemIds: null/empty` = send ALL cart items.
- Kept items move to new DRAFT order (preserves batch numbering).
- After each send, auto-apply discount policies if conditions met.
- `TicketItemSum` rebuilt from all non-cancelled OrderItems after each recompute.

---

## F10: Damaged-Dish Refund (Negative-Qty OrderItem)

**Trigger:** A cooked dish is damaged/wrong/returned after it has reached PROCESSING, READY, or DONE status.

**Actors:** Order Staff / Cashier · System

**Pre-condition:** The original OrderItem exists with status PROCESSING, READY, or DONE. (PENDING items use E1 Cancel instead.)

### Main Flow

The Cashier opens the ticket containing the item to refund. They tap "Add Refund Line" (`POST /api/cashier/tickets/{id}/refund-line` with `{ orderItemId, quantity, cancellationReasonId, cancellationNote }`). The server:

1. Validates the original OrderItem exists and is not already PENDING (PENDING uses Cancel, not refund).
2. Creates a **new CartItem** with **NEGATIVE Quantity**, snapshotted from the original OrderItem's pricing fields, linked via `OriginalOrderItemId`.
3. Sets status PENDING on this refund CartItem.
4. The Cashier then sends it through the normal Send Order flow → the refund becomes an OrderItem with negative quantity, following the standard lifecycle PENDING → ... → DONE.

The refund item reduces the bill subtotal. The discount engine handles negative items by setting discount percent to 0 for those lines.

### Business Rules
- Quantity is specified as a positive number (the handler negates it internally).
- Reason is required (`CancellationReasonId`).
- If the ticket is already CLOSED, open a NEW Ticket for the refund.
- Original OrderItem's snapshot fields (UnitPrice, VAT%, SC%) are preserved.
- Stock deduction is NOT reversed — the dish was already consumed/wasted.

---

## E1 — Cancel Item After Send to Kitchen

**Trigger:** Customer changes mind / staff input error / kitchen reports out of stock (via F5).

**Actors:** Order Staff (or Cashier) · Kitchen Staff · System

**Pre-condition:** The item has been sent to the kitchen and its status is PENDING (not yet PROCESSING, READY, or DONE).

### Main Flow

The Order Staff opens the active bill containing the item to cancel. They select the item and tap Cancel (`POST /api/cashier/tickets/{ticketId}/order-items/cancel`). The system checks the current status:

- **If status = PENDING:** the flow continues — the item can be cancelled.
- **If status = PROCESSING, READY, or DONE:** cancellation through this flow is blocked; use the refund pattern (F10) instead.

The Order Staff confirms the cancellation with a reason (from `CancellationReason` lookup + optional note). The system:
1. Sets OrderItem status → CANCELLED
2. Calls `TicketRecomputeService` to recalculate Subtotal/VAT/Total
3. Notifies KDS via `StaffNotification` record; KDS polls and sees the cancelled marker highlighted
4. Writes an `AuditLog` entry with user, time, and reason
5. If all non-cancelled items were moved → Order → DONE

### Business Rules
- An item can only be cancelled via this flow when its status = PENDING.
- Every cancellation must have an audit log with reason.
- Cancelled items are visibly highlighted on the KDS so the kitchen knows to stop or discard.
- Cancelled items remain in history; they are not physically deleted.

---

## E2 — Transfer Table

**Trigger:** A customer requests a table change (more space, different area, etc.).

**Actors:** Order Staff · System

**Pre-condition:** A bill is active on the source table.

### Main Flow

The Order Staff opens the bill on the current table and selects "Transfer Table" (`POST /api/cashier/tickets/{id}/transfer-table` with `{ destinationTableId }`). The system:

1. Validates the destination table is Available and not held by another staff.
2. Updates `Ticket.TableId` to the new table.
3. Sets old table → Available, new table → Occupied.
4. Re-snapshots ServiceCharge% and ServiceChargeVat% from the destination Area (new Area rules apply).
5. Calls `TicketRecomputeService` to recalculate totals with new SC%.
6. Writes an `AuditLog` entry: source → destination tables.

Pending kitchen orders on the KDS are updated with the new table number via polling.

### Business Rules
- Only available tables (not Occupied, not held) can be selected as targets.
- The Ticket ID does not change — only the table reference changes.
- Service charge is recalculated if the destination Area has a different SC% rule.

---

## E3 — Merge Bills

**Trigger:** Multiple groups in different tables want a unified payment.

**Actors:** Order Staff · System

**Pre-condition:** At least 2 tickets are OPEN, no payment initiated (`PaidAmount = 0`), and neither ticket has PENDING payment transactions.

### Main Flow

The Order Staff opens the destination (target) ticket and selects "Merge Bill" (`POST /api/cashier/tickets/merge` with `{ sourceTicketId, destinationTicketId }`). The server:

1. Validates: both tickets OPEN, same Area, Cash Drawer OPEN for the Area's Counter, source table held by current staff, destination table not held by another staff.
2. Moves ALL non-Deleted Orders and ALL non-Deleted Payments from source to destination, renumbering Order batches sequentially after the destination's highest OrderNumber.
3. Items keep their kitchen status and snapshot pricing fields.
4. Creates CANCELLED copies of all transferred Orders, OrderItems, OrderItemDetails, and Payments on the source ticket as an audit trail (status CANCELLED, with note "Merged into ticket {code}").
5. Guest counts are summed into the destination.
6. Source ticket is marked CANCELLED with `CancellationReason.Code = "MERGE"`.
7. Source table lock is released. If no other OPEN tickets remain on the source table, the table returns to Available.
8. Two audit log entries: `MERGE` on source, `MERGE_RECEIVE` on destination. Bumps FLOOR_PLAN, KITCHEN, PRICING domain versions.

### Business Rules
- Both tickets must be OPEN and in the same Area.
- No PENDING payment transactions on either ticket.
- Service charge is **not** recalculated — items keep their original `ServiceChargePercent` snapshot.
- Source ticket is CANCELLED (not a separate "merged" status). `CancellationNote` references the destination ticket code.
- CANCELLED copies of moved data left on source as audit trail.
- Source table freed only if no other OPEN tickets remain on it.

---

## E4 — Split Bill

**Trigger:** Customers in one bill want to pay separately (each pays their own portion).

**Actors:** Cashier · System

**Pre-condition:** The source ticket is OPEN, `PaidAmount = 0`, no PENDING payment exists, and the Cash Drawer for the Area's Counter is OPEN.

### Main Flow

The Cashier opens the source ticket and selects "Split Bill". The system displays a preview (`POST /api/cashier/tickets/split/preview`). The Cashier selects items to move, choosing one of two destination modes:
- **Existing OPEN ticket** (`destinationTicketId`) — must be OPEN, same Area, no PENDING payment.
- **New ticket on a table** (`destinationTableId`) — the table must be in the same Area and not held by another staff. The system auto-opens a new Ticket on that table.

The Cashier confirms (`POST /api/cashier/tickets/split`). For each selected item:
- **Full quantity transfer** (`quantity >= current`): the OrderItem row is re-parented to the destination.
- **Partial transfer** (`quantity < current`): source quantity reduced; a new OrderItem created on the destination.

Items retain their kitchen status (PENDING / PROCESSING / READY / DONE). The destination receives a single new Order batch with notes "Tach tu hoa don {source.Code}".

After the move: if all non-Cancelled items moved from a source Order → Order DELETED; otherwise, roll up status from remaining items. Both tickets recomputed. Audit log: `SPLIT` on source.

### Business Rules
- Source ticket must be OPEN with `PaidAmount = 0` and no PENDING payment.
- Destination must be OPEN (or the new ticket will be OPEN), same Area as source.
- Transferred quantity must not exceed the source OrderItem's current quantity.
- Items keep their original kitchen status and snapshot pricing.
- Payments are **not** split — only items move. Each ticket paid independently afterward.
- Both tickets remain OPEN after split; can be further operated on.
- Duplicate OrderItemId in request is rejected. At least one item must be selected.

---

## ~~E5 — Reopen Bill~~ (REMOVED)

> **This flow was removed.** Both `CLOSED` and `CANCELLED` are hard terminal — there is no reopen.

**Replacement workflows** (post-close corrections):

- **Damaged dish discovered after DONE** → use the damaged-dish refund pattern (F10): create a new refund line on the same OPEN Ticket. If the Ticket has already been CLOSED, open a NEW Ticket for the refund.
- **Wrong payment record** → soft-delete the payment row (`PaymentTransaction.Status = 'DELETED'`); audit trail preserved. Re-enter the correct payment as a new row.
- **Wrong VAT invoice** → open a NEW Ticket with a new EInvoice row; the original EInvoice stays intact for the tax audit trail.

This trade — no reopen, simpler state machine — is intentional for v1 capstone scope.

---

## Cross-References Between Flows

| Flow | References |
|---|---|
| F2 (Dining) Phase 4 | Triggers E1 if a PENDING item needs cancellation; F10 if PROCESSING+ item needs refund. |
| F2 Phase 5 | Refers to F5 if an out-of-stock alert occurs. |
| F5 (Out of Stock) | Triggers E1 at the end of the flow for pending items. |
| F6 (Reservation) | "Seat the Customer" opens a Ticket and continues into F2 from Phase 2. |
| E4 (Split Bill) | Transfers selected items to another OPEN ticket (existing or newly-opened on a table). Each ticket is then paid independently. |

---

## Cross-Cutting: Counter Context (Spatial Scoping)

The spatial hierarchy in RPOM is **Counter → Area → Table**. After authentication, every operational user (Order Staff, Kitchen Staff, Cashier, Manager) is presented with a **Counter Selection Screen** and must choose one Counter for the session.

**Effect on every flow:**
- **F1 (System Configuration)** — Stage 1 (Layout) starts by creating Counters before Areas. Each Area attaches to one Counter.
- **F2 (Dining Experience)** — The Floor Plan, Active Bills, and all order/payment screens are scoped to the staff's selected Counter. Only Areas attached to that Counter are visible (`GetFloorPlan` filters by `counterId`).
- **F3 (Reporting)** — Reports may include a Counter dimension as a filter.
- **F4 (Open / Close Shift)** — The CashDrawerSession is opened on a specific Counter (`OpenCashDrawer.Command` receives `CounterId`). Two cashiers on different counters operate two independent sessions.
- **F5 (Item Out-of-Stock)** — Notifications (`StaffNotification`) are created per counter of affected areas; POS polls for notifications.
- **F6 (Table Reservation)** — The Reservation List and projected Floor Plan are scoped to the staff's selected Counter.
- **F7 (Staff Scheduling)** — **[NOT IMPLEMENTED]**.
- **E1–E4 (Exceptions)** — All exception flows operate within the staff's current Counter context.

**Switching Counter mid-session:** The user must close the current CashDrawerSession and open a new one on the new Counter.

---

## Cross-Cutting: Audit Logging

Every flow above writes audit log entries for its critical actions. The audit log is **not** displayed on a dedicated viewer screen; instead, each operational screen embeds an **Audit Log panel** scoped to its domain entity. The `AuditLog` table is polymorphic (one table for all entities).

| Flow | Logged actions visible on |
|---|---|
| F1 — System Configuration | Audit panel on each Master Data Edit screen (Area, Item, Pricing, Role, etc.) |
| F2 — Dining Experience | Audit panel on Ticket Detail (covers open, items, sends, discount, payment, close) via `GET /api/cashier/tickets/{id}/audit-log` |
| F3 — Reporting | (Read-only flow — no audit entries written) |
| F4 — Open / Close Shift | Audit panel on Shift Report (open, close, variance) |
| F5 — Item Out-of-Stock | Audit panel on Menu Item screen (availability toggles) and on affected Ticket Detail (cancelled items) |
| F8 — Order Item Lifecycle | Audit entry on Ticket Detail for each status transition |
| E1 — Cancel Item | Audit entry on Ticket Detail (with reason) |
| E2 — Transfer Table | Audit entry on Ticket Detail showing source to target tables |
| E3 — Merge Bills | Two audit entries: `MERGE` on source and `MERGE_RECEIVE` on destination ticket |
| E4 — Split Bill | Single audit entry `SPLIT` on source ticket |
| F6 — Table Reservation | Audit panel on Reservation Detail (created, seated, cancelled) |

This ensures full traceability of every operational change without requiring users to navigate to a separate audit module.

---

## Cross-Cutting: Polling-based Real-time Sync

RPOM uses **polling-based version sync** (no WebSocket/SignalR). The frontend polls `GET /api/sync/versions?scopes=...` every 2–60 seconds depending on scope. When a version changes, the FE re-fetches the relevant data.

| Scope | Bumped by | FE poll interval |
|---|---|---|
| `FLOOR_PLAN` | Table lock, Ticket open/close, Transfer, Merge, Split | ~2s |
| `MENU` | Item/Category CRUD | ~2s |
| `PRICING` | Price Table/Variant/Entry CRUD | ~2s |
| `KITCHEN` | OrderItem status change (StartCook, MarkReady, MarkDone) | ~2s |
| `ACCESS` | Permission/Role/StaffAccount CRUD | ~60s |

For cross-cutting real-time notifications (e.g., Item Out-of-Stock), the system writes `StaffNotification` rows that the POS polls and displays as banners.

---

## Cross-Cutting Behavior Reminders

| | |
|---|---|
| **Counter context** | All operational screens scoped to the logged-in user's selected Counter |
| **Audit log** | Every state-changing operation writes an entry — user, timestamp, entity, action, summary |
| **Soft-delete** | All master data deletes are soft (`is_active = false`); preserve history |
| **Optimistic concurrency** | Ticket uses `Version` int + EF `IsConcurrencyToken` for multi-user safety |
| **Snapshot pattern** | CartItem/OrderItem/TicketItemSum/TicketPaymentDetail snapshot all pricing fields at creation time (immutable) |
| **Polling-based sync** | No WebSocket. FE polls `GET /api/sync/versions` at intervals |

---

## Quick Reference — Edge Case Patterns

| Scenario | Pattern |
|---|---|
| Race conditions on shared entity | Optimistic concurrency (`Version` + `IsConcurrencyToken`) |
| Multi-step check-act across tables | `SELECT FOR UPDATE` in transaction |
| Network drops during write | Idempotency keys (SendOrder, Payments) |
| Manager-override of a system rule | Allowed + logged + flagged; warn never block at the human boundary |
| Hardware/external service offline (printer, QR provider, LLM) | Graceful fallback + alert; never crash the dining flow |
| Customer change-of-mind mid-flow | Allow; cancel with Cancellation Reason (E1); recompute totals |
| Closed bill needs correction | Cannot reopen (E5 removed). Open new Ticket for refund (F10). |
| Overlapping holds on table (reservation vs walk-in) | Warn but allow; hold never blocks walk-in |
| PENDING QR stuck | Cashier can manually cancel pending QR; loop back to method selection |

---

**Document Status:** v4 — Reconciled 2026-07-05 (fix 3 — cross-doc consistency fixes)
**Owner:** RPOM team
**Last Updated:** 2026-07-05
