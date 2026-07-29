# RPOM — Functional & Non-Functional Requirements

**Project:** Restaurant POS and Operations Management Platform (RPOM)
**Document type:** Requirements specification
**Version:** v3 — 2026-07-29 [verified 2026-07-29]

> **Verified 2026-07-29** against Application handlers + API endpoints. Gaps documented inline. Source code is the truth.
>
> **v3 changes (2026-07-29):** Staff Scheduling FRs (MGR-05..09, MGR-11, SYS-01..02, SYS-04) updated from DEFERRED→DONE — full backend endpoints, background jobs, NextERP UI, and tests confirmed in source. E-Invoice (CSH-07) updated from NOTE→DONE (feature-flagged). HTTPS (NFR-SEC-05) clarified — handled at Cloudflare edge.

---

## How to read this document

- **Functional Requirements (FR)** — what the system **must do**, expressed as testable "The system shall…" statements, grouped per actor. Each maps back to a Major Feature capability code.
- **Non-Functional Requirements (NFR)** — how well the system must perform. NFRs are **cross-cutting** (they apply system-wide, not to one actor), so they are organized by quality category. A "Primary actors affected" column links each NFR back to who feels it.

> Convention: `FR-<ACTOR>-<n>` for functional, `NFR-<CATEGORY>-<n>` for non-functional.
>
> `[DEFERRED]` — domain entities defined but no API endpoints or UI (not built in v1). `[REMOVED]` — earlier spec versions but cut from scope. `[PARTIAL]` — partially implemented; the gap is noted inline. `[NOTE]` — supporting observation about implementation status. `[GAP]` — requirement not met in v2; struck through (applies only to NFRs).

---

# PART A — FUNCTIONAL REQUIREMENTS

## A.1. Owner *(maps to OWN-1..6)*

| ID | The system shall… | Maps to |
|---|---|---|
| FR-OWN-01 | let the Owner create, edit, and enable/disable **Counters, Areas, and Tables**. Table layout data is display-only on the POS Floor Plan — no drag-drop visual editor in v1. | OWN-1 |
| FR-OWN-02 | let the Owner set a **service charge percentage per area**, along with its before/after-tax calculation rule. **[DONE — `Area.ServiceChargePercent` / `ServiceChargeVatPercent` are now managed through a dedicated SC-per-area window (NextERP `WinServiceCharge`) backed by `GET /api/areas/service-charges` + `PUT /api/areas/{id}/service-charge` (2026-07-19). The before/after-tax rule itself is fixed by the pricing engine (SC on gross line subtotal, VAT on the SC), not a per-area toggle.]** | OWN-1 |
| FR-OWN-03 | let the Owner organize **menu categories** into a parent–child hierarchy. Two seeded roots: `Hang ban` (sellable items) and `Nguyen vat lieu` (raw materials). | OWN-2 |
| FR-OWN-04 | let the Owner define **menu items**. Item type (SINGLE or SET_MENU) is **derived**: an Item is a SET_MENU iff a `SetMenu` 1:1 row exists. Items carry name, image, base UoM, VAT%, stockable flag, recipe flag, and optional kitchen station assignment. | OWN-2 |
| FR-OWN-05 | let the Owner build **reusable Choice Categories** with modifier options and min/max selection rules, then attach them to SET_MENU items. | OWN-2 |
| FR-OWN-06 | let the Owner assign each item **one main category and any number of sub-categories** via the `ItemCategory` junction. | OWN-2 |
| FR-OWN-07 | let the Owner create **Price Tables** owning one or more **Price Variants** (price columns). Each variant has its own time window, day-of-week bitmask, optional Area scope, and independent `PriceEntry` rows (Item x Price). | OWN-3 |
| FR-OWN-08 | let the Owner **activate or deactivate a Price Table** without erasing historical prices. | OWN-3 |
| FR-OWN-09 | let the Owner define **discount policies** — bill-level threshold (`TICKET_THRESHOLD`) or quantity-based (`QUANTITY_ITEM`) — with auto-apply flag, active flag, and day-of-week rules. No ad-hoc cashier discounts. | OWN-4 |
| FR-OWN-10 | let the Owner define **roles** (labels only — permissions are assigned directly to accounts) and view the **permission catalog** (seeded by developers). **[DONE — custom-role CRUD added (2026-07-20): `POST/PUT/DELETE /api/access/roles`, managed from the role panel in NextERP `WinStaffAccount`. System roles are immutable (no edit/delete); a role's `Code` is immutable; delete is blocked while any account still references it.]** | OWN-5 |
| FR-OWN-11 | let the Owner manage **staff accounts** — create, edit, assign a role, reset password, lock/unlock, and **override permissions** at the individual permission layer. **[DONE — account CRUD + per-account permission assignment via `SetStaffPermissions` (flat list of permission codes) is implemented. Group-level assignment is a deliberate non-goal: `PermissionGroup` is UI-only categorization (`PermissionGroup.cs`, `CLAUDE.md §6 "Permission Group — UI grouping only, không phải runtime auth"`); permissions live only at the individual layer in `StaffAccountPermission` (M:N account↔permission). Ticking a group node in the UI just bulk-toggles its leaf permissions — there is no group-level grant stored. This keeps auth flat and auditable with no hidden inheritance.]** | OWN-5 |
| FR-OWN-12 | let the Owner configure **payment methods** (CASH / QR), **shifts** (begin/end time), **kitchen stations** (item routing targets), **cancellation reasons** (predefined codes), and system **config values** (key-value store). **[DONE for shift / kitchen station / cancellation reason / config value (full CRUD). Payment-method CRUD is intentionally NOT built: the payment flow is hardcoded to CASH/QR — `CreateCashPayment.cs:132-135` and `CreateQrPayment.cs:129-132` always look up the fixed `PaymentMethodCodes.Cash`/`.Qr` and use the DB row only as an FK lookup + active gate. A new method would have no processing handler and deleting CASH/QR would break payments, so Create/Delete/Update carry no v1 value (only the `IsActive` flag is technically meaningful — it can disable QR). Reclassified from PARTIAL to a deliberate scope decision.]** | OWN-6 |
| FR-OWN-13 | let the Owner manage **raw-material items** (Nguyen vat lieu) — create / edit / soft-delete, define the **base unit**, configure **per-item UoM conversion** (alternative units with factor back to base), and set **low-stock threshold**. | OWN-7 |
| FR-OWN-14 | let the Owner define a **recipe (BOM)** for any sellable item flagged `HasRecipe = true`, listing ingredients with quantity and unit. The unit must be in the ingredient's UoM conversion table. | OWN-8 |
| FR-OWN-15 | let the Owner perform **manual stock adjustments** — `STOCK_IN` (nhập kho mới), `ADJUST_IN` (điều chỉnh tăng), `ADJUST_OUT` (hao hụt / hư hỏng) — entering quantity in any of the item's configured units. Reason is mandatory for ADJUST_*. **[DONE — `CreateStockMovement` FluentValidation now enforces `.NotEmpty().When(...)` for ADJUST_IN/ADJUST_OUT (2026-07-18); STOCK_IN stays optional. Covered by `CreateStockMovementValidatorTests`.]** | OWN-9 |
| FR-OWN-16 | let the Owner manage **cancellation reasons** — create, edit, enable/disable predefined codes (CUS_CHANGE_MIND, OUT_OF_STOCK, WRONG_DISH, FOREIGN_OBJECT, QUALITY, OTHER, ALLERGY). | OWN-6 |
| FR-OWN-17 | let the Owner register and manage **POS terminals** and **customer displays** bound to a Counter. | OWN-6 |

## A.2. Order Staff *(maps to OS-1..5)*

> **Reservation is a shared capability** of Order Staff and Cashier (Major Features OS-5 + CSH-7). To avoid duplication, the full reservation requirements are stated once under A.3 — **FR-CSH-09 (manage list / seat / cancel)** and **FR-CSH-10 (walk-in warning)** apply to Order Staff as well. Order Staff additionally own the "create from phone call" entry point below.

| ID | The system shall… | Maps to |
|---|---|---|
| FR-OS-01 | show Order Staff a **floor plan scoped to their selected counter**, with live table status (AVAILABLE, OCCUPIED, LOCKED, derived RESERVED), an area filter, and who is currently operating on each table. **[DONE via orthogonal fields, by design — `GetFloorPlan` returns occupancy as `Status` (AVAILABLE/OCCUPIED, `GetFloorPlan.cs:175`), the lock as `LockedByStaffId`/`LockedByName`/`LockedSince` (`:41-43`), and the booking as `UpcomingReservation` (`:40`). The client composes the displayed state: `FloorMap.tsx:110-117` derives `reserved = !occupied && reservation != null` and renders the lock as a separate badge. A single flat enum is deliberately NOT used — a table can be occupied *and* have an upcoming reservation, or be locked mid-operation, and collapsing those into one value would lose information.]** | OS-1 |
| FR-OS-02 | let Order Staff **acquire a table lock** (60s TTL, heartbeat) then **open a ticket** on the table, recording the guest count. | OS-1 |
| FR-OS-03 | let Order Staff **add items to the draft order** — by browsing or searching the menu — with quantity, modifiers, notes, and SET_MENU component configuration (skip main components, select from choice categories with default-tick logic). **[DONE. Browse by category works via `GetMenu`. Menu **search is client-side** (`MenuOrderPage.tsx` filters the loaded tree by name/code/description) — a server `menu/search` endpoint is a deliberate non-goal for a single restaurant's small menu. **Default-tick** is implemented FE-side (2026-07-28): `SetMenuModal.computeDefaultSelections` pre-selects the first `minChoice` un-locked modifiers (display order) of each required choice category, so the client no longer needs to submit every selection manually.]** | OS-2 |
| FR-OS-04 | let Order Staff **edit or remove items** while the order is still a draft (DRAFT state). | OS-2 |
| FR-OS-05 | let Order Staff **send the order to the kitchen** — transition DRAFT -> SENT. Supports **partial send** (selected `CartItemIds` only; kept items move to a new DRAFT order). | OS-2 |
| FR-OS-06 | let Order Staff **transfer table, merge bills** (source -> destination, source gets CANCELLED), **split bill** (move selected OrderItems to another OPEN ticket, keeping kitchen status and pricing), and **cancel a ticket** (OPEN -> CANCELLED). | OS-3 |
| FR-OS-07 | **alert Order Staff in real time** via polling-notification when an item becomes unavailable (out-of-stock toggle by kitchen), and let them cancel the affected items with a reason. **[DONE — out-of-stock alert via `StaffNotification` polling; `CancelOrderItem.Command` now requires a `CancellationReasonId` (validated exists + active), recorded with `CancelledByStaffId`/`CancelledAt` on every cancelled row incl. partial-cancel shadow rows (2026-07-18).]** | OS-4 |
| FR-OS-08 | let Order Staff **create a reservation from a phone call** — pick target time, view floor plan projected to that time, select one or more tables, enter name/phone/guest count/note. Booking must be >= `min_advance_minutes` ahead. | OS-5 |
| ~~FR-OS-09~~ | *(Customer Self-Order QR — **DEFERRED**. No QR self-order endpoints or Guest app in v1.)* | — |

## A.3. Cashier *(maps to CSH-1..8)*

| ID | The system shall… | Maps to |
|---|---|---|
| FR-CSH-01 | let the Cashier **open and close a cash drawer session** at a specific Counter, with opening/closing cash count by denomination (500k, 200k, 100k, 50k, 20k, 10k, 5k, 2k, 1k), and report the variance. Only 1 OPEN session per Counter. | CSH-1 |
| FR-CSH-02 | let the Cashier **review a bill** — its subtotal, VAT, service charge, discount, and total — across all active tickets in the shift. | CSH-2 |
| FR-CSH-03 | let the Cashier **record multiple payment transactions on one ticket**, mixing cash and QR. | CSH-3 |
| FR-CSH-04 | **calculate change** for cash and **track QR transaction status** (pending / success / failed), allowing pending QR to be cancelled. | CSH-3 |
| FR-CSH-05 | **block ticket closure** until the amount paid covers the ticket total. | CSH-3 |
| FR-CSH-06 | **apply discount policies** to a ticket, both automatically (auto-apply on SendOrder) and by manual cashier selection. Only one policy at a time; remove first to switch. | CSH-4 |
| FR-CSH-07 | **capture VAT invoice details** (name, tax code, address, email) stored in the `EInvoice` table, and print or reprint the receipt. E-invoice provider integration is out of scope. **[DONE — full E-Invoice pipeline implemented (2026-07-01): 8 endpoints under `Cashier/EInvoicing/` (List, GetDetail, GetPdf, GetStatus, PublishNow, UpdateBuyer, Cancel, LookupBuyerByTaxCode) + 11 handlers including MInvoice integration. FE: `EInvoiceListPage` + `EInvoiceModal` with publish/cancel/PDF. Feature-flagged OFF by default (`einvoice.enabled` config). Entity + permission + endpoints + UI all present in source.]** | CSH-5 |
| ~~FR-CSH-08~~ | *(removed — no reopen flow; post-close corrections use damaged-dish refund or open a NEW Ticket; payment records support soft-delete via Status='DELETED'.)* | — |
| FR-CSH-09 | manage the **reservation list** — seat an arriving guest by opening one ticket per selected table (`Ticket.ReservationId` references the reservation), and cancel reservations with reason. *(Shared with Order Staff.)* | CSH-7, OS-5 |
| FR-CSH-10 | **warn before seating a walk-in** on a table that has an upcoming reservation (hold window: `[target - pre_buffer, target + grace]`). Hold is non-blocking — warning only. *(Shared with Order Staff.)* | CSH-7, OS-5 |
| FR-CSH-11 | let the Cashier **take orders at the counter** using the same ordering capabilities as Order Staff (FR-OS-01..07). | CSH-8 |
| ~~FR-CSH-12~~ | *(Customer Self-Order QR generation — **DEFERRED**. No Guest QR token generation endpoints in v1.)* | — |
| FR-CSH-13 | let the Cashier **add a refund line** (damaged-dish refund) by creating a negative-quantity OrderItem referencing the original. | CSH-8 |

## A.4. Kitchen Staff *(maps to KS-1..5)*

| ID | The system shall… | Maps to |
|---|---|---|
| FR-KS-01 | display **incoming orders in real time** (via version polling) on the KDS, grouped by table and time, with each item's notes and ingredients. | KS-1 |
| FR-KS-02 | **notify Kitchen Staff** the moment a new order arrives (poll-based refresh). | KS-1 |
| FR-KS-03 | let Kitchen Staff **advance an item's cooking status** through PENDING -> PROCESSING (deducts stock via BOM) -> READY -> DONE. Supports per-component status tracking for SET_MENU items. | KS-2 |
| FR-KS-04 | let Kitchen Staff **lock an item per area** (out-of-stock toggle), which raises a `StaffNotification` polled by FOH and Cashier. | KS-3 |
| FR-KS-05 | derive **late orders** (PROCESSING where elapsed time > expected duration) and highlight them. **[DONE — implemented via a background scan rather than pure read-time derivation: `MarkLateOrderItemsJob` (Quartz, every 30s) stamps `IsLate` on PENDING kitchen-routed `OrderItem`/`OrderItemDetail` once elapsed since send exceeds the item's `PrepMinutes` (fallback `kitchen.late_threshold_minutes`, seeded 15 min); `GetKitchenOrders` surfaces `IsLate` at line and order-rollup level. Covered by `MarkLateOrderItemsTests`, `GetKitchenOrdersLateTests`.]** | KS-4 |
| FR-KS-06 | show **cancelled items clearly** and keep a completed-order history for the shift. Support **pin/unpin** orders for prioritization. | KS-5 |
| FR-KS-07 | let Kitchen Staff **process ingredient returns** (RETURN_IN stock movement) for returned items. | KS-5 |

## A.5. Manager *(maps to MGR-1..8, incl. Staff self-service)*

| ID | The system shall… | Maps to |
|---|---|---|
| ~~FR-MGR-01~~ | *(Live operational dashboard — **DEFERRED**. No dashboard endpoint or UI in v1.)* | — |
| FR-MGR-02 | provide **operational reports** — overall revenue, detailed revenue (drill-down to bills), item sales detail, revenue by category, top sellers by qty/revenue, shift report — filterable by date, area, counter. | MGR-2 |
| ~~FR-MGR-03~~ | *(AI Operations Assistant — **DEFERRED**. Domain entities exist but no API endpoints or chat UI in v1.)* | — |
| ~~FR-MGR-14~~ | *(AI proactive notifications — **DEFERRED**. No cron jobs or notification endpoints in v1.)* | — |
| FR-MGR-04 | let the Manager **export a report** to Excel or PDF with its filters preserved. | MGR-4 |
| FR-MGR-05 | manage **staff schedules** — generate weekly schedules from templates, assign shifts to staff, and publish. **[DONE — full scheduling subsystem (2026-07-13): `Schedules/` (8 endpoints: List, Get, GetMy, Generate, Publish, Scrap, EditAssignment, Duplicate), `ScheduleTemplates/` (5 endpoints: full CRUD), background jobs `AutoGenerateScheduleJob` + `AutoPublishScheduleJob` (Quartz). NextERP `WinSchedule` (3-tab: schedules/templates/swaps). Email notifications for publish/swap events. Tests: `ScheduleGeneratorTests`, `ScheduleLifecycleHandlerTests`, `ScheduleTemplateHandlerTests`.]** | MGR-5..8 |
| FR-MGR-06 | **auto-draft** a schedule using seeded rules when the Owner triggers generation. **[DONE — `GenerateSchedule` handler + `AutoGenerateScheduleJob` (Quartz cron). `ScheduleGenerator` applies draft rules from `ScheduleDraftService`. Covered by `ScheduleGeneratorTests` + `ScheduleAutomationHandlerTests`.]** | MGR-5 |
| FR-MGR-07 | let the Manager **edit and publish** a draft schedule, notifying affected staff. **[DONE — `EditAssignment` + `PublishSchedule` handlers. `SchedulePublishedEmailHandler` sends notifications. FE: WinSchedule publish button + assignment grid editing.]** | MGR-6 |
| FR-MGR-08 | let the Manager **discard a draft** schedule. **[DONE — `ScrapSchedule` handler. FE: WinSchedule scrap action.]** | MGR-7 |
| FR-MGR-09 | let staff **request shift swaps** and the Manager **approve or reject** them. **[DONE — `SwapRequests/` (7 endpoints: CRUD + Approve, Reject, Cancel, ListSwapCandidates, ListMySwapRequests), `SwapMaintenanceJob` + `ExpireSwapsOnWorkDateJob` (Quartz). Email notifications for swap lifecycle events. NextERP WinSchedule swap tab. Tests: `SwapRequestHandlerTests` (19/19), `SwapMaintenanceTests`.]** | MGR-8 |
| FR-MGR-10 | let a **manager be named as accountable** for exception operations (ticket cancel). **[DONE — implemented as an accountability record, see NFR-SEC-04. Not an authorization gate.]** | — |
| FR-MGR-11 | let staff **view their own published schedule** and **submit swap requests**. **[DONE — `GetMySchedule` handler + `ListMySwapRequests` + `ListSwapCandidates` endpoints. FE: WinSchedule "Lịch của tôi" view + swap request dialog. `GetMySchedule_ReturnsOnlyOwnPublishedAssignments` test verified.]** | MGR-8 |
| FR-MGR-12 | provide an **Ingredient Consumption report** — total quantity consumed per material item over a date range, filterable by item / category. | MGR-9 |
| FR-MGR-13 | provide a **Stock Level Alert dashboard** — current `ItemStock.current_qty` per stockable item, highlighting items at or below `low_stock_threshold` and items in negative stock. | MGR-9 |
| FR-MGR-15 | let the Manager view the **shift report** — opening/expected/actual cash, variance, and transaction summary per shift session. | MGR-2 |

## A.6. System *(automated actor — runs without a human trigger)*

| ID | The system shall… | Source |
|---|---|---|
| FR-SYS-01 | **auto-draft a schedule** when triggered by cron or manual action, applying the seeded draft rules. **[DONE — `AutoGenerateScheduleJob` (Quartz) + `GenerateSchedule` handler. `ScheduleDraftService` encapsulates draft rules.]** | — |
| FR-SYS-02 | apply **draft rules** (12 rules from `ScheduleDraftService`) during schedule generation — shift coverage, rest periods, skill matching, etc. **[DONE — rules embedded in `ScheduleDraftService`, consumed by `ScheduleGenerator`. Tested via `ScheduleGeneratorTests`.]** | — |
| FR-SYS-04 | **notify staff** when a schedule is published or a swap request changes status. **[DONE — `SchedulePublishedEmailHandler`, `SwapRequestCreatedEmailHandler`, `SwapReviewedEmailHandler`, `SwapAssignmentReassignedEmailHandler` — all SMTP-based via `SmtpEmailSender`.]** | — |
| FR-SYS-05 | **record an audit entry** for every state-changing operation — user, timestamp, action, summary. Immutable append-only log. | Cross-cutting audit |
| ~~FR-SYS-06~~ | *(Customer QR token revocation — **DEFERRED**. No customer self-order in v1.)* | — |
| ~~FR-SYS-07~~ | *(Real-time cart events — **DEFERRED**. Cart is synced via polling, not WebSocket.)* | — |

## A.7. Guest *(Customer Self-Order — Anonymous, Token-Scoped)*

> All Guest (customer self-order) features are **DEFERRED**. No Guest QR token, no guest self-order endpoints, no guest FE app in v1. Guests interact with the system through staff (Order Staff / Cashier). QR payment is generated and displayed by the Cashier for in-person scanning; there is no self-service ordering flow.

| ID | The system shall… | Status |
|---|---|---|
| ~~FR-GST-01~~ | View menu for the Area | DEFERRED |
| ~~FR-GST-02~~ | Add/edit/remove CartItem in shared draft Order | DEFERRED |
| ~~FR-GST-03~~ | Edit or remove items in shared draft Order | DEFERRED |
| ~~FR-GST-04~~ | Send draft Order to kitchen | DEFERRED |
| ~~FR-GST-05~~ | View current bill total | DEFERRED |

---

# PART B — NON-FUNCTIONAL REQUIREMENTS

> NFRs apply **system-wide**. The "Primary actors affected" column shows who experiences each one most directly.

## B.1. Performance

| ID | Requirement | Target | Primary actors affected |
|---|---|---|---|
| NFR-PERF-01 | KDS shall reflect a new order shortly after the order is sent. | < 2 seconds polling latency (poll interval 2s) | Kitchen Staff, Order Staff |
| NFR-PERF-02 | Out-of-stock and order-status alerts shall propagate in near real-time. | < 2 seconds polling latency | Order Staff, Cashier, Kitchen Staff |
| NFR-PERF-03 | Reports shall load within an acceptable time for a typical query window. | ≤ 3 seconds for 30-day range | Manager |
| NFR-PERF-04 | The floor plan shall render responsively. | ≤ 2 seconds with 100+ tables | Order Staff, Cashier |
| NFR-PERF-05 | Schedule auto-draft shall complete within an acceptable time. | ≤ 30 seconds for a 7-day schedule with 50 staff | Manager |
| NFR-PERF-06 | Cart change events shall propagate to all subscribed clients via **polling-based version sync** (not WebSocket). FE polls lightweight `DomainVersion` per scope; full payload fetched only when version changes. | < 2 seconds polling latency | Guest, Order Staff, Cashier |

## B.2. Security

| ID | Requirement | Primary actors affected |
|---|---|---|
| NFR-SEC-01 | The system shall enforce **role-based access control** — every UI action is gated by an explicit permission. Two pipelines: page access (module-level) + action permission (button-level). | All |
| NFR-SEC-02 | The system shall support **JWT token-based authentication** with BCrypt password hashing. Counter/kitchen-station context is selected post-login. | All operational users |
| NFR-SEC-03 | The system shall support **password reset and account lock/unlock**. | Owner |
| ~~NFR-SEC-06~~ | *(Customer QR token — **DEFERRED**.)* | — |
| NFR-SEC-04 | Sensitive operations (cancel a whole ticket, payment soft-delete, discount override) shall **record which manager is accountable**. **[DONE — scope corrected 2026-07-28. The product intent is an accountability record, NOT elevated-privilege re-authentication: the actor picks a manager from `GET /api/lookups/managers` (active, unlocked Owner/Manager) and the id is stored on `Ticket.ManagerStaffId` plus the AuditLog summary. Re-auth was never a requirement; the earlier FE username+password prompt was removed because it minted a real 12-hour manager JWT into the cashier's browser. Consequence accepted: the recorded name is *declared*, not *proven* — adequate for a single trusted-staff restaurant.]** | Cashier, Manager |
| NFR-SEC-05 | All client-server communication shall be transmitted over **HTTPS**. **[DONE — HTTPS is enforced at the Cloudflare Workers edge (FE deployed via Cloudflare; API behind reverse proxy). Application-side `UseHttpsRedirection()` is intentionally absent because TLS terminates at the edge — adding it would cause redirect loops behind the proxy.]** | All |

## B.3. Auditability

| ID | Requirement | Primary actors affected |
|---|---|---|
| NFR-AUD-01 | The system shall **log every state-changing operation** with user, timestamp, action, and summary in the append-only `AuditLog` table. | All |
| NFR-AUD-02 | Audit logs shall be **viewable in-context** on the relevant entity screen via `GET /api/cashier/tickets/{id}/audit`. | Manager, Owner |
| NFR-AUD-03 | Master-data deletions shall be **soft-deletes** (`IsActive = false`) that preserve historical references. | Owner |

## B.4. Reliability & Data Integrity

| ID | Requirement | Primary actors affected |
|---|---|---|
| NFR-REL-01 | Monetary calculations (bill total, VAT, service charge, discount) shall be **correct on all defined test scenarios**. | Cashier, Manager |
| NFR-REL-02 | The system shall remain **consistent under concurrent multi-staff operation** using table-operation locks (60s TTL, pessimistic) and optimistic concurrency (`Version` int + `IsConcurrencyToken`). | All operational users |
| NFR-REL-03 | Transactions shall be **atomic** — every `IBaseCommand` is auto-wrapped in a DB transaction via MediatR pipeline. | All |

## B.5. Usability

| ID | Requirement | Primary actors affected |
|---|---|---|
| NFR-USE-01 | The UI shall be **Vietnamese-localized** (language, currency, date format). | All |
| NFR-USE-02 | Operational screens (POS, KDS, Cashier) shall be usable by **low-tech staff with minimal training**. | Order Staff, Cashier, Kitchen Staff |
| NFR-USE-03 | *(AI Analytics — **DEFERRED**.)* | — |

## B.6. Compliance

| ID | Requirement | Primary actors affected |
|---|---|---|
| NFR-CMP-01 | The system shall capture **VAT invoice data in the Vietnamese format** (hoa don do) — stored in the `EInvoice` table. Provider integration is out of scope. | Cashier |
| NFR-CMP-02 | Staff scheduling shall respect **labor-law caps** on maximum consecutive hours and rest periods. **[DONE — caps enforced via `ScheduleDraftService` draft rules during auto-generation. Manual edits are unrestricted (manager override).]** | Manager |

## B.7. Scalability

| ID | Requirement | Target | Primary actors affected |
|---|---|---|---|
| NFR-SCL-01 | The system shall support a **single mid-sized restaurant's load**. **[NOTE — no distributed cache, message queue, or clustering in v2. In-memory Quartz job store. Acknowledged as technical debt.]** | ~50 staff accounts, ~100 tables, ~1000 bills/day | All |
| NFR-SCL-02 | The data model shall accommodate **growth in menu, staff, and historical data** without redesign. **[NOTE — entity design supports growth, but no explicit scalability mechanisms (distributed cache, message queue) are implemented in v2. Acknowledged as technical debt.]** | — | Owner, Manager |

## B.8. AI Quality *(Specific to the differentiator)*

| ID | Requirement | Status |
|---|---|---|
| ~~NFR-AI-01~~ | AI Operations Assistant answer quality | DEFERRED |
| ~~NFR-AI-02~~ | AI shall never invent numbers | DEFERRED |
| ~~NFR-AI-03~~ | AI shall be tool-bound | DEFERRED |
| ~~NFR-AI-04~~ | AI end-to-end latency | DEFERRED |
| ~~NFR-AI-05~~ | LLM API spend budget | DEFERRED |

## B.9. Integration

| ID | Requirement | Primary actors affected |
|---|---|---|
| NFR-INT-01 | The system shall integrate with **SePay** (QR payment gateway) via webhook callback for QR payment processing. | Cashier |
| ~~NFR-INT-02~~ | *(LLM/AI service integration — **DEFERRED**.)* | — |
| ~~NFR-INT-04~~ | *(Vector database (pgvector) — **DEFERRED**. Domain entities exist but no RAG cron or indexing implementation.)* | — |
| NFR-INT-03 | RPOM is **web-based** and requires a stable internet connection. Printer communication uses TCP/IP (ESC/POS) from server to local network printers. | All |

---

# PART C — Summary counts

| Category | Count |
|---|---|
| FR — Owner | 17 |
| FR — Order Staff | 8 |
| FR — Cashier | 11 |
| FR — Kitchen Staff | 7 |
| FR — Manager (+ Staff self-service) | 12 |
| FR — System (automated) | 4 |
| FR — Guest (Customer Self-Order) | *(all DEFERRED)* |
| **Total Functional Requirements** | **56 active FRs** (+ ~19 FRs marked DEFERRED/REMOVED) |
| NFR — Performance | 6 |
| NFR — Security | 5 |
| NFR — Auditability | 3 |
| NFR — Reliability | 3 |
| NFR — Usability | 2 |
| NFR — Compliance | 2 |
| NFR — Scalability | 2 |
| NFR — AI Quality | *(all DEFERRED)* |
| NFR — Integration | 2 |
| **Total Non-Functional Requirements** | **24 active NFRs** (+ ~5 NFRs marked DEFERRED/REMOVED) |

---

## Traceability

```
Major Feature (Report 1 §6.1)  →  Functional Requirement (this doc Part A)  →  Use Case / Handler
                                    Non-Functional Requirement (this doc Part B)  →  test scenarios
```

Each FR cites the Major Feature code it derives from. Each NFR cites the affected actors. Detailed workflows for each FR live in the KF1/KF2/KF3 use-case documents. The source-of-truth for feature existence is the handler code in `Rpom.Application/` and endpoints in `Rpom.Api/Endpoints/`.
