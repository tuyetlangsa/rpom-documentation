import unittest
from decimal import Decimal

from scripts.pricing_workbook.calculator import (
    DEFAULT_ROUNDING,
    LineInputs,
    RollupLine,
    calculate_line,
    calculate_payments,
    normalize_menu_price,
    rollup_ticket,
    round_away,
)


class PricingRoundingTests(unittest.TestCase):
    def test_round_away_matches_backend_for_positive_midpoint(self):
        self.assertEqual(round_away(Decimal("1.5"), 0), Decimal("2"))

    def test_round_away_matches_backend_for_negative_midpoint(self):
        self.assertEqual(round_away(Decimal("-1.5"), 0), Decimal("-2"))


class MenuPriceNormalizationTests(unittest.TestCase):
    def test_vat_included_price_is_normalized_to_base_price(self):
        result = normalize_menu_price(
            raw_price=Decimal("108000"),
            vat_percent=Decimal("8"),
            is_vat_included=True,
            price_digits=2,
            display_digits=0,
        )

        self.assertEqual(result.base_price, Decimal("100000.00"))
        self.assertEqual(result.display_price, Decimal("108000"))

    def test_vat_excluded_price_is_grossed_up_for_menu_display(self):
        result = normalize_menu_price(
            raw_price=Decimal("100000"),
            vat_percent=Decimal("8"),
            is_vat_included=False,
            price_digits=2,
            display_digits=0,
        )

        self.assertEqual(result.base_price, Decimal("100000"))
        self.assertEqual(result.display_price, Decimal("108000"))


class LineCalculationTests(unittest.TestCase):
    def test_service_charge_uses_gross_and_item_vat_uses_post_discount_subtotal(self):
        result = calculate_line(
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

        self.assertEqual(result.line_subtotal, Decimal("220000.00"))
        self.assertEqual(result.line_discount_amount, Decimal("22000.00"))
        self.assertEqual(result.ticket_discount_amount, Decimal("0"))
        self.assertEqual(result.service_charge_amount, Decimal("11000.00"))
        self.assertEqual(result.vat_item_amount, Decimal("15840"))
        self.assertEqual(result.vat_sc_amount, Decimal("880"))
        self.assertEqual(result.vat_amount, Decimal("16720"))
        self.assertEqual(result.line_total, Decimal("225720"))

    def test_equal_competing_discounts_choose_line_discount(self):
        result = calculate_line(
            LineInputs(
                quantity=Decimal("1"),
                unit_price=Decimal("100000"),
                choice_price_per_unit=Decimal("0"),
                line_discount_percent=Decimal("10"),
                ticket_discount_percent=Decimal("10"),
                service_charge_percent=Decimal("0"),
                vat_percent=Decimal("0"),
                service_charge_vat_percent=Decimal("0"),
            ),
            DEFAULT_ROUNDING,
        )

        self.assertEqual(result.line_discount_amount, Decimal("10000.00"))
        self.assertEqual(result.ticket_discount_amount, Decimal("0"))

    def test_negative_quantity_preserves_signed_refund_amounts(self):
        result = calculate_line(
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

        self.assertEqual(result.line_subtotal, Decimal("-100000.00"))
        self.assertEqual(result.vat_item_amount, Decimal("-8000"))
        self.assertEqual(result.line_total, Decimal("-108000"))


class TicketRollupTests(unittest.TestCase):
    def test_rollup_excludes_cancelled_and_zero_quantity_lines(self):
        lines = [
            RollupLine(
                quantity=Decimal("1"),
                status="DONE",
                line_subtotal=Decimal("100000.00"),
                line_discount_amount=Decimal("10000.00"),
                ticket_discount_amount=Decimal("0"),
                service_charge_amount=Decimal("5000.00"),
                vat_amount=Decimal("7600"),
                line_total=Decimal("102600"),
            ),
            RollupLine(
                quantity=Decimal("1"),
                status="CANCELLED",
                line_subtotal=Decimal("999999.00"),
                line_discount_amount=Decimal("0"),
                ticket_discount_amount=Decimal("0"),
                service_charge_amount=Decimal("0"),
                vat_amount=Decimal("0"),
                line_total=Decimal("999999"),
            ),
            RollupLine(
                quantity=Decimal("0"),
                status="DONE",
                line_subtotal=Decimal("500000.00"),
                line_discount_amount=Decimal("0"),
                ticket_discount_amount=Decimal("0"),
                service_charge_amount=Decimal("0"),
                vat_amount=Decimal("0"),
                line_total=Decimal("500000"),
            ),
        ]

        result = rollup_ticket(lines, DEFAULT_ROUNDING)

        self.assertEqual(result.subtotal, Decimal("100000.00"))
        self.assertEqual(result.discount_amount, Decimal("10000.00"))
        self.assertEqual(result.service_charge_amount, Decimal("5000.00"))
        self.assertEqual(result.vat_amount, Decimal("7600"))
        self.assertEqual(result.total_amount, Decimal("102600"))
        self.assertEqual(result.rounding_adjustment, Decimal("0.00"))


class PaymentCalculationTests(unittest.TestCase):
    def test_underpayment_has_no_refund(self):
        result = calculate_payments(Decimal("100000"), [Decimal("80000")])
        self.assertEqual(result.paid_amount, Decimal("80000"))
        self.assertEqual(result.refund_amount, Decimal("0"))

    def test_exact_payment_has_no_refund(self):
        result = calculate_payments(Decimal("100000"), [Decimal("100000")])
        self.assertEqual(result.paid_amount, Decimal("100000"))
        self.assertEqual(result.refund_amount, Decimal("0"))

    def test_overpayment_exposes_refund(self):
        result = calculate_payments(Decimal("100000"), [Decimal("120000")])
        self.assertEqual(result.refund_amount, Decimal("20000"))

    def test_negative_successful_payment_is_handed_back_cash(self):
        result = calculate_payments(
            Decimal("100000"), [Decimal("120000"), Decimal("-20000")]
        )
        self.assertEqual(result.paid_amount, Decimal("100000"))
        self.assertEqual(result.refund_amount, Decimal("0"))
        self.assertEqual(result.change_amount, Decimal("20000"))


if __name__ == "__main__":
    unittest.main()
