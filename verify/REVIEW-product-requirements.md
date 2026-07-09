# Review: Product + Requirements Docs

**Reviewer:** DOC-REVIEW agent  
**Date:** 2026-07-05  
**Target files:** Product_Brief.md, Project_Introduction.md, Requirements.md, Features_and_Screens.md, KF1_StaffScheduling.md, KF2_SalesOperation.md, KF3_RestaurantConfig.md  
**Previous verify files exist at:** `docs/verify/*-verify.md` and `docs/verify/TODO-*.md` — this review covers cross-cutting issues between these 7 docs, not re-verifying individual doc accuracy (already done 2026-07-04).

---

## Critical Issues (P0 — phai sua)

### P0-1. KF2 US-OS-14: QR self-order user story NOT marked DEFERRED (internal contradiction)

**File:** `docs/01-requirements/use-cases/KF2_SalesOperation.md`  
**Evidence:**  
Line 129: `Note: Guest self-order (QR-based full ordering flow) is NOT implemented. Only Customer Display (table-mounted screen showing order status) exists.`  
Line 57: `US-OS-14 | La Order Staff, toi muon **tao QR cho khach tu order** tren Ticket dang OPEN (1 nut, moi lan bam sinh token moi, cu invalidate), de khach tu order tren thiet bi cua ho.`  

US-OS-14 is written as an active (non-struck-through) user story describing QR-based customer **self-order**, but the same document's note at line 129 says "Guest self-order (QR-based full ordering flow) is NOT implemented." Features_and_Screens FE-94 (Generate Customer Self-Order QR) is correctly struck through as DEFERRED. KF2 §3 UC-OD-15 says "(FE generates token, no dedicated BE endpoint)" — only a Customer Display token exists, not a full self-order flow.  

**Fix:** Either strike through US-OS-14 with `~~` or add `(DEFERRED — only Customer Display token exists)` to the user story text, matching the annotation style of other deferred features.

---

### P0-2. KF3 AI Manager user stories not marked DEFERRED (internal contradiction)

**File:** `docs/01-requirements/use-cases/KF3_RestaurantConfig.md`  
**Evidence:**  
§3 Use Cases Catalog (line 354-360): UC-AI-01 through UC-AI-06 are ALL marked `DEFERRED`.  
§2.2 Manager user stories (lines 148-165): US-MGR-RPT-12 through US-MGR-RPT-18 describe AI chat sidebar, NL questions, proactive low-stock alerts, end-of-day summary, RBAC enforcement. **None are struck through or marked DEFERRED**.  

The user stories appear active, but the use cases they map to are DEFERRED. Product_Brief, Requirements, and Features_and_Screens all confirm AI is DEFERRED.

**Fix:** Strike through US-MGR-RPT-12 to US-MGR-RPT-18 (or mark each with `(DEFERRED)`), consistent with how Requirements marks FR-MGR-03 and FR-MGR-14.

---

### P0-3. KF2 US-MGR-01: Real-time dashboard user story NOT marked DEFERRED (contradicts Requirements)

**File:** `docs/01-requirements/use-cases/KF2_SalesOperation.md`  
**Evidence:**  
Line 33: `US-MGR-01 | La Manager, toi muon **xem dashboard real-time** voi floor plan + active bills + doanh thu trong ngay + reservation sap toi...`  
Requirements.md FR-MGR-01: `(Live operational dashboard — DEFERRED. No dashboard endpoint or UI in v1.)` — **struck through**.  

The feature is NOT implemented per the source-of-truth Requirements doc, yet KF2 presents it as an active user story.

**Fix:** Strike through US-MGR-01 or add `(DEFERRED)` annotation, matching the Requirements treatment.

---

### P0-4. Product_Brief competitive landscape: AI listed as current differentiator when DEFERRED

**File:** `docs/00-product/Product_Brief.md`  
**Evidence:**  
Line 198: Competitive landscape table row `AI conversational | None | None | None | **Tool-bound LLM + RAG**`. This cell describes RPOM's AI capability as a current differentiator vs competitors.  

But Product_Brief itself says at line 133: "AI Operations Assistant — DEFERRED" and line 151: "AI Operations Assistant — conversational chat + proactive notifications — Deferred (beyond v1)."  

Listing AI in the competitive landscape as if it exists today is misleading. The differentiator is **planned** but not delivered.

**Fix:** Change the RPOM cell to `Planned (v2) — Tool-bound LLM + RAG` or annotate with `(DEFERRED)`. Alternatively, remove the AI row from the competitive landscape and note it separately as a future differentiator.

---

## High Issues (P1 — nen sua)

### P1-1. Screen count: Triple inconsistency between Product_Brief table, Product_Brief prose, and Features_and_Screens SC codes

**Files:** `docs/00-product/Product_Brief.md` + `docs/01-requirements/Features_and_Screens.md`

Three different numbers, all claiming to represent implemented screens:

| Source | Value | Detail |
|---|---|---|
| Product_Brief §4 table (sum of rows) | **73** | 9+17+15+8+14+10 |
| Product_Brief §4 prose (line 102) | **~66** | "~66 implemented screens" |
| Features_and_Screens SC codes (SC-001 through SC-414) | **64** | 6+18+16+10+14 |

**Per-subsystem breakdown of the mismatch:**

| Subsystem | PB table | FS SC count | Delta |
|---|---|---|---|
| Common/Shared | 9 | 6 | +3 |
| Master Data | 17 | 18 | -1 |
| POS | 15 | 16 | -1 |
| KDS | 8 | 10 | -2 |
| Cashier | 14 | 14 | 0 |
| Reporting | 10 | ~1 (WinReports multi-tab) | +9 |

The Reporting line is the worst: Features_and_Screens lists a single SC-118 (WinReports) containing 9 report tabs + Stock Alert + Ingredient Consumption. Product_Brief lists 10 screens. If counting each tab as a "screen", the other subsystems would also balloon.

**Fix:** Reconcile to ONE canonical count. Recommend using the Features_and_Screens SC-code count (64) as the single source of truth, and update Product_Brief prose + table to match. Explain what counts as a "screen" (FE route/window = 1 screen) to prevent future drift.

---

### P1-2. Requirements summary: Manager FR count says 4 but lists 5 active FRs

**File:** `docs/01-requirements/Requirements.md`  
**Evidence:**  
Line 229: `| FR — Manager (+ Staff self-service) | **4** |`  

But section A.5 lists **5 active (non-DEFERRED, non-REMOVED) Manager FRs**: FR-MGR-02, FR-MGR-04, FR-MGR-12, FR-MGR-13, FR-MGR-15. Count = 5.

**Fix:** Change summary count from 4 to 5. Also verify the "Total Functional Requirements" total (48 active FRs) which may also need incrementing.

---

### P1-3. KF3 summary: Owner user stories count "~35" but actual count is 41

**File:** `docs/01-requirements/use-cases/KF3_RestaurantConfig.md`  
**Evidence:**  
Line 454: `| **Owner** | ~35 | ~40 (all CRUD + config + inventory use cases) |`  

Actual count of `US-OWN-*` user story rows in KF3 §2.1:
- Spatial Layout (US-OWN-LT-01..06) = 6
- Menu Setup (US-OWN-MN-01..09) = 9
- Pricing (US-OWN-PR-01..04) = 4
- Tax (US-OWN-TX-01..02) = 2
- Payment (US-OWN-PY-01) = 1
- Shifts (US-OWN-SH-01) = 1
- Kitchen Stations (US-OWN-KS-01) = 1
- Printers (US-OWN-PT-01..04) = 4
- Cancellation (US-OWN-CR-01) = 1
- Discount (US-OWN-DC-01..03) = 3
- Inventory (US-OWN-IV-01..07) = 7
- Config (US-OWN-CF-01..02) = 2
**Total: 41**

41 vs "~35" is a 17% error, beyond reasonable approximation.

**Fix:** Update the count to `~41` (or compute the exact number) in the summary table. Also verify the "~60 use cases" total (currently 41+18+2+11 = 72).

---

### P1-4. FR-OWN-02 (PARTIAL) vs KF3 US-OWN-LT-03 (claims implemented): Cross-doc contradiction

**File:** `docs/01-requirements/Requirements.md` + `docs/01-requirements/use-cases/KF3_RestaurantConfig.md`

**Requirements FR-OWN-02 (line 29):** `[PARTIAL — ServiceChargePercent and ServiceChargeVatPercent fields exist on the Area entity and are snapshotted to tickets on open, but are NOT exposed through CreateArea or UpdateArea API handlers (seeder-only as of v2).]`

**KF3 US-OWN-LT-03 (line 47):** `La Owner, toi muon **configure ServiceChargePercent + ServiceChargeVatPercent cho tung Area** rieng biet, de ap dung phi dich vu + VAT tren SC phu hop tung khu.`

This user story describes the Owner actively configuring service charge percentages per area. But the API handlers do NOT expose these fields. The user story claims a feature that exists only in the data model (seeder-set), not in the UI/API.

**Fix:** Either (a) mark US-OWN-LT-03 as `[PARTIAL — data model exists, no API/UI for Owner management yet]` to match FR-OWN-02, or (b) if the API has since been updated, update FR-OWN-02's PARTIAL annotation.

---

### P1-5. KF2 US-MGR-02: Orphan user story with no matching FR

**File:** `docs/01-requirements/use-cases/KF2_SalesOperation.md`  
**Evidence:**  
Line 34: `US-MGR-02 | La Manager, toi muon **duyet discount dac biet** vuot muc cho phep cua Cashier, de kiem soat giam gia ngoai policy.`  

There is no corresponding FR in Requirements.md for "Manager approves special discounts above Cashier limit." No FR-MGR code covers this. The Feature_and_Screens FE list doesn't have this either. Requirements FR-CSH-06 says "only one policy at a time; remove first to switch" but references Cashier, not Manager approval.

Either this is a missing FR, or it's a feature that was cut. If cut, strike through US-MGR-02.

**Fix:** Add a matching FR to Requirements.md, or mark US-MGR-02 as REMOVED/DEFERRED with annotation.

---

## Medium Issues (P2 — can nhac)

### P2-1. Product_Brief table screen count errors vs Features_and_Screens detail

**File:** `docs/00-product/Product_Brief.md` §4 table (line 104), compared with `docs/01-requirements/Features_and_Screens.md` SC codes.

Detailed per-subsystem comparison:

| Subsystem | PB table | FS SC count | Issue |
|---|---|---|---|
| Common/Shared | 9 | 6 | PB overcounts by 3. FS has 6 SC codes (SC-001..006). Possibly counting static pages (403, ModuleSelection) differently. |
| Master Data | 17 | 18 | PB undercounts by 1. FS has 18 windows (SC-101..118). |
| POS | 15 | 16 | PB undercounts by 1. FS has 16 screens (SC-201..216). |
| KDS | 8 | 10 | PB undercounts by 2. FS has 10 screens (SC-301..310). |
| Cashier | 14 | 14 | Match. |
| Reporting | 10 | ~1 | PB overcounts. FS has 1 screen (SC-118 WinReports) with multiple tabs. |

**Fix:** Update Product_Brief table to match the Features_and_Screens SC-code counts (6, 18, 16, 10, 14, 1). The Reporting count needs explicit decision: count as 1 screen or count each report tab.

---

### P2-2. KF1: No explicit Lock/Unlock Account use case

**File:** `docs/01-requirements/use-cases/KF1_StaffScheduling.md`  
**Evidence:**

FR-OWN-11 requires: "lock/unlock" staff accounts. KF1 §3 Use Cases Catalog lists:
- UC-AC-04: Update Staff Account (`PUT /api/access/staff-accounts/{id:int}`)
- No separate UC for lock/unlock.

If lock/unlock is part of Update Staff Account (setting `IsLocked` field), it's functionally covered but not explicitly documented. If there IS a separate lock/unlock endpoint, it's missing from the UC catalog.

**Fix:** Either add a note to UC-AC-04 that it includes lock/unlock via IsLocked field, or add a new UC-AC-06 "Lock/Unlock Staff Account" if a dedicated endpoint exists.

---

### P2-3. FE-82 mapped to two different SC codes (duplicate mapping)

**File:** `docs/01-requirements/Features_and_Screens.md`  
**Evidence:**

Line 227: `| SC-105 | ...WinItem... | FE-11, **FE-81, FE-82**, FE-83 | Implemented |`  
Line 228: `| SC-107 | **WinUomConversion** — Per-item alternative units with conversion factor | **FE-82** | Implemented |`

FE-82 (unit conversion management) is mapped to BOTH SC-105 (WinItem, as embedded tab) and SC-107 (WinUomConversion, standalone window). This may be intentional (two entry points to the same feature), but it creates ambiguity in traceability — a reader could think FE-82 is doubly counted.

**Fix:** Annotate the SC-105 entry with `(embedded tab)` or SC-107 with `(standalone window)` to clarify both exist and are intentional.

---

### P2-4. Product_Brief cites AI as differentiator — mixed messaging with DEFERRED status

**File:** `docs/00-product/Product_Brief.md`  
**Evidence:**

- Line 133: "AI Operations Assistant — DEFERRED"
- Line 198: Competitive table shows AI as differentiator for RPOM
- Line 151: "AI Operations Assistant — Deferred (beyond v1)"

The Product_Brief positions AI as a key differentiator (competitive table, key capabilities, tech stack) but simultaneously says it's DEFERRED. This creates reader confusion: is AI part of RPOM v1 or not?

A reader scanning only the competitive table or key capabilities might believe AI is currently available.

**Fix:** Add explicit `(Deferred to v2)` footnote to the competitive table's AI row. In the Key Capabilities section (line 118), move AI to a separate "Future" subsection rather than listing it alongside v1 capabilities.

---

### P2-5. KF2 summary: "~59 user stories" — some count as active but are deferred

**File:** `docs/01-requirements/use-cases/KF2_SalesOperation.md`  
**Evidence:**

Line 331: `| **TOTAL** | **~59 user stories** | **~46 use cases** |`

But within the 59, US-OS-14 (self-order QR) is deferred, US-MGR-01 (dashboard) is deferred. The summary does not distinguish active vs deferred user stories, unlike Requirements.md which explicitly separates them.

**Fix:** Add a footnote: "~59 total, including ~2 deferred (US-OS-14, US-MGR-01)" or break the count into "active / deferred" columns.

---

## Low Issues (P3 — optional)

### P3-1. Minor: Product_Brief "~70 tables" vs System_Overview "~67 tables"

**File:** `docs/00-product/Product_Brief.md` line 254: "~70 tables across 10 domain areas"  
**Previously noted in Product_Brief-verify.md#L32:** "System_Overview §6.4 schema overview shows ~67 tables. Close enough."

Fine as-is ("~70" is approximate), but worth tracking if schema drifts.

---

### P3-2. Minor: Project_Introduction lists AI as a key feature (with (deferred) annotation) — ambiguous presentation

**File:** `docs/00-product/Project_Introduction.md`  
**Evidence:**

Lines 41-50 list "Key features of the system:" — AI Operations Assistant is item 5, marked `(deferred — not in v1)`. NextGuest is item 6, also marked deferred.

These are positioned as key features but are deferred. Consider moving them to a separate "Future Features" section for clarity, similar to Product_Brief's approach.

---

### P3-3. Minor: KF3 user stories count includes some user stories duplicated from KF1

US-OWN-SH-01 (Shift CRUD) appears in both KF1 (line 48) and KF3 (line 94). This is intentional (shift management belongs to both KF1 Staff & Shift Management and KF3 Restaurant Configuration), but it means the "total user stories" across all 3 KF docs double-counts ~10 shared stories.

Not a bug, but worth a note in each doc's summary that some user stories are shared across KFs.

---

### P3-4. Minor: KF2 kitchen use case UC-KT-07 "Mark Done" assigned to Order Staff, not Kitchen Staff

**File:** `docs/01-requirements/use-cases/KF2_SalesOperation.md`  
**Evidence:**  
Line 203: `| UC-KT-07 | Mark Done (READY → DONE) | **Order Staff** | POST /api/cashier/.../mark-done | MarkDoneOrderItem.Command |`

All other cooking status transitions (UC-KT-05 Start Cook, UC-KT-06 Mark Ready) are assigned to Kitchen Staff. Only Mark Done is assigned to Order Staff. This may be intentional (Order Staff marks items as served to customer), but it's inconsistent at a glance and worth a brief explanatory note.

---

### P3-5. Minor: KF1 UC count "~17 use cases" could be more precise

KF1 summary line 231: `| **TOTAL** | **19 user stories** | **~17 use cases** |`

Actual owned use cases: Owner 14 (UC-SH-01..05=5, UC-AC-01..05=5, UC-PM-01..07=7, minus 3 shared/overlaps? Let's count unique: 5+5+7 = 17) + Cashier 3 (UC-CD-01..03) = 20. But "~17" seems to exclude Login UCs (UC-LG-01..04 = 4). So it's 20 owned + 4 shared = 24 total, but summary says ~17. This is confusing.

**Fix:** Clarify whether shared UCs are included in the count. State explicitly: "17 owned by these actors (+ 4 shared login UCs)."

---

## Positive Findings (nhung cho lam tot)

1. **Reconciliation discipline** — All 7 docs carry a reconciliation banner with date (2026-07-04), status (Reconciled/Verified/Partially Reconciled), and what changed. This is excellent for traceability.

2. **DEFERRED annotation consistency** — Staff Scheduling DEFERRED is consistent across ALL 7 docs. Same for NextGuest. The cross-doc alignment on major deferrals is clean.

3. **PARTIAL/GAP transparency** — Requirements.md is remarkably honest about partial implementation (FR-OWN-02, FR-OWN-10, FR-OWN-12, etc.) and gaps (NFR-SEC-04). This prevents false expectations.

4. **Source-of-truth discipline** — Every doc explicitly names its source of truth (source code handlers + API endpoints). This is critical for a project where docs can drift from code.

5. **Traceability chains** — Requirements.md FRs cite Major Feature codes. Features_and_Screens FEs cite business flows. KF docs cite handler classes and endpoints. The traceability from business need to implementation is strong.

6. **Cross-referencing completeness** — Features_and_Screens Part 4 Cross-Reference Matrix maps FE codes to business flow codes (F1-F6, E1-E4). Requirements summary has a Traceability diagram. This connectivity is well-designed.

7. **Architecture decision logging** — Features_and_Screens Part 3 (Design Decisions Log) captures 19 confirmed decisions with TBD items. This prevents the same decisions being re-debated.

8. **Limitation documentation** — Project_Introduction §6.2 (LE-01 through LE-11) explicitly documents 11 limitations/exclusions. This is rare thoroughness for a capstone project and prevents scope creep arguments.

9. **KF2 note on Cashier-as-Order-Staff superset** — The explicit note "Cashier la *superset* cua Order Staff" with dual US-CSH-15/US-CSH-16 is clear and prevents role confusion.

10. **Permission model documentation** — KF1 §4's complete 55-permission catalog with group assignment and role defaults is thorough and aligns with the RBAC implementation pattern (flat permissions, per-account assignment).
