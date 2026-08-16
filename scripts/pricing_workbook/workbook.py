"""Top-level assembly and persistence for the offline pricing workbook."""

from __future__ import annotations

from pathlib import Path

from openpyxl import Workbook
from openpyxl.packaging.core import DocumentProperties

from .calculation_sheets import (
    build_discount_policy_sheet,
    build_line_calculator_sheet,
    build_price_resolution_sheet,
    build_ticket_rollup_sheet,
)
from .catalog import SHEET_NAMES
from .reference_sheets import (
    build_config_sheet,
    build_engine_sheet,
    build_formula_reference_sheet,
    build_guide_sheet,
    build_master_data_sheet,
    build_rounding_sheet,
)
from .test_matrix_sheet import build_test_matrix_sheet


def build_workbook() -> Workbook:
    workbook = Workbook()
    workbook.remove(workbook.active)
    for sheet_name in SHEET_NAMES:
        workbook.create_sheet(sheet_name)

    build_guide_sheet(workbook, workbook["00_HUONG_DAN"])
    build_engine_sheet(workbook, workbook["01_PRICING_ENGINE"])
    build_config_sheet(workbook, workbook["02_CONFIG_VALUE"])
    build_rounding_sheet(workbook, workbook["03_ROUNDING_CONFIG"])
    build_master_data_sheet(workbook, workbook["04_MASTER_DATA"])
    build_price_resolution_sheet(workbook, workbook["05_PRICE_RESOLUTION"])
    build_discount_policy_sheet(workbook, workbook["06_DISCOUNT_POLICY"])
    build_line_calculator_sheet(workbook, workbook["07_LINE_CALCULATOR"])
    build_ticket_rollup_sheet(workbook, workbook["08_TICKET_ROLLUP"])
    build_test_matrix_sheet(workbook, workbook["09_TEST_MATRIX"])
    build_formula_reference_sheet(workbook, workbook["10_FORMULA_REFERENCE"])

    workbook.calculation.calcMode = "auto"
    workbook.calculation.fullCalcOnLoad = True
    workbook.calculation.forceFullCalc = True
    workbook.calculation.calcId = 191029
    workbook.properties = DocumentProperties(
        title="RPOM Pricing Engine Offline Verification",
        subject="Pricing formula explanation and verification matrix",
        creator="RPOM Capstone Project",
        description="Self-contained offline workbook generated from the current RPOM pricing source contract.",
        keywords="RPOM, pricing, VAT, service charge, discount, rounding",
        category="Capstone defense",
    )
    workbook.active = 0
    return workbook


def save_workbook(output_path: Path) -> Path:
    path = Path(output_path).expanduser().resolve()
    path.parent.mkdir(parents=True, exist_ok=True)
    build_workbook().save(path)
    return path
