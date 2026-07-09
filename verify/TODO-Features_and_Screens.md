# TODO: Features_and_Screens.md Fixes

**Based on verification against source code (2026-07-04)**
**Source file:** `/Users/tuyetlangsa/CapstoneProject/docs/01-requirements/Features_and_Screens.md`

---

## Critical (Code collisions)

### TODO-1: FE-87 code collision
**File line:** Subsystem 1 (line 82) + Subsystem 2 Reservation / Customer Self-Order section (line 115)
**Problem:** FE-87 is assigned to both "Cancellation Reasons" (Implemented, Subsystem 1) and "Generate Customer Self-Order QR for an OPEN Ticket" (DEFERRED, Subsystem 2).
**Fix:** Reassign the DEFERRED feature to a new unique code (e.g., FE-94) or remove it entirely since it's DEFERRED and duplicates an existing Subsystem 7 code.

### TODO-2: FE-88 code collision
**File line:** Subsystem 1 (line 83) + Subsystem 7 (line 123)
**Problem:** FE-88 is assigned to both "Kitchen Stations" (Implemented, Subsystem 1) and "View menu for the Ticket's Area" (DEFERRED, Subsystem 7).
**Fix:** Reassign the DEFERRED Subsystem 7 item to a unique code (e.g. FE-95 or continue from FE-92).

### TODO-3: FE-93 code collision
**File line:** Subsystem 5 (lines 174 and 176)
**Problem:** FE-93 is assigned to both "Shift Report" (Implemented) and "AI proactive notifications" (DEFERRED).
**Fix:** The DEFERRED AI notification item needs a unique code (e.g. FE-94 or other unused code).

---

## Minor (Count/tally errors)

### TODO-4: Subsystem map — "17 NextERP windows" should be 18
**File line:** Subsystem Map, Subsystem 1 (line 15)
**Problem:** Count says 17 but the list contains 18 items. The 18 windows are: WinCounter, WinArea, WinAreaMenuCategory, WinTable, WinItem, WinUom, WinUomConversion, WinChoice, WinSetMenu, WinKitchenStation, WinPricing, WinDiscountPolicy, WinShift, WinCancellationReason, WinStock, WinStockMovement, WinStaffAccount, WinReports.
**Fix:** Change "17 NextERP windows" to "18 NextERP windows".

### TODO-5: SC-118 — report tabs list incomplete
**File line:** Part 2, SC-118 (line 254)
**Problem:** Lists only 8 report types but WinReports code has 9 tabs: Revenue, Detailed Revenue, Item Sales Detail, Revenue by Category, **Item Report**, Top Seller, Shift Report, Ingredient Consumption, Stock Alert. The "Item Report" tab (`ItemTab.tsx`, label "Mon hang") is not mentioned.
**Fix:** Add "Item Report" to the comma-separated list in the SC-118 description. Change "8 report types" language to "9 report types" if applicable.

### TODO-6: Subsystem 5 — Stock Alert and Ingredient Consumption duplicated
**File line:** Subsystem Map, Subsystem 5 (line 19)
**Problem:** "WinReports (9 report tabs) + Stock Alert + Ingredient Consumption" — but Stock Alert and Ingredient Consumption ARE tabs within WinReports. They should not be listed separately.
**Fix:** Change to something like "WinReports (9 report tabs including: Revenue, Detailed Revenue, Item Sales Detail, Revenue by Category, Item Report, Top Seller, Shift Report, Ingredient Consumption, Stock Alert)".

### TODO-7: Subsystem 2 — "3 FE layouts" should be 2
**File line:** Subsystem Map, Subsystem 2 (line 17)
**Problem:** "3 FE layouts (SharedTableLayout, OrderStaffLayout)" — only 2 layout names provided. The count "3" is inconsistent.
**Fix:** Either change "3" to "2" or if MainLayout/KitchenLayout is being counted, clarify which third layout is included.

---

## Cosmetic / Clarifications

### TODO-8: NC notes section formatting
**File line:** Subsystem 1 FE-18 description (line 70)
**Issue:** The note about printer management being partial is accurate but worth clarifying which API endpoints exist and which UI elements are missing. Currently says "No full printer management window in NextERP — API endpoints exist but UI is partial." This is correct but could list the missing UI elements.

### TODO-9: FE-15 / FE-16 partial status
**File lines:** Lines 67-68
**Issue:** Both marked "Partial" with explanation. This is accurate and well-documented. No change needed, just confirming.

---

## Legend

| Priority | Label | Count |
|---|---|---|
| HIGH | Critical (code collision, must fix) | 3 |
| MEDIUM | Count/tally error | 4 |
| LOW | Cosmetic / Optional | 2 |
| **TOTAL** | | **9** |
