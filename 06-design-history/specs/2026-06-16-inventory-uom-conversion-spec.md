# RPOM Inventory — UOM Conversion & Stock Flow Spec

> **Status:** ✅ Implemented — feature present in source code (verified 2026-07-03). Dated design record; source code is the current truth.

**Date:** 2026-06-16
**Scope:** Inventory management (ERP) + auto-deduction (KDS↔Kho) with UOM conversion
**For:** Frontend AI code + future backend reference

---

## 0. Core Concepts

### Item flags
| Flag | Ý nghĩa | Ví dụ |
|---|---|---|
| `IsStockable = true` | Có quản lý tồn kho | Thịt bò, Bia lon |
| `HasRecipe = true` | Món bán — khi bếp StartCook thì trừ nguyên liệu qua BOM | Phở, Cơm chiên |
| `IsStockable && !HasRecipe` | Hàng bán lẻ — khi bếp StartCook thì trừ chính nó | Bia lon order lẻ |

### Base UoM ("tiền tệ chung")
Mỗi Item có **1 Base UoM** duy nhất (`Item.BaseUomId`). **Mọi tính toán tồn kho đều quy về Base UoM.** 

### ItemUomConversion (quy đổi đơn vị)
"Với item X, **1 [uomId] = factorToBase × [baseUomId]**"

Công thức cố định 1 chiều: **từ đơn vị thay thế → base**. Không có chiều ngược.

| Item | Base | Uom | FactorToBase | Cách đọc |
|---|---|---|---|---|
| Bò | kg | gam | 0.001 | 1 gam = 0.001 kg |
| Bò | kg | bao | 25 | 1 bao = 25 kg |
| Bia | lon | thùng | 24 | 1 thùng = 24 lon |
| Gạo | kg | bao | 50 | 1 bao = 50 kg |

- Uom = Base → factor = 1 (ngầm định, không cần row)
- Uom ≠ Base → phải có row active với `factorToBase > 0`

---

## 1. IUomConverter (dùng chung mọi nơi)

```csharp
// Convert qty (in uomId) → base. Returns null if uom invalid.
ToBaseAsync(itemId, baseUomId, uomId, qty) → baseQty (decimal) hoặc null

// True if uom is usable for this item (base or has active conversion)
IsValidUomAsync(itemId, baseUomId, uomId) → bool
```

**Logic:** `uomId == baseUomId → 1 ; else → ItemUomConversions.Single(FactorToBase)`.

---

## 2. ItemUomConversion CRUD (ERP quản lý quy đổi)

Scoped per item: tất cả route dưới `/api/items/{itemId}/uom-conversions`

### Endpoints

| Method | Route | Notes |
|---|---|---|
| `GET` | `/api/items/{itemId}/uom-conversions?isActive=` | List quy đổi của item, kèm `uomCode`, `uomName` |
| `GET` | `/api/items/{itemId}/uom-conversions/{id}` | Detail |
| `POST` | `/api/items/{itemId}/uom-conversions` | Tạo quy đổi |
| `PUT` | `/api/items/{itemId}/uom-conversions/{id}` | Sửa (**không** đổi `uomId`) |
| `DELETE` | `/api/items/{itemId}/uom-conversions/{id}` | Xoá |

### POST/PUT Body
```json
{ "uomId": 3, "factorToBase": 25.0, "isActive": true }
```
- `uomId` — đơn vị muốn quy đổi (không được trùng với đơn vị đã có của item này). **Không đổi được khi Update.**
- `factorToBase` — 1 [uomId] = ? [baseUom]. Phải > 0. **Là `decimal(18,8)` — nhập chính xác.**

### Response
```json
{ "id": 1, "itemId": 5, "uomId": 3, "uomCode": "BAO", "uomName": "Bao", "factorToBase": 25.0, "isActive": true, "createdAt": "...", "updatedAt": "..." }
```

### Validation
- `uomId` ≠ base Uom của item (với base không cần row)
- Cặp `(itemId, uomId)` unique → lỗi 409 `ItemUomConversion.DuplicateUom`
- Không ràng buộc ngược (không check "kg→bao" vs "bao→kg" — admin phải hiểu quy tắc 1 chiều)

### Permissions
- Xem: `master_data:view`
- Sửa/Xoá: `master_data:manage`

---

## 3. StockMovement (Sổ kho append-only)

### 3.1 Nhập/Xuất kho

**Endpoint:** `POST /api/stock-movements` (perm `MasterDataManage`)
**List:** `GET /api/stock-movements?itemId=&movementType=&from=&to=&pageSize=50` (perm `MasterDataView`)
**Không có Update/Delete** — sổ kho immutable.

### POST Body
```json
{ "itemId": 199, "movementType": "STOCK_IN", "quantity": 2, "uomId": 3, "reason": "Nhập 2 bao" }
```
- `movementType`: `"STOCK_IN"` | `"ADJUST_IN"` | `"ADJUST_OUT"`
- `quantity`: **số dương** (server tự đảo dấu cho ADJUST_OUT)
- `uomId`: đơn vị user nhập (base hoặc có conversion). Phải hợp lệ cho item này.
- `reason`: optional

### Flow (server)
```
UomConverter.ToBaseAsync(itemId, baseUomId, uomId, quantity)
  → null? → 400 InvalidUom
  → baseQty?
    → STOCK_IN/ADJUST_IN: signedQty = +baseQty
    → ADJUST_OUT: signedQty = −baseQty
  → StockMovement: QtyInBase = signedQty, BalanceAfter = prevBalance + signedQty
  → ItemStock.CurrentQty = BalanceAfter (upsert)
  → Audit (kèm trace quy đổi nếu uom ≠ base)
```

### POST Response
```json
{
  "id": 5, "itemId": 199,
  "movementType": "STOCK_IN",
  "inputQty": 2, "uomId": 3,
  "qtyInBase": 50.0, "balanceAfter": 184.0,
  "reason": "Nhập 2 bao [Nhập 2.0 (uom #3) = 50.0 base]",
  "createdAt": "..."
}
```
- `inputQty` / `uomId`: những gì user nhập (số gốc + đơn vị nhập)
- `qtyInBase`: đã quy đổi ra base **và đã sign** (dương cho IN, âm cho OUT)
- `balanceAfter`: tồn SAU movement này **(luôn ở base Uom)**

### List Response (paginated)
```json
{ "items": [
  { "id": 5, "itemId": 199, "itemCode": "DOUONG_BIA_199", "itemName": "Bia Heineken",
    "movementType": "DEDUCT", "qtyInBase": -6.0, "balanceAfter": 144.0,
    "referenceType": "ORDER_DISH", "referenceId": 47,
    "reason": "BOM: MC_COM_040 x3.000",
    "createdByStaffId": 1, "createdByStaffName": "Chủ nhà hàng", "createdAt": "..." }
], "totalCount": 10, "pageNumber": 1, "pageSize": 50 }
```

### Visual trong table
| MovementType | Màu | Ý nghĩa | referenceType |
|---|---|---|---|
| STOCK_IN | Xanh lá | Nhập kho | MANUAL |
| ADJUST_IN | Xanh nhạt | Điều chỉnh tăng (kiểm kê) | MANUAL |
| ADJUST_OUT | Cam | Hao hụt / hư hỏng | MANUAL |
| DEDUCT | Đỏ | Tự động khi StartCook | ORDER_DISH |

### Lỗi
| Code | HTTP | Khi nào |
|---|---|---|
| `StockMovement.ItemNotFound` | 404 | Item không tồn tại |
| `StockMovement.ItemNotStockable` | 400 | Item không có IsStockable |
| `StockMovement.InvalidUom` | 400 | UomId không phải base và không có conversion |
| `StockMovement.QuantityNotPositive` | 400 | Quantity ≤ 0 |

### Permissions
- POST: `master_data:manage`
- GET list: `master_data:view`

---

## 4. BomLine (Công thức / BOM) — ERP quản lý

Scoped per item: `/api/items/{itemId}/bom` — itemId = **SellableItemId** (món cần nguyên liệu)

### Endpoints

| Method | Route | Notes |
|---|---|---|
| `GET` | `/api/items/{itemId}/bom?isActive=` | List nguyên liệu của món, kèm `materialItemCode/Name`, `uomCode/Name` |
| `GET` | `/api/items/{itemId}/bom/{id}` | Detail |
| `POST` | `/api/items/{itemId}/bom` | Thêm dòng nguyên liệu |
| `PUT` | `/api/items/{itemId}/bom/{id}` | Sửa (**không** đổi `materialItemId` và `uomId`) |
| `DELETE` | `/api/items/{itemId}/bom/{id}` | Xoá |

### POST Body
```json
{ "materialItemId": 10, "quantity": 0.2, "uomId": 1, "isActive": true }
```
- `materialItemId`: item nguyên liệu — **phải IsStockable=true, HasRecipe=false**
- `quantity`: lượng cần cho **1 đơn vị món bán**, tính bằng `uomId`
- `uomId`: đơn vị của quantity — **phải là base Uom của material HOẶC có conversion active cho material đó**. Server validate via `IsValidUomAsync`.

### Response
```json
{ "id": 1, "sellableItemId": 40, "materialItemId": 199, "materialItemCode": "DOUONG_BIA_199", "materialItemName": "Bia Heineken lon", "quantity": 2.0, "uomId": 5, "uomCode": "lon", "uomName": "Lon", "isActive": true, "createdAt": "...", "updatedAt": "..." }
```

### Business rules (server validation)
| Rule | Error |
|---|---|
| Không self-loop (sellable = material) | 400 `BomLine.SameItem` |
| Material phải IsStockable | 400 `BomLine.MaterialMustBeStockable` |
| Material không được HasRecipe (v1 no chain) | 409 `BomLine.MaterialAlreadyHasRecipe` |
| UomId phải convertible (base hoặc có conversion) | 400 `BomLine.InvalidMaterialUom` |
| Cặp (sellable, material) unique | 409 `BomLine.DuplicateMaterial` |

### UX forms
- Dropdown Material Item: dùng `GET /api/lookups/bom-materials?search=` — trả về item `IsStockable && !HasRecipe`, kèm `baseUomId/Code/Name` để gợi ý đơn vị mặc định.
- Dropdown Uom: lấy từ `GET /api/items/{materialId}/uom-conversions?isActive=true` + thêm base Uom của material đó.

---

## 5. DEDUCT — Tự động trừ kho khi bếp StartCook

**Kích hoạt:** Bếp bấm StartCook (`POST /api/cashier/tickets/{id}/order-items/start-cook`), status PENDING → PROCESSING.

### Flow

```
StartCook(orderItemId)
  │
  ├─ OrderItem.HasRecipe?
  │   YES → Load BomLines(SellableItemId=ItemId, IsActive=true)
  │        Mỗi BomLine:
  │          perUnitBase = UomConverter.ToBaseAsync(materialId, baseUomId, uomId, quantity)
  │          qtyToDeduct = −(perUnitBase × orderItem.Quantity)
  │          → StockMovement(DEDUCT, MaterialItemId, QtyInBase=qtyToDeduct, ReferenceType=ORDER_DISH)
  │          → ItemStock(MaterialItemId).CurrentQty += qtyToDeduct
  │
  └─ OrderItem không recipe + Item.IsStockable?
        → qtyToDeduct = −orderItem.Quantity (đã là base)
        → StockMovement(DEDUCT, ItemId, QtyInBase=qtyToDeduct, ReferenceType=ORDER_DISH)
        → ItemStock(ItemId).CurrentQty += qtyToDeduct
```

### Ví dụ minh họa

**Món có recipe:** Cơm chiên (HasRecipe=true), order 3 phần
- BOM: cần 2 lon bia/1 phần
- StartCook → `−(2 × 3) = −6` lon → bia từ 150 → 144
- StockMovement: `DEDUCT -6, balance=144, ORDER_DISH ref=47, reason="BOM: MC_COM_040 x3.000"`

**Món không recipe (stockable trực tiếp):** Bia lẻ (IsStockable=true, HasRecipe=false), order 2 lon
- StartCook → `−2` lon → bia từ 50 → 48

### Guard
- **Không trừ 2 lần:** StartCook chỉ cho PENDING; gọi lại → 409 `NotPending`
- **Refund không tự cộng kho:** Dòng refund (qty âm) bị skip (`quantity ≤ 0 → return`). Hoàn kho = manager ADJUST_IN thủ công.

### Transaction
Toàn bộ DEDUCT nằm trong transaction của StartCook handler (TransactionPipelineBehavior). Nếu DEDUCT fail → StartCook rollback.

---

## 6. Tồn kho hiển thị

### 6.1 Stock Dashboard — `GET /api/inventory/stock?search=&lowStock=false`

**Hiển thị MỌI item có `IsStockable=true`** (kể cả chưa từng nhập kho → currentQty=0).

```json
[
  { "itemId": 199, "itemCode": "DOUONG_BIA_199", "itemName": "Bia Heineken lon",
    "baseUomCode": "lon", "baseUomName": "Lon",
    "currentQty": 144.0, "reservedQty": 0.0,
    "lowStockThreshold": 10.0,
    "lastMovementAt": "2026-06-16T10:00:00Z", "updatedAt": "2026-06-16T10:00:00Z" },
  { "itemId": 210, "itemCode": "NL_BO", "itemName": "Thịt bò",
    "currentQty": 0, "lastMovementAt": null, ... }  // chưa nhập lần nào
]
```

- **Tất cả số liệu đều ở Base Uom của item đó** (kèm `baseUomCode/Name` để hiển thị).
- `lowStock=true` → chỉ hiện item có `currentQty ≤ lowStockThreshold` (cảnh báo).
- `search=` → filter `itemCode` hoặc `itemName`.
- Item chưa từng nhập: `currentQty=0`, `lastMovementAt=null`. **Chính những item này cần nhập gấp nhất.**

### 6.2 Lookups cho picker

| Endpoint | Trả về | Dùng cho |
|---|---|---|
| `GET /api/lookups/stockable-items?search=&lowStock=` | Mọi `IsStockable=true` + currentQty | Dropdown **chọn item nhập/xuất** |
| `GET /api/lookups/bom-materials?search=` | `IsStockable && !HasRecipe` | Dropdown **chọn nguyên liệu trong form BOM** |

Cả 2 đều trả về `baseUomId/Code/Name` — FE hiển thị đơn vị cơ bản của item trong dropdown để user biết.

---

## 7. Tổng kết data flow

```
┌─────────────────────────────┐
│ ERP Admin                   │
│  ItemUomConversion CRUD     │── quy đổi ──┐
│  BomLine CRUD               │── công thức ─┤
│  StockMovement POST         │── nhập/xuất ─┤
└─────────────────────────────┘              │
                                             ▼
                              ┌──────────────────────────┐
                              │ IUomConverter            │
                              │  ToBaseAsync(item,uom,q) │
                              │  IsValidUomAsync(...)    │
                              └──────────────────────────┘
                                         │
                    ┌────────────────────┼────────────────────┐
                    ▼                    ▼                    ▼
            Nhập/Xuất kho        BOM Validation        DEDUCT khi StartCook
            qty × factor         Uom phải base         BOM qty × factor
            = QtyInBase          hoặc có conversion    = base qty trừ kho
                    │                                         │
                    └──────────────┬──────────────────────────┘
                                   ▼
                         StockMovement (append-only)
                         QtyInBase, BalanceAfter = BASE
                                   │
                                   ▼
                         ItemStock.CurrentQty = BASE
                                   │
                                   ▼
                  ┌────────────────────────────┐
                  │ Dashboard / Lookups        │
                  │ Hiển thị Base Uom          │
                  │ Kèm baseUomCode, baseUomName│
                  └────────────────────────────┘
```

**Nguyên tắc gốc:** Mọi thứ nội bộ = Base Uom. Chỉ lúc **nhập liệu từ user** thì quy đổi một lần từ đơn vị user chọn → base. Sau đó mọi tính toán/trừ kho/hiển thị đều là base.
