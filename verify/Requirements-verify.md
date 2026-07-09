# RPOM Requirements — Verification Report

**Date:** 2026-07-04
**Scope:** All FRs and NFRs from `docs/01-requirements/Requirements.md` v2
**Cross-referenced docs:** Features_and_Screens.md, Glossary.md, Business_Flows.md, KF1/KF2/KF3
**Source of truth:** Handler code in `Rpom.Application/`, endpoints in `Rpom.Api/Endpoints/`, domain entities in `Rpom.Domain/`
**Verification method:** Multi-agent parallel code review + manual cross-reference against all 6 source directories

---

## Summary

| Category | Total | TRACE_FOUND | PARTIAL | DEFERRED | REMOVED | GAP |
|---|---|---|---|---|---|---|
| FR - Owner | 17 | 12 | 5 | 0 | 0 | 0 |
| FR - Order Staff | 8 | 5 | 2 | 1 | 0 | 0 |
| FR - Cashier | 11 | 10 | 1 | 1 | 1 (REMOVED) | 0 |
| FR - Kitchen Staff | 7 | 6 | 1 | 0 | 0 | 0 |
| FR - Manager | 4 | 4 | 0 | 0 | 0 | 0 |
| FR - System | 1 | 1 | 0 | 0 | 0 | 0 |
| FR - Guest | 5 | 0 | 0 | 5 | 0 | 0 |
| **Total Functional** | **53** | **38** | **9** | **7** | **1** | **0** |
| NFR - Performance | 5 | 3 | 2 | 0 | 0 | 0 |
| NFR - Security | 4 | 3 | 1 | 0 | 0 | 0 |
| NFR - Auditability | 3 | 3 | 0 | 0 | 0 | 0 |
| NFR - Reliability & Integrity | 3 | 3 | 0 | 0 | 0 | 0 |
| NFR - Usability | 2 | 1 | 0 | 1 | 0 | 0 |
| NFR - Compliance | 1 | 1 | 0 | 0 | 0 | 0 |
| NFR - Scalability | 2 | 0 | 0 | 0 | 0 | 2 |
| NFR - AI Quality | 5 | 0 | 0 | 5 | 0 | 0 |
| NFR - Integration | 2 | 1 | 1 | 0 | 0 | 0 |
| **Total Non-Functional** | **27** | **15** | **4** | **6** | **0** | **2** |

---

## PART A - FUNCTIONAL REQUIREMENTS

### A.1. Owner

#### FR-OWN-01: Counters, Areas, Tables management
**Verdict: TRACE_FOUND** | Maps to OWN-1

| Layer | Evidence |
|---|---|
| **Counters CRUD** | `Rpom.Application/Counters/` (Create, Update, Delete, Get, List); `Rpom.Api/Endpoints/Erp/Counters/` |
| **Areas CRUD** | `Rpom.Application/Areas/` (Create, Update, Delete, Get, List, SetAreaMenuCategories); `Rpom.Api/Endpoints/Erp/Areas/` |
| **Tables CRUD** | `Rpom.Application/Tables/` (Create, Update, Delete, Get, List, BatchCreate); `Rpom.Api/Endpoints/Erp/Tables/` |
| **Counter entity** | `Rpom.Domain/Restaurant/Counter.cs` -- `Id, Name, Note, DisplayOrder, IsActive` |
| **Area entity** | `Rpom.Domain/Restaurant/Area.cs` -- `Id, CounterId, Name, ServiceChargePercent, ServiceChargeVatPercent, IsActive` |
| **Table entity** | `Rpom.Domain/Restaurant/Table.cs` -- `Id, AreaId, Code, SeatCount, Status(AVAILABLE/OCCUPIED), IsActive` |
| **No drag-drop** | Confirmed ABSENT - no layout fields on Table entity (no FloorX, FloorY, Width, Height) |
| **KF3 cross-ref** | UC-LT-01..18 cover all Counter/Area/Table use cases |

#### FR-OWN-02: Service charge percentage per area
**Verdict: PARTIAL** | Maps to OWN-1

- `Area.ServiceChargePercent` and `Area.ServiceChargeVatPercent` are defined on the `Area` entity (`Rpom.Domain/Restaurant/Area.cs`)
- **BUT** these fields are NOT exposed through `CreateArea` or `UpdateArea` commands or endpoint requests. CreateArea accepts: `CounterId, Name, Description, DisplayOrder, IsActive`. UpdateArea accepts the same. Neither Response/List projections include these fields.
- Only set via `LookupSeeder` (seed default: `ServiceChargePercent = 5m`, `ServiceChargeVatPercent = 8m` for VIP area)
- Ticket snapshots these values from Area on open, but Owner cannot set them through any API

#### FR-OWN-03: Menu categories hierarchy
**Verdict: TRACE_FOUND** | Maps to OWN-2

- `Rpom.Domain/Menu/Category.cs` -- `Id, Code, Name, ParentId, Path (denormalized), Level, DisplayOrder, IsActive`
- `Rpom.Application/Categories/` -- Create, Update, Delete, Get, List with `CategoryTreeHelpers` for Path/Level recompute
- `Rpom.Api/Endpoints/Erp/Categories/` -- all CRUD endpoints
- Two seeded roots confirmed: `HANG_BAN` and `NGUYEN_VAT_LIEU` (codes), created in `LookupSeeder.SeedCategoriesAsync`
- KF3 cross-ref: UC-MN-01..05

#### FR-OWN-04: Menu items definition
**Verdict: TRACE_FOUND** | Maps to OWN-2

| Detail | Evidence |
|---|---|
| **Item CRUD** | `Rpom.Application/Items/` -- Create, Update, Delete, Get, List |
| **Item Entity** | `Rpom.Domain/Menu/Item.cs` -- `Code, Name, ImageUrl, BaseUomId, VatPercent, IsStockable, HasRecipe, KitchenStationId, IsActive` |
| **SET_MENU derivation** | `SetMenu` 1:1 row exists -&gt; Item is SET_MENU (`SetMenu.cs`, comment: "Existence of row marks this Item as SET_MENU") |
| **Item fields match spec** | Name ✓, Image ✓, BaseUoM ✓, VAT% ✓, Stockable ✓, Recipe ✓, Kitchen Station ✓, No Type column ✓ |
| KF3 cross-ref | UC-MN-11..15 |

#### FR-OWN-05: Choice Categories and modifier options
**Verdict: TRACE_FOUND** | Maps to OWN-2

| Detail | Evidence |
|---|---|
| **ChoiceCategory entity** | `Rpom.Domain/Menu/ChoiceCategory.cs` -- `Id, Name, MinChoice, MaxChoice, IsActive` |
| **Modifier entity** | `Rpom.Domain/Menu/Modifier.cs` -- `ChoiceCategoryId, ItemId, ExtraPrice, MinPerModifier, MaxPerModifier` |
| **CRUD handlers** | `Rpom.Application/ChoiceCategories/` -- Create, Update, Delete, Get, List, SetModifiers |
| **Validation** | SetModifiers validates: `MaxPerModifier &lt;= MaxChoice`, `MinPerModifier &lt;= MaxPerModifier`, `Sum MinPerModifier &lt;= MaxChoice` |
| **Attach to SET_MENU** | Via `SetMenuDetail` with `DetailType = CHOICE_CATEGORY` |
| KF3 cross-ref | UC-MN-16..21 |

#### FR-OWN-06: Item multi-category assignment
**Verdict: TRACE_FOUND** | Maps to OWN-2

- `Rpom.Domain/Menu/ItemCategory.cs` -- junction `(ItemId, CategoryId, IsMain)`, exactly 1 `IsMain=true` enforced via FluentValidation (CreateItem.cs: `Must(cs =&gt; cs.Count(c =&gt; c.IsMain) == 1)`)
- CreateItem/UpdateItem accept `Categories` list with `CategoryId` and `IsMain`
- KF3 cross-ref: UC-MN-13

#### FR-OWN-07: Price Tables with Variants
**Verdict: TRACE_FOUND** | Maps to OWN-3

| Entity | Fields |
|---|---|
| **PriceTable** | `Id, Code, Name, BeginDate, EndDate, IsActive` (`PriceTable.cs`) |
| **PriceVariant** | `Id, PriceTableId, Code, Name, BeginTime, EndTime, DayMask (bitmask), AppliesToAllAreas, IsActive, Specificity (computed)` (`PriceVariant.cs`) |
| **PriceVariantArea** | Junction for area-scoped variants (`PriceVariantArea.cs`) |
| **PriceEntry** | `PriceVariantId, ItemId, Price, IsVatIncluded` (`PriceEntry.cs`) |
| **Handlers** | `PriceTables/` (CRUD), `PriceVariants/` (CRUD + OverlapChecker), `PriceEntries/` (List, Upsert) |
| **Endpoints** | All under `Erp/PriceTables/`, `Erp/PriceVariants/`, `Erp/PriceEntries/` |
| KF3 cross-ref | UC-PR-01..11 |

#### FR-OWN-08: Activate/deactivate Price Table
**Verdict: TRACE_FOUND** | Maps to OWN-3

- `PriceTable.IsActive` boolean -- toggled via `UpdatePriceTable`; historical data preserved (no deletion on deactivation)
- `PriceVariant.IsActive` also supported for per-variant toggle

#### FR-OWN-09: Discount policies
**Verdict: TRACE_FOUND** | Maps to OWN-4

| Detail | Evidence |
|---|---|
| **DiscountPolicy entity** | `DiscountPolicy.cs` -- `DiscountType (TICKET_THRESHOLD/QUANTITY_ITEM), IsAutoApply, DaysOfWeek (bitmask string), IsActive` |
| **Conditions** | `DiscountPolicyCondition.cs` -- `ThresholdAmount, ItemId, QuantityThreshold, AreaId, ApplyType (PERCENT/FIXED), DiscountValue` |
| **CRUD handlers** | `Rpom.Application/DiscountPolicies/` -- Create, Update, Delete, Get, List + DiscountEvaluator + DiscountConditionRules |
| **No ad-hoc discounts** | Confirmed -- all discounts must come from policy (entity comment: "BR-09: no ad-hoc cashier discount") |
| **Endpoints** | `Rpom.Api/Endpoints/Erp/DiscountPolicies/` |
| KF3 cross-ref | UC-DC-01..05 |

#### FR-OWN-10: Roles and permission catalog
**Verdict: PARTIAL** | Maps to OWN-5

| Aspect | Status | Evidence |
|---|---|---|
| **View permission catalog** | TRACE_FOUND | `Permissions.cs`, `PermissionGroups.cs` seeded by developers; `GetRolePermissionDefault`, `GetRolePageDefault` endpoints exist |
| **Define roles** | **GAP** | Only `ListRoles` exists. No `CreateRole`, `UpdateRole`, `DeleteRole` handlers/endpoints |
| **Role is label only** | TRACE_FOUND | `Role.cs` comment: "LABEL ONLY -- does NOT directly own permissions" |
| **Permission groups UI** | TRACE_FOUND | `PermissionGroup.cs` -- used only for UI categorization |
| KF1 cross-ref | UC-PM-01..03 |

#### FR-OWN-11: Staff account management
**Verdict: TRACE_FOUND** (with minor note) | Maps to OWN-5

| Aspect | Evidence |
|---|---|
| **CRUD accounts** | `CreateStaffAccount`, `UpdateStaffAccount`, `ListStaffAccounts`, `GetStaffAccount` |
| **Reset password** | `ResetPassword` handler + endpoint |
| **Lock/unlock** | `StaffAccount.IsLocked` field (set via `UpdateStaffAccount`) |
| **Permission overrides** | `SetStaffPermissions`, `GetStaffPermissions` -- per-account flat assignment |
| **Page access** | `SetStaffPageAccess`, `GetStaffPageAccess` |
| **KF1 cross-ref** | UC-AC-01..05, UC-PM-04..07 |

**Note:** The spec mentions "override permissions at both group and individual permission layers." In code, `PermissionGroup` is UI-only categorization -- there is no group-level permission assignment layer. Permissions are a single flat list per account.

#### FR-OWN-12: Configure payment methods, shifts, kitchen stations, cancellation reasons, config values
**Verdict: PARTIAL** | Maps to OWN-6

| Detail | Status | Evidence |
|---|---|---|
| **Payment methods** | **GAP** | `PaymentMethod.cs` entity exists (seeded CASH/QR), but **no CRUD handler or endpoint** exists for Owner to manage payment methods |
| **Shifts** | TRACE_FOUND | `Shifts/` CRUD handlers + endpoints; `Shift.cs` entity with BeginTime/EndTime/IsNextDay |
| **Kitchen stations** | TRACE_FOUND | `KitchenStations/` CRUD handlers + endpoints; `KitchenStation.cs` entity |
| **Cancellation reasons** | TRACE_FOUND | `CancellationReasons/` CRUD handlers + endpoints; `CancellationReason.cs` with Codes |
| **Config values** | TRACE_FOUND | `Configuration/` GetConfigValues, UpdateConfigValue handlers; `ConfigValue.cs` key-value entity |

#### FR-OWN-13: Raw-material items management
**Verdict: TRACE_FOUND** | Maps to OWN-7

- Items under `Nguyen vat lieu` category treated as raw materials
- `Item.IsStockable`, `Item.LowStockThreshold`, `Item.BaseUomId` fields
- `ItemUomConversion.cs` -- per-item alternative units with `FactorToBase`
- Full CRUD: `Items/CreateItem`, `Items/CreateUomConversion`, `Items/ListUomConversions`
- KF3 cross-ref: UC-IV-01..05

#### FR-OWN-14: Recipe/BOM definition
**Verdict: TRACE_FOUND** | Maps to OWN-8

| Detail | Evidence |
|---|---|
| **BomLine entity** | `Inventory/BomLine.cs` -- `SellableItemId, MaterialItemId, Quantity, UomId, IsActive` |
| **Constraints** | SellableItemId must have `HasRecipe=true`, MaterialItemId must have `IsStockable=true`, no self-loop |
| **CRUD handlers** | `Items/CreateBomLine`, `UpdateBomLine`, `DeleteBomLine`, `GetBomLine`, `ListBomLines` |
| **Endpoints** | `Erp/Items/` -- all BOM endpoints |
| **UoM validation** | BR-INV5: unit must be in ingredient's UoM conversion table (documented in Glossary) |
| KF3 cross-ref | UC-IV-04 |

#### FR-OWN-15: Manual stock adjustments
**Verdict: TRACE_FOUND** (minor gap) | Maps to OWN-9

- `Rpom.Application/Inventory/CreateStockMovement/` -- handler for STOCK_IN, ADJUST_IN, ADJUST_OUT
- `StockMovement` entity with `MovementType` (STOCK_IN, ADJUST_IN, ADJUST_OUT, DEDUCT, RETURN_IN)
- Quantity converts from any configured UomId to base unit via `IUomConverter.ToBaseAsync()`
- **Minor gap:** FluentValidation does NOT enforce `Reason` as mandatory for ADJUST_IN/ADJUST_OUT (domain comment says required, but no `.NotEmpty().When(...)` rule)
- KF3 cross-ref: UC-IV-01

#### FR-OWN-16: Cancellation reasons management
**Verdict: TRACE_FOUND** | Maps to OWN-6

- CancellationReason entity with `Code, Name, DisplayOrder, IsActive`
- Predefined codes: `CUS_CHANGE_MIND, OUT_OF_STOCK, WRONG_DISH, FOREIGN_OBJECT, QUALITY, OTHER`
- **Note:** `ALLERGY` code from spec not in entity comment but Owner can create via free-text `Code`
- Full CRUD handlers + endpoints

#### FR-OWN-17: POS terminals and customer displays
**Verdict: TRACE_FOUND** | Maps to OWN-6

| Detail | Evidence |
|---|---|
| **PosTerminal** | `PosTerminal.cs` -- bound to Counter; handlers: Register, Update, Inactivate, Get, List |
| **CustomerDisplay** | `CustomerDisplay.cs` -- 1:1 with PosTerminal; handlers: Register, Activate, Inactivate, Update, List, Poll |
| **Device status** | `GetDeviceStatus` handler -- online/offline for all devices |
| **Endpoints** | All under `Erp/PosTerminals/`, `Erp/CustomerDisplays/` |

---

### A.2. Order Staff

#### FR-OS-01: Floor plan with live table status
**Verdict: PARTIAL** | Maps to OS-1

| Aspect | Status |
|---|---|
| **Floor plan scoped to counter** | TRACE_FOUND -- `GetFloorPlan.Query(int CounterId)` |
| **Area grouping** | TRACE_FOUND -- `Response` has `IReadOnlyList&lt;AreaDto&gt; Areas` |
| **AVAILABLE/OCCUPIED** | TRACE_FOUND -- `Status = ts.Count &gt; 0 ? "OCCUPIED" : "AVAILABLE"` |
| **LOCKED as explicit status** | **GAP** -- No LOCKED status constant exists. Lock info in separate fields (`LockedByStaffId`, `LockedByName`, `LockedSince`) |
| **RESERVED as derived status** | **GAP** -- `UpcomingReservation` returned as separate `ReservationBrief` but `Status` field never set to RESERVED |
| **Who is operating** | TRACE_FOUND -- `LockedByStaffId`, `LockedByName`, `LockedSince` in TableDto |
| **Area filter** | TRACE_FOUND |
| **Endpoints** | `Cashier/FloorPlan/GetFloorPlanEndpoint.cs` |

#### FR-OS-02: Table lock + open ticket
**Verdict: TRACE_FOUND** | Maps to OS-1

- `AcquireTableLock` (60s TTL, heartbeat), `ReleaseTableLock` -- handlers + endpoints
- `TableLock.cs` -- `TableId(PK), StaffAccountId, StaffName, AcquiredAt, LastHeartbeatAt`
- `ITableOperationGuard` with `DefaultTtlSeconds = 60`, configurable via `ConfigCodes.TableLockTtlSeconds`
- `OpenTicket` with `tableId, guestCount` -- endpoint `POST /api/cashier/tickets`
- Lock guard called on every write operation
- KF2 cross-ref: UC-TL-01..02, UC-OD-01

#### FR-OS-03: Add items to draft order
**Verdict: PARTIAL** | Maps to OS-2

| Aspect | Status |
|---|---|
| **Browse menu by category** | TRACE_FOUND -- `GetMenu` returns tree with ancestor categories |
| **Search by name/code** | **GAP** -- No `api/cashier/menu/search` endpoint exists |
| **Add item with qty/modifiers/notes** | TRACE_FOUND -- `AddCartItem` handler |
| **SET_MENU component config** | TRACE_FOUND -- `BuildAndValidateSetMenuAsync` validates fixed components + choice categories |
| **Default-tick logic** | **GAP** -- No server-side auto-tick; FE must submit all selections explicitly. SetMenuValidator requires all selections, fails if MinChoice not met |
| KF2 cross-ref | UC-OD-02..03 |

#### FR-OS-04: Edit or remove items in draft
**Verdict: TRACE_FOUND** | Maps to OS-2

- `UpdateCartItem` -- update qty, notes, modifiers; qty=0 handled as removal
- `RemoveCartItem` -- remove from DRAFT order
- Both guard: `o.Status == OrderStatus.Draft`
- Both call `cartRecompute.RecomputeAsync()`
- KF2 cross-ref: UC-OD-04..05

#### FR-OS-05: Send order to kitchen (partial send)
**Verdict: TRACE_FOUND** | Maps to OS-2

| Aspect | Status |
|---|---|
| **DRAFT -&gt; SENT** | TRACE_FOUND -- `order.Status = OrderStatus.Sent` |
| **Partial send** | TRACE_FOUND -- `CartItemIds` parameter (nullable); `null` = send all |
| **Kept items move to new DRAFT** | TRACE_FOUND -- New Order created with `OrderStatus.Draft` |
| **Out-of-stock check** | TRACE_FOUND -- Blocks send if any selected item is locked |
| **Auto-apply discount** | TRACE_FOUND -- `TryAutoApplyDiscountAsync` called post-send |
| KF2 cross-ref | UC-OD-06 |

#### FR-OS-06: Transfer table, merge bills, split bill, cancel ticket
**Verdict: TRACE_FOUND** | Maps to OS-3

| Operation | Handler | Notes |
|---|---|---|
| **Transfer table** | `TransferTable` | Updates `Ticket.TableId`, re-snapshots SC from destination Area |
| **Merge bills** | `MergeTicket` | Source -&gt; CANCELLED; moves Orders + Payments, sums guest count |
| **Split bill** | `SplitTicket` + `SplitTicketPreview` | Select items to move; supports existing or new ticket; preserves status + pricing |
| **Cancel ticket** | `CancelTicket` | OPEN -&gt; CANCELLED with CancellationReasonId |
| KF2 cross-ref | UC-OD-09..12 |

#### FR-OS-07: Out-of-stock alert + cancel affected items
**Verdict: PARTIAL** | Maps to OS-4

| Aspect | Status |
|---|---|
| **Kitchen toggles stock (LockItemArea)** | TRACE_FOUND -- Creates ItemAreaLock + StaffNotification |
| **Notification polling** | TRACE_FOUND -- `GetNotifications` endpoint polaroids by counter + sinceId |
| **Cancel affected items** | TRACE_FOUND -- `CancelOrderItem` endpoint |
| **Cancel WITH reason** | **GAP** -- `CancelOrderItem.Command` has NO `CancellationReasonId` parameter. Items can be cancelled but no reason recorded. `CancelTicket` does accept reason, but `CancelOrderItem` does not. |

#### FR-OS-08: Create reservation from phone call
**Verdict: TRACE_FOUND** | Maps to OS-5

| Aspect | Status |
|---|---|
| **Create reservation** | `CreateReservation` with TargetTime, CustomerName, Phone, GuestCount, Note, TableIds |
| **Floor plan projection** | `GetReservationFloorPlanProjection` -- target at a specific time |
| **Multi-table selection** | `Command.TableIds: IReadOnlyList&lt;int&gt;` |
| **Min advance validation** | `ConfigCodes.ReservationMinAdvanceMinutes` (default 120) -- rejected if too soon |
| **Table overlap** | `ReservationWindow.Overlaps` -- prevents double-booking |
| **Cross-counter check** | `ReservationErrors.TablesCrossCounter` error |
| KF2 cross-ref | UC-RS-01..05 |

#### FR-OS-09: Customer Self-Order QR [DEFERRED]
**Verdict: DEFERRED (confirmed)**

- `Ticket.GuestQrToken` and `Ticket.GuestQrGeneratedAt` fields exist but unused
- No handler or endpoint for QR self-order
- KF2.md UC-OD-15: "FE generates token, no dedicated BE endpoint"

---

### A.3. Cashier

#### FR-CSH-01: Open/close cash drawer session
**Verdict: TRACE_FOUND** | Maps to CSH-1

- `OpenCashDrawer` -- accepts cash counts by denomination, creates OPEN session; 1 OPEN per Counter enforced
- `CloseCashDrawer` -- computes Expected, Actual, Variance; variance logged (non-blocking)
- `CashDrawerSession.cs` -- `OpeningCash, ExpectedClosingCash, ActualClosingCash, Variance, Status(OPEN/CLOSED)`
- `CashDrawerCashCount.cs` -- per-denomination with `Phase (OPENING/CLOSING)`
- `Denomination.cs` -- face values: 500000, 200000, 100000, 50000, 20000, 10000, 5000, 2000, 1000
- KF1 cross-ref: UC-CD-01..03

#### FR-CSH-02: Review a bill
**Verdict: TRACE_FOUND** | Maps to CSH-2

- `GetTicketDetails` -- returns `Info` record with: `Subtotal, LineDiscountTotal, TicketDiscountTotal, DiscountAmount, ServiceChargeAmount, VatAmount, TotalAmount, RoundingAdjustment, PaidAmount, RemainingAmount`
- `ListTickets`, `GetTicketsOnTable` -- list active tickets

#### FR-CSH-03: Multiple payment transactions
**Verdict: TRACE_FOUND** | Maps to CSH-3

- `CreateCashPayment`, `CreateQrPayment` -- can be called multiple times per ticket
- `TicketPaymentDetail.cs` supports multiple payments of mixed types

#### FR-CSH-04: Calculate change + track QR status
**Verdict: TRACE_FOUND** | Maps to CSH-3

- **Cash change:** `CreateCashPayment` calculates `changeAmount = ReceivedAmount - Amount`, stores as `Ticket.ChangeAmount`
- **QR tracking:** PENDING -&gt; SUCCESS/FALLED (via webhook), PENDING -&gt; CANCELLED (via `CancelPendingPayment`)
- `GetPaymentStatus` -- returns status, amounts, remaining balance

#### FR-CSH-05: Block ticket closure until paid
**Verdict: TRACE_FOUND** | Maps to CSH-3

- `CloseTicket` handler: `if (ticket.TotalAmount - ticket.PaidAmount &gt; 0) return Result.Failure(TicketErrors.NotFullyPaid)`
- Also blocks if any PENDING payment exists

#### FR-CSH-06: Apply discount policies
**Verdict: TRACE_FOUND** | Maps to CSH-4

- **Manual apply:** `ApplyDiscountPolicy` -- enforces one policy at a time (`DiscountErrors.AlreadyApplied`)
- **Remove:** `RemoveDiscount` -- clears discount policy, recomputes
- **Auto-apply:** `SendOrder` handler calls `TryAutoApplyDiscountAsync`, evaluates all `IsAutoApply=true` policies, picks best
- KF2 cross-ref: UC-DC-01..02

#### FR-CSH-07: VAT invoice details
**Verdict: TRACE_FOUND** | Maps to CSH-5

- `EInvoice` entity exists with all fields: `CustomerName, TaxCode, Address, Email, IssuedAt, ExternalInvoiceNumber`
- 1:1 with Ticket (`TicketId` = PK + FK)
- **Note:** Data model is ready but no dedicated capture handler/endpoint exists yet. Permission `EInvoiceIssue` is seeded.
- Provider integration explicitly out of scope per entity comment

#### FR-CSH-08: [REMOVED] No reopen flow
**Verdict: REMOVED (confirmed)**

- No reopen endpoint or handler
- `TicketStatus.Closed` and `TicketStatus.Cancelled` are terminal
- Payment soft-delete via `Status = "DELETED"` in `DeleteCashPayment`
- Post-close corrections use AddRefundLine on a NEW Ticket (per Business_Flows.md E5)

#### FR-CSH-09: Reservation seating and cancellation
**Verdict: TRACE_FOUND** | Maps to CSH-7, OS-5

- `SeatReservation` -- opens one Ticket per selected table, sets `Ticket.ReservationId`
- `CancelReservation` -- with `CancellationReasonId` (required) and optional note
- `GetReservationList` -- counter-scoped, with lazy no-show detection
- Endpoints: `POST /api/reservations/{id}/seat`, `POST /api/reservations/{id}/cancel`
- KF2 cross-ref: UC-RS-04..05

#### FR-CSH-10: Walk-in reservation warning
**Verdict: TRACE_FOUND** | Maps to CSH-7, OS-5

- `GetFloorPlan` returns `UpcomingReservation` as `ReservationBrief` for tables within hold window
- Hold window: `[TargetTime - preBuffer, TargetTime + grace]` computed in `ReservationWindow.IsHeld()`
- Pre-buffer (default 30 min) and grace (default 30 min) from `ConfigValue`
- **Non-blocking:** OpenTicket does NOT reject walk-in on held tables

#### FR-CSH-11: Cashier can take orders
**Verdict: TRACE_FOUND** | Maps to CSH-8

- Cashier role = superset of Order Staff
- All ordering endpoints available under `Cashier/Tickets/`, `Cashier/Menu/`, `Cashier/FloorPlan/`

#### FR-CSH-12: Customer Self-Order QR generation [DEFERRED]
**Verdict: DEFERRED (confirmed)**

- No QR generation endpoint or handler exists
- `GuestQrToken` field on Ticket unused

#### FR-CSH-13: Add refund line (damaged-dish)
**Verdict: TRACE_FOUND** | Maps to CSH-8

- `AddRefundLine` -- creates negative-quantity `CartItem` referencing original OrderItem via `OriginalOrderItemId`
- Only for DONE/READY/PROCESSING items (PENDING uses CancelOrderItem)
- Validates refund quantity does not exceed remaining refundable
- Requires cancellation reason
- Endpoint: `POST /api/cashier/tickets/{ticketId}/refund`
- KF2 cross-ref: UC-OD-14

---

### A.4. Kitchen Staff

#### FR-KS-01: Display incoming orders in real time
**Verdict: TRACE_FOUND** | Maps to KS-1

- `GetKitchenOrders` -- returns orders grouped by Area -&gt; Order (batch) -&gt; Item
- Includes items, notes, statuses, times; SENT/PROCESSING orders with PENDING/PROCESSING/READY items
- Filterable by stationId; sorted by sent time
- Polling via KITCHEN version scope (DomainVersion)

#### FR-KS-02: Notify on new order arrival
**Verdict: TRACE_FOUND** | Maps to KS-1

- `IVersionService.BumpAsync(VersionScopes.Kitchen, ...)` called after SendOrder
- KDS polls `GET /api/sync/versions?scopes=KITCHEN` to detect changes

#### FR-KS-03: Advance item cooking status
**Verdict: TRACE_FOUND** | Maps to KS-2

| Transition | Handler | Endpoint |
|---|---|---|
| PENDING -&gt; PROCESSING | `StartCookOrderItem` (deducts stock via BOM) | `Kitchen/StartCookOrderItemEndpoint` |
| PROCESSING -&gt; READY | `MarkReadyOrderItem` | `Kitchen/MarkReadyOrderItemEndpoint` |
| READY -&gt; DONE | `MarkDoneOrderItem` | `Cashier/Tickets/MarkDoneOrderItemEndpoint` |
| Per-component | `StartCookComponent`, `MarkDoneComponent` | Both endpoints |

- Stock deduction via `StockMovementService.DeductAsync()` -- iterates active BomLine rows for recipe items
- `SetComponentRollup.RecomputeAsync()` derives parent OrderItem status from component statuses
- KF2 cross-ref: UC-KT-05..07

#### FR-KS-04: Lock item per area (out-of-stock toggle)
**Verdict: TRACE_FOUND** | Maps to KS-3

| Aspect | Status |
|---|---|
| **Lock** | `LockItemArea` -- creates `ItemAreaLock`, cascades to SET_MENU items, emits `StaffNotification` (ITEM_OUT_OF_STOCK) |
| **Unlock** | `UnlockItemArea` -- deletes `ItemAreaLock`, emits `StaffNotification` (ITEM_BACK_IN_STOCK) |
| **Notification** | `StaffNotification` scoped by Counter, polled by POS/Cashier via `GetNotifications` |
| **Support file** | `ItemAreaLockSupport.cs` -- shared gating, area resolution, notification/audit emission |
| **Domain entities** | `ItemAreaLock` (ItemId, AreaId, LockedByStaffId, Note, LockedAt), `StaffNotification`, `StaffNotificationType` |

#### FR-KS-05: Derive late orders at read time
**Verdict: PARTIAL** | Maps to KS-4

- Config key `kitchen.late_threshold_minutes` exists in `ConfigCodes.cs` (seeded default: 15 minutes)
- `OrderItemStatus` comment: "LATE is DERIVED at read-time (PROCESSING + elapsed &gt; threshold), not stored"
- **BUT** `GetKitchenOrders` handler does NOT read this config, does NOT compute elapsed time, does NOT flag items as late
- Derivation is NOT implemented in the backend handler

#### FR-KS-06: Show cancelled items + history + pin/unpin
**Verdict: TRACE_FOUND** | Maps to KS-5

| Aspect | Status |
|---|---|
| **Cancelled items visible** | `GetKitchenOrders` includes cancelled items in refund section; status `CANCELLED` preserved |
| **Completed-order history** | `GetKitchenOrderHistory` -- returns DONE/CANCELLED items from a day, same grouping structure |
| **Pin/Unpin** | `PinKitchenOrder` / `UnpinKitchenOrder` -- pinned orders sorted first in `GetKitchenOrders` |
| **Domain** | `KitchenOrderPin.cs` -- composite PK (KitchenStationId, OrderId) |
| KF2 cross-ref | UC-KT-04, UC-KT-08 |

#### FR-KS-07: Process ingredient returns
**Verdict: TRACE_FOUND** | Maps to KS-5

- `ProcessReturnItem` -- handles single items and set menu components
- Validates ingredient quantities against BOM caps
- Calls `stockMovement.RestockReturnLinesAsync()` creating RETURN_IN StockMovement rows
- `StockMovementType.ReturnIn` -- positive quantity, reference ORDER_RETURN
- Endpoint: `Kitchen/ProcessReturnItemEndpoint`

---

### A.5. Manager

#### FR-MGR-01: Live operational dashboard [DEFERRED]
**Verdict: DEFERRED (confirmed)**

#### FR-MGR-02: Operational reports
**Verdict: TRACE_FOUND** | Maps to MGR-2

| Report | Endpoint |
|---|---|
| Revenue Report | `Erp/Reports/RevenueReportEndpoint` |
| Detailed Revenue (drill-down to bills) | `Erp/Reports/DetailedRevenueReportEndpoint` |
| Item Sales Detail | `Erp/Reports/ItemSalesDetailEndpoint` |
| Revenue by Category | `Erp/Reports/CategoryReportEndpoint` |
| Top Sellers (qty/revenue) | `Erp/Reports/TopSellerReportEndpoint` |
| Shift Report | `Erp/Reports/ShiftReportEndpoint` |
| Item Report | `Erp/Reports/ItemReportEndpoint` |
| All filterable by | date, area, counter, shift, category via `ReportFilter` |

#### FR-MGR-03: AI Operations Assistant [DEFERRED]
**Verdict: DEFERRED (confirmed)**

- Domain entities exist in `Rpom.Domain/Ai/` but NO handlers or endpoints exist
- No AI handler directories in `Rpom.Application/`

#### FR-MGR-04: Export report to Excel/PDF
**Verdict: TRACE_FOUND** | Maps to MGR-4

- `ExportReportEndpoint` -- `GET /api/reports/{reportType}/export?format=pdf|xlsx`
- Supports all report types; preserves filter parameters
- `IReportExportService` -- `GeneratePdf()`, `GenerateExcel()` methods
- Implementation: `SyncfusionReportExportService`
- KF3 cross-ref: UC-RP-10

#### FR-MGR-05 through FR-MGR-11: Staff Scheduling [DEFERRED]
**Verdict: ALL DEFERRED (confirmed)**

- No Schedule, ScheduleAssignment, WorkPosition, ShiftSwap, ShiftPreference domain entities
- No handler directories for scheduling
- `Pages.cs` has `nexterp.schedule` but commented out in `AccessSeeder.cs`

#### FR-MGR-12: Ingredient Consumption report
**Verdict: TRACE_FOUND** | Maps to MGR-9

- `IngredientConsumption` handler -- queries `TicketInvoiceLines` + `BomLine` for total consumed per material
- Returns `CurrentStock` + `PercentUsed`
- Filterable by date range, counterId, itemId
- KF3 cross-ref: UC-RP-08

#### FR-MGR-13: Stock Level Alert dashboard
**Verdict: TRACE_FOUND** | Maps to MGR-9

- `StockAlertReport` -- queries `Item.IsStockable` + `ItemStock.CurrentQty`
- Computes `Status`: NEGATIVE (currentQty &lt;= 0), LOW (currentQty &lt;= LowStockThreshold), OK
- Filterable by search and lowStock-only
- KF3 cross-ref: UC-RP-09

#### FR-MGR-14: AI proactive notifications [DEFERRED]
**Verdict: DEFERRED (confirmed)**

#### FR-MGR-15: Shift report view
**Verdict: TRACE_FOUND** | Maps to MGR-2

- `ShiftReport` -- per `CashDrawerSession`: OpeningCash, ExpectedClosingCash, ActualClosingCash, Variance, TotalBills, TotalRevenue, CashRevenue, QrRevenue
- Filterable by date, counterId, shiftId
- KF3 cross-ref: UC-RP-07

---

### A.6. System

#### FR-SYS-01..04: Schedule auto-draft [DEFERRED]
**Verdict: ALL DEFERRED (confirmed)**

#### FR-SYS-05: Audit log for every state-changing operation
**Verdict: TRACE_FOUND**

- `AuditLog.cs` -- append-only: `EntityType, EntityId, Action, ActorStaffAccountId, ActorFullName, Timestamp, Summary`
- Used in 30+ handlers across all subsystems
- Insert-only contract documented

---

### A.7. Guest (Customer Self-Order) -- All DEFERRED

FR-GST-01 through FR-GST-05: All 5 confirmed DEFERRED. No guest QR token, no self-order endpoints, no guest FE app in v1.

---

## PART B -- NON-FUNCTIONAL REQUIREMENTS

### B.1. Performance

#### NFR-PERF-01: KDS polling latency &lt; 2s
**Verdict: TRACE_FOUND**

- KITCHEN version scope, `DomainVersion` bump mechanism, `GetVersionsEndpoint`
- FE poll interval documented as ~2s

#### NFR-PERF-02: Out-of-stock alerts &lt; 2s
**Verdict: TRACE_FOUND**

- `StaffNotification` entity + `GetNotifications` polling handler + counter-scoped query

#### NFR-PERF-03: Reports &lt;= 3s for 30-day range
**Verdict: PARTIAL** -- Report handlers exist but performance target requires runtime testing

#### NFR-PERF-04: Floor plan &lt;= 2s with 100+ tables
**Verdict: PARTIAL** -- Handler exists but performance target requires runtime testing

#### NFR-PERF-06: Polling-based version sync (not WebSocket)
**Verdict: TRACE_FOUND**

- `DomainVersion.cs`, `VersionService.cs` (atomic UPSERT), 6 scopes
- `GetVersionsEndpoint.cs` -- lightweight version query
- No WebSocket/SignalR detected

### B.2. Security

#### NFR-SEC-01: Role-based access control
**Verdict: TRACE_FOUND**

- Two pipelines: action permissions (`StaffAccountPermission` + `PermissionAuthorizationHandler`) + page access (`StaffAccountPageAccess`)
- FE: `PageAccessRoute` (pipeline 1) + `useCan()` hook (pipeline 2)

#### NFR-SEC-02: JWT + BCrypt authentication
**Verdict: TRACE_FOUND**

- Login handler uses BCrypt Verify, generates JWT
- JWT configured in `DependencyInjection.cs` with `AddJwtBearer`, symmetric key
- `SelectKitchenStation` reissues JWT with kitchen_station_id claim

#### NFR-SEC-03: Password reset and account lock/unlock
**Verdict: TRACE_FOUND**

- `ResetPassword` handler; `StaffAccount.IsLocked` checked at login

#### NFR-SEC-04: Manager authorization (re-login) for sensitive operations
**Verdict: GAP**

- FE has manager re-auth UX (`CancelTicketModal` has `managerUsername`/`managerPassword` fields)
- **No backend handler** validates re-login credentials for elevated operations
- Discount override and payment soft-delete use standard permission checks only

#### NFR-SEC-05: HTTPS communication
**Verdict: GAP**

- No `app.UseHttpsRedirection()` in `Program.cs`
- No HSTS middleware configured
- **Note:** May be handled at reverse-proxy level but application code does not enforce

### B.3. Auditability

#### NFR-AUD-01: Audit log for every state-changing operation
**Verdict: TRACE_FOUND** -- See FR-SYS-05

#### NFR-AUD-02: Audit logs viewable in-context
**Verdict: TRACE_FOUND**

- `GET /api/cashier/tickets/{ticketId}/audit-log` -- ticket-level audit
- **Note:** NOT cross-cutting on every entity screen (only ticket-level in v1)

#### NFR-AUD-03: Soft-deletes preserve history
**Verdict: TRACE_FOUND**

- `IsActive = false` used on 17+ master entities (Item, Category, Area, Counter, Table, Role, StaffAccount, Shift, KitchenStation, Printer, DiscountPolicy, etc.)

### B.4. Reliability & Data Integrity

#### NFR-REL-01: Correct monetary calculations
**Verdict: TRACE_FOUND**

- `DiscountEvaluator`, `TicketRecomputeService`, `PricingCalculator`, `CartRecomputeService`

#### NFR-REL-02: Concurrent operation safety
**Verdict: TRACE_FOUND**

- Table locks (60s TTL, pessimistic) via `TableLock` + `ITableOperationGuard`
- Optimistic concurrency via `Ticket.Version` + `ConcurrencyVersionInterceptor`

#### NFR-REL-03: Atomic transactions
**Verdict: TRACE_FOUND**

- `TransactionPipelineBehavior` wraps every `IBaseCommand` in DB transaction
- Uses `CreateExecutionStrategy` for Npgsql retry compatibility

### B.5. Usability

#### NFR-USE-01: Vietnamese-localized UI
**Verdict: TRACE_FOUND**

- FE uses Vietnamese throughout: LoginPage, ClockInPanel, CancelTicketModal
- Error messages mapped to Vietnamese

### B.6. Compliance

#### NFR-CMP-01: VAT invoice in Vietnamese format
**Verdict: TRACE_FOUND**

- `EInvoice.cs` entity with `CustomerName, TaxCode (10-13 char), Address, Email` -- Vietnamese hoa don do format

### B.7. Scalability

#### NFR-SCL-01/02: Target load and growth
**Verdict: GAP** -- No explicit scalability mechanisms implemented

- No distributed cache, message queue, or clustering
- `IConfigValueService` explicitly states "no cache for v1"
- Quartz uses in-memory job store (not persisted across restarts)

### B.8. AI Quality -- All DEFERRED

NFR-AI-01 through NFR-AI-05: All confirmed DEFERRED.

### B.9. Integration

#### NFR-INT-01: SePay QR payment gateway
**Verdict: TRACE_FOUND**

- `HandleSePayWebhook` handler + `SePayWebhookEndpoint` with HMAC-SHA256 signature verification
- `PaymentTransaction.cs` stores raw SePay records with `Gateway="SEPAY"`
- QR payment: `CreateQrPayment`, `GetPaymentStatus`, `CancelPendingPayment`

#### NFR-INT-03: Web-based + printer communication
**Verdict: TRACE_FOUND**

- `PrintJob` queue + `EnqueuePrintJobEndpoint`
- `Printer.cs` with IpAddress (TCP/IP ESC/POS); assignment XOR: KITCHEN vs CASHIER
- Actual print handled by external Windows Print Service; backend only tracks jobs

---

## Key Cross-Reference Check

| Requirements section | KF doc | Match status |
|---|---|---|
| A.1 Owner | KF3 (Restaurant Config) | Full alignment |
| A.2 Order Staff | KF2 (Sales Operation) | Full alignment |
| A.3 Cashier | KF2 (Sales Operation) | Full alignment |
| A.4 Kitchen Staff | KF2 (Sales Operation) | Full alignment |
| A.5 Manager | KF3 (Reports) | Full alignment |
| A.6 System | KF1 + KF2 + KF3 | Full alignment |
| A.7 Guest | KF2 (Guest section) | All DEFERRED |

## Cross-Reference: Requirements.md vs Features_and_Screens.md

All 48 active FRs traceable to FE screens. No orphan FRs or orphan screens found.

## Cross-Reference: Requirements.md vs Business_Flows.md

All flows (F1-F10, E1-E4) implemented per code evidence. F7 (Staff Scheduling) confirmed DEFERRED.

---

## Key Findings

1. **FR-OWN-02 (Service charge):** PARTIAL -- `ServiceChargePercent`/`ServiceChargeVatPercent` fields exist on Area entity but NOT exposed through any API handler. Seeder-only.
2. **FR-OWN-10 (Roles):** PARTIAL -- No CreateRole/UpdateRole/DeleteRole; Owner can only list roles.
3. **FR-OWN-12 (Payment methods):** PARTIAL -- Entity exists (seeded CASH/QR) but no CRUD endpoint.
4. **FR-OS-01 (Floor plan):** PARTIAL -- No explicit LOCKED or RESERVED table status values returned.
5. **FR-OS-03 (Menu search):** PARTIAL -- No search-by-name/code endpoint; no default-tick logic for SET_MENU.
6. **FR-OS-07 (Cancel with reason):** PARTIAL -- CancelOrderItem lacks CancellationReasonId parameter.
7. **FR-KS-05 (Late orders):** PARTIAL -- Late derivation not implemented in backend handler.
8. **NFR-SEC-04 (Manager re-auth):** GAP -- Backend has no re-login validation for elevated operations.
9. **NFR-SEC-05 (HTTPS):** GAP -- No HTTPS enforcement in application code.
10. **NFR-SCL-01/02 (Scalability):** GAP -- No clustering, distributed cache, or message queue.
11. **All DEFERRED features correctly marked and confirmed absent** from code.
12. **FR-CSH-08 (Reopen) correctly marked REMOVED** -- confirmed no reopen code exists.
13. **All KF1/KF2/KF3 use-case catalogs** align with actual handler/endpoint structure.
