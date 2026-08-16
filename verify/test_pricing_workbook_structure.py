import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile

from openpyxl import Workbook, load_workbook

from scripts.pricing_workbook.catalog import SHEET_NAMES
from scripts.pricing_workbook.calculation_sheets import (
    build_discount_policy_sheet,
    build_line_calculator_sheet,
    build_price_resolution_sheet,
    build_ticket_rollup_sheet,
)
from scripts.pricing_workbook.reference_sheets import (
    build_config_sheet,
    build_engine_sheet,
    build_formula_reference_sheet,
    build_guide_sheet,
    build_master_data_sheet,
    build_rounding_sheet,
)
from scripts.pricing_workbook.styles import Palette, add_list_validation, write_table
from scripts.pricing_workbook.test_matrix_sheet import build_test_matrix_sheet
from scripts.pricing_workbook.verify import verify_workbook
from scripts.pricing_workbook.workbook import save_workbook


class StyleHelpersTests(unittest.TestCase):
    def test_common_table_style_freezes_filters_and_marks_cell_roles(self):
        workbook = Workbook()
        worksheet = workbook.active
        worksheet.title = "TEST"

        table_range = write_table(
            worksheet,
            start_row=3,
            headers=("Input", "Calculated", "Reference"),
            rows=((1, 2, 3),),
            editable_columns={1},
            calculated_columns={2},
            reference_columns={3},
        )

        self.assertEqual(table_range.ref, "A3:C4")
        self.assertEqual(worksheet.freeze_panes, "A4")
        self.assertEqual(worksheet.auto_filter.ref, "A3:C4")
        self.assertEqual(worksheet["A4"].fill.fgColor.rgb, Palette.EDITABLE)
        self.assertEqual(worksheet["B4"].fill.fgColor.rgb, Palette.CALCULATED)
        self.assertEqual(worksheet["C4"].fill.fgColor.rgb, Palette.REFERENCE)

    def test_list_validation_is_attached_to_requested_range(self):
        workbook = Workbook()
        worksheet = workbook.active

        add_list_validation(worksheet, "A2:A10", ("TRUE", "FALSE"), "Chọn TRUE hoặc FALSE")

        validations = list(worksheet.data_validations.dataValidation)
        self.assertEqual(len(validations), 1)
        self.assertEqual(validations[0].formula1, '"TRUE,FALSE"')
        self.assertEqual(str(validations[0].sqref), "A2:A10")


def _new_approved_workbook():
    workbook = Workbook()
    workbook.remove(workbook.active)
    for sheet_name in SHEET_NAMES:
        workbook.create_sheet(sheet_name)
    return workbook


def _flatten_values(worksheet):
    return {
        str(cell.value)
        for row in worksheet.iter_rows()
        for cell in row
        if cell.value is not None
    }


class ReferenceSheetTests(unittest.TestCase):
    def setUp(self):
        self.workbook = _new_approved_workbook()
        build_guide_sheet(self.workbook, self.workbook["00_HUONG_DAN"])
        build_engine_sheet(self.workbook, self.workbook["01_PRICING_ENGINE"])
        build_config_sheet(self.workbook, self.workbook["02_CONFIG_VALUE"])
        build_rounding_sheet(self.workbook, self.workbook["03_ROUNDING_CONFIG"])
        build_master_data_sheet(self.workbook, self.workbook["04_MASTER_DATA"])
        build_formula_reference_sheet(
            self.workbook, self.workbook["10_FORMULA_REFERENCE"]
        )

    def test_engine_sheet_explains_pipeline_and_price_terms(self):
        values = _flatten_values(self.workbook["01_PRICING_ENGINE"])
        for required in (
            "Date + time + area",
            "RawPrice",
            "BasePrice",
            "DisplayPrice",
            "LineSubtotal",
            "LineTotal",
            "Ticket.TotalAmount",
        ):
            self.assertIn(required, values)
        service_charge_note = " ".join(values).lower()
        self.assertIn("service charge", service_charge_note)

    def test_config_sheet_marks_runtime_usage_correctly(self):
        worksheet = self.workbook["02_CONFIG_VALUE"]
        usage = {
            worksheet.cell(row, 1).value: worksheet.cell(row, 7).value
            for row in range(6, worksheet.max_row + 1)
        }
        self.assertEqual(
            usage["restaurant.vat_default_percent"],
            "SEEDED_NOT_READ_DIRECTLY",
        )
        self.assertEqual(
            usage["transfer.use_target_area_service_charge"], "RUNTIME_INPUT"
        )

    def test_rounding_sheet_has_14_editable_named_inputs(self):
        worksheet = self.workbook["03_ROUNDING_CONFIG"]
        keys = [worksheet.cell(row, 1).value for row in range(6, worksheet.max_row + 1)]
        self.assertEqual(len(keys), 14)
        self.assertIn("I_ROUNDLINETOTAL", self.workbook.defined_names)
        self.assertEqual(worksheet["C6"].fill.fgColor.rgb, Palette.EDITABLE)

    def test_master_sheet_contains_all_normalized_sections_and_real_names(self):
        values = _flatten_values(self.workbook["04_MASTER_DATA"])
        for section in (
            "AREAS",
            "ITEMS",
            "PRICE TABLES",
            "PRICE VARIANTS",
            "PRICE ENTRIES",
            "SET MENU CHOICES",
        ):
            self.assertIn(section, values)
        for area in ("Sảnh chính", "Khu VIP", "Khu Sân Vườn", "Phòng Riêng"):
            self.assertIn(area, values)
        self.assertIn("Set cơm trưa văn phòng", values)

    def test_master_sheet_has_one_filterable_excel_table_per_normalized_section(self):
        worksheet = self.workbook["04_MASTER_DATA"]
        self.assertEqual(
            set(worksheet.tables),
            {
                "tblPricingAreas",
                "tblPricingItems",
                "tblPriceTables",
                "tblPriceVariants",
                "tblPriceEntries",
                "tblSetMenuChoices",
            },
        )

    def test_formula_reference_defines_every_catalog_formula(self):
        worksheet = self.workbook["10_FORMULA_REFERENCE"]
        values = _flatten_values(worksheet)
        self.assertIn("PN_BASE_INCLUDED", values)
        self.assertIn("DISCOUNT_WINNER", values)
        self.assertIn("TICKET_ADJUSTMENT", values)
        self.assertIn("PAYMENT_CHANGE", values)

    def test_each_reference_sheet_has_internal_navigation(self):
        for name in (
            "00_HUONG_DAN",
            "01_PRICING_ENGINE",
            "02_CONFIG_VALUE",
            "03_ROUNDING_CONFIG",
            "04_MASTER_DATA",
            "10_FORMULA_REFERENCE",
        ):
            worksheet = self.workbook[name]
            self.assertEqual(worksheet["A3"].hyperlink.target, "#'00_HUONG_DAN'!A1")


def _formulas(worksheet):
    return [
        cell.value
        for row in worksheet.iter_rows()
        for cell in row
        if isinstance(cell.value, str) and cell.value.startswith("=")
    ]


class CalculationSheetTests(unittest.TestCase):
    def setUp(self):
        self.workbook = _new_approved_workbook()
        build_rounding_sheet(self.workbook, self.workbook["03_ROUNDING_CONFIG"])
        build_price_resolution_sheet(
            self.workbook, self.workbook["05_PRICE_RESOLUTION"]
        )
        build_discount_policy_sheet(
            self.workbook, self.workbook["06_DISCOUNT_POLICY"]
        )

    def test_price_resolution_exposes_real_variants_and_intermediate_matches(self):
        worksheet = self.workbook["05_PRICE_RESOLUTION"]
        values = _flatten_values(worksheet)
        for variant in (
            "PV-NIEM-YET",
            "PV-VIP-UUDAI",
            "PV-GIO-TRUA",
            "PV-CUOI-TUAN",
            "PV-CUOI-TUAN-MOI",
        ):
            self.assertIn(variant, values)
        for helper in (
            "DateMatch",
            "TimeMatch",
            "DayMatch",
            "AreaMatch",
            "Specificity",
            "CreatedRank",
            "IsWinner",
            "ResolutionStatus",
        ):
            self.assertIn(helper, values)

    def test_price_resolution_formulas_cover_boundaries_ranking_and_vat(self):
        formulas = "\n".join(_formulas(self.workbook["05_PRICE_RESOLUTION"]))
        self.assertIn("WEEKDAY", formulas)
        self.assertIn("COUNTIFS", formulas)
        self.assertIn("<", formulas)
        self.assertIn("I_ROUNDPRICEDETAIL", formulas)
        self.assertIn("I_ROUNDMENUDISPLAY", formulas)
        self.assertIn("MISSING PRICE ENTRY", formulas)

    def test_discount_sheet_has_all_supported_condition_apply_combinations(self):
        worksheet = self.workbook["06_DISCOUNT_POLICY"]
        values = _flatten_values(worksheet)
        for value in (
            "TICKET_THRESHOLD",
            "QUANTITY_ITEM",
            "PERCENT",
            "FIXED",
            "GIAM10",
            "GIAM100",
            "UUDAI_VIP5",
        ):
            self.assertIn(value, values)

    def test_discount_formulas_cap_fixed_percent_and_choose_highest_numeric_value(self):
        formulas = "\n".join(_formulas(self.workbook["06_DISCOUNT_POLICY"]))
        self.assertIn("MIN(100", formulas)
        self.assertIn("MAXIFS", formulas)
        self.assertIn("DaysOfWeek", _flatten_values(self.workbook["06_DISCOUNT_POLICY"]))
        self.assertIn("AreaMatch", _flatten_values(self.workbook["06_DISCOUNT_POLICY"]))


class LineAndRollupTests(unittest.TestCase):
    def setUp(self):
        self.workbook = _new_approved_workbook()
        build_rounding_sheet(self.workbook, self.workbook["03_ROUNDING_CONFIG"])
        build_config_sheet(self.workbook, self.workbook["02_CONFIG_VALUE"])
        build_line_calculator_sheet(
            self.workbook, self.workbook["07_LINE_CALCULATOR"]
        )
        build_ticket_rollup_sheet(
            self.workbook, self.workbook["08_TICKET_ROLLUP"]
        )

    def test_line_sheet_keeps_all_backend_intermediate_values_visible(self):
        values = _flatten_values(self.workbook["07_LINE_CALCULATOR"])
        for header in (
            "LineSubtotal",
            "LineDiscountRaw",
            "TicketDiscountRaw",
            "LineDiscountAmount",
            "TicketDiscountAmount",
            "TotalDiscountAmount",
            "ServiceChargeAmount",
            "VatItemAmount",
            "VatScAmount",
            "VatAmount",
            "LineTotal",
        ):
            self.assertIn(header, values)

    def test_line_formulas_follow_backend_order_and_all_rounding_keys(self):
        formulas = "\n".join(_formulas(self.workbook["07_LINE_CALCULATOR"]))
        for fragment in (
            "I_ROUNDLINESUBTOTAL",
            "ABS(",
            ">=ABS(",
            "I_ROUNDLINEDISCOUNT",
            "I_ROUNDLINESC",
            "I_ROUNDLINEVATITEM",
            "I_ROUNDLINEVATSC",
            "I_ROUNDLINETOTAL",
        ):
            self.assertIn(fragment, formulas)

    def test_line_sheet_contains_refund_mixed_vat_cancelled_and_zero_cases(self):
        values = _flatten_values(self.workbook["07_LINE_CALCULATOR"])
        for value in (
            "REFUND-DONE",
            "MIXED-VAT-8",
            "MIXED-VAT-10",
            "CANCELLED",
            "ZERO-QUANTITY",
            "ROUNDING-NEGATIVE-1",
            "ROUNDING-NEGATIVE-2",
        ):
            self.assertIn(value, values)

    def test_ticket_rollup_excludes_cancelled_zero_and_uses_all_ticket_rounding_keys(self):
        formulas = "\n".join(_formulas(self.workbook["08_TICKET_ROLLUP"]))
        for fragment in (
            "<>CANCELLED",
            "<>0",
            "I_ROUNDTICKETSUBTOTAL",
            "I_ROUNDTICKETDISCOUNT",
            "I_ROUNDTICKETSC",
            "I_ROUNDTICKETVAT",
            "I_ROUNDTICKETTOTAL",
            "I_ROUNDTICKETADJUST",
        ):
            self.assertIn(fragment, formulas)

    def test_transfer_and_payment_formulas_match_runtime_rules(self):
        formulas = "\n".join(_formulas(self.workbook["08_TICKET_ROLLUP"]))
        self.assertIn("MAX(0", formulas)
        self.assertIn("-P", formulas)
        values = _flatten_values(self.workbook["08_TICKET_ROLLUP"])
        for value in (
            "TRANSFER-TARGET-AREA-SC",
            "TRANSFER-RETAIN-TICKET-SC",
            "UNDERPAYMENT",
            "EXACT-PAYMENT",
            "OVERPAYMENT",
            "HANDED-BACK-CASH",
        ):
            self.assertIn(value, values)


class TestMatrixTests(unittest.TestCase):
    def setUp(self):
        self.workbook = _new_approved_workbook()
        build_formula_reference_sheet(
            self.workbook, self.workbook["10_FORMULA_REFERENCE"]
        )
        build_test_matrix_sheet(self.workbook, self.workbook["09_TEST_MATRIX"])
        self.worksheet = self.workbook["09_TEST_MATRIX"]

    def test_matrix_has_exact_columns_and_all_50_catalog_cases(self):
        headers = [self.worksheet.cell(5, column).value for column in range(1, 12)]
        self.assertEqual(
            headers,
            [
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
            ],
        )
        self.assertEqual(self.worksheet.max_row - 5, 50)

    def test_blank_actual_is_not_checked_and_zero_is_a_real_value(self):
        self.assertEqual(
            self.worksheet["I6"].value,
            '=IF(F6="","NOT CHECKED",IF(ABS(F6-E6)<=G6,"PASS","FAIL"))',
        )
        self.assertEqual(self.worksheet["H6"].value, '=IF(F6="","",F6-E6)')
        self.assertEqual(self.worksheet["F6"].fill.fgColor.rgb, Palette.EDITABLE)

    def test_matrix_has_three_status_conditional_format_rules(self):
        rules = list(self.worksheet.conditional_formatting)
        self.assertEqual(len(rules), 1)
        rule_bucket = self.worksheet.conditional_formatting[rules[0]]
        self.assertEqual(len(rule_bucket), 3)

    def test_every_formula_id_is_present_in_reference_sheet(self):
        matrix_ids = {
            self.worksheet.cell(row, 10).value
            for row in range(6, self.worksheet.max_row + 1)
        }
        reference_values = _flatten_values(self.workbook["10_FORMULA_REFERENCE"])
        self.assertTrue(matrix_ids <= reference_values)

    def test_representative_expected_values_link_to_calculation_sheets(self):
        expected_by_case = {
            self.worksheet.cell(row, 1).value: self.worksheet.cell(row, 5).value
            for row in range(6, self.worksheet.max_row + 1)
        }
        self.assertEqual(expected_by_case["TC-037"], "='07_LINE_CALCULATOR'!X12")
        self.assertEqual(expected_by_case["TC-040"], "='08_TICKET_ROLLUP'!I7")
        self.assertEqual(expected_by_case["TC-047"], "='08_TICKET_ROLLUP'!S15")


class WorkbookArtifactTests(unittest.TestCase):
    def setUp(self):
        self.temp_directory = TemporaryDirectory()
        self.addCleanup(self.temp_directory.cleanup)
        self.path = Path(self.temp_directory.name) / "pricing.xlsx"
        save_workbook(self.path)
        self.workbook = load_workbook(self.path, data_only=False)

    def test_artifact_has_exact_sheet_order_and_recalculation_flags(self):
        self.assertEqual(tuple(self.workbook.sheetnames), SHEET_NAMES)
        self.assertEqual(self.workbook.calculation.calcMode, "auto")
        self.assertTrue(self.workbook.calculation.fullCalcOnLoad)
        self.assertTrue(self.workbook.calculation.forceFullCalc)

    def test_artifact_contains_no_external_links_connections_or_macros(self):
        self.assertFalse(self.workbook._external_links)
        with ZipFile(self.path) as archive:
            names = set(archive.namelist())
        self.assertFalse(any(name.startswith("xl/externalLinks/") for name in names))
        self.assertNotIn("xl/connections.xml", names)
        self.assertNotIn("xl/vbaProject.bin", names)

    def test_artifact_has_formulas_internal_navigation_and_formula_id_coverage(self):
        formulas = [
            cell.value
            for worksheet in self.workbook.worksheets
            for row in worksheet.iter_rows()
            for cell in row
            if isinstance(cell.value, str) and cell.value.startswith("=")
        ]
        self.assertGreater(len(formulas), 100)
        for worksheet in self.workbook.worksheets:
            self.assertEqual(worksheet["A3"].hyperlink.target, "#'00_HUONG_DAN'!A1")
        matrix_ids = {
            self.workbook["09_TEST_MATRIX"].cell(row, 10).value
            for row in range(6, self.workbook["09_TEST_MATRIX"].max_row + 1)
        }
        reference_ids = {
            self.workbook["10_FORMULA_REFERENCE"].cell(row, 1).value
            for row in range(6, self.workbook["10_FORMULA_REFERENCE"].max_row + 1)
        }
        self.assertTrue(matrix_ids <= reference_ids)

    def test_artifact_has_required_validation_and_conditional_formatting(self):
        required_validation_sheets = (
            "02_CONFIG_VALUE",
            "03_ROUNDING_CONFIG",
            "04_MASTER_DATA",
            "05_PRICE_RESOLUTION",
            "06_DISCOUNT_POLICY",
            "07_LINE_CALCULATOR",
            "08_TICKET_ROLLUP",
            "09_TEST_MATRIX",
        )
        for sheet_name in required_validation_sheets:
            count = len(
                self.workbook[sheet_name].data_validations.dataValidation
            )
            self.assertGreater(count, 0, sheet_name)
        self.assertGreater(
            len(list(self.workbook["09_TEST_MATRIX"].conditional_formatting)), 0
        )

    def test_verifier_reports_structural_and_independent_oracle_evidence(self):
        report = verify_workbook(self.path)
        self.assertEqual(report.sheet_count, 11)
        self.assertEqual(report.rounding_key_count, 14)
        self.assertEqual(report.test_case_count, 50)
        self.assertGreater(report.formula_count, 100)
        self.assertEqual(report.external_relationship_count, 0)
        self.assertGreaterEqual(report.oracle_assertion_count, 12)

if __name__ == "__main__":
    unittest.main()
