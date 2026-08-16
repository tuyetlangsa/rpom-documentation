import unittest

from openpyxl import Workbook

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


if __name__ == "__main__":
    unittest.main()
