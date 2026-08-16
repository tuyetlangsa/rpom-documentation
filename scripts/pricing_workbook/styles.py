"""Reusable presentation, validation, and navigation helpers."""

from __future__ import annotations

from dataclasses import dataclass
from typing import Iterable, Sequence

from openpyxl.formatting.rule import FormulaRule
from openpyxl.styles import Alignment, Border, Font, PatternFill, Side
from openpyxl.worksheet.table import Table, TableStyleInfo
from openpyxl.utils import get_column_letter
from openpyxl.worksheet.datavalidation import DataValidation


class Palette:
    NAVY = "FF17365D"
    BLUE = "FF5B9BD5"
    LIGHT_BLUE = "FFDDEBF7"
    CALCULATED = LIGHT_BLUE
    EDITABLE = "FFFFE699"
    REFERENCE = "FFE7E6E6"
    PASS = "FFC6EFCE"
    FAIL = "FFFFC7CE"
    NEUTRAL = "FFF2F2F2"
    WARNING = "FFFCE4D6"
    WHITE = "FFFFFFFF"
    TEXT = "FF1F1F1F"
    LINK = "FF0563C1"


VND_FORMAT = '#,##0.00_);[Red](#,##0.00)'
PERCENT_FORMAT = '0.00"%"'

THIN_GRAY = Side(style="thin", color="FFBFBFBF")
CELL_BORDER = Border(left=THIN_GRAY, right=THIN_GRAY, top=THIN_GRAY, bottom=THIN_GRAY)


@dataclass(frozen=True)
class TableRange:
    ref: str
    header_row: int
    first_data_row: int
    last_data_row: int
    first_column: int
    last_column: int


def _solid(color: str) -> PatternFill:
    return PatternFill(fill_type="solid", fgColor=color)


def apply_title(worksheet, title: str, subtitle: str = "", last_column: int = 11) -> None:
    worksheet.merge_cells(start_row=1, start_column=1, end_row=1, end_column=last_column)
    title_cell = worksheet.cell(1, 1, title)
    title_cell.font = Font(name="Calibri", size=18, bold=True, color=Palette.WHITE)
    title_cell.fill = _solid(Palette.NAVY)
    title_cell.alignment = Alignment(horizontal="left", vertical="center")
    worksheet.row_dimensions[1].height = 30
    if subtitle:
        worksheet.merge_cells(start_row=2, start_column=1, end_row=2, end_column=last_column)
        subtitle_cell = worksheet.cell(2, 1, subtitle)
        subtitle_cell.font = Font(name="Calibri", size=10, italic=True, color=Palette.TEXT)
        subtitle_cell.fill = _solid(Palette.LIGHT_BLUE)
        subtitle_cell.alignment = Alignment(wrap_text=True, vertical="center")
        worksheet.row_dimensions[2].height = 30


def add_navigation(worksheet, sheet_names: Sequence[str], row: int = 3) -> None:
    for column, sheet_name in enumerate(sheet_names, start=1):
        cell = worksheet.cell(row, column, sheet_name)
        cell.hyperlink = f"#'{sheet_name}'!A1"
        cell.font = Font(name="Calibri", size=9, color=Palette.LINK, underline="single")
        cell.alignment = Alignment(horizontal="center", vertical="center")
        cell.fill = _solid(Palette.NEUTRAL)
        cell.border = CELL_BORDER
    worksheet.row_dimensions[row].height = 22


def write_table(
    worksheet,
    start_row: int,
    headers: Sequence[str],
    rows: Iterable[Sequence[object]],
    *,
    start_column: int = 1,
    editable_columns: set[int] | None = None,
    calculated_columns: set[int] | None = None,
    reference_columns: set[int] | None = None,
    freeze: bool = True,
    table_name: str | None = None,
) -> TableRange:
    editable_columns = editable_columns or set()
    calculated_columns = calculated_columns or set()
    reference_columns = reference_columns or set()
    row_values = tuple(tuple(row) for row in rows)

    for offset, header in enumerate(headers):
        cell = worksheet.cell(start_row, start_column + offset, header)
        cell.font = Font(name="Calibri", size=10, bold=True, color=Palette.WHITE)
        cell.fill = _solid(Palette.NAVY)
        cell.alignment = Alignment(horizontal="center", vertical="center", wrap_text=True)
        cell.border = CELL_BORDER

    first_data_row = start_row + 1
    for row_offset, values in enumerate(row_values, start=first_data_row):
        for column_offset, value in enumerate(values, start=1):
            column = start_column + column_offset - 1
            cell = worksheet.cell(row_offset, column, value)
            cell.font = Font(name="Calibri", size=10, color=Palette.TEXT)
            cell.alignment = Alignment(vertical="top", wrap_text=True)
            cell.border = CELL_BORDER
            if column_offset in editable_columns:
                cell.fill = _solid(Palette.EDITABLE)
            elif column_offset in calculated_columns:
                cell.fill = _solid(Palette.CALCULATED)
            elif column_offset in reference_columns:
                cell.fill = _solid(Palette.REFERENCE)

    last_data_row = start_row + max(1, len(row_values))
    last_column = start_column + len(headers) - 1
    ref = (
        f"{get_column_letter(start_column)}{start_row}:"
        f"{get_column_letter(last_column)}{last_data_row}"
    )
    worksheet.auto_filter.ref = ref
    if table_name:
        excel_table = Table(displayName=table_name, ref=ref)
        excel_table.tableStyleInfo = TableStyleInfo(
            name="TableStyleMedium2",
            showFirstColumn=False,
            showLastColumn=False,
            showRowStripes=False,
            showColumnStripes=False,
        )
        worksheet.add_table(excel_table)
    if freeze:
        worksheet.freeze_panes = worksheet.cell(first_data_row, start_column)
    for offset, header in enumerate(headers):
        column = start_column + offset
        width = max(12, min(36, len(str(header)) + 4))
        worksheet.column_dimensions[get_column_letter(column)].width = width

    return TableRange(
        ref=ref,
        header_row=start_row,
        first_data_row=first_data_row,
        last_data_row=start_row + len(row_values),
        first_column=start_column,
        last_column=last_column,
    )


def add_list_validation(
    worksheet,
    cell_range: str,
    values: Sequence[str],
    input_message: str,
) -> DataValidation:
    validation = DataValidation(
        type="list",
        formula1='"' + ",".join(values) + '"',
        allow_blank=False,
        showErrorMessage=True,
        showInputMessage=True,
        errorTitle="Giá trị không hợp lệ",
        error="Hãy chọn một giá trị trong danh sách.",
        promptTitle="Dữ liệu đầu vào",
        prompt=input_message,
    )
    worksheet.add_data_validation(validation)
    validation.add(cell_range)
    return validation


def add_decimal_validation(
    worksheet,
    cell_range: str,
    minimum: float,
    maximum: float,
    input_message: str,
) -> DataValidation:
    validation = DataValidation(
        type="decimal",
        operator="between",
        formula1=str(minimum),
        formula2=str(maximum),
        allow_blank=True,
        showErrorMessage=True,
        showInputMessage=True,
        errorTitle="Số không hợp lệ",
        error=f"Giá trị phải nằm trong khoảng {minimum} đến {maximum}.",
        promptTitle="Dữ liệu đầu vào",
        prompt=input_message,
    )
    worksheet.add_data_validation(validation)
    validation.add(cell_range)
    return validation


def add_whole_number_validation(
    worksheet,
    cell_range: str,
    minimum: int,
    maximum: int,
    input_message: str,
) -> DataValidation:
    validation = DataValidation(
        type="whole",
        operator="between",
        formula1=str(minimum),
        formula2=str(maximum),
        allow_blank=False,
        showErrorMessage=True,
        showInputMessage=True,
        errorTitle="Số nguyên không hợp lệ",
        error=f"Giá trị phải là số nguyên từ {minimum} đến {maximum}.",
        promptTitle="Dữ liệu đầu vào",
        prompt=input_message,
    )
    worksheet.add_data_validation(validation)
    validation.add(cell_range)
    return validation


def add_status_formatting(worksheet, cell_range: str, first_cell: str) -> None:
    rules = (
        (f'{first_cell}="PASS"', Palette.PASS),
        (f'{first_cell}="FAIL"', Palette.FAIL),
        (f'{first_cell}="NOT CHECKED"', Palette.NEUTRAL),
    )
    for formula, color in rules:
        worksheet.conditional_formatting.add(
            cell_range,
            FormulaRule(formula=[formula], fill=_solid(color)),
        )


def format_vnd_columns(
    worksheet, columns: Iterable[int], first_row: int, last_row: int
) -> None:
    for column in columns:
        for row in range(first_row, last_row + 1):
            worksheet.cell(row, column).number_format = VND_FORMAT


def set_percentage_columns(
    worksheet, columns: Iterable[int], first_row: int, last_row: int
) -> None:
    for column in columns:
        for row in range(first_row, last_row + 1):
            worksheet.cell(row, column).number_format = PERCENT_FORMAT
