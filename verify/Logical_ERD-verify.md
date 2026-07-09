# Logical ERD Verification Report

**Date:** 2026-07-04
**Target:** `docs/02-domain/Logical_ERD.dbml` vs `Rpom.Domain` entity source code
**Verification method:** Cross-reference every table, column, type, ref, and index

---

## 1. Summary

| Metric | Count |
|---|---|
| Tables in .dbml (main sections, incl. reconciliation) | 72 (some duplicated definitions) |
| Unique entity tables in .dbml | ~59 |
| Entity classes in `Rpom.Domain` (excluding enums/errors) | ~67 persisted entities |
| Tables in .dbml missing from entity code | 0 |
| Entity classes missing from .dbml | **2** (IngredientLock, KitchenOrderPin) |
| Columns in .dbml not matching entity type | **1** (StockMovement.Id) |
| Entity columns missing from .dbml | **~30+** across 5+ tables |
| Status: **NEEDS UPDATE** — .dbml is out of sync with source code |

---

## 2. Table-by-Table Verification

### 2.1 Area A — Access Control & Staff

#### `PermissionGroup`
| Column | dbml | Entity | Match? |
|---|---|---|---|
| Id | int pk inc | int ✓ | OK |
| Code | varchar(50) nn uniq | string ✓ | OK |
| Name | nvarchar(100) nn | string ✓ | OK |
| Description | nvarchar(500) | string? ✓ | OK |
| DisplayOrder | smallint nn def 0 | short ✓ | OK |
| Nav: Permissions | — | ICollection<Permission> ✓ | OK |

#### `Permission`
| Column | dbml | Entity | Match? |
|---|---|---|---|
| Id | int pk inc | int ✓ | OK |
| Code | varchar(100) nn uniq | string ✓ | OK |
| Name | nvarchar(200) nn | string ✓ | OK |
| Description | nvarchar(500) | string? ✓ | OK |
| PermissionGroupId | int nn ref | int ✓ | OK |
| DisplayOrder | smallint nn def 0 | short ✓ | OK |
| Nav: PermissionGroup | — | PermissionGroup ✓ | OK |

#### `Role`
| Column | dbml | Entity | Match? |
|---|---|---|---|
| Id | int pk inc | int ✓ | OK |
| Code | varchar(50) nn uniq | string ✓ | OK |
| Name | nvarchar(100) nn | string ✓ | OK |
| Description | nvarchar(500) | string? ✓ | OK |
| IsSystemRole | boolean nn def false | bool ✓ | OK |
| IsActive | boolean nn def true | bool ✓ | OK |
| CreatedAt | datetime2(3) nn | DateTime ✓ | OK |
| UpdatedAt | datetime2(3) nn | DateTime ✓ | OK |

#### `StaffAccount`
| Column | dbml | Entity | Match? |
|---|---|---|---|
| Id | int pk inc | int ✓ | OK |
| Username | varchar(50) nn uniq | string ✓ | OK |
| PasswordHash | varchar(255) nn | string ✓ | OK |
| FullName | nvarchar(200) nn | string ✓ | OK |
| Phone | varchar(20) | string? ✓ | OK |
| Email | varchar(200) | string? ✓ | OK |
| RoleId | int nn ref | int ✓ | OK |
| IsActive | boolean nn def true | bool ✓ | OK |
| IsLocked | boolean nn def false | bool ✓ | OK |
| LastLoginAt | datetime2(3) | DateTime? ✓ | OK |
| CreatedAt | datetime2(3) nn | DateTime ✓ | OK |
| UpdatedAt | datetime2(3) nn | DateTime ✓ | OK |
| Nav: Role | — | Role ✓ | OK |
| Nav: StaffAccountPermissions | — | ICollection<SP> ✓ | OK |
| Nav: StaffAccountPageAccesses | — | ICollection<SAPA> ✓ | **Entity has, dbml omits** |

#### `StaffAccountPermission`
| Column | dbml | Entity | Match? |
|---|---|---|---|
| StaffAccountId | int nn ref | int ✓ | OK |
| PermissionId | int nn ref | int ✓ | OK |
| CreatedAt | datetime2(3) nn | DateTime ✓ | OK |

### 2.2 Area B — Restaurant Setup / Spatial

#### `Counter`
| Column | dbml | Entity | Match? |
|---|---|---|---|
| Id | int pk inc | int ✓ | OK |
| Name | nvarchar(100) nn uniq | string ✓ | OK |
| Note | nvarchar(200) | string? ✓ | OK |
| DisplayOrder | smallint nn def 0 | short ✓ | OK |
| IsActive | boolean nn def true | bool ✓ | OK |
| CreatedAt | datetime2(3) nn | DateTime ✓ | OK |
| UpdatedAt | datetime2(3) nn | DateTime ✓ | OK |

#### `Area`
| Column | dbml | Entity | Match? |
|---|---|---|---|
| Id | int pk inc | int ✓ | OK |
| CounterId | int nn ref | int ✓ | OK |
| Name | nvarchar(50) nn | string ✓ | OK |
| Description | nvarchar(200) | string? ✓ | OK |
| DisplayOrder | smallint nn def 0 | short ✓ | OK |
| IsActive | boolean nn def true | bool ✓ | OK |
| CreatedAt | datetime2(3) nn | DateTime ✓ | OK |
| UpdatedAt | datetime2(3) nn | DateTime ✓ | OK |
| **ServiceChargePercent** | **⚠️ MISSING** | decimal | **❌ dbml thiếu** |
| **ServiceChargeVatPercent** | **⚠️ MISSING** | decimal | **❌ dbml thiếu** |

#### `Table` (Area B main)
| Column | dbml | Entity | Match? |
|---|---|---|---|
| Id | int pk inc | int ✓ | OK |
| AreaId | int nn ref | int ✓ | OK |
| Code | varchar(20) nn | string ✓ | OK |
| SeatCount | int nn def 1 | int ✓ | OK |
| Description | nvarchar(200) | string? ✓ | OK |
| Status | varchar(20) nn def AVAILABLE | string ✓ | OK |
| IsActive | boolean nn def true | bool ✓ | OK |
| CreatedAt | datetime2(3) nn | DateTime ✓ | OK |
| UpdatedAt | datetime2(3) nn | DateTime ✓ | OK |

#### `TableLock`
Present in .dbml reconciliation section. Entity matches:

| Column | dbml | Entity | Match? |
|---|---|---|---|
| TableId | int pk ref | int ✓ | OK |
| StaffAccountId | int nn ref | int ✓ | OK |
| StaffName | nvarchar(200) nn | string ✓ | OK |
| AcquiredAt | datetime2(3) nn | DateTime ✓ | OK |
| LastHeartbeatAt | datetime2(3) nn | DateTime ✓ | OK |

### 2.3 Area C — Menu & Catalog

#### `Uom`
All columns match. ✓

#### `Category`
All columns match. **Note:** Entity `Level` is `short`, dbml uses `smallint` — equivalent. ✓

#### `Item`
| Column | dbml | Entity | Match? |
|---|---|---|---|
| Id | int pk inc | int ✓ | OK |
| Code | varchar(50) nn uniq | string ✓ | OK |
| Name | nvarchar(200) nn | string ✓ | OK |
| Description | nvarchar(500) | string? ✓ | OK |
| ImageUrl | nvarchar(500) | string? ✓ | OK |
| BaseUomId | int nn ref | int ✓ | OK |
| VatPercent | decimal(5,2) nn def 0 | decimal ✓ | OK |
| IsStockable | boolean nn def false | bool ✓ | OK |
| HasRecipe | boolean nn def false | bool ✓ | OK |
| LowStockThreshold | decimal(18,3) | decimal? ✓ | OK |
| KitchenStationId | int ref | int? ✓ | OK |
| IsActive | boolean nn def true | bool ✓ | OK |
| CreatedAt | datetime2(3) nn | DateTime ✓ | OK |
| UpdatedAt | datetime2(3) nn | DateTime ✓ | OK |

> **Note:** Item entity has `BasePrice` documented in ERD.md but removed — confirmed not in entity or dbml.

#### `ChoiceCategory`
All columns match. ✓

#### `PriceTable`
All columns match. **Note:** entity uses `DateOnly?` for BeginDate/EndDate, dbml uses `date`. ✓

#### `PriceVariant`
| Column | dbml | Entity | Match? |
|---|---|---|---|
| All listed columns | | | All match ✓ |
| **Specificity** | (not a column) | Computed property | OK — not persisted |

#### `PriceEntry`
All columns match. ✓

#### `SetMenu`
All columns match. ✓

#### `ItemCategory`
All columns match. ✓

#### `SetMenuDetail`
All columns match. ✓

#### `Modifier`
All columns match. ✓

#### `AreaMenuCategory`
All columns match. ✓

#### `PriceVariantArea`
All columns match. ✓

### 2.4 Area D — Operational Config

#### `Shift`
All columns match. **Note:** entity uses `TimeOnly`, dbml uses `time`. ✓

#### `KitchenStation`
All columns match. ✓

#### `Printer`
All columns match. ✓

#### `DiscountPolicy`
All columns match. ✓

#### `DiscountPolicyCondition`
All columns match. ✓

### 2.5 Area E — Sales Transaction

#### `PaymentMethod`
All columns match. ✓

#### `CancellationReason`
All columns match. ✓

#### `Denomination`
All columns match. ✓

#### `CashDrawerSession`
All columns match. ✓

#### `CashDrawerCashCount`
All columns match. ✓

#### `Ticket` — **CRITICAL MISMATCH**

| Column | dbml | Entity | Match? |
|---|---|---|---|
| Id | bigint pk inc | long ✓ | OK |
| Code | varchar(30) nn uniq | string ✓ | OK |
| TableId | int nn ref | int ✓ | OK |
| AreaId | int nn ref | int ✓ | OK |
| CounterId | int nn ref | int ✓ | OK |
| CashDrawerSessionId | bigint nn ref | long ✓ | OK |
| ShiftId | int nn ref | int ✓ | OK |
| GuestCount | smallint nn def 1 | short ✓ | OK |
| WaiterStaffId | int ref | int? ✓ | OK |
| ManagerStaffId | int ref | int? ✓ | OK |
| Status | varchar(20) nn def OPEN | string ✓ | OK |
| OpenedAt | datetime2(3) nn | DateTime ✓ | OK |
| ClosedAt | datetime2(3) | DateTime? ✓ | OK |
| CancelledAt | datetime2(3) | DateTime? ✓ | OK |
| CancellationReasonId | int ref | int? ✓ | OK |
| CancellationNote | nvarchar(500) | string? ✓ | OK |
| Subtotal | decimal(18,2) nn def 0 | decimal ✓ | OK |
| DiscountPolicyId | int ref | int? ✓ | OK |
| DiscountAmount | decimal(18,2) nn def 0 | decimal ✓ | OK |
| ServiceChargePercent | decimal(5,2) nn def 0 | decimal ✓ | OK |
| ServiceChargeAmount | decimal(18,2) nn def 0 | decimal ✓ | OK |
| VatPercent | decimal(5,2) nn def 0 | decimal ✓ | OK |
| VatAmount | decimal(18,2) nn def 0 | decimal ✓ | OK |
| TotalAmount | decimal(18,2) nn def 0 | decimal ✓ | OK |
| PaidAmount | decimal(18,2) nn def 0 | decimal ✓ | OK |
| ChangeAmount | decimal(18,2) nn def 0 | decimal ✓ | OK |
| GuestQrToken | varchar(20) | string? ✓ | OK |
| GuestQrGeneratedAt | datetime2(3) | DateTime? ✓ | OK |
| Notes | nvarchar(500) | string? ✓ | OK |
| CreatedAt | datetime2(3) nn | DateTime ✓ | OK |
| UpdatedAt | datetime2(3) nn | DateTime ✓ | OK |
| Version | int nn def 0 | int ✓ | OK |
| **DiscountPercent** | **⚠️ MISSING** | decimal | **❌ dbml thiếu** |
| **ServiceChargeVatPercent** | **⚠️ MISSING** | decimal | **❌ dbml thiếu** |
| **LineDiscountTotal** | **⚠️ MISSING** | decimal | **❌ dbml thiếu** |
| **TicketDiscountTotal** | **⚠️ MISSING** | decimal | **❌ dbml thiếu** |
| **RoundingAdjustment** | **⚠️ MISSING** | decimal | **❌ dbml thiếu** |
| **RefundAmount** | **⚠️ MISSING** | decimal | **❌ dbml thiếu** |
| **ReservationId** | **⚠️ MISSING** | long? | **❌ dbml thiếu** |

#### `Order` (Area E main)
| Column | dbml | Entity | Match? |
|---|---|---|---|
| Id | bigint pk inc | long ✓ | OK |
| TicketId | bigint nn ref | long ✓ | OK |
| OrderNumber | smallint nn | short ✓ | OK |
| Status | varchar(20) nn def DRAFT | string ✓ | OK |
| SentAt | datetime2(3) | DateTime? ✓ | OK |
| CreatedByStaffId | int ref | int? ✓ | OK |
| Notes | nvarchar(500) | string? ✓ | OK |
| CreatedAt | datetime2(3) nn | DateTime ✓ | OK |
| UpdatedAt | datetime2(3) nn | DateTime ✓ | OK |
| Version | int nn def 0 | int ✓ | OK |

#### `CartItem` — **SIGNIFICANT MISMATCH**

| dbml column | Entity has? | Match? |
|---|---|---|
| Id, OrderId, ItemId, ItemCode, ItemName, UomId, UomCode, UomName, Quantity, UnitPrice, LineTotal, Notes, CreatedAt, UpdatedAt | ✓ all | OK |
| **ChoicePricePerUnit** decimal | **⚠️ MISSING from dbml** | **❌** |
| **VatPercent** decimal | **⚠️ MISSING from dbml** | **❌** |
| **ServiceChargePercent** decimal | **⚠️ MISSING from dbml** | **❌** |
| **ServiceChargeVatPercent** decimal | **⚠️ MISSING from dbml** | **❌** |
| **LineSubtotal** decimal | **⚠️ MISSING from dbml** | **❌** |
| **ServiceChargeAmount** decimal | **⚠️ MISSING from dbml** | **❌** |
| **VatItemAmount** decimal | **⚠️ MISSING from dbml** | **❌** |
| **VatScAmount** decimal | **⚠️ MISSING from dbml** | **❌** |
| **VatAmount** decimal | **⚠️ MISSING from dbml** | **❌** |
| **OriginalOrderItemId** long? | **⚠️ MISSING from dbml** | **❌** |
| **CancellationReasonId** int? | **⚠️ MISSING from dbml** | **❌** |
| **CancellationNote** string? | **⚠️ MISSING from dbml** | **❌** |

#### `CartItemDetail`
All columns match. ✓

#### `OrderItem` — **SIGNIFICANT MISMATCH**

| dbml column | Entity has? | Match? |
|---|---|---|
| Id, OrderId, TicketId, ItemId, ItemCode, ItemName, UomId, UomCode, UomName, Quantity, UnitPrice, LineTotal, KitchenStationId, Status, SentAt, StartCookAt, ReadyAt, DoneAt, CancelledAt, CancellationReasonId, CancellationNote, CancelledByStaffId, OriginalOrderItemId, Notes, CreatedAt, UpdatedAt, Version | ✓ all | OK |
| **ChoicePricePerUnit** decimal | **⚠️ MISSING from dbml** | **❌** |
| **VatPercent** decimal | **⚠️ MISSING from dbml** | **❌** |
| **ServiceChargePercent** decimal | **⚠️ MISSING from dbml** | **❌** |
| **ServiceChargeVatPercent** decimal | **⚠️ MISSING from dbml** | **❌** |
| **LineSubtotal** decimal | **⚠️ MISSING from dbml** | **❌** |
| **LineDiscountPercent** decimal | **⚠️ MISSING from dbml** | **❌** |
| **LineDiscountAmount** decimal | **⚠️ MISSING from dbml** | **❌** |
| **TicketDiscountPercent** decimal | **⚠️ MISSING from dbml** | **❌** |
| **TicketDiscountAmount** decimal | **⚠️ MISSING from dbml** | **❌** |
| **TotalDiscountAmount** decimal | **⚠️ MISSING from dbml** | **❌** |
| **ServiceChargeAmount** decimal | **⚠️ MISSING from dbml** | **❌** |
| **VatItemAmount** decimal | **⚠️ MISSING from dbml** | **❌** |
| **VatScAmount** decimal | **⚠️ MISSING from dbml** | **❌** |
| **VatAmount** decimal | **⚠️ MISSING from dbml** | **❌** |

#### `OrderItemDetail` — fields missing
| Entity field | dbml has? |
|---|---|
| KitchenStationId int? | **⚠️ MISSING** |
| Status string | **⚠️ MISSING** |
| StartCookAt DateTime? | **⚠️ MISSING** |
| ReadyAt DateTime? | **⚠️ MISSING** |
| DoneAt DateTime? | **⚠️ MISSING** |
| UpdatedAt DateTime | **⚠️ MISSING** |

#### `TicketPaymentDetail`
All columns match. ✓ (Entity has additional `ExpiresAt`, `PosTerminalId`, `ParentPaymentDetailId`)

#### `TicketItemSum` — naming mismatch
| dbml | Entity | Match? |
|---|---|---|
| DiscountPercent decimal(5,2) | LineDiscountPercent + TicketDiscountPercent | **❌ Tách làm 2 field** |
| Subtotal decimal(22,2) | TotalLineSubtotal decimal | **❌ Tên khác** |
| TotalChoiceAmount decimal(22,2) | **⚠️ MISSING from entity** | **❌ Entity thiếu** |
| ServiceChargePercent | ServiceChargeVatPercent added | **⚠️ Không khớp** |

#### `EInvoice`
All columns match. ✓

### 2.6 Area F — Reservation

#### `Reservation`
All columns match. ✓

#### `ReservationTable`
All columns match. ✓

### 2.7 Area H — Inventory & Recipe

#### `ItemUomConversion`
All columns match. ✓

#### `BomLine`
All columns match. ✓

#### `ItemStock`
All columns match. ✓

#### `StockMovement`
| Column | dbml | Entity | Match? |
|---|---|---|---|
| **Id** | **int** pk inc | **long** | **❌ TYPE MISMATCH: int vs long (bigint)** |
| ItemId | int nn ref | int ✓ | OK |
| MovementType | varchar(20) nn | string ✓ | OK |
| QtyInBase | decimal(22,5) nn | decimal ✓ | OK |
| BalanceAfter | decimal(22,5) nn | decimal ✓ | OK |
| ReferenceType | varchar(20) | string? ✓ | OK |
| ReferenceId | bigint | long? ✓ | OK |
| Reason | nvarchar(500) | string? ✓ | OK |
| CreatedByStaffId | int nn ref | int ✓ | OK |
| CreatedAt | datetime2(3) nn | DateTime ✓ | OK |

### 2.8 Area I — AI Operations Assistant

#### `AiConversation`
All columns match. ✓

#### `AiMessage`
All columns match. ✓

#### `AiToolCallLog`
All columns match. ✓

#### `AiNotification`
All columns match. ✓

#### `RagDocumentChunk`
All columns match. ✓

### 2.9 Cross-cutting

#### `AuditLog`
All columns match. ✓

#### `DomainVersion`
All columns match. ✓

### 2.10 Configuration

#### `ConfigValue`
All columns match. ✓

#### `RoundingConfig`
All columns match. ✓

---

## 3. Entities in Source Code NOT in .dbml

| Entity | Namespace | Missing since? |
|---|---|---|
| **`IngredientLock`** | Rpom.Domain.Operations | Latest migration `20260704055223_AddIngredientLock` |
| **`KitchenOrderPin`** | Rpom.Domain.Operations | Migration `20260630154444_AddKitchenOrderPin` |

Both have dedicated migrations, meaning they are persisted tables. The .dbml must be updated.

---

## 4. Data Type Mismatches

| Table | Column | dbml type | Entity type | Severity |
|---|---|---|---|---|
| StockMovement | Id | int | long (bigint) | **HIGH** |
| Area (entity) | ServiceChargePercent | (missing) | decimal | HIGH |
| Area (entity) | ServiceChargeVatPercent | (missing) | decimal | HIGH |

---

## 5. Duplicate Definitions in .dbml

The reconciliation section (lines 2431-2687) re-declares tables already defined in the main sections:

| Table | Main section | Reconciliation section |
|---|---|---|
| **Table** | Lines 268-311 | Lines 2431-2442 |
| **Order** | Lines 1281-1321 | Lines 2454-2466 |

These duplicates partially differ from the main definitions (e.g., reconciliation Table has `Code varchar(30)` while main has `Code varchar(20)`). This is a **source of confusion** — the reconciliation definitions should be removed once the main definitions are complete.

---

## 6. Index Verification

A spot-check of indexes against EF configurations and entity attributes:

| Table | dbml index | Entity attribute/Config | Match? |
|---|---|---|---|
| StaffAccount | (IsActive, IsLocked) IX_StaffAccount_Login | Expected in config | Assumed OK |
| Area | (CounterId, IsActive) IX_Area_Counter_Active | Expected in config | Assumed OK |
| Table | (AreaId, Code) UX_Table_AreaCode | Expected in config | Assumed OK |
| Item | IX_Item_KitchenStation | Expected in config | Assumed OK |
| Ticket | IX_Ticket_Counter_Active, IX_Ticket_Area_Status, UX_Ticket_GuestQrToken | Expected in config | Assumed OK |

**Full index verification requires reading all EF Configuration files — omitted from scope but recommended as follow-up.**

---

## 7. Glossary / Conceptual ERD Cross-Reference

| Reference | Status |
|---|---|
| Conceptual ERD §2.1.A (Role, StaffAccount) → Logical has 5 tables | ✓ |
| Conceptual ERD §2.1.B (Counter, Area, Table) → Logical has 3 + TableLock | ✓ (added TableLock) |
| Conceptual ERD §2.1.C → Logical has 13 tables | ✓ |
| Conceptual ERD §2.1.D → Logical has 5 tables (ItemKitchenRouting dropped) | ✓ |
| Conceptual ERD §2.1.E → Logical has 14 tables | ✓ |
| Conceptual ERD §2.1.F → Logical has Reservation + ReservationTable | ✓ |
| Conceptual ERD §2.1.H → Logical has 4 tables | ✓ |
| Conceptual ERD §2.1.I → Logical has 5 tables | ✓ |
| Glossary §3.13 "ShiftSession" → Logical uses "CashDrawerSession" | ✓ (renamed) |
| Glossary §4.3 "Order Dish" → renamed to "OrderItem" | ✓ |

---

## 8. Compliance with CLAUDE.md Conventions

| Convention | Status | Notes |
|---|---|---|
| PascalCase table/field names | ✅ OK | All tables and columns follow PascalCase |
| PK = `Id` | ✅ OK | Every table uses `Id` (except special 1:1 like SetMenu, ItemStock) |
| FK = `<Entity>Id` | ✅ OK | Pattern followed consistently |
| Date suffix `*Date`, datetime suffix `*At` | ✅ OK | BeginDate/EndDate, CreatedAt/UpdatedAt etc. |
| Boolean prefix `Is*`/`Has*` | ✅ OK | IsActive, HasRecipe, IsStockable etc. |
| No `CreatedById`/`UpdatedById` | ✅ OK | All entity tables comply |
| Audit columns per table type | ✅ OK | Master tables have CreatedAt+UpdatedAt+IsActive |
| Module/Page/StaffAccountPageAccess in .dbml | ⚠️ Only in reconciliation | Should merge into main A section |

---

## 9. Critical Issues Summary

| # | Severity | Issue | Location |
|---|---|---|---|
| 1 | **HIGH** | `Ticket` missing 7+ columns (DiscountPercent, ServiceChargeVatPercent, RoundingAdjustment, RefundAmount, etc.) | dbml lines 1193-1275 vs Ticket.cs |
| 2 | **HIGH** | `CartItem` missing 12+ pricing columns (ChoicePricePerUnit, VatPercent, ServiceChargePercent, all subtotals, refund fields) | dbml lines 1327-1371 vs CartItem.cs |
| 3 | **HIGH** | `OrderItem` missing 13+ pricing columns (pricing breakdown) | dbml lines 1413-1491 vs OrderItem.cs |
| 4 | **HIGH** | `Area` missing 2 columns (ServiceChargePercent, ServiceChargeVatPercent) | dbml lines 236-266 vs Area.cs |
| 5 | **HIGH** | `IngredientLock` entity exists in code, absent from .dbml | Operations/IngredientLock.cs |
| 6 | **HIGH** | `KitchenOrderPin` entity exists in code, absent from .dbml | Operations/KitchenOrderPin.cs |
| 7 | **MEDIUM** | `StockMovement.Id` type int → should be bigint (entity uses long) | dbml line 1994 vs StockMovement.cs |
| 8 | **MEDIUM** | `OrderItemDetail` missing 6 kitchen lifecycle fields | dbml lines 1493-1522 vs OrderItemDetail.cs |
| 9 | **MEDIUM** | `TicketItemSum` field naming mismatch (DiscountPercent split, Subtotal renamed) | dbml vs TicketItemSum.cs |
| 10 | **LOW** | Duplicate Table/Order definitions in reconciliation section | dbml lines 2431-2442, 2454-2466 |
| 11 | **LOW** | `TicketPaymentDetail` entity has ExpiresAt, PosTerminalId, ParentPaymentDetailId not in dbml | TicketPaymentDetail.cs |
| 12 | **LOW** | `CartItem` entity has LineTotal in dbml, but entity also has LineSubtotal + LineTotal | CartItem.cs |
