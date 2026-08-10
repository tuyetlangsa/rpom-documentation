# RPOM Versioning & Polling Strategy

> **Reconciled 2026-07-04** against DomainVersion entity + Sync handlers.
> Cách FE phát hiện thay đổi từ BE mà không cần WebSocket — tối ưu cho v1 capstone.
> Spec cho mọi FE (NextERP, NextCashier, NextOrder, NextKitchen) gọi BE để sync dữ liệu.

---

## 1. Vì sao cần spec này

FE phải biết "có gì thay đổi" để refresh UI mà không reload toàn bộ. Có 2 paradigm:

| Paradigm | Pro | Con | Quyết định v1 |
|---|---|---|---|
| **Push** (WebSocket / SSE) | Realtime tức thì | Hạ tầng phức tạp, khó debug, khó scale | ❌ Defer v2 |
| **Poll** (FE timer + GET) | Đơn giản, stateless, dễ debug | Trễ N giây, traffic tăng | ✅ v1 |

Trong polling lại có 2 cách:

| Cách poll | Khi dùng |
|---|---|
| **Per-row cursor** (`?updatedSince=`) | FE đã có list, chỉ cần delta (Ticket list, CartItem của 1 ticket, OrderItem cho KDS) |
| **Aggregate version** (1 con số) | FE có view tổng hợp từ N bảng (Menu, Floor Plan) — không thể poll từng bảng |

Tài liệu này quy ước **khi nào dùng cái nào** và spec bảng `domain_versions` cho aggregate.

---

## 2. Cấu trúc tổng quan

```
┌──────────────────────────────────────────────────────────────────┐
│ FE (NextERP / NextCashier / NextOrder / NextKitchen)             │
│                                                                  │
│   ┌──────────────────┐         ┌──────────────────┐              │
│   │  Aggregate poll  │ 30s     │  Per-row poll    │ 2-5s         │
│   │  /sync/versions  │◄────┐   │  ?updatedSince=  │              │
│   └──────────────────┘     │   └──────────────────┘              │
│            ▼               │            ▼                        │
│   Nếu version đổi          │   Lấy về N row mới                  │
│   → refetch full data      │   → merge vào local cache           │
└──────────────────────────────────────────────────────────────────┘
                             │
                             ▼ HTTP GET
┌──────────────────────────────────────────────────────────────────┐
│ BE                                                               │
│                                                                  │
│  ┌──────────────────┐      ┌──────────────────────┐              │
│  │ domain_versions  │      │ Entity tables        │              │
│  │ (1 row / scope)  │      │ (Ticket, Order,...)  │              │
│  └──────────────────┘      └──────────────────────┘              │
│         ▲                            ▲                           │
│         │                            │                           │
│   bump khi CRUD              UPDATE bình thường                  │
│         │                            │                           │
│   Command handler ─────────────────────┘                         │
│   (IVersionService.BumpAsync)                                    │
└──────────────────────────────────────────────────────────────────┘
```

---

## 3. Quy tắc chọn paradigm

### 3.1 Per-row cursor (`UpdatedAt` polling)

| Khi nào dùng | Vì sao |
|---|---|
| Ticket list theo Counter | FE đã render list, chỉ cần delta. Filter `WHERE CounterId=X AND UpdatedAt > @since` rẻ với index |
| CartItem của 1 ticket | FE biết ticketId, query nhanh |
| OrderItem KDS board | Filter theo KitchenStationId + Status, delta nhỏ |
| AiNotification inbox | Theo RecipientStaffId, delta nhỏ |
| Reservation list theo ngày | Filter theo BookedAt + ngày, delta nhỏ |
| ItemStock của 1 Item | 1 row, polling rẻ |

**Pattern**:
```
GET /api/tickets?counterId=1&updatedSince=2026-06-05T10:00:00.123
→ [{id: 5, ...}, {id: 7, ...}]
```
- Server trả về CHỈ row có `UpdatedAt > @since`
- FE replace/insert vào local cache theo Id

**Đã enforce ở schema** (xem `RPOM_Logical_ERD.md`):
- `UpdatedAt datetime2(3)` (millisecond precision) — chống tie tại biên cursor
- Index `(<filter>, UpdatedAt)` cho mỗi bảng poll: Ticket, Order, CartItem, OrderItem, Reservation, ItemStock, AiNotification, Table

### 3.2 Aggregate version (domain_versions)

| Khi nào dùng | Vì sao |
|---|---|
| Floor Plan của 1 Counter | Phụ thuộc: Counter + Area + Table + Ticket + Reservation. Poll 5 bảng quá tốn |
| Menu của 1 Area | Phụ thuộc: Item + Category + ItemCategory + AreaMenuCategory + KitchenStation + PriceVariant + PriceEntry + Uom. Cực kỳ tốn nếu poll từng bảng |
| Permission matrix | Role + Permission + StaffAccount + StaffAccountPermission |
| Cấu hình hệ thống | ConfigValue chỉ 1 bảng nhưng rất ít poll, để cùng tier |

**Pattern**:
```
GET /api/sync/versions?scopes=MENU,FLOOR_PLAN,KITCHEN,PRICING
→ ApiResult<{ versions: { "MENU": 42, "FLOOR_PLAN": 17 } }>
```
- FE cache `{ FLOOR_PLAN: 42, MENU: 17 }`
- Tick poll: query lại → so sánh
- Nếu `MENU` đổi từ 17 → 18 → FE refetch `/api/menu/full` rồi cache lại version 18

---

## 4. Bảng `domain_versions` (Postgres)

### Entity

`DomainVersion` — `file:Rpom.Domain/Common/DomainVersion.cs`:

| Column | Type | Notes |
|---|---|---|
| Scope | varchar(50) PK | Khóa scope — flat enum: MENU, PRICING, FLOOR_PLAN, KITCHEN, ACCESS, CONFIG |
| Version | bigint NOT NULL DEFAULT 0 | Monotonic counter; +1 mỗi lần BumpAsync |
| UpdatedAt | timestamp(3) NOT NULL | |
| UpdatedBySource | varchar(100)? | Annotation cuối — vd "Uom.Create(id=11)", "PriceEntries.Upsert(variantId=5)" |

### Atomic bump SQL

Triển khai trong `VersionService.BumpAsync` — `file:Infrastructure/Versioning/VersionService.cs`:

```sql
INSERT INTO domain_versions (scope, version, updated_at, updated_by_source)
VALUES (@scope, 1, @now, @source)
ON CONFLICT (scope) DO UPDATE
  SET version = domain_versions.version + 1,
      updated_at = @now,
      updated_by_source = @source;
```

Postgres `ON CONFLICT DO UPDATE` là atomic per row → 2 handler concurrent bump cùng scope đều thành công, version = N+2.

**Scope key design (v1 flat enum, không id namespacing):**
- flat enum (không có `FLOOR_PLAN:42`) — đơn giản tối đa, ít traffic dư không đáng kể với polling 5-30s
- varchar(50) để mở đường v2 cho mở rộng dạng `FLOOR_PLAN:42` nếu cần per-counter sau này — không phải migration schema

**Không dùng cho:**
- Per-row poll (đã có UpdatedAt cột riêng).
- Per-ticket / per-user state (tốt nhất là per-row).

---

## 5. Catalog scopes v1

`VersionScopes` — `file:Application/Abstraction/Versioning/VersionScopes.cs`:

| Scope constant | Value | Granularity | Mục đích | Polled bởi |
|---|---|---|---|---|
| `VersionScopes.Menu` | `"MENU"` | Global | Bất kỳ thay đổi nào ảnh hưởng menu hiển thị | NextCashier menu, NextOrder menu, NextERP menu admin |
| `VersionScopes.Pricing` | `"PRICING"` | Global | Thay đổi PriceTable / Variant / Entry / DiscountPolicy | NextCashier (giá hiển thị), NextOrder |
| `VersionScopes.FloorPlan` | `"FLOOR_PLAN"` | Per Counter | Trạng thái sơ đồ bàn (Table.Status, Ticket mới mở/đóng, Reservation) | NextOrder floor plan, NextERP WinFloorPlan |
| `VersionScopes.Kitchen` | `"KITCHEN"` | Per Station | Routing / availability của station: rename, đổi Item.KitchenStationId, toggle out-of-stock | NextKitchen KDS board |
| `VersionScopes.Access` | `"ACCESS"` | Global | Role / Permission / StaffAccount thay đổi | NextERP WinUsers, mọi FE refresh permission claim |
| `VersionScopes.Config` | `"CONFIG"` | Global | ConfigValue thay đổi (VAT %, service charge %, ...) | Mọi FE — config ảnh hưởng tính tiền |

Reserved (chưa dùng):
| Scope | Granularity | Dùng khi |
|---|---|---|
| `INVENTORY` | Global | Khi build Area H — ItemStock có per-row poll, nhưng "danh sách item tồn thấp" cần aggregate |
| `MENU:<areaId>` | Per Area | v2 — nếu menu visibility per-Area thay đổi nhiều, split |

---

## 6. Quy tắc BUMP — bảng đầy đủ

Mỗi Command handler PHẢI bump scope tương ứng sau khi `SaveChanges` thành công (`versionService.BumpAsync(VersionScopes.<Scope>, source, ct)`).

### MENU scope

| Handler | Bump khi |
|---|---|
| `CreateUom` / `UpdateUom` / `DeleteUom` | Luôn bump (Uom đổi tên hiển thị → menu đổi) |
| `CreateItem` / `UpdateItem` / `DeleteItem` | Luôn |
| `CreateCategory` / `UpdateCategory` / `DeleteCategory` | Luôn |
| ItemCategory (ASSIGN/UNASSIGN) | Embedded trong `CreateItem` / `UpdateItem` (bulk replace) |
| `SetAreaMenuCategories` | Luôn — visibility per Area đổi |
| `CreateKitchenStation` / `UpdateKitchenStation` / `DeleteKitchenStation` | Luôn bump MENU (không condition) |
| `SetModifiers` | Luôn (Modifier là Item — xem CLAUDE.md §22) |
| `CreateChoiceCategory` / `UpdateChoiceCategory` / `DeleteChoiceCategory` | Luôn |
| `CreateSetMenu` / `UpdateSetMenu` / `DeleteSetMenu` | Luôn |

Lưu ý: **Update Item.IsActive=false → bump MENU** vì Item ẩn khỏi menu.

### MENU — danh sách event bump

Mọi event bên dưới đều bump `MENU` (không phụ thuộc id):

| # | Event | Source handler | Lý do |
|---|---|---|---|
| 1 | Uom CREATE | `CreateUom` | Đơn vị tính mới — Item form lấy được trong dropdown |
| 2 | Uom UPDATE (Code/Name/Description) | `UpdateUom` | Display name thay đổi → menu cần render lại |
| 3 | Uom UPDATE (IsActive=false) | `UpdateUom` | Bị retire → form Item ẩn khỏi dropdown |
| 4 | Uom DELETE | `DeleteUom` | Hiếm (chỉ delete khi chưa dùng) |
| 5 | Item CREATE | `CreateItem` | Món mới xuất hiện trong menu |
| 6 | Item UPDATE (mọi field hiển thị: Name/Code/Description/ImageUrl/BaseUomId) | `UpdateItem` | Menu hiển thị đổi |
| 7 | Item UPDATE (IsActive=false) | `UpdateItem` | Ẩn khỏi menu |
| 8 | Item UPDATE (IsStockable / HasRecipe / LowStockThreshold) | `UpdateItem` | Cảnh báo tồn kho hiển thị đổi |
| 9 | Item UPDATE (KitchenStationId routing) | `UpdateItem` | Chỉ bump `MENU` — KITCHEN bump chưa implement |
| 10 | Item DELETE | `DeleteItem` | Biến mất khỏi menu |
| 11 | Category CREATE | `CreateCategory` | Nhóm mới xuất hiện trong tree |
| 12 | Category UPDATE (Name/Description/Path/DisplayOrder) | `UpdateCategory` | Tree render lại |
| 13 | Category UPDATE (move/reorder parent) | `UpdateCategory` | Path tree đổi → mọi descendant đổi visibility |
| 14 | Category DELETE | `DeleteCategory` | Tree bớt nhánh |
| 15 | ItemCategory ASSIGN | Embedded trong `CreateItem` / `UpdateItem` | 1 Item gắn thêm nhóm — visibility theo Area cũng đổi |
| 16 | ItemCategory UNASSIGN | Embedded trong `CreateItem` / `UpdateItem` | 1 Item rời nhóm |
| 17 | AreaMenuCategory SET (bulk replace) | `SetAreaMenuCategories` | Area X được set toàn bộ nhóm hiển thị |
| 18 | — | — | (không có handler riêng — `SetAreaMenuCategories` xử lý) |
| 19 | KitchenStation CREATE | `CreateKitchenStation` | Station mới xuất hiện trong menu config |
| 20 | KitchenStation UPDATE (Name/Code/DisplayOrder) | `UpdateKitchenStation` | Display name của station xuất hiện trong menu config |
| 21 | KitchenStation DELETE | `DeleteKitchenStation` | Item phải re-route |
| 22 | Modifier CREATE / UPDATE / DELETE | `SetModifiers` (Modifier là Item — xem CLAUDE.md §22) | Lựa chọn add-on đổi |
| 23 | ChoiceCategory CREATE / UPDATE / DELETE | `*ChoiceCategory` | Nhóm lựa chọn (size, topping) đổi |
| 24 | ChoiceCategory ↔ Modifier SET (bulk replace) | `SetModifiers` | Tổ hợp choice đổi |
| 25 | SetMenu CREATE / UPDATE / DELETE | `*SetMenu` | Combo đổi cấu trúc |
| 26 | SetMenuDetail ADD/REMOVE | `*SetMenuDetail` | Main components / choice attach đổi |
| 27 | Item Availability TOGGLE (out-of-stock từ KDS) | `ToggleItemAvailability` | **Chưa implement** — handler chưa tồn tại |

### PRICING — danh sách event bump

| # | Event | Source handler |
|---|---|---|
| 1 | PriceTable CREATE | `CreatePriceTable` |
| 2 | PriceTable UPDATE (Name/Description/BeginDate/EndDate) | `UpdatePriceTable` |
| 3 | PriceTable UPDATE (IsActive toggle) | `UpdatePriceTable` |
| 4 | PriceTable DELETE | `DeletePriceTable` |
| 5 | PriceVariant CREATE (kèm PriceVariantArea junction nếu scope=subset) | `CreatePriceVariant` |
| 6 | PriceVariant UPDATE (Code/Name/condition Time/Day/Area + diff junction) | `UpdatePriceVariant` |
| 7 | PriceVariant UPDATE (IsActive toggle) | `UpdatePriceVariant` |
| 8 | PriceVariant DELETE | `DeletePriceVariant` |
| 9 | PriceEntry BULK UPSERT (grid pivot Save All) | `UpsertPriceEntries` — bump **1 lần** ở cuối khi có thay đổi thực sự (inserted/updated/deleted > 0) |
| 10 | DiscountPolicy CREATE | `CreateDiscountPolicy` |
| 11 | DiscountPolicy UPDATE (header + replace-all conditions) | `UpdateDiscountPolicy` |
| 12 | DiscountPolicy DELETE | `DeleteDiscountPolicy` |
| 13 | Discount APPLY (auto hoặc manual) | `ApplyDiscountPolicy` + `SendOrder` (auto-apply path) |
| 14 | Discount REMOVE | `RemoveDiscount` |

**Đã hợp nhất** (so với spec gốc):
- `PriceVariantArea` không có endpoint riêng — junction diff được thực hiện trong cùng `Create/UpdatePriceVariant` transaction (event #5, #6 đã cover).
- `PriceEntry` không có endpoint CRUD single — chỉ expose 2 endpoint: `GET .../entries` (list) + `PUT .../entries` (bulk upsert full-snapshot diff). UI grid pivot dùng Syncfusion Batch mode → 1 lần Save All bao trọn insert/update/delete (event #9).

### FLOOR_PLAN — danh sách event bump

| # | Event | Source handler | Lý do |
|---|---|---|---|
| 1 | Counter CREATE | `CreateCounter` | Floor plan cần Counter mới hiển thị |
| 2 | Counter UPDATE (Name/Note/DisplayOrder) | `UpdateCounter` | Label hiển thị đổi |
| 3 | Counter UPDATE (IsActive toggle) | `UpdateCounter` | Ẩn/hiện khỏi floor plan |
| 4 | Counter DELETE | `DeleteCounter` | Bớt 1 Counter |
| 5 | Area CREATE | `CreateArea` | Khu mới xuất hiện |
| 6 | Area UPDATE (mọi field) | `UpdateArea` | Render lại |
| 7 | Area DELETE | `DeleteArea` | Bớt 1 khu |
| 8 | Table CREATE | `CreateTable` | Bàn mới |
| 9 | Table UPDATE (Code/SeatCount/Description/AreaId/IsActive) | `UpdateTable` | Render lại bàn |
| 10 | Table DELETE | `DeleteTable` | Mất 1 bàn |
| 11 | Ticket OPEN tại bàn | `OpenTicket` | Table.Status `AVAILABLE → OCCUPIED` |
| 12 | Ticket CLOSE | `CloseTicket` | Table.Status `OCCUPIED → AVAILABLE` |
| 13 | Ticket TRANSFER TABLE | `TransferTicketTable` | 2 bàn cùng đổi status |
| 14 | Ticket CANCEL (chưa thanh toán) | `CancelTicket` | Table.Status về AVAILABLE |
| 15 | Reservation BOOK với BeginAt trong < N giờ tới | `CreateReservation` | Bàn được đặt → hiển thị badge "đã đặt" |
| 16 | Reservation ARRIVED (check-in) | `MarkReservationArrived` | Reservation gắn vào bàn thực tế |
| 17 | Reservation CANCEL (gần giờ) | `CancelReservation` | Hủy badge "đã đặt" |
| 18 | TableLock ACQUIRE / HEARTBEAT (new acquisition) | `AcquireTableLock` | Hiển thị ai đang thao tác bàn |
| 19 | TableLock RELEASE (row removed) | `ReleaseTableLock` | Hủy hiển thị lock |
| 20 | CartItem ADD / UPDATE / REMOVE | `AddCartItem` / `UpdateCartItem` / `RemoveCartItem` | Ticket có thay đổi → floor plan update badge |
| 21 | Order SEND to kitchen | `SendOrder` | Ticket có order → floor plan đổi trạng thái |

### KITCHEN — danh sách event bump

| # | Event | Source handler | Bump kèm |
|---|---|---|---|
| 1 | Order SENT (new order items for kitchen) | `SendOrder` | + `FLOOR_PLAN` |
| 2 | Ticket CLOSE | `CloseTicket` | + `FLOOR_PLAN` |
| 3 | OrderItem START COOK (PENDING → PROCESSING) | `StartCook` | + `FLOOR_PLAN` |
| 4 | OrderItem MARK READY (PROCESSING → READY) | `MarkReady` | + `FLOOR_PLAN` |
| 5 | OrderItem MARK DONE (READY → DONE) | `MarkDone` | + `FLOOR_PLAN` |
| 6 | OrderItem CANCEL (PENDING → CANCELLED) | `CancelOrderItem` | + `FLOOR_PLAN` |
| 7 | Khoá / mở khoá món theo khu | `LockItemArea`, `UnlockItemArea`, `UnlockAllItemAreas` | + `FLOOR_PLAN`, `MENU` |
| 8 | Khoá / mở khoá nguyên liệu | `LockIngredient`, `UnlockIngredient` | + `FLOOR_PLAN`, `MENU` |
| 9 | Nhập / xuất kho | `CreateStockMovement` | + `MENU` |

**Vì sao 7–9 phải bump KITCHEN**: màn Bếp poll **duy nhất** scope `KITCHEN`
(`KitchenPage.tsx` — `syncFromVersions(['KITCHEN'])`), và cả 6 reloader trên trang đó đăng ký theo
`KITCHEN`. Bảng khoá món, bảng khoá NVL và panel nguyên liệu đều đọc trạng thái khoá + tồn kho, nên
một event chỉ bump `MENU` sẽ **không bao giờ** tới được màn Bếp. Trước đây điều này khiến panel
nguyên liệu phải tự poll full payload mỗi 1.2s thay vì dựa vào version — đã gỡ.

**Chưa implement KITCHEN bump** (code chưa bump KITCHEN cho các event này):
- Item routing UPDATE (đổi KitchenStationId) — `UpdateItem` hiện chỉ bump `MENU`
- Item AVAILABILITY TOGGLE — `ToggleItemAvailability` handler chưa tồn tại

**Handler naming**: `StartCook`, `MarkReady`, `MarkDone`, `CancelOrderItem` (theo CLAUDE.md §24). Có cả Cashier variant (dùng table-lock) và Kitchen variant (gate theo station claim).

### ACCESS — danh sách event bump

| # | Event | Source handler |
|---|---|---|
| 1 | Role CREATE / UPDATE / DELETE | `CreateRole`, `UpdateRole`, `DeleteRole` — **implemented** |
| 2 | StaffAccount CREATE | `CreateStaffAccount` |
| 3 | StaffAccount UPDATE (FullName/RoleCode/IsActive/IsLocked) | `UpdateStaffAccount` |
| 4 | StaffAccount DELETE | `DeleteStaffAccount` — **chưa implement** |
| 5 | Permission SET (full-snapshot replace cho staff) | `SetStaffPermissions` |
| 6 | PageAccess SET (full-snapshot replace cho staff) | `SetStaffPageAccess` |
| 7 | Bulk Permission SET cho 1 Role | `SetRolePermissions` — **chưa implement** |
| — | ChangePassword | **KHÔNG** bump — per-user concern |
| — | Login / Logout | **KHÔNG** bump |

### CONFIG — danh sách event bump

| # | Event | Source handler | Ghi chú |
|---|---|---|---|
| 1 | ConfigValue UPDATE 1 key | `UpdateConfigValue` | **Chưa implement CONFIG bump** — handler chưa inject `IVersionService` |
| 2 | ConfigValue BULK UPDATE | `BulkUpdateConfigValues` | **Chưa implement** — handler chưa tồn tại |

### Event KHÔNG bump bất kỳ scope nào (per-row poll xử lý đủ)

| Event | Per-row poll handle qua |
|---|---|
| ShiftSession Open / Close | Per-user state — không cross-FE |
| TableLock HEARTBEAT (already mine, no status change) | No bump needed — just extends TTL, no UX change |
| Reservation CRUD xa hiện tại | Reservation list poll theo `?date=...&updatedSince=...` |
| AiNotification mark read / dismiss | Per-row poll AiNotification |
| StockMovement INSERT | Per-row poll ItemStock theo `?updatedSince=` |
| AuditLog INSERT | AuditLog không poll cross-FE — chỉ load on-demand khi mở panel |

---

## 7. API endpoint

### 7.1 GET versions — `GetVersionsEndpoint.cs` (`Api/Endpoints/System/Sync/GetVersionsEndpoint.cs`)

```
GET /api/sync/versions?scopes=MENU,FLOOR_PLAN,KITCHEN,PRICING
Authorization: Bearer <token>  (any authenticated user)

→ 200 ApiResult<{ versions: { [scope]: number } }>

{
  "isSuccess": true,
  "data": {
    "versions": {
      "MENU": 17,
      "FLOOR_PLAN": 42,
      "PRICING": 8
    }
  }
}
```

- Scope không tồn tại hoặc không known → filter out silently (xem `VersionScopes.IsKnown`)
- Scope không có row trong DB → version = 0
- `scopes` query param là comma-separated string. Nếu empty/null → trả về empty map
- Auth: **any authenticated user** (`.RequireAuthorization()` — không yêu cầu permission cụ thể)
- Handler filter qua `VersionScopes.IsKnown()` → unknown scopes bị bỏ qua (bảo vệ khỏi typo và future scope leak)
- Response **CỰC KỲ NHỎ** — không có data thực, chỉ snapshot version
- Cache-Control: no-cache (vì là polling)

### 7.2 Không có POST/PUT/DELETE

Version chỉ được sửa qua `IVersionService.BumpAsync` từ trong Command handler. **Không expose endpoint write** — Owner không bump trực tiếp.

---

## 8. Service interface BE

### IVersionService — `file:Application/Abstraction/Versioning/IVersionService.cs`

```csharp
namespace Rpom.Application.Abstraction.Versioning;

public interface IVersionService
{
    /// <summary>
    /// Atomic upsert: tăng version của scope lên 1. Idempotent-safe khi
    /// nhiều handler concurrent bump cùng scope.
    /// MUST be called AFTER SaveChangesAsync — never before.
    /// </summary>
    Task BumpAsync(string scope, string source, CancellationToken ct);

    /// <summary>Read current versions for given scopes; missing scopes → 0.</summary>
    Task<IReadOnlyDictionary<string, long>> GetAsync(IReadOnlyList<string> scopes, CancellationToken ct);
}
```

### Implementation — `file:Infrastructure/Versioning/VersionService.cs`

```csharp
internal sealed class VersionService(ApplicationDbContext dbContext, IDateTimeProvider clock) : IVersionService
{
    public Task BumpAsync(string scope, string source, CancellationToken ct)
    {
        DateTime now = clock.UtcNow;
        return dbContext.Database.ExecuteSqlInterpolatedAsync($@"
            INSERT INTO domain_versions (scope, version, updated_at, updated_by_source)
            VALUES ({scope}, 1, {now}, {source})
            ON CONFLICT (scope) DO UPDATE
              SET version = domain_versions.version + 1,
                  updated_at = {now},
                  updated_by_source = {source}
        ", ct);
    }

    public async Task<IReadOnlyDictionary<string, long>> GetAsync(
        IReadOnlyList<string> scopes, CancellationToken ct)
    {
        if (scopes.Count == 0) return new Dictionary<string, long>();

        var rows = await dbContext.DomainVersions
            .Where(x => scopes.Contains(x.Scope))
            .Select(x => new { x.Scope, x.Version })
            .ToListAsync(ct);
        var map = scopes.Distinct().ToDictionary(s => s, _ => 0L);
        foreach (var row in rows) map[row.Scope] = row.Version;
        return map;
    }
}
```

Note:
- `GetAsync` parameter là `IReadOnlyList<string>` (không phải `IEnumerable<string>`).
- Postgres UPSERT table name: **`domain_versions`** (plural).
- EF DbSet property: `dbContext.DomainVersions`.

### VersionScopes — `file:Application/Abstraction/Versioning/VersionScopes.cs`

```csharp
public static class VersionScopes
{
    public const string Menu = "MENU";
    public const string Pricing = "PRICING";
    public const string FloorPlan = "FLOOR_PLAN";
    public const string Kitchen = "KITCHEN";
    public const string Access = "ACCESS";
    public const string Config = "CONFIG";

    public static readonly IReadOnlyList<string> All = [Menu, Pricing, FloorPlan, Kitchen, Access, Config];
    public static bool IsKnown(string scope) => All.Contains(scope);
}
```

### Usage trong Command handler

```csharp
await dbContext.SaveChangesAsync(ct);
await versionService.BumpAsync(VersionScopes.Menu, $"Uom.Create(id={entity.Id})", ct);
return Result.Success(...);
```

**Hard rule**: bump SAU `SaveChangesAsync`, không bao giờ trước. Nếu rollback → không bump.

---

## 9. FE polling hook

### lib/api/sync.ts

```typescript
export interface VersionsResponse {
  versions: Record<string, number>;
}

export const syncApi = {
  getVersions: (scopes: string[]) =>
    http.get<VersionsResponse>("/api/sync/versions", {
      params: { scopes: scopes.join(",") },
    }),
};
```

### lib/http/useDomainVersion.ts

```typescript
"use client";
import { useEffect, useRef, useState } from "react";
import { syncApi } from "@/lib/api/sync";

/**
 * Poll version of given scopes every `intervalMs`. When any version changes,
 * call `onChange(changedScopes)` so caller can refetch heavy data.
 *
 * Caller maintains the heavy resource separately (e.g. via useResource).
 */
export function useDomainVersion(
  scopes: string[],
  onChange: (changedScopes: string[]) => void,
  intervalMs: number = 5000
) {
  const seenRef = useRef<Record<string, number>>({});

  useEffect(() => {
    let cancelled = false;
    const tick = async () => {
      const res = await syncApi.getVersions(scopes);
      if (cancelled || !res.isSuccess) return;
      const current = res.data.versions;
      const changed = Object.keys(current).filter(s => current[s] !== (seenRef.current[s] ?? 0));
      seenRef.current = current;
      if (changed.length) onChange(changed);
    };
    tick();                                      // immediate first poll
    const id = setInterval(tick, intervalMs);
    return () => { cancelled = true; clearInterval(id); };
  }, [scopes.join(","), intervalMs]);
}
```

### Usage trong WinFloorPlan

```tsx
const floorPlan = useResource(() => floorPlanApi.get(counterId), { deps: [counterId] });

useDomainVersion(
  ["FLOOR_PLAN"],
  (changed) => {
    if (changed.length) floorPlan.reload();
  },
  3000   // 3s — operational tightness
);
```

### Usage trong WinItem (menu admin)

```tsx
const items = useResource(() => itemsApi.list());

useDomainVersion(
  ["MENU"],
  () => items.reload(),
  30_000   // 30s — Owner ít edit Item liên tục
);
```

---

## 10. Polling intervals đề xuất

| Scope | Interval | Lý do |
|---|---|---|
| `FLOOR_PLAN` | **3s** | Order staff thấy bàn occupy/free realtime |
| `KITCHEN` | **10s** | Routing/availability ít đổi nhưng chef cần thấy out-of-stock kịp |
| Per-row Ticket / CartItem / OrderItem | **2s** | Multi-staff edit tight |
| KDS OrderItem board (per-row) | **2s** | Bếp workflow tight — đơn món status flip nhanh |
| `MENU` | **30s** | Owner edit hiếm |
| `PRICING` | **30s** | Đổi giá hiếm |
| `ACCESS` | **60s** | Đổi quyền rất hiếm |
| `CONFIG` | **60s** | Đổi config rất hiếm |
| AiNotification (per-row) | **15s** | Push nhưng không khẩn |

Adjust sau khi đo. Mọi interval đều có thể override per-component.

---

## 11. Cost analysis

### Mỗi FE client

100 client × 1 poll mỗi 3-5s cho `FLOOR_PLAN` + 1 poll mỗi 30s cho `MENU`:
- Floor plan: 100 × 0.2 req/s = **20 req/s**
- Menu: 100 × 0.033 req/s = **3.3 req/s**

Tổng < 25 req/s — nhẹ với Postgres + ASP.NET Core.

### Mỗi request

- Query 1 row PK lookup theo Scope = O(log n), microseconds
- Response body ~50 bytes JSON
- Không có data nặng

### Mỗi bump

1 atomic UPDATE = microseconds. Bump trên hot path (Owner save Item) không cảm nhận được.

### So với poll từng bảng

Nếu không có `domain_versions`, FE phải poll Item + Category + Uom + ... 8 bảng cho menu → 8x request, mỗi cái scan với UpdatedAt cursor. Tổng ~200 req/s.

→ `domain_versions` giảm **10x traffic** + cho FE 1 nguồn truth duy nhất "menu đã đổi chưa".

---

## 12. Edge cases

| Tình huống | Hành vi |
|---|---|
| Scope chưa tồn tại | `GetAsync` trả 0. FE so sánh `current(0)` vs `seen(0)` → không có thay đổi. OK |
| Server restart | Version persist ở DB. Bump tiếp tục từ N. FE re-init từ 0 → tick đầu tiên thấy "đổi" → refetch. Self-healing. |
| FE restart | `seenRef.current = {}`. Tick đầu thấy version 17, fire `onChange(["MENU"])`. FE refetch. Đúng — vì FE chưa có data sau restart. |
| Bump khi không có ai poll | Vô hại — chỉ tốn 1 UPDATE row. |
| 2 handler bump đồng thời cùng scope | Postgres UPDATE atomic → cả 2 thành công, version + 2. Nhân quả đúng. |
| Bump nhưng SaveChanges fail | Bump nằm SAU SaveChanges trong handler → SaveChanges fail thì bump không chạy. OK. |
| Bump thành công nhưng client crash trước khi gọi → version đã tăng. FE tiếp theo poll thấy version mới → refetch. Không mất gì. |
| Version overflow bigint | 2^63 bump. Không thực tế. |
| Clock skew giữa FE / BE | Version là integer, không phụ thuộc clock. UpdatedAt chỉ dùng để debug. |
| Poll lúc đang bump | Snapshot isolation Postgres → poll thấy giá trị consistent (trước hoặc sau bump). Không thấy partial. |
| Unknown scope trong request | `GetVersions` handler filter qua `VersionScopes.IsKnown()` → silently bỏ qua. |

---

## 13. Anti-patterns CẤM

| ❌ Anti-pattern | ✅ Đúng |
|---|---|
| FE tự bump version qua endpoint riêng | Chỉ BE bump qua `IVersionService.BumpAsync` |
| Bump SCOPE không liên quan để "trigger refresh chung" | Bump ĐÚNG scope, FE chỉ subscribe scope nó cần |
| Bump trước `SaveChanges` | Bump SAU SaveChanges thành công — nếu rollback thì không bump |
| Đặt version vào JWT | Version đổi mỗi giây — không hợp với token TTL dài |
| Poll mọi scope trong 1 hook | Mỗi window/route chỉ subscribe scope nó cần |
| Refetch toàn bộ DB khi 1 scope bump | Chỉ refetch view của scope đó |
| Dùng `domain_versions` thay cho `UpdatedAt` per-row | 2 cơ chế khác nhau — không thay thế lẫn nhau |
| Bump trong hot path 1000x/s | Aggregate handler trước (vd batch save), bump 1 lần |

---

## 14. Roadmap implementation

| Stage | Việc | Effort |
|---|---|---|
| **0** | DBML + Domain `DomainVersion` entity + EF config + migration | 30 phút |
| **1** | `IVersionService` interface + implementation + DI registration | 30 phút |
| **2** | `GET /api/sync/versions` endpoint | 20 phút |
| **3** | `VersionScopes` static catalog | 10 phút |
| **4** | Retrofit Uom/Counter/Area/Table CRUD handlers → bump scope đúng | 30 phút |
| **5** | FE: `lib/api/sync.ts` + `useDomainVersion` hook | 30 phút |
| **6** | Wire vào WinUom/WinCounter/WinArea/WinTable: poll + reload on bump | 20 phút |
| **7** | Smoke test: edit Uom ở tab 1, tab 2 thấy refresh trong 30s | 15 phút |

Tổng ~3 giờ implement + test.

---

## 15. Tóm gọn 3 ý cần nhớ

1. **2 paradigm**: per-row UpdatedAt cho transactional, aggregate `domain_versions` cho cross-row.
2. **Catalog scope cố định**: MENU / PRICING / FLOOR_PLAN / KITCHEN / ACCESS / CONFIG (6 hằng số flat, file `VersionScopes.cs`). Không tạo scope ad-hoc.
3. **Bump SAU SaveChanges** trong Command handler. FE poll → so sánh local cache → nếu đổi thì refetch full data.

---

## 16. Trả lời câu hỏi gốc của bạn

> "Cần 1 bảng để lưu trữ được version của sơ đồ bàn vì không thể check mọi version của table được"
✅ Đúng. `FLOOR_PLAN` scope.

> "OrderItem/CartItem thì có thể check version riêng từng cái được"
✅ Đúng. Per-row UpdatedAt cursor — đã có cột sẵn trong schema.

> "Menu cũng cần check version bằng 1 value nào đó trong table version"
✅ Đúng. `MENU` scope global trong v1. v2 có thể tách `MENU:<areaId>` nếu cần.

> "Tạo sẵn các method để update cái version của menu/table"
✅ `IVersionService.BumpAsync(scope, source)` — gọi cuối mỗi Command handler relevant.

> "FE biết version mới → recall API"
✅ `useDomainVersion(scopes, onChange, interval)` hook. Tick poll → so sánh seenRef → fire onChange → caller (vd `useResource`) gọi reload.

---

## 17. Version Scope Bumps — Full Matrix

| Handler / Action | FLOOR_PLAN | KITCHEN | PRICING | MENU | ACCESS | CONFIG |
|---|---|---|---|---|---|---|
| OpenTicket | ✅ | — | — | — | — | — |
| CloseTicket | ✅ | ✅ | — | — | — | — |
| MergeTicket | ✅ | ✅ | ✅ | — | — | — |
| SplitTicket | ✅ | ✅ | ✅ | — | — | — |
| AddCartItem | ✅ | — | — | — | — | — |
| UpdateCartItem | ✅ | — | — | — | — | — |
| RemoveCartItem | ✅ | — | — | — | — | — |
| SendOrder | ✅ | ✅ | ✅* | — | — | — |
| StartCook | ✅ | ✅ | — | — | — | — |
| MarkReady | ✅ | ✅ | — | — | — | — |
| MarkDone | ✅ | ✅ | — | — | — | — |
| CancelOrderItem | ✅ | ✅ | — | — | — | — |
| ApplyDiscount | — | — | ✅ | — | — | — |
| RemoveDiscount | — | — | ✅ | — | — | — |
| AcquireTableLock | ✅ | — | — | — | — | — |
| ReleaseTableLock | ✅ | — | — | — | — | — |
| TransferTable | ✅ | — | — | — | — | — |
| CancelTicket | ✅ | — | — | — | — | — |
| Reservation CRUD | ✅ | — | — | — | — | — |
| Item CRUD | — | — | — | ✅ | — | — |
| Category CRUD | — | — | — | ✅ | — | — |
| Uom CRUD | — | — | — | ✅ | — | — |
| KitchenStation CRUD | — | — | — | ✅ | — | — |
| ChoiceCategory CRUD | — | — | — | ✅ | — | — |
| SetModifiers | — | — | — | ✅ | — | — |
| SetAreaMenuCategories | — | — | — | ✅ | — | — |
| SetMenu (Upsert/Delete) | — | — | — | ✅ | — | — |
| BomLine CRUD | — | — | — | ✅ | — | — |
| UomConversion CRUD | — | — | — | ✅ | — | — |
| PriceTable / Variant / Entry CRUD | — | — | ✅ | — | — | — |
| DiscountPolicy CRUD | — | — | ✅ | — | — | — |
| Payment handlers | ✅ | — | ✅ | — | — | — |
| StaffAccount CRUD | — | — | — | — | ✅ | — |
| SetStaffPermissions | — | — | — | — | ✅ | — |
| UpdateRoundingConfig | — | — | — | — | — | ✅ |

\* PRICING only bumped when SendOrder auto-applies a discount policy.
