# Review Report: Feature Docs Batch 2/3

**Reviewer:** DOC-REVIEW agent
**Date:** 2026-07-05
**Files reviewed:**
1. `06-payment-checkout.md` (17 sections)
2. `07-shift-cash-drawer.md` (14 sections)
3. `08-kitchen-kds.md` (14 sections)
4. `09-discount-policies.md` (12 sections)

**Cross-reference documents read:**
- `05-ordering-table-ops.md` (Ordering doc)
- `10-inventory.md` (Inventory doc)
- `CLAUDE.md` (referenced via ordering doc)

---

## FINDINGS SUMMARY

| Severity | Count |
|---|---|
| CRITICAL | 1 |
| HIGH | 0 |
| MEDIUM | 2 |
| MINOR | 4 |

---

## CRITICAL FINDINGS

### C-01: Ticket.ShiftId derivation contradicts across 3 documents

**Files affected:** `07-shift-cash-drawer.md`, `05-ordering-table-ops.md`

**The problem:** Three different descriptions of how `Ticket.ShiftId` is set exist across the docs, and they contradict each other:

| Source | Claims Ticket.ShiftId comes from |
|---|---|
| Shift doc Section 8.2 (line 452) | "resolved from the current time-of-day at ticket open time. It is independent from CashDrawerSession.ShiftId" |
| Shift doc Section 10.5 (line 585) | "Ticket.ShiftId is derived from time-of-day" |
| Shift doc Section 10.7 (line 608) | "derived from the OPEN drawer session (drawer.ShiftId)" |
| Ordering doc Ticket field (line 40) | "Shift resolved from open time-of-day" |
| Ordering doc OpenTicket step 3 (line 388) | "Load CashDrawerSession OPEN at the counter to derive ShiftId" |
| Ordering doc note (line 403) | "shiftId is derived from the OPEN drawer, never from the request (source: Rpom-backend/CLAUDE.md section 25)" |

**Evidence of contradiction:**
- Shift doc 8.2 and 10.5 say **time-of-day** (independent of drawer).
- Shift doc 10.7 says **drawer.ShiftId**.
- Ordering doc line 40 says **time-of-day**.
- Ordering doc lines 388+403 say **drawer.ShiftId**.
- Both shift doc 8.2 and 10.7 cite the same source (CLAUDE.md section 25), yet they reach opposite conclusions.

**What needs to happen:** Determine definitively whether the code sets `Ticket.ShiftId` from (a) current time-of-day, or (b) the open drawer session's `ShiftId` field. Then update ALL contradictory sections to match. The field descriptions that say "time-of-day" and the narrative that says "drawer.ShiftId" cannot both be true.

---

## MEDIUM FINDINGS

### M-01: Kitchen late-threshold inconsistency documented but unresolved

**File:** `08-kitchen-kds.md` (Section 10)

**The problem:** The doc honestly flags a known inconsistency:
- BE config `kitchen.late_threshold_minutes` defaults to **15 minutes** (`ConfigCodes.cs:26`)
- FE `KdsBoard.tsx` hardcodes **30 minutes** for the "Tre" badge

**Why it matters:** Kitchen staff waiting for a "Tre" badge will see late warnings at different times than what the restaurant owner configured. The config key is defined but never consumed by any BE handler.

**Recommendation:** Either make the FE read the config value from the BE (preferred), or update the config to match the FE hardcoded value (30). Close this gap as a concrete implementation task.

---

### M-02: `Payment.WebhookUnauthorized` error code defined but never referenced in flow

**File:** `06-payment-checkout.md`

**The problem:** Error code `Payment.WebhookUnauthorized` (401) is listed in Section 13.1 but the SePay webhook flow narrative (Section 4.2) never describes what happens when HMAC-SHA256 verification fails. The flow describes signature verification methods but doesn't say "if verification fails, return 401/Payment.WebhookUnauthorized."

**Recommendation:** Add a failure case to the webhook flow in Section 4.2:
- "If signature verification fails or timestamp replay guard triggers -> return 401 `Payment.WebhookUnauthorized`"
- "If timestamp is outside +/-5 minute window -> return 401 `Payment.WebhookUnauthorized`"

---

## MINOR FINDINGS

### m-01: Discount doc missing permissions on ApplyDiscoutPolicy and RemoveDiscount

**Files affected:** `09-discount-policies.md` (Sections 8.1, 8.3)

**The problem:** The ApplyDiscountPolicy endpoint and RemoveDiscount endpoint descriptions in Section 8 do not list the required permissions. The Payment doc (Section 15) correctly lists them as `order:send_kitchen` (`Permissions.OrderSendKitchen`), but the Discount doc omits this. Compare with Section 4.1 which correctly lists `MasterDataView`/`MasterDataManage` for CRUD endpoints.

**Recommendation:** Add a "Permission" line to Sections 8.1 and 8.3:
- Apply: `order:send_kitchen` (`Permissions.OrderSendKitchen`)
- Remove: `order:send_kitchen` (`Permissions.OrderSendKitchen`)

---

### m-02: Payment doc flow diagram uses abbreviated endpoint paths

**File:** `06-payment-checkout.md` (lines 23, 32)

**The problem:** The end-to-end sequence diagram (Section 1, lines 22-57) shows abbreviated endpoint paths like `POST /payments/cash` and `POST /payments/qr`. But the actual paths in Section 3.1 and 4.1 are `POST api/tickets/{ticketId:long}/payments/cash` and `POST api/tickets/{ticketId:long}/payments/qr`. The abbreviated forms miss the `api/tickets/{ticketId}` prefix.

**Recommendation:** Either use the full paths in the diagram, or add a note: "Prefix `/api/tickets/{ticketId}` omitted for readability."

---

### m-03: Payment doc `PaymentTransaction.Status` includes `IGNORED` but not documented in flow

**File:** `06-payment-checkout.md` (Section 2.2, lines 132-139)

**The problem:** The status table includes `IGNORED` with description "Irrelevant transaction (e.g. outbound transfer)." But the webhook flow (Section 4.2, line 410) only says "Only 'in' transfers settle payments — outbound transfers get IGNORED status." The flow could be more explicit about the sequence: transfer is created -> TransferType check -> if != "in", set IGNORED and stop.

Not a bug, but the flow would benefit from explicitly stating that IGNORED rows are persisted for audit even though they don't affect payments.

---

### m-04: Ordering doc field description for Ticket.ShiftId contradicts OpenTicket handler

**File:** `05-ordering-table-ops.md` (cross-reference issue in batch 2 docs)

**The problem:** Ordering doc line 40 says `ShiftId | int | Shift resolved from open time-of-day` while Line 388/403 says `shiftId` is derived from the OPEN drawer. One of these is wrong. See C-01 for full analysis. Flagging this here as a minor cross-doc ripple effect.

---

## CROSS-DOC CONSISTENCY VERIFICATION MATRIX

| Check | Status | Notes |
|---|---|---|
| Payment doc references Shift doc cash drawer requirement | **PASS** | Sections 3.1, 4.1, 5: validations check `CashDrawerSessionsNotOpen`. |
| Payment doc discount flow matches Discount doc engine | **PASS** | Both describe Evaluator->Resolver->Calculator pipeline, 1-cap rule, auto-apply vs manual. |
| Payment doc CloseTicket matches Ordering doc CloseTicket | **PASS** | Both: `POST /api/cashier/tickets/{ticketId}/close`. Ordering doc line 1202 matches Payment doc Section 7. |
| Kitchen doc OrderItem lifecycle matches Ordering doc SendOrder | **PASS** | Both: 5 states (PENDING/PROCESSING/READY/DONE/CANCELLED), same transitions, KitchenStation snapshot at send, set menu component lifecycle. |
| Kitchen doc ItemAreaLock matches Inventory doc ItemAreaLock | **PASS** | Both: composite PK `(ItemId, AreaId)`, `IsIngredientLock` discriminator, two-source lock model (manual F5 + ingredient cascade). |
| Payment doc + Discount doc discount entity consistency | **PASS** | Both documents have matching field definitions for DiscountPolicy/DiscountPolicyCondition. |

---

## COMPLETENESS VERIFICATION

| Document | Sections count | Endpoints documented | Error codes documented |
|---|---|---|---|
| 06-payment-checkout.md | 17 (exceeds 10) | All 10 payment + 2 discount + 1 close + 1 refund | 16 Payment + 7 Ticket + 4 Discount + 1 Invoice (= 28 total) |
| 07-shift-cash-drawer.md | 14 (exceeds 10) | 5 shift CRUD + 3 cash drawer + 2 lookups + 1 report (= 11) | 3 Shift + 8 CashDrawer (= 11 total) |
| 08-kitchen-kds.md | 14 (exceeds 10) | 19 kitchen + 3 cashier + 2 dead code (= 24) | 4 Station + 18 OrderItem (= 22 total) |
| 09-discount-policies.md | 12 (exceeds 10) | 5 CRUD + 2 cashier + references (= 7) | 5 DiscountPolicy + 4 DiscountErrors (= 9) + 7 validation rules |

All documents exceed the minimum 10 sections requirement. All documented endpoints have matching permissions or error codes.

---

## ACCURACY VERIFICATION (selected samples)

| Check | Result |
|---|---|
| Payment doc: `POST api/tickets/{ticketId:long}/payments/cash` | Matches endpoint declared in CreateCashPaymentEndpoint.cs:13 |
| Payment doc: `POST api/webhooks/sepay` | Matches SePayWebhookEndpoint.cs:22 |
| Payment doc: `POST api/cashier/tickets/{ticketId:long}/close` | Matches CloseTicketEndpoint.cs - cross-doc consistent with ordering doc line 1202 |
| Shift doc: `POST /api/cash-drawers/{id}/close` | Consistent with CloseCashDrawer handler |
| Shift doc: `CashDrawerSession` statuses OPEN/CLOSED | Check constraint enforced per section 4.3 |
| Kitchen doc: Status transitions match Ordering doc | Both docs have same 5-state machine and transition rules |
| Discount doc: FIXED-to-percent derivation | Consistent across Discount doc (5.2) and Payment doc (6.2) |
| Payment doc: 1-cap discount rule | Consistent across Payment doc (14.3), Discount doc (6.3), and Ordering doc |

---

## CLARITY ASSESSMENT

| Document | Assessment |
|---|---|
| 06-payment-checkout.md | **Good.** Flow diagrams help comprehension. Design decisions (14.1-14.7) explain WHY. Error codes well organized. The money math section (9-10) is detailed and precise. The trigger matrix (Section 16) is valuable for engineers. |
| 07-shift-cash-drawer.md | **Good.** State machine diagrams clear. Denomination table helpful. ER excerpt in appendix aids understanding. Design decisions well-reasoned. However, the Ticket.ShiftId contradiction (C-01) undermines reader trust. |
| 08-kitchen-kds.md | **Excellent.** Very thorough. Set menu component lifecycle well documented. Two-tier lock model clearly explained. Error codes organized by domain. Source file references comprehensive. The late-threshold inconsistency is honestly flagged (but still needs fixing). |
| 09-discount-policies.md | **Good.** Clean separation of concerns. Evaluator vs Resolver distinction well explained. Test coverage documented. Design decisions summary (Section 12) provides quick reference. Missing permission columns on cashier endpoints (m-01). |

---

## ACTION ITEMS

| Priority | Action | Owner |
|---|---|---|
| P0 | Resolve Ticket.ShiftId contradiction -- check actual OpenTicket.cs code, then update ALL contradictory sections in `07-shift-cash-drawer.md` and `05-ordering-table-ops.md` | Dev/Doc |
| P1 | Fix kitchen late threshold: either make FE read BE config, or update config to match FE (30 min). Remove "known inconsistency" note when resolved. | Dev |
| P2 | Add WebhookUnauthorized error reference to Section 4.2 flow narrative in `06-payment-checkout.md` | Doc |
| P3 | Add permission columns to Discount doc Sections 8.1 and 8.3 | Doc |
| P4 | Fix abbreviated endpoint paths in Payment doc flow diagram | Doc |
