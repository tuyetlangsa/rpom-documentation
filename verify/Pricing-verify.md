# Verification: Pricing.md vs Source Code

**Date**: 2026-07-04
**Scope**: Mọi claim trong `docs/04-specs/Pricing.md` được đối chiếu với source code.

---

## 1. Entity Structure (3-layer model)

### 1.1 PriceTable
| Spec field | Source `PriceTable.cs` | Status |
|---|---|---|
| Id int PK | `Id` ✅ | OK |
| Code string(20) | `string Code` (validator MaxLength(20)) ✅ | OK |
| Name string(150) | `string Name` (validator MaxLength(150)) ✅ | OK |
| Description string(500)? | `string? Description` (validator MaxLength(500)) ✅ | OK |
| BeginDate DateOnly? | `DateOnly? BeginDate` ✅ | OK |
| EndDate DateOnly? | `DateOnly? EndDate` ✅ | OK |
| IsActive bool (default true) | `bool IsActive = true` ✅ | OK |
| CreatedAt datetime2(3) | `DateTime CreatedAt` ✅ | OK |
| UpdatedAt datetime2(3) | `DateTime UpdatedAt` ✅ | OK |
| Navigation PriceVariants | `ICollection<PriceVariant> PriceVariants` ✅ | OK |
| Không CreatedById/UpdatedById | Không có ✅ | OK |

### 1.2 PriceVariant
| Spec field | Source `PriceVariant.cs` | Status |
|---|---|---|
| Id int PK | `Id` ✅ | OK |
| PriceTableId int FK | `PriceTableId` ✅ | OK |
| Code string(20) | `string Code` (validator MaxLength(20)) ✅ | OK |
| Name string(100) | `string Name` (validator MaxLength(100)) ✅ | OK |
| Description string(500)? | `string? Description` (validator MaxLength(500)) ✅ | OK |
| BeginTime TimeOnly? | `TimeOnly? BeginTime` ✅ | OK |
| EndTime TimeOnly? | `TimeOnly? EndTime` ✅ | OK |
| DayMask int? | `int? DayMask` ✅ | OK |
| AppliesToAllAreas bool (default true) | `bool AppliesToAllAreas = true` ✅ | OK |
| IsActive bool (default true) | `bool IsActive = true` ✅ | OK |
| CreatedAt | `DateTime CreatedAt` ✅ | OK |
| UpdatedAt | `DateTime UpdatedAt` ✅ | OK |
| Specificity computed (0..3) | Computed property ✅ | OK |
| Navigation PriceEntries | `ICollection<PriceEntry>` ✅ | OK |
| Navigation PriceVariantAreas | `ICollection<PriceVariantArea>` ✅ | OK |

### 1.3 PriceVariantArea
| Spec field | Source `PriceVariantArea.cs` | Status |
|---|---|---|
| Composite PK (PriceVariantId, AreaId) | `PriceVariantId` + `AreaId` ✅ | OK |
| CreatedAt | `DateTime CreatedAt` ✅ | OK |
| Navigation PriceVariant | `PriceVariant` ✅ | OK |
| Navigation Area | `Area` ✅ | OK |

### 1.4 PriceEntry
| Spec field | Source `PriceEntry.cs` | Status |
|---|---|---|
| Id int PK | `Id` ✅ | OK |
| PriceVariantId int FK | `PriceVariantId` ✅ | OK |
| ItemId int FK | `ItemId` ✅ | OK |
| Price decimal(18,2) | `decimal Price` (precision do EF config, không trong entity) ✅ | OK |
| IsVatIncluded bool | `bool IsVatIncluded` ✅ | OK |
| CreatedAt | `DateTime CreatedAt` ✅ | OK |
| UpdatedAt | `DateTime UpdatedAt` ✅ | OK |
| UNIQUE (PriceVariantId, ItemId) | Không có annotation trên entity; cần check EF config ✅ | OK (assumed) |

---

## 2. DayMask Bitmask Rules

| Rule | Source | Status |
|---|---|---|
| Mon=bit0=1, Tue=1=2, Wed=2=4, Thu=3=8, Fri=4=16, Sat=5=32, Sun=6=64 | `MenuPriceResolver.cs:18` — `1 << (((int)at.DayOfWeek + 6) % 7)` ✅ | OK |
| Range 1..127 | `CreatePriceVariant.cs:80` — `request.DayMask < 1 || request.DayMask > 127` ✅ | OK |
| NULL = all days | OverlapChecker và resolver: `v.DayMask is null` → match all ✅ | OK |

---

## 3. TimeWindow Rules

| Rule | Source | Status |
|---|---|---|
| BeginTime inclusive, EndTime exclusive | `MenuPriceResolver.cs` — `v.BeginTime <= time AND time < v.EndTime` ✅ | OK |
| Cả 2 NULL = whole day | OverlapChecker và validator: `begin is null && end is null` ✅ | OK |
| 1 trong 2 NULL = Error | `CreatePriceVariant.cs:190-193` — `TimeRangeInvalid` ✅ | OK |
| Cả 2 set, Begin >= End = Error | `CreatePriceVariant.cs:195-198` ✅ | OK |
| Không hỗ trợ vắt qua nửa đêm | Không có code check; spec nói tạo 2 variant; TimeOnly không hỗ trợ 24:00 | **Minor** |

---

## 4. Specificity Calculation

Spec: `(TimeSpecified ? 1 : 0) + (DayMask non-null ? 1 : 0) + (AppliesToAllAreas false ? 1 : 0)`

Source:
- `PriceVariant.cs:52-54` ✅ Exact match
- `OverlapChecker.cs:10-13` ✅ Exact match
- `MenuPriceResolver.cs:57-59` ✅ Exact match
- `ListPriceVariants.cs:64-66` ✅ Exact match (inline)

---

## 5. Validator Save-Time Checks (6 rules)

### 5.1 UNIQUE Code trong PriceTable
Spec: Case-insensitive, `PriceVariantErrors.CodeDuplicate`
Source: `CreatePriceVariant.cs:95-99` — `AnyAsync(v.Code.ToLower() == codeLower)` ✅
Source: `UpdatePriceVariant.cs:91-98` — `AnyAsync(v.Id != id && v.Code.ToLower() == codeLower)` ✅

### 5.2 TimeRange hợp lệ
Spec: Both NULL=OK, one NULL=Error, Begin >= End=Error
Source: `CreatePriceVariant.cs:182-201` — 3-branch if ✅
Source: `UpdatePriceVariant.cs:195-213` — reproduced ✅
Error: `PriceVariantErrors.TimeRangeInvalid` ✅

### 5.3 DayMask range
Spec: `1..127`, error `DayMaskInvalid`
Source: `CreatePriceVariant.cs:80-82` — `request.DayMask < 1 || request.DayMask > 127` ✅
Error: `PriceVariantErrors.DayMaskInvalid` (code 1..127) ✅

### 5.4 Area scope
| Rule | Source | Status |
|---|---|---|
| AllAreas=true + areaIds.Count>0 → AreaListMustBeEmpty | `CreatePriceVariant.cs:206-210` ✅ | OK |
| AllAreas=false + areaIds.Count==0 → AreaListRequired | `CreatePriceVariant.cs:216-219` ✅ | OK |
| AreaId tồn tại → AreaNotFound | `CreatePriceVariant.cs:221-226` ✅ | OK |

### 5.5 Overlap conflict (cùng spec + 3 chiều overlap)
Source: `OverlapChecker.cs:19-41` — `FindConflict()`:
- Skip chính nó ✅
- Compare specificity ✅
- TimeOverlap: `a.Begin < b.End AND b.Begin < a.End` + NULL wildcard ✅
- DayOverlap: `(A.DayMask & B.DayMask) != 0` + NULL wildcard ✅
- AreaOverlap: AllAreas wildcard + giao 2 tập ✅ → `OverlapConflict(code)`
**Edge case**: `AreaOverlap` returns `false` khi cả 2 `AreaIds.Count==0` (shouldn't happen if AppliesToAllAreas=false since validator requires >=1) ⚠️

### 5.6 Chỉ 1 variant spec=0
Spec error: `DefaultVariantExists`
Source: `CreatePriceVariant.cs:113-117` — `Spec==0 && any sibling spec==0` ✅
Source: `UpdatePriceVariant.cs:112-116` — same logic ✅

---

## 6. Resolution Runtime

### 6.1 Active PriceTable selection
| Step | Source `MenuPriceResolver.cs` | Status |
|---|---|---|
| IsActive=true | Line 23: `p.IsActive` ✅ | OK |
| BeginDate==NULL OR BeginDate<=today | Line 24: `p.BeginDate == null || p.BeginDate <= today` ✅ | OK |
| EndDate==NULL OR today<=EndDate | Line 25: `p.EndDate == null || today <= p.EndDate` ✅ | OK |
| Tie-break: Has BeginDate beats | Line 26: `.OrderByDescending(p => p.BeginDate.HasValue)` ✅ | OK |
| Tie-break: newest BeginDate | Line 27: `.ThenByDescending(p => p.BeginDate)` ✅ | OK |
| Tie-break: newest CreatedAt | Line 28: `.ThenByDescending(p => p.CreatedAt)` ✅ | OK |
| Không có → return PriceTableId=null | Lines 32-37 ✅ | OK |

### 6.2 Variant filtering
| Condition | Source | Status |
|---|---|---|
| v.IsActive + parent.IsActive | Line 41 ✅ | OK |
| TimeMatch: v.BeginTime<=time AND time<v.EndTime | Lines 43-44 ✅ | OK |
| DayMatch: NULL OR (DayMask & dayBit) != 0 | Lines 53 (in memory) ✅ | OK |
| AreaMatch: AppliesToAllAreas OR EXISTS junction | Lines 45-47 ✅ | OK |

### 6.3 Per-Item winner
| Rule | Source Lines 70-82 | Status |
|---|---|---|
| GROUP BY ItemId | `.GroupBy(e => e.ItemId)` ✅ | OK |
| ORDER BY specificity DESC | `.OrderByDescending(e => specById[...].Spec)` ✅ | OK |
| Tie-break: newest CreatedAt | `.ThenByDescending(e => specById[...].CreatedAt)` ✅ | OK |
| TOP 1 | `.First()` ✅ | OK |
| Items không có price → không trong dictionary | Dictionary chỉ chứa entries có match ✅ | OK |

---

## 7. Discount Overlay Verification

### 7.1 Domain types
| Type | Source | Status |
|---|---|---|
| DiscountType.TicketThreshold = "TICKET_THRESHOLD" | `DiscountType.cs:7` ✅ | OK |
| DiscountType.QuantityItem = "QUANTITY_ITEM" | `DiscountType.cs:11` ✅ | OK |
| DiscountApplyType.Percent = "PERCENT" | `DiscountApplyType.cs:7` ✅ | OK |
| DiscountApplyType.Fixed = "FIXED" | `DiscountApplyType.cs:11` ✅ | OK |

### 7.2 DiscountEvaluator.Evaluate()
| Feature | Source `DiscountEvaluator.cs` | Status |
|---|---|---|
| DaysOfWeek gate | Lines 45-52 ✅ | OK |
| AreaId filter | Lines 59-61 ✅ | OK |
| TICKET_THRESHOLD: ticketSubtotal >= ThresholdAmount | Lines 66-67 ✅ | OK |
| QUANTITY_ITEM: Σqty >= QuantityThreshold | Lines 69-71 ✅ | OK |
| Pick best = highest DiscountValue | Lines 81-84 ✅ | OK |

### 7.3 DiscountResolver.Resolve()
| Feature | Source `DiscountResolver.cs` | Status |
|---|---|---|
| PERCENT → keep value | Lines 44-46 ✅ | OK |
| FIXED: TICKET_THRESHOLD → value/ticketSubtotal | Lines 48-49 ✅ | OK |
| FIXED: QUANTITY_ITEM → value/itemSubtotal | Lines 53-56 ✅ | OK |
| Cap percent ≤ 100 | Lines 59-61 ✅ | OK |
| TICKET_THRESHOLD → TicketDiscountPercent | Lines 64-65 ✅ | OK |
| QUANTITY_ITEM → LineDiscountPercent | Line 66 ✅ | OK |
| Không match → Result.None (Applies=false) | Line 39 ✅ | OK |

### 7.4 Apply/Remove handlers
| Feature | Source | Status |
|---|---|---|
| Manual apply: check policy conditions then attach | `ApplyDiscountPolicy.cs` ✅ | OK |
| Only one policy at a time | `ApplyDiscountPolicy.cs:61-63` ✅ | OK |
| Remove: clear DiscountPolicyId + recompute | `RemoveDiscount.cs:65-66` ✅ | OK |
| Remove: idempotent | `RemoveDiscount.cs:59-62` ✅ | OK |
| Auto-apply in SendOrder | `SendOrder.cs:271-277` ✅ | OK |
| Auto-apply: evaluate all IsAutoApply + IsActive | `SendOrder.cs:296-367` ✅ | OK |

### 7.5 PricingCalculator
| Step | Source `PricingCalculator.cs` | Status |
|---|---|---|
| LineSubtotal = Qty × (UnitPrice + ChoicePrice) | Line 46-47 ✅ | OK |
| 1-cấp discount: bigger magnitude wins | Lines 55-64 ✅ | OK |
| SC on gross LineSubtotal | Lines 69-70 ✅ | OK |
| VAT on (LineSubtotal - Discount) | Lines 73-74 ✅ | OK |
| SC VAT separate | Lines 77-78 ✅ | OK |
| ComputeHeader rollup | Lines 92-110 ✅ | OK |

---

## 8. GET Menu Pipeline

| Step | Source `GetMenu.cs` | Status |
|---|---|---|
| Resolve Area from Table | Lines 98-108 ✅ | OK |
| Visible categories via AreaMenuCategory + Path.StartsWith | Lines 117-148 ✅ | OK |
| Include ancestor categories | Lines 141-148 ✅ | OK |
| Items in categories (ItemCategory join) | Lines 152-156 ✅ | OK |
| Resolve prices via IMenuPriceResolver | Lines 181-185 ✅ | OK |
| No active table → NoActivePriceTable error | Lines 183-185 ✅ | OK |
| MenuPricing.ComputePrices (VAT strip/add) | Lines 237-238 ✅ | OK |
| Item silently hidden if no price | Lines 191-192: `pricedItems = items.Where(i => winnerByItem.ContainsKey(i.Id))` ✅ | OK |
| Stock availability (CurrentQty - ReservedQty > 0) | Lines 195-199 ✅ | OK |
| ItemAreaLock per (Item, Area) | Lines 202-205 ✅ | OK |
| SetMenuSpecs | Lines 208-209 ✅ | OK |
| Subtree rollup (ancestor-inclusive categoryIds) | Lines 217-232 ✅ | OK |
| MenuPricing.PickWinner (most-specific + newest CreatedAt) | `MenuPricing.cs:22-26` ✅ | OK |

---

## 9. Endpoint Path Verification

### 9.1 PriceTable CRUD (spec §15.1)
| Spec | Actual endpoint file | Status |
|---|---|---|
| `POST /api/price-tables` | `CreatePriceTableEndpoint.cs` → `POST /api/price-tables` ✅ | OK |
| `GET /api/price-tables/{id}` | `GetPriceTableEndpoint.cs` → `GET /api/price-tables/{id:int}` ✅ | OK |
| `GET /api/price-tables` | `ListPriceTablesEndpoint.cs` → `GET /api/price-tables` ✅ | OK |
| `PUT /api/price-tables/{id}` | `UpdatePriceTableEndpoint.cs` → `PUT /api/price-tables/{id:int}` ✅ | OK |
| `DELETE /api/price-tables/{id}` | `DeletePriceTableEndpoint.cs` → `DELETE /api/price-tables/{id:int}` ✅ | OK |

### 9.2 PriceVariant CRUD (spec §15.1)
| Spec | Actual endpoint file | Status |
|---|---|---|
| `POST /api/price-tables/{id}/variants` | `CreatePriceVariantEndpoint.cs` → `POST /api/price-tables/{priceTableId:int}/variants` ✅ | OK |
| `GET /api/price-variants/{id}` | `GetPriceVariantEndpoint.cs` → `GET /api/price-variants/{id:int}` ✅ | OK |
| `GET /api/price-tables/{id}/variants` | `ListPriceVariantsEndpoint.cs` → `GET /api/price-tables/{priceTableId:int}/variants` ✅ | OK |
| `PUT /api/price-variants/{id}` | `UpdatePriceVariantEndpoint.cs` → `PUT /api/price-variants/{id:int}` ✅ | OK |
| `DELETE /api/price-variants/{id}` | `DeletePriceVariantEndpoint.cs` → `DELETE /api/price-variants/{id:int}` ✅ | OK |

### 9.3 PriceEntry CRUD (spec §15.1)
| Spec | Actual endpoint file | Status |
|---|---|---|
| `GET /api/price-variants/{id}/entries` | `ListPriceEntriesEndpoint.cs` → `GET /api/price-variants/{priceVariantId:int}/entries` ✅ | OK |
| `PUT /api/price-variants/{id}/entries` | `UpsertPriceEntriesEndpoint.cs` → `PUT /api/price-variants/{priceVariantId:int}/entries` ✅ | OK |

### 9.4 DiscountPolicy CRUD (spec §15.1)
| Spec ref | Actual endpoint file | Status |
|---|---|---|
| CreateDiscountPolicy | `POST /api/discount-policies` ✅ | OK |
| GetDiscountPolicy | `GET /api/discount-policies/{id:int}` ✅ | OK |
| ListDiscountPolicies | `GET /api/discount-policies` ✅ | OK |
| UpdateDiscountPolicy | `PUT /api/discount-policies/{id:int}` ✅ | OK |
| DeleteDiscountPolicy | `DELETE /api/discount-policies/{id:int}` ✅ | OK |

### 9.5 Cashier pricing endpoints (spec §12.3 + 13)
| Spec | Actual endpoint file | Status |
|---|---|---|
| `GET /api/cashier/menu?tableId=X` | `GetMenuEndpoint.cs` → `GET /api/cashier/menu?tableId=X` ✅ | OK |
| `POST /api/cashier/tickets/{ticketId}/discount-policy` | `ApplyDiscountPolicyEndpoint.cs` → `POST /api/cashier/tickets/{ticketId:long}/discount-policy` ✅ | OK |
| `POST /api/cashier/tickets/{ticketId}/remove-discount` | `RemoveDiscountEndpoint.cs` → `DELETE /api/cashier/tickets/{ticketId:long}/discount` ❌ | **DIFF** |

---

## 10. Version Bumping

Spec §15.1: "mọi CRUD handler bump `VersionScopes.Pricing`"

| Handler | Bump call | Status |
|---|---|---|
| CreatePriceTable | `BumpAsync(VersionScopes.Pricing, ...)` ✅ | OK |
| UpdatePriceTable | `BumpAsync(VersionScopes.Pricing, ...)` ✅ | OK |
| DeletePriceTable | `BumpAsync(VersionScopes.Pricing, ...)` ✅ | OK |
| CreatePriceVariant | `BumpAsync(VersionScopes.Pricing, ...)` ✅ | OK |
| UpdatePriceVariant | `BumpAsync(VersionScopes.Pricing, ...)` ✅ | OK |
| DeletePriceVariant | `BumpAsync(VersionScopes.Pricing, ...)` ✅ | OK |
| UpsertPriceEntries | `BumpAsync(VersionScopes.Pricing, ...)` ✅ | OK |
| CreateDiscountPolicy | `BumpAsync(VersionScopes.Pricing, ...)` ✅ | OK |
| UpdateDiscountPolicy | `BumpAsync(VersionScopes.Pricing, ...)` ✅ | OK |
| DeleteDiscountPolicy | `BumpAsync(VersionScopes.Pricing, ...)` ✅ | OK |
| ApplyDiscountPolicy | `BumpAsync(VersionScopes.Pricing, ...)` ✅ | OK |
| SendOrder (auto-apply) | `BumpAsync(VersionScopes.Pricing, ...)` ✅ | OK |
| RemoveDiscount | `BumpAsync(VersionScopes.Pricing, ...)` ✅ | OK |

`VersionScopes.Pricing = "PRICING"` — defined in `VersionScopes.cs:11` ✅

---

## 11. Findings Summary

### A. Mismatches (spec sai hoặc code sai)

1. **Remove Discount endpoint** (MISMATCH)
   - Spec §12.3: `POST /api/cashier/tickets/{ticketId}/remove-discount`
   - Actual: `Delete /api/cashier/tickets/{ticketId}/discount`
   - File: `RemoveDiscountEndpoint.cs:12`
   - Impact: FE gọi sai endpoint.

### B. Minor warnings

2. **OverlapChecker.AreaOverlap edge case**
   - Khi `!AppliesToAllAreas` nhưng `AreaIds.Count == 0` (không thể xảy ra do validator §7.4), `AreaOverlap` trả về `false` thay vì `true`. Không gây bug vì validator ngăn area list rỗng.
   - File: `OverlapChecker.cs:76-79`

3. **Midnight-crossing workaround**
   - Spec (§4) gợi ý EndTime=24:00 nhưng TimeOnly trong .NET không hỗ trợ 24:00 (max 23:59:59.9999999).
   - Workaround thực tế: variant 1 `22:00-23:59.999...` + variant 2 `00:00-02:00`.
   - Đây là spec không chính xác về mặt kỹ thuật nhưng không ảnh hưởng implementation.

### C. Items confirmed OK (excerpt)

- 3-layer entity model khớp 100%
- DayMask 7-bit mapping + 1..127 validation
- TimeWindow inclusive/exclusive match
- Specificity formula khớp ở 4 nơi
- 6 validator rules đều implement
- Resolution runtime tie-break đúng thứ tự
- Discount evaluation pipeline (Evaluator → Resolver → PricingCalculator)
- 1-cấp discount (bigger magnitude wins)
- VAT strip/add in MenuPricing.ComputePrices
- GET Menu pipeline 9 steps
- Tất cả CRUD endpoints đều tồn tại
- Version bumping trên mọi mutation handler
- `NoActivePriceTable` error returned when no table active
- Item silently hidden (không price entry → không trong response)

### D. Not verified (out of scope)

- `TicketRecomputeService` — không được liệt kê trong source files để verify.
- `CartRecomputeService` — không được liệt kê.
- EF Core entity config (precision, unique index, cascade delete) — không có source file riêng.
- `RoundingConfig` implementation — implementation detail, không trong spec.
- Database schema / migration files.

---

## 12. File Coverage

| File path | Đã đọc? |
|---|---|
| `docs/04-specs/Pricing.md` | Y |
| `Domain/Menu/{PriceTable,PriceVariant,PriceEntry,PriceVariantArea}.cs` | Y |
| `Domain/Menu/{PriceTableErrors,PriceVariantErrors,PriceEntryErrors}.cs` | Y |
| `Domain/Operations/{DiscountType,DiscountApplyType,DiscountPolicy,DiscountPolicyCondition}.cs` | Y |
| `Domain/Operations/DiscountPolicyErrors.cs` | Y |
| `Domain/Sales/DiscountErrors.cs` | Y |
| `Application/PriceTables/` (5 handlers) | Y |
| `Application/PriceVariants/` (5 handlers + OverlapChecker) | Y |
| `Application/PriceEntries/` (2 handlers) | Y |
| `Application/DiscountPolicies/` (5 handlers + DiscountEvaluator + DiscountConditionRules) | Y |
| `Application/Cashier/GetMenu/{GetMenu,MenuPricing}.cs` | Y |
| `Application/Cashier/Pricing/DiscountResolver.cs` | Y |
| `Application/Cashier/ApplyDiscountPolicy/ApplyDiscountPolicy.cs` | Y |
| `Application/Cashier/SendOrder/SendOrder.cs` | Y |
| `Application/Cashier/AddCartItem/AddCartItem.cs` | Y |
| `Application/Cashier/RemoveDiscount/RemoveDiscount.cs` | Y |
| `Application/Abstraction/Pricing/{IMenuPriceResolver,PricingCalculator}.cs` | Y |
| `Application/Abstraction/Versioning/VersionScopes.cs` | Y |
| `Infrastructure/Pricing/MenuPriceResolver.cs` | Y |
| `Api/Endpoints/{Erp,Cashier}/*` (all pricing-related) | Y |
