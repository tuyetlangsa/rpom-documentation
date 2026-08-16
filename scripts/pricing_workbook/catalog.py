"""Deterministic business data and verification cases for the workbook."""

from __future__ import annotations

from dataclasses import dataclass
from datetime import date, datetime, time
from decimal import Decimal


SHEET_NAMES = (
    "00_HUONG_DAN",
    "01_PRICING_ENGINE",
    "02_CONFIG_VALUE",
    "03_ROUNDING_CONFIG",
    "04_MASTER_DATA",
    "05_PRICE_RESOLUTION",
    "06_DISCOUNT_POLICY",
    "07_LINE_CALCULATOR",
    "08_TICKET_ROLLUP",
    "09_TEST_MATRIX",
    "10_FORMULA_REFERENCE",
)

ROUNDING_ROWS = (
    ("I_ROUNDPRICEDETAIL", 2),
    ("I_ROUNDMENUDISPLAY", 0),
    ("I_ROUNDLINESUBTOTAL", 2),
    ("I_ROUNDLINEDISCOUNT", 2),
    ("I_ROUNDLINESC", 2),
    ("I_ROUNDLINEVATITEM", 0),
    ("I_ROUNDLINEVATSC", 0),
    ("I_ROUNDLINETOTAL", 0),
    ("I_ROUNDTICKETSUBTOTAL", 2),
    ("I_ROUNDTICKETDISCOUNT", 2),
    ("I_ROUNDTICKETSC", 2),
    ("I_ROUNDTICKETVAT", 0),
    ("I_ROUNDTICKETTOTAL", 0),
    ("I_ROUNDTICKETADJUST", 2),
)


@dataclass(frozen=True)
class ConfigRow:
    code: str
    default_value: str
    editable_value: str
    value_type: str
    group: str
    description: str
    engine_usage: str
    effective_source: str
    backend_reference: str


@dataclass(frozen=True)
class AreaRow:
    code: str
    name: str
    service_charge_percent: Decimal
    service_charge_vat_percent: Decimal
    source_kind: str


@dataclass(frozen=True)
class ItemRow:
    code: str
    name: str
    vat_percent: Decimal
    is_set_menu: bool
    source_kind: str


@dataclass(frozen=True)
class PriceTableRow:
    code: str
    name: str
    begin_date: date
    end_date: date | None
    is_active: bool
    source_kind: str


@dataclass(frozen=True)
class VariantRow:
    code: str
    name: str
    price_table_code: str
    area_code: str | None
    applies_to_all_areas: bool
    day_mask: int | None
    begin_time: time | None
    end_time: time | None
    created_at: datetime
    source_kind: str


@dataclass(frozen=True)
class PriceEntryRow:
    variant_code: str
    item_code: str
    raw_price: Decimal
    is_vat_included: bool
    source_kind: str


@dataclass(frozen=True)
class SetMenuChoiceRow:
    set_menu_code: str
    set_menu_name: str
    category_name: str
    choice_item_code: str
    choice_item_name: str
    extra_price: Decimal
    min_select: int
    max_select: int
    source_kind: str


@dataclass(frozen=True)
class DiscountPolicyRow:
    policy_code: str
    policy_name: str
    is_auto_apply: bool
    condition_code: str
    condition_type: str
    apply_type: str
    discount_value: Decimal
    threshold_amount: Decimal | None
    item_code: str | None
    minimum_quantity: Decimal | None
    area_code: str | None
    days_of_week: str | None
    display_order: int
    source_kind: str


@dataclass(frozen=True)
class FormulaRow:
    formula_id: str
    business_name: str
    expression: str
    calculation_order: int
    rounding_key: str
    backend_reference: str
    notes: str


@dataclass(frozen=True)
class TestCase:
    test_case_id: str
    group: str
    scenario: str
    field: str
    expected: Decimal
    tolerance: Decimal
    formula_id: str
    backend_reference: str
    tags: tuple[str, ...]


CONFIG_ROWS = (
    ConfigRow(
        "restaurant.vat_default_percent",
        "10.00",
        "10.00",
        "Number",
        "RestaurantProfile",
        "VAT mặc định được seed nhưng pricing hiện tại lấy VAT theo từng Item.",
        "SEEDED_NOT_READ_DIRECTLY",
        "Item.VatPercent",
        "ConfigValueSeeder; PricingCalculator.Compute",
    ),
    ConfigRow(
        "restaurant.service_charge_default_percent",
        "5.00",
        "5.00",
        "Number",
        "RestaurantProfile",
        "Phí phục vụ mặc định được seed nhưng pricing hiện tại lấy theo Area.",
        "SEEDED_NOT_READ_DIRECTLY",
        "Area.ServiceChargePercent + Area.ServiceChargeVatPercent",
        "ConfigValueSeeder; TicketRecomputeService.RecomputeAsync",
    ),
    ConfigRow(
        "transfer.use_target_area_service_charge",
        "true",
        "true",
        "Bool",
        "Transfer",
        "TRUE dùng phí phục vụ khu đích; FALSE giữ snapshot phí của phiếu.",
        "RUNTIME_INPUT",
        "ConfigValue",
        "TransferTable.Handle",
    ),
)

AREA_ROWS = (
    AreaRow("AREA-SANH-CHINH", "Sảnh chính", Decimal("0"), Decimal("0"), "PRESENTATION_SEED"),
    AreaRow("AREA-VIP", "Khu VIP", Decimal("5"), Decimal("8"), "PRESENTATION_SEED"),
    AreaRow("AREA-SAN-VUON", "Khu Sân Vườn", Decimal("0"), Decimal("0"), "PRESENTATION_SEED"),
    AreaRow("AREA-PHONG-RIENG", "Phòng Riêng", Decimal("10"), Decimal("8"), "PRESENTATION_SEED"),
)

ITEM_ROWS = (
    ItemRow("MC_PHO_057", "Phở bò tái", Decimal("8"), False, "PRESENTATION_SEED"),
    ItemRow("MC_COM_037", "Cơm gà xối mỡ", Decimal("8"), False, "PRESENTATION_SEED"),
    ItemRow("KV_CHIEN_013", "Chả giò rế", Decimal("8"), False, "PRESENTATION_SEED"),
    ItemRow("DOUONG_NGOT_141", "Coca-Cola lon", Decimal("10"), False, "PRESENTATION_SEED"),
    ItemRow("DOUONG_NGOT_142", "Pepsi lon", Decimal("10"), False, "PRESENTATION_SEED"),
    ItemRow("CB_TRUA_VAN_PHONG", "Set cơm trưa văn phòng", Decimal("8"), True, "PRESENTATION_SEED"),
    ItemRow("MATH_VAT0", "Nước tinh khiết kiểm chứng VAT 0%", Decimal("0"), False, "MATHEMATICAL_TEST"),
)

PRICE_TABLE_ROWS = (
    PriceTableRow(
        "PT-NIEM-YET",
        "Bảng giá niêm yết nhà hàng",
        date(2026, 1, 1),
        None,
        True,
        "PRESENTATION_SEED",
    ),
    PriceTableRow(
        "PT-KIEM-CHUNG-2026",
        "Bảng giá kiểm chứng công thức 2026",
        date(2026, 7, 1),
        date(2026, 7, 31),
        True,
        "MATHEMATICAL_TEST",
    ),
)

VARIANT_ROWS = (
    VariantRow(
        "PV-NIEM-YET",
        "Giá niêm yết",
        "PT-NIEM-YET",
        None,
        True,
        None,
        None,
        None,
        datetime(2026, 1, 1, 0, 0),
        "PRESENTATION_SEED",
    ),
    VariantRow(
        "PV-VIP-UUDAI",
        "Giá ưu đãi khu VIP",
        "PT-KIEM-CHUNG-2026",
        "AREA-VIP",
        False,
        None,
        None,
        None,
        datetime(2026, 7, 1, 8, 0),
        "LIVE_FLOW_INPUT",
    ),
    VariantRow(
        "PV-GIO-TRUA",
        "Giá giờ trưa trong tuần",
        "PT-KIEM-CHUNG-2026",
        None,
        True,
        31,
        time(11, 0),
        time(14, 0),
        datetime(2026, 7, 2, 8, 0),
        "MATHEMATICAL_TEST",
    ),
    VariantRow(
        "PV-CUOI-TUAN",
        "Giá cuối tuần khu VIP",
        "PT-KIEM-CHUNG-2026",
        "AREA-VIP",
        False,
        96,
        time(10, 0),
        time(22, 0),
        datetime(2026, 7, 3, 8, 0),
        "MATHEMATICAL_TEST",
    ),
    VariantRow(
        "PV-CUOI-TUAN-MOI",
        "Giá cuối tuần khu VIP cập nhật",
        "PT-KIEM-CHUNG-2026",
        "AREA-VIP",
        False,
        96,
        time(10, 0),
        time(22, 0),
        datetime(2026, 7, 4, 8, 0),
        "MATHEMATICAL_TEST",
    ),
)

PRICE_ENTRY_ROWS = (
    PriceEntryRow("PV-NIEM-YET", "MC_PHO_057", Decimal("79000"), False, "PRESENTATION_SEED"),
    PriceEntryRow("PV-NIEM-YET", "MC_COM_037", Decimal("79000"), False, "PRESENTATION_SEED"),
    PriceEntryRow("PV-NIEM-YET", "KV_CHIEN_013", Decimal("69000"), False, "PRESENTATION_SEED"),
    PriceEntryRow("PV-NIEM-YET", "DOUONG_NGOT_141", Decimal("20000"), False, "PRESENTATION_SEED"),
    PriceEntryRow("PV-NIEM-YET", "DOUONG_NGOT_142", Decimal("20000"), False, "PRESENTATION_SEED"),
    PriceEntryRow("PV-NIEM-YET", "CB_TRUA_VAN_PHONG", Decimal("149000"), False, "PRESENTATION_SEED"),
    PriceEntryRow("PV-VIP-UUDAI", "CB_TRUA_VAN_PHONG", Decimal("139000"), False, "LIVE_FLOW_INPUT"),
    PriceEntryRow("PV-GIO-TRUA", "CB_TRUA_VAN_PHONG", Decimal("135000"), False, "MATHEMATICAL_TEST"),
    PriceEntryRow("PV-CUOI-TUAN", "CB_TRUA_VAN_PHONG", Decimal("155000"), False, "MATHEMATICAL_TEST"),
    PriceEntryRow("PV-CUOI-TUAN-MOI", "CB_TRUA_VAN_PHONG", Decimal("159000"), False, "MATHEMATICAL_TEST"),
    PriceEntryRow("PV-GIO-TRUA", "MC_PHO_057", Decimal("108000"), True, "MATHEMATICAL_TEST"),
)

SET_MENU_CHOICE_ROWS = (
    SetMenuChoiceRow(
        "CB_TRUA_VAN_PHONG",
        "Set cơm trưa văn phòng",
        "Chọn nước dùng kèm",
        "DOUONG_NGOT_141",
        "Coca-Cola lon",
        Decimal("0"),
        1,
        1,
        "LIVE_FLOW_INPUT",
    ),
    SetMenuChoiceRow(
        "CB_TRUA_VAN_PHONG",
        "Set cơm trưa văn phòng",
        "Chọn nước dùng kèm",
        "DOUONG_NGOT_142",
        "Pepsi lon",
        Decimal("5000"),
        1,
        1,
        "LIVE_FLOW_INPUT",
    ),
)

DISCOUNT_POLICY_ROWS = (
    DiscountPolicyRow("GIAM10", "Giảm giá theo giá trị hóa đơn", True, "GIAM10-200", "TICKET_THRESHOLD", "PERCENT", Decimal("10"), Decimal("200000"), None, None, None, None, 1, "PRESENTATION_SEED"),
    DiscountPolicyRow("GIAM10", "Giảm giá theo giá trị hóa đơn", True, "GIAM10-500", "TICKET_THRESHOLD", "PERCENT", Decimal("15"), Decimal("500000"), None, None, None, None, 2, "PRESENTATION_SEED"),
    DiscountPolicyRow("GIAM100", "Giảm 100.000đ cho hóa đơn từ 1 triệu", True, "GIAM100-1000", "TICKET_THRESHOLD", "FIXED", Decimal("100000"), Decimal("1000000"), None, None, None, None, 1, "PRESENTATION_SEED"),
    DiscountPolicyRow("UUDAI_VIP5", "Ưu đãi 50.000đ cho set cơm VIP", False, "VIP5-SET-2", "QUANTITY_ITEM", "FIXED", Decimal("50000"), None, "CB_TRUA_VAN_PHONG", Decimal("2"), "AREA-VIP", "1,2,3,4,5", 1, "LIVE_FLOW_INPUT"),
    DiscountPolicyRow("MATH-QTY-PCT", "Ưu đãi 20% khi mua ba phần phở", False, "MATH-QTY-PCT-3", "QUANTITY_ITEM", "PERCENT", Decimal("20"), None, "MC_PHO_057", Decimal("3"), None, None, 1, "MATHEMATICAL_TEST"),
)

FORMULA_ROWS = (
    FormulaRow("PR_ACTIVE_TABLE", "Bảng giá hiệu lực", "IsActive AND BeginDate <= date AND (EndDate blank OR date <= EndDate)", 1, "—", "MenuPriceResolver.ResolveAsync", "EndDate được tính bao gồm."),
    FormulaRow("PR_VARIANT_MATCH", "Variant phù hợp", "DateMatch AND TimeMatch AND DayMatch AND AreaMatch", 2, "—", "MenuPriceResolver.ResolveAsync", "EndTime dùng biên loại trừ."),
    FormulaRow("PR_VARIANT_SPECIFICITY", "Độ đặc hiệu variant", "AreaSpecified + DaySpecified + TimeSpecified", 3, "—", "MenuPriceResolver.ResolveAsync", "Giá trị từ 0 đến 3."),
    FormulaRow("PR_WINNER", "Variant thắng", "MAX(Specificity), sau đó MAX(CreatedAt)", 4, "—", "MenuPriceResolver.ResolveAsync", "Áp dụng riêng cho từng item."),
    FormulaRow("PR_PRICE_ENTRY", "Dòng giá đã resolve", "PriceEntry của winning variant và item", 5, "—", "MenuPriceResolver.ResolveAsync", "Thiếu entry tạo trạng thái cảnh báo."),
    FormulaRow("PN_BASE_INCLUDED", "Base price khi giá gồm VAT", "ROUND(RawPrice/(1+VAT/100), price digits)", 6, "I_ROUNDPRICEDETAIL", "MenuPricing.Compute", "DisplayPrice giữ nguyên RawPrice."),
    FormulaRow("PN_DISPLAY_INCLUDED", "Display price khi giá gồm VAT", "RawPrice", 7, "—", "MenuPricing.Compute", "Không cộng service charge."),
    FormulaRow("PN_BASE_EXCLUDED", "Base price khi giá chưa VAT", "RawPrice", 6, "—", "MenuPricing.Compute", "Dùng làm snapshot UnitPrice."),
    FormulaRow("PN_DISPLAY_EXCLUDED", "Display price khi giá chưa VAT", "ROUND(RawPrice*(1+VAT/100), display digits)", 7, "I_ROUNDMENUDISPLAY", "MenuPricing.Compute", "Không cộng service charge."),
    FormulaRow("CHOICE_SUM", "Giá lựa chọn mỗi đơn vị", "SUM(selected choice ExtraPrice)", 8, "—", "CartRecomputeService.RecomputeAsync", "Một hoặc nhiều lựa chọn."),
    FormulaRow("LINE_SUBTOTAL", "Thành tiền trước phí thuế", "ROUND(Qty*(UnitPrice+ChoicePricePerUnit), digits)", 9, "I_ROUNDLINESUBTOTAL", "PricingCalculator.Compute", "Giữ dấu âm cho dòng trả hàng."),
    FormulaRow("DISCOUNT_WINNER", "Một cấp giảm giá thắng", "ABS(LineRaw)>=ABS(TicketRaw) ? Line : Ticket", 10, "I_ROUNDLINEDISCOUNT", "PricingCalculator.Compute", "Bằng nhau thì line thắng."),
    FormulaRow("DISC_TICKET_PERCENT", "Giảm phần trăm theo phiếu", "Subtotal*Percent/100", 10, "I_ROUNDLINEDISCOUNT", "DiscountEvaluator.EvaluateAsync", "Áp dụng khi đạt ngưỡng."),
    FormulaRow("DISC_TICKET_FIXED", "Giảm cố định theo phiếu", "MIN(100, Fixed/TicketSubtotal*100)", 10, "I_ROUNDLINEDISCOUNT", "DiscountResolver.ResolveAsync", "Tái áp phần trăm khi recompute."),
    FormulaRow("DISC_ITEM_PERCENT", "Giảm phần trăm theo số lượng item", "MatchedSubtotal*Percent/100", 10, "I_ROUNDLINEDISCOUNT", "DiscountEvaluator.EvaluateAsync", "Net quantity phải lớn hơn 0."),
    FormulaRow("DISC_ITEM_FIXED", "Giảm cố định theo số lượng item", "MIN(100, Fixed/MatchedSubtotal*100)", 10, "I_ROUNDLINEDISCOUNT", "DiscountResolver.ResolveAsync", "Giới hạn 100%."),
    FormulaRow("DISC_FIXED_CAP", "Giới hạn giảm cố định", "MIN(100, DerivedPercent)", 10, "—", "DiscountResolver.ResolveAsync", "Không giảm vượt matched subtotal."),
    FormulaRow("DISC_ELIGIBILITY", "Điều kiện chính sách", "Threshold/quantity AND optional area/day", 10, "—", "DiscountEvaluator.EvaluateAsync", "Mismatch trả về không đủ điều kiện."),
    FormulaRow("DISC_CONDITION_WINNER", "Điều kiện giảm giá thắng", "MAX numeric DiscountValue among matches", 10, "—", "DiscountEvaluator.EvaluateAsync", "Đúng theo source hiện tại kể cả khác apply type."),
    FormulaRow("LINE_SERVICE_CHARGE", "Phí phục vụ dòng", "ROUND(LineSubtotal*SC%/100, digits)", 11, "I_ROUNDLINESC", "PricingCalculator.Compute", "Tính trên gross subtotal."),
    FormulaRow("LINE_VAT_ITEM", "VAT món", "ROUND((Subtotal-Discount)*VAT%/100, digits)", 12, "I_ROUNDLINEVATITEM", "PricingCalculator.Compute", "Tính sau giảm giá."),
    FormulaRow("LINE_VAT_SC", "VAT phí phục vụ", "ROUND(ServiceCharge*SCVAT%/100, digits)", 13, "I_ROUNDLINEVATSC", "PricingCalculator.Compute", "Tách khỏi VAT món."),
    FormulaRow("LINE_TOTAL", "Tổng dòng", "ROUND(Subtotal-Discount+SC+VAT, digits)", 14, "I_ROUNDLINETOTAL", "PricingCalculator.Compute", "Dòng refund giữ dấu âm."),
    FormulaRow("TICKET_ROLLUP", "Tổng hợp phiếu", "Rounded sums of eligible line snapshots", 15, "I_ROUNDTICKET*", "TicketRecomputeService.RecomputeAsync", "Bỏ CANCELLED và quantity=0."),
    FormulaRow("TICKET_ADJUSTMENT", "Chênh lệch làm tròn", "Total-(Subtotal-Discount+SC+VAT)", 16, "I_ROUNDTICKETADJUST", "TicketRecomputeService.RecomputeAsync", "Có thể khác 0 do làm tròn theo dòng."),
    FormulaRow("TRANSFER_SC", "Phí phục vụ khi chuyển bàn", "flag ? target area SC : ticket snapshot SC", 17, "—", "TransferTable.Handle", "ConfigValue này được đọc runtime."),
    FormulaRow("PAYMENT_PAID", "Đã thanh toán", "SUM(successful PaymentAmount)", 18, "—", "RefreshPaymentTotalsService.RefreshAsync", "Bao gồm payment âm thành công."),
    FormulaRow("PAYMENT_REFUND", "Số tiền hoàn", "MAX(0,PaidAmount-TotalAmount)", 19, "—", "RefreshPaymentTotalsService.RefreshAsync", "Underpayment không tạo refund."),
    FormulaRow("PAYMENT_CHANGE", "Tiền thối đã trả", "-SUM(successful negative PaymentAmount)", 20, "—", "RefreshPaymentTotalsService.RefreshAsync", "Payment âm biểu diễn tiền đã giao lại."),
    FormulaRow("ROUNDING_AWAY", "Làm tròn midpoint", "ROUND(value,digits)", 21, "RoundingConfig", "Money.Round", "Excel ROUND khớp AwayFromZero cả số âm."),
)

REQUIRED_BEHAVIOR_TAGS = frozenset(
    {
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
        "handed-back-cash", "positive-midpoint", "negative-midpoint",
    }
)


def _case(
    number: int,
    group: str,
    scenario: str,
    field: str,
    expected: str,
    formula_id: str,
    tag: str,
    tolerance: str = "0.01",
) -> TestCase:
    reference = next(
        row.backend_reference for row in FORMULA_ROWS if row.formula_id == formula_id
    )
    return TestCase(
        test_case_id=f"TC-{number:03d}",
        group=group,
        scenario=scenario,
        field=field,
        expected=Decimal(expected),
        tolerance=Decimal(tolerance),
        formula_id=formula_id,
        backend_reference=reference,
        tags=(tag,),
    )


TEST_CASES = (
    _case(1, "Price resolution", "Ngày 15/07 nằm trong bảng giá tháng 7", "ActiveMatch", "1", "PR_ACTIVE_TABLE", "effective-date"),
    _case(2, "Price resolution", "Giá niêm yết không có điều kiện", "ResolvedPrice", "79000", "PR_WINNER", "default-variant"),
    _case(3, "Price resolution", "Variant ưu đãi chỉ khớp Khu VIP", "AreaMatch", "1", "PR_VARIANT_MATCH", "area-variant"),
    _case(4, "Price resolution", "Variant giờ trưa khớp thứ Hai", "DayMatch", "1", "PR_VARIANT_MATCH", "day-variant"),
    _case(5, "Price resolution", "Variant giờ trưa khớp lúc 12:00", "TimeMatch", "1", "PR_VARIANT_MATCH", "time-variant"),
    _case(6, "Price resolution", "Variant mặc định có specificity 0", "Specificity", "0", "PR_VARIANT_SPECIFICITY", "specificity-0"),
    _case(7, "Price resolution", "Variant chỉ giới hạn khu có specificity 1", "Specificity", "1", "PR_VARIANT_SPECIFICITY", "specificity-1"),
    _case(8, "Price resolution", "Variant ngày và giờ có specificity 2", "Specificity", "2", "PR_VARIANT_SPECIFICITY", "specificity-2"),
    _case(9, "Price resolution", "Variant khu, ngày và giờ có specificity 3", "Specificity", "3", "PR_VARIANT_SPECIFICITY", "specificity-3"),
    _case(10, "Price resolution", "Variant specificity 3 thắng variant specificity thấp", "WinningSpecificity", "3", "PR_WINNER", "specificity-winner"),
    _case(11, "Price resolution", "Hai variant cùng specificity chọn CreatedAt mới hơn", "NewerWins", "1", "PR_WINNER", "created-at-tie-break"),
    _case(12, "Price resolution", "Đúng 14:00 không còn thuộc khung 11:00-14:00", "TimeMatch", "0", "PR_VARIANT_MATCH", "exclusive-end-time"),
    _case(13, "Price resolution", "Variant thắng nhưng không có PriceEntry cho món", "HasPriceEntry", "0", "PR_PRICE_ENTRY", "missing-price-entry"),
    _case(14, "Menu price", "Giá 108.000 đã gồm VAT 8%", "BasePrice", "100000", "PN_BASE_INCLUDED", "vat-included"),
    _case(15, "Menu price", "Giá 100.000 chưa VAT 8%", "DisplayPrice", "108000", "PN_DISPLAY_EXCLUDED", "vat-excluded"),
    _case(16, "VAT", "Món VAT 0% giữ nguyên giá", "DisplayPrice", "100000", "PN_DISPLAY_EXCLUDED", "vat-0"),
    _case(17, "VAT", "Món VAT 8% cộng đúng VAT", "DisplayPrice", "108000", "PN_DISPLAY_EXCLUDED", "vat-8"),
    _case(18, "VAT", "Đồ uống VAT 10% cộng đúng VAT", "DisplayPrice", "110000", "PN_DISPLAY_EXCLUDED", "vat-10"),
    _case(19, "Service charge", "Sảnh chính không có phí phục vụ", "ServiceChargeAmount", "0", "LINE_SERVICE_CHARGE", "no-service-charge"),
    _case(20, "Service charge", "Khu VIP tính 5% và VAT phí 8%", "VatScAmount", "400", "LINE_VAT_SC", "service-charge-vat"),
    _case(21, "Set menu", "Coca-Cola không cộng thêm giá", "ChoicePricePerUnit", "0", "CHOICE_SUM", "set-menu-no-extra"),
    _case(22, "Set menu", "Pepsi cộng thêm 5.000", "ChoicePricePerUnit", "5000", "CHOICE_SUM", "set-menu-one-extra"),
    _case(23, "Set menu", "Hai lựa chọn cộng tổng extra price", "ChoicePricePerUnit", "12000", "CHOICE_SUM", "set-menu-multiple-extra"),
    _case(24, "Discount", "Không có chính sách giảm giá", "TotalDiscountAmount", "0", "DISCOUNT_WINNER", "no-discount"),
    _case(25, "Discount", "Line 15% thắng ticket 10%", "LineDiscountAmount", "15000", "DISCOUNT_WINNER", "line-discount-wins"),
    _case(26, "Discount", "Ticket 15% thắng line 10%", "TicketDiscountAmount", "15000", "DISCOUNT_WINNER", "ticket-discount-wins"),
    _case(27, "Discount", "Line và ticket bằng nhau thì line thắng", "LineDiscountAmount", "10000", "DISCOUNT_WINNER", "discount-tie-line-wins"),
    _case(28, "Discount policy", "GIAM10 đạt ngưỡng 200.000", "DiscountAmount", "20000", "DISC_TICKET_PERCENT", "ticket-threshold-percent"),
    _case(29, "Discount policy", "GIAM100 đạt ngưỡng 1.000.000", "DiscountAmount", "100000", "DISC_TICKET_FIXED", "ticket-threshold-fixed"),
    _case(30, "Discount policy", "Mua ba phở được giảm 20%", "DiscountAmount", "47400", "DISC_ITEM_PERCENT", "quantity-item-percent"),
    _case(31, "Discount policy", "Mua hai set VIP giảm cố định 50.000", "DiscountAmount", "50000", "DISC_ITEM_FIXED", "quantity-item-fixed"),
    _case(32, "Discount policy", "Giảm cố định vượt subtotal bị cap", "EffectivePercent", "100", "DISC_FIXED_CAP", "fixed-cap-100"),
    _case(33, "Discount policy", "Ngày không thuộc day mask không đủ điều kiện", "Eligible", "0", "DISC_ELIGIBILITY", "day-mismatch"),
    _case(34, "Discount policy", "Khu không thuộc phạm vi không đủ điều kiện", "Eligible", "0", "DISC_ELIGIBILITY", "area-mismatch"),
    _case(35, "Discount policy", "Số lượng chưa đạt không đủ điều kiện", "Eligible", "0", "DISC_ELIGIBILITY", "quantity-mismatch"),
    _case(36, "Discount policy", "Nhiều điều kiện khớp chọn DiscountValue lớn nhất", "WinningDiscountValue", "100000", "DISC_CONDITION_WINNER", "highest-numeric-discount-value"),
    _case(37, "Refund", "Trả một món 100.000 VAT 8%", "LineTotal", "-108000", "LINE_TOTAL", "negative-refund"),
    _case(38, "Discount policy", "Net quantity bằng 0 không được giảm", "Eligible", "0", "DISC_ELIGIBILITY", "net-quantity-disables-discount"),
    _case(39, "Ticket rollup", "Bỏ dòng cancelled và quantity 0", "Subtotal", "100000", "TICKET_ROLLUP", "cancelled-zero-excluded"),
    _case(40, "Ticket rollup", "Phiếu gồm món VAT 8% và đồ uống VAT 10%", "TotalAmount", "107320", "TICKET_ROLLUP", "mixed-vat"),
    _case(41, "Transfer", "Chuyển sang Phòng Riêng dùng SC 10% khi flag TRUE", "ServiceChargeAmount", "10000", "TRANSFER_SC", "transfer-target-sc"),
    _case(42, "Transfer", "Giữ SC cũ 0% khi flag FALSE", "ServiceChargeAmount", "0", "TRANSFER_SC", "transfer-retain-sc"),
    _case(43, "Ticket rollup", "Làm tròn theo dòng tạo adjustment", "RoundingAdjustment", "-1", "TICKET_ADJUSTMENT", "rounding-adjustment"),
    _case(44, "Payment", "Thanh toán thiếu so với tổng phiếu", "RefundAmount", "0", "PAYMENT_REFUND", "underpayment"),
    _case(45, "Payment", "Thanh toán đúng tổng phiếu", "PaidAmount", "100000", "PAYMENT_PAID", "exact-payment"),
    _case(46, "Payment", "Thanh toán dư 20.000", "RefundAmount", "20000", "PAYMENT_REFUND", "overpayment"),
    _case(47, "Payment", "Payment âm ghi nhận tiền đã giao lại", "ChangeAmount", "20000", "PAYMENT_CHANGE", "handed-back-cash"),
    _case(48, "Rounding", "Midpoint dương làm tròn ra xa 0", "Rounded", "2", "ROUNDING_AWAY", "positive-midpoint", "0"),
    _case(49, "Rounding", "Midpoint âm làm tròn ra xa 0", "Rounded", "-2", "ROUNDING_AWAY", "negative-midpoint", "0"),
    _case(50, "Line calculation", "Subtotal gồm quantity và extra choice", "LineSubtotal", "308000", "LINE_SUBTOTAL", "set-menu-multiple-extra"),
)
