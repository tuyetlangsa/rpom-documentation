#!/usr/bin/env python3
"""Generate and verify the RPOM pricing workbook without external services."""

from __future__ import annotations

import argparse
from pathlib import Path

from pricing_workbook.verify import verify_workbook
from pricing_workbook.workbook import save_workbook


DOCS_ROOT = Path(__file__).resolve().parents[1]
DEFAULT_OUTPUT = DOCS_ROOT / "artifacts" / "RPOM_Pricing_Engine_Offline_Verification.xlsx"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--output",
        type=Path,
        default=DEFAULT_OUTPUT,
        help=f"Output .xlsx path (default: {DEFAULT_OUTPUT})",
    )
    args = parser.parse_args()
    output_path = save_workbook(args.output)
    report = verify_workbook(output_path)
    print(f"Workbook: {output_path}")
    print(
        "Verified: "
        f"{report.sheet_count} sheets, "
        f"{report.formula_count} formulas, "
        f"{report.test_case_count} cases, "
        f"{report.oracle_assertion_count} oracle assertions, "
        f"{report.external_relationship_count} external relationships"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
