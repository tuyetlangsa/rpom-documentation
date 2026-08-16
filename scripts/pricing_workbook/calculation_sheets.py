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


def build_line_calculator_sheet(workbook, worksheet) -> None:
    _setup(
        worksheet,
        "LINE CALCULATOR",
        "Mỗi dòng giữ nguyên snapshot pricing và toàn bộ intermediate value theo đúng thứ tự PricingCalculator.Compute.",
        24,
    )
    headers = (
        "LineCaseId", "TicketCode", "ItemCode", "ItemName", "Status", "Quantity",
        "UnitPrice", "ChoicePricePerUnit", "LineDiscountPercent",
        "TicketDiscountPercent", "ServiceChargePercent", "VatPercent",
        "ServiceChargeVatPercent", "LineSubtotal", "LineDiscountRaw",
        "TicketDiscountRaw", "LineDiscountAmount", "TicketDiscountAmount",
        "TotalDiscountAmount", "ServiceChargeAmount", "VatItemAmount",
        "VatScAmount", "VatAmount", "LineTotal",
    )
    inputs = (
        ("SALE-VIP", "TKT-SALE-VIP", "CB_TRUA_VAN_PHONG", "Set cơm trưa văn phòng", "DONE", "2", "100000", "10000", "10", "5", "5", "8", "8"),
        ("MIXED-VAT-8", "TKT-MIXED", "MC_PHO_057", "Phở bò tái", "DONE", "1", "79000", "0", "0", "0", "0", "8", "0"),
        ("MIXED-VAT-10", "TKT-MIXED", "DOUONG_NGOT_141", "Coca-Cola lon", "DONE", "1", "20000", "0", "0", "0", "0", "10", "0"),
        ("VALID-LINE", "TKT-EXCLUSION", "MC_PHO_057", "Phở bò tái", "DONE", "1", "100000", "0", "10", "0", "5", "8", "8"),
        ("CANCELLED-LINE", "TKT-EXCLUSION", "KV_CHIEN_013", "Chả giò rế", "CANCELLED", "1", "999999", "0", "0", "0", "0", "0", "0"),
        ("ZERO-QUANTITY", "TKT-EXCLUSION", "MC_COM_037", "Cơm gà xối mỡ", "DONE", "0", "500000", "0", "0", "0", "0", "0", "0"),
        ("REFUND-DONE", "TKT-REFUND", "MC_PHO_057", "Phở bò tái", "DONE", "-1", "100000", "0", "0", "0", "0", "8", "0"),
        ("ROUNDING-NEGATIVE-1", "TKT-ROUND", "MATH_VAT0", "Dòng âm midpoint thứ nhất", "DONE", "-1", "0.5", "0", "0", "0", "0", "0", "0"),
        ("ROUNDING-NEGATIVE-2", "TKT-ROUND", "MATH_VAT0", "Dòng âm midpoint thứ hai", "DONE", "-1", "0.5", "0", "0", "0", "0", "0", "0"),
        ("SET-MULTIPLE-CHOICE", "TKT-SET", "CB_TRUA_VAN_PHONG", "Set cơm trưa văn phòng", "DONE", "2", "149000", "5000", "0", "0", "0", "8", "0"),
        ("UNDERPAYMENT-LINE", "TKT-UNDER", "MATH_VAT0", "Khoản kiểm chứng thanh toán thiếu", "DONE", "1", "100000", "0", "0", "0", "0", "0", "0"),
        ("EXACT-PAYMENT-LINE", "TKT-EXACT", "MATH_VAT0", "Khoản kiểm chứng thanh toán đủ", "DONE", "1", "100000", "0", "0", "0", "0", "0", "0"),
        ("OVERPAYMENT-LINE", "TKT-OVER", "MATH_VAT0", "Khoản kiểm chứng thanh toán dư", "DONE", "1", "100000", "0", "0", "0", "0", "0", "0"),
        ("CHANGE-PAYMENT-LINE", "TKT-CHANGE", "MATH_VAT0", "Khoản kiểm chứng giao lại tiền", "DONE", "1", "100000", "0", "0", "0", "0", "0", "0"),
        ("TRANSFER-TARGET-LINE", "TKT-TRANSFER-TARGET", "MATH_VAT0", "Khoản chuyển sang Phòng Riêng", "DONE", "1", "100000", "0", "0", "0", "10", "0", "8"),
        ("TRANSFER-RETAIN-LINE", "TKT-TRANSFER-RETAIN", "MATH_VAT0", "Khoản giữ phí khu cũ", "DONE", "1", "100000", "0", "0", "0", "0", "0", "0"),
    )
    rows = []
    for row_number, values in enumerate(inputs, start=6):
        source = tuple(Decimal(value) if index >= 5 else value for index, value in enumerate(values))
        subtotal = f'=ROUND(F{row_number}*(G{row_number}+H{row_number}),I_ROUNDLINESUBTOTAL)'
        line_raw = f'=N{row_number}*I{row_number}/100'
        ticket_raw = f'=N{row_number}*J{row_number}/100'
        line_amount = f'=IF(ABS(O{row_number})>=ABS(P{row_number}),ROUND(O{row_number},I_ROUNDLINEDISCOUNT),0)'
        ticket_amount = f'=IF(ABS(O{row_number})>=ABS(P{row_number}),0,ROUND(P{row_number},I_ROUNDLINEDISCOUNT))'
        total_discount = f'=Q{row_number}+R{row_number}'
        service_charge = f'=ROUND(N{row_number}*K{row_number}/100,I_ROUNDLINESC)'
        vat_item = f'=ROUND((N{row_number}-S{row_number})*L{row_number}/100,I_ROUNDLINEVATITEM)'
        vat_sc = f'=ROUND(T{row_number}*M{row_number}/100,I_ROUNDLINEVATSC)'
        vat_amount = f'=U{row_number}+V{row_number}'
        line_total = f'=ROUND(N{row_number}-S{row_number}+T{row_number}+W{row_number},I_ROUNDLINETOTAL)'
        rows.append(source + (
            subtotal, line_raw, ticket_raw, line_amount, ticket_amount,
            total_discount, service_charge, vat_item, vat_sc, vat_amount, line_total,
        ))
    table = write_table(
        worksheet,
        5,
        headers,
        rows,
        editable_columns=set(range(5, 14)),
        calculated_columns=set(range(14, 25)),
        reference_columns={1, 2, 3, 4},
    )
    add_list_validation(worksheet, f"E{table.first_data_row}:E{table.last_data_row}", ("NEW", "SENT", "COOKING", "READY", "DONE", "CANCELLED"), "Chọn trạng thái dòng món.")
    add_decimal_validation(worksheet, f"F{table.first_data_row}:F{table.last_data_row}", -10000, 10000, "Quantity âm dùng cho refund.")
    add_decimal_validation(worksheet, f"G{table.first_data_row}:H{table.last_data_row}", 0, 1000000000, "Giá VND không âm.")
    add_decimal_validation(worksheet, f"I{table.first_data_row}:M{table.last_data_row}", 0, 100, "Nhập phần trăm từ 0 đến 100.")
    format_vnd_columns(worksheet, (7, 8, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24), table.first_data_row, table.last_data_row)
    set_percentage_columns(worksheet, (9, 10, 11, 12, 13), table.first_data_row, table.last_data_row)
    worksheet.freeze_panes = "A6"


def build_ticket_rollup_sheet(workbook, worksheet) -> None:
    _setup(
        worksheet,
        "TICKET ROLLUP, TRANSFER & PAYMENT",
        "Rollup bỏ CANCELLED/quantity 0; transfer chọn service charge theo config; payment chỉ dùng giao dịch thành công.",
        20,
    )
    headers = (
        "TicketCode", "Scenario", "Subtotal", "LineDiscountTotal",
        "TicketDiscountTotal", "DiscountAmount", "ServiceChargeAmount",
        "VatAmount", "TotalAmount", "RoundingAdjustment",
        "UseTargetAreaServiceCharge", "OldServiceChargePercent",
        "TargetServiceChargePercent", "EffectiveServiceChargePercent",
        "SuccessfulPositivePayments", "SuccessfulNegativePayments",
        "PaidAmount", "RefundAmount", "ChangeAmount", "Notes",
    )
    inputs = (
        ("TKT-SALE-VIP", "SALE-END-TO-END", True, "5", "5", "225720", "0", "Dòng có line discount, SC và VAT SC."),
        ("TKT-MIXED", "MIXED-VAT", True, "0", "0", "107320", "0", "VAT món 8% và đồ uống 10%."),
        ("TKT-EXCLUSION", "CANCELLED-ZERO-EXCLUDED", True, "0", "0", "102600", "0", "Chỉ VALID-LINE được rollup."),
        ("TKT-REFUND", "NEGATIVE-REFUND", True, "0", "0", "0", "0", "Dòng trả món giữ dấu âm."),
        ("TKT-ROUND", "NON-ZERO-ROUNDING-ADJUSTMENT", True, "0", "0", "0", "0", "Hai midpoint âm tạo adjustment -1."),
        ("TKT-SET", "SET-MENU-CHOICES", True, "0", "0", "0", "0", "Hai set gồm extra price."),
        ("TKT-UNDER", "UNDERPAYMENT", True, "0", "0", "80000", "0", "Không phát sinh refund."),
        ("TKT-EXACT", "EXACT-PAYMENT", True, "0", "0", "100000", "0", "Thanh toán đúng tổng."),
        ("TKT-OVER", "OVERPAYMENT", True, "0", "0", "120000", "0", "Refund 20.000."),
        ("TKT-CHANGE", "HANDED-BACK-CASH", True, "0", "0", "120000", "-20000", "Payment âm là tiền đã giao lại."),
        ("TKT-TRANSFER-TARGET", "TRANSFER-TARGET-AREA-SC", True, "0", "10", "110000", "0", "TRUE dùng SC 10% Phòng Riêng."),
        ("TKT-TRANSFER-RETAIN", "TRANSFER-RETAIN-TICKET-SC", False, "0", "10", "100000", "0", "FALSE giữ SC snapshot 0%."),
    )
    rows = []
    for row_number, values in enumerate(inputs, start=6):
        ticket_code, scenario, use_target, old_sc, target_sc, positive, negative, notes = values
        criteria = (
            f"'07_LINE_CALCULATOR'!$B:$B,A{row_number},"
            f"'07_LINE_CALCULATOR'!$E:$E,\"<>CANCELLED\","
            f"'07_LINE_CALCULATOR'!$F:$F,\"<>0\""
        )
        subtotal = f'=ROUND(SUMIFS(\'07_LINE_CALCULATOR\'!$N:$N,{criteria}),I_ROUNDTICKETSUBTOTAL)'
        line_discount = f'=ROUND(SUMIFS(\'07_LINE_CALCULATOR\'!$Q:$Q,{criteria}),I_ROUNDTICKETDISCOUNT)'
        ticket_discount = f'=ROUND(SUMIFS(\'07_LINE_CALCULATOR\'!$R:$R,{criteria}),I_ROUNDTICKETDISCOUNT)'
        discount = f'=D{row_number}+E{row_number}'
        service_charge = f'=ROUND(SUMIFS(\'07_LINE_CALCULATOR\'!$T:$T,{criteria}),I_ROUNDTICKETSC)'
        vat = f'=ROUND(SUMIFS(\'07_LINE_CALCULATOR\'!$W:$W,{criteria}),I_ROUNDTICKETVAT)'
        total = f'=ROUND(SUMIFS(\'07_LINE_CALCULATOR\'!$X:$X,{criteria}),I_ROUNDTICKETTOTAL)'
        adjustment = f'=ROUND(I{row_number}-(C{row_number}-F{row_number}+G{row_number}+H{row_number}),I_ROUNDTICKETADJUST)'
        effective_sc = f'=IF(K{row_number}=TRUE,M{row_number},L{row_number})'
        paid = f'=O{row_number}+P{row_number}'
        refund = f'=MAX(0,Q{row_number}-I{row_number})'
        change = f'=-P{row_number}'
        rows.append((
            ticket_code, scenario, subtotal, line_discount, ticket_discount,
            discount, service_charge, vat, total, adjustment, use_target,
            Decimal(old_sc), Decimal(target_sc), effective_sc, Decimal(positive),
            Decimal(negative), paid, refund, change, notes,
        ))
    table = write_table(
        worksheet,
        5,
        headers,
        rows,
        editable_columns={11, 12, 13, 15, 16},
        calculated_columns={3, 4, 5, 6, 7, 8, 9, 10, 14, 17, 18, 19},
        reference_columns={1, 2, 20},
    )
    add_list_validation(worksheet, f"K{table.first_data_row}:K{table.last_data_row}", ("TRUE", "FALSE"), "TRUE dùng SC khu đích; FALSE giữ SC snapshot.")
    add_decimal_validation(worksheet, f"L{table.first_data_row}:M{table.last_data_row}", 0, 100, "Nhập phần trăm service charge.")
    add_decimal_validation(worksheet, f"O{table.first_data_row}:P{table.last_data_row}", -1000000000, 1000000000, "Tổng payment thành công; payment âm biểu diễn tiền đã giao lại.")
    format_vnd_columns(worksheet, (3, 4, 5, 6, 7, 8, 9, 10, 15, 16, 17, 18, 19), table.first_data_row, table.last_data_row)
    set_percentage_columns(worksheet, (12, 13, 14), table.first_data_row, table.last_data_row)
    worksheet.freeze_panes = "A6"
