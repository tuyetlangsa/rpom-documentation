# TODO — Business_Rules.md Corrections

**Generated**: 2026-07-04  
**Source**: `/Users/tuyetlangsa/CapstoneProject/docs/04-specs/Business_Rules.md`  
**Verification report**: `/Users/tuyetlangsa/CapstoneProject/docs/verify/Business_Rules-verify.md`

---

## Priority 1 — Fix Document Errors (Misleading Claims)

### 1. Fix BR-117 status
- **File**: Business_Rules.md line 101
- **Current**: "Not directly observed in code — deferred reporting feature"
- **Fix**: Change to `**Verified** — `CloseCashDrawer` handler computes `expected = entity.OpeningCash + cashNet` (line 131). Variance recorded but never blocks closure.`
- **Evidence**: `/Users/tuyetlangsa/CapstoneProject/Rpom-backend/src/Rpom.Application/CashDrawers/CloseCashDrawer/CloseCashDrawer.cs` line 131

### 2. Fix Reservation section (BR-226-235) — ALL 10 rules
- **File**: Business_Rules.md lines 405-416
- **Current**: All 10 marked "Not found in code" / "Not verified"
- **Fix**: Implemented code exists at:
  - `src/Rpom.Application/Reservation/CreateReservation/CreateReservation.cs` — BR-226, 227, 228, 229, 230
  - `src/Rpom.Application/Reservation/CancelReservation/CancelReservation.cs` — BR-230, 234
  - `src/Rpom.Application/Reservation/SeatReservation/SeatReservation.cs` — BR-230, 231, 232, 233
  - `src/Rpom.Application/Reservation/ReservationWindow.cs` — BR-228, 229, 231
- **Action**: Verify each rule against actual handler (at minimum BR-227, BR-229, BR-230, BR-232, BR-234 should be changed to **Verified**)

### 3. Fix Reporting section (BR-236-247)
- **File**: Business_Rules.md lines 424-437
- **Current**: Most marked "Not found in code — reporting module not yet built"
- **Fix**: The reporting module IS built. Handlers exist at:
  - `src/Rpom.Application/Reports/RevenueReport/`
  - `src/Rpom.Application/Reports/ShiftReport/`
  - `src/Rpom.Application/Reports/CategoryReport/`
  - `src/Rpom.Application/Reports/ItemReport/`
  - `src/Rpom.Application/Reports/IngredientConsumption/`
  - `src/Rpom.Application/Reports/TopSellerReport/`
  - `src/Rpom.Application/Reports/ItemSalesDetail/`
  - `src/Rpom.Application/Reports/DetailedRevenueReport/`
  - `src/Rpom.Application/Reports/StockAlertReport/`
- **Action**: Trace each BR-236..247 to specific report handler query logic. BR-236, BR-237, BR-238, BR-239 are at least partially verifiable.

---

## Priority 2 — Minor Fixes

### 4. Fix BR-208 status
- **File**: Business_Rules.md line 352
- **Current**: "Not verified — presumed from ApplyDiscountPolicy pattern"
- **Fix**: Change to **Verified** — `RemoveDiscount` handler exists at `src/Rpom.Application/Cashier/RemoveDiscount/RemoveDiscount.cs`
- Alternatively, add explicit verification note.

### 5. Fix Summary totals (lines 490-491)
- **File**: Business_Rules.md lines 490-491
- **Current**: "Rules verified by code enforcement: **146**" and "Rules from specification, not yet found in code: **34**"
- **Fix**: Update to reflect actual verified count (~180) and actual not-found count (~20-22). The 34 count is inflated by reservation (10 falsely claimed not-implemented) and reporting (~8 falsely claimed not-implemented).

### 6. Fix OpenCashDrawer source reference
- **File**: Business_Rules.md line 93 header ("Rules verified against OpenCashDrawer.cs...")
- **Current**: Path implies `Cashier/OpenCashDrawer/`
- **Fix**: Actual path is `CashDrawers/OpenCashDrawer/OpenCashDrawer.cs`

---

## Priority 3 — Additional Verification Needed

### 7. BR-169: Component uniqueness rule
- Document correctly hedged that this is "not explicitly verified." The SetMenuValidator aggregates qty by ItemId per ChoiceCategory, which allows the same component to be sent in multiple rows. If true uniqueness is a business requirement, the validator needs a check for duplicate ItemIds within the same ChoiceCategory.
- **Action**: Confirm with BA whether duplicate ItemIds should be rejected or aggregated.

### 8. BR-119: Close authorization scope
- Document says "Only the opener or a manager may close." The `CloseCashDrawer` handler doesn't check opener vs manager explicitly — it uses `cash_drawer:close` permission (any holder can close). The intent should be clarified.
- **Action**: Confirm whether the permission assignment effectively restricts this (e.g. only opener + manager role holders get `cash_drawer:close` permission).

### 9. BR-188: FIFO ordering
- Document says "Not verified as code-enforced". Clarify whether the KDS query order by `SentAt` fulfills this, or if explicit FIFO enforcement is needed.

### 10. BR-PAY-01: Only cash + QR
- Document says "Not verified as a code check." The CreateCashPayment uses `PaymentMethodCodes.Cash` and CreateQrPayment uses QR. If the PaymentMethod seed data only has these two v1 methods, the rule IS enforced by data. Consider checking seed data to confirm.

### 11. Section 15 doc header clarification
- **File**: Business_Rules.md lines 401-403
- **Current intro**: "Rules in this section are derived from the specification... Mark 'not found in code' if the handler is not yet implemented"
- **Fix**: Update since handlers DO exist. Consider: the document was accurate at a past time, but code has since been implemented. Add a reconciliation note.

### 12. Section 16 doc header clarification
- **File**: Business_Rules.md lines 421-423
- **Current**: "Reporting rules are derived from the specification. Most are not yet implemented."
- **Fix**: Same as above — reporting handlers now exist. Update the intro.

---

## Verification Checklist

| Item | Status | Assigned | Done |
|---|---|---|---|
| 1. BR-117 status → Verified | OPEN | | |
| 2. Reservation rules (10) → trace to code | OPEN | | |
| 3. Reporting rules (10) → trace to handlers | OPEN | | |
| 4. BR-208 → mark Verified | OPEN | | |
| 5. Update summary totals (146→~180, 34→~22) | OPEN | | |
| 6. Fix OpenCashDrawer path reference | OPEN | | |
| 7. Clarify BR-169 duplicate component behavior | OPEN | BA needed | |
| 8. Clarify BR-119 close authorization scope | OPEN | BA needed | |
| 9. Verify BR-188 FIFO enforcement | OPEN | | |
| 10. Verify BR-PAY-01 method restriction | OPEN | | |
| 11. Update Section 15 header | OPEN | | |
| 12. Update Section 16 header | OPEN | | |
