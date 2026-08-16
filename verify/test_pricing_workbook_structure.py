import unittest

from openpyxl import Workbook

from scripts.pricing_workbook.catalog import SHEET_NAMES
from scripts.pricing_workbook.reference_sheets import (
    build_config_sheet,
    build_engine_sheet,
    build_formula_reference_sheet,
    build_guide_sheet,
    build_master_data_sheet,
    build_rounding_sheet,
)
from scripts.pricing_workbook.styles import Palette, add_list_validation, write_table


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


if __name__ == "__main__":
    unittest.main()
