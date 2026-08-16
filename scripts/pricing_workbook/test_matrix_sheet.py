"""Builder for the defense-ready BackendActual verification matrix."""

from __future__ import annotations

from .catalog import SHEET_NAMES, TEST_CASES
from .styles import (
    add_decimal_validation,
    add_navigation,
    add_status_formatting,
    apply_title,
    format_vnd_columns,
    write_table,
)


EXPECTED_LINKS = {
    "TC-037": "='07_LINE_CALCULATOR'!X12",
    "TC-039": "='08_TICKET_ROLLUP'!C8",
    "TC-040": "='08_TICKET_ROLLUP'!I7",
    "TC-043": "='08_TICKET_ROLLUP'!J10",
    "TC-044": "='08_TICKET_ROLLUP'!R12",
    "TC-045": "='08_TICKET_ROLLUP'!Q13",
    "TC-046": "='08_TICKET_ROLLUP'!R14",
    "TC-047": "='08_TICKET_ROLLUP'!S15",
    "TC-050": "='07_LINE_CALCULATOR'!N15",
}


def build_test_matrix_sheet(workbook, worksheet, test_cases=TEST_CASES) -> None:
    apply_title(
        worksheet,
        "PRICING VERIFICATION MATRIX",
        "Dán BackendActual vào ô vàng. Ô trống = NOT CHECKED; số 0 được đánh giá như một kết quả thật.",
        11,
    )
    add_navigation(worksheet, SHEET_NAMES, row=3)
    worksheet.sheet_view.showGridLines = False

    headers = (
        "TestCaseId",
        "Group",
        "Scenario",
        "Field",
        "Expected",
        "BackendActual",
        "Tolerance",
        "Difference",
        "Status",
        "FormulaId",
        "BackendReference",
    )
    rows = []
    for row_number, case in enumerate(test_cases, start=6):
        expected = EXPECTED_LINKS.get(case.test_case_id, f"={case.expected}")
        difference = f'=IF(F{row_number}="","",F{row_number}-E{row_number})'
        status = f'=IF(F{row_number}="","NOT CHECKED",IF(ABS(F{row_number}-E{row_number})<=G{row_number},"PASS","FAIL"))'
        rows.append(
            (
                case.test_case_id,
                case.group,
                case.scenario,
                case.field,
                expected,
                None,
                case.tolerance,
                difference,
                status,
                case.formula_id,
                case.backend_reference,
            )
        )

    table = write_table(
        worksheet,
        5,
        headers,
        rows,
        editable_columns={6},
        calculated_columns={5, 8, 9},
        reference_columns={1, 2, 3, 4, 7, 10, 11},
    )
    add_decimal_validation(
        worksheet,
        f"F{table.first_data_row}:F{table.last_data_row}",
        -1000000000,
        1000000000,
        "Dán giá trị backend; để trống nếu chưa kiểm tra.",
    )
    add_status_formatting(
        worksheet,
        f"I{table.first_data_row}:I{table.last_data_row}",
        f"I{table.first_data_row}",
    )
    format_vnd_columns(
        worksheet,
        (5, 6, 7, 8),
        table.first_data_row,
        table.last_data_row,
    )
    worksheet.column_dimensions["A"].width = 14
    worksheet.column_dimensions["B"].width = 24
    worksheet.column_dimensions["C"].width = 62
    worksheet.column_dimensions["D"].width = 28
    worksheet.column_dimensions["I"].width = 18
    worksheet.column_dimensions["J"].width = 30
    worksheet.column_dimensions["K"].width = 52
    worksheet.freeze_panes = "A6"
