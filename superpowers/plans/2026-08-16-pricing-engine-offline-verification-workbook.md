# RPOM Pricing Engine Offline Verification Workbook Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Generate and verify a completely offline Windows Excel workbook that explains RPOM pricing and proves the current backend formulas across the approved 37 behavior groups.

**Architecture:** A small Python package owns immutable pricing presentation data, a backend-equivalent decimal oracle, workbook styling/sheet builders, and structural verification. A single CLI deterministically writes the `.xlsx`; `unittest` reloads the artifact with `openpyxl`, checks formulas and offline constraints, and compares representative results against independent Python calculations.

**Tech Stack:** Python 3, `decimal.Decimal`, `unittest`, openpyxl 3.1.5, Microsoft Excel formulas, Markdown.

## Global Constraints

- Work only in the `docs` repository on branch `Long`.
- Preserve the unrelated modification in `07-features/13-reports-analytics.md`; never stage it.
- Authoritative design: `superpowers/specs/2026-08-16-pricing-engine-offline-verification-workbook-design.md`.
- Final artifact: `artifacts/RPOM_Pricing_Engine_Offline_Verification.xlsx`.
- Generator entry point: `scripts/generate_pricing_verification_workbook.py`.
- The workbook has exactly 11 worksheets, in the approved order.
- Use no macro, VBA, API, PostgreSQL, SQL export, Power Query, external workbook link, or external data connection.
- Use real Vietnamese business names from the presentation seed; never use names such as `Demo 1` or `Demo 2`.
- Yellow means editable input, blue calculated output, gray source reference, green PASS, red FAIL, and neutral NOT CHECKED.
- Prefer `ROUND`, `IF`, `SUM`, `SUMIFS`, `INDEX`, and `MATCH`; do not depend on Microsoft 365-only dynamic-array functions.
- Set automatic calculation and full calculation on load.
- Use `unittest`, not `pytest`, because `pytest` is not installed in the workspace.
- Keep the Python calculation oracle independent from the Excel formula builder so one implementation cannot silently validate itself.
- Every implementation task follows red-green-refactor and receives a focused commit.

---

## File structure

Generator package:

- `scripts/pricing_workbook/__init__.py`: exports the public build and verify functions.
- `scripts/pricing_workbook/catalog.py`: immutable source-aligned rows, formula references, and at least 37 explicit verification cases.
- `scripts/pricing_workbook/calculator.py`: independent `Decimal` implementation of backend rounding, line totals, rollup, payments, and price normalization.
- `scripts/pricing_workbook/styles.py`: workbook palette, number formats, common headers, navigation, validation, and conditional formatting helpers.
- `scripts/pricing_workbook/reference_sheets.py`: builds `00_HUONG_DAN`, `01_PRICING_ENGINE`, `02_CONFIG_VALUE`, `03_ROUNDING_CONFIG`, `04_MASTER_DATA`, and `10_FORMULA_REFERENCE`.
- `scripts/pricing_workbook/calculation_sheets.py`: builds `05_PRICE_RESOLUTION`, `06_DISCOUNT_POLICY`, `07_LINE_CALCULATOR`, and `08_TICKET_ROLLUP`.
- `scripts/pricing_workbook/test_matrix_sheet.py`: builds `09_TEST_MATRIX` and its PASS/FAIL/NOT CHECKED formulas.
- `scripts/pricing_workbook/workbook.py`: creates sheets in order, wires cross-sheet ranges, and saves the workbook.
- `scripts/pricing_workbook/verify.py`: reloads the artifact and enforces structural, formula, validation, offline, and formula-ID invariants.
- `scripts/generate_pricing_verification_workbook.py`: command-line entry point.

Tests and artifact:

- `verify/test_pricing_workbook_calculator.py`: independent numeric oracle tests.
- `verify/test_pricing_workbook_catalog.py`: exact catalog and coverage tests.
- `verify/test_pricing_workbook_structure.py`: generated workbook structure/offline/formula tests.
- `artifacts/RPOM_Pricing_Engine_Offline_Verification.xlsx`: generated deliverable.

---

### Task 1: Implement the independent backend-equivalent pricing oracle

**Files:**
- Create: `scripts/pricing_workbook/__init__.py`
- Create: `scripts/pricing_workbook/calculator.py`
- Create: `verify/test_pricing_workbook_calculator.py`

**Interfaces:**
- Produces: `round_away(value: Decimal, digits: int) -> Decimal`.
- Produces: `normalize_menu_price(raw_price, vat_percent, is_vat_included, price_digits, display_digits) -> PriceNormalization`.
- Produces: `calculate_line(inputs: LineInputs, rounding: Mapping[str, int]) -> LineResult`.
- Produces: `rollup_ticket(lines: Sequence[RollupLine], rounding: Mapping[str, int]) -> TicketResult`.
- Produces: `calculate_payments(total_amount: Decimal, successful_payments: Sequence[Decimal]) -> PaymentResult`.

- [ ] **Step 1: Write failing rounding and price-normalization tests**

```python
import unittest
from decimal import Decimal
from scripts.pricing_workbook.calculator import normalize_menu_price, round_away


class CalculatorTests(unittest.TestCase):
    def test_round_away_matches_backend_for_positive_and_negative_midpoints(self):
        self.assertEqual(round_away(Decimal("1.5"), 0), Decimal("2"))
        self.assertEqual(round_away(Decimal("-1.5"), 0), Decimal("-2"))

    def test_vat_included_and_excluded_menu_price_normalization(self):
        included = normalize_menu_price(Decimal("108000"), Decimal("8"), True, 2, 0)
        excluded = normalize_menu_price(Decimal("100000"), Decimal("8"), False, 2, 0)
        self.assertEqual(included.base_price, Decimal("100000.00"))
        self.assertEqual(included.display_price, Decimal("108000"))
        self.assertEqual(excluded.base_price, Decimal("100000"))
        self.assertEqual(excluded.display_price, Decimal("108000"))
```

- [ ] **Step 2: Run the focused tests and confirm RED**

Run:

```bash
python3 -m unittest verify.test_pricing_workbook_calculator -v
```

Expected: import failure because `scripts.pricing_workbook.calculator` does not exist.

- [ ] **Step 3: Implement decimal rounding and normalization**

Use `Decimal.quantize` with `ROUND_HALF_UP`; this rounds midpoint values away from zero for both positive and negative inputs.

```python
from dataclasses import dataclass
from decimal import Decimal, ROUND_HALF_UP


def round_away(value: Decimal, digits: int) -> Decimal:
    quantum = Decimal(1).scaleb(-digits)
    return value.quantize(quantum, rounding=ROUND_HALF_UP)


@dataclass(frozen=True)
class PriceNormalization:
    base_price: Decimal
    display_price: Decimal


def normalize_menu_price(raw_price, vat_percent, is_vat_included,
                         price_digits, display_digits):
    rate = Decimal(1) + vat_percent / Decimal(100)
    if is_vat_included:
        return PriceNormalization(
            round_away(raw_price / rate, price_digits), raw_price)
    return PriceNormalization(
        raw_price, round_away(raw_price * rate, display_digits))
```

- [ ] **Step 4: Add failing line, rollup, refund, and payment tests**

The tests must assert these exact representative results:

```python
class LineAndPaymentTests(unittest.TestCase):
    def test_line_uses_gross_subtotal_for_service_charge_and_post_discount_for_item_vat(self):
        result = calculate_line(
            LineInputs(
                quantity=Decimal("2"), unit_price=Decimal("100000"),
                choice_price_per_unit=Decimal("10000"),
                line_discount_percent=Decimal("10"), ticket_discount_percent=Decimal("5"),
                service_charge_percent=Decimal("5"), vat_percent=Decimal("8"),
                service_charge_vat_percent=Decimal("8")),
            DEFAULT_ROUNDING)
        self.assertEqual(result.line_subtotal, Decimal("220000.00"))
        self.assertEqual(result.line_discount_amount, Decimal("22000.00"))
        self.assertEqual(result.ticket_discount_amount, Decimal("0"))
        self.assertEqual(result.service_charge_amount, Decimal("11000.00"))
        self.assertEqual(result.vat_item_amount, Decimal("15840"))
        self.assertEqual(result.vat_sc_amount, Decimal("880"))
        self.assertEqual(result.line_total, Decimal("225720"))

    def test_equal_discount_amounts_choose_line_discount(self):
        result = calculate_line(
            LineInputs(Decimal("1"), Decimal("100000"), Decimal("0"),
                       Decimal("10"), Decimal("10"), Decimal("0"),
                       Decimal("0"), Decimal("0")), DEFAULT_ROUNDING)
        self.assertEqual(result.line_discount_amount, Decimal("10000.00"))
        self.assertEqual(result.ticket_discount_amount, Decimal("0"))

    def test_negative_quantity_refund_preserves_signed_amounts(self):
        result = calculate_line(
            LineInputs(Decimal("-1"), Decimal("100000"), Decimal("0"),
                       Decimal("0"), Decimal("0"), Decimal("0"),
                       Decimal("8"), Decimal("0")), DEFAULT_ROUNDING)
        self.assertEqual(result.line_subtotal, Decimal("-100000.00"))
        self.assertEqual(result.vat_item_amount, Decimal("-8000"))
        self.assertEqual(result.line_total, Decimal("-108000"))

    def test_payment_totals_cover_under_exact_over_and_handed_back_cash(self):
        self.assertEqual(calculate_payments(Decimal("100000"), [Decimal("80000")]).refund_amount, 0)
        self.assertEqual(calculate_payments(Decimal("100000"), [Decimal("100000")]).paid_amount, 100000)
        self.assertEqual(calculate_payments(Decimal("100000"), [Decimal("120000")]).refund_amount, 20000)
        self.assertEqual(calculate_payments(
            Decimal("100000"), [Decimal("120000"), Decimal("-20000")]).change_amount, 20000)
```

- [ ] **Step 5: Implement typed inputs/results and the remaining oracle functions**

Define `LineInputs` with the eight `Decimal` fields shown in Step 4 and `LineResult` with `line_subtotal`, `line_discount_amount`, `ticket_discount_amount`, `service_charge_amount`, `vat_item_amount`, `vat_sc_amount`, `vat_amount`, and `line_total`. Define `RollupLine(quantity, status, line_subtotal, line_discount_amount, ticket_discount_amount, service_charge_amount, vat_amount, line_total)`, `TicketResult(subtotal, discount_amount, service_charge_amount, vat_amount, total_amount, rounding_adjustment)`, and `PaymentResult(paid_amount, refund_amount, change_amount)` as frozen dataclasses.

`calculate_line` must preserve the exact backend order: subtotal, raw competing discounts, one-level winner by absolute amount with line winning ties, service charge on gross subtotal, item VAT after discount, service-charge VAT, then line total. `rollup_ticket` must exclude rows whose status is `CANCELLED` or whose quantity is zero before independently rounding the six ticket fields and adjustment.

- [ ] **Step 6: Run tests and confirm GREEN**

Run the command from Step 2. Expected: all calculator tests pass.

- [ ] **Step 7: Commit**

```bash
git add scripts/pricing_workbook/__init__.py \
  scripts/pricing_workbook/calculator.py \
  verify/test_pricing_workbook_calculator.py
git commit -m "test: define pricing workbook calculation oracle"
```

---

### Task 2: Define the exact workbook catalog and verification matrix

**Files:**
- Create: `scripts/pricing_workbook/catalog.py`
- Create: `verify/test_pricing_workbook_catalog.py`

**Interfaces:**
- Produces: `SHEET_NAMES: tuple[str, ...]` with exactly 11 approved names.
- Produces: `ROUNDING_ROWS`, `CONFIG_ROWS`, `AREA_ROWS`, `ITEM_ROWS`, `PRICE_TABLE_ROWS`, `VARIANT_ROWS`, `PRICE_ENTRY_ROWS`, `SET_MENU_CHOICE_ROWS`, `DISCOUNT_POLICY_ROWS`, `FORMULA_ROWS`, and `TEST_CASES`.
- Every row is an immutable dataclass or tuple; no random or current-time values are allowed.

- [ ] **Step 1: Write failing catalog contract tests**

```python
class CatalogContractTests(unittest.TestCase):
    def test_sheet_order_and_rounding_contract_are_exact(self):
        self.assertEqual(SHEET_NAMES, (
            "00_HUONG_DAN", "01_PRICING_ENGINE", "02_CONFIG_VALUE",
            "03_ROUNDING_CONFIG", "04_MASTER_DATA", "05_PRICE_RESOLUTION",
            "06_DISCOUNT_POLICY", "07_LINE_CALCULATOR", "08_TICKET_ROLLUP",
            "09_TEST_MATRIX", "10_FORMULA_REFERENCE"))
        self.assertEqual(dict(ROUNDING_ROWS), {
            "I_ROUNDPRICEDETAIL": 2, "I_ROUNDMENUDISPLAY": 0,
            "I_ROUNDLINESUBTOTAL": 2, "I_ROUNDLINEDISCOUNT": 2,
            "I_ROUNDLINESC": 2, "I_ROUNDLINEVATITEM": 0,
            "I_ROUNDLINEVATSC": 0, "I_ROUNDLINETOTAL": 0,
            "I_ROUNDTICKETSUBTOTAL": 2, "I_ROUNDTICKETDISCOUNT": 2,
            "I_ROUNDTICKETSC": 2, "I_ROUNDTICKETVAT": 0,
            "I_ROUNDTICKETTOTAL": 0, "I_ROUNDTICKETADJUST": 2})

    def test_real_seed_aligned_names_and_runtime_config_distinction_exist(self):
        self.assertEqual({row.name for row in AREA_ROWS}, {
            "Sảnh chính", "Khu VIP", "Khu Sân Vườn", "Phòng Riêng"})
        self.assertTrue({
            "MC_PHO_057", "MC_COM_037", "KV_CHIEN_013", "DOUONG_NGOT_141",
            "DOUONG_NGOT_142", "CB_TRUA_VAN_PHONG"} <= {row.code for row in ITEM_ROWS})
        usage = {row.code: row.engine_usage for row in CONFIG_ROWS}
        self.assertEqual(usage["restaurant.vat_default_percent"], "SEEDED_NOT_READ_DIRECTLY")
        self.assertEqual(usage["restaurant.service_charge_default_percent"], "SEEDED_NOT_READ_DIRECTLY")
        self.assertEqual(usage["transfer.use_target_area_service_charge"], "RUNTIME_INPUT")
```

- [ ] **Step 2: Add failing coverage tests for all 37 behavior groups**

Create explicit case tags and assert none are missing:

```python
REQUIRED_TAGS = {
    "effective-date", "default-variant", "area-variant", "day-variant",
    "time-variant", "specificity-0", "specificity-1", "specificity-2",
    "specificity-3", "specificity-winner", "created-at-tie-break",
    "exclusive-end-time", "missing-price-entry", "vat-included",
    "vat-excluded", "vat-0", "vat-8", "vat-10", "no-service-charge",
    "service-charge-vat", "set-menu-no-extra", "set-menu-one-extra",
    "set-menu-multiple-extra", "no-discount", "line-discount-wins",
    "ticket-discount-wins", "discount-tie-line-wins",
    "ticket-threshold-percent", "ticket-threshold-fixed",
    "quantity-item-percent", "quantity-item-fixed", "fixed-cap-100",
    "day-mismatch", "area-mismatch", "quantity-mismatch",
    "highest-numeric-discount-value", "negative-refund",
    "net-quantity-disables-discount", "cancelled-zero-excluded",
    "mixed-vat", "transfer-target-sc", "transfer-retain-sc",
    "rounding-adjustment", "underpayment", "exact-payment", "overpayment",
    "handed-back-cash", "positive-midpoint", "negative-midpoint"}

class CoverageTests(unittest.TestCase):
    def test_all_required_behaviors_and_formula_ids_are_covered(self):
        actual_tags = {tag for case in TEST_CASES for tag in case.tags}
        self.assertTrue(REQUIRED_TAGS <= actual_tags)
        self.assertGreaterEqual(len(TEST_CASES), 37)
        self.assertTrue(all(case.formula_id for case in TEST_CASES))
        self.assertTrue(
            {case.formula_id for case in TEST_CASES} <=
            {row.formula_id for row in FORMULA_ROWS})
```

- [ ] **Step 3: Run catalog tests and confirm RED**

```bash
python3 -m unittest verify.test_pricing_workbook_catalog -v
```

Expected: import failure because `catalog.py` does not exist.

- [ ] **Step 4: Implement deterministic presentation and mathematical rows**

Use the exact approved data contract:

- Areas: `Sảnh chính` 0/0, `Khu VIP` 5/8, `Khu Sân Vườn` 0/0, `Phòng Riêng` 10/8.
- Price table: `PT-NIEM-YET`; variants `PV-NIEM-YET`, `PV-VIP-UUDAI`, `PV-GIO-TRUA`, `PV-CUOI-TUAN`.
- Items: the six approved item codes and Vietnamese names.
- Set menu: `Set cơm trưa văn phòng`; category `Chọn nước dùng kèm`; Coca-Cola and Pepsi choices.
- Policies: `GIAM10`, `GIAM100`, and manual `UUDAI_VIP5`.
- Config rows: exactly the three pricing-lifecycle keys from the design.
- Formula rows: IDs for price resolution, normalization, choice sum, line subtotal, discount selection, fixed conversion, service charge, item VAT, service-charge VAT, line total, ticket fields, transfer behavior, paid/refund/change, and comparison status.

Each synthetic math row must have `source_kind="MATHEMATICAL_TEST"`; seed-aligned rows must use `source_kind="PRESENTATION_SEED"`.

- [ ] **Step 5: Run catalog tests and confirm GREEN**

Run the command from Step 3. Expected: all catalog tests pass with at least 37 cases and all required tags covered.

- [ ] **Step 6: Commit**

```bash
git add scripts/pricing_workbook/catalog.py verify/test_pricing_workbook_catalog.py
git commit -m "feat: define pricing workbook verification catalog"
```

---

### Task 3: Build reusable Excel styling, validation, and navigation

**Files:**
- Create: `scripts/pricing_workbook/styles.py`
- Create: `verify/test_pricing_workbook_structure.py`

**Interfaces:**
- Produces: `Palette` constants for editable/calculated/reference/PASS/FAIL/neutral cells.
- Produces: `apply_title`, `write_table`, `add_navigation`, `add_list_validation`, `add_decimal_validation`, `add_status_formatting`, and `format_vnd_columns`.
- `write_table` returns the created Excel table range and the first/last data row so later builders can create formulas without hard-coded offsets.

- [ ] **Step 1: Write a failing style contract test using an in-memory workbook**

```python
class StyleHelpersTests(unittest.TestCase):
    def test_common_table_style_freezes_filters_and_marks_cell_roles(self):
        wb = Workbook()
        ws = wb.active
        ws.title = "TEST"
        write_table(ws, 3, ["Input", "Calculated", "Reference"], [[1, 2, 3]],
                    editable_columns={1}, calculated_columns={2}, reference_columns={3})
        self.assertEqual(ws.freeze_panes, "A4")
        self.assertEqual(ws.auto_filter.ref, "A3:C4")
        self.assertEqual(ws["A4"].fill.fgColor.rgb, Palette.EDITABLE)
        self.assertEqual(ws["B4"].fill.fgColor.rgb, Palette.CALCULATED)
        self.assertEqual(ws["C4"].fill.fgColor.rgb, Palette.REFERENCE)
```

- [ ] **Step 2: Run the focused test and confirm RED**

```bash
python3 -m unittest verify.test_pricing_workbook_structure.StyleHelpersTests -v
```

Expected: import failure because `styles.py` does not exist.

- [ ] **Step 3: Implement common styles without theme or external assets**

Use solid ARGB fills, Calibri, thin borders, wrapped text, VND format `#,##0.00_);[Red](#,##0.00)`, and explicit widths. Navigation must use internal locations such as `#'07_LINE_CALCULATOR'!A1`, never a filesystem or URL link.

Data validation rules must cover:

- booleans: `TRUE,FALSE`;
- apply types: `PERCENT,FIXED`;
- condition types: `TICKET_THRESHOLD,QUANTITY_ITEM`;
- percentages: decimal between 0 and 100;
- quantities/prices: decimal constraints appropriate to each column;
- rounding digits: whole number between 0 and 6;
- weekday/day mask and time/date windows using explicit input messages.

- [ ] **Step 4: Run the style test and confirm GREEN**

Run the command from Step 2. Expected: style helper test passes.

- [ ] **Step 5: Commit**

```bash
git add scripts/pricing_workbook/styles.py verify/test_pricing_workbook_structure.py
git commit -m "feat: add pricing workbook Excel presentation helpers"
```

---

### Task 4: Build the guide, engine explanation, configuration, master-data, and formula sheets

**Files:**
- Create: `scripts/pricing_workbook/reference_sheets.py`
- Modify: `verify/test_pricing_workbook_structure.py`

**Interfaces:**
- Produces: `build_guide_sheet`, `build_engine_sheet`, `build_config_sheet`, `build_rounding_sheet`, `build_master_data_sheet`, and `build_formula_reference_sheet`.
- Consumes catalog rows and style helpers only; does not save the workbook.
- Produces workbook defined names for editable rounding cells and normalized master tables.

- [ ] **Step 1: Write failing reference-sheet tests**

The in-memory tests must assert:

```python
assert ws_engine["A4"].value == "Date + time + area"
assert "RawPrice" in flatten_values(ws_engine)
assert "DisplayPrice" in flatten_values(ws_engine)
assert "ServiceCharge" in flatten_values(ws_engine)
assert config_usage["restaurant.vat_default_percent"] == "SEEDED_NOT_READ_DIRECTLY"
assert config_usage["transfer.use_target_area_service_charge"] == "RUNTIME_INPUT"
assert len(rounding_data_rows) == 14
assert defined_name_exists(wb, "I_ROUNDLINETOTAL")
assert {"Sảnh chính", "Khu VIP", "Khu Sân Vườn", "Phòng Riêng"} <= master_values
```

- [ ] **Step 2: Run the reference-sheet tests and confirm RED**

```bash
python3 -m unittest verify.test_pricing_workbook_structure.ReferenceSheetTests -v
```

Expected: import failure because `reference_sheets.py` does not exist.

- [ ] **Step 3: Implement the six sheets and their defense-ready content**

`01_PRICING_ENGINE` must show the exact pipeline:

```text
Date + time + area -> active PriceTable -> matching PriceVariants
-> specificity winner per item -> PriceEntry -> VAT normalization
-> pricing snapshots -> set-menu choice price -> line calculation
-> discount re-evaluation -> ticket rollup -> payment totals
```

It must explicitly state:

- `RawPrice` is the stored PriceEntry amount.
- `BasePrice` is the VAT-exclusive pricing snapshot.
- `DisplayPrice` includes item VAT but never service charge.
- `LineSubtotal` includes quantity and choices before discount/tax/SC.
- `LineTotal` is the final line result.
- `Ticket.TotalAmount` is the rounded sum of eligible line totals.

`04_MASTER_DATA` must contain six distinct normalized tables for areas, items, price tables, price variants, price entries, and set-menu choices. Use gray fill for seed rows and yellow editable cells for mathematical test rows.

- [ ] **Step 4: Add all formula references with source locations and edge notes**

Each `FormulaId` must name the mathematical expression, calculation order, rounding key, current backend class/method, and relevant edge behavior. The pricing ConfigValue note must distinguish seeded defaults from runtime inputs exactly as stated in the design.

- [ ] **Step 5: Run reference-sheet tests and confirm GREEN**

Run the command from Step 2. Expected: every reference-sheet test passes.

- [ ] **Step 6: Commit**

```bash
git add scripts/pricing_workbook/reference_sheets.py \
  verify/test_pricing_workbook_structure.py
git commit -m "feat: build pricing workbook reference sheets"
```

---

### Task 5: Build price resolution and discount evaluation sheets

**Files:**
- Create: `scripts/pricing_workbook/calculation_sheets.py`
- Modify: `verify/test_pricing_workbook_structure.py`

**Interfaces:**
- Produces: `build_price_resolution_sheet`, `build_discount_policy_sheet`, `build_line_calculator_sheet`, and `build_ticket_rollup_sheet`.
- Consumes workbook defined names and normalized ranges produced by Task 4.
- Makes helper columns visible and applies warnings to unresolved or malformed rows.

- [ ] **Step 1: Write failing price-resolution formula tests**

Tests must find formulas containing all of these logical components:

```text
EvaluationDate >= StartDate
EvaluationDate <= EndDate
EvaluationTime >= StartTime
EvaluationTime < EndTime
day-bit match
area match
specificity descending
CreatedAt descending tie-break
missing PriceEntry warning
```

Also assert the sheet has explicit rows that resolve `PV-NIEM-YET`, `PV-VIP-UUDAI`, `PV-GIO-TRUA`, and `PV-CUOI-TUAN`.

- [ ] **Step 2: Write failing discount formula tests**

Tests must assert formulas or rows for these exact combinations:

- `TICKET_THRESHOLD/PERCENT`;
- `TICKET_THRESHOLD/FIXED`;
- `QUANTITY_ITEM/PERCENT`;
- `QUANTITY_ITEM/FIXED`;
- area scope;
- weekday scope;
- `MIN(100, derived percent)` cap;
- highest numeric `DiscountValue` among matching conditions.

- [ ] **Step 3: Run calculation-sheet tests and confirm RED**

```bash
python3 -m unittest verify.test_pricing_workbook_structure.CalculationSheetTests -v
```

Expected: import failure because `calculation_sheets.py` does not exist.

- [ ] **Step 4: Implement resolution formulas with visible candidate rows**

Use one row per context/variant candidate. Compute `DateMatch`, `TimeMatch`, `DayMatch`, `AreaMatch`, `Specificity`, `CreatedRank`, and `IsWinner` in separate blue columns. Use an exclusive `< EndTime` comparison. Winner selection must be highest specificity and then newest `CreatedAt`.

- [ ] **Step 5: Implement policy tables and evaluation outputs**

Keep headers, conditions, item buckets, and evaluation results visibly separated. `GIAM10`, `GIAM100`, and `UUDAI_VIP5` must be present. Fixed discounts must expose matched subtotal, derived percentage, cap warning, and effective percentage.

- [ ] **Step 6: Run calculation-sheet tests and confirm GREEN**

Run the command from Step 3. Expected: resolution and discount tests pass.

- [ ] **Step 7: Commit**

```bash
git add scripts/pricing_workbook/calculation_sheets.py \
  verify/test_pricing_workbook_structure.py
git commit -m "feat: build pricing resolution and discount sheets"
```

---

### Task 6: Complete line calculation, ticket rollup, transfer, and payment formulas

**Files:**
- Modify: `scripts/pricing_workbook/calculation_sheets.py`
- Modify: `verify/test_pricing_workbook_structure.py`

**Interfaces:**
- Completes `build_line_calculator_sheet` and `build_ticket_rollup_sheet`.
- Produces named result cells or stable test-case rows consumed by `09_TEST_MATRIX`.

- [ ] **Step 1: Write failing line-formula tests**

Assert the generated formulas encode this exact order and rounding-key linkage:

```excel
=ROUND(Quantity*(UnitPrice+ChoicePricePerUnit),I_ROUNDLINESUBTOTAL)
=LineSubtotal*LineDiscountPercent/100
=LineSubtotal*TicketDiscountPercent/100
=IF(ABS(LineDiscountRaw)>=ABS(TicketDiscountRaw),ROUND(LineDiscountRaw,I_ROUNDLINEDISCOUNT),0)
=ROUND(LineSubtotal*ServiceChargePercent/100,I_ROUNDLINESC)
=ROUND((LineSubtotal-TotalDiscountAmount)*VatPercent/100,I_ROUNDLINEVATITEM)
=ROUND(ServiceChargeAmount*ServiceChargeVatPercent/100,I_ROUNDLINEVATSC)
=ROUND(LineSubtotal-TotalDiscountAmount+ServiceChargeAmount+VatAmount,I_ROUNDLINETOTAL)
```

The tests must allow cell references in place of labels but require the same operators, `ABS` comparison, and named rounding inputs.

- [ ] **Step 2: Write failing rollup, transfer, and payment tests**

Assert formulas or explicit scenario rows cover:

- cancelled and zero-quantity exclusions;
- negative refund rows;
- mixed VAT lines;
- ticket subtotal, discount, SC, VAT, total, and adjustment;
- target-area SC when `transfer.use_target_area_service_charge=TRUE`;
- retained snapshot SC when it is `FALSE`;
- paid sum from successful payments only;
- refund `MAX(0,PaidAmount-TotalAmount)`;
- change as negative sum of successful negative payments.

- [ ] **Step 3: Run focused tests and confirm RED**

```bash
python3 -m unittest verify.test_pricing_workbook_structure.LineAndRollupTests -v
```

Expected: missing formulas and scenarios.

- [ ] **Step 4: Implement line and rollup tables**

All intermediate columns remain visible. Each formula must reference the editable digits in `03_ROUNDING_CONFIG`; no rounding digit may be copied as a literal into a pricing formula. Status and quantity filters must be explicit helper columns before `SUMIFS` rollup.

- [ ] **Step 5: Add non-zero adjustment and payment examples**

Include deterministic examples for underpayment, exact payment, overpayment, handed-back cash, and at least one ticket where line-level rounding creates a non-zero ticket adjustment.

- [ ] **Step 6: Run focused tests and confirm GREEN**

Run the command from Step 3. Expected: all line and rollup tests pass.

- [ ] **Step 7: Commit**

```bash
git add scripts/pricing_workbook/calculation_sheets.py \
  verify/test_pricing_workbook_structure.py
git commit -m "feat: complete pricing line and ticket calculations"
```

---

### Task 7: Build the verification matrix and comparison behavior

**Files:**
- Create: `scripts/pricing_workbook/test_matrix_sheet.py`
- Modify: `verify/test_pricing_workbook_structure.py`

**Interfaces:**
- Produces: `build_test_matrix_sheet(wb, ws, test_cases)`.
- Each row contains `TestCaseId`, `Group`, `Scenario`, `Field`, `Expected`, `BackendActual`, `Tolerance`, `Difference`, `Status`, `FormulaId`, and `BackendReference`.
- `BackendActual` is the only editable comparison input; expected, difference, and status remain formulas or protected calculated cells.

- [ ] **Step 1: Write failing matrix tests**

```python
assert matrix_headers == [
    "TestCaseId", "Group", "Scenario", "Field", "Expected",
    "BackendActual", "Tolerance", "Difference", "Status",
    "FormulaId", "BackendReference"]
assert len(matrix_rows) >= 37
assert status_formula_for_first_row == (
    '=IF(F5="","NOT CHECKED",IF(ABS(F5-E5)<=G5,"PASS","FAIL"))')
assert difference_formula_for_first_row == '=IF(F5="","",F5-E5)'
```

Also assert three conditional-formatting rules cover `PASS`, `FAIL`, and `NOT CHECKED`, and every matrix FormulaId is present in `10_FORMULA_REFERENCE`.

- [ ] **Step 2: Run the matrix tests and confirm RED**

```bash
python3 -m unittest verify.test_pricing_workbook_structure.TestMatrixTests -v
```

Expected: import failure because `test_matrix_sheet.py` does not exist.

- [ ] **Step 3: Implement matrix rows and internal expected-value links**

Expected cells must link to named/stable result cells from Tasks 4–6 or contain simple `ROUND` assertions for midpoint cases. A blank `BackendActual` must yield exactly `NOT CHECKED`, not zero and not FAIL. Numeric zero entered by the user must be treated as an actual value.

- [ ] **Step 4: Apply comparison validation and conditional formatting**

Backend Actual cells receive yellow input fill and decimal validation. Status cells receive green/red/neutral fills through formula-based conditional formatting. Difference stays blank until an actual value is entered.

- [ ] **Step 5: Run the matrix tests and confirm GREEN**

Run the command from Step 2. Expected: all matrix tests pass.

- [ ] **Step 6: Commit**

```bash
git add scripts/pricing_workbook/test_matrix_sheet.py \
  verify/test_pricing_workbook_structure.py
git commit -m "feat: add pricing workbook verification matrix"
```

---

### Task 8: Assemble, generate, and verify the completely offline workbook

**Files:**
- Create: `scripts/pricing_workbook/workbook.py`
- Create: `scripts/pricing_workbook/verify.py`
- Create: `scripts/generate_pricing_verification_workbook.py`
- Modify: `scripts/pricing_workbook/__init__.py`
- Modify: `verify/test_pricing_workbook_structure.py`
- Create: `artifacts/RPOM_Pricing_Engine_Offline_Verification.xlsx`

**Interfaces:**
- Produces: `build_workbook() -> openpyxl.Workbook`.
- Produces: `save_workbook(output_path: Path) -> Path`.
- Produces: `verify_workbook(path: Path) -> VerificationReport` and raises `AssertionError` for an invalid artifact.
- CLI supports `--output` and defaults to the approved artifact path.

- [ ] **Step 1: Write failing end-to-end artifact tests**

Tests must generate into a temporary directory, reload the file, and assert:

```python
assert tuple(wb.sheetnames) == SHEET_NAMES
assert wb.calculation.calcMode == "auto"
assert wb.calculation.fullCalcOnLoad is True
assert wb.calculation.forceFullCalc is True
assert not wb._external_links
assert not archive_names_matching(path, ("externalLinks/", "connections.xml", "vbaProject.bin"))
assert workbook_formula_count(wb) > 0
assert every_required_sheet_has_navigation(wb)
assert every_formula_id_is_defined(wb)
```

Also assert that data validation exists on the configuration, rounding, master-data, discount, line, rollup, and matrix sheets and conditional formatting exists on `09_TEST_MATRIX`.

- [ ] **Step 2: Run end-to-end tests and confirm RED**

```bash
python3 -m unittest verify.test_pricing_workbook_structure.WorkbookArtifactTests -v
```

Expected: import failure because `workbook.py`, `verify.py`, and the CLI do not exist.

- [ ] **Step 3: Implement workbook assembly and calculation settings**

Create sheets only from `SHEET_NAMES`, call each focused builder, delete the default sheet, and set:

```python
wb.calculation.calcMode = "auto"
wb.calculation.fullCalcOnLoad = True
wb.calculation.forceFullCalc = True
```

Set workbook properties and tab colors locally; embed no image, hyperlink, data source, or external relationship.

- [ ] **Step 4: Implement CLI and verifier**

The CLI must create parent directories, save once, reload with `data_only=False`, call `verify_workbook`, print the absolute output path and verification counts, and exit nonzero if any invariant fails.

- [ ] **Step 5: Run the full automated suite**

```bash
python3 -m unittest \
  verify.test_pricing_workbook_calculator \
  verify.test_pricing_workbook_catalog \
  verify.test_pricing_workbook_structure -v
```

Expected: all tests pass.

- [ ] **Step 6: Generate the committed artifact**

```bash
python3 scripts/generate_pricing_verification_workbook.py
```

Expected output path:

```text
/Users/tuyetlangsa/CapstoneProject/docs/artifacts/RPOM_Pricing_Engine_Offline_Verification.xlsx
```

- [ ] **Step 7: Inspect the ZIP package for offline constraints**

```bash
unzip -l artifacts/RPOM_Pricing_Engine_Offline_Verification.xlsx
```

Expected: no `xl/externalLinks/`, `xl/connections.xml`, or `xl/vbaProject.bin` entry.

- [ ] **Step 8: Run final artifact verification**

```bash
python3 - <<'PY'
from pathlib import Path
from scripts.pricing_workbook.verify import verify_workbook

report = verify_workbook(Path("artifacts/RPOM_Pricing_Engine_Offline_Verification.xlsx"))
print(report)
PY
```

Expected: report confirms 11 sheets, 14 rounding keys, at least 37 cases, nonzero formulas, no external relationships, and complete FormulaId coverage.

- [ ] **Step 9: Commit the generator, tests, and artifact**

```bash
git add scripts/pricing_workbook/workbook.py \
  scripts/pricing_workbook/verify.py \
  scripts/generate_pricing_verification_workbook.py \
  scripts/pricing_workbook/__init__.py \
  verify/test_pricing_workbook_structure.py \
  artifacts/RPOM_Pricing_Engine_Offline_Verification.xlsx
git commit -m "feat: deliver offline pricing verification workbook"
```

---

### Task 9: Perform final acceptance review and document Windows opening behavior

**Files:**
- Modify: `superpowers/specs/2026-08-16-pricing-engine-offline-verification-workbook-design.md`
- Modify: `superpowers/plans/2026-08-16-pricing-engine-offline-verification-workbook.md`

**Interfaces:**
- Produces an evidence-backed completion state; no workbook behavior changes.

- [ ] **Step 1: Re-run the generator twice and prove deterministic structure**

Generate twice and compare extracted workbook structure after excluding ZIP timestamps. The sheet names, formulas, validations, conditional formatting, defined names, and cell values must be identical.

```bash
tmp_dir="$(mktemp -d)"
python3 scripts/generate_pricing_verification_workbook.py --output "$tmp_dir/first.xlsx"
python3 scripts/generate_pricing_verification_workbook.py --output "$tmp_dir/second.xlsx"
python3 - "$tmp_dir/first.xlsx" "$tmp_dir/second.xlsx" <<'PY'
import sys
from openpyxl import load_workbook

def signature(path):
    wb = load_workbook(path, data_only=False)
    return tuple(
        (ws.title, tuple(tuple(cell.value for cell in row) for row in ws.iter_rows()))
        for ws in wb.worksheets)

assert signature(sys.argv[1]) == signature(sys.argv[2])
print("deterministic workbook content: PASS")
PY
```

- [ ] **Step 2: Run the complete automated suite once more**

```bash
python3 -m unittest discover -s verify -p 'test_pricing_workbook_*.py' -v
```

Expected: all tests pass.

- [ ] **Step 3: Manually inspect representative workbook XML**

Confirm formula cells exist in `05_PRICE_RESOLUTION`, `07_LINE_CALCULATOR`, `08_TICKET_ROLLUP`, and `09_TEST_MATRIX`; confirm `calcMode="auto"`, `fullCalcOnLoad="1"`, and `forceFullCalc="1"` in `xl/workbook.xml`.

- [ ] **Step 4: Record the Windows handoff constraint**

Update the design status to implemented and state that the development host has no Excel/LibreOffice calculation engine. Opening in Microsoft Excel on Windows performs the configured full recalculation; the user should save once after Excel recalculates to populate cached formula values.

- [ ] **Step 5: Mark completed plan checkboxes and commit documentation status**

```bash
git add superpowers/specs/2026-08-16-pricing-engine-offline-verification-workbook-design.md \
  superpowers/plans/2026-08-16-pricing-engine-offline-verification-workbook.md
git commit -m "docs: complete pricing workbook delivery"
```
