import unittest

from scripts.pricing_workbook.catalog import (
    AREA_ROWS,
    CONFIG_ROWS,
    DISCOUNT_POLICY_ROWS,
    FORMULA_ROWS,
    ITEM_ROWS,
    REQUIRED_BEHAVIOR_TAGS,
    ROUNDING_ROWS,
    SHEET_NAMES,
    TEST_CASES,
)


class CatalogContractTests(unittest.TestCase):
    def test_sheet_order_is_exact(self):
        self.assertEqual(
            SHEET_NAMES,
            (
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
            ),
        )

    def test_rounding_contract_contains_all_backend_keys(self):
        self.assertEqual(
            dict(ROUNDING_ROWS),
            {
                "I_ROUNDPRICEDETAIL": 2,
                "I_ROUNDMENUDISPLAY": 0,
                "I_ROUNDLINESUBTOTAL": 2,
                "I_ROUNDLINEDISCOUNT": 2,
                "I_ROUNDLINESC": 2,
                "I_ROUNDLINEVATITEM": 0,
                "I_ROUNDLINEVATSC": 0,
                "I_ROUNDLINETOTAL": 0,
                "I_ROUNDTICKETSUBTOTAL": 2,
                "I_ROUNDTICKETDISCOUNT": 2,
                "I_ROUNDTICKETSC": 2,
                "I_ROUNDTICKETVAT": 0,
                "I_ROUNDTICKETTOTAL": 0,
                "I_ROUNDTICKETADJUST": 2,
            },
        )

    def test_real_seed_aligned_area_and_item_names_are_present(self):
        self.assertEqual(
            {row.name for row in AREA_ROWS},
            {"Sảnh chính", "Khu VIP", "Khu Sân Vườn", "Phòng Riêng"},
        )
        self.assertTrue(
            {
                "MC_PHO_057",
                "MC_COM_037",
                "KV_CHIEN_013",
                "DOUONG_NGOT_141",
                "DOUONG_NGOT_142",
                "CB_TRUA_VAN_PHONG",
            }
            <= {row.code for row in ITEM_ROWS}
        )

    def test_config_rows_distinguish_seeded_defaults_from_runtime_input(self):
        usage = {row.code: row.engine_usage for row in CONFIG_ROWS}
        self.assertEqual(
            usage["restaurant.vat_default_percent"],
            "SEEDED_NOT_READ_DIRECTLY",
        )
        self.assertEqual(
            usage["restaurant.service_charge_default_percent"],
            "SEEDED_NOT_READ_DIRECTLY",
        )
        self.assertEqual(
            usage["transfer.use_target_area_service_charge"], "RUNTIME_INPUT"
        )

    def test_discount_day_scope_uses_backend_csv_day_numbers(self):
        manual_policy = next(
            row for row in DISCOUNT_POLICY_ROWS if row.policy_code == "UUDAI_VIP5"
        )
        self.assertEqual(manual_policy.days_of_week, "1,2,3,4,5")


class CatalogCoverageTests(unittest.TestCase):
    def test_matrix_has_at_least_37_explicit_cases(self):
        self.assertGreaterEqual(len(TEST_CASES), 37)
        self.assertEqual(len({case.test_case_id for case in TEST_CASES}), len(TEST_CASES))

    def test_every_required_behavior_tag_is_covered(self):
        actual_tags = {tag for case in TEST_CASES for tag in case.tags}
        self.assertTrue(REQUIRED_BEHAVIOR_TAGS <= actual_tags)

    def test_every_matrix_formula_id_exists_in_formula_catalog(self):
        matrix_ids = {case.formula_id for case in TEST_CASES}
        reference_ids = {row.formula_id for row in FORMULA_ROWS}
        self.assertTrue(matrix_ids <= reference_ids)
        self.assertTrue(all(case.formula_id for case in TEST_CASES))

    def test_catalog_has_no_placeholder_names(self):
        all_text = " ".join(
            [row.name for row in AREA_ROWS]
            + [row.name for row in ITEM_ROWS]
            + [case.scenario for case in TEST_CASES]
        ).lower()
        self.assertNotIn("demo 1", all_text)
        self.assertNotIn("demo 2", all_text)
        self.assertNotIn("tbd", all_text)
        self.assertNotIn("todo", all_text)


if __name__ == "__main__":
    unittest.main()
