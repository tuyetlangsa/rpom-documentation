"""Builders for explanatory and source-reference worksheets."""

from __future__ import annotations

from openpyxl.styles import Alignment, Font, PatternFill
from openpyxl.workbook.defined_name import DefinedName

from .catalog import (
    AREA_ROWS,
    CONFIG_ROWS,
    FORMULA_ROWS,
    ITEM_ROWS,
    PRICE_ENTRY_ROWS,
    PRICE_TABLE_ROWS,
    ROUNDING_ROWS,
    SET_MENU_CHOICE_ROWS,
    SHEET_NAMES,
    VARIANT_ROWS,
)
from .styles import (
    Palette,
    add_decimal_validation,
    add_list_validation,
    add_navigation,
    add_whole_number_validation,
    apply_title,
    format_vnd_columns,
    set_percentage_columns,
    write_table,
)


def _setup(worksheet, title: str, subtitle: str, last_column: int = 11) -> None:
    apply_title(worksheet, title, subtitle, last_column)
    add_navigation(worksheet, SHEET_NAMES, row=3)
    worksheet.sheet_view.showGridLines = False


def build_guide_sheet(workbook, worksheet) -> None:
    _setup(
        worksheet,
        "RPOM PRICING ENGINE — HƯỚNG DẪN OFFLINE",
        "Workbook dùng để giải thích và kiểm chứng công thức pricing hiện hành trên Microsoft Excel for Windows.",
    )
    content = (
        ("Mục tiêu", "Giải thích price resolution, VAT, choice price, discount, service charge, ticket rollup, transfer và payment."),
        ("Cách dùng", "Chỉnh các ô màu vàng. Ô màu xanh là công thức. Không chỉnh các ô màu xám tham chiếu source."),
        ("Đối chiếu backend", "Dán số backend vào cột BackendActual tại 09_TEST_MATRIX. Để trống sẽ hiện NOT CHECKED."),
        ("PASS", "BackendActual nằm trong tolerance so với Expected."),
        ("FAIL", "BackendActual khác Expected quá tolerance."),
        ("NOT CHECKED", "Chưa nhập BackendActual; numeric zero vẫn được coi là dữ liệu đã nhập."),
        ("Trình tự trình bày", "01_PRICING_ENGINE → 05_PRICE_RESOLUTION → 07_LINE_CALCULATOR → 08_TICKET_ROLLUP → 09_TEST_MATRIX → 10_FORMULA_REFERENCE."),
        ("Offline", "Không macro, không API, không Power Query, không external link. Excel sẽ full recalculation khi mở."),
    )
    table = write_table(
        worksheet,
        5,
        ("Nội dung", "Hướng dẫn"),
        content,
        reference_columns={1, 2},
    )
    worksheet.column_dimensions["A"].width = 24
    worksheet.column_dimensions["B"].width = 100
    for row in range(table.first_data_row, table.last_data_row + 1):
        worksheet.row_dimensions[row].height = 36

    legend_row = table.last_data_row + 3
    worksheet.cell(legend_row, 1, "CHÚ GIẢ MÀU").font = Font(bold=True, size=12)
    legends = (
        ("Editable input", Palette.EDITABLE),
        ("Calculated output", Palette.CALCULATED),
        ("Source reference", Palette.REFERENCE),
        ("PASS", Palette.PASS),
        ("FAIL", Palette.FAIL),
        ("NOT CHECKED", Palette.NEUTRAL),
    )
    for offset, (label, color) in enumerate(legends, start=1):
        cell = worksheet.cell(legend_row + offset, 1, label)
        cell.fill = PatternFill(fill_type="solid", fgColor=color)
        cell.font = Font(bold=True)


def build_engine_sheet(workbook, worksheet) -> None:
    _setup(
        worksheet,
        "RPOM PRICING ENGINE",
        "Luồng tính giá theo source backend hiện tại; menu display không bao gồm service charge.",
        13,
    )
    pipeline = (
        "Date + time + area",
        "active PriceTable",
        "matching PriceVariants",
        "specificity winner per item",
        "PriceEntry",
        "VAT normalization",
        "pricing snapshots",
        "set-menu choice price",
        "line calculation",
        "discount re-evaluation",
        "ticket rollup",
        "payment totals",
    )
    for column, value in enumerate(pipeline, start=1):
        cell = worksheet.cell(5, column, value)
        cell.fill = PatternFill(fill_type="solid", fgColor=Palette.LIGHT_BLUE)
        cell.font = Font(bold=True, color=Palette.NAVY)
        cell.alignment = Alignment(horizontal="center", vertical="center", wrap_text=True)
        worksheet.column_dimensions[cell.column_letter].width = 20
        if column < len(pipeline):
            worksheet.cell(6, column, "→").alignment = Alignment(horizontal="center")
    worksheet.row_dimensions[5].height = 55

    definitions = (
        ("RawPrice", "Giá lưu trong PriceEntry trước khi normalize VAT."),
        ("BasePrice", "Giá chưa VAT dùng làm pricing snapshot UnitPrice."),
        ("DisplayPrice", "Giá hiển thị gồm VAT món nhưng không bao gồm service charge."),
        ("LineSubtotal", "Quantity × (UnitPrice + ChoicePricePerUnit), trước discount, service charge và VAT."),
        ("LineTotal", "Subtotal - discount + service charge + VAT món + VAT phí phục vụ."),
        ("Ticket.TotalAmount", "Tổng đã làm tròn của các LineTotal đủ điều kiện."),
    )
    write_table(
        worksheet,
        8,
        ("Khái niệm", "Ý nghĩa trong engine"),
        definitions,
        reference_columns={1, 2},
    )
    worksheet.column_dimensions["A"].width = 25
    worksheet.column_dimensions["B"].width = 85
    worksheet["A17"] = "Vì sao giá menu khác tổng dòng?"
    worksheet["A17"].font = Font(bold=True, size=12, color=Palette.NAVY)
    worksheet["A18"] = (
        "DisplayPrice chỉ normalize VAT của món. LineTotal còn phụ thuộc quantity, lựa chọn set menu, "
        "discount, service charge của Area và VAT riêng của service charge."
    )
    worksheet.merge_cells("A18:H19")
    worksheet["A18"].alignment = Alignment(wrap_text=True, vertical="top")


def build_config_sheet(workbook, worksheet) -> None:
    _setup(
        worksheet,
        "CONFIG VALUE LIÊN QUAN PRICING",
        "Chỉ ba key ảnh hưởng hoặc liên quan vòng đời pricing; hai default đầu không được runtime calculator đọc trực tiếp.",
    )
    rows = tuple(
        (
            row.code,
            row.default_value,
            row.editable_value,
            row.value_type,
            row.group,
            row.description,
            row.engine_usage,
            row.effective_source,
            row.backend_reference,
        )
        for row in CONFIG_ROWS
    )
    table = write_table(
        worksheet,
        5,
        (
            "Code",
            "DefaultValue",
            "EditableValue",
            "ValueType",
            "Group",
            "Description",
            "EngineUsage",
            "EffectiveSource",
            "BackendReference",
        ),
        rows,
        editable_columns={3},
        reference_columns={1, 2, 4, 5, 6, 7, 8, 9},
    )
    add_decimal_validation(worksheet, "C6:C7", 0, 100, "Nhập phần trăm từ 0 đến 100.")
    add_list_validation(worksheet, "C8", ("true", "false"), "Chọn cấu hình chuyển bàn.")
    worksheet.column_dimensions["A"].width = 46
    worksheet.column_dimensions["F"].width = 52
    worksheet.column_dimensions["H"].width = 48
    worksheet.column_dimensions["I"].width = 46
    for row in range(table.first_data_row, table.last_data_row + 1):
        worksheet.row_dimensions[row].height = 45


def build_rounding_sheet(workbook, worksheet) -> None:
    _setup(
        worksheet,
        "ROUNDING CONFIG",
        "Excel ROUND khớp MidpointRounding.AwayFromZero của backend, kể cả số âm.",
    )
    used_by = {
        "I_ROUNDPRICEDETAIL": "BasePrice VAT-included",
        "I_ROUNDMENUDISPLAY": "DisplayPrice VAT-excluded",
        "I_ROUNDLINESUBTOTAL": "LineSubtotal",
        "I_ROUNDLINEDISCOUNT": "Line/Ticket discount on line",
        "I_ROUNDLINESC": "Line service charge",
        "I_ROUNDLINEVATITEM": "Item VAT",
        "I_ROUNDLINEVATSC": "Service-charge VAT",
        "I_ROUNDLINETOTAL": "LineTotal",
        "I_ROUNDTICKETSUBTOTAL": "Ticket.Subtotal",
        "I_ROUNDTICKETDISCOUNT": "Ticket discounts",
        "I_ROUNDTICKETSC": "Ticket service charge",
        "I_ROUNDTICKETVAT": "Ticket VAT",
        "I_ROUNDTICKETTOTAL": "Ticket.TotalAmount",
        "I_ROUNDTICKETADJUST": "Ticket.RoundingAdjustment",
    }
    rows = tuple(
        (key, digits, digits, used_by[key], "RoundingConfigSeeder; RoundingKeys")
        for key, digits in ROUNDING_ROWS
    )
    table = write_table(
        worksheet,
        5,
        ("Key", "DefaultDigits", "EditableDigits", "UsedBy", "BackendReference"),
        rows,
        editable_columns={3},
        reference_columns={1, 2, 4, 5},
    )
    add_whole_number_validation(
        worksheet,
        f"C{table.first_data_row}:C{table.last_data_row}",
        0,
        6,
        "Nhập số chữ số làm tròn từ 0 đến 6.",
    )
    for row_index, (key, _) in enumerate(ROUNDING_ROWS, start=table.first_data_row):
        workbook.defined_names.add(
            DefinedName(key, attr_text=f"'03_ROUNDING_CONFIG'!$C${row_index}")
        )
    worksheet.column_dimensions["A"].width = 34
    worksheet.column_dimensions["D"].width = 36
    worksheet.column_dimensions["E"].width = 38


def _color_source_rows(worksheet, table, source_column: int) -> None:
    for row in range(table.first_data_row, table.last_data_row + 1):
        source = worksheet.cell(row, source_column).value
        color = Palette.REFERENCE if source == "PRESENTATION_SEED" else Palette.EDITABLE
        for column in range(table.first_column, table.last_column + 1):
            worksheet.cell(row, column).fill = PatternFill(fill_type="solid", fgColor=color)


def _section_label(worksheet, row: int, text: str) -> None:
    cell = worksheet.cell(row, 1, text)
    cell.font = Font(bold=True, size=12, color=Palette.NAVY)


def build_master_data_sheet(workbook, worksheet) -> None:
    _setup(
        worksheet,
        "MASTER DATA PRICING",
        "Màu xám bám presentation seed; màu vàng là dữ liệu live-flow hoặc mathematical test có thể chỉnh offline.",
        13,
    )
    current = 5

    _section_label(worksheet, current, "AREAS")
    area_table = write_table(
        worksheet,
        current + 1,
        ("AreaCode", "AreaName", "ServiceChargePercent", "ServiceChargeVatPercent", "SourceKind"),
        tuple((r.code, r.name, r.service_charge_percent, r.service_charge_vat_percent, r.source_kind) for r in AREA_ROWS),
        table_name="tblPricingAreas",
    )
    _color_source_rows(worksheet, area_table, 5)
    add_decimal_validation(worksheet, f"C{area_table.first_data_row}:D{area_table.last_data_row}", 0, 100, "Nhập phần trăm từ 0 đến 100.")
    set_percentage_columns(worksheet, (3, 4), area_table.first_data_row, area_table.last_data_row)
    current = area_table.last_data_row + 3

    _section_label(worksheet, current, "ITEMS")
    item_table = write_table(
        worksheet,
        current + 1,
        ("ItemCode", "ItemName", "VatPercent", "IsSetMenu", "SourceKind"),
        tuple((r.code, r.name, r.vat_percent, r.is_set_menu, r.source_kind) for r in ITEM_ROWS),
        freeze=False,
        table_name="tblPricingItems",
    )
    _color_source_rows(worksheet, item_table, 5)
    add_decimal_validation(worksheet, f"C{item_table.first_data_row}:C{item_table.last_data_row}", 0, 100, "Nhập VAT từ 0 đến 100.")
    add_list_validation(worksheet, f"D{item_table.first_data_row}:D{item_table.last_data_row}", ("TRUE", "FALSE"), "Chọn trạng thái set menu.")
    current = item_table.last_data_row + 3

    _section_label(worksheet, current, "PRICE TABLES")
    price_table = write_table(
        worksheet,
        current + 1,
        ("Code", "Name", "BeginDate", "EndDate", "IsActive", "SourceKind"),
        tuple((r.code, r.name, r.begin_date, r.end_date, r.is_active, r.source_kind) for r in PRICE_TABLE_ROWS),
        freeze=False,
        table_name="tblPriceTables",
    )
    _color_source_rows(worksheet, price_table, 6)
    add_list_validation(worksheet, f"E{price_table.first_data_row}:E{price_table.last_data_row}", ("TRUE", "FALSE"), "Chọn trạng thái bảng giá.")
    current = price_table.last_data_row + 3

    _section_label(worksheet, current, "PRICE VARIANTS")
    variant_table = write_table(
        worksheet,
        current + 1,
        ("Code", "Name", "PriceTableCode", "AreaCode", "AllAreas", "DayMask", "BeginTime", "EndTime", "CreatedAt", "SourceKind"),
        tuple((r.code, r.name, r.price_table_code, r.area_code, r.applies_to_all_areas, r.day_mask, r.begin_time, r.end_time, r.created_at, r.source_kind) for r in VARIANT_ROWS),
        freeze=False,
        table_name="tblPriceVariants",
    )
    _color_source_rows(worksheet, variant_table, 10)
    add_list_validation(worksheet, f"E{variant_table.first_data_row}:E{variant_table.last_data_row}", ("TRUE", "FALSE"), "Chọn phạm vi toàn khu.")
    add_whole_number_validation(worksheet, f"F{variant_table.first_data_row}:F{variant_table.last_data_row}", 0, 127, "DayMask: Mon bit0 đến Sun bit6.")
    current = variant_table.last_data_row + 3

    _section_label(worksheet, current, "PRICE ENTRIES")
    entry_table = write_table(
        worksheet,
        current + 1,
        ("VariantCode", "ItemCode", "RawPrice", "IsVatIncluded", "SourceKind"),
        tuple((r.variant_code, r.item_code, r.raw_price, r.is_vat_included, r.source_kind) for r in PRICE_ENTRY_ROWS),
        freeze=False,
        table_name="tblPriceEntries",
    )
    _color_source_rows(worksheet, entry_table, 5)
    add_decimal_validation(worksheet, f"C{entry_table.first_data_row}:C{entry_table.last_data_row}", 0, 1000000000, "Nhập giá VND không âm.")
    add_list_validation(worksheet, f"D{entry_table.first_data_row}:D{entry_table.last_data_row}", ("TRUE", "FALSE"), "Giá đã gồm VAT hay chưa.")
    format_vnd_columns(worksheet, (3,), entry_table.first_data_row, entry_table.last_data_row)
    current = entry_table.last_data_row + 3

    _section_label(worksheet, current, "SET MENU CHOICES")
    choice_table = write_table(
        worksheet,
        current + 1,
        ("SetMenuCode", "SetMenuName", "ChoiceCategory", "ChoiceItemCode", "ChoiceItemName", "ExtraPrice", "MinSelect", "MaxSelect", "SourceKind"),
        tuple((r.set_menu_code, r.set_menu_name, r.category_name, r.choice_item_code, r.choice_item_name, r.extra_price, r.min_select, r.max_select, r.source_kind) for r in SET_MENU_CHOICE_ROWS),
        freeze=False,
        table_name="tblSetMenuChoices",
    )
    _color_source_rows(worksheet, choice_table, 9)
    add_decimal_validation(worksheet, f"F{choice_table.first_data_row}:F{choice_table.last_data_row}", 0, 1000000000, "Nhập giá cộng thêm VND.")
    format_vnd_columns(worksheet, (6,), choice_table.first_data_row, choice_table.last_data_row)
    worksheet.freeze_panes = "A7"
    for column in range(1, 14):
        worksheet.column_dimensions[chr(64 + column)].width = max(16, worksheet.column_dimensions[chr(64 + column)].width or 0)


def build_formula_reference_sheet(workbook, worksheet) -> None:
    _setup(
        worksheet,
        "FORMULA REFERENCE",
        "Danh mục công thức dùng khi bảo vệ: biểu thức, thứ tự, rounding key và source backend.",
    )
    rows = tuple(
        (
            row.formula_id,
            row.business_name,
            row.expression,
            row.calculation_order,
            row.rounding_key,
            row.backend_reference,
            row.notes,
        )
        for row in FORMULA_ROWS
    )
    table = write_table(
        worksheet,
        5,
        ("FormulaId", "BusinessName", "MathematicalExpression", "CalculationOrder", "RoundingKey", "BackendClassMethod", "NotesAndEdgeBehavior"),
        rows,
        reference_columns={1, 2, 3, 4, 5, 6, 7},
    )
    worksheet.column_dimensions["A"].width = 28
    worksheet.column_dimensions["B"].width = 34
    worksheet.column_dimensions["C"].width = 72
    worksheet.column_dimensions["F"].width = 48
    worksheet.column_dimensions["G"].width = 58
    for row in range(table.first_data_row, table.last_data_row + 1):
        worksheet.row_dimensions[row].height = 42
