# DOC-REVIEW: Architecture Docs (System_Overview, TechStack, README)

**Review date:** 2026-07-05
**Reviewer:** DOC-REVIEW agent
**Files reviewed:**
- `/Users/tuyetlangsa/CapstoneProject/docs/05-architecture/System_Overview.md`
- `/Users/tuyetlangsa/CapstoneProject/docs/05-architecture/TechStack.md`
- `/Users/tuyetlangsa/CapstoneProject/docs/README.md`

**Cross-reference files used:**
- `/Users/tuyetlangsa/CapstoneProject/docs/01-requirements/Features_and_Screens.md`
- `/Users/tuyetlangsa/CapstoneProject/docs/03-processes/Business_Flows.md`
- `/Users/tuyetlangsa/CapstoneProject/docs/04-specs/AI_Operations_Assistant.md`
- `/Users/tuyetlangsa/CapstoneProject/docs/07-features/` (directory listing)
- Repository-level directory listing of `/Users/tuyetlangsa/CapstoneProject/docs/`

---

## Summary

| Category | Severity | Count |
|---|---|---|
| Internal Consistency | HIGH | 1 |
| Internal Consistency | MEDIUM | 1 |
| Cross-Doc Consistency | HIGH | 3 |
| Cross-Doc Consistency | MEDIUM | 6 |
| Completeness | HIGH | 3 |
| Completeness | MEDIUM | 1 |
| Accuracy | MEDIUM | 2 |
| Accuracy | LOW | 1 |

---

## 1. Internal Consistency

### 1.1 [HIGH] System_Overview: Contradictory report tab counts (6 vs 9)

System_Overview says **6 report tabs** at line 199 but **9 report types** at lines 132 and 287.

- Line 199 (in section 3, layered architecture, NextERP layer): `components/reports/ — 6 report tabs`
- Line 132 (section 1, flow description): `Báo cáo (9 loại): Revenue, DetailedRevenue, Item, Category, TopSeller, Shift, IngredientConsumption, StockAlert, ItemSalesDetail`
- Line 287 (section 4.1, NextERP module table): `Reports — ... 9 loại báo cáo`

The `6` at line 199 is stale and contradicts the explicit 9-item list at line 132.

**Fix:** Change line 199 from `6 report tabs` to `9 report tabs`, or remove the number entirely.

### 1.2 [MEDIUM] System_Overview: Report naming inconsistency within document

Line 132 lists `ItemSalesDetail` as a separate report type from `Item`. But line 287 says `Item` alone, and the Features_and_Screens SC-118 list includes both `Item Sales Detail` and `Item Report` as separate tabs. The naming is inconsistent even within System_Overview itself.

**Fix:** Standardize report naming. Use SC-118's naming as source of truth (most detailed).

### 1.3 System_Overview: Subsections consistent

Section 4.3 lists 11 domain aggregates. Section 4.4 lists 32 Application feature folders. Section 4.5 shows the dependency chain. These are internally consistent with each other.

### 1.4 TechStack: Internally consistent

TechStack.md is short and self-consistent. No contradictions found within the file.

### 1.5 README: Internally consistent

README.md is self-consistent. No contradictions found within the file.

---

## 2. Cross-Doc Consistency

### 2.1 [HIGH] System_Overview vs Features_and_Screens: Subsystem map mismatch

System_Overview section 4.3 defines **11 domain areas** (Access, Restaurant, Menu, Operations, Sales, Inventory, Reservation, Configuration, Ai, Audit, Common). Features_and_Screens defines **7 subsystems** (Common/Shared, Master Data Management, POS/Order Management, KDS, Cashier/Payment, Reporting & Analytics, Staff Scheduling [DEFERRED], NextGuest [DEFERRED]).

These are different classification schemes, but **the sets of entities they describe are different**:

- System_Overview groups Pricing entities (PriceTable, PriceVariant, PriceEntry, PriceVariantArea) inside the **Menu** domain area. README and Features_and_Screens treat **Pricing** as a separate domain (README line 35, Features_and_Screens SC-111/WinPricing).
- System_Overview has **Common** as a domain area (Entity, AggregateRoot, Result<T>, etc.). README does not list Common as a domain area.
- System_Overview does **not** have a separate Pricing domain area (entities live under Menu). README has Pricing as domain area #3.

**Count coincidence:** Both claim "11" but they are different sets of 11. README: Access, Menu & Catalog, Pricing, Restaurant, Sales, Operations, Inventory, Reservation, Configuration, Audit, AI. System_Overview: Access, Restaurant, Menu, Operations, Sales, Inventory, Reservation, Configuration, Ai, Audit, Common.

**Fix:** Align the domain area classification. Either:
(a) Add Pricing as a separate domain area in System_Overview section 4.3 (consistent with README and Features_and_Screens), or
(b) Remove Pricing as a separate area from README and merge it under Menu & Catalog (consistent with System_Overview).

### 2.2 [HIGH] Business_Flows vs System_Overview vs Features_and_Screens: Report count mismatch

| Document | Report count | Reports listed |
|---|---|---|
| System_Overview line 132 | **9** | Revenue, DetailedRevenue, Item, Category, TopSeller, Shift, IngredientConsumption, StockAlert, ItemSalesDetail |
| Features_and_Screens SC-118 | **9** | Revenue, Detailed Revenue, Item Sales Detail, Revenue by Category, Top Seller, Shift Report, Item Report, Ingredient Consumption, Stock Alert |
| Business_Flows F3 (lines 159-169) | **8** | Revenue, Detailed Revenue, Item, Category, Top Seller, Shift, Stock Alert, Ingredient Consumption |

Business_Flows lists 8 reports in its table but does not include ItemSalesDetail (or merges it under "Item Report"). The Business_Flows table has 8 rows; Features_and_Screens and System_Overview agree on 9.

**Fix:** Add the missing report (ItemSalesDetail / Item Report whichever is separate) to Business_Flows F3 table, or confirm the actual endpoint count and reconcile all three docs.

### 2.3 [HIGH] AI_Operations_Assistant.md vs other docs: Status label conflict ("Locked V1" vs "DEFERRED")

AI_Operations_Assistant.md line 5 says:
> `Status: Locked V1 — Capstone Spring 2026`

Every other document that references the AI Operations Assistant calls it **DEFERRED**:

| Document | Status of AI Operations Assistant | Line reference |
|---|---|---|
| AI_Operations_Assistant.md | "Locked V1 — Capstone Spring 2026" | Line 5 |
| Features_and_Screens.md | DEFERRED (FE-62, FE-96) | Lines 175-176 |
| Business_Flows.md | DEFERRED | Line 174 |
| System_Overview.md | DEFERRED | Lines 41, 77, 465 |

Furthermore, AI_Operations_Assistant.md section 14 (lines 646-661) provides a detailed implementation status table showing every implementation layer as `NOT YET`:
- AI service implementations: NOT YET
- AI tool executors: NOT YET
- AI API endpoints: NOT YET
- System prompt template: NOT YET
- Cron jobs (Worker): NOT YET

This creates an **internal inconsistency within AI_Operations_Assistant.md**: the header says "Locked V1" but the implementation table shows nothing has been built.

**Fix:** Change AI_Operations_Assistant.md header to `DEFERRED (V1 spec — not yet implemented)` to match every other document.

### 2.4 [MEDIUM] TechStack AI status vs System_Overview: DEFERRED not mentioned

TechStack.md section 2.1 line 9:
> `Anthropic Claude (Anthropic.SDK 5.4.2) — AI Operations Assistant — conversational AI, tool-using agent`

This describes AI as if it's active ("tool-using agent"). Neither "DEFERRED" nor "v2" nor "not yet implemented" appears in the description.

System_Overview (line 42, 77-78, 307, 465) explicitly marks AI as **DEFERRED** (domain entities exist, no endpoints/UI). Features_and_Screens also marks FE-62 and FE-96 as DEFERRED. AI_Operations_Assistant.md describes a v1 plan but the Features_and_Screens marks it DEFERRED — so even the AI spec is a plan document, not an implemented feature.

**Fix:** Add a status note to TechStack section 2.1 for the Anthropic Claude entry: "(DEFERRED — SDK imported, no endpoints/UI in v1)".

### 2.4 [MEDIUM] README references "Part A" and "Part B" for Business_Flows

README line 17:
> `03-processes/ — Business Flows (Part A: flow overviews · Part B: operational runbooks)`

But Business_Flows.md header (line 7) says:
> `Part A and Part B have been deduplicated — each business flow appears once.`

The README implies there are still two separate parts, but the actual document has already merged them.

**Fix:** Update README to say `Business Flows (consolidated)` or remove the Part A/Part B reference.

### 2.6 [MEDIUM] README lists NextGuest as a frontend app

README line 45:
> Frontends: **NextCashier / NextOrder / KDS** (Operations-Management-System-FE), **NextERP** (ERP web / admin), **NextGuest** (QR self-order).

This mentions NextGuest as a frontend app, implying it exists. But:
- System_Overview line 692: "Removed separate NextGuest app (QR payment handled within POS)"
- Features_and_Screens Subsystem 7: All NextGuest features are DEFERRED.
- System_Overview section 1 (line 27): "2 Frontend Apps + 1 Backend API" — NextGuest is not counted.

**Fix:** Either:
(a) Add a DEFERRED/not-implemented note to the NextGuest mention in README, or
(b) Remove NextGuest from the frontend list and add a footnote.

### 2.7 [MEDIUM] Counter switching: Features_and_Screens vs Business_Flows inconsistent procedure

Features_and_Screens.md FE-65 (line 47):
> "To change counters, user logs out and back in."

Business_Flows.md cross-cutting section (line 562):
> "The user must close the current CashDrawerSession and open a new one on the new Counter."

These describe different procedures:
- Features_and_Screens: full logout/login cycle
- Business_Flows: close session + open new session (no logout)

**Fix:** Determine the actual implementation behavior and align both documents. If a logout is required, Business_Flows should say so. If a session close is sufficient, Features_and_Screens should update.

### 2.8 [MEDIUM] Features_and_Screens cross-reference matrix: Missing F8-F10 flows

Features_and_Screens Part 4 cross-reference matrix (lines 386-407) maps FE features to Business Flows F1-F6 and E1-E4. Three implemented flows are **not referenced**:
- F8 — Order Item Lifecycle (StartCook/MarkReady/MarkDone/Cancel)
- F9 — Partial Send Order
- F10 — Damaged-Dish Refund

These flows have corresponding endpoints and are implemented in code. The cross-reference matrix should include them.

**Fix:** Add F8, F9, F10 rows to Features_and_Screens cross-reference matrix.

README line 45:
> Frontends: **NextCashier / NextOrder / KDS** (Operations-Management-System-FE), **NextERP** (ERP web / admin), **NextGuest** (QR self-order).

This mentions NextGuest as a frontend app, implying it exists. But:
- System_Overview line 692: "Removed separate NextGuest app (QR payment handled within POS)"
- Features_and_Screens Subsystem 7: All NextGuest features are DEFERRED.
- System_Overview section 1 (line 27): "2 Frontend Apps + 1 Backend API" — NextGuest is not counted.

**Fix:** Either:
(a) Add a DEFERRED/not-implemented note to the NextGuest mention in README, or
(b) Remove NextGuest from the frontend list and add a footnote.

---

## 3. Completeness

### 3.1 [HIGH] README missing two subfolders: `07-features/` and `verify/`

The README index table lists 9 sections (00-product through _archive). Two existing subfolders are **not listed**:

1. **`07-features/`** — Contains 14 feature specification files (01-access-authorization.md through 14-configuration-sync.md). This is a core content section.
2. **`verify/`** — Contains 16 verify reports and 16 TODO files from previous reconciliation passes.

Both folders exist in the filesystem and contain substantive content. The README should list them.

**Fix:** Add rows for `07-features/` and `verify/` to the README index table.

### 3.2 [HIGH] System_Overview: Missing Business Flow coverage

System_Overview section 5 ("Key Data Flows") contains sequence diagrams for only:
- 5.1: F2 — Dining Experience
- 5.2: Version Sync (cross-cutting, not a Business_Flow)
- 5.3: AI Operations Assistant (DEFERRED)
- 5.4: SePay Payment (sub-flow of F2)

Business_Flows defines **10 main/operational flows** + **4 exception flows** that are implemented in code:
- F1 (System Configuration) — no diagram
- F3 (Reporting & Analytics) — no diagram
- F4 (Open/Close Shift) — no diagram
- F5 (Item Out-of-Stock) — no diagram
- F6 (Table Reservation) — no diagram
- F8 (Order Item Lifecycle) — no diagram
- F9 (Partial Send Order) — no diagram
- F10 (Damaged-Dish Refund) — no diagram
- E1-E4 (Exceptions) — no diagram

System_Overview says "Key Data Flows" so it doesn't claim to cover all, but the coverage gap is large. At minimum, the document should list which flows are covered and reference Business_Flows.md for the rest.

**Fix:** Add a note at the beginning of section 5: "This section covers the most critical operational flows. See `docs/03-processes/Business_Flows.md` for the complete set (F1-F10, E1-E4)."

### 3.3 [MEDIUM] TechStack incomplete: Missing FE library versions

TechStack section 2.2 lists NEXT-ERP frontend dependencies but omits version numbers for some:
- Zustand: listed as "Zustand" without version. System_Overview says "Zustand 5".
- axios: no version number.

All other entries have version numbers (React 19, Vite 8, Tailwind CSS 4, Next.js 16).

**Fix:** Add version numbers: Zustand 5, axios (use actual version from package.json).

### 3.4 System_Overview: Completeness is good for an architecture document

Each subsystem is decomposed at 3 levels (FE modules, backend personas, domain aggregates). The technology stack is comprehensive. The data flows cover the critical F2 flow in appropriate detail.

---

## 4. Accuracy

### 4.1 [MEDIUM] README "11 domain areas" count — technically correct but misleading

README line 29 claims the backend is organized into **11 domain areas**. This count is coincidentally the same as System_Overview section 4.3, but the sets differ:

| README | System_Overview 4.3 |
|---|---|
| Access | Access |
| Menu & Catalog | Menu |
| Pricing | *(under Menu)* |
| Restaurant | Restaurant |
| Sales | Sales |
| Operations | Operations |
| Inventory | Inventory |
| Reservation | Reservation |
| Configuration | Configuration |
| Audit | Audit |
| AI | Ai |
| *(missing)* | **Common** |

README has Pricing as area #3 (System_Overview merges it into Menu). System_Overview has Common as area #11 (README omits it entirely). Both say "11" but the composition is different.

**Fix:** Either add "Common shared primitives" to the README list and merge Pricing into Menu & Catalog, or add Pricing as a separate section in System_Overview domain area list.

### 4.2 [MEDIUM] TechStack no verifiable source claim for testing stack

TechStack line 25 lists testing tools:
> `Testing | xUnit + Testcontainers.PostgreSql + FluentAssertions + NSubstitute + coverlet`

This was not verified against source code for this review. The claim should be verified against actual `.csproj` files in Rpom-backend.

**Verification needed:** Check `Rpom-backend/test/` directory or test project `.csproj` for these dependencies.

### 4.3 [LOW] README description of 00-product

README says `00-product/` contains "Product Brief, Project Introduction". This is accurate — both files exist in the directory.

### 4.4 README description of other sections

All other README descriptions verified accurate:
- `01-requirements/`: Contains Requirements.md, Features_and_Screens.md, use-cases/ directory — correct.
- `02-domain/`: Contains Glossary.md, Conceptual_ERD.md, Logical_ERD.md, Logical_ERD.dbml — correct.
- `03-processes/`: Contains Business_Flows.md — correct (one consolidated file).
- `04-specs/`: Contains Pricing.md, Versioning_Strategy.md, AI_Operations_Assistant.md, Business_Rules.md — correct.
- `05-architecture/`: Contains System_Overview.md, TechStack.md — correct.
- `diagrams/`: Contains .drawio files — correct.
- `06-design-history/`: Contains specs/ and plans/ subdirectories — correct.
- `_archive/`: Contains CSVs, txt files, SQL dump — correct.

---

## 5. Version Consistency

### 5.1 Version numbers match between System_Overview and TechStack

| Technology | System_Overview | TechStack | Match? |
|---|---|---|---|
| .NET | 10 | 10 | YES |
| EF Core | 10 | 10 | YES |
| MediatR | 12 | 12 | YES |
| FluentValidation | 11 | 11 | YES |
| Quartz.NET | 3 | 3 | YES |
| React | 19 | 19 | YES |
| Vite | 8 | 8 | YES |
| Tailwind CSS | 4 | 4 | YES |
| Zustand | 5 | *(no version)* | PARTIAL |
| Next.js | 16 | 16 | YES |
| PostgreSQL | 17 | 17 | YES |
| Anthropic.SDK | 5.4.2 | 5.4.2 | YES |

Only Zustand version is missing from TechStack.

### 5.2 Testing stack mentioned only in TechStack, not System_Overview

TechStack lists xUnit, Testcontainers, FluentAssertions, NSubstitute, coverlet. System_Overview has no testing section. This is acceptable (System_Overview does not claim to be exhaustive), but adding a brief testing mention to System_Overview would improve completeness.

---

## 6. Path Verification (README links)

All README relative paths verified against actual filesystem:

| README link | Path exists? |
|---|---|
| `00-product/` | YES |
| `01-requirements/` | YES |
| `02-domain/` | YES |
| `03-processes/` | YES |
| `04-specs/` | YES |
| `05-architecture/` | YES |
| `diagrams/` | YES |
| `06-design-history/` | YES |
| `_archive/` | YES |
| *(missing)* `07-features/` | EXISTS — NOT IN README |
| *(missing)* `verify/` | EXISTS — NOT IN README |

---

## 7. External Systems Verification

| External system | System_Overview claim | Verified? |
|---|---|---|
| SePay (QR Payment) | REST API webhook | Supported by Features_and_Screens FE-50, FE-51; Business_Flows F2 Phase 5; TechStack section 2.1. ACCURATE. |
| Anthropic Claude | REST API (SSE) via Anthropic.SDK 5.4.2, DEFERRED | Supported by TechStack section 2.1; AI_Operations_Assistant.md; Features_and_Screens FE-62 DEFERRED. ACCURATE (status is DEFERRED). |
| Printers (ESC/POS) | TCP/IP | Supported by Features_and_Screens FE-18, FE-47, FE-54; Business_Flows mentions print jobs. ACCURATE. |

---

## 8. Action Items (Prioritized)

### Must fix (HIGH severity):

1. **System_Overview line 199:** Change `6 report tabs` to `9 report tabs`.
2. **README:** Add entries for `07-features/` and `verify/` subfolders.
3. **README line 45:** Add DEFERRED note for NextGuest or remove from frontend list.
4. **Domain area alignment:** Decide whether Pricing is a separate domain area or merged under Menu — then align System_Overview section 4.3, README, and Features_and_Screens.

### Should fix (MEDIUM severity):

5. **AI_Operations_Assistant.md line 5:** Change "Locked V1" status to "DEFERRED" to match every other document.
6. **Business_Flows F3 table:** Cross-check with actual API endpoints. If 9 report types exist, add the missing one to the table.
7. **TechStack section 2.1:** Add "(DEFERRED — v2)" note to Anthropic Claude entry.
8. **TechStack section 2.2:** Add Zustand version (5) and axios version.
9. **README line 17:** Remove "Part A / Part B" reference, use "consolidated" instead.
10. **System_Overview section 5:** Add cross-reference to Business_Flows.md for flows not diagrammed.
11. **Features_and_Screens vs Business_Flows:** Resolve Counter switching procedure inconsistency (logout vs session close).
12. **Features_and_Screens cross-reference matrix:** Add F8, F9, F10 rows.

### Nice to fix (LOW severity):

10. **Zustand version** in TechStack: Add "5" to match System_Overview.
11. **Report naming** standardize across all three docs.

---

## Appendix: File Stats

| File | Lines | Est. words | Est. last modified |
|---|---|---|---|
| System_Overview.md | 693 | ~22,000 | 2026-07-04 |
| TechStack.md | 40 | ~600 | 2026-07-03 |
| README.md | 66 | ~2,500 | 2026-07-04 |
