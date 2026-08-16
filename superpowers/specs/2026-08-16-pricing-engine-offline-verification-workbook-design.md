# RPOM Pricing Engine Offline Verification Workbook Design

**Date:** 2026-08-16

**Status:** Implemented; automated verification complete; Microsoft Excel for Windows smoke check pending

**Deliverable:** `artifacts/RPOM_Pricing_Engine_Offline_Verification.xlsx`

## 1. Goal

Create a self-contained Microsoft Excel workbook that explains RPOM's pricing engine and proves its formulas across price resolution, VAT normalization, set-menu choice pricing, discounts, service charge, rounding, ticket rollup, refunds, table transfer, and payment totals.

The workbook is intended for a Windows-based capstone defense. It must run completely offline and must not connect to the RPOM API, PostgreSQL, Power Query, or any external data source.

## 2. Source of Truth

The workbook must follow current backend source code rather than copying formulas only from dated documentation.

Primary implementation sources:

- `Rpom-backend/src/Rpom.Infrastructure/Pricing/MenuPriceResolver.cs`
- `Rpom-backend/src/Rpom.Application/Cashier/GetMenu/MenuPricing.cs`
- `Rpom-backend/src/Rpom.Application/Abstraction/Pricing/PricingCalculator.cs`
- `Rpom-backend/src/Rpom.Application/Abstraction/Pricing/Money.cs`
- `Rpom-backend/src/Rpom.Application/Abstraction/Pricing/RoundingKeys.cs`
- `Rpom-backend/src/Rpom.Infrastructure/Pricing/CartRecomputeService.cs`
- `Rpom-backend/src/Rpom.Infrastructure/Pricing/TicketRecomputeService.cs`
- `Rpom-backend/src/Rpom.Infrastructure/Pricing/RefreshPaymentTotalsService.cs`
- `Rpom-backend/src/Rpom.Application/DiscountPolicies/DiscountEvaluator.cs`
- `Rpom-backend/src/Rpom.Application/Cashier/Pricing/DiscountResolver.cs`
- `Rpom-backend/src/Rpom.Application/Cashier/TransferTable/TransferTable.cs`
- `Rpom-backend/src/Rpom.Infrastructure/Database/Seeding/Essential/ConfigValueSeeder.cs`
- `Rpom-backend/src/Rpom.Infrastructure/Database/Seeding/Essential/RoundingConfigSeeder.cs`
- `Rpom-backend/src/Rpom.Infrastructure/Database/Seeding/Presentation/PresentationSeedCatalog.cs`
- `Rpom-backend/src/Rpom.Infrastructure/Database/Seeding/Presentation/PresentationPricingSeeder.cs`

Supporting documentation:

- `04-specs/Pricing.md`
- `07-features/03-pricing.md`
- `07-features/09-discount-policies.md`
- `06-design-history/specs/2026-06-06-pricing-billing-spec.md`

## 3. Scope

### Included

- Pricing-related `ConfigValue` rows.
- All 14 `RoundingConfig` rows.
- Area service-charge configuration.
- Item VAT configuration.
- PriceTable effective-date resolution.
- PriceVariant area, day, and time matching.
- Variant specificity and winner selection.
- PriceEntry VAT-inclusive and VAT-exclusive normalization.
- Set-menu choice extra price.
- Draft cart line calculation.
- Sent order-line calculation.
- Ticket-level and item-level discounts.
- Percentage and fixed-amount discounts.
- Manual and automatic policy math; policy selection UI behavior is descriptive only.
- One-level discount winner rule.
- Ticket header rollup and rounding adjustment.
- Negative-quantity refund lines.
- Table transfer service-charge behavior.
- Paid, refund, and change totals.
- Manual paste of backend results and automatic PASS/FAIL comparison.

### Excluded

- SQL generation or database import.
- API calls and production credentials.
- Power Query and external connections.
- Macros and VBA.
- Multi-currency, excise tax, tips, deposits, hourly billing, or other out-of-scope v1 pricing features.
- Changes to backend pricing behavior.

## 4. Important Configuration Distinction

The workbook must make this distinction explicit:

- `restaurant.vat_default_percent` and `restaurant.service_charge_default_percent` exist in `ConfigValue` and are seeded, but current pricing calculation does not read them directly.
- Runtime item VAT comes from `Item.VatPercent`.
- Runtime service charge comes from `Area.ServiceChargePercent` and `Area.ServiceChargeVatPercent`, snapshotted into the Ticket.
- `transfer.use_target_area_service_charge` is a runtime `ConfigValue` consumed by table transfer.
- Rounding precision is stored in the separate `RoundingConfig` table, not `ConfigValue`.

The workbook must show an `EngineUsage` status for each configuration row so seeded-but-unused defaults are not presented as active pricing inputs.

## 5. Workbook Structure

The workbook contains exactly 11 worksheets in this order.

### `00_HUONG_DAN`

- Purpose of the workbook.
- Offline usage instructions.
- Recommended presentation sequence.
- Color legend.
- Instructions for entering `Backend Actual` values.
- Explanation of `NOT CHECKED`, `PASS`, and `FAIL`.
- Navigation links to every sheet.

### `01_PRICING_ENGINE`

Explain the end-to-end pipeline:

```text
Date + time + area
-> active PriceTable
-> matching PriceVariants
-> specificity winner per item
-> PriceEntry
-> VAT normalization
-> pricing snapshots
-> set-menu choice price
-> line calculation
-> discount re-evaluation
-> ticket rollup
-> payment totals
```

The sheet must distinguish `RawPrice`, `BasePrice`, `DisplayPrice`, `LineSubtotal`, `LineTotal`, and `Ticket.TotalAmount`. It must explain why menu display price does not include service charge and can differ from the final line total.

### `02_CONFIG_VALUE`

Columns:

- Code
- DefaultValue
- EditableValue
- ValueType
- Group
- Description
- EngineUsage
- EffectiveSource
- BackendReference

At minimum include:

- `restaurant.vat_default_percent`
- `restaurant.service_charge_default_percent`
- `transfer.use_target_area_service_charge`

Other operational configuration must not be mixed into this sheet unless it changes a pricing formula or pricing lifecycle.

### `03_ROUNDING_CONFIG`

Include all 14 keys and current seeded digit counts:

| Key | Digits |
|---|---:|
| `I_ROUNDPRICEDETAIL` | 2 |
| `I_ROUNDMENUDISPLAY` | 0 |
| `I_ROUNDLINESUBTOTAL` | 2 |
| `I_ROUNDLINEDISCOUNT` | 2 |
| `I_ROUNDLINESC` | 2 |
| `I_ROUNDLINEVATITEM` | 0 |
| `I_ROUNDLINEVATSC` | 0 |
| `I_ROUNDLINETOTAL` | 0 |
| `I_ROUNDTICKETSUBTOTAL` | 2 |
| `I_ROUNDTICKETDISCOUNT` | 2 |
| `I_ROUNDTICKETSC` | 2 |
| `I_ROUNDTICKETVAT` | 0 |
| `I_ROUNDTICKETTOTAL` | 0 |
| `I_ROUNDTICKETADJUST` | 2 |

Excel `ROUND` must be used because it matches backend midpoint rounding away from zero, including negative values.

### `04_MASTER_DATA`

Provide editable, normalized sections for:

- Areas and service-charge percentages.
- Items and VAT percentages.
- PriceTables and date windows.
- PriceVariants, day masks, time windows, and area scope.
- PriceEntries and `IsVatIncluded`.
- Set-menu choice categories and choice extra prices.

Seed-aligned rows must be visually distinguished from additional mathematical test rows.

### `05_PRICE_RESOLUTION`

For each test context, expose intermediate columns:

- Evaluation date and time.
- Area.
- PriceTable active match.
- Day bit.
- Variant date/time/day/area matches.
- Specificity.
- Tie-break CreatedAt.
- Winning variant.
- Winning PriceEntry.
- Resolution status.

The winner rule is highest specificity, then newest `CreatedAt`.

### `06_DISCOUNT_POLICY`

Represent policy headers, conditions, item buckets, and evaluation output.

Supported combinations:

- `TICKET_THRESHOLD` + `PERCENT`
- `TICKET_THRESHOLD` + `FIXED`
- `QUANTITY_ITEM` + `PERCENT`
- `QUANTITY_ITEM` + `FIXED`
- Optional area scope.
- Optional day-of-week scope.

When multiple conditions match, mirror current source behavior: highest numeric `DiscountValue` wins. The sheet must state that this is the implementation rule even when conditions use different apply types.

### `07_LINE_CALCULATOR`

Each row is one pricing line. All intermediate values remain visible. Input rows can reference the price-resolution and discount sheets or use explicit test values.

### `08_TICKET_ROLLUP`

Group line results by TicketCode and compute ticket header totals. Exclude cancelled lines and zero-quantity lines from rollup. Include payment rows and derive paid, refund, and change amounts.

### `09_TEST_MATRIX`

Each assertion is a separate row with:

- TestCaseId
- Group
- Scenario
- Field
- Expected
- BackendActual
- Tolerance
- Difference
- Status
- FormulaId
- BackendReference

Blank `BackendActual` produces `NOT CHECKED`, never `FAIL`.

### `10_FORMULA_REFERENCE`

Provide a defense-ready formula catalog:

- FormulaId
- Business name
- Mathematical expression
- Calculation order
- Rounding key
- Backend class/method
- Notes and edge behavior

## 6. Pricing Formulas

### Menu price normalization

```text
If IsVatIncluded:
    BasePrice = ROUND(RawPrice / (1 + VatPercent / 100), PRICE_DETAIL_DIGITS)
    DisplayPrice = RawPrice
Else:
    BasePrice = RawPrice
    DisplayPrice = ROUND(RawPrice * (1 + VatPercent / 100), MENU_DISPLAY_DIGITS)
```

Display price includes item VAT but never includes service charge.

### Choice price

```text
ChoicePricePerUnit = SUM(selected choice ExtraPrice)
```

### Line calculation

```text
LineSubtotal = ROUND(
    Quantity * (UnitPrice + ChoicePricePerUnit),
    LINE_SUBTOTAL_DIGITS)

LineDiscountRaw = LineSubtotal * LineDiscountPercent / 100
TicketDiscountRaw = LineSubtotal * TicketDiscountPercent / 100

If ABS(LineDiscountRaw) >= ABS(TicketDiscountRaw):
    LineDiscountAmount = ROUND(LineDiscountRaw, LINE_DISCOUNT_DIGITS)
    TicketDiscountAmount = 0
Else:
    LineDiscountAmount = 0
    TicketDiscountAmount = ROUND(TicketDiscountRaw, LINE_DISCOUNT_DIGITS)

TotalDiscountAmount = LineDiscountAmount + TicketDiscountAmount

ServiceChargeAmount = ROUND(
    LineSubtotal * ServiceChargePercent / 100,
    LINE_SC_DIGITS)

VatItemAmount = ROUND(
    (LineSubtotal - TotalDiscountAmount) * VatPercent / 100,
    LINE_VAT_ITEM_DIGITS)

VatScAmount = ROUND(
    ServiceChargeAmount * ServiceChargeVatPercent / 100,
    LINE_VAT_SC_DIGITS)

VatAmount = VatItemAmount + VatScAmount

LineTotal = ROUND(
    LineSubtotal - TotalDiscountAmount + ServiceChargeAmount + VatAmount,
    LINE_TOTAL_DIGITS)
```

Service charge is calculated from gross line subtotal, not the post-discount amount.

### Fixed discount conversion

```text
Ticket fixed percent = FixedAmount / TicketSubtotal * 100
Item fixed percent = FixedAmount / MatchedItemSubtotal * 100
Effective percent = MIN(100, derived percent)
```

The derived percentage is re-applied during recompute so refunds, cancellations, merges, and splits scale consistently with the current subtotal.

### Ticket rollup

```text
Subtotal = ROUND(SUM(LineSubtotal), TICKET_SUBTOTAL_DIGITS)
LineDiscountTotal = ROUND(SUM(LineDiscountAmount), TICKET_DISCOUNT_DIGITS)
TicketDiscountTotal = ROUND(SUM(TicketDiscountAmount), TICKET_DISCOUNT_DIGITS)
DiscountAmount = LineDiscountTotal + TicketDiscountTotal
ServiceChargeAmount = ROUND(SUM(LineServiceCharge), TICKET_SC_DIGITS)
VatAmount = ROUND(SUM(LineVatAmount), TICKET_VAT_DIGITS)
TotalAmount = ROUND(SUM(LineTotal), TICKET_TOTAL_DIGITS)
RoundingAdjustment = ROUND(
    TotalAmount - (Subtotal - DiscountAmount + ServiceChargeAmount + VatAmount),
    TICKET_ADJUST_DIGITS)
```

### Payment totals

```text
PaidAmount = SUM(Successful PaymentAmount)
RefundAmount = MAX(0, PaidAmount - TotalAmount)
ChangeAmount = -SUM(Successful negative PaymentAmount)
```

## 7. Presentation Data

Use real presentation baseline names wherever possible.

Areas:

- `Sảnh chính`: SC 0%, SC VAT 0%.
- `Khu VIP`: SC 5%, SC VAT 8%.
- `Khu Sân Vườn`: SC 0%, SC VAT 0%.
- `Phòng Riêng`: SC 10%, SC VAT 8%.

Pricing:

- `PT-NIEM-YET` — Bảng giá niêm yết nhà hàng.
- `PV-NIEM-YET` — Giá niêm yết.
- `PV-VIP-UUDAI` — area-specific defense flow variant.
- Descriptive additional variants such as `PV-GIO-TRUA` and `PV-CUOI-TUAN`; never use names such as Demo 1 or Demo 2.

Representative items:

- `MC_PHO_057` — Phở bò tái.
- `MC_COM_037` — Cơm gà xối mỡ.
- `KV_CHIEN_013` — Chả giò rế.
- `DOUONG_NGOT_141` — Coca-Cola lon.
- `DOUONG_NGOT_142` — Pepsi lon.
- `CB_TRUA_VAN_PHONG` — Set cơm trưa văn phòng.

Discounts:

- `GIAM10`: 10% from 200,000 VND and 15% from 500,000 VND.
- `GIAM100`: fixed 100,000 VND from 1,000,000 VND.
- `UUDAI_VIP5`: manually applied quantity-item/fixed-amount scenario used by the defense flow.

Set menu:

- `Set cơm trưa văn phòng`.
- `Chọn nước dùng kèm`.
- Coca-Cola and Pepsi choices with editable extra prices.

## 8. Verification Matrix Coverage

The workbook must contain test cases for:

1. PriceTable effective-date matching.
2. Default variant.
3. Area-only, day-only, and time-only variants.
4. Specificity levels 0 through 3.
5. Highest-specificity winner.
6. Newest-created tie-break.
7. Exclusive EndTime boundary.
8. Missing PriceEntry.
9. VAT-inclusive price.
10. VAT-exclusive price.
11. VAT rates 0%, 8%, and 10%.
12. No service charge.
13. Service charge with separate service-charge VAT.
14. Set menu without extra price.
15. Set menu with one or multiple extra-price choices.
16. No discount.
17. Line discount greater than ticket discount.
18. Ticket discount greater than line discount.
19. Equal discounts, where line discount wins.
20. Ticket-threshold percent.
21. Ticket-threshold fixed amount.
22. Quantity-item percent.
23. Quantity-item fixed amount.
24. Fixed discount capped at 100%.
25. Day mismatch.
26. Area mismatch.
27. Quantity threshold mismatch.
28. Multiple matching conditions, highest numeric DiscountValue wins.
29. Negative-quantity refund line.
30. Net item quantity less than or equal to zero disables discount.
31. Cancelled and zero-quantity lines excluded.
32. Mixed VAT rates in one ticket.
33. Transfer with target-area service charge enabled.
34. Transfer while retaining old service charge.
35. Non-zero rounding adjustment.
36. Underpayment, exact payment, overpayment, and handed-back cash.
37. Positive and negative midpoint rounding.

## 9. Input Validation and Visual Rules

- Yellow cells: editable input.
- Blue cells: calculated output.
- Gray cells: source-aligned reference data.
- Green cells: PASS.
- Red cells: FAIL.
- Neutral cells: NOT CHECKED.
- Validate booleans, discount/apply types, weekdays, day masks, percentages, quantities, prices, date windows, time windows, and rounding digits.
- Show explicit warnings for missing references, nonmatching variants, same-specificity overlap, malformed discount conditions, and fixed discounts capped at 100%.
- Keep helper calculations visible for defense traceability.
- Freeze headers, enable filters, and use VND number formats.

## 10. Offline and Compatibility Requirements

- Target Microsoft Excel on Windows.
- Use no macros, external links, or external connections.
- Prefer broadly compatible functions such as `ROUND`, `IF`, `SUM`, `SUMIFS`, `INDEX`, and `MATCH`.
- Configure workbook calculation mode as automatic.
- Set full recalculation on load so Excel computes formula caches when first opened.
- A blank backend comparison value must remain distinguishable from numeric zero.

## 11. Generation and Verification

Create a reproducible generator:

```text
scripts/generate_pricing_verification_workbook.py
```

The generator uses the locally available `openpyxl` package and writes:

```text
artifacts/RPOM_Pricing_Engine_Offline_Verification.xlsx
```

Verification must:

- Reload the produced workbook with `openpyxl`.
- Confirm exactly 11 sheets in the specified order.
- Confirm calculation mode and full-recalculation flags.
- Confirm there are no external links or connections.
- Confirm expected cells contain Excel formulas.
- Confirm required validation and conditional-formatting ranges exist.
- Independently calculate representative expected values in Python.
- Assert known outputs for price normalization, discount winner selection, service charge, VAT, line total, ticket rollup, refund, and negative rounding.
- Confirm every FormulaId used by the test matrix exists in `10_FORMULA_REFERENCE`.

The development machine has no Excel or LibreOffice calculation engine. Therefore formula correctness is verified independently in Python, and Microsoft Excel performs full workbook recalculation when the file is opened on Windows.

## 12. Acceptance Criteria

- The workbook opens without repair warnings in Microsoft Excel on Windows.
- It contains the approved 11 worksheets in the approved order.
- It is fully usable offline.
- All required presentation data uses real business names.
- All formulas match current backend implementation.
- All 14 rounding keys are editable and participate in calculations.
- Test cases cover all 37 required behaviors.
- Backend Actual values can be pasted without modifying formula cells.
- Blank Actual values show NOT CHECKED.
- Numeric agreement within the row tolerance shows PASS; disagreement shows FAIL with the difference.
- No SQL export, credential, macro, API call, or external data connection is present.

## 13. Implementation Evidence and Windows Handoff

Implemented files:

- Generator: `scripts/generate_pricing_verification_workbook.py`.
- Generator package: `scripts/pricing_workbook/`.
- Automated verification: `verify/test_pricing_workbook_calculator.py`, `verify/test_pricing_workbook_catalog.py`, and `verify/test_pricing_workbook_structure.py`.
- Deliverable: `artifacts/RPOM_Pricing_Engine_Offline_Verification.xlsx`.

Automated acceptance evidence on 2026-08-16:

- 49 tests passed.
- Exactly 11 worksheets in the approved order.
- 628 Excel formulas.
- All 14 named rounding inputs.
- 50 explicit verification cases covering every required behavior tag.
- 16 independent `Decimal` oracle assertions.
- 28 data-validation definitions.
- Six independently filterable Excel Tables in `04_MASTER_DATA`.
- Deterministic workbook structure across two independent generations.
- Zero macro, connection, external-link, or external-workbook relationship.
- XLSX ZIP integrity check passed.

The development host does not have Microsoft Excel or LibreOffice, so automated verification cannot populate formula caches or reproduce the final Windows rendering engine. On the presentation computer, open the workbook once in Microsoft Excel for Windows, allow automatic full recalculation to finish, then save the file once. Confirm that Excel displays no repair dialog; this is the remaining manual smoke check.
