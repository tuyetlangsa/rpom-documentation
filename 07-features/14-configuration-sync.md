# Feature: Configuration & Sync

- **Version:** 1.1
- **Last updated:** 2026-07-29
- **Status:** Backend DONE (full CRUD + bump rules + seeder). Domain Version Sync DONE (6 scopes, polling). **Config UI (NextERP `WinConfig`)** NOT BUILT — subsystem registered with `win: null`; admin changes ConfigValues via API directly or future ERP window. `UpdateConfigValue` does not bump CONFIG scope (known gap). Staff Scheduling config: DONE (entities + tables migrated 2026-07-20).

## 1. Overview

The Configuration & Sync feature provides two capabilities:

- **Configuration**: A flat key-value runtime store (`ConfigValue`) and a per-key rounding precision table (`RoundingConfig`) that let Owner/Manager adjust system behavior without code changes or redeployment.
- **Domain Version Sync**: An aggregate-scope version counter that FE clients poll to detect stale data and trigger re-fetch. This avoids WebSocket infrastructure while still giving near-real-time data currency across all terminals.

Both capabilities are backed by Postgres, seeded idempotently on startup, and guarded by permission-based endpoints.

---

## 2. Data Model

### 2.1 ConfigValue — Flat Key-Value Store

**File**: `src/Rpom.Domain/Configuration/ConfigValue.cs` (lines 1-27)

| Column | Type | Constraints | Description |
|---|---|---|---|
| `Code` | `string` | PK, max 100 | Dot-namespaced key (e.g. `"reservation.pre_buffer_minutes"`) |
| `Value` | `string?` | `text` | Stored as text; NULL = unset (caller uses fallback) |
| `ValueType` | `string` | max 10, required | Render/validation hint: `BOOL` | `TEXT` | `NUMBER` | `TIME` |
| `Description` | `string?` | max 500 | Human-readable purpose |
| `UpdatedAt` | `DateTime` | default `now()` | Timestamp of last edit |
| `UpdatedByStaffAccountId` | `int?` | soft ref, no FK | Last editor; NULL if seeder-set |

**EF Configuration**: `src/Rpom.Infrastructure/Database/Configurations/Configuration/ConfigValueConfiguration.cs` (lines 1-20)
- Table: `config_values`
- PK: `Code` (not auto-generated — `ValueGeneratedNever()`)
- No FK on `UpdatedByStaffAccountId` — soft reference only, same as `AuditLog`

**PK rationale**: String Code as PK eliminates the need for a surrogate ID and makes lookups by code O(1). Since the config catalog is closed (new codes added via code + migration cycle, not ad-hoc), a natural key is safe.

### 2.2 ConfigValueType — Value Type Catalog

**File**: `src/Rpom.Application/Configuration/ConfigValueType.cs` (lines 1-41)

Four types supported:

| Type | FE Widget | Validation |
|---|---|---|
| `TEXT` | Text input | Accepts any string (no format constraint) |
| `NUMBER` | Number input | Parses as invariant decimal (`."` only, rejects comma `,`) |
| `BOOL` | Checkbox / toggle | Parses as `bool.TryParse` |
| `TIME` | Time picker | Parses as `HH:mm` via `TimeOnly.TryParse` |

Null/blank is always valid — means "unset", caller uses fallback.

### 2.3 RoundingConfig — Per-Key Rounding Precision

**File**: `src/Rpom.Domain/Configuration/RoundingConfig.cs` (lines 1-22)

| Column | Type | Constraints | Description |
|---|---|---|---|
| `KeyCode` | `string` | PK, max 50 | Code key (e.g. `"I_ROUNDLINESUBTOTAL"`) |
| `Digits` | `short` | 0-4 | Decimal places (0 = whole VND, 2 = 2 dp) |
| `Description` | `string?` | max 200 | Purpose label |
| `CreatedAt` | `DateTime` | default `now()` | |
| `UpdatedAt` | `DateTime` | default `now()` | |

**EF Configuration**: `src/Rpom.Infrastructure/Database/Configurations/Configuration/RoundingConfigConfiguration.cs` (lines 1-14)

**14 seeded keys** (from `src/Rpom.Application/Abstraction/Pricing/RoundingKeys.cs`, lines 1-39):

| Constant | Key Code | Default Digits | Purpose |
|---|---|---|---|
| `PriceDetail` | `I_ROUNDPRICEDETAIL` | 2 | Item base price display |
| `MenuDisplay` | `I_ROUNDMENUDISPLAY` | 0 | GetMenu display price |
| `LineSubtotal` | `I_ROUNDLINESUBTOTAL` | 2 | Line subtotal (qty x unit price) |
| `LineDiscount` | `I_ROUNDLINEDISCOUNT` | 2 | Line discount amount |
| `LineSc` | `I_ROUNDLINESC` | 2 | Line service charge |
| `LineVatItem` | `I_ROUNDLINEVATITEM` | 0 | VAT on item |
| `LineVatSc` | `I_ROUNDLINEVATSC` | 0 | VAT on service charge |
| `LineTotal` | `I_ROUNDLINETOTAL` | 0 | Line total after all adjustments |
| `TicketSubtotal` | `I_ROUNDTICKETSUBTOTAL` | 2 | Ticket subtotal |
| `TicketDiscount` | `I_ROUNDTICKETDISCOUNT` | 2 | Ticket discount |
| `TicketSc` | `I_ROUNDTICKETSC` | 2 | Ticket service charge |
| `TicketVat` | `I_ROUNDTICKETVAT` | 0 | Ticket VAT |
| `TicketTotal` | `I_ROUNDTICKETTOTAL` | 0 | Ticket grand total |
| `TicketAdjust` | `I_ROUNDTICKETADJUST` | 2 | Rounding adjustment entry |

### 2.4 DomainVersion — Aggregate Version Counter

**File**: `src/Rpom.Domain/Common/DomainVersion.cs` (lines 1-25)

| Column | Type | Constraints | Description |
|---|---|---|---|
| `Scope` | `string` | PK, max 50 | Logical scope key (e.g. `"MENU"`) |
| `Version` | `long` | default 0 | Monotonic counter; +1 on each bump |
| `UpdatedAt` | `DateTime` | default `now()` | Timestamp of last bump |
| `UpdatedBySource` | `string?` | max 100 | Annotation (e.g. `"Item.Create(id=11)"`) |

**EF Configuration**: `src/Rpom.Infrastructure/Database/Configurations/Audit/DomainVersionConfiguration.cs` (lines 1-13)

---

## 3. Scopes Catalog

**File**: `src/Rpom.Application/Abstraction/Versioning/VersionScopes.cs` (lines 1-24)

Six closed scopes in v1:

| Scope | What It Covers | Examples |
|---|---|---|
| `MENU` | Catalog master data | Items, Categories, UOMs, Choices, Set Menus, Kitchen Stations, BOM, UOM conversions |
| `PRICING` | Pricing & discount configuration | Price tables, Price variants, Price entries, Discount policies |
| `FLOOR_PLAN` | Operational state of the restaurant | Areas, Counters, Tables, Tickets, Orders, Reservations, Payments, Locks |
| `KITCHEN` | Kitchen display system state | Order item lifecycle, Components, Pin/unpin orders, Return items |
| `ACCESS` | User & permission management | Staff accounts, Permissions, Page access |
| `CONFIG` | System-wide configuration | Config values, Rounding config, Cancellation reasons, Shifts |

`VersionScopes.IsKnown(scope)` filters out unknown scopes silently — protects against typos and future scope keys leaking into shared FE clients.

---

## 4. Bump Rules — Which Handler Bumps Which Scope

### 4.1 MENU Scope

| Handler | Source Annotation | File |
|---|---|---|
| `CreateItem` | `Item.Create(id={id})` | `Items/CreateItem/CreateItem.cs:177` |
| `UpdateItem` | `Item.Update(id={id})` | `Items/UpdateItem/UpdateItem.cs:189` |
| `DeleteItem` | `Item.Delete(id={id})` | `Items/DeleteItem/DeleteItem.cs:92` |
| `CreateCategory` | `Category.Create(id={id})` | `Categories/CreateCategory/CreateCategory.cs:114` |
| `UpdateCategory` | `Category.Update(id={id})` | `Categories/UpdateCategory/UpdateCategory.cs:138` |
| `DeleteCategory` | `Category.Delete(id={id})` | `Categories/DeleteCategory/DeleteCategory.cs:73` |
| `CreateUom` | `Uom.Create(id={id})` | `Uoms/CreateUom/CreateUom.cs:101` |
| `UpdateUom` | `Uom.Update(id={id})` | `Uoms/UpdateUom/UpdateUom.cs:109` |
| `DeleteUom` | `Uom.Delete(id={id})` | `Uoms/DeleteUom/DeleteUom.cs:80` |
| `CreateUomConversion` | `ItemUomConversion.Create(id={id})` | `Items/CreateUomConversion/CreateUomConversion.cs:110` |
| `UpdateUomConversion` | `ItemUomConversion.Update(id={id})` | `Items/UpdateUomConversion/UpdateUomConversion.cs:121` |
| `DeleteUomConversion` | `ItemUomConversion.Delete(id={id})` | `Items/DeleteUomConversion/DeleteUomConversion.cs:61` |
| `CreateBomLine` | `BomLine.Create(id={id})` | `Items/CreateBomLine/CreateBomLine.cs:145` |
| `UpdateBomLine` | `BomLine.Update(id={id})` | `Items/UpdateBomLine/UpdateBomLine.cs:96` |
| `DeleteBomLine` | `BomLine.Delete(id={id})` | `Items/DeleteBomLine/DeleteBomLine.cs:61` |
| `CreateChoiceCategory` | `ChoiceCategory.Create(id={id})` | `ChoiceCategories/CreateChoiceCategory/CreateChoiceCategory.cs:103` |
| `UpdateChoiceCategory` | `ChoiceCategory.Update(id={id})` | `ChoiceCategories/UpdateChoiceCategory/UpdateChoiceCategory.cs:107` |
| `DeleteChoiceCategory` | `ChoiceCategory.Delete(id={id})` | `ChoiceCategories/DeleteChoiceCategory/DeleteChoiceCategory.cs:70` |
| `SetModifiers` | `SetModifiers.Update(categoryId={id})` | `ChoiceCategories/SetModifiers/SetModifiers.cs:198` |
| `UpsertSetMenu` | `SetMenu.Upsert(itemId={id})` | `SetMenus/UpsertSetMenu/UpsertSetMenu.cs:170` |
| `DeleteSetMenu` | `SetMenu.Delete(itemId={id})` | `SetMenus/DeleteSetMenu/DeleteSetMenu.cs:63` |
| `CreateKitchenStation` | `KitchenStation.Create(id={id})` | `KitchenStations/CreateKitchenStation/CreateKitchenStation.cs:104` |
| `UpdateKitchenStation` | `KitchenStation.Update(id={id})` | `KitchenStations/UpdateKitchenStation/UpdateKitchenStation.cs:106` |
| `DeleteKitchenStation` | `KitchenStation.Delete(id={id})` | `KitchenStations/DeleteKitchenStation/DeleteKitchenStation.cs:70` |
| `SetAreaMenuCategories` | `AreaMenuCategory.Set(areaId={id})` | `Areas/SetAreaMenuCategories/SetAreaMenuCategories.cs:117` |
| `LockIngredient` | `IngredientLock.Lock(id={itemId})` | `Kitchen/LockIngredient/LockIngredient.cs:127` |
| `UnlockIngredient` | `IngredientLock.Unlock(id={itemId})` | `Kitchen/UnlockIngredient/UnlockIngredient.cs:98` |
| `LockItemArea` | `ItemAreaLock.Lock(id={itemId})` | `Kitchen/LockItemArea/LockItemArea.cs:105` |
| `UnlockItemArea` | `ItemAreaLock.Unlock(id={itemId})` | `Kitchen/UnlockItemArea/UnlockItemArea.cs:82` |
| `CreateStockMovement` | `StockMovement.Create(id={itemId})` | `Inventory/CreateStockMovement/CreateStockMovement.cs:114` |

### 4.2 PRICING Scope

| Handler | Source Annotation | File |
|---|---|---|
| `CreatePriceTable` | `PriceTable.Create(id={id})` | `PriceTables/CreatePriceTable/CreatePriceTable.cs:98` |
| `UpdatePriceTable` | `PriceTable.Update(id={id})` | `PriceTables/UpdatePriceTable/UpdatePriceTable.cs:103` |
| `DeletePriceTable` | `PriceTable.Delete(id={id})` | `PriceTables/DeletePriceTable/DeletePriceTable.cs:67` |
| `CreatePriceVariant` | `PriceVariant.Create(id={id})` | `PriceVariants/CreatePriceVariant/CreatePriceVariant.cs:172` |
| `UpdatePriceVariant` | `PriceVariant.Update(id={id})` | `PriceVariants/UpdatePriceVariant/UpdatePriceVariant.cs:185` |
| `DeletePriceVariant` | `PriceVariant.Delete(id={id})` | `PriceVariants/DeletePriceVariant/DeletePriceVariant.cs:75` |
| `UpsertPriceEntries` | `PriceEntry.Upsert(tableId={id})` | `PriceEntries/UpsertPriceEntries/UpsertPriceEntries.cs:147` |
| `CreateDiscountPolicy` | `DiscountPolicy.Create(id={id})` | `DiscountPolicies/CreateDiscountPolicy/CreateDiscountPolicy.cs:154` |
| `UpdateDiscountPolicy` | `DiscountPolicy.Update(id={id})` | `DiscountPolicies/UpdateDiscountPolicy/UpdateDiscountPolicy.cs:165` |
| `DeleteDiscountPolicy` | `DiscountPolicy.Delete(id={id})` | `DiscountPolicies/DeleteDiscountPolicy/DeleteDiscountPolicy.cs:70` |
| `ApplyDiscountPolicy` | `Discount.Apply(ticketId={id})` | `Cashier/ApplyDiscountPolicy/ApplyDiscountPolicy.cs:130` |
| `RemoveDiscount` | `Discount.Remove(ticketId={id})` | `Cashier/RemoveDiscount/RemoveDiscount.cs:97` |
| `SendOrder` | `Discount.AutoApply(ticketId={id})` | `Cashier/SendOrder/SendOrder.cs:283` |
| `CreateCashPayment` | `Payment.CreateCashPayment(id={id})` | `Payments/CreateCashPayment/CreateCashPayment.cs:210` |
| `CreateQrPayment` | `Payment.CreateQR(id={id})` | `Payments/CreateQrPayment/CreateQrPayment.cs:200` |
| `DeleteCashPayment` | `Payment.DeleteCashPayment(id={id})` | `Payments/DeleteCashPayment/DeleteCashPayment.cs:106` |
| `CancelPendingPayment` | `Payment.CancelPendingPayment(id={id})` | `Payments/CancelPendingPayment/CancelPendingPayment.cs:78` |
| `HandleSePayWebhook` | `Payment.HandleSePayWebhook(id={id})` | `Payments/HandleSePayWebhook/HandleSePayWebhook.cs:166` |
| `MergeTicket` | `Ticket.Merge(src={id},dest={id})` | `Cashier/MergeTicket/MergeTicket.cs:326` |
| `SplitTicket` | `Ticket.Split(src={id},dest={id})` | `Cashier/SplitTicket/SplitTicket.cs:360` |

### 4.3 FLOOR_PLAN Scope

| Handler | Scope Annotation |
|---|---|
| `CreateArea`, `UpdateArea`, `DeleteArea` | `Area.*` |
| `CreateCounter`, `UpdateCounter`, `DeleteCounter` | `Counter.*` |
| `CreateTable`, `UpdateTable`, `DeleteTable`, `BatchCreateTables` | `Table.*` |
| `OpenTicket`, `CloseTicket`, `CancelTicket` | `Ticket.*` |
| `MergeTicket`, `SplitTicket`, `TransferTable` | `Ticket.*` |
| `AddCartItem`, `RemoveCartItem`, `UpdateCartItem` | `Cart.*` |
| `SendOrder` | `Order.Send(ticketId={id})` |
| `CancelOrderItem` | `CancelItem(ticketId={id})` |
| `MarkDoneOrderItem`, `MarkReadyOrderItem`, `StartCookOrderItem` (cashier) | `MarkDone/MarkReady/StartCook(ticketId={id})` |
| `MarkDoneOrderItem`, `MarkReadyOrderItem`, `StartCookOrderItem` (kitchen) | `MarkDone/MarkReady/StartCook(station={id})` |
| `MarkDoneComponent`, `MarkReadyComponent`, `StartCookComponent` | `*Component(station={id})` |
| `CreateReservation`, `SeatReservation`, `CancelReservation` | `Reservation.*` |
| `AddRefundLine` | `Refund.AddLine(ticketId={id})` |
| `CreateCashPayment`, `CreateQrPayment`, `DeleteCashPayment`, `CancelPendingPayment`, `HandleSePayWebhook` | `Payment.*` |
| `AcquireTableLock`, `ReleaseTableLock` | `TableLock.*` |
| `LockIngredient`, `UnlockIngredient`, `LockItemArea`, `UnlockItemArea` | `*Lock.*` |
| `ProcessReturnItem` | `Return.Process(orderItemId={id})` |
| `PollCustomerDisplayState` (QR expired) | `CustomerDisplay.QrExpired` |
| `PinKitchenOrder` | `PinKitchenOrder(station={id},order={id})` |

### 4.4 KITCHEN Scope

| Handler | Source Annotation |
|---|---|
| `StartCookOrderItem` (cashier) | `StartCook(ticketId={id})` |
| `StartCookOrderItem` (kitchen) | `StartCook(station={id})` |
| `MarkReadyOrderItem` (cashier) | `MarkReady(ticketId={id})` |
| `MarkReadyOrderItem` (kitchen) | `MarkReady(station={id})` |
| `MarkDoneOrderItem` (cashier) | `MarkDone(ticketId={id})` |
| `MarkDoneOrderItem` (kitchen) | `MarkDone(station={id})` |
| `StartCookComponent`, `MarkReadyComponent`, `MarkDoneComponent` | `*Component(station={id})` |
| `CancelOrderItem` | `CancelItem(ticketId={id})` |
| `SendOrder` | `Order.Send(ticketId={id})` |
| `CloseTicket` | `Ticket.Close(id={id})` |
| `MergeTicket`, `SplitTicket` | `Ticket.*` |
| `PinKitchenOrder` | `PinKitchenOrder(station={id},order={id})` |
| `UnpinKitchenOrder` | `UnpinKitchenOrder(station={id},order={id})` |
| `ProcessReturnItem` | `Return.Process(orderItemId={id})` |

### 4.5 ACCESS Scope

| Handler | Source Annotation | File |
|---|---|---|
| `CreateStaffAccount` | `StaffAccount.Create(id={id})` | `Access/CreateStaffAccount/CreateStaffAccount.cs:96` |
| `UpdateStaffAccount` | `StaffAccount.Update(id={id})` | `Access/UpdateStaffAccount/UpdateStaffAccount.cs:89` |
| `SetStaffPermissions` | `StaffPermission.Set(accountId={id})` | `Access/SetStaffPermissions/SetStaffPermissions.cs:96` |
| `SetStaffPageAccess` | `StaffPageAccess.Set(accountId={id})` | `Access/SetStaffPageAccess/SetStaffPageAccess.cs:97` |

### 4.6 CONFIG Scope

| Handler | Source Annotation | File |
|---|---|---|
| `UpdateConfigValue` | (not bumped in current code — handled via handler-specific logic) | `Configuration/UpdateConfigValue/UpdateConfigValue.cs` |
| `UpdateRoundingConfig` | `RoundingConfig.Update({keyCode})` | `Configuration/UpdateRoundingConfig/UpdateRoundingConfig.cs:48` |
| `CreateCancellationReason` | `CancellationReason.Create(id={id})` | `CancellationReasons/CreateCancellationReason/CreateCancellationReason.cs:100` |
| `UpdateCancellationReason` | `CancellationReason.Update(id={id})` | `CancellationReasons/UpdateCancellationReason/UpdateCancellationReason.cs:102` |
| `DeleteCancellationReason` | `CancellationReason.Delete(id={id})` | `CancellationReasons/DeleteCancellationReason/DeleteCancellationReason.cs:76` |
| `CreateShift` | `Shift.Create(id={id})` | `Shifts/CreateShift/CreateShift.cs:110` |
| `UpdateShift` | `Shift.Update(id={id})` | `Shifts/UpdateShift/UpdateShift.cs:112` |
| `DeleteShift` | `Shift.Delete(id={id})` | `Shifts/DeleteShift/DeleteShift.cs:76` |

---

## 5. API Endpoints

### 5.1 ConfigValue Endpoints

#### GET `api/configs`

- **File**: `src/Rpom.Api/Endpoints/System/Configurations/GetConfigValuesEndpoint.cs` (lines 1-22)
- **Authorization**: `Permissions.ConfigView`
- **Response**: `ApiResult<IReadOnlyList<ConfigValueItem>>`
- **Description**: Lists all config values ordered by Code.
- **Request**: None (no query params, no body).
- **Handler**: `GetConfigValues.Handler` — reads all rows ordered by Code, projects to `ConfigValueItem(Code, Value, ValueType, Description, UpdatedAt, UpdatedByStaffAccountId)`.

#### PUT `api/configs/{code}`

- **File**: `src/Rpom.Api/Endpoints/System/Configurations/UpdateConfigValueEndpoint.cs` (lines 1-33)
- **Authorization**: `Permissions.ConfigManage`
- **Request body**: `{ value?: string }`
- **Response**: `ApiResult<UpdateConfigValue.Response(Code, Value, UpdatedAt)>`
- **Errors**: 400 if value invalid for type, 404 if code not found
- **Handler**: `UpdateConfigValue.Handler`:
  1. Validates Code not empty, max 100 chars (FluentValidation)
  2. Looks up existing row; returns `ConfigErrors.NotFound` if missing
  3. Validates value against `ConfigValueType.IsValidValue()`; returns `ConfigErrors.InvalidValueForType` if invalid
  4. Captures old value for audit
  5. Updates `Value`, `UpdatedAt`, `UpdatedByStaffAccountId`
  6. Writes `AuditLog` with summary: `"Config '{code}': '{oldValue}' → '{newValue}'"`
  7. Calls `SaveChangesAsync`
  8. Returns updated response

#### PATCH `api/configs` — batch update

- **File**: `src/Rpom.Api/Endpoints/System/Configurations/BatchUpdateConfigValuesEndpoint.cs:14`
- **Authorization**: `Permissions.ConfigManage`
- **Handler**: `BatchUpdateConfigValues`
- **Why it exists**: the ERP config window saves a whole accordion group at once. Doing that through the single-key `PUT` would fire one request per field and could leave the group half-applied if one failed.

### 5.2 RoundingConfig Endpoints

#### GET `api/rounding-configs`

- **File**: `src/Rpom.Api/Endpoints/System/RoundingConfig/GetRoundingConfigsEndpoint.cs`
- **Authorization**: `Permissions.ConfigView`
- **Handler**: `GetRoundingConfigs` — lists every rounding key with its current precision, so the config UI can render the table without hardcoding the 14 keys.

#### PATCH `api/rounding-configs` — batch update

- **File**: `src/Rpom.Api/Endpoints/System/RoundingConfig/BatchUpdateRoundingConfigsEndpoint.cs:14`
- **Authorization**: `Permissions.UpdateRoundingConfig`
- **Handler**: `BatchUpdateRoundingConfigs` — same rationale as the config batch: rounding keys are edited as a set. Like the single-key update it must invalidate the rounding cache and bump `CONFIG`.

#### PUT `api/rounding-configs/{keyCode}`

- **File**: `src/Rpom.Api/Endpoints/System/RoundingConfig/UpdateRoundingConfigEndpoint.cs` (lines 1-34)
- **Authorization**: `Permissions.UpdateRoundingConfig`
- **Request body**: `{ digits: short }`
- **Response**: `ApiResult<UpdateRoundingConfig.Response(KeyCode, Digits, UpdatedAt)>`
- **Errors**: 400 if digits outside 0-4, 404 if keyCode not found
- **Handler**: `UpdateRoundingConfig.Handler`:
  1. Validates `KeyCode` not empty, max 50 chars; `Digits` between 0-4 (FluentValidation)
  2. Looks up existing row; returns `RoundingConfigErrors.NotFound` if missing
  3. Updates `Digits`, `UpdatedAt`
  4. Calls `SaveChangesAsync`
  5. Invalidates rounding cache via `IRoundingCacheInvalidator.Invalidate()`
  6. Bumps `VersionScopes.Config` with source `"RoundingConfig.Update({keyCode})"`

### 5.3 Sync Version Endpoint

#### GET `api/sync/versions?scopes=MENU,PRICING,...`

- **File**: `src/Rpom.Api/Endpoints/System/Sync/GetVersionsEndpoint.cs` (lines 1-29)
- **Authorization**: Any authenticated user (no specific permission — this is a foundation endpoint)
- **Query**: `scopes` — comma-separated scope names (optional; empty array if omitted)
- **Response**: `ApiResult<GetVersions.Response(Versions: { [scope]: number })>`
- **Handler**: `GetVersions.Handler`:
  1. Filters requested scopes through `VersionScopes.IsKnown()` — unknown scopes are silently dropped
  2. If resulting list is empty, returns empty dictionary
  3. Calls `IVersionService.GetAsync(requested, ct)` which reads from `domain_versions` table
  4. Missing scopes return version 0 (no row yet)

---

## 6. Services

### 6.1 IVersionService / VersionService

**Interface**: `src/Rpom.Application/Abstraction/Versioning/IVersionService.cs` (lines 1-19)

```csharp
public interface IVersionService
{
    Task BumpAsync(string scope, string source, CancellationToken ct);
    Task<IReadOnlyDictionary<string, long>> GetAsync(IReadOnlyList<string> scopes, CancellationToken ct);
}
```

**Implementation**: `src/Rpom.Infrastructure/Versioning/VersionService.cs` (lines 1-49)

**Bump strategy**: Uses a raw SQL `INSERT ... ON CONFLICT DO UPDATE` (Postgres UPSERT):

```sql
INSERT INTO domain_versions (scope, version, updated_at, updated_by_source)
VALUES ({scope}, 1, {now}, {source})
ON CONFLICT (scope) DO UPDATE
  SET version = domain_versions.version + 1,
      updated_at = {now},
      updated_by_source = {source}
```

This is **atomic per-row**: concurrent bumps on the same scope both succeed (Postgres row-level locking on the UPSERT). No explicit transaction needed — single statement.

**Critical rule**: `BumpAsync` MUST be called AFTER `SaveChangesAsync` in command handlers. Calling it before means a rolled-back transaction would bump the version anyway, causing FE clients to re-fetch stale data.

**Get strategy**: Reads rows matching requested scopes, then fills missing scopes with 0. Returned as `IReadOnlyDictionary<string, long>`.

### 6.2 IConfigValueService / ConfigValueService

**Interface**: `src/Rpom.Application/Abstraction/Configuration/IConfigValueService.cs` (lines 1-60)

```csharp
public interface IConfigValueService
{
    Task<string?> GetAsync(string code, CancellationToken ct = default);
    Task<bool> ExistsAsync(string code, CancellationToken ct = default);
    Task<bool> SetAsync(string code, string? value, int? updatedByStaffAccountId, CancellationToken ct = default);
}
```

**Typed accessor extensions** (same file, lines 27-60):
- `GetIntAsync(code, fallback)` — parse as `int`
- `GetDecimalAsync(code, fallback)` — parse as `decimal` with `CultureInfo.InvariantCulture`
- `GetBoolAsync(code, fallback)` — parse as `bool`
- `GetStringAsync(code, fallback)` — fallback only (no parsing)
- `GetTimeAsync(code, fallback)` — parse as `TimeOnly` with `CultureInfo.InvariantCulture`

**Implementation**: `src/Rpom.Infrastructure/Configuration/ConfigValueService.cs` (lines 1-37)

- No cache in v1 — each read goes directly to DB.
- `SetAsync` returns `false` if code doesn't exist; new configs must be added via `ConfigCodes` catalog + seeder + migration cycle.
- Used by reservation logic, kitchen late-threshold checks, printing auto-close, table lock TTL, etc.

### 6.3 IRoundingConfig / RoundingConfigService

**Interface**: `src/Rpom.Application/Abstraction/Pricing/IRoundingConfig.cs` (lines 1-17)

```csharp
public interface IRoundingConfig
{
    int GetDigits(string keyCode);
}

public interface IRoundingCacheInvalidator
{
    void Invalidate();
}
```

**Implementation**: `src/Rpom.Infrastructure/Pricing/RoundingConfigService.cs` (lines 1-34)

- **Cached**: Full key-to-digits map loaded into `IMemoryCache` with 5-minute absolute TTL.
- **Cold start**: First access blocks synchronously loading all 14 rows from DB — acceptable because the map is tiny.
- **Cache invalidation**: `UpdateRoundingConfig` handler calls `Invalidate()` after save, so the next `GetDigits` call re-loads from DB.
- **Fallback chain**: Cache hit → cache, miss → DB → key not seeded → `RoundingKeys.Defaults` → 0.
- Used by `PricingCalculator` in every line recompute to apply the correct rounding precision per calculation step.

---

## 7. Idempotent Seeding

### 7.1 Config Value Seeder

**File**: `src/Rpom.Infrastructure/Database/Seeding/ConfigValueSeeder.cs` (lines 1-101)

- Runs on application startup.
- Checks existing codes via `db.ConfigValues.Select(x => x.Code).ToListAsync()`.
- Only inserts rows whose code is missing — never overwrites edited values.
- Seeds all 19 config codes with defaults (restaurant profile, reservation, kitchen, customer display, printing, table lock, pagination, transfer).

### 7.2 Rounding Config Seeder

**File**: `src/Rpom.Infrastructure/Database/Seeding/RoundingConfigSeeder.cs` (lines 1-38)

- Same idempotent pattern: insert missing keys only.
- Seeds all 14 rounding keys from `RoundingKeys.Defaults` with default digit counts.

### 7.3 Presentation Baseline Seeder

**Files**: `src/Rpom.Infrastructure/Database/Seeding/Presentation/` (catalog + five stages + orchestrator)

Opt-in master-data layer for the capstone presentation database. Unlike the demo seeder it is allowed
in Production, but only when explicitly enabled.

- **Flag**: `Seed:PresentationBaseline` (`SeedOptions.PresentationBaseline`), default `false`.
  `compose.prod.yaml:55` maps `Seed__PresentationBaseline` with a `false` default;
  `scripts/setup-env.sh:44` writes `false` into a new `/etc/rpom/prod.env`.
- **Startup**: `Program.cs` resolves both seed decisions through
  `SeedExecutionPolicy.Resolve(environment, demo, presentation)` before any seeder runs, so
  `Seed:Demo=true` in Production aborts startup instead of leaving a half-built baseline.
  The seeder is resolved from a fresh `AsyncServiceScope`, never the root provider.
- **Contents**: `PresentationSeedCatalog.cs` is the single declarative source — 3 shifts, 13 UOMs,
  3 kitchen stations (`BN`/`BN2`/`BL`), 2 counters × 2 areas, 23 tables, 7 cancellation reasons,
  2 POS terminals (`POS-THU-NGAN-01/02`), 57 sellable items with fixed IDs, price table
  `PT-NIEM-YET`/`PV-NIEM-YET`, auto discounts `GIAM10`/`GIAM100`, materials, BOM lines and
  opening stock. No Ticket/Order/Payment/drawer/invoice rows are ever created.
- **Atomicity**: `PresentationBaselineSeeder` runs preflight outside, then all five stages plus
  postflight inside one transaction guarded by `pg_advisory_xact_lock` — concurrent API instances
  serialize instead of both posting opening stock.
- **Create-or-verify**: existing natural keys are verified field-by-field and never updated; a
  conflict throws naming the offending code/ID. Opening stock is skipped for any item that already
  has a stock movement, so a rerun never tops up or resets balances.
- **Postflight invariants** (`PresentationValidationSeeder.cs`): 23 tables, exactly the 9 ATC IDs
  route to `BN` (checked across *all* items, not just the catalog), 57 priced items, exactly
  `GIAM10` + `GIAM100` auto-applying, and the live-demo objects (`PV-VIP-UUDAI`,
  `Chọn nước dùng kèm`, `UUDAI_VIP5`, `CB_TRUA_VAN_PHONG` set menu) absent.
- **Design/plan**: `docs/superpowers/specs/2026-08-15-production-presentation-baseline-seeding-design.md`,
  `docs/superpowers/plans/2026-08-15-production-presentation-baseline-seeding.md`.

---

## 8. Config Codes Catalog

**File**: `src/Rpom.Application/Configuration/ConfigCodes.cs` (lines 1-48)

All known codes, grouped by domain:

### Restaurant Profile (TEXT)
- `restaurant.name` — restaurant name on bill
- `restaurant.address` — address on bill
- `restaurant.tax_code` — tax code for VAT invoice
- `restaurant.phone` — phone number

### Restaurant Profile (NUMBER)
- `restaurant.vat_default_percent` — default VAT % (10.00)
- `restaurant.service_charge_default_percent` — default service charge % (5.00)

### Reservation Hold Window (NUMBER)
- `reservation.pre_buffer_minutes` — pre-buffer minutes before TargetTime (30)
- `reservation.grace_period_minutes` — grace period minutes after TargetTime (30)
- `reservation.min_advance_minutes` — minimum advance booking (120; 0 = off)

### Kitchen (NUMBER)
- `kitchen.late_threshold_minutes` — **fallback** late threshold in minutes, used only when the dish's `Item.PrepMinutes` is null. `MarkLateOrderItemsJob` (30s) stamps `IsLate` when a PENDING kitchen line's wait from `SentAt` exceeds its per-item `Item.PrepMinutes` (this fallback if null). (15). See KDS §10.

### Kitchen — Cook Suggestion / ATC (see KDS §15.6 for full detail)
- `kitchen.atc.enabled` — master on/off for the advisory cook-next strip (true)
- `kitchen.atc.k` — ATC look-ahead scaling constant K (2.0)
- `kitchen.atc.top_n` — number of suggestions returned (5)
- `kitchen.atc.estimator.min_samples` — min history samples before using median cook time (5)
- `kitchen.atc.estimator.window_days` — history window for cook-time samples, clamped 1–90 (30)
- `kitchen.atc.estimator.outlier_cap_minutes` — cap on a single sample to blunt outliers (60)
- `kitchen.atc.estimator.refresh_minutes` — estimator cache TTL, min 1 (10)
- `kitchen.atc.near_due_minutes` — `NEAR_DUE` badge threshold on slack (5)
- `kitchen.atc.quick_minutes` — `QUICK` badge threshold on estimated cook time `p` (4)

### Customer Display + QR (TEXT)
- `customer_display.idle_media_url` — fallback idle media URL

### Customer Display + QR (NUMBER)
- `payment.qr_ttl_seconds` — QR pending TTL in seconds (900)
- `customer_display.paid_splash_seconds` — paid splash duration (10)
- `device.online_threshold_seconds` — device online threshold (120)

### Printing (NUMBER)
- `printer.copies_default` — default print copies (1)

### Printing (BOOL)
- `print.auto_print_on_close` — CloseTicket also enqueues the KET_THUC print job (true). Renamed 2026-08-07
  from `print.auto_close_after_payment` — the old name was wrong; it gates the print, not a close (nothing
  ever closed a ticket via this flag). The retired row survives as an orphan on existing databases; see
  `07-features/12-printing-devices.md` §6.2.2 for the migration note.
- `pos.auto_close_on_full_payment` — POS closes the ticket automatically once fully paid; read by the FE via
  `GET /api/cashier/pos-settings`, not by the backend (false)

### Table Operation Lock (NUMBER)
- `table.lock_ttl_seconds` — table lock TTL after last heartbeat (60)

### Pagination (NUMBER)
- `pagination.max_page_size` — max records per page (500)

### Transfer Table (BOOL)
- `transfer.use_target_area_service_charge` — use target area's SC when transferring (true)

### E-Invoice / MInvoice (BOOL)
- `einvoice.enabled` — create an e-invoice request when a bill closes (false)
- `einvoice.auto_publish_enabled` — let the worker publish pending requests; independent of the above (false)

### E-Invoice / MInvoice (TEXT)
- `einvoice.minvoice_base_url` — MInvoice host (test tenant) (`https://0106026495-999.minvoice.site`)
- `einvoice.username` — MInvoice API account ("")
- `einvoice.password` — MInvoice API password ("")
- `einvoice.ma_dvcs` — MInvoice business-unit code (`VP`)
- `einvoice.invoice_series` — cash-register invoice series, e.g. `1C25MYY` ("")
- `einvoice.payment_method_name` — default payment method printed on the invoice (`TM/CK`)
- `einvoice.taxlookup_quickmaster_url` — QuickMasterAPI URL for tax-code lookup ("")
- `einvoice.taxlookup_api_key` — auth key to QuickMasterAPI, if required ("")

### E-Invoice / MInvoice (NUMBER)
- `einvoice.publish_delay_minutes` — grace window after bill close before publishing (5)
- `einvoice.max_retry` — worker retries on publish failure (5)
- `einvoice.poll_interval_seconds` — worker scan cycle in seconds (15)

### Email / SMTP (BOOL)
- `email.enabled` — enable outbound email via SMTP (false)
- `email.enable_ssl` — enable SSL/TLS for SMTP (true)

### Email / SMTP (TEXT)
- `email.smtp_host` — SMTP host ("")
- `email.smtp_username` — SMTP username ("")
- `email.smtp_password` — SMTP password ("")
- `email.from_address` — sender address (`no-reply@rpom.local`)
- `email.from_name` — sender display name (`RPOM`)

### Email / SMTP (NUMBER)
- `email.smtp_port` — SMTP port (587)

### Staff Scheduling (NUMBER) — ✅ DONE: entities + config seeded, DB tables migrated (2026-07-20), full scheduling subsystem operational (see `06-design-history/specs/2026-07-13-staff-scheduling-design.md`)
- `schedule.max_shifts_per_day` — max shifts per employee per day, C1 (1)
- `schedule.max_hours_per_week` — weekly hours cap per employee, hard constraint C2 (48)
- `schedule.max_consecutive_work_days` — max consecutive working days, C3 (6)
- `schedule.min_rest_hours_between_shifts` — min rest hours between two shifts, C4 (12)
- `schedule.auto_generate_template_id` — template id for auto-generate; empty = unset ("")
- `schedule.published_edit_lead_time_hours` — only edit a published assignment while ≥ this many hours out (24)
- `schedule.swap_request_lead_time_hours` — swap must be raised ≥ this many hours before the earliest shift (24)
- `schedule.swap_escalation_lead_time_hours` — escalation scan window (hours) before the earliest shift (24)

### Staff Scheduling (TEXT) — ✅ DONE (see above)
- `schedule.auto_generate_run_at` — when the job drafts next week: `DOW HH:mm` (`MON 00:00`)
- `schedule.auto_publish_deadline` — auto-publish deadline for next-week draft: `DOW HH:mm` (`SAT 18:00`)

---

## 9. Error Classes

### ConfigErrors

**File**: `src/Rpom.Domain/Configuration/ConfigErrors.cs` (lines 1-14)

| Error | Code | Message |
|---|---|---|
| `NotFound` | `Config.NotFound` | "Không tìm thấy config code này." |
| `InvalidCode` | `Config.InvalidCode` | "Config code không hợp lệ." |
| `InvalidValueForType` | `Config.InvalidValueForType` | "Giá trị không hợp lệ với kiểu dữ liệu của config này." |

### RoundingConfigErrors

**File**: `src/Rpom.Domain/Configuration/RoundingConfigErrors.cs` (lines 1-8)

| Error | Code | Message |
|---|---|---|
| `NotFound` | `RoundingConfig.NotFound` | "Không tìm thấy cấu hình làm tròn cho khoá đã chọn." |

---

## 10. FE Integration

### Current Status

The `config` subsystem is registered in the FE data layer but has **no UI implementation yet**.

- **Subsystem entry** (`data/subsystems.ts:29`):
  ```typescript
  { id: "config", label: "Cấu hình nhà hàng", description: "Restaurant Profile", group: "system", win: null }
  ```
  The `win: null` means no window component exists — the desktop shows it as a non-clickable entry.

- **Page access** (`data/pageAccess.ts:38`): `config: "nexterp.config"` — the access-gating structure is ready.

### Polling Integration

The sync endpoint is consumed by a background polling service in FE:

1. FE starts periodic polling (configurable interval, default 2-60s) to `GET /api/sync/versions?scopes=MENU,FLOOR_PLAN,KITCHEN,PRICING,ACCESS,CONFIG`
2. FE compares returned versions with its last-known versions per scope
3. If version differs → FE re-fetches the affected data:
   - `MENU` changed → re-fetch item catalog, categories, UOMs
   - `PRICING` changed → re-fetch price tables and discount policies
   - `FLOOR_PLAN` changed → re-fetch floor plan (tables, areas, counters) and ticket summaries
   - `KITCHEN` changed → re-fetch KDS display data
   - `ACCESS` changed → re-fetch staff list and permissions
   - `CONFIG` changed → re-fetch config values
4. Unknown scopes are silently ignored by `VersionScopes.IsKnown()`

### Config UI Design (Future Work)

When `WinConfig` is built, it should:

- Display two tabs: **General Settings** (ConfigValues) and **Rounding Precision** (RoundingConfigs)
- General settings tab renders each config row with the appropriate widget based on `ValueType`:
  - `TEXT` → text input
  - `NUMBER` → number input
  - `BOOL` → checkbox/toggle
  - `TIME` → time picker
- Rounding precision tab lists all 14 keys with a number stepper (0-4) per key
- Save calls `PUT /api/configs/{code}` or `PUT /api/rounding-configs/{keyCode}` respectively

---

## 11. Design Decisions

### 11.1 Why Polling Instead of WebSocket

| Factor | Polling (chosen) | WebSocket |
|---|---|---|
| Infrastructure | Stateless HTTP, no persistent connections | Requires sticky sessions or SignalR backplane |
| Client complexity | Simple `setInterval` + `fetch` | Connection lifecycle, reconnection, state sync |
| Multi-tab | Each tab polls independently — no shared connection needed | Broadcast hub needed for multi-tab |
| Bandwidth | Tiny payload (6 x `{scope: version}`), 2-60s interval | Constant TCP connection overhead |
| Capstone scope | Good enough for v1 — max 10-20 terminals | Overengineered for single-restaurant deployment |

**Evidence**: `docs/RPOM_Versioning_Strategy.md` (referenced in `DomainVersion.cs` line 8)

### 11.2 Why Aggregate Version Per Scope Instead of Per-Entity

| Approach | Pros | Cons |
|---|---|---|
| Per-scope version (chosen) | Single row per scope; O(1) read and write; cheap polling | Coarse granularity — any change bumps whole scope, FE may re-fetch unchanged data |
| Per-entity version | Fine-grained — only re-fetch changed entities | N rows in `domain_versions`; larger polling payload; FE needs per-entity diff logic |

**Rationale**: With max ~50 concurrent entities and 2-60s polling, re-fetching a scope is cheap. Per-entity version adds complexity without measurable benefit at RPOM scale.

### 11.3 Why ConfigValue Is a Key-Value Table Instead of Separate Tables Per Config Group

| Approach | Pros | Cons |
|---|---|---|
| Flat key-value (chosen) | Single table; one endpoint to list/update all configs; easy to add new codes | No referential integrity; all values stored as text |
| Separate tables per group | Strong typing per config (e.g., `RestaurantProfile` table with `Name`, `Address` columns) | N tables, N endpoints, N handlers; every new config group requires new migration + endpoint |

**Rationale**: The config catalog is small (~19 codes) and grows slowly. A flat table with `ValueType` hint provides enough structure for FE widget rendering and update validation. The closed catalog (codes added via code + migration, not ad-hoc) keeps quality high.

### 11.4 Why RoundingConfig Is Its Own Table (Not Part of ConfigValue)

- Rounding keys have an additional `Digits` (short) column — not just text value
- Rounding is consumed synchronously by the hot path (`PricingCalculator`) and needs caching with invalidation
- ConfigValues are consumed asynchronously (pre-booking check, background UI refresh) with no cache
- Different update constraints: Digits validated 0-4, ConfigValues validated per `ValueType`

---

## 12. Key Source Files

### Domain Layer
- `src/Rpom.Domain/Configuration/ConfigValue.cs` — ConfigValue entity
- `src/Rpom.Domain/Configuration/RoundingConfig.cs` — RoundingConfig entity
- `src/Rpom.Domain/Configuration/ConfigErrors.cs` — ConfigValue error catalog
- `src/Rpom.Domain/Configuration/RoundingConfigErrors.cs` — RoundingConfig error catalog
- `src/Rpom.Domain/Common/DomainVersion.cs` — DomainVersion entity

### Application Layer
- `src/Rpom.Application/Abstraction/Versioning/IVersionService.cs` — Version service contract
- `src/Rpom.Application/Abstraction/Versioning/VersionScopes.cs` — Scope catalog + IsKnown filter
- `src/Rpom.Application/Abstraction/Configuration/IConfigValueService.cs` — Config value service contract + typed extensions
- `src/Rpom.Application/Abstraction/Pricing/IRoundingConfig.cs` — Rounding config contract + cache invalidator
- `src/Rpom.Application/Abstraction/Pricing/RoundingKeys.cs` — 14 rounding key constants + defaults
- `src/Rpom.Application/Configuration/ConfigCodes.cs` — All known config code constants
- `src/Rpom.Application/Configuration/ConfigValueType.cs` — Value type catalog + validation
- `src/Rpom.Application/Configuration/GetConfigValues/GetConfigValues.cs` — Query + handler
- `src/Rpom.Application/Configuration/UpdateConfigValue/UpdateConfigValue.cs` — Command + handler + validator
- `src/Rpom.Application/Configuration/UpdateRoundingConfig/UpdateRoundingConfig.cs` — Command + handler + validator + cache invalidation
- `src/Rpom.Application/Sync/GetVersions/GetVersions.cs` — Query + handler + IsKnown filter

### Infrastructure Layer
- `src/Rpom.Infrastructure/Versioning/VersionService.cs` — Postgres UPSERT implementation
- `src/Rpom.Infrastructure/Configuration/ConfigValueService.cs` — DB-backed config reader/writer
- `src/Rpom.Infrastructure/Pricing/RoundingConfigService.cs` — Cached rounding digits with IMemoryCache
- `src/Rpom.Infrastructure/Database/Configurations/Configuration/ConfigValueConfiguration.cs` — EF config
- `src/Rpom.Infrastructure/Database/Configurations/Configuration/RoundingConfigConfiguration.cs` — EF config
- `src/Rpom.Infrastructure/Database/Configurations/Audit/DomainVersionConfiguration.cs` — EF config
- `src/Rpom.Infrastructure/Database/Seeding/ConfigValueSeeder.cs` — Idempotent default seeder
- `src/Rpom.Infrastructure/Database/Seeding/RoundingConfigSeeder.cs` — Idempotent default seeder
- `src/Rpom.Infrastructure/Database/Migrations/20260613100033_AddConfigValueType.cs` — Migration adding `value_type`
- `src/Rpom.Infrastructure/Database/ConcurrencyVersionInterceptor.cs` — Auto-bump `Version` on entity modification

### API Layer
- `src/Rpom.Api/Endpoints/System/Configurations/GetConfigValuesEndpoint.cs` — GET api/configs
- `src/Rpom.Api/Endpoints/System/Configurations/UpdateConfigValueEndpoint.cs` — PUT api/configs/{code}
- `src/Rpom.Api/Endpoints/System/RoundingConfig/UpdateRoundingConfigEndpoint.cs` — PUT api/rounding-configs/{keyCode}
- `src/Rpom.Api/Endpoints/System/Sync/GetVersionsEndpoint.cs` — GET api/sync/versions

### FE Layer
- `NextERP/data/subsystems.ts:29` — Config subsystem registration (win: null — not yet implemented)
- `NextERP/data/pageAccess.ts:38` — Page code mapping
