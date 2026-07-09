# TODO — Conceptual_ERD.md Corrections

> Generated from verification report `Conceptual_ERD-verify.md`.
> Priority: Critical > High > Medium > Low

---

## Critical

### CR-1: Add CashDrawerSession and CashDrawerCashCount to Area E entity catalog

**File:** `docs/02-domain/Conceptual_ERD.md`
**Section:** §2.1, Area E (page line ~98-116)

**Problem:** Two tables exist in the `.dbml` and source code but are missing from the entity catalog. The relationship section already refers to them as "Shift Session" (old name).

**Action:**
1. Add two rows to the Area E entity table:

   | **Cash Drawer Session** | Phiên quầy tiền mặt — 1 OPEN per Counter. Có Version int cho concurrency |
   | **Cash Drawer Cash Count** | Chi tiết đếm tiền theo mệnh giá — OPENING / CLOSING phase discriminator |

2. Update the count header from "15" to "17".

**Source-of-truth:** `Logical_ERD.dbml` lines 1122-1187 (`CashDrawerSession`, `CashDrawerCashCount`).

---

## High

### H-1: Correct Area I entity count

**File:** `docs/02-domain/Conceptual_ERD.md`
**Section:** §2.1, Area I (page line ~134-142)

**Problem:** Count header says "6" but only 5 entity tables exist. The 6th file (`AiMessageRole`) is an enum, not a table.

**Action:** Change "6" to "5". The footnoted enums are correctly listed — no further changes needed to the entity list.

**Source-of-truth:** `Logical_ERD.dbml` Area I section — 5 Table declarations (`AiConversation`, `AiMessage`, `AiToolCallLog`, `AiNotification`, `RagDocumentChunk`).

### H-2: Update "Shift Session" terminology to "CashDrawerSession"

**File:** `docs/02-domain/Conceptual_ERD.md`
**Section:** §3.2 (3 relationship rows in Area E table) + §2.2 classification ("ShiftSessionCashCount")

**Problem:** Three relationship rows in §3.2.E reference "Shift Session" (old name from initial design). The entity was renamed to `CashDrawerSession` in v0.20+.

**Action:** Replace "Shift Session" with "Cash Drawer Session" (or "CashDrawerSession") in:
- §3.2.E rows 5-7 (3 references)
- §2.2 classification: change "ShiftSessionCashCount" to "CashDrawerCashCount"

**Source-of-truth:** `Logical_ERD.dbml` Area E: `CashDrawerSession`, `CashDrawerCashCount`.

---

## Medium

### M-1: Add note about DomainVersion infrastructure table

**File:** `docs/02-domain/Conceptual_ERD.md`
**Section:** §2 (entity catalog, or §5 Notable design decisions)

**Problem:** `DomainVersion` (infrastructure aggregate-polling table) exists in the `.dbml` but is absent from the Conceptual ERD. It contributes 1 to the "~70 tables" total.

**Action (optional):** Either:
- (a) Add an infrastructure row to the entity catalog noting it is infra/not-domain, OR
- (b) Add a footnote in §2 clarifying that "~70 includes 1 infrastructure table (DomainVersion) not shown here."

### M-2: Document IngredientLock and KitchenOrderPin status

**File:** `docs/02-domain/Conceptual_ERD.md`
**Section:** §2.1, Area D, or §5

**Problem:** Two entity files exist in source code (`IngredientLock.cs`, `KitchenOrderPin.cs` in `Operations/`) but are absent from both the Conceptual and Logical ERDs.

**Action:** Determine disposition:
- If they are domain entities: add to dbml + Conceptual ERD.
- If experimental/unused: add comment in code or remove.
- Either way: note in Conceptual ERD §5 Notable design decisions (as deferred or out-of-scope).

### M-3: Standardize area B naming in appendix mapping

**File:** `docs/02-domain/Conceptual_ERD.md`
**Section:** §Appendix (mapping table)

**Problem:** Area B is called "Spatial" in the appendix but "Restaurant Setup / Spatial" in §2.1.B.

**Action:** Change appendix label from "B — Spatial" to "B — Restaurant Setup / Spatial" to match the entity catalog.

---

## Low

### L-1: Correct "~70 tables" to "70 tables" if exactness preferred

**File:** `docs/02-domain/Conceptual_ERD.md`
**Section:** §2 header

**Problem:** The "~70" approximation is accurate (exactly 70), so this is purely cosmetic. Can leave as-is or fix to "70".

**Action (optional):** Change "~70 tables" to "70 tables" given exact verification.

### L-2: Add the 11th area to the mapping table

**File:** `docs/02-domain/Conceptual_ERD.md`
**Section:** §Appendix

**Current:** Lists 10 areas + planned G. The "Audit / Cross-cutting" area is present in §2.1 (counted as area "--") but listed in the appendix without a letter prefix.

**Action (optional):** Give Audit a letter prefix (e.g., "K — Audit") or maintain the "--" dash convention consistently in the appendix.

---

## Summary

| Priority | Count | Items |
|---|---|---|
| Critical | 1 | CR-1: Add 2 missing Area E tables |
| High | 2 | H-1: Fix Area I count (6→5); H-2: Update Shift Session terminology |
| Medium | 3 | M-1: DomainVersion note; M-2: IngredientLock/KitchenOrderPin; M-3: Standardize area B name |
| Low | 2 | L-1: Exact table count; L-2: Audit area labeling |

**Consequential estimate:** ~3 hours for all corrections (1h critical, 1h high, 0.5h medium, 0.5h low).
