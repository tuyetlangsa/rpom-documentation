# RPOM Pricing — Spec thiết kế bảng giá (Phương án A)

> **Reconciled 2026-07-04** against Rpom.Domain + Application handlers.
> Tài liệu spec cho cơ chế bảng giá của RPOM. Mục tiêu: 1 thời điểm 1 (Item, Area) → 1 giá deterministic. Owner cài đặt giá riêng theo tổ hợp **Area × Day × Time**.

---

## 1. Mục tiêu

Owner cần cấu hình giá khác nhau cho:

- **1 hoặc nhiều khu** (Area) — VIP, phòng riêng, sảnh chính, ...
- **1 hoặc nhiều thứ** (Day-of-week) — Mon-Fri, weekend, Mon+Thu, ...
- **Khung giờ trong ngày** (Time window) — 14:00-17:00 Happy Hour, 11:00-14:00 Lunch, ...

Yêu cầu hệ thống:

1. Owner tạo **ít cấu hình**, mỗi cấu hình cover được nhiều combo (multi-area + multi-day + 1 time window)
2. Khi tính giá runtime, hệ thống chọn **đúng 1 giá** cho mỗi (Item, Area, thời điểm) — không nhập nhằng
3. Validator chặn cấu hình mâu thuẫn ngay lúc Owner save, không để dồn lỗi đến runtime

---

## 2. Mô hình 3 lớp

```
PriceTable      — Container chiến lược (vd "Giá 2026", "Giá Tết 2026")
   ↓
PriceVariant    — Cột giá có condition (Area × Day × Time)
   ↓
PriceEntry      — Cell giá: (Variant, Item) → Price
```

### 2.1 PriceTable

Entity: `Rpom.Domain.Menu.PriceTable` — `file:PriceTable.cs`

| Cột | Kiểu | Ghi chú |
|---|---|---|
| Id | int PK | |
| Code | string(20) | "PT_2026", "PT_TET_2026" — unique, case-insensitive |
| Name | string(150) | "Chiến lược giá 2026" |
| Description | string(500)? | Ghi chú strategy |
| BeginDate | DateOnly? | Validity start cấp strategy |
| EndDate | DateOnly? | Validity end cấp strategy |
| IsActive | bool (default true) | Disable cả strategy = disable hết variant trong nó |
| CreatedAt | datetime2(3) | |
| UpdatedAt | datetime2(3) | |

Navigation: `PriceVariants` — `ICollection<PriceVariant>`.

### 2.2 PriceVariant

Entity: `Rpom.Domain.Menu.PriceVariant` — `file:PriceVariant.cs`

| Cột | Kiểu | Ý nghĩa |
|---|---|---|
| Id | int PK | |
| PriceTableId | int FK | Strategy cha — cascade delete |
| Code | string(20) | "V_DEFAULT", "V_HH_VIP", unique trong table, case-insensitive |
| Name | string(100) | "Happy Hour VIP T2-T5" |
| Description | string(500)? | Ghi chú variant |
| **BeginTime** | TimeOnly? | Giờ bắt đầu (inclusive). NULL = mọi giờ |
| **EndTime** | TimeOnly? | Giờ kết thúc (exclusive). NULL = mọi giờ |
| **DayMask** | int? | Bitmask thứ (1..127). NULL = mọi ngày |
| **AppliesToAllAreas** | bool (default **true**) | true = mọi area. false = chỉ area trong junction |
| IsActive | bool (default true) | |
| CreatedAt | datetime2(3) | |
| UpdatedAt | datetime2(3) | |

**Specificity** — computed property (not persisted):
```
(BeginTime is not null || EndTime is not null ? 1 : 0)
+ (DayMask is not null ? 1 : 0)
+ (AppliesToAllAreas ? 0 : 1)
```
Giá trị: **0 → 3**.

**Đã loại bỏ so với thiết kế cũ:**
- ❌ `Priority` — thay bằng most-specific-wins
- ❌ `DaysOfWeek` CSV — thay bằng bitmask int (dùng AND operator)
- ❌ `BeginDate`/`EndDate` cấp variant — kế thừa từ PriceTable

### 2.3 PriceVariantArea (junction)

Entity: `Rpom.Domain.Menu.PriceVariantArea` — `file:PriceVariantArea.cs`

Chỉ tồn tại row khi `AppliesToAllAreas = false`. Composite PK `(PriceVariantId, AreaId)`.

| Cột | Kiểu |
|---|---|
| PriceVariantId | int FK PK |
| AreaId | int FK PK |
| CreatedAt | datetime2(3) |

### 2.4 PriceEntry

Entity: `Rpom.Domain.Menu.PriceEntry` — `file:PriceEntry.cs`

| Cột | Kiểu | Ý nghĩa |
|---|---|---|
| Id | int PK | |
| PriceVariantId | int FK | |
| ItemId | int FK | |
| Price | decimal(18,2) | Giá cho (Variant, Item) — **pre-VAT, pre-SC** |
| IsVatIncluded | bool | true = giá `Price` đã gồm VAT (BE sẽ strip khi tính) |
| CreatedAt | datetime2(3) | |
| UpdatedAt | datetime2(3) | |

UNIQUE `(PriceVariantId, ItemId)` — mỗi (variant, item) 1 row. ⚠️ Chưa verify — cần kiểm tra EF config (`HasIndex().IsUnique()`) trong migration để đảm bảo unique constraint ở DB.

---

## 3. Quy ước DayMask

Bitmask 7 bit cho 7 thứ (khớp enum `DayOfWeek` offset: Monday = bit 0):

| Bit | Giá trị | Thứ |
|---|---|---|
| 0 | 1 | Thứ 2 |
| 1 | 2 | Thứ 3 |
| 2 | 4 | Thứ 4 |
| 3 | 8 | Thứ 5 |
| 4 | 16 | Thứ 6 |
| 5 | 32 | Thứ 7 |
| 6 | 64 | Chủ nhật |

**Ví dụ cấu hình thường gặp:**

| Owner muốn | DayMask |
|---|---|
| Cả tuần | NULL (hoặc 127) |
| Mon-Fri (weekday) | `1+2+4+8+16 = 31` |
| Sat-Sun (weekend) | `32+64 = 96` |
| Mon + Thu | `1+8 = 9` |
| Chỉ Chủ nhật | `64` |

**Check ngày match variant (trong `MenuPriceResolver`):**
```
dayBit = 1 << ((DayOfWeek + 6) % 7)   -- Mon=bit0=1, ..., Sun=bit6=64
match = (DayMask == NULL) OR ((DayMask AND dayBit) != 0)
```

---

## 4. Quy ước Time window

- `BeginTime` **inclusive**, `EndTime` **exclusive** → `BeginTime ≤ now < EndTime`
- Cả 2 NULL → áp dụng cả ngày
- Không hỗ trợ window vắt qua nửa đêm trong 1 variant (vd 22:00-02:00). Nếu cần, tạo 2 variant: 22:00-23:59.999 và 00:00-02:00. TimeOnly trong .NET không hỗ trợ 24:00 nên variant 1 dùng 23:59.999 làm EndTime.

---

## 5. Specificity — cách tính

Đếm số chiều variant **có specify** (non-NULL / non-AllAreas):

```
specificity(v) = 
    (BeginTime != NULL OR EndTime != NULL ? 1 : 0)     -- chiều Time
  + (DayMask != NULL ? 1 : 0)                          -- chiều Day
  + (AppliesToAllAreas == false ? 1 : 0)               -- chiều Area
```

Giá trị: **0 → 3**.

| Variant | Time | Day | Area | Spec |
|---|---|---|---|---|
| V_DEFAULT | NULL | NULL | AllAreas | **0** |
| V_VIP | NULL | NULL | [VIP] | **1** |
| V_HH | 14:00-17:00 | NULL | AllAreas | **1** |
| V_WEEKDAY | NULL | 31 (Mon-Fri) | AllAreas | **1** |
| V_HH_WEEKDAY | 14:00-17:00 | 31 | AllAreas | **2** |
| V_HH_VIP | 14:00-17:00 | NULL | [VIP] | **2** |
| V_HH_VIP_WEEKDAY | 14:00-17:00 | 31 | [VIP] | **3** |

---

## 6. Use case ví dụ

### Use case 1 — Bảng giá thường (catch-all)

Owner tạo `V_DEFAULT`: NULL time, NULL day, AllAreas → spec 0.
PriceEntry: giá menu in cho từng Item.

→ Áp dụng 24/7, mọi area. Là fallback cuối cùng.

### Use case 2 — Happy Hour bia, mọi khu, Mon-Fri 14:00-17:00

1 variant `V_HH_BIA`:
- BeginTime=14:00, EndTime=17:00
- DayMask=31 (Mon-Fri)
- AppliesToAllAreas=true
- Spec = 2

PriceEntry: chỉ các Item bia, giá giảm 30%.

### Use case 3 — Khu VIP và Lầu 2, Thứ 2 + Thứ 5, 14:00-17:00

1 variant `V_HH_VIP_T25`:
- BeginTime=14:00, EndTime=17:00
- DayMask=9 (Mon=1 + Thu=8)
- AppliesToAllAreas=false
- PriceVariantArea: [VIP, Lau2]
- Spec = 3

PriceEntry: các Item áp dụng.

### Use case 4 — Phụ thu VIP suốt cả tuần

1 variant `V_VIP`:
- BeginTime=NULL, EndTime=NULL
- DayMask=NULL
- AppliesToAllAreas=false
- PriceVariantArea: [VIP]
- Spec = 1

PriceEntry: tất cả Item +15%.

---

## 7. Validator save-time (quy tắc cấu hình)

Khi Owner tạo/sửa variant, handler ứng dụng kiểm tra các điều kiện sau. Code: `OverlapChecker.cs` + handler `CreatePriceVariant.cs` / `UpdatePriceVariant.cs`.

### 7.1 UNIQUE constraint (Code trong PriceTable)

Case-insensitive — handler check `v.Code.ToLower() == codeLower`. Lỗi: `PriceVariantErrors.CodeDuplicate`.

### 7.2 TimeRange hợp lệ

- Cả 2 NULL = whole-day (OK)
- 1 trong 2 NULL = **Error** (`TimeRangeInvalid`)
- Cả 2 set nhưng `Begin ≥ End` = **Error** (`TimeRangeInvalid`)

### 7.3 DayMask hợp lệ

- Nếu có giá trị: phải trong `1..127` (`DayMaskInvalid`)

### 7.4 Area scope

- `AppliesToAllAreas=true` → `AreaIds` phải rỗng, nếu không → `AreaListMustBeEmpty`
- `AppliesToAllAreas=false` → phải có ≥ 1 area trong `AreaIds`, nếu không → `AreaListRequired`
- Tất cả `AreaId` phải tồn tại trong DB, nếu không → `AreaNotFound`

### 7.5 Không 2 variant **cùng specificity** mà có thể **cùng match 1 context**

2 variant A, B xung đột khi:

```
specificity(A) == specificity(B)
AND TimeOverlap(A, B)
AND DayOverlap(A, B)
AND AreaOverlap(A, B)
```

Với:

- **TimeOverlap** (`OverlapChecker.TimeOverlap`): NULL ở bất kỳ bên = match all. Ngược lại check `A.Begin < B.End AND B.Begin < A.End`
- **DayOverlap** (`OverlapChecker.DayOverlap`): NULL = match all. Ngược lại `(A.DayMask AND B.DayMask) != 0`
- **AreaOverlap** (`OverlapChecker.AreaOverlap`): `AllAreas` ở bất kỳ bên = match all. Ngược lại 2 tập area phải có giao

**Nếu xung đột → reject save** với message `OverlapConflict(conflictingCode)`.

### 7.6 Chỉ 1 variant spec=0 (V_DEFAULT) mỗi PriceTable

Nếu đã tồn tại 1 variant spec=0, không tạo/thêm được variant spec=0 thứ 2. Lỗi: `DefaultVariantExists`.

---

## 8. Resolution runtime

Triển khai tại `MenuPriceResolver.ResolveAsync()` — `file:MenuPriceResolver.cs`.

```
Input:  AreaId = X, at = DateTime
Output: Dictionary<ItemId, ResolvedPrice>

1. Active PriceTable:
   - IsActive=true
   - (BeginDate == NULL OR BeginDate <= today)
   - (EndDate == NULL OR today <= EndDate)
   - Tie-break: có BeginDate beats không, newest BeginDate, newest CreatedAt
   - Không có → return NoActivePriceTable error

2. Filter PriceVariant trong PriceTable đang active, IsActive=true, mà:
   - TimeMatch:  v.BeginTime IS NULL OR (v.BeginTime <= time AND time < v.EndTime)
   - DayMatch:   v.DayMask IS NULL OR ((v.DayMask AND dayBit(now)) != 0)
   - AreaMatch:  v.AppliesToAllAreas OR EXISTS PriceVariantArea (v.Id, areaId)

3. JOIN PriceEntry → giữ variant có entry cho Item

4. Per Item: ORDER BY specificity DESC, CreatedAt DESC → TOP 1
   → ResolvedPrice(Price, IsVatIncluded)
```

**Important**: Items không có price entry nào match → không xuất hiện trong response dictionary. `GetMenu` handler drop những item không có price (silently hidden — Owner phải cấu hình đủ).

---

## 9. Bảng so sánh các trường hợp

### 9.1 Hành vi tại runtime — nhiều variant cùng match

Giả sử Owner đã tạo 4 variant trong PriceTable PT_2026:

| Variant | Time | Day | Area | Spec |
|---|---|---|---|---|
| V_DEFAULT | — | — | AllAreas | 0 |
| V_VIP | — | — | [VIP] | 1 |
| V_HH | 14:00-17:00 | Mon-Fri (31) | AllAreas | 2 |
| V_HH_VIP | 14:00-17:00 | Mon-Fri (31) | [VIP] | 3 |

| Context khách | Variants match | Winner | Lý do |
|---|---|---|---|
| Main, T2 10:00 | V_DEFAULT | V_DEFAULT | Chỉ 1 match |
| VIP, T2 10:00 | V_DEFAULT, V_VIP | V_VIP | Spec 1 > 0 |
| Main, T3 15:00 | V_DEFAULT, V_HH | V_HH | Spec 2 > 0 |
| VIP, T3 15:00 | V_DEFAULT, V_VIP, V_HH, V_HH_VIP | V_HH_VIP | Spec 3 cao nhất |
| Main, CN 15:00 | V_DEFAULT | V_DEFAULT | V_HH không match (CN) |
| VIP, CN 20:00 | V_DEFAULT, V_VIP | V_VIP | V_HH/V_HH_VIP không match |
| Main, T6 17:00 | V_DEFAULT | V_DEFAULT | V_HH không match (17:00 exclusive) |
| Main, T6 16:59 | V_DEFAULT, V_HH | V_HH | Trong window |

### 9.2 Validator — tổ hợp được phép vs bị reject

Bối cảnh: đang có `V_HH` (Time=14-17, Day=Mon-Fri, Area=All, spec=2). Owner thêm variant mới:

| Variant mới | Time | Day | Area | Spec | Validator |
|---|---|---|---|---|---|
| V_LUNCH | 11-14 | Mon-Fri | All | 2 | ✅ OK — Time disjoint |
| V_HH_WEEKEND | 14-17 | Sat-Sun | All | 2 | ✅ OK — Day disjoint |
| V_HH_VIP | 14-17 | Mon-Fri | [VIP] | 3 | ✅ OK — khác spec |
| V_DINNER | 17-22 | Mon-Fri | All | 2 | ✅ OK — Time disjoint (17 exclusive) |
| V_HH_2 | 15-18 | Mon-Wed | All | 2 | ❌ REJECT — Time overlap, Day overlap (Mon-Wed ⊂ Mon-Fri), Area overlap (All-All) |
| V_HH_LATE | 16-19 | Mon-Fri | All | 2 | ❌ REJECT — 3 chiều overlap |
| V_VIP | NULL | NULL | [VIP] | 1 | ✅ OK — khác spec (1 vs 2) dù runtime sẽ cùng match |
| V_DEFAULT_2 | NULL | NULL | All | 0 | ❌ REJECT — đã có V_DEFAULT spec 0 |

### 9.3 Cùng specificity nhưng disjoint → OK

| A | B | Disjoint ở chiều nào | Hợp lệ? |
|---|---|---|---|
| Time 14-17, All, All | Time 11-14, All, All | Time | ✅ |
| Mon-Fri, Time NULL, All | Sat-Sun, Time NULL, All | Day | ✅ |
| [VIP], NULL, NULL | [Main], NULL, NULL | Area | ✅ |
| Time 14-17, Mon-Fri, All | Time 14-17, Sat-Sun, All | Day | ✅ |
| Time 14-17, Mon-Fri, [VIP] | Time 14-17, Mon-Fri, [Main] | Area | ✅ |

### 9.4 Edge case NULL = wildcard "all"

| A | B | Overlap? | Lý do |
|---|---|---|---|
| Time NULL, Mon, All | Time 14-17, NULL, All | Time match all + Day match all → ✅ overlap | NULL ăn mọi value |
| NULL, Mon-Fri, All | NULL, Sat-Sun, All | Day disjoint → ❌ không overlap | NULL Time không cứu được Day disjoint |
| 14-17, NULL, [VIP] | 14-17, NULL, [Main] | Area disjoint → ❌ không overlap | |
| NULL, NULL, [VIP] | NULL, NULL, [Main] | Area disjoint → ❌ không overlap | spec=1 cả 2 nhưng Area khác |

### 9.5 Phân biệt 2 loại "trùng" tại runtime

| Loại trùng | Ví dụ | Phương án A xử lý |
|---|---|---|
| **Khác spec, cùng match** | V_DEFAULT (spec 0) + V_VIP (spec 1) đều match khách VIP | ✅ OK — Most-specific-wins, V_VIP thắng |
| **Cùng spec, cùng match** | V_HH (Mon-Fri 14-17) + V_LUNCH_LATE (Mon-Wed 13-15) cùng spec 2, chồng nhau | ❌ Validator reject ngay lúc save |
| **Cùng spec, disjoint** | V_HH (Mon-Fri 14-17) + V_HH_WEEKEND (Sat-Sun 14-17) cùng spec 2 nhưng Day disjoint | ✅ OK |

---

## 10. Cheatsheet cho Owner

| Tình huống | Cách cấu hình |
|---|---|
| Catch-all giá menu thường | 1 variant V_DEFAULT spec 0 — không condition gì |
| Happy Hour bia tất cả khu, T2-T6 | 1 variant: Time=14-17, Day=31, AllAreas. PriceEntry chỉ cho bia |
| Phụ thu VIP 24/7 | 1 variant: Time=NULL, Day=NULL, [VIP]. PriceEntry +15% |
| Happy Hour CHỈ VIP, T2 + T5 | 1 variant: Time=14-17, Day=9, [VIP] |
| Happy Hour khu VIP + Lầu 2, T2-T6 | 1 variant: Time=14-17, Day=31, [VIP, Lau2] |
| Combo trưa tất cả khu, Mon-Fri | 1 variant: Time=11-14, Day=31, AllAreas. PriceEntry chỉ cho các combo |
| Giá Tết toàn menu | Tạo PriceTable PT_TET với BeginDate-EndDate. Cấu hình variant trong đó. Khi Tết: tắt PT_2026, bật PT_TET |

---

## 11. FAQ

**Q1: Nếu Owner cố ý tạo 2 variant trùng để layer giá thì sao?**

A: Validator chỉ chặn 2 variant **cùng spec**. Nếu Owner muốn override, **thêm chiều specify** để spec cao hơn → tự động thắng. Vd: V_HH spec 2 + V_HH_VIP spec 3 → khách VIP hưởng V_HH_VIP, khách thường hưởng V_HH.

**Q2: Nếu Item không có PriceEntry trong variant thắng thì sao?**

A: Resolution filter chỉ giữ variant có `EXISTS PriceEntry(v.Id, itemId)`. Nếu không có variant nào match Item này → Item không xuất hiện trong menu response (silently hidden). Owner phải đảm bảo mọi Item đều có entry ở V_DEFAULT.

**Q3: Item có thể có giá khác nhau trong các variant của cùng 1 PriceTable không?**

A: Có. Bia Tiger có thể 50k ở V_DEFAULT, 35k ở V_HH, 60k ở V_VIP. Đó là điểm mạnh của design "1 cell = 1 giá tuyệt đối".

**Q4: Window vắt qua nửa đêm (22:00 hôm nay → 02:00 hôm sau)?**

A: Không hỗ trợ trong 1 variant. Tạo 2 variant: 22:00-23:59.999 và 00:00-02:00 với cùng PriceEntry. Validator sẽ pass vì disjoint Time. TimeOnly không hỗ trợ 24:00 nên variant 1 dùng 23:59.999 làm EndTime.

**Q5: Resolution không tìm thấy variant nào match (kể cả V_DEFAULT)?**

A: `MenuPriceResolver` trả về `PriceTableId = null`. `GetMenu` handler trả về `NoActivePriceTable` error. UI nên cảnh báo Owner ngay từ màn PriceTable detail nếu thiếu V_DEFAULT.

**Q6: 2 PriceTable cùng active (vd PT_2026 và PT_TET) thì sao?**

A: `MenuPriceResolver` chọn đúng 1 table: table có BeginDate beats open-ended, newest BeginDate, newest CreatedAt. Nếu cần 2 PriceTable cùng active, có thể thêm dimension nữa cho PriceTable (vd Branch, Channel) — phạm vi v2.

---

## 12. Discount Overlay

Discount là overlay trên pricing engine. Base price (PriceEntry) resolved trước, discount applied sau tại `TicketRecomputeService`.

### 12.1 Discount Policy Model

Entity: `DiscountPolicy` (`Rpom.Domain.Operations`), 2 types:

| Type | Trigger | Scope |
|---|---|---|
| `TICKET_THRESHOLD` | `Ticket.Subtotal >= ThresholdAmount` | Toàn ticket — `TicketDiscountPercent` |
| `QUANTITY_ITEM` | Σ quantity của 1 Item >= QuantityThreshold | Chỉ dòng matching Item — `LineDiscountPercent` |

Mỗi policy có 1..N `DiscountPolicyCondition`. Mỗi condition có `ApplyType`: `PERCENT` hoặc `FIXED`. Với `FIXED`, giá trị là số tiền VND cố định.

### 12.2 Evaluation Pipeline

```
Policy attached to Ticket (Ticket.DiscountPolicyId)
  ↓
TicketRecomputeService gọi DiscountResolver.Resolve()
  ↓
DiscountEvaluator.Evaluate() — pure function, không DB
  ├─ Check DaysOfWeek gate (CSV "1..7")
  ├─ Check từng condition:
  │    TICKET_THRESHOLD: ticketSubtotal >= ThresholdAmount
  │    QUANTITY_ITEM: Σqty(ItemId) >= QuantityThreshold
  └─ Pick condition có DiscountValue cao nhất
  ↓
DiscountResolver re-derive percent:
  ├─ PERCENT → giá trị giữ nguyên (cap ≤ 100%)
  └─ FIXED → % = fixedValue / currentSubtotal × 100 (cap ≤ 100%)
      - TICKET_THRESHOLD: chia cho ticket subtotal
      - QUANTITY_ITEM: chia cho subtotal của matching Item
  ↓
Trả về (TicketDiscountPercent, LineDiscountPercent)
  ↓
PricingCalculator.ComputeLine() dùng percent, không dùng fixed amount
```

### 12.3 Application Timing

- **Auto-apply**: `SendOrder` handler gọi `TryAutoApplyDiscountAsync()`. Nếu có policy `IsAutoApply=true` match → apply policy → recompute.
- **Manual apply**: `POST /api/cashier/tickets/{ticketId}/discount-policy` — gọi `ApplyDiscountPolicy` handler. Body: `{ discountPolicyId: int }`. Only one policy at a time.
- **Remove**: `DELETE /api/cashier/tickets/{ticketId}/discount` → gỡ `DiscountPolicyId`, recompute.

### 12.4 Re-check trên mỗi recompute

Mỗi lần `TicketRecomputeService` chạy, nó re-evaluate policy đang attached:
- Nếu điều kiện không còn thoả (vd thêm món không đạt threshold) → gỡ policy (`DiscountPolicyId = null`).
- Percent re-derived từ FIXED amount (co giãn theo subtotal hiện tại).

### 12.5 1-Cấp Rule (trong `PricingCalculator.ComputeLine`)

```
lineDiscRaw = LineSubtotal × LineDiscountPercent / 100
ticketDiscRaw = LineSubtotal × TicketDiscountPercent / 100

Nếu |lineDiscRaw| >= |ticketDiscRaw|:
    LineDiscountAmount = round(lineDiscRaw), TicketDiscountAmount = 0
Ngược lại:
    LineDiscountAmount = 0, TicketDiscountAmount = round(ticketDiscRaw)

TotalDiscountAmount = LineDiscountAmount + TicketDiscountAmount
```

Trong practice không conflict — TICKET_THRESHOLD set `TicketDiscountPercent`, QUANTITY_ITEM set `LineDiscountPercent`, không bao giờ cả 2 cùng > 0.

### 12.6 Pricing Calculator (stateless)

`PricingCalculator.ComputeLine()` — `file:Abstraction/Pricing/PricingCalculator.cs`:

```
Input: LinePricingInput
  Quantity, UnitPrice (pre-VAT), ChoicePricePerUnit,
  VatPercent, ServiceChargePercent, ServiceChargeVatPercent,
  LineDiscountPercent, TicketDiscountPercent

Output: LinePricingResult
  LineSubtotal, LineDiscountAmount, TicketDiscountAmount,
  TotalDiscountAmount, ServiceChargeAmount,
  VatItemAmount, VatScAmount, VatAmount, LineTotal

Steps:
1. LineSubtotal = round(Qty × (UnitPrice + ChoicePricePerUnit))
2. Discount — 1-cấp (mục 12.5)
3. ServiceCharge = round(LineSubtotal × SC%)
4. VatItem = round((LineSubtotal − TotalDiscount) × Vat%)
5. VatSc = round(ServiceCharge × SCVat%)
6. VatAmount = VatItem + VatSc
7. LineTotal = round(LineSubtotal − TotalDiscount + ServiceCharge + Vat)
```

`PricingCalculator.ComputeHeader()` — rollup các line → header fields:
`Subtotal`, `LineDiscountTotal`, `TicketDiscountTotal`, `DiscountAmount`,
`ServiceChargeAmount`, `VatAmount`, `TotalAmount`, `RoundingAdjustment`.

### 12.7 Discount Domain Types

| Type | File | Values |
|---|---|---|
| DiscountType | `Domain/Operations/DiscountType.cs` | `TICKET_THRESHOLD`, `QUANTITY_ITEM` |
| DiscountApplyType | `Domain/Operations/DiscountApplyType.cs` | `PERCENT`, `FIXED` |
| DiscountResolver | `Application/Cashier/Pricing/DiscountResolver.cs` | Pure function re-derive percent |
| DiscountEvaluator | `Application/DiscountPolicies/DiscountEvaluator.cs` | Pure function — tìm condition match tốt nhất |

---

## 13. Chiến lược GET menu

Endpoint: `GET /api/cashier/menu?tableId=X` — `file:GetMenuEndpoint.cs`.
Handler: `GetMenu.cs` — `file:Cashier/GetMenu/GetMenu.cs`.

### 13.1 Pipeline

```
Input:  TableId = X
Output: Response(Categories + Items với giá đã resolve, SetMenu specs)

Step 1. Resolve Area từ Table (AreaId, ServiceChargePercent, SCVatPercent)
Step 2. Visible categories:
        - AreaMenuCategory junction → Category.Path
        - Filter tất cả category có Path.StartsWith(một trong các path của junction)
        - Include ancestor categories (parse Path → ancestor IDs)
Step 3. Items trong categories (ItemCategory junction) — chỉ active Items
Step 4. Resolve giá qua IMenuPriceResolver.ResolveAsync(areaId, now, itemIds)
        - Tự động chọn PriceTable theo date window + tie-break (mục 8)
        - Most-specific-variant-wins per Item
        - Items không có price → silently hidden (không vào response)
Step 5. MenuPricing.ComputePrices(price, isVatIncluded, vatPercent, rc):
        - isVatIncluded=true → basePrice = price / (1 + vat%)
        - isVatIncluded=false → displayPrice = price × (1 + vat%)
        - Return (BasePrice pre-VAT, DisplayPrice all-in)
Step 6. Stock availability: ItemStock (CurrentQty − ReservedQty > 0)
Step 7. ItemAreaLock: out-of-stock lock per (Item, Area)
Step 8. SetMenuSpecs: details, choice categories, modifiers
Step 9. Subtree rollup: expand mỗi Item's direct categories → ancestor-inclusive list
```

### 13.2 MenuPricing Helper

`MenuPricing.ComputePrices()` — `file:Cashier/GetMenu/MenuPricing.cs`:
- Tách VAT khỏi price nếu `IsVatIncluded=true`
- Tính `DisplayPrice` all-in (VAT đã gồm, Service Charge không included)
- `MenuPricing.PickWinner()` — most-specific-wins, tie-break newest CreatedAt

### 13.3 IMenuPriceResolver (shared)

Interface: `IMenuPriceResolver` — `file:Abstraction/Pricing/IMenuPriceResolver.cs`.
Implementation: `MenuPriceResolver` — `file:Infrastructure/Pricing/MenuPriceResolver.cs`.

Dùng chung giữa GetMenu (resolve all items) và cashier write flow (resolve 1 item lúc add-to-cart) để đảm bảo đồng nhất.

### 13.4 Items không có giá

Items không có PriceEntry trong variant nào → `IMenuPriceResolver` không trả về trong dictionary → `GetMenu` handler drop khỏi response. Đây là fail-silent — Owner phải kiểm tra cấu hình.

### 13.5 Performance

- 1 EF Core query resolve variant + entry (2 DB roundtrips: price table + variant/entry)
- DayMask filter + specificity tính trong memory (bitmask không translate EF)
- Category/Item resolve bằng LINQ, subtree expand bằng C# trong memory

---

## 14. Quyết định nằm ngoài spec này

- **Service charge / VAT**: tính ở layer Ticket/Order (PricingCalculator), không nhúng vào PriceVariant.
- **Multi-currency**: ngoài phạm vi RPOM v1 (single-tenant VND).
- **Customer segment** (VIP card, member tier): có thể bổ sung thành chiều dim thứ 4 ở v2; spec này 3 chiều là đủ cho mid-range restaurant.

---

## 15. Trạng thái triển khai (reconciled 2026-07-04)

### 15.1 Backend triển khai

**PriceTable CRUD** — folder `Application/PriceTables/`:
| Handler | Endpoint | File |
|---|---|---|
| CreatePriceTable | `POST /api/price-tables` | `PriceTables/CreatePriceTable/CreatePriceTable.cs` |
| GetPriceTable | `GET /api/price-tables/{id}` | `PriceTables/GetPriceTable/GetPriceTable.cs` |
| ListPriceTables | `GET /api/price-tables` | `PriceTables/ListPriceTables/ListPriceTables.cs` |
| UpdatePriceTable | `PUT /api/price-tables/{id}` | `PriceTables/UpdatePriceTable/UpdatePriceTable.cs` |
| DeletePriceTable | `DELETE /api/price-tables/{id}` | `PriceTables/DeletePriceTable/DeletePriceTable.cs` |

List filter: `search` (code/name), `isActive`, `beginDateFrom`, `beginDateTo`.

**PriceVariant CRUD** — folder `Application/PriceVariants/`:
| Handler | Endpoint | File |
|---|---|---|
| CreatePriceVariant | `POST /api/price-tables/{id}/variants` | `PriceVariants/CreatePriceVariant/CreatePriceVariant.cs` |
| GetPriceVariant | `GET /api/price-variants/{id}` | `PriceVariants/GetPriceVariant/GetPriceVariant.cs` |
| ListPriceVariants | `GET /api/price-tables/{id}/variants` | `PriceVariants/ListPriceVariants/ListPriceVariants.cs` |
| UpdatePriceVariant | `PUT /api/price-variants/{id}` | `PriceVariants/UpdatePriceVariant/UpdatePriceVariant.cs` |
| DeletePriceVariant | `DELETE /api/price-variants/{id}` | `PriceVariants/DeletePriceVariant/DeletePriceVariant.cs` |

Validators:
- `OverlapChecker.FindConflict()` — pure function, không DB, check same-spec + 3-chiều overlap — `file:PriceVariants/Shared/OverlapChecker.cs`
- Handler tự validate: TimeRange, DayMask range, Area scope, Code unique (case-insensitive), DefaultVariantExists
- Junction `PriceVariantArea` diff (add/remove) trong cùng transaction với Update handler

**PriceEntry bulk upsert** — folder `Application/PriceEntries/`:
| Handler | Endpoint | File |
|---|---|---|
| ListPriceEntries | `GET /api/price-variants/{id}/entries` | `PriceEntries/ListPriceEntries/ListPriceEntries.cs` |
| UpsertPriceEntries | `PUT /api/price-variants/{id}/entries` | `PriceEntries/UpsertPriceEntries/UpsertPriceEntries.cs` |

Upsert nhận full snapshot, BE diff inserted/updated/deleted, chỉ bump version khi có thay đổi thực sự.

**DiscountPolicy CRUD** — folder `Application/DiscountPolicies/`:
| Handler | File |
|---|---|
| CreateDiscountPolicy | `DiscountPolicies/CreateDiscountPolicy/CreateDiscountPolicy.cs` |
| GetDiscountPolicy | `DiscountPolicies/GetDiscountPolicy/GetDiscountPolicy.cs` |
| ListDiscountPolicies | `DiscountPolicies/ListDiscountPolicies/ListDiscountPolicies.cs` |
| UpdateDiscountPolicy | `DiscountPolicies/UpdateDiscountPolicy/UpdateDiscountPolicy.cs` |
| DeleteDiscountPolicy | `DiscountPolicies/DeleteDiscountPolicy/DeleteDiscountPolicy.cs` |

**Pricing engine:**
- `PricingCalculator` (stateless) — `Abstraction/Pricing/PricingCalculator.cs`
- `MenuPriceResolver` — `Infrastructure/Pricing/MenuPriceResolver.cs`
- `IMenuPriceResolver` — `Abstraction/Pricing/IMenuPriceResolver.cs`
- `MenuPricing` (VAT compute + winner pick) — `Cashier/GetMenu/MenuPricing.cs`
- `DiscountResolver` (pure re-derive percent) — `Cashier/Pricing/DiscountResolver.cs`
- `DiscountEvaluator` (pure condition evaluator) — `DiscountPolicies/DiscountEvaluator.cs`
- `DiscountConditionRules` (discriminator + duplicate trigger) — `DiscountPolicies/DiscountConditionRules.cs`

**Mutation bump**: mọi CRUD handler bump `VersionScopes.Pricing` qua `IVersionService.BumpAsync` — trigger FE polling.

### 15.2 Chưa triển khai

- **Audit log tab**: chờ AuditLog list endpoint chung.
- **Owner UX nice-to-have**: cảnh báo thiếu V_DEFAULT, Clone PriceTable, Copy Variant, Bulk price multiplier, Resolution Test Tool, CSV import/export, PriceTable schedule.

---

## 16. VAT-Included Items

`PriceEntry.IsVatIncluded = true`: giá `Price` đã gồm VAT.

`MenuPricing.ComputePrices()`: strip VAT → `basePrice = Price / (1 + VAT%)`.
`AddCartItem` stores `UnitPrice = basePrice` (pre-VAT, pre-SC). `PricingCalculator` không biết `IsVatIncluded` — nó luôn nhận `UnitPrice` pre-VAT.

Test: Trà đá 5,000đ incl 10% VAT → basePrice ≈ 4,545đ → LineTotal = 5,000đ.

---

## Appendix: Pricing Engine Deep Dive

For a comprehensive explanation of the full pricing pipeline (8-step computation, 14 rounding keys, discount derivation, service charge rules, VAT calculation, RoundingAdjustment), see:

→ `Rpom-backend/docs/RPOM_Pricing_Engine_Explained.md` (675 lines, source-verified with file:line references)
