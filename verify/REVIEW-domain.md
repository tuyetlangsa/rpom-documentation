# Domain Documentation Review Report

**Review date:** 2026-07-05
**Files reviewed:**
- `docs/02-domain/Glossary.md` (Final v8, 2026-07-04)
- `docs/02-domain/Conceptual_ERD.md` (2026-07-04)
- `docs/02-domain/Logical_ERD.md` (v0.22, 2026-07-04)
- `docs/02-domain/Logical_ERD.dbml` (2026-07-04)

**Scope:** Internal consistency, completeness, accuracy, and clarity across all four domain documentation files.

---

## Critical Issues (5)

### C-1. Reservation--Ticket relationship direction inconsistent across documents

| Source | States | Evidence |
|---|---|---|
| Logical_ERD.md §10.2 | `Reservation.LinkedTicketId` nullable FK to Ticket | "**`LinkedTicketId`** nullable FK to Ticket — set when ARRIVED" |
| Logical_ERD.md §10.6 | `Reservation.LinkedTicketId` → `Ticket.Id` | Cross-area dep table |
| Conceptual_ERD §3.2.F | Reservation links to Ticket (N : 0..1) | Implies FK on Reservation side |
| Logical_ERD.dbml `Reservation` | NO `LinkedTicketId` field exists | Table has no such column |
| Logical_ERD.dbml `Ticket` | `ReservationId bigint [ref: > Reservation.Id]` | FK is on Ticket, not Reservation |
| Logical_ERD.md v0.13 changelog | Correctly states `Ticket.ReservationId` | "Seated tickets link back via nullable `Ticket.ReservationId`" |

**Verdict:** Logical_ERD.md §10.2 and §10.6 still describe the old `LinkedTicketId` design on Reservation, but the .dbml (and the v0.13 changelog within the same Logical_ERD.md) correctly implement it as `Ticket.ReservationId`. The per-table description contradicts the changelog and the .dbml. **Fix**: Update §10.2 and §10.6 to match the .dbml (Ticket.ReservationId).

---

### C-2. ItemAreaLock missing `IsIngredientLock` field in .dbml

- **Glossary §3.26** lists `IsIngredientLock` (bool) as a field: "true = cascade from IngredientLock, false = manual F5 lock".
- **Logical_ERD.dbml** `ItemAreaLock` (line 2728-2735) has only: `ItemId`, `AreaId`, `LockedByStaffId`, `Note`, `LockedAt`. **No `IsIngredientLock`**.
- **Logical_ERD.md** §8.2/§8 doesn't mention ItemAreaLock at all (it's in the reconciled section only).

**Verdict:** .dbml is missing the `IsIngredientLock` column. Without it, the cascaded-lock feature (IngredientLock → ItemAreaLock with `IsIngredientLock = true`) cannot be implemented. **Fix**: Add `IsIngredientLock boolean [not null, default: false]` to `ItemAreaLock` in the .dbml.

---

### C-3. Logical_ERD.md uses old naming "ShiftSession" while .dbml and Glossary use "CashDrawerSession"

The table was renamed from `ShiftSession` to `CashDrawerSession` (documented in Glossary §4.7: "CashDrawerSession *(formerly 'Shift Session')*"). But the Logical_ERD.md has multiple stale references:

| Location in Logical_ERD.md | Uses old name |
|---|---|
| §9.1 scope summary | "ShiftSession" |
| §9.3.2 header | "ShiftSession + ShiftSessionCashCount" |
| §9.3.2 body | "ShiftSession" (6 occurrences) |
| §9.6 cross-area dep | "Ticket.ShiftSessionId" |
| §9.4.3 flow | "ShiftSession" |

Meanwhile:
- .dbml tables are `CashDrawerSession`, `CashDrawerCashCount`
- .dbml Ticket uses `CashDrawerSessionId` (not `ShiftSessionId`)
- Glossary uses `CashDrawerSession`

**Verdict:** All occurrences of `ShiftSession` / `ShiftSessionCashCount` / `ShiftSessionId` in Logical_ERD.md §9 must be renamed to `CashDrawerSession` / `CashDrawerCashCount` / `CashDrawerSessionId`.

---

### C-4. Logical_ERD.md mentions Item.BasePrice field that does not exist

**Logical_ERD.md §7.2.3** (Item bullet list) states:
> "**`BasePrice`** is fallback; `PriceEntry` (under the winning `PriceVariant`) overrides at runtime via the resolution algorithm in §7.6.1. Only meaningful for sellable items."

However:
- **Glossary §3.7** explicitly says: "**No `BasePrice` column** — pricing is handled entirely via `PriceEntry`"
- **Logical_ERD.dbml** `Item` table has **no `BasePrice`** column.

**Verdict:** The `BasePrice` reference in Logical_ERD.md §7.2.3 is a hallucinated column. **Fix**: Remove that bullet from §7.2.3. (The "BasePrice" notion was removed in a prior refactor but the sentence survived in this note.)

---

### C-5. StockMovement missing `RETURN_IN` type

| Source | Movement types listed | Count |
|---|---|---|
| Glossary §3.25 | `STOCK_IN`, `ADJUST_IN`, `ADJUST_OUT`, `DEDUCT`, `RETURN_IN` | 5 |
| Logical_ERD.dbml `StockMovement.MovementType` note | `STOCK_IN`, `ADJUST_IN`, `ADJUST_OUT`, `DEDUCT` | 4 |
| Logical_ERD.md §11.2.4 table | `STOCK_IN`, `ADJUST_IN`, `ADJUST_OUT`, `DEDUCT` | 4 |

**Verdict:** `RETURN_IN` is documented in the Glossary (for kitchen returns/hoan kho) but is missing from both the .dbml and Logical_ERD.md. Either add it to all files, or if it was deliberately removed from scope, remove it from the Glossary. **Fix**: Add `RETURN_IN` to the .dbml note and Logical_ERD.md §11.2.4, or update Glossary if intentionally removed.

---

## High Issues (7)

### H-1. DomainVersion entity missing from Glossary and Conceptual ERD

The .dbml has a `DomainVersion` table (cross-cutting, aggregate polling), and Logical_ERD.md §15 counts it as "Cross-cutting (2)" alongside AuditLog. However:
- **Glossary** has no mention of DomainVersion as an entity (only a brief mention of polling in the Key Concepts table)
- **Conceptual ERD** §2.1 lists only 1 cross-cutting entity (AuditLog)

**Fix:** Add DomainVersion to Glossary (new section or under Section 5 Key Concepts) and update Conceptual ERD counts.

---

### H-2. Printer.CounterId missing FK reference in .dbml

In `.dbml` `Printer` table (line 893):
```
CounterId int [note: 'XOR với KitchenStationId. Set khi Type=CASHIER. FK đến Counter (Area B).']
```
The note says "FK đến Counter" but the column has **no `ref: > Counter.Id`** attribute. This is missing.

Other FKs on `Printer`:
- `KitchenStationId int [ref: > KitchenStation.Id]` — correct
- `CounterId int [note: ...]` — **missing `ref:`**

**Fix:** Add `ref: > Counter.Id` to Printer.CounterId.

---

### H-3. PrintConfig.PrintType values differ between Glossary and .dbml

| Source | Values |
|---|---|
| Glossary §3.31 | `TAM_TINH`, `KET_THUC`, `BEP` (Vietnamese) |
| .dbml `PrintConfig` | `RECEIPT`, `KITCHEN` (English) |

Same issue for **PrintJob.PrintType** (Glossary §3.33 vs .dbml).

**Fix:** Align values across all files. If the source code uses English enum names, update Glossary to match.

---

### H-4. PrintJob.Status values differ

| Source | Values |
|---|---|
| Glossary §3.33 | `PENDING`, `PRINTED`, `FAILED` |
| .dbml `PrintJob` | `PENDING`, `DONE`, `FAILED` |

`PRINTED` (Glossary) vs `DONE` (.dbml).

**Fix:** Align status name. Check the actual source enum (`PrintJobStatus.cs`) to determine the canonical name.

---

### H-5. Logical_ERD.md §8.1 says Area D has 5 tables, but actual count is 15

**Logical_ERD.md §8.1:**
> "Total: **4 strong + 1 sub-detail = 5 tables**."

Actual entity count in Area D (per Conceptual ERD and .dbml): **15 tables**
- Main D section (7): Shift, KitchenStation, Printer, DiscountPolicy, DiscountPolicyCondition, IngredientLock, KitchenOrderPin
- Reconciled (8): PosTerminal, CustomerDisplay, PrintConfig, PrintTemplate, PrintJob, StaffNotification, NotificationReadState, ItemAreaLock

The §8 section was written early and never updated after v0.15, v0.22, and the reconciliation. The scope statement, table list, total count, and cross-area dependencies are all incomplete.

**Fix:** Rewrite §8 to reflect the full 15-table Area D scope, including the reconciled tables.

---

### H-6. OrderItemDetail per-component lifecycle fields contradict the "deferred" note

The .dbml `OrderItemDetail` has:
```
KitchenStationId, Status, StartCookAt, ReadyAt, DoneAt, UpdatedAt
```
These implement per-component sub-lifecycle tracking.

But the `.dbml` Note for OrderItemDetail says: "v2 sau có thể thêm per-component sub-lifecycle... v1: components share lifecycle parent OrderItem."

And Logical_ERD.md §9.3.8 says "Per-component sub-lifecycle deferred v2."

The fields exist but the design notes say they're deferred. Either the fields should be removed if truly deferred, or the notes should be updated to reflect that Option B (per-component lifecycle) was implemented in v1.

**Fix:** Update the notes to match the actual schema, or remove the fields if they're not used in v1.

---

### H-7. PaymentTransaction status values incomplete in .dbml note

**Glossary §4.6** lists 5 statuses: `UNMATCHED`, `MATCHED`, `MISMATCH`, `DUPLICATE`, `IGNORED`.

**.dbml** note (line 2532) says: `PaymentTransactionStatus: UNMATCHED | MATCHED ...` — truncated, missing 3 statuses.

**Fix:** Complete the note to list all statuses, matching the Glossary.

---

## Medium Issues (7)

### M-1. ChoiceCategory.Name unique constraint undocumented in Glossary

**.dbml** enforces `Name nvarchar(100) [not null, unique]` on ChoiceCategory (global uniqueness).
**Glossary §3.8** does not mention Name uniqueness.

**Fix:** Add uniqueness note to Glossary §3.8.

### M-2. Conceptual ERD says "~70 tables" but actual count is 72

Conceptual ERD header says "~70 tables" and section 2.2 counts ~71. The .dbml has exactly 72. The difference is DomainVersion (cross-cutting table not listed in Conceptual).

**Fix:** Update Conceptual ERD to say "72 tables" and list DomainVersion.

### M-3. Logical_ERD.md mentions 5 StockMovement types in one place but 4 everywhere else

In §11.2.4 the header table lists 4 types but the changelog of features doesn't mention RETURN_IN. The Glossary has 5. Inconsistency in count.

### M-4. Category.RootKind discriminator removal not consistently documented

**Logical_ERD.md §7.2.2** correctly says "Dropped `RootKind` discriminator (v0.9)." But the same file's §7.2 Category Principle table references "Category.RootKind varchar(30) enum" as if it existed. Minor leftover.

### M-5. Shift.Name not mentioned in Glossary field list

The .dbml has `Name nvarchar(100) [not null]` on Shift, but Glossary §3.14 doesn't list Name in its field list (only Code, BeginTime, EndTime, IsNextDay, Note). Name should be documented.

### M-6. Modifier junction: Glossary says MinPerModifier/MaxPerModifier are `int`, but .dbml agrees — correct. However, the Glossary doesn't document the relationship between group-level and per-option constraint validation.

### M-7. Priner.Type not mentioned as a field set in the .dbml Printer table — the Printer table has `Type` as a discriminator but the Glossary says "Type (KITCHEN | CASHIER)" — the .dbml matches but the note on Printer says "Assignment XOR (app-enforce)". The .dbml doesn't have a CHECK constraint at DB level; this is deferred in D-1.

---

## Low Issues (6)

### L-1. (Typos / formatting)
- Glossary: "ItemUoM Conversion" → "UoM" capitalization inconsistent (sometimes "Uom", sometimes "UoM")
- .dbml: "Priner" typo in item note (should be printer)

### L-2. Glossary §5 "AI Operations Assistant" mentions DomainVersion as a concept but doesn't have a dedicated entity section or table mention

### L-3. Logical_ERD.md §15 running total says "D (7)" but doesn't clarify that this excludes the 8 reconciled tables

### L-4. Logical_ERD.md table of contents lists "11. Area H" but then "12. Area I" then "13. Cross-cutting" then back to "6.1 Scope" and "6.2 Design decisions" for AuditLog — the section numbering jumps from 13 back to 6. This suggests the AuditLog section (§6) was orphaned from its original location after Area sections were inserted.

### L-5. Conceptual ERD §2.1 lists Shift as a lookup but the .dbml lists it as a strong entity in Area D. Minor classification difference but consistent across files.

### L-6. Glossary references "section 3.7.6" for KitchenStation in some cross-references but the actual section number is 3.21.

---

## Positive Findings (8)

### P-1. Excellent Glossary-to-source-code traceability
Every entity in the Glossary cites its source `.cs` file path. This makes verification trivial and sets a high bar for documentation quality.

### P-2. Version history is thorough
The Logical_ERD.md changelog (v0.1 through v0.22) is comprehensive and shows the evolution of design decisions. This is invaluable for new team members understanding *why* the schema looks the way it does.

### P-3. .dbml Vietnamese notes are clear and detailed
Each table and many columns have Vietnamese notes explaining the business meaning. This bridges the gap between technical schema and domain understanding for Vietnamese-speaking developers.

### P-4. Glossary business rules are well-organized
BR-01 through BR-53 (plus reservation, inventory, guest, and print sub-rules) provide clear, testable specifications that can be directly mapped to acceptance criteria.

### P-5. Entity counts across areas are consistent
Despite the section numbering issue in Logical_ERD.md §8, the overall count of 72 entities matches between Logical_ERD.md §15 and the .dbml. The Conceptual ERD is only off by 1 (missing DomainVersion).

### P-6. State machine diagrams in Glossary (§6) are clear
The lifecycle diagrams for Ticket, Order, OrderItem, Table, CashDrawerSession, TicketPaymentDetail, and Reservation are simple and correct.

### P-7. Cross-area dependency tables are comprehensive
Every area section in Logical_ERD.md ends with a table of cross-area FK references with resolution status. This helps identify where schema integration is needed.

### P-8. Reconciliation section in .dbml is well-structured
The 2026-07-04 reconciliation section clearly separates the 17 tables found in source code but missing from the original .dbml. This makes the delta visible and auditable.

---

## Summary

| Severity | Count | Key items |
|---|---|---|
| **Critical** | 5 | Reservation FK direction wrong (§10.2); ItemAreaLock missing IsIngredientLock; ShiftSession→CashDrawerSession stale naming; Non-existent Item.BasePrice column; StockMovement missing RETURN_IN |
| **High** | 7 | DomainVersion missing from 2/4 docs; Printer.CounterId missing FK ref; PrintConfig/PrintJob enum mismatches; Area D count wrong (5 vs 15); OrderItemDetail fields contradict notes; PaymentTransaction statuses truncated |
| **Medium** | 7 | ChoiceCategory uniqueness undocumented; Entity count off by 1; Section numbering jump; Misc documentation gaps |
| **Low** | 6 | Typos, formatting, stale cross-references |
| **Positive** | 8 | Strong source-code traceability, thorough changelog, clear Vietnamese notes, well-organized BRs, consistent entity counts |

**Overall verdict:** The docs are in good shape but need a focused cleanup pass addressing the 12 Critical+High items before they can be considered fully consistent. The most impactful fixes are:
1. Update Logical_ERD.md §10.2/§10.6 to use `Ticket.ReservationId` (not `Reservation.LinkedTicketId`)
2. Add `IsIngredientLock` to .dbml ItemAreaLock
3. Rename all stale `ShiftSession` references to `CashDrawerSession` in Logical_ERD.md §9
4. Remove the hallucinated `Item.BasePrice` from Logical_ERD.md §7.2.3
5. Add `RETURN_IN` to .dbml StockMovement
