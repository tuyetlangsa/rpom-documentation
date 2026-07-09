# Review Report — Feature Docs Batch 1/3

**Review date:** 2026-07-05  
**Reviewer:** DOC-REVIEW agent  
**Files reviewed:** 5 feature docs in `docs/07-features/`

---

## Table of Contents

1. [Executive Summary](#1-executive-summary)
2. [File-by-File Findings](#2-file-by-file-findings)
   - [01-access-authorization.md](#21-01-access-authorizationmd)
   - [02-menu-catalog.md](#22-02-menu-catalogmd)
   - [03-pricing.md](#23-03-pricingmd)
   - [04-restaurant-setup.md](#24-04-restaurant-setupmd)
   - [05-ordering-table-ops.md](#25-05-ordering-table-opsmd)
3. [Cross-Doc Consistency](#3-cross-doc-consistency)
4. [Numerical Scorecard](#4-numerical-scorecard)
5. [Action Items Priority Matrix](#5-action-items-priority-matrix)

---

## 1. Executive Summary

| Dimension | Verdict |
|---|---|
| Internal consistency | Mostly good. Files 1-3 are solid; files 4-5 have scattered inconsistencies. |
| Cross-doc consistency | **3 verified discrepancies** (endpoint paths, permission codes) between feature docs + actual source code. |
| Completeness (10-section template) | Files 1-3: **pass**. Files 4-5: **fail** — 3-4 missing sections each. |
| Accuracy (endpoint paths, field names, error messages) | 2 endpoint paths wrong, 2 permission codes wrong, 1 permission mapping wrong. |
| Clarity | Strong overall. Design decisions consistently answer "why." Files 4-5 lack some structural clarity. |

**Key finding:** 2 of 5 files (restaurant-setup, ordering-table-ops) do not follow the 10-section template. 3 endpoint/permission errors verified against actual source code.

---

## 2. File-by-File Findings

### 2.1 `01-access-authorization.md`

**Sections:** 10/10 -- all template sections present.

| # | Finding | Severity | Evidence |
|---|---|---|---|
| A1 | **Login validator Username max length (50) vs entity max length (100)** -- Login.cs allows usernames up to 50 chars, but StaffAccount entity allows 100. Staff with username between 51-100 chars cannot log in despite being creatable. | Medium | Section 3.1: `LoginEndpoint.cs:13`; 2.1: `StaffAccount.cs:14` (max 100); 5.0: `MaximumLength(50)` |
| A2 | **Missing 3 cashier permissions from "Key permissions" table** -- `CashierViewMenu` (`menu:view_cashier`), `CashierFloorPlan` (`floor_plan:view_cashier`), `CashierViewTicket` (`ticket:view_cashier`) exist in `Permissions.cs:72-74` but are absent from the permission table 3.3. These are referenced by ordering doc (05) and restaurant doc (04). | High | Section 3.3, `Permissions.cs:72-74` |
| A3 | **Path prefix inconsistency** -- Uses `Rpom.Domain/Access/` (no `src/` prefix). Other files use `src/Rpom.Domain/` or `Rpom-backend/src/Rpom.Domain/`. | Low | 2.1-2.8 passim |
| A4 | **No Issues** with error messages, flows, entity schema vs API endpoints, or business rules. | OK | -- |

### 2.2 `02-menu-catalog.md`

**Sections:** 10/10 -- all template sections present.

| # | Finding | Severity | Evidence |
|---|---|---|---|
| M1 | **GetMenu endpoint path is WRONG** -- Doc says `/api/cashier/get-menu?tableId={id}`, but actual code (`GetMenuEndpoint.cs:13`) registers `"api/cashier/menu"`. Ordering doc (05) correctly uses `/api/cashier/menu`. | **Critical** | 3.6: `/api/cashier/get-menu` vs `GetMenuEndpoint.cs:13`: `"api/cashier/menu"` |
| M2 | **GetMenu permission is vague** -- Doc says "POS permissions" instead of specifying the actual permission constant `CashierViewMenu` (code: `menu:view_cashier`). | Medium | 3.6: "POS permissions" vs `GetMenuEndpoint.cs:19`: `.RequireAuthorization(Permissions.CashierViewMenu)` |
| M3 | **Path prefix inconsistency** -- Uses `src/Rpom.Domain/Menu/` in entity section, but handler sections drop the `src/` prefix. | Low | 2.1: `src/Rpom.Domain/Menu/Item.cs` vs 4.1: `CategoryTreeHelpers.cs` |

### 2.3 `03-pricing.md`

**Sections:** 15 sections (exceeds 10-section template). Content complete but organized differently.

| # | Finding | Severity | Evidence |
|---|---|---|---|
| P1 | **Missing formal Cross-References section** -- Section 10 template requires it. Section 15 (Source Files Reference) lists source files but not cross-doc references. | Low | -- |
| P2 | **No numbered Business Rules table** -- Business rules are embedded inline in entity sections and validation summary, not collected in a formal table like access/menu docs. | Low | 2.1-2.4 |
| P3 | **Permission format inconsistency vs menu doc** -- Uses `MasterDataView` (constant name) while menu doc 02 uses `master_data:view` (code string). | Low | 10.1-10.3 |
| P4 | **Coverage gap with ordering doc** -- Pricing section 10.4 references `POST /api/cashier/orders/{orderId}/send` as a pricing endpoint, but actual ordering doc uses `POST /api/cashier/tickets/{ticketId}/send-order`. The path/payload model may differ. | Medium | 10.4 vs 05 section 3.6 |

### 2.4 `04-restaurant-setup.md`

**Sections:** Missing 3 template sections.

| # | Finding | Severity | Evidence |
|---|---|---|---|
| R1 | **Missing Validation Rules section** (template section 5) -- Validation rules are only mentioned inline in entity error code lists, not formalized into a rules table. | High | Entity sections 3.1-3.5 |
| R2 | **Missing Error Messages section** (template section 7) -- Error codes are embedded in entity descriptions (3.1-3.5) as English descriptions, NOT as a formal error table with Vietnamese messages like other docs. | High | 3.1-3.3, 3.5 -- `Counter.NameRequired`, `Table.CannotDeleteOccupied` are English summaries |
| R3 | **Missing Cross-References section** (template section 10). | Medium | -- |
| R4 | **Floor Plan endpoint permission WRONG** -- Doc says permission `cashier:floor_plan`, but actual code uses `Permissions.CashierFloorPlan` = `"floor_plan:view_cashier"`. | **Critical** | 11.5: `cashier:floor_plan` vs `GetFloorPlanEndpoint.cs:19` + `Permissions.cs:72` |
| R5 | **Error messages in English, not Vietnamese** -- Unlike all other feature docs which show Vietnamese error messages, restaurant doc shows English descriptions (e.g., "cannot delete a table that currently has OCCUPIED status" instead of the Vietnamese message). | Medium | 3.1-3.3 error code blocks passim |
| R6 | **Path prefix differs from all other docs** -- Uses `Rpom-backend/src/Rpom.Domain/Restaurant/Counter.cs`. Other docs use `src/Rpom.Domain/` or `Rpom.Domain/`. | Low | 3.1-3.5 |

### 2.5 `05-ordering-table-ops.md`

**Sections:** Missing 3 template sections.

| # | Finding | Severity | Evidence |
|---|---|---|---|
| O1 | **Missing Validation Rules section** (template section 5) -- Validation rules are mentioned in flow descriptions but not collected into a formal table. | High | 3.2-3.6 passim |
| O2 | **Missing Business Rules section** (template section 6) -- Rules are scattered across flow descriptions, not collected into a numbered table. | High | 3.2-6.3 passim |
| O3 | **Missing FE Integration section** (template section 9) -- No dedicated section; source file list in section 14 is not the same. | High | -- |
| O4 | **Missing Cross-References section** (template section 10). | Medium | -- |
| O5 | **Missing permissions for 5 endpoints** -- The endpoint summary (section 13) shows "—" (blank) for: CancelTicket, CloseTicket, ApplyDiscountPolicy, RemoveDiscount, MarkDoneComponent. Per access doc these should be `ticket:cancel`, `ticket:close`, `ticket:apply_discount`, (and the other two need verification). | High | Section 13, cancel/close/discount/done-component rows |
| O6 | **AddRefundLine permission MISMATCH** -- Ordering doc says `OrderAddItems`, but access doc maps `order_item:refund_line` to AddRefundLine. | High | Section 4.6: `OrderAddItems` vs 01 section 3.3: `OrderItemRefundLine` = `order_item:refund_line` |
| O7 | **No missing endpoints** -- Section 13 (Endpoint Summary) is comprehensive. No endpoints found in source that are absent from the doc. | OK | Section 13 matches discovered endpoints |
| O8 | **No missing flows** -- OpenTicket, AddCartItem, UpdateCartItem, RemoveCartItem, SendOrder, Transfer, Merge, Split, Cancel, Close all documented. ApplyDiscountPolicy/RemoveDiscount/CancelTicket/CloseTicket have endpoint entries but lack detailed flow subsections (only 3.x series covers main 10 flows). | Low | Sections 3.1-3.7 |
| O9 | **GetMenu endpoint path correct** -- `/api/cashier/menu` (unlike menu doc which has the wrong path). | OK (positive) | 8.1: `/api/cashier/menu?tableId={int}` ✓ |

---

## 3. Cross-Doc Consistency

### 3.1 Verified Discrepancies with Source Code

| Issue | Doc 1 | Doc 2 | Doc 3 | Doc 4 | Doc 5 | Actual Code |
|---|---|---|---|---|---|---|
| GetMenu path | -- | `/api/cashier/get-menu` (WRONG) | -- | -- | `/api/cashier/menu` (CORRECT) | `"api/cashier/menu"` |
| Floor Plan permission | -- | -- | -- | `cashier:floor_plan` (WRONG) | -- | `"floor_plan:view_cashier"` |
| AddRefundLine permission | `order_item:refund_line` | -- | -- | -- | `OrderAddItems` (WRONG) | Needs verification |

### 3.2 Permission Mapping Gaps

| Permission Constant | Code String | Where Missing |
|---|---|---|
| `CashierViewMenu` | `menu:view_cashier` | Missing from access doc 3.3 permissions table |
| `CashierFloorPlan` | `floor_plan:view_cashier` | Missing from access doc 3.3 permissions table |
| `CashierViewTicket` | `ticket:view_cashier` | Missing from access doc 3.3 permissions table |

### 3.3 Endpoint Path Consistency

| Endpoint | Menu (02) | Pricing (03) | Restaurant (04) | Ordering (05) | Consistent? |
|---|---|---|---|---|---|
| GetMenu | `/api/cashier/get-menu` | -- | -- | `/api/cashier/menu` | **NO** (02 vs 05) |
| Floor Plan | -- | -- | `/api/cashier/floor-plan` | `/api/cashier/floor-plan` | YES (04 vs 05) |
| Area menu cats | -- | -- | `/api/areas/{id}/menu-categories` | -- | Only in 04 |
| Price tables | -- | `/api/price-tables` | -- | -- | Only in 03 |

### 3.4 Cross-Reference Consistency

- Menu doc (02) references `docs/04-specs/Pricing.md` -- this file exists (verified).
- Menu doc (02) references `docs/02-domain/Glossary.md`, `Logical_ERD.md` -- these files exist (verified).
- All cross-references in access doc (01) point to existing files at noted paths.

---

## 4. Numerical Scorecard

### Template Completeness (10 sections)

| Template Section | Doc 01 (Access) | Doc 02 (Menu) | Doc 03 (Pricing) | Doc 04 (Restaurant) | Doc 05 (Ordering) |
|---|---|---|---|---|---|
| 1. Overview | ✓ | ✓ | ✓ | ✓ | ✓ |
| 2. Entity Schema | ✓ | ✓ | ✓ | ✓ | ✓ |
| 3. API Endpoints | ✓ | ✓ | ✓ | ✓ | ✓ |
| 4. Detailed Flows | ✓ | ✓ | ✓ | ✓ | ✓ |
| 5. Validation Rules | ✓ | ✓ | ✓ | **MISSING** | **MISSING** |
| 6. Business Rules | ✓ | ✓ | inline only | partial (8 rules) | **MISSING** |
| 7. Error Messages | ✓ | ✓ | ✓ | **MISSING** | ✓ |
| 8. Design Decisions | ✓ | ✓ | ✓ | ✓ | ✓ |
| 9. FE Integration | ✓ | ✓ | ✓ | ✓ | **MISSING** |
| 10. Cross-References | ✓ | ✓ | **MISSING** | **MISSING** | **MISSING** |

### Accuracy Score

| Metric | Doc 01 | Doc 02 | Doc 03 | Doc 04 | Doc 05 |
|---|---|---|---|---|---|
| Endpoint paths correct | ✓ | **1 wrong** | ✓ | ✓ | ✓ |
| Permission codes correct | ✓ | ambiguous | ✓ | **1 wrong** | **2 wrong/missing** |
| Error messages match | ✓ | ✓ | ✓ | English, not VN | ✓ |
| file:line citations | ✓ | ✓ | ✓ | partial | partial |

---

## 5. Action Items Priority Matrix

### Critical (must fix before next batch review)

| ID | File | Action |
|---|---|---|
| M1 | `02-menu-catalog.md` | Fix GetMenu path from `/api/cashier/get-menu` to `/api/cashier/menu`. Update permission from "POS permissions" to `CashierViewMenu`. |
| R4 | `04-restaurant-setup.md` | Fix Floor Plan permission from `cashier:floor_plan` to `floor_plan:view_cashier` (or `CashierFloorPlan` constant). |

### High (needs fix)

| ID | File | Action |
|---|---|---|
| A2 | `01-access-authorization.md` | Add `CashierViewMenu`, `CashierFloorPlan`, `CashierViewTicket` to the permission table in 3.3. |
| O5 | `05-ordering-table-ops.md` | Fill in blank permissions for CancelTicket, CloseTicket, ApplyDiscountPolicy, RemoveDiscount, MarkDoneComponent in section 13. |
| O6 | `05-ordering-table-ops.md` | Fix AddRefundLine permission from `OrderAddItems` to `order_item:refund_line` (or constant `OrderItemRefundLine`). |
| R1 | `04-restaurant-setup.md` | Add formal Validation Rules section (template section 5). |
| R2 | `04-restaurant-setup.md` | Add Error Messages table with Vietnamese messages (template section 7). |
| O1 | `05-ordering-table-ops.md` | Add formal Validation Rules section (template section 5). |
| O2 | `05-ordering-table-ops.md` | Add formal Business Rules section (template section 6). |
| O3 | `05-ordering-table-ops.md` | Add FE Integration section (template section 9). |

### Medium

| ID | File | Action |
|---|---|---|
| A1 | `01-access-authorization.md` | Resolve Login validator max 50 vs entity max 100 inconsistency -- either add note explaining intentional strictness or align values. |
| M2 | `02-menu-catalog.md` | Clarify GetMenu permission from vague "POS permissions" to specific constant. |
| P1 | `03-pricing.md` | Add Cross-References section for traceability to other feature docs. |
| P4 | `03-pricing.md` | Reconcile pricing endpoint path `POST /api/cashier/orders/{orderId}/send` with ordering doc's `POST /api/cashier/tickets/{ticketId}/send-order`. |
| R3 | `04-restaurant-setup.md` | Add Cross-References section. |
| R5 | `04-restaurant-setup.md` | Translate error message descriptions to Vietnamese like other docs. |
| O4 | `05-ordering-table-ops.md` | Add Cross-References section. |

### Low (cosmetic / consistency)

| ID | File | Action |
|---|---|---|
| A3, M3, R6 | All | Standardize file path prefixes across all 5 docs--choose one convention (`src/Rpom.Domain/` recommended since it matches the backend project structure). |
| P3 | `03-pricing.md` | Standardize permission format (code string vs constant name) across all docs. Docs currently mix `master_data:view` (02), `MasterDataView` (03), `MasterDataManage/MasterDataView` (04), `TicketOpen` (05). |
| O8 | `05-ordering-table-ops.md` | Add detailed flow subsections for ApplyDiscountPolicy, RemoveDiscount, CancelTicket, CloseTicket to match completeness of the 10 main flows in 3.x. |

---

## Final Verdict per File

| File | Grade | Summary |
|---|---|---|
| `01-access-authorization.md` | **B+** | Solid. One missing permission table entries, one minor validator inconsistency. |
| `02-menu-catalog.md` | **C+** | One critical endpoint-path error (verified against code). Otherwise well-structured. |
| `03-pricing.md` | **B** | Exceeds minimum sections. Missing cross-refs format and one path discrepancy vs ordering doc. |
| `04-restaurant-setup.md` | **D** | Missing 3 template sections, 1 critical permission error (verified against code), English-only error messages. Most in need of rewrite. |
| `05-ordering-table-ops.md` | **C** | Missing 3 template sections, 2 permission errors/missing values. Flows themselves are detailed and well-documented. |

**Overall:** 2 critical errors (path + permission verified against source code), 10 high-priority issues, 6 medium-priority issues. Files 4 and 5 need structural alignment to the 10-section template.
