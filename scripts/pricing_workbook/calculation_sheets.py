"""Builders for pricing resolution, discounts, line totals, and ticket rollup."""

from __future__ import annotations

from datetime import date, datetime, time
from decimal import Decimal

from openpyxl.utils import get_column_letter

from .catalog import (
    DISCOUNT_POLICY_ROWS,
    ITEM_ROWS,
    PRICE_ENTRY_ROWS,
    SHEET_NAMES,
    VARIANT_ROWS,
)
from .styles import (
    add_decimal_validation,
    add_list_validation,
    add_navigation,
    add_whole_number_validation,
    apply_title,
    format_vnd_columns,
    set_percentage_columns,
    write_table,
)


def _setup(worksheet, title: str, subtitle: str, last_column: int) -> None:
    apply_title(worksheet, title, subtitle, last_column)
    add_navigation(worksheet, SHEET_NAMES, row=3)
    worksheet.sheet_view.showGridLines = False


def build_price_resolution_sheet(workbook, worksheet) -> None:
    _setup(
        worksheet,
        "PRICE RESOLUTION",
        "Chọn PriceTable hiệu lực trước, sau đó chọn PriceVariant có specificity cao nhất và CreatedAt mới nhất cho từng item.",
        30,
    )

    worksheet["A4"] = "ACTIVE PRICE TABLE RESOLUTION"
    table_headers = (
        "ContextId",
        "EvaluationDate",
        "PriceTableCode",
        "BeginDate",
        "EndDate",
        "IsActive",
        "DateMatch",
        "HasBeginDate",
        "CreatedAt",
        "IsTableWinner",
    )
    table_inputs = (
        ("CTX-JULY", date(2026, 7, 15), "PT-NIEM-YET", date(2026, 1, 1), None, True, datetime(2026, 1, 1, 0, 0)),
        ("CTX-JULY", date(2026, 7, 15), "PT-KIEM-CHUNG-2026", date(2026, 7, 1), date(2026, 7, 31), True, datetime(2026, 7, 1, 0, 0)),
        ("CTX-AUGUST", date(2026, 8, 15), "PT-NIEM-YET", date(2026, 1, 1), None, True, datetime(2026, 1, 1, 0, 0)),
        ("CTX-AUGUST", date(2026, 8, 15), "PT-KIEM-CHUNG-2026", date(2026, 7, 1), date(2026, 7, 31), True, datetime(2026, 7, 1, 0, 0)),
    )
    table_rows = []
    first_table_row = 6
    last_table_row = first_table_row + len(table_inputs) - 1
    for row_number, values in enumerate(table_inputs, start=first_table_row):
        context, evaluation_date, code, begin_date, end_date, active, created_at = values
        date_match = f'=IF(AND(F{row_number}=TRUE,OR(D{row_number}="",D{row_number}<=B{row_number}),OR(E{row_number}="",B{row_number}<=E{row_number})),1,0)'
        has_begin = f'=IF(D{row_number}<>"",1,0)'
        winner = (
            f'=IF(G{row_number}=0,0,IF('
            f'COUNTIFS($A${first_table_row}:$A${last_table_row},A{row_number},$G${first_table_row}:$G${last_table_row},1,$H${first_table_row}:$H${last_table_row},">"&H{row_number})+'
            f'COUNTIFS($A${first_table_row}:$A${last_table_row},A{row_number},$G${first_table_row}:$G${last_table_row},1,$H${first_table_row}:$H${last_table_row},H{row_number},$D${first_table_row}:$D${last_table_row},">"&D{row_number})+'
            f'COUNTIFS($A${first_table_row}:$A${last_table_row},A{row_number},$G${first_table_row}:$G${last_table_row},1,$H${first_table_row}:$H${last_table_row},H{row_number},$D${first_table_row}:$D${last_table_row},D{row_number},$I${first_table_row}:$I${last_table_row},">"&I{row_number})>0,0,1))'
        )
        table_rows.append((context, evaluation_date, code, begin_date, end_date, active, date_match, has_begin, created_at, winner))
    write_table(
        worksheet,
        5,
        table_headers,
        table_rows,
        editable_columns={2},
        calculated_columns={7, 8, 10},
        reference_columns={1, 3, 4, 5, 6, 9},
    )

    variant_by_code = {row.code: row for row in VARIANT_ROWS}
    entry_by_key = {(row.variant_code, row.item_code): row for row in PRICE_ENTRY_ROWS}
    vat_by_item = {row.code: row.vat_percent for row in ITEM_ROWS}
    scenarios = (
        ("CTX-DEFAULT", date(2026, 8, 15), time(12, 0), "AREA-SANH-CHINH", "MC_PHO_057", "PT-NIEM-YET", "PV-NIEM-YET"),
        ("CTX-VIP-WEEKEND", date(2026, 7, 18), time(12, 0), "AREA-VIP", "CB_TRUA_VAN_PHONG", "PT-KIEM-CHUNG-2026", "PV-VIP-UUDAI"),
        ("CTX-VIP-WEEKEND", date(2026, 7, 18), time(12, 0), "AREA-VIP", "CB_TRUA_VAN_PHONG", "PT-KIEM-CHUNG-2026", "PV-CUOI-TUAN"),
        ("CTX-VIP-WEEKEND", date(2026, 7, 18), time(12, 0), "AREA-VIP", "CB_TRUA_VAN_PHONG", "PT-KIEM-CHUNG-2026", "PV-CUOI-TUAN-MOI"),
        ("CTX-VIP-WEEKEND", date(2026, 7, 18), time(12, 0), "AREA-VIP", "CB_TRUA_VAN_PHONG", "PT-KIEM-CHUNG-2026", "PV-GIO-TRUA"),
        ("CTX-LUNCH-MONDAY", date(2026, 7, 13), time(12, 0), "AREA-SANH-CHINH", "CB_TRUA_VAN_PHONG", "PT-KIEM-CHUNG-2026", "PV-GIO-TRUA"),
        ("CTX-ENDTIME", date(2026, 7, 13), time(14, 0), "AREA-SANH-CHINH", "CB_TRUA_VAN_PHONG", "PT-KIEM-CHUNG-2026", "PV-GIO-TRUA"),
        ("CTX-MISSING", date(2026, 7, 13), time(12, 0), "AREA-SANH-CHINH", "MC_COM_037", "PT-KIEM-CHUNG-2026", "PV-GIO-TRUA"),
    )
    start = 15
    end = start + len(scenarios) - 1
    worksheet["A13"] = "PRICE VARIANT RESOLUTION PER ITEM"
    headers = (
        "ContextId", "EvaluationDate", "EvaluationTime", "AreaCode", "ItemCode",
        "SelectedTableCode", "VariantCode", "VariantTableCode", "VariantAreaCode",
        "AllAreas", "DayMask", "BeginTime", "EndTime", "CreatedAt", "DayBit",
        "TableMatch", "TimeMatch", "DayMatch", "AreaMatch", "Specificity",
        "CandidateMatch", "CreatedRank", "IsWinner", "HasPriceEntry", "RawPrice",
        "IsVatIncluded", "VatPercent", "BasePrice", "DisplayPrice", "ResolutionStatus",
    )
    rows = []
    for row_number, scenario in enumerate(scenarios, start=start):
        context, eval_date, eval_time, area_code, item_code, selected_table, variant_code = scenario
        variant = variant_by_code[variant_code]
        entry = entry_by_key.get((variant_code, item_code))
        day_bit = f'=2^(WEEKDAY(B{row_number},2)-1)'
        table_match = f'=IF(F{row_number}=H{row_number},1,0)'
        time_match = f'=IF(AND(OR(L{row_number}="",L{row_number}<=C{row_number}),OR(M{row_number}="",C{row_number}<M{row_number})),1,0)'
        day_match = f'=IF(OR(K{row_number}="",MOD(INT(K{row_number}/O{row_number}),2)=1),1,0)'
        area_match = f'=IF(OR(J{row_number}=TRUE,I{row_number}=D{row_number}),1,0)'
        specificity = f'=IF(OR(L{row_number}<>"",M{row_number}<>""),1,0)+IF(K{row_number}<>"",1,0)+IF(J{row_number}=TRUE,0,1)'
        candidate = f'=IF(AND(P{row_number}=1,Q{row_number}=1,R{row_number}=1,S{row_number}=1),1,0)'
        created_rank = f'=IF(U{row_number}=0,"",COUNTIFS($A${start}:$A${end},A{row_number},$U${start}:$U${end},1,$T${start}:$T${end},T{row_number},$N${start}:$N${end},">"&N{row_number})+1)'
        winner = (
            f'=IF(U{row_number}=0,0,IF('
            f'COUNTIFS($A${start}:$A${end},A{row_number},$U${start}:$U${end},1,$T${start}:$T${end},">"&T{row_number})+'
            f'COUNTIFS($A${start}:$A${end},A{row_number},$U${start}:$U${end},1,$T${start}:$T${end},T{row_number},$N${start}:$N${end},">"&N{row_number})>0,0,1))'
        )
        has_entry = 1 if entry else 0
        raw_price = entry.raw_price if entry else None
        vat_included = entry.is_vat_included if entry else False
        base_price = f'=IF(X{row_number}=0,"",IF(Z{row_number}=TRUE,ROUND(Y{row_number}/(1+AA{row_number}/100),I_ROUNDPRICEDETAIL),Y{row_number}))'
        display_price = f'=IF(X{row_number}=0,"",IF(Z{row_number}=TRUE,Y{row_number},ROUND(Y{row_number}*(1+AA{row_number}/100),I_ROUNDMENUDISPLAY)))'
        status = f'=IF(W{row_number}=0,"NOT SELECTED",IF(X{row_number}=0,"MISSING PRICE ENTRY","RESOLVED"))'
        rows.append((
            context, eval_date, eval_time, area_code, item_code, selected_table,
            variant.code, variant.price_table_code, variant.area_code,
            variant.applies_to_all_areas, variant.day_mask, variant.begin_time,
            variant.end_time, variant.created_at, day_bit, table_match, time_match,
            day_match, area_match, specificity, candidate, created_rank, winner,
            has_entry, raw_price, vat_included, vat_by_item[item_code], base_price,
            display_price, status,
        ))
    variant_table = write_table(
        worksheet,
        14,
        headers,
        rows,
        editable_columns={2, 3, 4, 5},
        calculated_columns=set(range(15, 24)) | {28, 29, 30},
        reference_columns=set(range(6, 15)) | {24, 25, 26, 27},
        freeze=False,
    )
    add_decimal_validation(worksheet, f"Y{start}:Y{end}", 0, 1000000000, "RawPrice VND không âm.")
    add_list_validation(worksheet, f"Z{start}:Z{end}", ("TRUE", "FALSE"), "Giá đã gồm VAT hay chưa.")
    format_vnd_columns(worksheet, (25, 28, 29), start, end)
    set_percentage_columns(worksheet, (27,), start, end)
    worksheet.freeze_panes = "A15"
    for column in range(1, variant_table.last_column + 1):
        letter = get_column_letter(column)
        worksheet.column_dimensions[letter].width = max(
            14, worksheet.column_dimensions[letter].width or 0
        )


def build_discount_policy_sheet(workbook, worksheet) -> None:
    _setup(
        worksheet,
        "DISCOUNT POLICY EVALUATION",
        "Policy chọn condition có numeric DiscountValue lớn nhất; fixed amount được đổi sang percent và cap 100%.",
        29,
    )
    headers = (
        "PolicyCode", "PolicyName", "IsAutoApply", "ConditionCode", "ConditionType",
        "ApplyType", "DiscountValue", "ThresholdAmount", "ItemCode", "MinimumQuantity",
        "ScopeArea", "DaysOfWeek", "DisplayOrder", "SourceKind", "TestTicketSubtotal",
        "TestMatchedItemSubtotal", "TestNetQuantity", "EvaluationArea", "EvaluationDayNumber",
        "ThresholdMatch", "QuantityMatch", "AreaMatch", "DayMatch", "Eligible",
        "DerivedPercent", "EffectivePercent", "WinningDiscountValue", "IsWinner", "Warning",
    )
    test_inputs = {
        "GIAM10-200": (Decimal("600000"), Decimal("0"), Decimal("0"), "AREA-SANH-CHINH", 1),
        "GIAM10-500": (Decimal("600000"), Decimal("0"), Decimal("0"), "AREA-SANH-CHINH", 1),
        "GIAM100-1000": (Decimal("1200000"), Decimal("0"), Decimal("0"), "AREA-SANH-CHINH", 1),
        "VIP5-SET-2": (Decimal("278000"), Decimal("278000"), Decimal("2"), "AREA-VIP", 1),
        "MATH-QTY-PCT-3": (Decimal("237000"), Decimal("237000"), Decimal("3"), "AREA-SANH-CHINH", 1),
    }
    start = 6
    end = start + len(DISCOUNT_POLICY_ROWS) - 1
    rows = []
    for row_number, policy in enumerate(DISCOUNT_POLICY_ROWS, start=start):
        ticket_subtotal, matched_subtotal, net_quantity, eval_area, eval_day = test_inputs[policy.condition_code]
        threshold_match = f'=IF(E{row_number}="TICKET_THRESHOLD",IF(AND(H{row_number}<>"",O{row_number}>=H{row_number}),1,0),1)'
        quantity_match = f'=IF(E{row_number}="QUANTITY_ITEM",IF(AND(J{row_number}<>"",Q{row_number}>=J{row_number},Q{row_number}>0),1,0),1)'
        area_match = f'=IF(OR(K{row_number}="",K{row_number}=R{row_number}),1,0)'
        day_match = f'=IF(L{row_number}="",1,IF(ISNUMBER(SEARCH(","&S{row_number}&",",","&L{row_number}&",")),1,0))'
        eligible = f'=IF(AND(T{row_number}=1,U{row_number}=1,V{row_number}=1,W{row_number}=1),1,0)'
        derived = f'=IF(X{row_number}=0,0,IF(F{row_number}="PERCENT",G{row_number},IF(E{row_number}="TICKET_THRESHOLD",IF(O{row_number}=0,0,G{row_number}/O{row_number}*100),IF(P{row_number}=0,0,G{row_number}/P{row_number}*100))))'
        effective = f'=MIN(100,Y{row_number})'
        winning = f'=IF(X{row_number}=0,0,MAXIFS($G${start}:$G${end},$A${start}:$A${end},A{row_number},$X${start}:$X${end},1))'
        is_winner = f'=IF(AND(X{row_number}=1,G{row_number}=AA{row_number}),1,0)'
        warning = f'=IF(AND(F{row_number}="FIXED",Y{row_number}>100),"FIXED DISCOUNT CAPPED AT 100%",IF(AND(E{row_number}="QUANTITY_ITEM",OR(I{row_number}="",J{row_number}="")),"MALFORMED QUANTITY CONDITION",""))'
        rows.append((
            policy.policy_code, policy.policy_name, policy.is_auto_apply,
            policy.condition_code, policy.condition_type, policy.apply_type,
            policy.discount_value, policy.threshold_amount, policy.item_code,
            policy.minimum_quantity, policy.area_code, policy.days_of_week,
            policy.display_order, policy.source_kind, ticket_subtotal,
            matched_subtotal, net_quantity, eval_area, eval_day, threshold_match,
            quantity_match, area_match, day_match, eligible, derived, effective,
            winning, is_winner, warning,
        ))
    table = write_table(
        worksheet,
        5,
        headers,
        rows,
        editable_columns={15, 16, 17, 18, 19},
        calculated_columns=set(range(20, 30)),
        reference_columns=set(range(1, 15)),
    )
    add_list_validation(worksheet, f"E{start}:E{end}", ("TICKET_THRESHOLD", "QUANTITY_ITEM"), "Chọn loại điều kiện.")
    add_list_validation(worksheet, f"F{start}:F{end}", ("PERCENT", "FIXED"), "Chọn cách áp dụng giảm giá.")
    add_list_validation(worksheet, f"C{start}:C{end}", ("TRUE", "FALSE"), "Tự động áp dụng hay thủ công.")
    add_decimal_validation(worksheet, f"G{start}:G{end}", 0, 1000000000, "Nhập percent hoặc fixed amount theo ApplyType.")
    add_decimal_validation(worksheet, f"O{start}:Q{end}", -1000000000, 1000000000, "Dữ liệu phiếu dùng kiểm chứng.")
    add_whole_number_validation(worksheet, f"S{start}:S{end}", 1, 7, "1=Monday, 7=Sunday.")
    format_vnd_columns(worksheet, (7, 8, 15, 16, 27), table.first_data_row, table.last_data_row)
    set_percentage_columns(worksheet, (25, 26), table.first_data_row, table.last_data_row)
    worksheet.freeze_panes = "A6"
