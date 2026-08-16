"""Structural and independent numerical verification for the generated XLSX."""

from __future__ import annotations

from dataclasses import dataclass
from decimal import Decimal
from pathlib import Path
from zipfile import ZipFile

from openpyxl import load_workbook

from .calculator import (
    DEFAULT_ROUNDING,
    LineInputs,
    RollupLine,
    calculate_line,
    calculate_payments,
    normalize_menu_price,
    rollup_ticket,
    round_away,
)
from .catalog import FORMULA_ROWS, ROUNDING_ROWS, SHEET_NAMES, TEST_CASES


@dataclass(frozen=True)
class VerificationReport:
    sheet_count: int
    formula_count: int
    rounding_key_count: int
    test_case_count: int
    data_validation_count: int
    conditional_formatting_count: int
    external_relationship_count: int
    oracle_assertion_count: int


def _assert_equal(actual, expected, message: str) -> None:
    if actual != expected:
        raise AssertionError(f"{message}: expected {expected!r}, got {actual!r}")


def _oracle_assertions() -> int:
    checks = 0

    def check(actual, expected, label):
        nonlocal checks
        _assert_equal(actual, expected, label)
        checks += 1

    check(round_away(Decimal("1.5"), 0), Decimal("2"), "positive midpoint")
    check(round_away(Decimal("-1.5"), 0), Decimal("-2"), "negative midpoint")

    included = normalize_menu_price(Decimal("108000"), Decimal("8"), True, 2, 0)
    excluded = normalize_menu_price(Decimal("100000"), Decimal("8"), False, 2, 0)
    check(included.base_price, Decimal("100000.00"), "VAT-included base")
    check(included.display_price, Decimal("108000"), "VAT-included display")
    check(excluded.display_price, Decimal("108000"), "VAT-excluded display")

    line = calculate_line(
        LineInputs(
            quantity=Decimal("2"),
            unit_price=Decimal("100000"),
            choice_price_per_unit=Decimal("10000"),
            line_discount_percent=Decimal("10"),
            ticket_discount_percent=Decimal("5"),
            service_charge_percent=Decimal("5"),
            vat_percent=Decimal("8"),
            service_charge_vat_percent=Decimal("8"),
        ),
        DEFAULT_ROUNDING,
    )
    check(line.line_subtotal, Decimal("220000.00"), "line subtotal")
    check(line.line_discount_amount, Decimal("22000.00"), "discount winner")
    check(line.service_charge_amount, Decimal("11000.00"), "service charge")
    check(line.vat_item_amount, Decimal("15840"), "item VAT")
    check(line.vat_sc_amount, Decimal("880"), "service-charge VAT")
    check(line.line_total, Decimal("225720"), "line total")

    refund = calculate_line(
        LineInputs(
            quantity=Decimal("-1"),
            unit_price=Decimal("100000"),
            choice_price_per_unit=Decimal("0"),
            line_discount_percent=Decimal("0"),
            ticket_discount_percent=Decimal("0"),
            service_charge_percent=Decimal("0"),
            vat_percent=Decimal("8"),
            service_charge_vat_percent=Decimal("0"),
        ),
        DEFAULT_ROUNDING,
    )
    check(refund.line_total, Decimal("-108000"), "refund line")

    ticket = rollup_ticket(
        [
            RollupLine(
                Decimal("1"), "DONE", Decimal("100000.00"),
                Decimal("10000.00"), Decimal("0"), Decimal("5000.00"),
                Decimal("7600"), Decimal("102600"),
            ),
            RollupLine(
                Decimal("1"), "CANCELLED", Decimal("999999.00"),
                Decimal("0"), Decimal("0"), Decimal("0"), Decimal("0"),
                Decimal("999999"),
            ),
        ],
        DEFAULT_ROUNDING,
    )
    check(ticket.subtotal, Decimal("100000.00"), "ticket eligible subtotal")
    check(ticket.total_amount, Decimal("102600"), "ticket total")

    payments = calculate_payments(
        Decimal("100000"), [Decimal("120000"), Decimal("-20000")]
    )
    check(payments.paid_amount, Decimal("100000"), "paid total")
    check(payments.change_amount, Decimal("20000"), "handed-back cash")
    return checks


def verify_workbook(path: Path) -> VerificationReport:
    workbook_path = Path(path).expanduser().resolve()
    if not workbook_path.is_file():
        raise AssertionError(f"Workbook does not exist: {workbook_path}")

    workbook = load_workbook(workbook_path, data_only=False)
    _assert_equal(tuple(workbook.sheetnames), SHEET_NAMES, "worksheet order")
    _assert_equal(workbook.calculation.calcMode, "auto", "calculation mode")
    _assert_equal(workbook.calculation.fullCalcOnLoad, True, "fullCalcOnLoad")
    _assert_equal(workbook.calculation.forceFullCalc, True, "forceFullCalc")
    _assert_equal(len(workbook._external_links), 0, "openpyxl external links")

    formulas = [
        cell.value
        for worksheet in workbook.worksheets
        for row in worksheet.iter_rows()
        for cell in row
        if isinstance(cell.value, str) and cell.value.startswith("=")
    ]
    if len(formulas) <= 100:
        raise AssertionError(f"Expected more than 100 formulas, found {len(formulas)}")
    external_formula_links = [formula for formula in formulas if "[" in formula or "]" in formula]
    _assert_equal(external_formula_links, [], "external workbook formula links")

    for worksheet in workbook.worksheets:
        hyperlink = worksheet["A3"].hyperlink
        if hyperlink is None:
            raise AssertionError(f"Missing navigation on {worksheet.title}")
        _assert_equal(hyperlink.target, "#'00_HUONG_DAN'!A1", f"navigation on {worksheet.title}")

    rounding_sheet = workbook["03_ROUNDING_CONFIG"]
    rounding_keys = {
        rounding_sheet.cell(row, 1).value
        for row in range(6, rounding_sheet.max_row + 1)
        if rounding_sheet.cell(row, 1).value
    }
    _assert_equal(rounding_keys, {key for key, _ in ROUNDING_ROWS}, "rounding keys")

    matrix_sheet = workbook["09_TEST_MATRIX"]
    matrix_ids = {
        matrix_sheet.cell(row, 10).value
        for row in range(6, matrix_sheet.max_row + 1)
        if matrix_sheet.cell(row, 1).value
    }
    reference_sheet = workbook["10_FORMULA_REFERENCE"]
    reference_ids = {
        reference_sheet.cell(row, 1).value
        for row in range(6, reference_sheet.max_row + 1)
        if reference_sheet.cell(row, 1).value
    }
    expected_reference_ids = {row.formula_id for row in FORMULA_ROWS}
    _assert_equal(reference_ids, expected_reference_ids, "formula reference IDs")
    if not matrix_ids <= reference_ids:
        raise AssertionError(f"Undefined matrix FormulaIds: {sorted(matrix_ids - reference_ids)}")

    data_validation_count = sum(
        len(worksheet.data_validations.dataValidation)
        for worksheet in workbook.worksheets
    )
    conditional_formatting_count = sum(
        len(list(worksheet.conditional_formatting))
        for worksheet in workbook.worksheets
    )
    if data_validation_count == 0 or conditional_formatting_count == 0:
        raise AssertionError("Workbook validation or conditional formatting is missing")

    with ZipFile(workbook_path) as archive:
        names = set(archive.namelist())
    forbidden = {
        name
        for name in names
        if name.startswith("xl/externalLinks/")
        or name in {"xl/connections.xml", "xl/vbaProject.bin"}
    }
    _assert_equal(forbidden, set(), "external relationships/macros")

    oracle_assertion_count = _oracle_assertions()
    return VerificationReport(
        sheet_count=len(workbook.sheetnames),
        formula_count=len(formulas),
        rounding_key_count=len(rounding_keys),
        test_case_count=len(TEST_CASES),
        data_validation_count=data_validation_count,
        conditional_formatting_count=conditional_formatting_count,
        external_relationship_count=len(forbidden),
        oracle_assertion_count=oracle_assertion_count,
    )
