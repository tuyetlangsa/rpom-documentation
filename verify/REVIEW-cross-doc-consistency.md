# Cross-Doc Consistency Review

**Review date:** 2026-07-05
**Reviewer:** Cross-Doc Consistency Review Agent
**Scope:** All product/requirements/domain/process/architecture docs + 14 feature docs

---

## INCONSISTENCY 1 — LATE Order Status: Implementation Status Contradiction

**Severity:** HIGH

| Doc | Section | Claim | Status |
|-----|---------|-------|--------|
| `01-requirements/Features_and_Screens.md` | FE-41 (line 139) | "Derive late orders at read time... Highlighted on KDS." | **Implemented** |
| `01-requirements/Requirements.md` | FR-KS-05 (line 88) | Config key exists, `OrderItemStatus` comment says LATE is derived at read-time, **but `GetKitchenOrders` handler does NOT read this config or compute late status** as of v2 | **PARTIAL** |
| `03-processes/Business_Flows.md` | F2 Phase 3 (line 101) | "KDS detects delayed items via polling — any item exceeding expected prep time is flagged LATE (derived, not stored)." | Presented as *working* |
| `07-features/08-kitchen-kds.md` | Overview (line 29) | "Late detection is FE-computed... BE config `kitchen.late_threshold_minutes` (default 15) exists but is not consumed by current BE handlers. FE hardcodes 30-minute threshold." **Explicitly calls this "a known inconsistency"** | **Known issue** |

**Conflict:** `Features_and_Screens.md` claims FE-41 is fully "Implemented". `Business_Flows.md` describes it as working. But `Requirements.md` correctly marks it PARTIAL, and the feature doc 08 explicitly documents the BE handler does not compute late status — the FE uses a hardcoded 30-min threshold that mismatches the BE config's 15-min default.

---

## INCONSISTENCY 2 — ShiftSession vs CashDrawerSession Entity Name (Stale Doc)

**Severity:** MEDIUM

| Doc | Section | Claim |
|-----|---------|-------|
| `02-domain/Logical_ERD.md` (old markdown) | Multiple sections (26 references) | Uses "ShiftSession" and "ShiftSessionCashCount" throughout — e.g. "2 shift tables: `ShiftSession` (open/close instance with cash reconciliation) + `ShiftSessionCashCount`" |
| `02-domain/Glossary.md` | §4.7 (line 906-934) | "CashDrawerSession **(formerly 'Shift Session')**" |
| `02-domain/Logical_ERD.dbml` | Area E (tables CashDrawerSession, CashDrawerCashCount) | Uses "CashDrawerSession" |
| `02-domain/Logical_ERD.dbml` | Project note (line 39) | Mentions "Area G (Staff Scheduling) will be added later" but still references old Conceptual ERD naming |

**Conflict:** The `.md` version of the Logical ERD was never updated after the entity was renamed from `ShiftSession` → `CashDrawerSession`. It still uses the old name in entity descriptions, FK references, and flow descriptions. The `.dbml` and `Glossary` use the new name.

---

## INCONSISTENCY 3 — Report Endpoint Paths: Business_Flows Mismatch with Feature Doc

**Severity:** HIGH

| Report | `Business_Flows.md` | `07-features/13-reports-analytics.md` (source-verified) |
|--------|---------------------|--------------------------------------------------------|
| Item Report | `GET /api/reports/item` | `GET /api/reports/items` (plural) |
| Category Report | `GET /api/reports/category` | `GET /api/reports/categories` (plural) |
| Top Seller Report | `GET /api/reports/top-seller` | `GET /api/reports/top-sellers` (plural) |
| Detailed Revenue | `GET /api/reports/detailed-revenue` | `GET /api/reports/revenue/detail` (different path structure) |

**Conflict:** 4 of 8 report endpoint paths are wrong in `Business_Flows.md`. The feature doc 13 is source-code verified; the Business_Flows paths will 404.

---

## INCONSISTENCY 4 — Report Count Contradiction within Business_Flows.md

**Severity:** MEDIUM

| Location | Claim |
|----------|-------|
| `Business_Flows.md` F3 line 157 | "The manager picks one of **six** report types" |
| `Business_Flows.md` F3 lines 161-168 | Actually lists **8** report types (Revenue, Detailed Revenue, Item, Category, Top Seller, Shift, Stock Alert, Ingredient Consumption) |
| `07-features/13-reports-analytics.md` | Documents **9** report types (includes both Item Report and Item Sales Detail as separate endpoints) |

**Conflict:** The F3 narrative says "six" but immediately lists eight. The feature doc counts nine (split "Item Report" and "Item Sales Detail" into separate reports).

---

## INCONSISTENCY 5 — CARD Payment Method Scope

**Severity:** HIGH

| Doc | Section | Claim |
|-----|---------|-------|
| `03-processes/Business_Flows.md` | F1 Stage 5-7 (line 55) | "enables payment methods **(Cash/Card/QR)**" — implies Card is an active config option |
| `02-domain/Glossary.md` | §3.13 (line 413) | "v1 seeds: CASH and QR. **CARD deferred to v2.**" |
| `01-requirements/Features_and_Screens.md` | FE-16 (line 68) | "Manage payment methods (enable/disable CASH, QR; **CARD deferred**)." Status: **Partial** (data model exists) |
| `02-domain/Logical_ERD.dbml` | PaymentMethod note (line 1107) | "v1 seed: CASH, QR (**Card defer v2**)." |
| `07-features/06-payment-checkout.md` | Overview (line 143) | "v1 supports **CASH and QR only**" |

**Conflict:** Business_Flows.md lists "Card" as an enabled payment method in the F1 setup flow, but every other doc agrees it is deferred to v2.

---

## INCONSISTENCY 6 — Cashier StartCook/MarkReady Endpoints: Dead Code

**Severity:** MEDIUM

| Doc | Section | Claim |
|-----|---------|-------|
| `07-features/05-ordering-table-ops.md` | §13 Endpoint Summary (lines 1190-1191) | Lists `POST /api/cashier/tickets/{ticketId}/order-items/start-cook` and `mark-ready` as active endpoints with permission `order_item:start_cooking` / `order_item:mark_ready` |
| `07-features/08-kitchen-kds.md` | §4.2 (lines 244-251) | "`StartCookOrderItemEndpoint.cs` and `MarkReadyOrderItemEndpoint.cs` **are COMMENTED OUT** — migrated to Kitchen endpoints" |
| `03-processes/Business_Flows.md` | F8 table (lines 328-329) | Notes Cashier versions are "**inactive — commented out**" |

**Conflict:** Feature doc 05 lists these as active endpoints. Feature doc 08 and Business_Flows confirm they are dead code (commented out). Developers following doc 05 would be misled.

---

## INCONSISTENCY 7 — Discount Apply Endpoint Path

**Severity:** MEDIUM

| Doc | Section | Endpoint Path |
|-----|---------|--------------|
| `07-features/05-ordering-table-ops.md` | §13 | `POST /api/cashier/tickets/{ticketId}/discount` |
| `07-features/06-payment-checkout.md` | §6.4 | `POST /api/cashier/tickets/{ticketId}/discount-policy` |
| `03-processes/Business_Flows.md` | F2 Phase 5 (line 115) | `POST /api/cashier/tickets/{id}/apply-discount` |

**Conflict:** Three different paths for the same operation across three docs.

---

## INCONSISTENCY 8 — Drag-and-Drop Floor Plan Editor

**Severity:** HIGH

| Doc | Section | Claim |
|-----|---------|-------|
| `03-processes/Business_Flows.md` | F1 Stage 1 (line 47) | "configures the visual layout (position, size, shape) using a **drag-and-drop tool**" |
| `01-requirements/Requirements.md` | FR-OWN-01 (line 28) | "Table layout data is **display-only** on the POS Floor Plan — **no drag-drop visual editor** in v1" |
| `01-requirements/Features_and_Screens.md` | Deferred table (line 259) | "Floor Plan Editor (drag-drop)" listed under **"Windows NOT implemented"** — reason: **DEFERRED** |

**Conflict:** Business_Flows.md describes a drag-drop visual editor as part of the F1 Stage 1 setup flow. Both the FR document and Features_and_Screens confirm it does not exist in v1.

---

## INCONSISTENCY 9 — Route Prefix: `/api/tickets/` vs `/api/cashier/tickets/`

**Severity:** LOW-MEDIUM

| Doc | Route Pattern |
|-----|--------------|
| `07-features/05-ordering-table-ops.md` | All endpoints use `/api/cashier/tickets/...` prefix |
| `07-features/06-payment-checkout.md` | Payment endpoints use `/api/tickets/...` without `cashier` persona prefix (e.g., `POST /api/tickets/{ticketId}/payments/cash`) |
| `07-features/07-shift-cash-drawer.md` | Cash drawer uses `/api/cash-drawers/...` (no persona prefix) |
| `05-architecture/System_Overview.md` §4.2 | Cashier persona endpoints are defined under `Endpoints/Cashier/` |

**Conflict:** Payment checkout doc uses a different prefix convention than the ordering doc and the architecture doc's persona grouping. Developers may be confused whether to use `/api/tickets/` or `/api/cashier/tickets/`.

---

## INCONSISTENCY 10 — Manager Active FR Count

**Severity:** LOW

| Doc | Section | Claim |
|-----|---------|-------|
| `01-requirements/Requirements.md` | Summary table (line 230) | "FR — Manager (+ Staff self-service) | **4**" |
| `01-requirements/Requirements.md` | Actual FR listing (lines 96-109) | **5** active FRs: FR-MGR-02, FR-MGR-04, FR-MGR-12, FR-MGR-13, FR-MGR-15 |

**Conflict:** Summary table says 4 active Manager FRs but the listing contains 5.

---

## INCONSISTENCY 11 — `Uom.cs` `type` Field (Per Glossary vs Entity)

**Severity:** LOW

| Doc | Section | Claim |
|-----|---------|-------|
| `02-domain/Glossary.md` | §3.6 (line 241) | "No `type` field — the codebase does not distinguish count/weight/volume at the schema level." |
| `03-processes/Business_Flows.md` | F1 Stage 2 (line 49) | "Units of Measurement via `POST /api/uoms` (typed as **count/weight/volume**)" |

**Conflict:** Glossary says there is no type field, but Business_Flows claims Uoms are "typed as count/weight/volume."

---

## INCONSISTENCY 12 — Reporting: "9 report tabs" vs "9 report types"

**Severity:** LOW — consistent but different phrasing could mislead

All docs agree on 9 reports, but the labels vary:

| Doc | Phrase |
|-----|--------|
| `05-architecture/System_Overview.md` | "9 report tabs" (list includes ItemSalesDetail) |
| `07-features/13-reports-analytics.md` | "9 report types" (list includes ItemSalesDetail) |
| `03-processes/Business_Flows.md` | "one of six report types" (text) then lists 8 (table) — mismatches internally and with other docs |

---

## INCONSISTENCY 13 — Menu Search Endpoint

**Severity:** LOW-MEDIUM

| Doc | Section | Claim |
|-----|---------|-------|
| `01-requirements/Requirements.md` | FR-OS-03 (line 54) | "no `api/cashier/menu/search?q=` endpoint exists in v2" — marks as **PARTIAL** |
| `01-requirements/Features_and_Screens.md` | FE-26 (line 91) | "Browse menu by category tree or **search by name/code**" — Status: **Implemented** |
| `03-processes/Business_Flows.md` | F2 Phase 2 (line 90) | "browses the menu on the POS by category or **searches by name/code**" |

**Conflict:** Requirements.md says the search endpoint does NOT exist (PARTIAL). Features_and_Screens and Business_Flows claim it's implemented. If the search is done client-side via category browsing, the docs should clarify this.

---

## INCONSISTENCY 14 — Subsystem 0 Screen Count (Product_Brief)

**Severity:** LOW

| Doc | Section | Claim |
|-----|---------|-------|
| `00-product/Product_Brief.md` | Subsystem table | Common/Shared: **9** screens |
| `01-requirements/Features_and_Screens.md` | Part 2 | SC-001 to SC-006 = 6 screens + 2 static pages = **8** |

**Conflict:** Product_Brief rounds to 9 but detailed listing shows 8.

---

## SUMMARY TABLE

| # | Inconsistency | Severity | Docs Involved |
|---|---|---|---|
| 1 | LATE order status — 3 docs claim Implemented, 1 correctly says PARTIAL | HIGH | Features_and_Screens, Requirements, Business_Flows, feature 08 |
| 2 | ShiftSession vs CashDrawerSession — old ERD .md never renamed | MEDIUM | Logical_ERD.md, Glossary, Logical_ERD.dbml |
| 3 | Report endpoint paths — 4/8 paths wrong in Business_Flows | HIGH | Business_Flows, feature 13 |
| 4 | Report count — "six" text vs 8-table vs 9 actual | MEDIUM | Business_Flows (internal), feature 13 |
| 5 | CARD payment method — Business_Flows says active, all others say deferred | HIGH | Business_Flows, Glossary, Features_and_Screens, ERD |
| 6 | Cashier StartCook/MarkReady — listed active in doc 05, dead code per doc 08 | MEDIUM | Feature 05, feature 08, Business_Flows |
| 7 | Discount apply endpoint — 3 different paths across 3 docs | MEDIUM | Feature 05, feature 06, Business_Flows |
| 8 | Drag-drop floor plan editor — Business_Flows claims exists, others say deferred | HIGH | Business_Flows, Requirements, Features_and_Screens |
| 9 | Route prefix — `/api/tickets/` vs `/api/cashier/tickets/` | LOW-MEDIUM | Feature 05, feature 06, System_Overview |
| 10 | Manager FR count — header says 4, body lists 5 | LOW | Requirements.md (internal) |
| 11 | Uom type field — Glossary says absent, Business_Flows says typed | LOW | Glossary, Business_Flows |
| 12 | Report count — "six" vs 8 vs 9 across docs | LOW | Business_Flows (internal), feature 13, System_Overview |
| 13 | Menu search endpoint — Requirements says missing, others claim implemented | LOW-MEDIUM | Requirements, Features_and_Screens, Business_Flows |
| 14 | Subsystem 0 screen count — 9 vs 8 | LOW | Product_Brief, Features_and_Screens |

---

## RECOMMENDATION TIER

### Fix immediately (HIGH severity — will cause actual bugs/misunderstandings):
1. **INCONSISTENCY 1** — Update `Features_and_Screens.md` FE-41 to PARTIAL. Update `Business_Flows.md` to reflect actual LATE detection status (FE-computed, hardcoded 30-min, not BE-driven). Resolve the FE/BE threshold mismatch.
2. **INCONSISTENCY 3** — Fix 4 report endpoint paths in `Business_Flows.md` to match source code (`/api/reports/items`, `/api/reports/categories`, `/api/reports/top-sellers`, `/api/reports/revenue/detail`).
3. **INCONSISTENCY 5** — Remove "Card" from Business_Flows F1 Stage 5-7 payment methods list.
4. **INCONSISTENCY 8** — Remove drag-drop claim from Business_Flows F1 Stage 1; replace with "display-only layout configuration."

### Fix this sprint (MEDIUM severity):
5. **INCONSISTENCY 2** — Update `Logical_ERD.md` references from "ShiftSession" to "CashDrawerSession" to match `.dbml` and source code.
6. **INCONSISTENCY 4** — Fix "six" to "eight" (or "nine" if counting Item Sales Detail separately) in Business_Flows F3.
7. **INCONSISTENCY 6** — Update feature doc 05 endpoint table to annotate StartCook/MarkReady cashier endpoints as COMMENTED OUT / migrated.
8. **INCONSISTENCY 7** — Reconcile discount endpoint path across all three docs to match source code.
9. **INCONSISTENCY 13** — Clarify search mechanism (server-side search endpoint missing; clarify whether search is client-side filter).

### Fix when editing nearby (LOW severity):
10. **INCONSISTENCY 9** — Standardize route prefix description or explain why payment uses `/api/tickets/` instead of `/api/cashier/tickets/`.
11. **INCONSISTENCY 10** — Update Manager FR count from 4 to 5 in summary table.
12. **INCONSISTENCY 11** — Remove "typed as count/weight/volume" from Business_Flows Uom description.
13. **INCONSISTENCY 14** — Align Product_Brief Subsystem 0 count to 8 or add rounding explanation.
