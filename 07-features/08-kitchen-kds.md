# Kitchen Display System (KDS)

**Feature Area D** — Part of the RPOM Operations subsystem.

**Status:** Implemented (reconciled 2026-08-15 against source code).

---

## 1. Overview

The Kitchen Display System (KDS) is the digital workspace for kitchen staff. It replaces paper chits with a real-time screen showing what needs to be cooked, what is being cooked, and what is ready to serve. KDS is the operational bridge between **Front of House (FOH)** — order staff who send dishes to the kitchen — and **Back of House (BOH)** — cooks who prepare them.

The KDS feature covers:

- **Kitchen lifecycle:** OrderItem status state machine (PENDING -> PROCESSING -> READY -> DONE), with cancellations limited to PENDING-only
- **Kitchen Station routing:** Each Item is assigned to a KitchenStation; when an order is SENT, the OrderItem snapshots the station assignment, so in-flight items stay at the correct station even if the master Item re-routes later
- **Set menu component lifecycle:** Individual components of a SET_MENU item are tracked independently at their respective stations, with parent status derived via rollup
- **Return processing:** Damaged/unsatisfactory dishes are returned via a negative-quantity OrderItem pattern, with optional material restocking
- **Lock/Unlock (out-of-stock):** Kitchen staff can mark items as out-of-stock per area (F5 toggle), or lock ingredients globally (ingredient out-of-stock cascades to all recipe items using it)
- **KDS pinning:** Staff can pin important orders to the top of the KDS display
- **Operational notifications:** Broadcast alerts (ITEM_OUT_OF_STOCK / ITEM_BACK_IN_STOCK) to cashier/order-staff terminals

**Key architectural decisions:**

1. **KitchenStationId is a SNAPSHOT at send time** — not a live FK lookup (`OrderItem.cs:77`, `OrderItemDetail.cs:42`). This decouples in-flight items from master-data changes. If `Item.KitchenStationId` changes, dishes already in the kitchen stay at their original station.
2. **Component-level lifecycle (Option B)** — Set menu components that are kitchen-routed (`KitchenStationId != null`) are cooked independently at their stations. The parent OrderItem status is DERIVED from its components and persisted to `OrderItem.Status` by the rollup (§6.4), rather than being set by a lifecycle action of its own (`OrderItemDetail.cs:13-17`). Readers — including the KDS — consume that stored value; they do not recompute it. This was chosen over Option A (parent-only lifecycle) to allow parallel cooking of set components across multiple stations.
3. **Separate ItemAreaLock table** instead of an `IsLocked` column on Item — because lock state is per-area, not global. An item might be out-of-stock at the bar area but available in the dining area. This also enables the cascade lock pattern: an IngredientLock (global) creates ItemAreaLock rows with `IsIngredientLock=true` for every area serving the recipe item (`ItemAreaLock.cs:14-18`).
4. **Migrated from Cashier to Kitchen endpoints** — `StartCookOrderItem` and `MarkReadyOrderItem` were originally implemented as Cashier endpoints (`StartCookOrderItemEndpoint.cs:1-32` COMMENTED OUT, `MarkReadyOrderItemEndpoint.cs:1-32` COMMENTED OUT). The migration to dedicated Kitchen endpoints (`api/kitchen/order-items/start-cook`, `api/kitchen/order-items/mark-ready`) was done because: (a) kitchen staff should not need cashier permissions; (b) the kitchen endpoints omit `ticketId` (station-gated, not ticket-gated) for a simpler UX; (c) the Cashier variants would have required cross-ticket lookup. `MarkDoneOrderItem` and `CancelOrderItem` remain on Cashier because they are FOH actions (serve dish, cancel before cooking).
5. **Late detection is BE-authoritative** (since 2026-07-11) — a 30s background job (`MarkLateOrderItemsJob`) stamps a sticky `OrderItem.IsLate` / `OrderItemDetail.IsLate` flag when a PENDING dish exceeds its per-item threshold (`Item.PrepMinutes`, falling back to the config `kitchen.late_threshold_minutes` = 15). `LateMinutes` is frozen at MarkDone for reporting. Rush (`OrderItem.IsRushed`) is gated to late lines only. See §10. (As of 2026-07-27 every FE surface — Cashier/Order `OrderDetailTab` **and** the KDS `KdsBoard` — consumes `IsLate` from the API; the earlier FE-computed 30-minute hardcode in `KdsBoard.tsx` has been removed.)

---

## 2. Kitchen Station Management

### 2.1 Concept

A KitchenStation represents a sub-kitchen or preparation area (e.g. "BN" — Bếp Nóng, "BL" — Bếp Lạnh, "BAR" — Pha Chế). Each station can have 0..N Printers attached (RPOM separates printer configuration from kitchen definition, unlike F2 which conflates them). Stations are master data managed via the ERP module.

**Source:** `KitchenStation.cs:6-26`

### 2.2 Entity: `KitchenStation` (`src/Rpom.Domain/Operations/KitchenStation.cs`)

| Field | Type | Notes |
|---|---|---|
| `Id` | int PK | Auto-increment |
| `Code` | string(50) | Owner-defined short code (e.g. "BN", "BL", "BAR"). Unique. |
| `Name` | string(200) | Display name |
| `Description` | string(500)? | Optional |
| `DisplayOrder` | smallint | Sort order for station listing |
| `IsActive` | bool | Soft delete. Default `true` |
| `CreatedAt` | datetime2(3) | |
| `UpdatedAt` | datetime2(3) | |

**Navigation properties:**
- `Items` -> `ICollection<Item>` (items assigned to this station)
- `Printers` -> `ICollection<Printer>` (label/thermal printers)

### 2.3 Item-Station Assignment

An Item is assigned to a station via `Item.KitchenStationId` (int? FK -> KitchenStation.Id):

- **NULL** = not kitchen-routed: raw ingredients, ready-to-sell shelf items, SET_MENU containers (the container itself has no station, but its components may)
- **non-NULL** = the item appears on that station's KDS when ordered

**Source:** `Item.cs:47-49`

At SEND time (CartItem -> OrderItem), the handler snapshots `Item.KitchenStationId` into `OrderItem.KitchenStationId`. This means a dish cooked at "BN" stays at "BN" even if an admin re-assigns the Item to "BL" later.

**Source:** `SendOrder.cs:170-172,192`

### 2.4 Error Codes (`KitchenStationErrors.cs`)

| Code | Meaning |
|---|---|
| `KitchenStation.NotFound` | Station does not exist or is inactive |
| `KitchenStation.NotSelected` | Session has not selected a station |
| `KitchenStation.CodeDuplicate` | Station code already exists (CRUD validation) |
| `KitchenStation.InUse` | Cannot delete station because Items reference it |

**Source:** `KitchenStationErrors.cs:1-22`

### 2.5 Station Selection

Before accessing the KDS, a staff member must select their station. This is done via `POST /api/auth/select-station` with `{ kitchenStationId: int }`. The handler validates the station exists and is active, then reissues a JWT containing the `kitchen_station_id` claim. All subsequent KDS endpoints gate on `currentStaff.KitchenStationId`.

**Source:** `SelectKitchenStationEndpoint.cs:13-17`, `SelectKitchenStation.cs:40-55`

### 2.6 CRUD Endpoints (ERP)

| Method | Route | Permission | Description |
|---|---|---|---|
| `GET` | `/api/kitchen-stations` | `master_data:view` | List with optional search + isActive filters |
| `GET` | `/api/kitchen-stations/{id}` | `master_data:view` | Get single station |
| `POST` | `/api/kitchen-stations` | `master_data:manage` | Create station |
| `PUT` | `/api/kitchen-stations/{id}` | `master_data:manage` | Update station |
| `DELETE` | `/api/kitchen-stations/{id}` | `master_data:manage` | Delete station |

**Source:** `ListKitchenStationsEndpoint.cs:12-15`, `GetKitchenStationEndpoint.cs:12-14`, `CreateKitchenStationEndpoint.cs:14-19`, `UpdateKitchenStationEndpoint.cs:14-20`, `DeleteKitchenStationEndpoint.cs:12-14`

A public lookup endpoint `GET /api/lookups/kitchen-stations` (anonymous) returns all active stations for dropdown selection at login.

**Source:** `GetKitchenStationsEndpoint.cs:12-14`, `GetKitchenStations.cs` (lookup handler)

---

## 3. Order Item Lifecycle

### 3.1 Status Values (`OrderItemStatus.cs`)

| Constant | Value | Meaning |
|---|---|---|
| `Pending` | `PENDING` | Sent to kitchen, not yet started |
| `Processing` | `PROCESSING` | Being cooked |
| `Ready` | `READY` | Cooked, waiting to be served |
| `Done` | `DONE` | Served to customer (terminal) |
| `Cancelled` | `CANCELLED` | Cancelled before cooking (terminal) |

### 3.2 Allowed Transitions

```
                 +---> DONE (FOH: waiter serves dish)
                 |
PENDING ---> PROCESSING ---> READY ---> DONE
  |               |              |
  +---> CANCELLED |              |
         (FOH:    |              |
          cancel  |              |
          before  |              |
          cooking)|              |
                   +---> DONE (kitchen process-return)
                          (READY or PROCESSING only)
```

**Rules:**
- CANCELLED is ONLY reachable from PENDING (`OrderItemStatus.cs:16`)
- Once PROCESSING, the dish MUST go through the full lifecycle (cannot cancel after cooking starts)
- LATE is a DERIVED status at read-time (PROCESSING + elapsed time > threshold), not stored (`OrderItemStatus.cs:18`)
- Damaged-dish refund: create a NEW OrderItem row with negative Quantity + `OriginalOrderItemId` pointing to the original DONE row (`OrderItem.cs:14-19`)

### 3.3 Entity: `OrderItem` (`src/Rpom.Domain/Sales/OrderItem.cs`)

Key kitchen-related fields:

| Field | Type | Notes |
|---|---|---|
| `Id` | long PK | |
| `OrderId` | long FK | Parent Order |
| `TicketId` | long FK | DENORM from Order for fast ticket-scoped queries |
| `KitchenStationId` | int? FK | Snapshot at SEND time. NULL for SET_MENU containers. |
| `Status` | string(20) | PENDING / PROCESSING / READY / DONE / CANCELLED |
| `SentAt` | datetime2(3) | When CartItem -> OrderItem transition happened |
| `StartCookAt` | datetime2(3)? | Set when kitchen starts cooking |
| `ReadyAt` | datetime2(3)? | Set when kitchen marks ready |
| `DoneAt` | datetime2(3)? | Set when served or processed-return |
| `CancelledAt` | datetime2(3)? | Set on cancel |
| `OriginalOrderItemId` | long? FK | Self-ref for refund lines (negative Quantity) |
| `Version` | int | Optimistic concurrency for kitchen-vs-waiter race |
| `UpdatedAt` | datetime2(3) | Poll cursor for KDS realtime refresh |
| `IsLate` | bool | Stamped by `MarkLateOrderItemsJob` when a PENDING kitchen-routed line exceeds its prep threshold. Sticky — never cleared. See §10. |
| `LateMinutes` | int? | Frozen at MarkDone: `round((DoneAt − SentAt) min) − (Item.PrepMinutes ?? 15)`. Signed. NULL until DONE. See §10. |
| `IsRushed` | bool | Cashier "hối bếp" marker (toggled via `RushOrderItem`). Only settable on late lines. See §10.5. |

**Source:** `OrderItem.cs:23-113`

### 3.4 Order Rollup

Order.Status transitions are driven by child OrderItem statuses:

- DRAFT -> SENT (when order staff clicks "Gửi bếp")
- SENT -> PROCESSING (first child OrderItem bumped to PROCESSING by kitchen)
- PROCESSING -> DONE (all child OrderItems are DONE or CANCELLED)

The rollup logic is in `OrderRollup.BumpFullyTerminalOrdersAsync()`: for each affected Order, if all its OrderItems are DONE or CANCELLED, the Order becomes DONE.

**Source:** `OrderStatus.cs:7-16`, `OrderRollup.cs:15-37`

### 3.5 Order Status Values (`OrderStatus.cs`)

| Constant | Value |
|---|---|
| `Draft` | `DRAFT` |
| `Sent` | `SENT` |
| `Processing` | `PROCESSING` |
| `Done` | `DONE` |
| `Deleted` | `DELETED` |

### 3.6 Permission Gates

| Permission | Endpoint(s) |
|---|---|
| `kds:view` | GetKitchenOrders, GetKitchenMenu, GetKitchenAreas, GetKitchenOrderHistory, GetIngredients, PinKitchenOrder, UnpinKitchenOrder |
| `order_item:start_cooking` | StartCookOrderItem, StartCookComponent |
| `order_item:mark_ready` | MarkReadyOrderItem, MarkReadyComponent |
| `order_item:mark_done` | MarkDoneOrderItem (Cashier) |
| `order_item:cancel_pending` | CancelOrderItem (Cashier) |
| `order_item:process_return` | ProcessReturnItem, GetReturnIngredients |
| `order_item:rush` | RushOrderItem (Cashier) |
| `item:toggle_availability` | LockItemArea, UnlockItemArea, UnlockAllItemAreas, LockIngredient, UnlockIngredient, GetIngredientLocks |

**Source:** `Permissions.cs:32-33, 39, 45-51`

### 3.7 Domain Version Bumps

Every write handler bumps `VersionScopes.Kitchen` ("KITCHEN") to notify polling FE clients. Some handlers also bump `FLOOR_PLAN` (when table state changes) and `MENU` (when items are locked/unlocked affecting menu visibility).

**KITCHEN is the only scope the kitchen page polls** (`KitchenPage.tsx` — `syncFromVersions(['KITCHEN'])`), and all six reloaders on that page register under it: the KDS queue, cook-suggestion strip, order history, menu-lock board, ingredient-lock board, and ingredient panel. Anything a kitchen screen displays must therefore bump `KITCHEN` — bumping only `MENU` leaves the kitchen stale no matter how correct the write is. This is why lock/unlock (item + ingredient) and `CreateStockMovement` bump `KITCHEN` alongside `MENU`.

**Source:** `VersionScopes.cs:13`

---

## 4. KDS Endpoints

### 4.1 Kitchen Endpoints (`api/kitchen/...`)

| Method | Route | Permission | Handler | Summary |
|---|---|---|---|---|
| `GET` | `/api/kitchen/orders` | `kds:view` | GetKitchenOrders | Live KDS feed: pending/processing/ready items for current station |
| `GET` | `/api/kitchen/orders/history` | `kds:view` | GetKitchenOrderHistory | Done/cancelled items for a date |
| `GET` | `/api/kitchen/areas` | `kds:view` | GetKitchenAreas | Areas the station serves (for F5 lock screen) |
| `GET` | `/api/kitchen/menu?areaId=` | `kds:view` | GetKitchenMenu | Menu by area with lock state (for F5 lock screen) |
| `GET` | `/api/kitchen/ingredients` | `kds:view` | GetIngredients | Station stock inventory view |
| `GET` | `/api/kitchen/ingredient-locks` | `item:toggle_availability` | GetIngredientLocks | All ingredients with global lock state |
| `GET` | `/api/kitchen/order-items/{orderItemId}/return-ingredients` | `order_item:process_return` | GetReturnIngredients | Ingredient list for return form |
| `POST` | `/api/kitchen/order-items/start-cook` | `order_item:start_cooking` | StartCookOrderItem | PENDING -> PROCESSING + deduct inventory |
| `POST` | `/api/kitchen/order-items/mark-ready` | `order_item:mark_ready` | MarkReadyOrderItem | PROCESSING -> READY |
| `POST` | `/api/kitchen/order-item-components/start-cook` | `order_item:start_cooking` | StartCookComponent | PENDING -> PROCESSING for set components |
| `POST` | `/api/kitchen/order-item-components/mark-ready` | `order_item:mark_ready` | MarkReadyComponent | PROCESSING -> READY for set components |
| `POST` | `/api/kitchen/order-items/{orderItemId}/process-return` | `order_item:process_return` | ProcessReturnItem | Process damaged-dish return + restock |
| `POST` | `/api/kitchen/orders/{orderId}/pin` | `kds:view` | PinKitchenOrder | Pin order to top of KDS |
| `POST` | `/api/kitchen/orders/{orderId}/unpin` | `kds:view` | UnpinKitchenOrder | Remove pin from KDS |
| `POST` | `/api/kitchen/items/{itemId}/lock` | `item:toggle_availability` | LockItemArea | Mark item out-of-stock by area |
| `POST` | `/api/kitchen/items/{itemId}/unlock` | `item:toggle_availability` | UnlockItemArea | Mark item back-in-stock by area |
| `POST` | `/api/kitchen/items/unlock-all` | `item:toggle_availability` | UnlockAllItemAreas | Bulk unlock this station's F5 locks; returns skipped items |
| `POST` | `/api/kitchen/ingredients/{itemId}/lock` | `item:toggle_availability` | LockIngredient | Globally lock ingredient (cascade) |
| `POST` | `/api/kitchen/ingredients/{itemId}/unlock` | `item:toggle_availability` | UnlockIngredient | Globally unlock ingredient |

### 4.2 Cashier Endpoints (FOH kitchen lifecycle)

These remain on the Cashier persona because they are front-of-house actions:

| Method | Route | Handler | Summary |
|---|---|---|---|
| `POST` | `/api/cashier/tickets/{ticketId}/order-items/mark-done` | MarkDoneOrderItem | Waiter serves dish (READY -> DONE). Auto-close Order if all terminal. |
| `POST` | `/api/cashier/tickets/{ticketId}/order-items/cancel` | CancelOrderItem | Waiter cancels pending dish (PENDING -> CANCELLED). Partial cancel supported via quantity. |

**Source:** `MarkDoneOrderItemEndpoint.cs:14-28`, `CancelOrderItemEndpoint.cs:14-36`

### 4.3 Dead Code: Cashier StartCook / MarkReady

The following Cashier endpoints are COMMENTED OUT and should not be resurrected:

- `Cashier/Tickets/StartCookOrderItemEndpoint.cs` — `POST /api/cashier/tickets/{ticketId}/order-items/start-cook`
- `Cashier/Tickets/MarkReadyOrderItemEndpoint.cs` — `POST /api/cashier/tickets/{ticketId}/order-items/mark-ready`

These were migrated to the Kitchen persona because kitchen staff should not need cashier ticket context. The Kitchen variants use station-based gating (`currentStaff.KitchenStationId`) and accept flat OrderItemId lists without a ticketId route parameter.

**Source:** `StartCookOrderItemEndpoint.cs` (entire file commented out), `MarkReadyOrderItemEndpoint.cs` (entire file commented out)

---

## 5. KDS Core Flow (Single Items)

### 5.1 GetKitchenOrders — Live Feed

```
GET /api/kitchen/orders
```

Returns active items (PENDING / PROCESSING / READY) grouped by Area -> Order -> Item, filtered to the current station.

**Response shape:** `(KitchenStationId, KitchenStationName, AreaGroup[])` where each `AreaGroup` has `(AreaId, AreaName, Order[])` where each `Order` has `(OrderId, OrderNumber, OrderStatus, SentAt, TicketId, TicketCode, TableId, TableCode, IsPinned, PinnedAt, KitchenItem[])`.

**KitchenItem fields:** `(Id, IsSetComponent, ParentOrderItemId, ParentSetName, ParentStatus, ItemId, ItemCode, ItemName, Quantity, UomCode, Status, SentAt, StartCookAt, ReadyAt, Notes, IsRushed, IsReturn, ParentIsReturn, IsLate)`

**Set-menu parent status (`ParentStatus`):** for set-menu component rows (`IsSetComponent = true`), `ParentStatus` contains the parent OrderItem's rolled-up `Status` — projected from `d.OrderItem.Status`, which `SetComponentRollup` maintains across ALL stations. KDS shows it as-is; the FE must NOT re-derive it from the component payload (which is filtered to the caller's station). `ParentStatus` is `null` on standalone item rows. **Source:** `GetKitchenOrders.cs:46-50`, `kitchenOrderDisplay.ts:11,40`

**Data sources unified:**
1. `OrderItem` rows directly assigned to the station (`KitchenStationId == station`)
2. `OrderItemDetail` rows (set menu components) assigned to the station

**Filters:**
- Order must be SENT or PROCESSING
- Ticket must be OPEN
- Items in PENDING / PROCESSING / READY status

**Sorting:**
1. Pinned orders float to top of their area (by `PinnedAt` desc)
2. Unpinned orders sorted by `SentAt` asc, then `OrderId`
3. Within an Order: items sorted by `SentAt`, then non-component before component, then `Id`

**Return lines** (`OriginalOrderItemId != null`) are included with `IsReturn=true` for the FE to display separately and allow process-return.

**Source:** `GetKitchenOrders.cs` handler

### 5.2 StartCook OrderItem

```
POST /api/kitchen/order-items/start-cook
Body: { orderItemIds: long[] }
```

**Transitions:** `PENDING -> PROCESSING`

**Side effects:**
1. Sets `StartCookAt = now`, `UpdatedAt = now`
2. Promotes parent Order from SENT -> PROCESSING (if it was SENT)
3. **Deducts inventory** via `IStockMovementService.DeductAsync()` — for HasRecipe items (BOM-based) and for IsStockable items (direct deduction)
4. Bumps KITCHEN and FLOOR_PLAN version scopes

**Gating:**
- Station-gated: each OrderItem must have `KitchenStationId == currentStaff.KitchenStationId`
- Cannot start cook on return lines (`OriginalOrderItemId != null`)
- Ticket must be OPEN

**Source:** `StartCookOrderItemEndpoint.cs:14-19`, `StartCookOrderItem.cs` handler

### 5.3 MarkReady OrderItem

```
POST /api/kitchen/order-items/mark-ready
Body: { orderItemIds: long[] }
```

**Transitions:** `PROCESSING -> READY`

**Side effects:**
1. Sets `ReadyAt = now`, `UpdatedAt = now`
2. Does NOT change Order status
3. Does NOT touch inventory (already deducted at StartCook)
4. Bumps KITCHEN and FLOOR_PLAN version scopes

**Gating:**
- Station-gated
- Must be in PROCESSING status
- Cannot be a return line (status constraint prevents this)

**Source:** `MarkReadyOrderItemEndpoint.cs:14-19`, `MarkReadyOrderItem.cs` handler

### 5.4 MarkDone OrderItem (FOH)

```
POST /api/cashier/tickets/{ticketId}/order-items/mark-done
Body: { orderItemIds: long[] }
```

**Transitions:** `READY -> DONE`

**Side effects:**
1. Sets `DoneAt = now`, `UpdatedAt = now`
2. If all OrderItems across all batches for the ticket are terminal -> parent Orders -> DONE
3. Bumps KITCHEN and FLOOR_PLAN version scopes

**Gating:**
- Ticket-gated (validates ticketId route param)
- Must be in READY status
- Waiter must hold the table (`ITableOperationGuard`)
- Set menu items that have kitchen-routed components cannot be marked DONE directly — must go through component lifecycle (`SetUseComponent` error)

**Source:** `MarkDoneOrderItemEndpoint.cs:14-28`, `MarkDoneOrderItem.cs:60-62` (set menu gate)

### 5.5 Cancel OrderItem (FOH)

```
POST /api/cashier/tickets/{ticketId}/order-items/cancel
Body: { lines: [{ orderItemId, quantity? }, ...] }
```

**Transitions:** `PENDING -> CANCELLED`

**Two modes:**
- **Full cancel** (quantity omitted or >= remaining qty): entire row -> CANCELLED
- **Partial cancel** (quantity < remaining qty): original row quantity reduced, a new CANCELLED "shadow" row created with negative `OriginalOrderItemId` pointing back to the original

**Side effects:**
1. If a SET_MENU parent is fully cancelled, its components (OrderItemDetails) are also cancelled
2. If all items in an Order are terminal -> Order -> DONE
3. Calls `TicketRecomputeService` to recalculate ticket totals (cancel removes items from the bill)
4. Bumps KITCHEN and FLOOR_PLAN version scopes

**Gating:**
- Only PENDING items can be cancelled (once kitchen started, use return/refund instead)
- Ticket-gated + table-held check

**Source:** `CancelOrderItemEndpoint.cs:14-37`, `CancelOrderItem.cs:78-134`

---

## 6. Set Menu Component Lifecycle

### 6.1 Concept

A SET_MENU Item (identified by the existence of a `SetMenu` row) may contain components that are kitchen-routed (e.g. a "Combo Pho + Trai Cay" has pho cooked at BN and fruit prepared at BL). Each component is represented as an `OrderItemDetail` row, created during SEND with its own `KitchenStationId` snapshot.

Components that have `KitchenStationId != null` are cooked independently at their assigned station. Components without a station assignment do not appear on any KDS and do not gate the parent status.

**Source:** `OrderItemDetail.cs:13-17`

### 6.2 Entity: `OrderItemDetail` (`src/Rpom.Domain/Sales/OrderItemDetail.cs`)

| Field | Type | Notes |
|---|---|---|
| `Id` | int PK | |
| `OrderItemId` | long FK | Parent OrderItem |
| `ChoiceCategoryId` | int? FK | NULL for MAIN_COMPONENT |
| `ItemId` | int FK | The component item |
| `ItemName` | string(200) | Snapshot at send time |
| `ComponentType` | string(20) | MAIN_COMPONENT or MODIFIER |
| `Quantity` | decimal | Default 1 |
| `ExtraPrice` | decimal(18,2) | Additional price for this choice |
| `Notes` | string(500)? | |
| `KitchenStationId` | int? FK | Snapshot at SEND time. NULL = not kitchen-routed. |
| `Status` | string(20) | PENDING / PROCESSING / READY / DONE / CANCELLED |
| `StartCookAt` | datetime2(3)? | |
| `ReadyAt` | datetime2(3)? | |
| `DoneAt` | datetime2(3)? | |
| `UpdatedAt` | datetime2(3) | |

**Source:** `OrderItemDetail.cs:22-47`

### 6.3 Component Lifecycle

Components have the same PENDING -> PROCESSING -> READY -> DONE transition as single items, but with TWO key differences:

1. **StartCookComponent / MarkReadyComponent** are used instead of the OrderItem-level endpoints — these operate on `OrderItemDetail.Id` lists
2. **No separate MarkDoneComponent endpoint** — components reach DONE through the ProcessReturnItem flow. Once a component is marked READY, it is ready to serve; the final DONE is set only when ProcessReturnItem is called on a refund line.
3. **Parent status is DERIVED** via `SetComponentRollup.RecomputeAsync()` — not directly set

### 6.4 Component Rollup (`SetComponentRollup.cs`)

Called after StartCookComponent, MarkReadyComponent, and during ProcessReturnItem for set menus.

**Rollup rules (priority order):**
1. All kitchen-routed components DONE -> parent becomes DONE
2. All kitchen-routed components DONE or READY -> parent becomes READY
3. Any component PROCESSING / READY / DONE -> parent becomes PROCESSING
4. Otherwise -> PENDING

**Design contract:** Caller must `SaveChanges` component changes BEFORE calling rollup (so DB reflects new statuses), then `SaveChanges` again after.

**Source:** `SetComponentRollup.cs`

#### Exposing the rolled-up status to the KDS

`GetKitchenOrders` returns the parent status on every set component row as
`KitchenItem.ParentStatus` (`GetKitchenOrders.cs:46-50`), projected from
`d.OrderItem.Status` — the value this rollup maintains. It is `null` on standalone
item rows, which have no parent.

The KDS renders that value verbatim on the set header row
(`KdsBoard.tsx`, `SetGroupBlock`); `kitchenOrderDisplay.ts` carries it onto the
`DisplayBlock` of type `set`.

**The frontend must NOT re-derive a set's status from the components it received.**
Both queries in `GetKitchenOrders` filter by the caller's station
(`oi.KitchenStationId == stationId`, `d.KitchenStationId == stationId`), so a set whose
components span several stations is only ever partially visible to any one KDS —
a locally derived status would describe that station's slice, not the set.

Historical note: the frontend previously derived it locally via `deriveSetStatus()`,
whose rule ordering treated `READY` as no progress (`some PENDING -> PENDING` was
checked without first asking whether any component had already advanced). A set with
one PENDING and one READY component therefore displayed `PENDING`, so the badge moved
*backwards* from `PROCESSING` to `PENDING` when a component finished cooking — while
the database, correctly, held `PROCESSING` (rule 3 above counts `READY` as progress).
That function was removed; the rollup value is now the single source of truth.

`GetKitchenOrderHistory` does not return `ParentStatus` — the history board shows
per-component counts only, no set status badge.

### 6.5 StartCook Component

```
POST /api/kitchen/order-item-components/start-cook
Body: { orderItemDetailIds: int[] }
```

**Transitions:** `OrderItemDetail.Status: PENDING -> PROCESSING`

**Side effects:**
1. Sets `StartCookAt`, `UpdatedAt`
2. Deducts inventory per component via `IStockMovementService.DeductComponentAsync(detailId, staffId)`
3. Calls `SetComponentRollup.RecomputeAsync()` to derive parent OrderItem status
4. If parent order is still SENT -> promote to PROCESSING
5. Two SaveChanges calls: one before rollup, one after

**Gating:**
- Station-gated per component
- Parent OrderItem cannot be a return line

**Source:** `StartCookComponentEndpoint.cs:14-20`, `StartCookComponent.cs` handler

### 6.6 MarkReady Component

```
POST /api/kitchen/order-item-components/mark-ready
Body: { orderItemDetailIds: int[] }
```

**Transitions:** `OrderItemDetail.Status: PROCESSING -> READY`

**Side effects:**
1. Sets `ReadyAt`, `UpdatedAt`
2. Calls `SetComponentRollup.RecomputeAsync()` to re-derive parent status
3. Two SaveChanges calls

**Gating:**
- Station-gated
- Must be in PROCESSING status

**Source:** `MarkReadyComponentEndpoint.cs:14-20`, `MarkReadyComponent.cs` handler

### 6.7 Set Menu Gate in MarkDone (Cashier)

The Cashier `MarkDoneOrderItem` handler explicitly checks: if the OrderItem Id corresponds to a SET_MENU parent whose details have `KitchenStationId != null`, it returns `OrderItemErrors.SetUseComponent` — blocking direct mark-done on the parent. FOH must wait for all components to reach terminal states.

**Source:** `MarkDoneOrderItem.cs:59-62`

---

## 7. Return Processing

### 7.1 Pattern

Returns use a **negative-quantity OrderItem** pattern (NOT a cancellation):

1. When a DONE dish needs to be refunded (broken, quality issue), FOH creates a new refund OrderItem via Cancel or a manual refund process
2. The refund row has `Quantity < 0` and `OriginalOrderItemId` pointing to the original DONE row
3. The refund row runs through `PENDING -> ... -> DONE` lifecycle
4. Kitchen staff calls `ProcessReturnItem` to handle the physical return and inventory restocking

**Source:** `OrderItem.cs:14-19`, `OrderItemStatus.cs:16`

CANCELLED status is reserved for PENDING-only out-of-stock cancellations.

### 7.2 ProcessReturnItem

```
POST /api/kitchen/order-items/{orderItemId}/process-return
Body: { restockFull, note, ingredients?, components? }
```

**Response:** `(OrderItemId, Status, IsSetMenu, ProcessedComponents, RemainingComponents)`

**Behavior by item type:**

**Single items (non-set):**
- `RestockFull=true`: automatically restocks all BOM ingredients (quantity = BOM × OrderItem.Quantity)
- `RestockFull=false`: FE specifies exact `Ingredients` list (each item verified against BOM caps)
- FE can submit empty Ingredients = restock nothing (physical item returned but not usable)

**Set menus:**
- FE must submit ALL station-components in one call (`ReturnComponentsIncomplete` error otherwise)
- Each component has its own `restockFull` / `ingredients` plan
- Set menu only reaches DONE when ALL kitchen-routed components across all stations are Done

**Gating:**
- OrderItem must have `Quantity < 0` and `OriginalOrderItemId != null`
- Ticket must be OPEN
- Station-gated for single items; for set menus, bypasses parent station check but gates on components
- Item must be in a mutable status (PENDING or PROCESSING or READY)

**Side effects:**
1. Sets `Status = DONE`, `DoneAt = now`
2. Restocks inventory via `IStockMovementService.RestockReturnLinesAsync()` or `RestockReturnComponentLinesAsync()`
3. For set menus: calls `SetComponentRollup.RecomputeAsync()` to potentially promote parent to DONE
4. Calls `OrderRollup.BumpFullyTerminalOrdersAsync()` to potentially promote parent Order to DONE
5. Writes AuditLog with action `RETURN_PROCESS`
6. Bumps KITCHEN and FLOOR_PLAN version scopes

**Source:** `ProcessReturnItemEndpoint.cs:14-19`, `ProcessReturnItem.cs` handler

### 7.3 GetReturnIngredients

```
GET /api/kitchen/order-items/{orderItemId}/return-ingredients
```

Returns the ingredient identity list for building the FE return form:

- **Single items (HasRecipe):** returns BOM materials
- **Single items (IsStockable, non-recipe):** returns the item itself
- **Set menus:** returns only components belonging to the current station, each with its ingredient list

No stock quantity data — just ingredient identity (ItemId, Code, Name, UomCode). FE uses this to let staff input custom return quantities.

**Source:** `GetReturnIngredientsEndpoint.cs:14-19`, `GetReturnIngredients.cs` handler

### 7.4 Return Process Error Codes

| Code | Meaning |
|---|---|
| `OrderItem.NotRefundable` | Item not in PROCESSING/READY/DONE status (use Cancel instead) |
| `OrderItem.CannotRefundRefund` | Cannot return a return line |
| `OrderItem.RefundQuantityExceeded` | Return quantity exceeds remaining |
| `OrderItem.NotReturnLine` | Trying to process-return on a non-refund row |
| `OrderItem.ReturnNotActionable` | Return line already processed or in terminal state |
| `OrderItem.ReturnIngredientInvalid` | Ingredient not valid for this item |
| `OrderItem.ReturnQuantityExceedsBom` | Return quantity exceeds BOM × quantity |
| `OrderItem.ReturnQuantityInvalid` | Return quantity must be > 0 |
| `OrderItem.ReturnNotSetMenu` | Submitted components for a non-set-menu item |
| `OrderItem.ReturnIsSetMenu` | Set menu must be returned by component, not at parent level |
| `OrderItem.ReturnComponentsIncomplete` | Must submit ALL station components in one call |
| `OrderItem.CannotCookReturn` | Cannot StartCook on a return line |

**Source:** `OrderItemErrors.cs:31-82`

---

## 8. Item Availability Locking (Out-of-Stock)

### 8.1 Architecture

RPOM uses a **two-tier lock model**:

| Lock | Scope | Cascade | Who creates |
|---|---|---|---|
| `ItemAreaLock` | Per (Item, Area) | No (manual only) | Kitchen staff (F5 toggle) |
| `IngredientLock` | Global | Yes -> ItemAreaLock cascade | Kitchen staff (ingredient screen) |

### 8.2 ItemAreaLock (`ItemAreaLock.cs`)

| Field | Type | Notes |
|---|---|---|
| `ItemId` | int PK (composite) | FK to Item |
| `AreaId` | int PK (composite) | FK to Area |
| `LockedByStaffId` | int | Soft ref to StaffAccount |
| `Note` | string(500)? | Reason for lock |
| `LockedAt` | datetime2(3) | |
| `IsIngredientLock` | bool | `true` = created by ingredient cascade; `false` = manual F5 toggle |

**Key design:** `IsIngredientLock` enables selective unlock. F5 toggle (UnlockItemArea) only removes rows where `IsIngredientLock=false`. Ingredient unlock (UnlockIngredient) only removes rows where `IsIngredientLock=true`. The two never collide.

**Source:** `ItemAreaLock.cs:14-18`

### 8.3 LockItemArea

```
POST /api/kitchen/items/{itemId}/lock
Body: { areaIds?, allServingAreas, lockContainingSetMenus, note }
```

Marks an item out-of-stock at specified areas. Creates `ItemAreaLock(IsIngredientLock=false)` rows.

**Set menu cascade** (when `lockContainingSetMenus=true`):
- **Component out-of-stock:** locks the set menu at every target area where the set menu is served
- **Modifier out-of-stock:** locks the set menu at a target area ONLY if ALL options of that choice category are locked at that area (per-area all-or-nothing)

**Side effects:**
1. Creates `StaffNotification(ITEM_OUT_OF_STOCK)` for each affected counter
2. Writes AuditLog (action `ITEM_LOCK`)
3. Bumps MENU and FLOOR_PLAN version scopes

**Source:** `LockItemAreaEndpoint.cs:14-24`, `LockItemArea.cs` handler

### 8.4 UnlockItemArea

```
POST /api/kitchen/items/{itemId}/unlock
Body: { areaIds?, allServingAreas, note }
```

Marks item back-in-stock. Only removes manual locks (`IsIngredientLock=false`). Does NOT cascade to set menus (contrast with LockItemArea).

**Side effects:**
1. Creates `StaffNotification(ITEM_BACK_IN_STOCK)`
2. Writes AuditLog (action `ITEM_UNLOCK`)
3. Bumps MENU and FLOOR_PLAN version scopes

**Source:** `UnlockItemAreaEndpoint.cs:14-21`, `UnlockItemArea.cs` handler

### 8.4a UnlockAllItemAreas (bulk)

```
POST /api/kitchen/items/unlock-all
Permission: item:toggle_availability
```

Bulk "back in stock" for the **current kitchen station**: removes every manual F5 lock (`IsIngredientLock=false`) for that station's items across **all** areas.

Items whose BOM material is still held by an `IngredientLock` are **skipped**, not unlocked — the ingredient has to be released first. They come back in `Response.Skipped` as `SkippedItem(ItemId, ItemName, LockedMaterials[])` so the UI can explain why (`UnlockAllItemAreas.cs:27-32`).

Set menus (`KitchenStationId = null`) are out of scope. Unlike the per-item unlock, this one does **not** raise `StaffNotification` to Cashier/Order Staff — a bulk reset would spam them.

**Source:** `UnlockAllItemAreasEndpoint.cs:13-20`, `UnlockAllItemAreas.cs`. FE surfaces the skip list in `UnlockAllSkippedBanner.tsx`.

### 8.4b AutoUnlockAllItems (day-rollover job)

Quartz job at **midnight** (`0 0 0 * * ?` — `ConfigureAutoUnlockAllItemsJob.cs:18`), gated by config `kitchen.auto_unlock_all_on_new_day` (`ConfigCodes.cs:27`). When the Owner/Admin enables it, the rollover clears **all** `ItemAreaLock` rows on every area — both F5 locks and ingredient-cascade locks — **regardless** of whether the ingredient is still locked. This is the deliberate difference from the manual bulk unlock above.

`IngredientLock` rows are **kept**; only item-level locks reset. No `StaffNotification` is raised. Idempotent — a no-op when nothing is locked.

**Source:** `AutoUnlockAllItems.cs`, job wiring `Rpom.Infrastructure/DependencyInjection.cs:145`.

### 8.5 IngredientLock (`IngredientLock.cs`)

| Field | Type | Notes |
|---|---|---|
| `ItemId` | int PK | FK to Item.Id (the material) |
| `LockedByStaffId` | int | Soft ref |
| `Note` | string(500)? | |
| `LockedAt` | datetime2(3) | |

Presence of a row = globally locked. PK = ItemId (one lock per ingredient).

**Source:** `IngredientLock.cs:11-21`

### 8.6 LockIngredient

```
POST /api/kitchen/ingredients/{itemId}/lock
Body: { note }
```

Globally locks a material. Cascades to lock all recipe items that use this material: creates `ItemAreaLock(IsIngredientLock=true)` rows at every area serving each recipe item.

**Gating:** The item must appear as `MaterialItemId` in at least one active `BomLine`.

**Source:** `LockIngredientEndpoint.cs:15-20`, `LockIngredient.cs` handler

### 8.7 UnlockIngredient

```
POST /api/kitchen/ingredients/{itemId}/unlock
```

Globally unlocks a material. Only unlocks recipe items that are NOT blocked by any OTHER locked ingredient (conditional cascade).

**Example:** If both "Flour" and "Eggs" are locked, and "Pancake" uses both — unlocking "Flour" does NOT unlock "Pancake" because "Eggs" is still locked. This prevents "unlock" from making dishes available that still can't be cooked.

**Source:** `UnlockIngredientEndpoint.cs:13-15`, `UnlockIngredient.cs` handler

### 8.8 GetIngredientLocks

```
GET /api/kitchen/ingredient-locks?search=
```

Lists all materials in the system with their lock state, stock quantity, and which recipe items they would block. Used by the ingredient lock management screen.

An "ingredient" is any item appearing as `MaterialItemId` in at least one active `BomLine`. Search filters on Code and Name.

**Source:** `GetIngredientLocksEndpoint.cs:14-18`, `GetIngredientLocks.cs` handler

### 8.9 GetKitchenMenu (Lock Screen)

```
GET /api/kitchen/menu?areaId=
```

Returns the menu filtered to items relevant to the current station, with lock state for the selected area. Used by the MenuLockBoard (F5 toggle screen) in the FE.

**Two-tier filtering:**
1. Categories visible for the area (via `AreaMenuCategory` + Path ancestry)
2. Items within those categories assigned to this station, OR set menus with components at this station

**Lock state per item:** returns `IsLocked`, `LockNote`, `LockedAt` from `ItemAreaLock`.

**Set-menu composition:** each item also carries `IsSetMenu` and `ComponentItemIds` — the COMPONENT
rows of that set, empty for single items. The lock board uses them to mark which items belong to a
combo (`buildMenuSetRelationIndex` in `src/utils/menuSetRelations.ts` inverts the map in memory).

Return them here rather than letting the client discover them: the board previously issued
`GET /api/items/{id}/set-menu` for *every* item in the menu just to learn which ones were sets —
one burst of N requests on first open, mostly 404s, and against an endpoint gated by
`MasterDataView` (an ERP master-data permission kitchen accounts are not guaranteed to hold,
`GetSetMenuEndpoint.cs:19`). The relation already lives in `SetMenuDetails`, which the lock path
itself queries (`ItemAreaLockSupport.cs:208-211`).

**Source:** `GetKitchenMenuEndpoint.cs:14-20`, `GetKitchenMenu.cs` handler

### 8.10 GetKitchenAreas

```
GET /api/kitchen/areas
```

Returns areas the current kitchen station serves, each with `LockedItemCount`. Used for area selection tab bar in the MenuLockBoard.

Only returns areas where the station has items (empty areas excluded). `LockedItemCount` counts `ItemAreaLock` entries for the station's items at that area.

**Source:** `GetKitchenAreasEndpoint.cs:12-14`, `GetKitchenAreas.cs` handler

### 8.11 GetIngredients (Stock View)

```
GET /api/kitchen/ingredients?itemId=&search=&isActive=
```

Station stock view. Returns stockable items of two kinds:
- **MENU_ITEM:** `Item.IsStockable` AND assigned to this station
- **MATERIAL:** items used as materials by the station's recipe items

When `itemId` is provided, splits result into `ItemStocks` (materials/items relevant to that specific item) and `OtherStocks` (everything else).

`IsLocked` = true if either an `IngredientLock` or `ItemAreaLock` exists for the item.

**Source:** `GetIngredientsEndpoint.cs:14-20`, `GetIngredients.cs` handler

---

## 9. Kitchen Order Pin

### 9.1 Entity: `KitchenOrderPin` (`src/Rpom.Domain/Operations/KitchenOrderPin.cs`)

| Field | Type | Notes |
|---|---|---|
| `KitchenStationId` | int PK (composite) | |
| `OrderId` | long PK (composite) | |
| `PinnedAt` | datetime2(3) | Sort order: newer pins float higher |
| `PinnedByStaffId` | int | Soft ref |

Scope is per (Station, Order) — each station pins independently. Row exists = pinned; delete row = unpin.

**Source:** `KitchenOrderPin.cs:12-25`

### 9.2 Pin/Unpin

```
POST /api/kitchen/orders/{orderId}/pin    -> 204 No Content
POST /api/kitchen/orders/{orderId}/unpin  -> 204 No Content
```

- Re-pinning an already-pinned order refreshes `PinnedAt` (floats above older pins)
- Both idempotent (unpin on non-pinned = success)
- Bump KITCHEN scope on each

**Source:** `PinKitchenOrderEndpoint.cs:14-18`, `UnpinKitchenOrderEndpoint.cs:12-15`

### 9.3 GetKitchenOrders Integration

Pins are loaded and applied in GetKitchenOrders: pinned Orders float to top within their area, sorted by `PinnedAt` descending, then unpinned orders follow sorted by `SentAt` ascending.

**Source:** `GetKitchenOrders.cs` handler (pin ordering logic)

---

## 10. Late Order Detection & Rush (Hối bếp)

**Status:** BE-authoritative (implemented 2026-07-11, spec `docs/superpowers/specs/2026-07-05-kitchen-late-rush-design.md`). Replaces the previous FE-computed 30-minute hardcode.

### 10.1 Per-item threshold

- `Item.PrepMinutes int?` (`Item.cs`) — expected prep time in minutes for a dish. `NULL` → falls back to the global config `kitchen.late_threshold_minutes` (`ConfigCodes.KitchenLateThresholdMinutes`, seeded `15` at `ConfigValueSeeder.cs`).
- No new config key was added — the existing `kitchen.late_threshold_minutes` is now actually consumed (previously dead config).

### 10.2 Late rule (definition)

A dish (line or set-menu component) is **late** when:
```
Status = PENDING  AND  KitchenStationId IS NOT NULL  AND  now − SentAt > COALESCE(Item.PrepMinutes, 15)
```
- **Clock = `SentAt`** (kitchen hasn't started it yet). This is the "queue wait" definition, deliberately different from F2's cook-time definition (F2 clocks from START_COOK). Rationale: rush chases dishes the kitchen has not begun.
- **Threshold = the row's own item.** A set-menu component uses the **component item's** `PrepMinutes` (not the parent's), clocked from the **parent's `SentAt`** (components have no own send time).

### 10.3 `MarkLateOrderItemsJob` — the background scan

- Quartz `IJob` at `src/Rpom.Infrastructure/Kitchen/MarkLateOrderItemsJob.cs`, scheduled every **30s** (`ConfigureMarkLateOrderItemsJob.cs`), `[DisallowConcurrentExecution]`. Invokes the MediatR command `MarkLateOrderItems` (`src/Rpom.Application/Kitchen/MarkLateOrderItems/MarkLateOrderItems.cs`).
- Scans PENDING, kitchen-routed `OrderItems` **and** `OrderItemDetails` (independently), stamps `IsLate = true` + touches `UpdatedAt`.
- **Sticky + idempotent:** guarded by `WHERE !IsLate` — each row flips `false→true` exactly once, never reset (even after it starts cooking). `IsLate = true` therefore means "this dish crossed the late threshold at some point."
- **Conditional version bump:** bumps `VersionScopes.Kitchen` only on a scan where ≥1 new dish went late (`lateLines.Count + lateComps.Count > 0`) — matches every sibling OrderItem-status handler so the KDS board refetches; avoids churn on idle scans.

### 10.4 `LateMinutes` — frozen reporting figure

Computed and **frozen** when a dish reaches DONE (so a later `Item.PrepMinutes` edit cannot corrupt history):
- `MarkDoneOrderItem` (`MarkDoneOrderItem.cs`): `oi.LateMinutes = round((DoneAt − SentAt) min) − (Item.PrepMinutes ?? 15)`.
- `MarkDoneComponent` (`MarkDoneComponent.cs`): same, anchored on the **parent's `SentAt`** and the component item's `PrepMinutes`.
- Anchor = `DoneAt` (total customer wait: kitchen + running the food). Signed (negative = served ahead of budget). NULL until DONE; stays NULL for CANCELLED.

### 10.5 Rush (Hối bếp) — `OrderItem.IsRushed` + late gate

- Rush is a per-line marker `OrderItem.IsRushed bool`, toggled by cashier/order staff via `RushOrderItem` (`src/Rpom.Application/Cashier/RushOrderItem/RushOrderItem.cs`, `POST api/cashier/tickets/{ticketId}/order-items/rush`). **Permission:** `order_item:rush` (`Permissions.cs:39`, `RushOrderItemEndpoint.cs:22`). Set-menu components inherit the parent line's flag (KDS reads `d.OrderItem.IsRushed`). Requires ticket OPEN + table lock. Bumps KITCHEN + FLOOR_PLAN.
- **Late-only gate (2026-08-10, commits `0e2323a`/`0a2c197`):** turning rush **ON** (`Rush = true`) is allowed **only on lines that are currently late** — the line's own `IsLate`, or (for a set menu, whose container is never kitchen-routed) any of its components' `IsLate`. Otherwise `Result.Failure(OrderItemErrors.NotLate)`. Turning rush **OFF** is always allowed on any active line (PENDING/PROCESSING/READY), so a flag set while PROCESSING can still be cleared once READY. The rushable statuses are restricted to PENDING and PROCESSING — READY is already cooked, hối vô nghĩa. Rationale: hối một món chưa trễ là sai quy trình. (`RushOrderItem.cs:42-55`)
- **Note (≤30s lag):** the gate reads the stored `IsLate` flag, which the 30s job sets. A dish that just crossed the threshold may be blocked from rush for up to one scan cycle until the job stamps it.

### 10.6 Surfacing on read models

- KDS `GetKitchenOrders`: `KitchenItem.IsLate` + `KitchenItem.IsRushed` per row; `KitchenOrder.IsLate` / `KitchenOrder.IsRushed` = any child late/rushed (batch highlight).
- Cashier `GetTicketDetails`: `OrderedItem.IsLate` + `OrderedItem.LateMinutes`, `OrderedComponent.IsLate` + `OrderedComponent.LateMinutes`, `OrderBatch.IsLate`. (`IsRushed` is **not yet** surfaced on `GetTicketDetails` — a known gap on the rush side.)
- **FE render (2026-07-26):** the Cashier + Order **Chi tiết** tab (`OrderDetailTab.tsx`, shared) reads these fields and draws a red badge (`lateBadgeLabel`) next to the status badge on both the main row and each component row — **"Trễ"** while `LateMinutes` is NULL (dish not yet DONE), **"Trễ N'"** once frozen at DONE. No header/batch-level badge (decided 2026-07-26). Mapper: `mapTicketDetail.ts` carries `isLate`/`lateMinutes` onto anchor + component rows. This consumes the BE-authoritative flag — no FE recompute. The KDS `KdsBoard` does the same (see §12.2).

### 10.7 Granularity note (late vs rush)

Late is tracked **per component** (`OrderItemDetail.IsLate`, independent SLA per station), while rush is tracked at the **parent line** (components inherit `OrderItem.IsRushed`). Intentional — late is a per-dish SLA, rush is a human command on the line the cashier sees — but FE should render the two markers accordingly.

### Deferred (v2)
- F2-style cook-time late (`now − StartCookAt > threshold`) as a second metric.
- Late reporting/aggregation (F2 `Kitchen_LateReport` equivalent) — `LateMinutes` is the raw material.
- Surfacing `IsRushed` on `GetTicketDetails`; ERP editing of `Item.PrepMinutes` (should bump `KITCHEN`).

---

## 11. Operational Notifications

There are **two independent notification systems**, one per direction:
- **§11.1–11.4 `StaffNotification`** — kitchen → FOH. Emitted when the kitchen locks/unlocks a **menu item per area** (`ITEM_OUT_OF_STOCK` / `ITEM_BACK_IN_STOCK`); broadcast by `CounterId` so cashier terminals see "hết hàng".
- **§11.5 `KitchenNotification`** — kitchen → kitchen. Emitted when a station locks/unlocks a shared **ingredient** (`INGREDIENT_LOCK` / `INGREDIENT_UNLOCK`); broadcast to all kitchen stations.

### 11.1 Entity: `StaffNotification` (`src/Rpom.Domain/Operations/StaffNotification.cs`)

| Field | Type | Notes |
|---|---|---|
| `Id` | long PK | Auto-increment |
| `CounterId` | int FK | Broadcast scope — every terminal on this counter sees it |
| `AreaId` | int? FK | Specific area the alert applies to (helps FOH identify which area) |
| `Type` | string(30) | `ITEM_OUT_OF_STOCK` or `ITEM_BACK_IN_STOCK` |
| `Title` | string(200) | Localized title |
| `Body` | string(500) | Localized body text |
| `RefItemId` | int? | Soft ref to the Item (NO FK) |
| `CreatedByStaffId` | int | Staff who triggered it |
| `CreatedAt` | datetime2(3) | |

Notifications are **broadcast** (not per-recipient). FE polls by counter and renders a banner.

**Source:** `StaffNotification.cs:12-40`

### 11.2 Types (`StaffNotificationType.cs`)

| Constant | Value |
|---|---|
| `ItemOutOfStock` | `ITEM_OUT_OF_STOCK` |
| `ItemBackInStock` | `ITEM_BACK_IN_STOCK` |

### 11.3 Notification Emission

Notifications are created in `ItemAreaLockSupport.EmitAsync()`, called by LockItemArea and UnlockItemArea handlers. Each affected (Item, Area) pair generates one notification, targeted at the area's `CounterId`.

**Source:** `ItemAreaLockSupport.cs` (EmitAsync method)

**Endpoints** (all gated `notification:view`):
| Method | Route | Handler |
|---|---|---|
| `GET` | `api/notifications` | `GetNotifications` |
| `GET` | `api/notifications/unread-count` | `GetUnreadNotificationCount` |
| `POST` | `api/notifications/read` | `MarkNotificationsRead` |

### 11.4 NotificationReadState (`NotificationReadState.cs`)

| Field | Type | Notes |
|---|---|---|
| `StaffAccountId` | int PK (composite) | Per-staff cursor |
| `CounterId` | int PK (composite) | Per-counter |
| `LastReadNotificationId` | long | Most recent notification the staff member has read at this counter |
| `UpdatedAt` | datetime2(3) | |

Keyed by (Staff, Counter) to handle staff changing counters mid-shift. Unread badge count = `StaffNotification` rows at the counter with `Id > LastReadNotificationId`.

**Source:** `NotificationReadState.cs:13-25`

### 11.5 Entity: `KitchenNotification` (`src/Rpom.Domain/Operations/KitchenNotification.cs`)

Kitchen-to-kitchen alert, broadcast to **every** station (not per-recipient).

| Field | Type | Notes |
|---|---|---|
| `Id` | long PK | Auto-increment |
| `Type` | string | `INGREDIENT_LOCK` or `INGREDIENT_UNLOCK` (`KitchenNotificationType.cs`) |
| `Title` | string | Localized title |
| `Body` | string | Localized body |
| `RefItemId` | int? | Soft ref to the ingredient Item (NO FK) |
| `CreatedByKitchenStationId` | int? | Station that triggered it |
| `CreatedByStaffId` | int | Staff who triggered it |
| `CreatedAt` | datetime2(3) | |

**Emission:** `LockIngredient` / `UnlockIngredient` handlers create one row per lock/unlock.

**Read cursor — `KitchenNotificationReadState`** (`KitchenNotificationReadState.cs`): `StaffAccountId` (PK) + `LastReadNotificationId` + `UpdatedAt`. Unread count = `KitchenNotification` rows with `Id > LastReadNotificationId`. Note this cursor is per-**staff** only (no counter dimension, unlike FOH's `NotificationReadState`).

**Endpoints** (all gated `kds:view`):
| Method | Route | Handler |
|---|---|---|
| `GET` | `api/kitchen/notifications` | `GetKitchenNotifications` |
| `GET` | `api/kitchen/notifications/unread-count` | `GetUnreadKitchenNotificationCount` |
| `POST` | `api/kitchen/notifications/mark-read` | `MarkKitchenNotificationsRead` |

---

## 12. FE Implementation

### 12.1 Pages

| Component | Path | Purpose |
|---|---|---|
| `KitchenLayout.tsx` | `src/layouts/KitchenLayout.tsx` | Full-screen layout: bootstraps station session, loads station data, validates cash drawer session |
| `KitchenPage.tsx` | `src/pages/KitchenPage/KitchenPage.tsx` | Main orchestrator: screen toggle (KDS vs Lock), poll queue every 2s via KITCHEN version sync |
| `KdsBoard.tsx` | `src/pages/KitchenPage/KdsBoard.tsx` | KDS dashboard: order cards grouped by area, filter tabs (all/pending/processing/late), expand/collapse, ingredient panel sidebar |
| `MenuLockBoard.tsx` | `src/pages/KitchenPage/MenuLockBoard.tsx` | Item lock screen: area tabs, category tree, item grid with lock state, lock/unlock confirm modal |
| `ProcessReturnModal.tsx` | `src/pages/KitchenPage/ProcessReturnModal.tsx` | Return form: restock toggle, note textarea |
| `LockMenuConfirmModal.tsx` | `src/pages/KitchenPage/LockMenuConfirmModal.tsx` | Lock confirm dialog: scope radio (current area vs all serving areas) |

### 12.2 KdsBoard States

- **Loading:** "Đang tải hàng đợi bếp..." spinner on initial load
- **No station:** "Chưa chọn bếp. Vui lòng đăng xuất và đăng nhập lại module Bếp."
- **Empty:** "Không có order nào" when filtered orders list is empty
- **Error:** Red error banner on KitchenHeader when load fails
- **Late (BE-authoritative since 2026-07-27):** Red card border + red "Trễ món" order badge from `KitchenOrder.IsLate` (rollup = any child late), **plus** a per-item red "Trễ" chip from `KitchenItem.IsLate` next to the dish name — so the cook sees exactly which dish is late, not just the order. The old FE recompute (hardcoded `LATE_MINUTES = 30` + the orange "warning" gradient + progress bar) was removed; late is now binary (trễ / không-trễ), matching Cashier/Order semantics. `isLate` is threaded through the DTO in `kitchenService.ts` (`KitchenQueueItemDto`/`KitchenQueueOrderDto` + mappers). `elapsedMinutes`/"X phút trước" remains display-only (red when late), never a late decision. Badge/chip color `#ba1a1a` matches `OrderDetailTab`.
- **Returned items:** Yellow background + "Trả lại" label + "Xử lý" button
- **Ingredient panel:** 240px right sidebar, searchable, low-stock warnings, divider between relevant and all stocks

### 12.3 FE API Calls

The FE `kitchenService.ts` provides service methods wrapping all KDS endpoints. Key non-Kitchen endpoints called for fallback:

- `GET /api/cashier/tables/{id}/tickets` — fallback queue via cashier API
- `GET /api/cashier/tickets/{id}` — fallback order detail
- `GET /api/sync/versions?scopes=KITCHEN` — version polling every 2s

### 12.4 Version Sync Integration

The FE uses `registerSyncReloader('KITCHEN', loadQueue)` to auto-refresh the KDS display when the KITCHEN domain version changes. After write actions (start-cook, mark-ready, process-return), calls `syncAfterWriteContextual(['KITCHEN'], onRefresh)`.

### 12.5 Station Kind Classification

The utility `kitchenStation.ts` classifies stations by code pattern:
- `'cold'` for codes matching `COLD|LANH|BAR|DRINK|NUOC|BIA`
- `'hot'` otherwise

This classification is used for display/styling differentiation in the FE.

### 12.6 Status Tab Filtering (KdsBoard) (2026-08-10, commit `789a2a8`)

`KdsBoard` renders five status filter tabs at the top of the board: **Tất cả** (all), **Chưa làm** (pending), **Đang làm** (processing), **Sẵn sàng** (ready), **Hàng trễ** (late). The tab type is `StatusFilter = 'all' | 'pending' | 'processing' | 'ready' | 'late'` (`KdsBoard.tsx:41`).

- **Per-item filtering:** `itemMatchesFilter(item, filter)` (`KdsBoard.tsx:196`) checks each `KitchenQueueItemDto` against the active tab. Return lines (`isReturn`) always pass (they need the "Xử lý" button regardless of tab). The `late` tab matches `item.isLate` (BE flag, not elapsed time).
- **Block-level filtering:** `filterBlocksByStatus(blocks, filter)` (`KdsBoard.tsx:210`) strips individual items from display blocks. For set groups, if no component matches the tab, the entire set block is removed.
- **Order-level filtering:** `applyItemFilter(flat, filter)` (`KdsBoard.tsx:257`) drops orders that have zero blocks after filtering.
- **Badge counts:** `computeFilterCounts(orders)` (`KdsBoard.tsx:67`) counts **dishes** (not orders) per tab, so the cook sees exactly how many dishes are pending/processing/ready/late. "Tất cả" counts orders (cards).
- **Empty-state redirect:** when the active tab has zero items, `getFilterEmptySuggestion` offers to switch to the nearest non-empty tab.
- **Cook-suggestion interaction:** clicking a cook-suggestion chip (`CookSuggestionStrip`) calls `expandOrder`, which auto-switches to "Tất cả" if the target dish is hidden by the current tab.

**Source:** `KdsBoard.tsx:41,67-71,93-102,196-221,257-262,992-997`

### 12.7 AI Lock Suggestions on Menu-Lock Board (2026-08-14, commit `f30d21a`)

The `LockSuggestionPanel` component renders inside the `MenuLockBoard` (the F5 item-lock screen), not as a separate tab. Rationale: the menu-lock board IS the action surface for lock suggestions — approving a suggestion locks items right there, so the user sees the result immediately.

**Behavior:**
- Fetches `getPendingLockSuggestions()` from `kitchenService.ts` and registers its own `KITCHEN` sync reloader.
- Displays a banner when a pending suggestion exists: "Ngừng bán món do thiếu nguyên liệu" — clicking opens a modal for review.
- In the modal, items are sorted by `valueDensity` (revenue per unit of scarce ingredient). Each item shows:
  - Checkbox (pre-ticked per the pipeline's final recommendation)
  - Item name + value density + projected consumption
  - AI badge (see §12.8)
  - AI reason text (`aiReason`) — 1-2 sentence Vietnamese explanation written for cooks, not technicians
- Staff can override per-item (tick/untick), then **Approve** or **Reject** the entire suggestion.
- `canReview` prop gates the action buttons (requires appropriate permission).

**Source:** `LockSuggestionPanel.tsx`, `kitchenService.ts` (`getPendingLockSuggestions`, `approveLockSuggestion`, `rejectLockSuggestion`)

### 12.8 AI Badge Explanation (2026-08-14, commit `7f05c2f`)

Each item in the lock-suggestion modal shows an **AI badge** indicating the LLM's verdict:

| Badge | Condition | Meaning |
|---|---|---|
| **"AI ưu tiên khóa món này"** (amber bg) | `inLlmRecommendation = true` | The AI recommends locking this item — it competes for a scarce ingredient but has low value density |
| **"AI không ưu tiên khóa món này"** (green bg) | `inLlmRecommendation = false` | The AI recommends keeping this item selling — high value density relative to ingredient consumption |

When `inOrRecommendation !== inLlmRecommendation` (the AI overrode the baseline OR ranking), the badge is shown to highlight the divergence. The badge is purely informational — the staff's checkbox is the final decision.

Below the badge, `aiReason` (from `LockSuggestionItem.AiReason`, `LockSuggestionItem.cs:47`) shows a 1-2 sentence Vietnamese justification written in kitchen-friendly language (no technical jargon — see `LockSuggestionAdvisor.cs:347-356` for the prompt rules). This field is `null` when the LLM call was unavailable.

A collapsible **"Xem lập luận đầy đủ của AI"** section at the bottom of the modal shows `suggestion.llmReasoning` — the full chain-of-thought audit trail.

**Source:** `LockSuggestionPanel.tsx:162-225`, `LockSuggestionItem.cs:47`, `LockSuggestionAdvisor.cs:347-372`

### 12.9 AI Lock Suggestion Reasons for Cooks (BE, 2026-08-14, commit `8e69ef1`)

The `LockSuggestionAdvisor` (Azure OpenAI advisor, `src/Rpom.Infrastructure/Ai/LockSuggestionAdvisor.cs`) generates per-item `reason` strings as part of the LLM response JSON. These are stored in `LockSuggestionItem.AiReason` and surfaced on the kitchen screen.

**Prompt rules for cook-facing reasons** (`LockSuggestionAdvisor.cs:347-356`):
- Written in Vietnamese, 1-2 sentences, explaining the **trade-off** to the cook (e.g. "Món này bán chạy nhưng hao nguyên liệu gấp 3 món khác — nên tạm ngưng để dành cho món lợi hơn").
- **Must NOT** use internal jargon: `valueDensity`, `itemId`, `materialId`, `ingredientId`, `OR`, `knapsack`, `projectedGain`, `usableQty`, `requiredQty`, `shortfall`, `keep=true/false`.
- Must NOT mention system internals (rules, algorithms, tools).
- Must NOT use vague phrases like "khuyên bạn" without concrete justification.
- The full `reasoning` field (audit trail) retains tool-call evidence and technical detail — it is NOT displayed by default.

**JSON shape returned by the LLM:**
```json
{
  "itemsToLock": [ { "itemId": 1, "keep": true, "reason": "1-2 câu tiếng Việt cho đầu bếp" } ],
  "addedItems": [ { "itemId": 9, "reason": "1-2 câu tiếng Việt cho đầu bếp" } ]
}
```

**Source:** `LockSuggestionAdvisor.cs:341-372`, `LockSuggestionItem.cs:47`

---

## 13. Error Codes Summary

### 13.1 KitchenStationErrors

| Code | Meaning |
|---|---|
| `KitchenStation.NotFound` | Station not found |
| `KitchenStation.NotSelected` | Session has no station |
| `KitchenStation.CodeDuplicate` | Code already exists |
| `KitchenStation.InUse` | Item references this station |

### 13.2 OrderItemErrors

| Code | Meaning |
|---|---|
| `OrderItem.NotFound` | Item not found |
| `OrderItem.NotPending` | Expected PENDING status |
| `OrderItem.NotProcessing` | Expected PROCESSING status |
| `OrderItem.NotReady` | Expected READY status |
| `OrderItem.WrongTicket` | Item does not belong to this ticket |
| `OrderItem.WrongStation` | Item not assigned to current station |
| `OrderItem.NotRefundable` | Cannot refund, use Cancel instead |
| `OrderItem.CannotRefundRefund` | Cannot return a return line |
| `OrderItem.RefundQuantityExceeded` | Return qty exceeds remaining |
| `OrderItem.NotReturnLine` | Not a refund line |
| `OrderItem.ReturnNotActionable` | Return line already processed |
| `OrderItem.SetUseComponent` | Set menu must be operated by component |
| `OrderItem.ReturnIngredientInvalid` | Invalid ingredient for this item |
| `OrderItem.ReturnQuantityExceedsBom` | Return qty exceeds BOM × qty |
| `OrderItem.ReturnQuantityInvalid` | Return qty must be > 0 |
| `OrderItem.ReturnNotSetMenu` | Components submitted for non-set item |
| `OrderItem.ReturnIsSetMenu` | Set menu must be returned by component |
| `OrderItem.ReturnComponentsIncomplete` | Missing station components in return request |
| `OrderItem.CannotCookReturn` | Cannot start-cook a return line |

---

## 14. Source Files Reference

### 14.1 Domain Entities
- `src/Rpom.Domain/Operations/KitchenStation.cs`
- `src/Rpom.Domain/Operations/KitchenStationErrors.cs`
- `src/Rpom.Domain/Operations/KitchenOrderPin.cs`
- `src/Rpom.Domain/Operations/IngredientLock.cs`
- `src/Rpom.Domain/Operations/ItemAreaLock.cs`
- `src/Rpom.Domain/Operations/StaffNotification.cs`
- `src/Rpom.Domain/Operations/NotificationReadState.cs`
- `src/Rpom.Domain/Operations/StaffNotificationType.cs`
- `src/Rpom.Domain/Menu/Item.cs`
- `src/Rpom.Domain/Sales/OrderItem.cs`
- `src/Rpom.Domain/Sales/OrderItemDetail.cs`
- `src/Rpom.Domain/Sales/OrderItemStatus.cs`
- `src/Rpom.Domain/Sales/OrderItemErrors.cs`
- `src/Rpom.Domain/Sales/Order.cs`
- `src/Rpom.Domain/Sales/OrderStatus.cs`

### 14.2 Application Handlers
- `src/Rpom.Application/Kitchen/StartCookOrderItem/StartCookOrderItem.cs`
- `src/Rpom.Application/Kitchen/MarkReadyOrderItem/MarkReadyOrderItem.cs`
- `src/Rpom.Application/Kitchen/StartCookComponent/StartCookComponent.cs`
- `src/Rpom.Application/Kitchen/MarkReadyComponent/MarkReadyComponent.cs`
- `src/Rpom.Application/Kitchen/GetKitchenOrders/GetKitchenOrders.cs`
- `src/Rpom.Application/Kitchen/GetKitchenOrderHistory/GetKitchenOrderHistory.cs`
- `src/Rpom.Application/Kitchen/GetKitchenMenu/GetKitchenMenu.cs`
- `src/Rpom.Application/Kitchen/GetKitchenAreas/GetKitchenAreas.cs`
- `src/Rpom.Application/Kitchen/GetIngredients/GetIngredients.cs`
- `src/Rpom.Application/Kitchen/GetIngredientLocks/GetIngredientLocks.cs`
- `src/Rpom.Application/Kitchen/GetReturnIngredients/GetReturnIngredients.cs`
- `src/Rpom.Application/Kitchen/LockItemArea/LockItemArea.cs`
- `src/Rpom.Application/Kitchen/UnlockItemArea/UnlockItemArea.cs`
- `src/Rpom.Application/Kitchen/LockIngredient/LockIngredient.cs`
- `src/Rpom.Application/Kitchen/UnlockIngredient/UnlockIngredient.cs`
- `src/Rpom.Application/Kitchen/PinKitchenOrder/PinKitchenOrder.cs`
- `src/Rpom.Application/Kitchen/UnpinKitchenOrder/UnpinKitchenOrder.cs`
- `src/Rpom.Application/Kitchen/ProcessReturnItem/ProcessReturnItem.cs`
- `src/Rpom.Application/Kitchen/ItemAreaLockSupport.cs`
- `src/Rpom.Application/Kitchen/SetComponentRollup.cs`
- `src/Rpom.Application/KitchenStations/` (CRUD handlers)
- `src/Rpom.Application/Cashier/MarkDoneOrderItem/MarkDoneOrderItem.cs`
- `src/Rpom.Application/Cashier/CancelOrderItem/CancelOrderItem.cs`
- `src/Rpom.Application/Cashier/OrderRollup.cs`
- `src/Rpom.Application/Access/SelectKitchenStation/SelectKitchenStation.cs`

### 14.3 Endpoints
- `src/Rpom.Api/Endpoints/Kitchen/` (all 19 endpoint files)
- `src/Rpom.Api/Endpoints/Erp/KitchenStations/` (5 CRUD endpoint files)
- `src/Rpom.Api/Endpoints/Cashier/Tickets/MarkDoneOrderItemEndpoint.cs`
- `src/Rpom.Api/Endpoints/Cashier/Tickets/CancelOrderItemEndpoint.cs`
- `src/Rpom.Api/Endpoints/Cashier/Tickets/StartCookOrderItemEndpoint.cs` (COMMENTED OUT)
- `src/Rpom.Api/Endpoints/Cashier/Tickets/MarkReadyOrderItemEndpoint.cs` (COMMENTED OUT)
- `src/Rpom.Api/Endpoints/System/Auth/SelectKitchenStationEndpoint.cs`
- `src/Rpom.Api/Endpoints/System/Lookups/GetKitchenStationsEndpoint.cs`

### 14.4 Configuration
- `src/Rpom.Application/Configuration/ConfigCodes.cs` (key `kitchen.late_threshold_minutes`)
- `src/Rpom.Application/Abstraction/Versioning/VersionScopes.cs` (scope `KITCHEN`)

### 14.5 FE Pages & Components
- `src/pages/KitchenPage/KitchenPage.tsx`
- `src/pages/KitchenPage/KdsBoard.tsx`
- `src/pages/KitchenPage/MenuLockBoard.tsx`
- `src/pages/KitchenPage/KitchenHeader.tsx`
- `src/pages/KitchenPage/ProcessReturnModal.tsx`
- `src/pages/KitchenPage/LockMenuConfirmModal.tsx`
- `src/layouts/KitchenLayout.tsx`
- `src/services/kitchenService.ts`
- `src/types/kitchen.types.ts`
- `src/utils/kitchenStationContext.ts`
- `src/utils/kitchenStation.ts`
- `src/utils/kitchenCounterContext.ts`

---

## 15. Cook Suggestion (ATC) — Advisory "Cook Next"

**Status:** Implemented (2026-07-20, branch `feature/kds-atc-cook-suggestion`).
**Design docs:** `docs/06-design-history/specs/2026-07-18-kds-cook-sequencing-research.md` (algorithm comparison), `docs/06-design-history/specs/2026-07-20-kds-atc-cook-suggestion-spec.md` (concept + spec).

### 15.1 Purpose & design stance

The KDS board orders dishes **FIFO by `SentAt`**, with two manual human overrides (Pin, Rush). It offers no guidance on which dish to cook next. This feature adds an **advisory** ranked list computed from historical operating data.

**It is strictly additive.** The board, its two-tier sorting (`GetKitchenOrders.cs:138-148` on BE; `compareKitchenQueueOrders` and `buildOrderDisplayBlocks` on FE) and the whole cook lifecycle are **unchanged** — the FE branch for this feature is 123 insertions and **0 deletions**. The chef still presses Start Cook; the system only suggests. This also keeps the untouched FIFO board usable as an A/B baseline.

### 15.2 Algorithm — ATC (Apparent Tardiness Cost)

Each kitchen station is modelled as a single-machine scheduling problem; each PENDING dish is a job. Priority index (highest is cooked first):

```
Index_j(t) = ( w_j / p_j ) · exp( − max( d_j − p_j − t , 0 ) / ( K · p̄ ) )
```

| Symbol | Meaning | Source |
|---|---|---|
| `p` | estimated cook time (min) | median historical `ReadyAt − StartCookAt` per `ItemId` |
| `d` | due time | `SentAt + Item.PrepMinutes` |
| `t` | now | `IDateTimeProvider.UtcNow` |
| `w` | weight | fixed at `1` in v1 (rush/pin are ordering overrides, not weights) |
| `K` | lookahead | config `kitchen.atc.k` (low → EDD-like, high → SPT-like) |
| `p̄` | mean `p` of the current queue | computed per request |

The rule self-switches: with plenty of slack it behaves like SPT (clear quick dishes), near/past due like EDD (rescue late dishes). Unlike pure EDD it will not sink the whole queue into one already-doomed slow dish.

### 15.3 Candidate selection

Same filters as `GetKitchenOrders`, restricted to actionable work:
- `OrderItem` and `OrderItemDetail` rows with `KitchenStationId == currentStaff.KitchenStationId`
- `Status == PENDING`, order `SENT`/`PROCESSING`, ticket `OPEN`
- **Refund lines excluded** (`OriginalOrderItemId != null`) — a refund is not cooked
- Set-menu components take the **parent's** `SentAt` and `IsRushed`, but their **own** `IsLate` and their own item's `PrepMinutes`; quantity is `component.Quantity × parent.Quantity` (consistent with `GetKitchenOrders.cs:110`)

Ordering: `IsRushed` desc → `IsPinned` desc → `Index` desc → `SentAt` asc (deterministic tie-break).

### 15.4 Cook-time estimator

`ICookTimeEstimator.GetMedianMinutesAsync(itemIds, ct)` (batched, avoids N+1). Fallback chain, always clamped to ≥ 1 minute:

1. median of historical samples, if `>= kitchen.atc.estimator.min_samples`
2. else `Item.PrepMinutes`
3. else `kitchen.late_threshold_minutes` — the **single** system-wide fallback, shared with the late-detection job (`MarkLateOrderItems.cs`). (Both features use `Item.PrepMinutes` per-item first; the config is only the last-resort constant for an item that has none. Unified 2026-07-24 so the strip and the board can never disagree about lateness — the earlier `kitchen.atc.default_prep_minutes` was dropped.)

Samples pool `ReadyAt − StartCookAt` from **both** `OrderItems` and `OrderItemDetails` within `window_days`, **excluding refund/return lines** (`OriginalOrderItemId != null`) so a returned dish can't skew the median. Non-positive durations and anything above `outlier_cap_minutes` are discarded (guards against a forgotten Mark Ready). `window_days` is clamped to `[1, 90]` — a negative value would push the cutoff into the future (silently learning nothing) and a huge one would load a year of rows. The whole sample map is cached with a TTL because the KDS polls every ~2s; the TTL is clamped to ≥ 1 minute so an operator entering `0` cannot crash the endpoint.

### 15.5 API

| Method | Route | Permission | Handler |
|---|---|---|---|
| `GET` | `/api/kitchen/cook-suggestions` | `kds:view` | `GetCookSuggestions` |

Read-only: no writes, no `AuditLog`, **no version-scope bump**. Station is taken from the JWT claim, never from the request. Returns `(KitchenStationId, KitchenStationName, Suggestion[])`; each `Suggestion` carries `Rank` (1-based), identity (`Id`, `IsSetComponent`, `ParentOrderItemId`, `OrderId` for board navigation), display fields, `EstCookMinutes`, `DueInMinutes` (negative = past due), `Score`, `IsRushed`, `IsLate`, `IsPinned`, and `Reasons`.

`Reasons` are **display-only badges** and never affect ranking: `RUSHED`, `PINNED`, `LATE` (`IsLate` or past due), `NEAR_DUE` (slack ≤ threshold; mutually exclusive with `LATE`, which wins), `QUICK` (`p` ≤ threshold).

**Override precedence (intentional, decided 2026-07-24):** the strip orders `rush → pin → ATC score → SentAt`, i.e. **rush above pin**. This is the OPPOSITE of the board (§10.5: board is `pin → rush`). Deliberate — a rush is an immediate "cook this now" command from the cashier, whereas a pin is a passive follow marker. `PINNED`/`RUSHED` badges surface both so a low-score item at rank 1 explains itself. Because both are hard ordering overrides, a pinned or rushed dish can outrank a higher-`Score` dish; the badge is how the cook sees why.

### 15.6 Configuration

| Code | Default | Meaning |
|---|---|---|
| `kitchen.atc.enabled` | `true` | Feature flag — off returns an empty list, strip disappears |
| `kitchen.atc.k` | `2.0` | ATC lookahead K |
| `kitchen.atc.top_n` | `5` | Max suggestions returned |
| `kitchen.atc.estimator.min_samples` | `5` | Min samples before median is trusted |
| `kitchen.atc.estimator.window_days` | `30` | History window |
| `kitchen.atc.estimator.outlier_cap_minutes` | `240` | Discard samples above this |
| `kitchen.atc.estimator.refresh_minutes` | `10` | Estimator cache TTL |
| `kitchen.atc.near_due_minutes` | `5` | `NEAR_DUE` badge threshold (on slack) |
| `kitchen.atc.quick_minutes` | `4` | `QUICK` badge threshold (on `p`) |

Config rows are seeded idempotently at runtime — no EF migration required.

### 15.7 FE

`CookSuggestionStrip.tsx` renders at the top of `KdsBoard`, above the filter tabs. It fetches its own data and registers its own `KITCHEN` sync reloader, so it refreshes on version bump rather than on a separate timer. It renders `null` when there are no suggestions and swallows errors silently — an auxiliary aid must never block the board. Clicking a chip calls `onPick(orderId, ticketId, itemId)`, which invokes `expandOrder(orderId, ticketId, itemId?)` in `KdsBoard.tsx` — additive to `expandedKeys` only (never collapses or reorders). The board then **reveals** the target card if it is off-screen (pages in via `loadMore` until the card mounts, then `scrollIntoView`) and **flashes** the exact clicked item (`focusOrderKey` + `flashItemKey`, `kds-flash` keyframe) so the cook sees precisely which dish the suggestion pointed at.

### 15.8 Deferred (v2)

- **Integrated reorder** — ranking the board cards themselves by a roll-up (max dish score) instead of only suggesting.
- **Batching** — grouping identical `ItemId`s to exploit setup savings; this breaks the ATC assumption that cook time is independent of sequence, so it must model the saving explicitly.
- Station-/daypart-specific `p`; predictive prep; cross-station coursing; soft-weight rush instead of hard override.
- Known deferrals in the estimator: cache stampede on TTL expiry, and the first caller's `CancellationToken` driving the shared rebuild.

### 15.9 Source files

**BE:** `src/Rpom.Application/Kitchen/CookSuggestions/{CookSuggestionScorer,CookTimeEstimation,GetCookSuggestions}.cs`, `src/Rpom.Application/Abstraction/Kitchen/ICookTimeEstimator.cs`, `src/Rpom.Infrastructure/Kitchen/CookTimeEstimator.cs`, `src/Rpom.Api/Endpoints/Kitchen/GetCookSuggestionsEndpoint.cs`
**Tests:** `tests/Rpom.Application.Tests/Kitchen/{CookSuggestionScorerTests,CookTimeEstimationTests,GetCookSuggestionsTests}.cs`
**FE:** `src/pages/KitchenPage/{CookSuggestionStrip.tsx,cookSuggestion.ts}`, `src/services/kitchenService.ts` (`getCookSuggestions`)
