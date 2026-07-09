# Pricing System

> **Last reconciled 2026-07-04** against source code.
> The pricing system determines the selling price of menu items at a given point in time, combining a three-layer configuration model (PriceTable -> PriceVariant -> PriceEntry) with deterministic conflict resolution and runtime price selection. The goal: at any moment, given an Item and an Area, exactly one price is selected deterministically.

---

## 1. Overview

The pricing system solves a common restaurant requirement: the same menu item may be sold at different prices depending on:

- Which **Area** the guest is seated in (VIP room, main hall, terrace)
- Which **Day of the week** it is (weekday vs weekend)
- Which **Time window** (happy hour 14:00-17:00, lunch 11:00-14:00)

Three architectural requirements shaped the design:

| Requirement | Solution |
|---|---|
| Owner creates few configurations, each covering many combinations | Multi-area + multi-day + single time window per variant |
| Deterministic price selection at runtime -- no ambiguity | Most-specific-variant-wins algorithm |
| Catch configuration conflicts at save time, not runtime | OverlapChecker validator rejects ambiguous configurations |

The pricing system has two distinct phases:

1. **Configuration** (ERP module): Owner creates PriceTables, PriceVariants, and PriceEntries via `NextERP/WinPricing` UI or API.
2. **Resolution** (Cashier module): At runtime, `IMenuPriceResolver` resolves the winning price for each Item given the current Area and time. The resolved price feeds into `PricingCalculator` for line-level and header-level monetary computations.

---

## 2. Three-Layer Model

```
PriceTable      -- Strategy container ("Gia 2026", "Gia Tet 2026")
   |                      has date validity window + on/off switch
   v
PriceVariant    -- Column with conditions (Area x Day x Time)
   |                      each variant = one conditional pricing scenario
   v
PriceEntry      -- Cell: (Variant, Item) -> Price
                   associative, Item x Variant = unique
```

### 2.1 PriceTable

- **File**: `Rpom.Domain/Menu/PriceTable.cs` (lines 10-29)
- **Table**: `price_tables` (via `PriceTableConfiguration.cs`)
- **PK**: `Id` int (PascalCase convention, no Hungarian prefix)

| Column | Type | Notes |
|---|---|---|
| `Id` | int PK | |
| `Code` | varchar(20) | Unique, case-insensitive. Eg. "PT_2026", "PT_TET_2026" |
| `Name` | varchar(150) | "Chien luoc gia 2026" |
| `Description` | varchar(500)? | |
| `BeginDate` | date? | Strategy-level validity start. Variants inherit when NULL. |
| `EndDate` | date? | Strategy-level validity end |
| `IsActive` | bool (default true) | Disable entire strategy = disable all variants within |
| `CreatedAt` | datetime2(3) | |
| `UpdatedAt` | datetime2(3) | |

**Business rules**:
- `Code` is unique across all PriceTables (`PriceTableConfiguration.cs` line 20: `HasIndex(x => x.Code).IsUnique()`).
- `BeginDate` must be `<= EndDate` when both set (`PriceTableErrors.DateRangeInvalid`, file `PriceTableErrors.cs` line 15).
- Cascade delete to PriceVariants (`PriceVariantConfiguration.cs` line 30).
- Deletion blocked if variants exist (`PriceTableErrors.HasVariants`).

### 2.2 PriceVariant

- **File**: `Rpom.Domain/Menu/PriceVariant.cs` (lines 10-55)
- **Table**: `price_variants` (via `PriceVariantConfiguration.cs`)
- **PK**: `Id` int

| Column | Type | Notes |
|---|---|---|
| `Id` | int PK | |
| `PriceTableId` | int FK | Parent strategy -- cascade delete |
| `Code` | varchar(20) | Unique within PriceTable, case-insensitive. Eg. "V_DEFAULT", "V_HAPPY_HOUR" |
| `Name` | varchar(100) | |
| `Description` | varchar(500)? | |
| `BeginTime` | time? | Inclusive. NULL = whole day |
| `EndTime` | time? | Exclusive. NULL = whole day |
| `DayMask` | int? | Bitmask (1..127). NULL = all days |
| `AppliesToAllAreas` | bool (default true) | true = all areas. false = only Areas in junction table |
| `IsActive` | bool (default true) | |
| `CreatedAt` | datetime2(3) | |
| `UpdatedAt` | datetime2(3) | |

**Navigation**: `PriceEntries` (ICollection), `PriceVariantAreas` (ICollection), `PriceTable` (parent).

**Specificity** -- computed property, not persisted (`PriceVariant.cs` lines 51-54):
```
specificity = (BeginTime != null || EndTime != null ? 1 : 0)
            + (DayMask != null ? 1 : 0)
            + (AppliesToAllAreas ? 0 : 1)
```
Range: 0 to 3. Zero means "catch-all" (no conditions specified). Bumped on every dimension the variant constrains.

**Indexes** (`PriceVariantConfiguration.cs`):
- `(PriceTableId)` -- for lookup by parent
- `(PriceTableId, Code)` unique -- composite unique per table, case-insensitive
- `(PriceTableId, IsActive)` -- filter active variants

### 2.3 PriceVariantArea (Junction)

- **File**: `Rpom.Domain/Menu/PriceVariantArea.cs` (lines 10-22)
- **Table**: `price_variant_areas` (via `PriceVariantAreaConfiguration.cs`)
- **Composite PK**: `(PriceVariantId, AreaId)`

| Column | Type |
|---|---|
| `PriceVariantId` | int FK |
| `AreaId` | int FK |
| `CreatedAt` | datetime2(3) |

Only populated when `AppliesToAllAreas = false`. Cascade delete from both PriceVariant and Area.

### 2.4 PriceEntry

- **File**: `Rpom.Domain/Menu/PriceEntry.cs` (lines 9-29)
- **Table**: `price_entries` (via `PriceEntryConfiguration.cs`)
- **PK**: `Id` int

| Column | Type | Notes |
|---|---|---|
| `Id` | int PK | |
| `PriceVariantId` | int FK | FK to PriceVariant directly (not PriceTable) |
| `ItemId` | int FK | FK to Item |
| `Price` | decimal(18,2) | Price for (Variant, Item) -- **pre-VAT, pre-SC** |
| `IsVatIncluded` | bool (default false) | true = Price already includes VAT (BE strips on compute) |
| `CreatedAt` | datetime2(3) | |
| `UpdatedAt` | datetime2(3) | |

**UNIQUE constraint** (`PriceEntryConfiguration.cs` line 20): `(PriceVariantId, ItemId)` -- one price per variant per item.

**Critical design note about `IsVatIncluded`**: The flag lives at the PriceEntry level (the original configuration). When the pricing pipeline computes money, `MenuPricing.ComputePrices()` normalizes it: if `IsVatIncluded=true`, it strips VAT to produce `BasePrice` (pre-VAT). `CartItem.UnitPrice` always stores pre-VAT. `PricingCalculator` never sees `IsVatIncluded` -- it always receives pre-VAT `UnitPrice` (file `MenuPricing.cs` lines 12-14, file `PricingIntegrationTests.cs` lines 77-84).

---

## 3. DayMask & TimeWindow Logic

### 3.1 DayMask Bitmask Convention

The DayMask field uses a 7-bit bitmask aligned with .NET's `DayOfWeek` enum but shifted so Monday is bit 0:

| Bit | Value | Day | .NET DayOfWeek value |
|---|---|---|---|
| 0 | 1 | Monday | 1 |
| 1 | 2 | Tuesday | 2 |
| 2 | 4 | Wednesday | 3 |
| 3 | 8 | Thursday | 4 |
| 4 | 16 | Friday | 5 |
| 5 | 32 | Saturday | 6 |
| 6 | 64 | Sunday | 0 |

**Mapping formula** (file `MenuPriceResolver.cs` line 18):
```csharp
int dayBit = 1 << (((int)at.DayOfWeek + 6) % 7);  // Mon=bit0 (=1) ... Sun=bit6 (=64)
```

**Match check** (file `MenuPriceResolver.cs` line 53):
```csharp
v.DayMask == null || (v.DayMask.Value & dayBit) != 0
```

**Common configurations**:

| Scenario | Bitmask | Value |
|---|---|---|
| All days | NULL (or 127) | NULL |
| Weekdays (Mon-Fri) | 1+2+4+8+16 | 31 |
| Weekend (Sat-Sun) | 32+64 | 96 |
| Monday + Thursday | 1+8 | 9 |
| Sunday only | 64 | 64 |

### 3.2 TimeWindow Convention

- `BeginTime` **inclusive**, `EndTime` **exclusive**: `BeginTime <= now < EndTime`
- Both NULL = whole day / no time constraint
- NULL on one side only is **invalid** (validation error `TimeRangeInvalid`)
- Cross-midnight windows (22:00-02:00) require **two variants**: 22:00-23:59.999 and 00:00-02:00, because `TimeOnly` in .NET does not support 24:00

### 3.3 Why Bitmask Instead of CSV or JSON?

Three reasons (design decision):

1. **Performance**: Bitwise AND is a single CPU instruction. The runtime resolution (file `MenuPriceResolver.cs` line 53) checks `(DayMask & dayBit) != 0` in O(1). CSV would require string parsing or array traversal.
2. **Storage efficiency**: Single int column (4 bytes) vs varchar columns that need parsing. The int also fits naturally into a `Nullable<int>` for the "all days" semantics.
3. **Validation simplicity**: Range check `1 <= DayMask <= 127` is trivial (file `CreatePriceVariant.cs` lines 79-83, `PriceVariantErrors.DayMaskInvalid`).

---

## 4. Specificity and Most-Specific-Wins

### 4.1 Specificity Definition

Specificity counts the number of constraint dimensions a variant specifies:

```csharp
// PriceVariant.cs line 51-54
public int Specificity =>
    (BeginTime is not null || EndTime is not null ? 1 : 0)   // time dimension
    + (DayMask is not null ? 1 : 0)                           // day dimension
    + (AppliesToAllAreas ? 0 : 1);                             // area dimension
```

| Variant Example | Time | Day | Area | Spec |
|---|---|---|---|---|
| V_DEFAULT (catch-all) | NULL | NULL | AllAreas | 0 |
| V_VIP | NULL | NULL | [VIP] | 1 |
| V_HAPPY_HOUR | 14:00-17:00 | NULL | AllAreas | 1 |
| V_WEEKDAY | NULL | 31 (Mon-Fri) | AllAreas | 1 |
| V_HH_WEEKDAY | 14:00-17:00 | 31 (Mon-Fri) | AllAreas | 2 |
| V_HH_VIP | 14:00-17:00 | NULL | [VIP] | 2 |
| V_HH_VIP_WEEKDAY | 14:00-17:00 | 31 (Mon-Fri) | [VIP] | 3 |

### 4.2 Most-Specific-Wins Algorithm

When multiple variants match a context (same Area, same time), the system picks the one with the highest specificity. Ties are broken by `CreatedAt` (newer wins).

```csharp
// MenuPriceResolver.cs lines 76-82
var w = g
    .OrderByDescending(e => specById[e.PriceVariantId].Spec)
    .ThenByDescending(e => specById[e.PriceVariantId].CreatedAt)
    .First();
```

This is also exposed as `MenuPricing.PickWinner()` (file `MenuPricing.cs` lines 22-27).

**Why most-specific-wins instead of priority numbers?**

The legacy F2 design used a `Priority` column (integer, lower = higher priority). The most-specific-wins approach eliminates the need for manual priority assignment -- the system infers priority from the variant's constraint dimensions. This:

- Eliminates configuration errors from conflicting priority numbers
- Makes the selection logic self-documenting (a variant targeting [VIP]+Weekday+14-17 is naturally more specific than one targeting AllAreas)
- Is mathematically deterministic for any combination of constraints

### 4.3 Why 3 Layers?

The 3-layer design (PriceTable -> PriceVariant -> PriceEntry) was chosen over a flatter structure (e.g., Item has many price overrides grouped by condition) for these reasons:

| Layer | Responsibility |
|---|---|
| PriceTable | Date-range strategy lifecycle. Owner can activate/deactivate an entire pricing strategy, schedule future strategies (e.g., "Gia Tet 2026" with BeginDate/EndDate). |
| PriceVariant | Conditional scenario definition (Time x Day x Area). Reusable across many items. Can be enabled/disabled independently within a strategy. |
| PriceEntry | The actual price number. An associative bridge between items and scenarios. |

This separation means the Owner can:
- Add a new "Happy Hour" variant to an existing PriceTable and set prices for specific items, without touching other items' prices
- Clone a PriceTable for a new season, adjusting only the variants that changed
- Disable an entire pricing strategy with one `IsActive = false` toggle

---

## 5. Pricing Resolution Algorithm

The full runtime pipeline, as implemented in `MenuPriceResolver.ResolveAsync()` (file `MenuPriceResolver.cs` lines 13-85):

```
Input:  areaId, at (DateTime), itemIds (collection)
Output: MenuPriceResolution { PriceTableId?, PriceTableName?, Prices per item }
```

### Step 1: Select Active PriceTable

```csharp
// MenuPriceResolver.cs lines 22-30
var priceTable = await db.PriceTables
    .Where(p => p.IsActive
                && (p.BeginDate == null || p.BeginDate <= today)
                && (p.EndDate == null || today <= p.EndDate))
    .OrderByDescending(p => p.BeginDate.HasValue)  // dated beats open-ended
    .ThenByDescending(p => p.BeginDate)              // newest BeginDate
    .ThenByDescending(p => p.CreatedAt)               // then newest row
    .FirstOrDefaultAsync(ct);
```

Tie-breaking priority:
1. IsActive = true
2. Date window: `BeginDate <= today <= EndDate` (NULL on either side = no constraint)
3. Table with `BeginDate` set beats one without
4. Newest `BeginDate` wins
5. Newest `CreatedAt` wins

**If no PriceTable found**: Returns `PriceTableId = null` and empty prices. The calling GetMenu handler returns `NoActivePriceTable` error (file `PriceTableErrors.cs` lines 23-25).

### Step 2: Filter Matching Variants

```csharp
// MenuPriceResolver.cs lines 40-49
var candidateVariants = await db.PriceVariants
    .Where(v => v.IsActive
                && v.PriceTable.IsActive
                && v.PriceTableId == priceTable.Id
                && (v.BeginTime == null || v.BeginTime <= time)
                && (v.EndTime == null || time < v.EndTime)
                && (v.AppliesToAllAreas
                    || db.PriceVariantAreas.Any(pva =>
                        pva.PriceVariantId == v.Id && pva.AreaId == areaId)))
    .ToListAsync(ct);
```

Three dimension filters applied in SQL:
- **Time**: `BeginTime == null OR (BeginTime <= time AND time < EndTime)`
- **Day**: Filtered in-memory (bitmask doesn't translate to EF cleanly)
- **Area**: `AppliesToAllAreas == true OR EXISTS PriceVariantArea(v.Id, areaId)`

### Step 3: DayMask Filter + Compute Specificity (In-Memory)

```csharp
// MenuPriceResolver.cs lines 52-62
var matching = candidateVariants
    .Where(v => v.DayMask == null || (v.DayMask.Value & dayBit) != 0)
    .Select(v => new { v.Id, Spec = ..., v.CreatedAt })
    .ToList();
```

### Step 4: Load Price Entries

```csharp
// MenuPriceResolver.cs lines 65-68
var entries = await db.PriceEntries
    .Where(pe => matchingIds.Contains(pe.PriceVariantId) && itemIds.Contains(pe.ItemId))
    .ToListAsync(ct);
```

### Step 5: Per-Item Winner Selection

```csharp
// MenuPriceResolver.cs lines 71-82
var prices = entries
    .GroupBy(e => e.ItemId)
    .ToDictionary(g => g.Key, g =>
    {
        var w = g
            .OrderByDescending(e => specById[e.PriceVariantId].Spec)
            .ThenByDescending(e => specById[e.PriceVariantId].CreatedAt)
            .First();
        return new ResolvedPrice(w.Price, w.IsVatIncluded);
    });
```

**Key behavior**: If an item has no price entry in any matching variant, it is absent from the result dictionary. The calling GetMenu handler silently drops items without a price.

### Resolution Matrix Example

Four variants in PriceTable PT_2026:

| Variant | Time | Day | Area | Spec |
|---|---|---|---|---|
| V_DEFAULT | -- | -- | All | 0 |
| V_VIP | -- | -- | [VIP] | 1 |
| V_HH | 14-17 | Mon-Fri (31) | All | 2 |
| V_HH_VIP | 14-17 | Mon-Fri (31) | [VIP] | 3 |

| Context | Matches | Winner | Reason |
|---|---|---|---|
| Main Hall, Tue 10:00 | V_DEFAULT | V_DEFAULT | Only match |
| VIP, Tue 10:00 | V_DEFAULT, V_VIP | V_VIP | Spec 1 > 0 |
| Main Hall, Wed 15:00 | V_DEFAULT, V_HH | V_HH | Spec 2 > 0 |
| VIP, Wed 15:00 | V_DEFAULT, V_VIP, V_HH, V_HH_VIP | V_HH_VIP | Spec 3 highest |
| Main Hall, Sun 15:00 | V_DEFAULT | V_DEFAULT | V_HH doesn't match (Sunday) |
| VIP, Sun 20:00 | V_DEFAULT, V_VIP | V_VIP | V_HH/V_HH_VIP don't match |
| Main Hall, Fri 17:00 | V_DEFAULT | V_DEFAULT | V_HH doesn't match (17:00 exclusive) |
| Main Hall, Fri 16:59 | V_DEFAULT, V_HH | V_HH | Within window |

---

## 6. Overlap Detection

### 6.1 Purpose

The OverlapChecker prevents configuration ambiguity at save time. Two variants conflict when they have the **same specificity** and could match the **same context** across all three dimensions (Time, Day, Area). This is a save-time guard -- it catches misconfiguration before it reaches runtime.

**File**: `PriceVariants/Shared/OverlapChecker.cs` (lines 8-102)

### 6.2 Conflict Condition

Two variants A and B conflict when:

```
specificity(A) == specificity(B)
AND TimeOverlap(A, B)
AND DayOverlap(A, B)
AND AreaOverlap(A, B)
```

### 6.3 TimeOverlap

```csharp
// OverlapChecker.cs lines 43-56
private static bool TimeOverlap(VariantSnapshot a, VariantSnapshot b)
{
    bool aAllDay = a.BeginTime is null && a.EndTime is null;
    bool bAllDay = b.BeginTime is null && b.EndTime is null;
    if (aAllDay || bAllDay) return true;            // NULL = match all

    // BeginTime inclusive, EndTime exclusive
    return a.BeginTime!.Value < b.EndTime!.Value
           && b.BeginTime!.Value < a.EndTime!.Value;
}
```

Rules:
- NULL on either side = wildcard (matches all)
- Non-NULL: standard overlap check `a.Begin < b.End AND b.Begin < a.End`
- EndTime is exclusive (matching the runtime convention)

### 6.4 DayOverlap

```csharp
// OverlapChecker.cs lines 58-66
private static bool DayOverlap(VariantSnapshot a, VariantSnapshot b)
{
    if (a.DayMask is null || b.DayMask is null) return true;  // NULL = match all
    return (a.DayMask.Value & b.DayMask.Value) != 0;
}
```

Two day masks overlap when at least one day bit is shared.

### 6.5 AreaOverlap

```csharp
// OverlapChecker.cs lines 68-91
private static bool AreaOverlap(VariantSnapshot a, VariantSnapshot b)
{
    if (a.AppliesToAllAreas || b.AppliesToAllAreas) return true;  // AllAreas = match all

    if (a.AreaIds.Count == 0 || b.AreaIds.Count == 0) return false;
    // Need intersection
    var set = new HashSet<int>(a.AreaIds);
    foreach (int id in b.AreaIds)
        if (set.Contains(id)) return true;
    return false;
}
```

### 6.6 Conflict Examples

Given existing variant `V_HH` (Time=14-17, Day=Mon-Fri=31, Area=All, Spec=2):

| New Variant | Time | Day | Area | Spec | Valid? | Reason |
|---|---|---|---|---|---|---|
| V_LUNCH | 11-14 | Mon-Fri | All | 2 | OK | Time disjoint |
| V_HH_WEEKEND | 14-17 | Sat-Sun | All | 2 | OK | Day disjoint |
| V_HH_VIP | 14-17 | Mon-Fri | [VIP] | 3 | OK | Different spec |
| V_DINNER | 17-22 | Mon-Fri | All | 2 | OK | Time disjoint (17 exclusive) |
| V_HH_2 | 15-18 | Mon-Wed | All | 2 | REJECT | All 3 dimensions overlap |
| V_HH_LATE | 16-19 | Mon-Fri | All | 2 | REJECT | All 3 dimensions overlap |

### 6.7 Additional Validation Rules (in CreatePriceVariant / UpdatePriceVariant handlers)

**File**: `CreatePriceVariant.cs` (lines 63-180), `UpdatePriceVariant.cs` (lines 63-192).

| Rule | Error | Code location |
|---|---|---|
| PriceTable must exist | `PriceVariantErrors.PriceTableNotFound` | Create: line 66-70 |
| Time range must be valid | `PriceVariantErrors.TimeRangeInvalid` | Create: lines 73-77, 182-201 |
| DayMask must be 1..127 | `PriceVariantErrors.DayMaskInvalid` | Create: lines 79-83 |
| Area list empty when AppliesToAllAreas=true | `PriceVariantErrors.AreaListMustBeEmpty` | Create: lines 203-210 |
| Area list non-empty when AppliesToAllAreas=false | `PriceVariantErrors.AreaListRequired` | Create: lines 216-219 |
| All AreaIds must exist | `PriceVariantErrors.AreaNotFound` | Create: lines 221-226 |
| Code unique within PriceTable (case-insensitive) | `PriceVariantErrors.CodeDuplicate` | Create: lines 93-100 |
| Only one spec=0 variant per PriceTable | `PriceVariantErrors.DefaultVariantExists` | Create: lines 113-117 |
| No same-spec overlap | `PriceVariantErrors.OverlapConflict(code)` | Create: lines 119-123 |

### 6.8 Only Same-Spec Conflicts Are Rejected

This is a deliberate design choice. Two variants with different specificities (e.g., V_DEFAULT spec 0 and V_VIP spec 1) can match the same context. This is valid because the most-specific-wins algorithm deterministically picks the higher specificity variant at runtime.

---

## 7. Discount Integration

Discounts operate on top of the resolved base price. The pipeline is:

```
1. IMenuPriceResolver resolves UnitPrice (pre-VAT) for each item
2. CartRecomputeService uses PricingCalculator.ComputeLine with discount = 0 (draft cart)
3. SendOrder triggers TicketRecomputeService which:
   a. Re-derives discount percents from the attached DiscountPolicy
   b. Calls PricingCalculator.ComputeLine with actual discount percents
   c. Calls PricingCalculator.ComputeHeader for ticket totals
```

### 7.1 DiscountResolver (Pure Function)

**File**: `Cashier/Pricing/DiscountResolver.cs` (lines 13-68)

Given an attached discount policy, re-derives the effective percent:

- **PERCENT type**: Value used directly (cap at 100%)
- **FIXED type**: Re-derived: `% = fixedValue / currentSubtotal * 100`
  - TICKET_THRESHOLD: divided by ticket subtotal
  - QUANTITY_ITEM: divided by matching item's subtotal
- Returns `Result` with `Applies=false` when conditions no longer met

### 7.2 PricingCalculator (Stateless Math Engine)

**File**: `Abstraction/Pricing/PricingCalculator.cs` (lines 41-111)

**Single line computation** (`ComputeLine`):

```
Step 1: LineSubtotal = round(Qty * (UnitPrice + ChoicePricePerUnit))
Step 2: 1-cap discount:
        lineDiscRaw = LineSubtotal * LineDiscountPercent / 100
        ticketDiscRaw = LineSubtotal * TicketDiscountPercent / 100
        If |lineDiscRaw| >= |ticketDiscRaw|: line applies, ticket = 0
        Else: ticket applies, line = 0
Step 3: ServiceCharge = round(LineSubtotal * SC%)
Step 4: VatItem = round((LineSubtotal - TotalDiscount) * Vat%)
Step 5: VatSc = round(ServiceCharge * SCVat%)
Step 6: VatAmount = VatItem + VatSc
Step 7: LineTotal = round(LineSubtotal - TotalDiscount + ServiceCharge + Vat)
```

**Header rollup** (`ComputeHeader`):

```
Subtotal   = round(SUM(LineSubtotal))
LineDisc   = round(SUM(LineDiscountAmount))
TicketDisc = round(SUM(TicketDiscountAmount))
SC         = round(SUM(ServiceChargeAmount))
VAT        = round(SUM(VatAmount))
Total      = round(SUM(LineTotal))
RoundingAdjustment = Total - (Subtotal - Discount + SC + VAT)
```

### 7.3 Recompute Services

**CartRecomputeService** (file `Infrastructure/Pricing/CartRecomputeService.cs`):
- Recomputes CartItem line totals after AddCartItem/UpdateCartItem
- Always uses `LineDiscountPercent = 0, TicketDiscountPercent = 0` (cart is draft)
- Updates: `LineSubtotal`, `ServiceChargeAmount`, `VatItemAmount`, `VatScAmount`, `VatAmount`, `LineTotal`

**TicketRecomputeService** (file `Infrastructure/Pricing/TicketRecomputeService.cs`):
- Full recompute: re-derives discount, recomputes each line, rebuilds TicketItemSum buckets
- Re-checks attached DiscountPolicy conditions -- removes policy if no longer qualifies
- Net-negative items (refund rows) get zero discount (`TicketRecomputeService.cs` lines 88-95)
- Rebuilds TicketItemSum buckets: DELETE + INSERT grouped by 10-field dimension (ItemId, UomId, UnitPrice, ChoicePricePerUnit, LineDiscountPercent, TicketDiscountPercent, VatPercent, ServiceChargePercent, ServiceChargeVatPercent)

### 7.4 Cashier Pricing Flow (End-to-End)

```
GetMenu
  -> IMenuPriceResolver.ResolveAsync (most-specific-wins per item)
  -> MenuPricing.ComputePrices (strip/add VAT, return BasePrice + DisplayPrice)
  v
AddCartItem (stores UnitPrice = BasePrice pre-VAT)
  -> CartRecomputeService (discount=0)
  v
SendOrder
  -> TicketRecomputeService (re-derive discount, full recompute)
     -> DiscountResolver.Resolve
     -> PricingCalculator.ComputeLine (per line)
     -> PricingCalculator.ComputeHeader (ticket rollup)
     -> Rebuild TicketItemSum buckets
```

### 7.5 MenuPricing.ComputePrices

**File**: `Cashier/GetMenu/MenuPricing.cs` (lines 9-19)

Normalizes prices for display:

```csharp
public static (decimal BasePrice, decimal DisplayPrice) ComputePrices(
    decimal price, bool isVatIncluded, decimal vatPercent, IRoundingConfig rc)
{
    decimal basePrice = isVatIncluded
        ? Money.Round(price / (1 + vatPercent / 100m), rc, RoundingKeys.PriceDetail)
        : price;
    decimal displayPrice = isVatIncluded
        ? price
        : Money.Round(price * (1 + vatPercent / 100m), rc, RoundingKeys.MenuDisplay);
    return (basePrice, displayPrice);
}
```

- `BasePrice`: pre-VAT, pre-SC -- stored in CartItem/OrderItem
- `DisplayPrice`: all-in VAT, no SC -- shown to guest

---

## 8. Validation Summary

### 8.1 PriceTable Validation

| Condition | Error Code | Location |
|---|---|---|
| Code empty or > 20 chars | FluentValidation | `CreatePriceTable.cs` lines 41-44 |
| Name empty or > 150 chars | FluentValidation | `CreatePriceTable.cs` line 43 |
| Description > 500 chars | FluentValidation | `CreatePriceTable.cs` line 44 |
| BeginDate > EndDate | `PriceTable.DateRangeInvalid` | `CreatePriceTable.cs` lines 55-59 |
| Code duplicate (case-insensitive) | `PriceTable.CodeDuplicate` | `CreatePriceTable.cs` lines 63-69 |
| Not found (update/delete) | `PriceTable.NotFound` | `UpdatePriceTable.cs` line 60 |
| Has variants (delete) | `PriceTable.HasVariants` | `DeletePriceTable.cs` line 44 |

### 8.2 PriceVariant Validation

| Condition | Error Code | Location |
|---|---|---|
| Parent PriceTable not found | `PriceVariant.PriceTableNotFound` | `CreatePriceVariant.cs` line 69 |
| Time range: one NULL but not both | `PriceVariant.TimeRangeInvalid` | `CreatePriceVariant.cs` lines 73-77 |
| Time range: Begin >= End | `PriceVariant.TimeRangeInvalid` | `CreatePriceVariant.cs` lines 195-198 |
| DayMask outside 1..127 | `PriceVariant.DayMaskInvalid` | `CreatePriceVariant.cs` lines 80-83 |
| AppliesToAllAreas=true + non-empty AreaIds | `PriceVariant.AreaListMustBeEmpty` | `CreatePriceVariant.cs` lines 207-210 |
| AppliesToAllAreas=false + empty AreaIds | `PriceVariant.AreaListRequired` | `CreatePriceVariant.cs` lines 217-219 |
| AreaId not found in DB | `PriceVariant.AreaNotFound` | `CreatePriceVariant.cs` lines 221-226 |
| Code duplicate within PriceTable | `PriceVariant.CodeDuplicate` | `CreatePriceVariant.cs` lines 95-100 |
| Second spec=0 variant | `PriceVariant.DefaultVariantExists` | `CreatePriceVariant.cs` lines 113-117 |
| Same-spec 3-dimension overlap | `PriceVariant.OverlapConflict(code)` | `CreatePriceVariant.cs` lines 119-123 |
| Has entries (delete) | `PriceVariant.HasEntries` | `DeletePriceVariant.cs` line 44 |

### 8.3 PriceEntry Validation

| Condition | Error Code | Location |
|---|---|---|
| PriceVariant not found | `PriceEntry.VariantNotFound` | `UpsertPriceEntries.cs` lines 56-60 |
| Duplicate ItemId in payload | `PriceEntry.DuplicateItem` | `UpsertPriceEntries.cs` lines 65-68 |
| ItemId not found in DB | `PriceEntry.ItemNotFound` | `UpsertPriceEntries.cs` lines 72-78 |
| Price negative | `PriceEntry.PriceNegative` | `UpsertPriceEntries.cs` lines 43 (via Validator) |

---

## 9. Error Reference

### PriceTableErrors

| Key | Message | HTTP |
|---|---|---|
| `PriceTable.NotFound` | Khong tim thay bang gia. | 404 |
| `PriceTable.CodeDuplicate` | Ma bang gia da ton tai. | 409 |
| `PriceTable.DateRangeInvalid` | Ngay bat dau phai nho hon hoac bang ngay ket thuc. | 400 |
| `PriceTable.HasVariants` | Khong xoa duoc -- bang gia con variant. Hay xoa cac variant truoc. | 409 |
| `Menu.NoActivePriceTable` | Chua co bang gia hoat dong -- goi Owner | 409 |

### PriceVariantErrors

| Key | Message | HTTP |
|---|---|---|
| `PriceVariant.NotFound` | Khong tim thay variant gia. | 404 |
| `PriceVariant.PriceTableNotFound` | Khong tim thay bang gia cha. | 404 |
| `PriceVariant.CodeDuplicate` | Ma variant da ton tai trong bang gia nay. | 409 |
| `PriceVariant.TimeRangeInvalid` | Khung gio khong hop le: phai nhap ca gio bat dau va ket thuc, BeginTime phai nho hon EndTime. | 400 |
| `PriceVariant.DayMaskInvalid` | DayMask khong hop le -- phai trong khoang 1..127. | 400 |
| `PriceVariant.AreaListRequired` | Khi AppliesToAllAreas=false, phai chon it nhat 1 khu. | 400 |
| `PriceVariant.AreaListMustBeEmpty` | Khi AppliesToAllAreas=true, khong duoc chon khu cu the. | 400 |
| `PriceVariant.AreaNotFound` | Mot hoac nhieu khu duoc chon khong ton tai. | 400 |
| `PriceVariant.DefaultVariantExists` | Bang gia da co 1 variant catch-all (specificity=0). Khong the tao variant catch-all thu 2. | 409 |
| `PriceVariant.HasEntries` | Khong xoa duoc -- variant con entry gia. Hay xoa cac entry truoc. | 409 |
| `PriceVariant.OverlapConflict` | Variant nay xung dot voi variant '{code}' (cung specificity va overlap ca 3 chieu Time/Day/Area). | 409 |

### PriceEntryErrors

| Key | Message | HTTP |
|---|---|---|
| `PriceEntry.VariantNotFound` | Khong tim thay variant gia. | 404 |
| `PriceEntry.ItemNotFound` | Mot hoac nhieu Item trong danh sach gia khong ton tai. | 400 |
| `PriceEntry.PriceNegative` | Gia khong duoc am. | 400 |
| `PriceEntry.DuplicateItem` | Mot Item xuat hien nhieu lan trong danh sach gia. | 400 |

---

## 10. API Endpoints

### 10.1 PriceTables

| Method | Path | Handler | Permission |
|---|---|---|---|
| GET | `/api/price-tables` | `ListPriceTables` | `MasterDataView` |
| GET | `/api/price-tables/{id}` | `GetPriceTable` | `MasterDataView` |
| POST | `/api/price-tables` | `CreatePriceTable` | `MasterDataManage` |
| PUT | `/api/price-tables/{id}` | `UpdatePriceTable` | `MasterDataManage` |
| DELETE | `/api/price-tables/{id}` | `DeletePriceTable` | `MasterDataManage` |

List filters: `search` (code/name), `isActive`, `beginDateFrom`, `beginDateTo`.

### 10.2 PriceVariants

| Method | Path | Handler | Permission |
|---|---|---|---|
| GET | `/api/price-tables/{priceTableId}/variants` | `ListPriceVariants` | `MasterDataView` |
| GET | `/api/price-variants/{id}` | `GetPriceVariant` | `MasterDataView` |
| POST | `/api/price-tables/{priceTableId}/variants` | `CreatePriceVariant` | `MasterDataManage` |
| PUT | `/api/price-variants/{id}` | `UpdatePriceVariant` | `MasterDataManage` |
| DELETE | `/api/price-variants/{id}` | `DeletePriceVariant` | `MasterDataManage` |

### 10.3 PriceEntries

| Method | Path | Handler | Permission |
|---|---|---|---|
| GET | `/api/price-variants/{priceVariantId}/entries` | `ListPriceEntries` | `MasterDataView` |
| PUT | `/api/price-variants/{priceVariantId}/entries` | `UpsertPriceEntries` | `MasterDataManage` |

The Upsert endpoint accepts a full snapshot of entries. BE diffs against DB: inserts new, updates changed, removes deleted. Only bumps `VersionScopes.Pricing` when actual changes exist.

### 10.4 Cashier Pricing (consume only)

| Method | Path | Service | Purpose |
|---|---|---|---|
| GET | `/api/cashier/menu?tableId=X` | `IMenuPriceResolver` + `MenuPricing` | Get menu with resolved prices |
| POST | `/api/cashier/orders/{orderId}/items` | `CartRecomputeService` | Add item to cart (triggers price recompute) |
| POST | `/api/cashier/orders/{orderId}/send` | `TicketRecomputeService` | Send order to kitchen (full pricing pipeline) |

### 10.5 Domain Version Bumps

Every CRUD handler bumps `VersionScopes.Pricing` via `IVersionService.BumpAsync` to trigger FE polling:

| Event | Version Scope Key |
|---|---|
| PriceTable created | `PriceTable.Create(id={id})` |
| PriceTable updated | `PriceTable.Update(id={id})` |
| PriceTable deleted | `PriceTable.Delete(id={id})` |
| PriceVariant created | `PriceVariant.Create(id={id})` |
| PriceVariant updated | `PriceVariant.Update(id={id})` |
| PriceVariant deleted | `PriceVariant.Delete(id={id})` |
| PriceEntries upserted | `PriceEntries.Upsert(variantId={id})` |

---

## 11. Rounding

### 11.1 Money Helper

**File**: `Abstraction/Pricing/Money.cs` (lines 8-15)

All monetary rounding goes through `Money.Round()`. Never call `Math.Round` directly:

```csharp
public static decimal Round(decimal value, IRoundingConfig config, string keyCode)
{
    int digits = config.GetDigits(keyCode);
    return Math.Round(value, digits, MidpointRounding.AwayFromZero);
}
```

### 11.2 RoundingKeys (14 Seeded Keys)

**File**: `Abstraction/Pricing/RoundingKeys.cs` (lines 4-39)

| Key | Default Digits | Domain |
|---|---|---|
| `I_ROUNDPRICEDETAIL` | 2 | PriceEntry / BasePrice |
| `I_ROUNDMENUDISPLAY` | 0 | DisplayPrice |
| `I_ROUNDLINESUBTOTAL` | 2 | Line subtotal |
| `I_ROUNDLINEDISCOUNT` | 2 | Line discount amount |
| `I_ROUNDLINESC` | 2 | Line service charge |
| `I_ROUNDLINEVATITEM` | 0 | Line VAT on items |
| `I_ROUNDLINEVATSC` | 0 | Line VAT on SC |
| `I_ROUNDLINETOTAL` | 0 | Line total |
| `I_ROUNDTICKETSUBTOTAL` | 2 | Ticket subtotal |
| `I_ROUNDTICKETDISCOUNT` | 2 | Ticket discount total |
| `I_ROUNDTICKETSC` | 2 | Ticket service charge total |
| `I_ROUNDTICKETVAT` | 0 | Ticket VAT total |
| `I_ROUNDTICKETTOTAL` | 0 | Ticket total amount |
| `I_ROUNDTICKETADJUST` | 2 | Rounding adjustment |

### 11.3 RoundingConfigService

**File**: `Infrastructure/Pricing/RoundingConfigService.cs` (lines 15-39)

- Caches all 14 keys in `IMemoryCache` with 5-minute TTL
- Falls back to `RoundingKeys.Defaults` when a key is missing
- `Invalidate()` called by `UpdateRoundingConfig` handler to drop cache

---

## 12. Frontend (NextERP)

### 12.1 WinPricing Component

**File**: `NextERP/components/windows/WinPricing.tsx` (1036 lines)

The WinPricing screen has three main areas:

1. **Top**: PriceTable list (Syncfusion Grid with inline Normal edit, DataManager-driven CRUD)
2. **Bottom tabs**: "Chi tiet gia" (price entry grid), "Dieu kien ap dung" (variant conditions), "Lich su thao tac" (audit log placeholder)
3. **Dialog**: Variant scope editor with Time/Day/Area configuration

Key UX patterns:
- **Price entry grid**: Batch edit mode (`editSettings.mode = "Batch"`). Cell edits set a dirty flag. Toolbar button "Luu gia (N)" bulk-upserts per dirty variant.
- **Variant scope dialog**: Three field sets: Time (checkbox "Ca ngay" or time range), Day (chip-style day bit toggles), Area (chip-style area toggles)
- **Category tree**: Syncfusion TreeView filtered to HANG_BAN subtree, ancestor-inclusive
- **PriceTable DataManager**: Custom `buildDataManager` adaptor that maps Grid Add/Edit/Delete toolbar buttons to REST API calls. The Grid auto-refreshes after mutations.

### 12.2 API Client

**File**: `NextERP/lib/api/pricing.ts` (71 lines)

Typed API client covering all CRUD endpoints plus upsert entries. Query filters match backend parameters.

### 12.3 Type Definitions

**File**: `NextERP/types/api/pricing.ts` (59 lines)

TypeScript interfaces mirroring the backend Response records:
- `PriceTable`, `PriceVariant`, `PriceEntry`, `PriceEntryUpsertResult`
- `PriceTableUpsert`, `PriceVariantUpsert`, `PriceEntryInput` (request shapes)

---

## 13. Design Decisions and Rationale

### 13.1 Why 3-Layer Architecture?

See section 4.3. In short: separation of strategy lifecycle (PriceTable), conditional scenario (PriceVariant), and price values (PriceEntry) allows independent management of each concern.

### 13.2 Why DayMask Bitmask Instead of CSV?

See section 3.3. Performance (O(1) bitwise AND), storage efficiency (nullable int), and simple validation (range check). Also enables set operations (union, intersection) at both configuration time (overlap detection) and runtime (day matching).

### 13.3 Why Most-Specific-Wins Instead of Priority Numbers?

See section 4.2. Eliminates manual priority assignment -- the system infers priority from constraint dimensions. Self-documenting and deterministic.

### 13.4 Why Most-Specific-Wins Instead of Layered Discounts?

The system does NOT apply multiple matching variants additively. Only one variant per item per context. This avoids compounding price changes (e.g., a VIP markup + Happy Hour discount both applying to the same item). If the Owner wants a combined effect, they create a variant with higher specificity that explicitly sets the desired price.

### 13.5 Why Same-Spec Overlap Only?

Different specificity variants can coexist even when matching the same context. The most-specific-wins algorithm deterministically picks the right one. Only same-specificity conflicts are rejected because there is no tiebreaker rule for them (and CreatedAt would be an arbitrary tiebreak).

### 13.6 Why Save-Time Validation Instead of Runtime Error?

Validation at save time (in CreatePriceVariant / UpdatePriceVariant handlers) catches configuration errors before they affect customers. If overlap were only detected at runtime, the system would silently pick one variant (via CreatedAt tiebreak), and the Owner would not realize two conflicting variants were active.

### 13.7 Why IsVatIncluded at PriceEntry Level?

VAT inclusion is an attribute of the configured price, not of the item itself. One item might have an "all-in" price in one variant and an "ex-VAT" price in another (though in practice this would be confusing). The flag normalizes to pre-VAT at the MenuPricing boundary so the downstream pricing pipeline (`PricingCalculator`, `CartRecomputeService`, `TicketRecomputeService`) always works with pre-VAT values consistently.

### 13.8 Why PricingCalculator Is Stateless?

The pricing calculator (file `PricingCalculator.cs`) takes all inputs as parameters and returns computed results as a record. This makes it:
- **Testable**: No mocking needed. Unit tests cover all code paths by varying inputs.
- **Deterministic**: Same inputs always produce same outputs.
- **Shareable**: Used by both CartRecomputeService (discount=0) and TicketRecomputeService (with discount).
- **Thread-safe**: No mutable state.

### 13.9 Why IMenuPriceResolver Is a Separate Interface?

The resolver (file `IMenuPriceResolver.cs`) extracts the price resolution logic from the GetMenu handler so that the cashier write flow (single item at add-to-cart) produces the same price as the menu read flow. This guarantees consistency between what the guest sees and what the cashier charges.

---

## 14. Test Coverage

| Test File | Lines | What It Covers |
|---|---|---|
| `tests/.../Pricing/PricingCalculatorTests.cs` | 133 | 7 test cases: single line, multi-line, discount 1-cap, refund, cart line invariant, VatAfterDiscount, RoundingAdjustment |
| `tests/.../Pricing/DiscountResolverTests.cs` | 71 | 5 test cases: fixed ticket discount derives %, percent used directly, below threshold, caps at 100% |
| `tests/.../Pricing/MoneyTests.cs` | 30 | Rounding edge cases |
| `tests/.../Pricing/TicketRecomputeIntegrationTests.cs` | 224 | End-to-end against real Postgres: seed ticket + order items -> recompute -> assert header rollup + TicketItemSum buckets |
| `tests/.../Cashier/GetMenuPriceResolutionTests.cs` | 49 | MenuPricing VAT normalization, most-specific-wins tiebreaking |
| `tests/.../Cashier/PricingIntegrationTests.cs` | ~35k chars | Full cashier flows: VatIncluded/VatExcluded items, SendOrder totals, discount auto-apply, ordering loop |

---

## 15. Source Files Reference

### Domain

| File | Lines | Content |
|---|---|---|
| `src/Rpom.Domain/Menu/PriceTable.cs` | 30 | Entity definition |
| `src/Rpom.Domain/Menu/PriceVariant.cs` | 56 | Entity definition + Specificity property |
| `src/Rpom.Domain/Menu/PriceVariantArea.cs` | 23 | Junction entity |
| `src/Rpom.Domain/Menu/PriceEntry.cs` | 30 | Entity definition |
| `src/Rpom.Domain/Menu/PriceTableErrors.cs` | 27 | Error definitions |
| `src/Rpom.Domain/Menu/PriceVariantErrors.cs` | 51 | Error definitions |
| `src/Rpom.Domain/Menu/PriceEntryErrors.cs` | 23 | Error definitions |

### Application

| File | Lines | Content |
|---|---|---|
| `src/Rpom.Application/Abstraction/Pricing/IMenuPriceResolver.cs` | 25 | Interface |
| `src/Rpom.Application/Abstraction/Pricing/PricingCalculator.cs` | 112 | Stateless math engine |
| `src/Rpom.Application/Abstraction/Pricing/Money.cs` | 16 | Rounding helper |
| `src/Rpom.Application/Abstraction/Pricing/RoundingKeys.cs` | 40 | 14 seeded rounding keys |
| `src/Rpom.Application/Cashier/GetMenu/MenuPricing.cs` | 29 | VAT normalization, winner pick |
| `src/Rpom.Application/Cashier/Pricing/DiscountResolver.cs` | 69 | Discount percent re-derivation |
| `src/Rpom.Application/PriceVariants/Shared/OverlapChecker.cs` | 103 | Save-time conflict detection |
| `src/Rpom.Application/PriceTables/CreatePriceTable/CreatePriceTable.cs` | 107 | Create handler + validation |
| `src/Rpom.Application/PriceTables/UpdatePriceTable/UpdatePriceTable.cs` | 150 | Update handler + audit diff |
| `src/Rpom.Application/PriceTables/DeletePriceTable/DeletePriceTable.cs` | 72 | Delete handler |
| `src/Rpom.Application/PriceTables/GetPriceTable/GetPriceTable.cs` | 43 | Get by id |
| `src/Rpom.Application/PriceTables/ListPriceTables/ListPriceTables.cs` | 67 | List with filters |
| `src/Rpom.Application/PriceVariants/CreatePriceVariant/CreatePriceVariant.cs` | 254 | Create handler + full validation |
| `src/Rpom.Application/PriceVariants/UpdatePriceVariant/UpdatePriceVariant.cs` | 304 | Update handler + area diff |
| `src/Rpom.Application/PriceVariants/DeletePriceVariant/DeletePriceVariant.cs` | 80 | Delete handler |
| `src/Rpom.Application/PriceVariants/GetPriceVariant/GetPriceVariant.cs` | 75 | Get by id with area list |
| `src/Rpom.Application/PriceVariants/ListPriceVariants/ListPriceVariants.cs` | 78 | List by table with specificity |
| `src/Rpom.Application/PriceEntries/UpsertPriceEntries/UpsertPriceEntries.cs` | 156 | Bulk upsert (full snapshot) |
| `src/Rpom.Application/PriceEntries/ListPriceEntries/ListPriceEntries.cs` | 65 | List by variant with item info |

### Infrastructure

| File | Lines | Content |
|---|---|---|
| `src/Rpom.Infrastructure/Pricing/MenuPriceResolver.cs` | 87 | Runtime price resolution |
| `src/Rpom.Infrastructure/Pricing/CartRecomputeService.cs` | 42 | Cart-level recompute |
| `src/Rpom.Infrastructure/Pricing/TicketRecomputeService.cs` | 192 | Ticket-level recompute + bucket rebuild |
| `src/Rpom.Infrastructure/Pricing/RoundingConfigService.cs` | 41 | Cached rounding config |
| `src/Rpom.Infrastructure/Database/Configurations/Menu/PriceTableConfiguration.cs` | 23 | EF config |
| `src/Rpom.Infrastructure/Database/Configurations/Menu/PriceVariantConfiguration.cs` | 33 | EF config |
| `src/Rpom.Infrastructure/Database/Configurations/Menu/PriceVariantAreaConfiguration.cs` | 28 | EF config |
| `src/Rpom.Infrastructure/Database/Configurations/Menu/PriceEntryConfiguration.cs` | 33 | EF config |

### API

| File | Lines | Content |
|---|---|---|
| `src/Rpom.Api/Endpoints/Erp/PriceTables/*Endpoint.cs` | 5 files | PriceTable CRUD endpoints |
| `src/Rpom.Api/Endpoints/Erp/PriceVariants/*Endpoint.cs` | 5 files | PriceVariant CRUD endpoints |
| `src/Rpom.Api/Endpoints/Erp/PriceEntries/*Endpoint.cs` | 2 files | PriceEntry list + upsert endpoints |

### Frontend

| File | Lines | Content |
|---|---|---|
| `NextERP/components/windows/WinPricing.tsx` | 1036 | WinPricing UI component |
| `NextERP/lib/api/pricing.ts` | 71 | API client |
| `NextERP/types/api/pricing.ts` | 59 | TypeScript types |

### Tests

| File | Lines | Content |
|---|---|---|
| `tests/.../Pricing/PricingCalculatorTests.cs` | 133 | Unit tests for pricing math |
| `tests/.../Pricing/DiscountResolverTests.cs` | 71 | Unit tests for discount derivation |
| `tests/.../Pricing/MoneyTests.cs` | 30 | Rounding tests |
| `tests/.../Pricing/TicketRecomputeIntegrationTests.cs` | 224 | Integration test against Postgres |
| `tests/.../Cashier/GetMenuPriceResolutionTests.cs` | 49 | MenuPricing unit tests |
| `tests/.../Cashier/PricingIntegrationTests.cs` | Large | Full cashier end-to-end tests |
