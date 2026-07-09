# Process & Specs Cross-Document Review

**Review date:** 2026-07-05
**Reviewer:** DOC-REVIEW agent
**Files reviewed:**
1. `/docs/03-processes/Business_Flows.md` (v4, 2026-07-04)
2. `/docs/04-specs/Pricing.md` (2026-07-04)
3. `/docs/04-specs/Versioning_Strategy.md` (2026-07-04)
4. `/docs/04-specs/AI_Operations_Assistant.md` (2026-07-03)
5. `/docs/04-specs/Business_Rules.md` (2026-07-04)

---

## Critical

None found. No blocking inconsistency that would cause runtime failure or data loss.

---

## High

### H1. Discount apply endpoint mismatch: Business_Flows vs Pricing.md

**Files:** `Business_Flows.md:115` vs `Pricing.md:454`
**Severity:** High — a developer implementing the discount-apply feature will find two different endpoint paths and may implement the wrong one.

**Business_Flows** (F2, Phase 5):
```
POST /api/cashier/tickets/{id}/apply-discount
```

**Pricing.md** (§12.3, Manual apply):
```
POST /api/cashier/tickets/{ticketId}/discount-policy
```

Both describe the same operation (manually applying a discount policy to a ticket). The endpoint paths are different (`apply-discount` vs `discount-policy`). The Pricing version more accurately reflects the implementation pattern (accepting `{ discountPolicyId: int }` in the body). The handler file referenced in the codebase (`ApplyDiscountPolicy`) also supports the Pricing.md name.

**Recommended fix:** Reconcile to a single path. Prefer the Pricing.md version (matching the handler name `ApplyDiscountPolicy`) and update Business_Flows.

---

### H2. AI Operations Assistant permission names don't follow Business_Rules BR-C008 pattern

**Files:** `AI_Operations_Assistant.md` (§5, §8) vs `Business_Rules.md` (§1.4, BR-C008)
**Severity:** High — AI tools may not integrate with the RBAC system if permission strings are incompatible.

**Business_Rules BR-C008:** Permission codes follow the pattern `{aggregate}:{action}` (e.g. `ticket:open`, `order:send_kitchen`).

**AI_Operations_Assistant** (§5 all tools): Uses `VIEW_SALES_REPORT`, `VIEW_INVENTORY`, `VIEW_SCHEDULE`, `VIEW_SHIFT_REPORT`, `VIEW_DOCS`.

These naming conventions are incompatible with the `{aggregate}:{action}` pattern. The AI tool permissions appear designed for a different permission enumeration scheme.

**Impact:** If the AI tool middleware checks against Permissions.cs (which uses `aggregate:action`), the `VIEW_*` strings will never match, and all AI tools will return permission errors regardless of the caller's actual role. Conversely, if the AI bypasses the standard RBAC, the permission check is a no-op.

**Recommended fix:** Either (a) map AI tool permissions to the `{aggregate}:{action}` pattern (e.g. `report:revenue` for `getSalesByPeriod`, `inventory:view` for `getStockLevel`), or (b) document explicitly in both documents that AI tools use a separate flat-permission scheme that coexists with the standard pattern. If (b), add the AI permission strings to `Permissions.cs` or document where they are stored.

---

### H3. Business_Rules mentions 9 report handlers; Business_Flows lists only 8 report endpoints

**Files:** `Business_Flows.md` (§F3, table) vs `Business_Rules.md` (§16)
**Severity:** High — silent gap: one report exists in code but is undocumented in the flow.

**Business_Rules** (§16): "9 report handlers are implemented (RevenueReport, ShiftReport, CategoryReport, ItemReport, **ItemSalesDetail**, IngredientConsumption, TopSellerReport, StockAlertReport, DetailedRevenueReport)."

**Business_Flows** (F3 table): Lists 8 reports. Missing: **ItemSalesDetail** (or it is conflated with "Item Report").

If `ItemSalesDetail` is a separate endpoint (e.g. `GET /api/reports/item-sales-detail`), it is missing from Business_Flows. If it is the same as "Item Report", the Business_Rules list is duplicative.

**Recommended fix:** Either add the missing report to the F3 table in Business_Flows, or clarify in Business_Rules that `ItemSalesDetail` is the same as "Item Report" (with a merge note).

---

## Medium

### M1. "DEFERRED" vs "Locked V1" — status terminology for AI Operations Assistant

**Files:** `Business_Flows.md:174` vs `AI_Operations_Assistant.md:4`
**Severity:** Medium — confusing to readers about build intent.

**Business_Flows** (F3): "AI Operations Assistant is DEFERRED — see Requirements.md FR-MGR-03. No code exists for this feature in the current release."

**AI_Operations_Assistant** (header): "Status: Locked V1 — Capstone Spring 2026" with detailed sprint plan (Sprints 4-7: tool layer, chat UI, RAG, proactive triggers, eval).

Both documents agree the code is not yet implemented (AI spec §14 shows 6/11 layers "NOT YET"). However, the word "DEFERRED" in Business_Flows implies the feature has been pushed to a future release, while the AI spec treats it as a V1 feature with a concrete build plan. The AI spec describes building the entire feature within the current capstone lifecycle.

**Recommended fix:** Replace "DEFERRED" in Business_Flows with a more precise phrase such as "AI Operations Assistant is **specified but not yet implemented** (planned for Sprint 4-7)." Add a brief status summary matching the AI spec's §14.

---

### M2. F1 configuration rules lack BR numbers (Business_Flows → Business_Rules gap)

**Files:** `Business_Flows.md` (F1 Business Rules section) vs `Business_Rules.md`
**Severity:** Medium — configuration rules cited in the flow are not traceable to formal rule IDs.

Business_Flows F1 lists explicit business rules (Counter → Area dependency, spatial hierarchy, menu_path visibility, Choice Category before Set Menu, etc.) with error codes (e.g. `AreaErrors.CounterNotFound`), but **none of these have BR numbers** in Business_Rules.md.

Business_Rules.md has a gap: there are no BR entries for:
- Counter → Area hierarchy rules
- Counter → Area → Table spatial hierarchy definition
- Area menu_path visibility rules (ancestor inclusion)
- Choice Category before SET_MENU ordering rule
- Predefined system role immutability

These are genuine business rules (constraints/definitions) that should be in Business_Rules.md.

**Recommended fix:** Add new BR entries (e.g. BR-265 onward) for F1 configuration rules, cross-referencing the error codes (`AreaErrors.CounterNotFound`, etc.).

---

### M3. AI spec RAG indexes Glossary §8 Business Rules but separate Business_Rules.md exists

**Files:** `AI_Operations_Assistant.md` (§6) vs `Business_Rules.md`
**Severity:** Medium — RAG may index a different or smaller set of business rules than the comprehensive Business_Rules.md.

AI_Operations_Assistant.md §6 table lists "RPOM_Glossary.md §8 Business Rules" (~70 chunks) as a RAG source. However, a separate comprehensive `Business_Rules.md` (04-specs) exists with ~165+ verified rules (BR-111 through BR-264 + BR-C* rules).

If the Glossary's §8 contains only a subset, the AI will be unaware of the full rule set. If the glossary is stale, the AI may serve incorrect answers. If the glossary is redundant with `Business_Rules.md`, maintenance burden doubles.

**Recommended fix:** Clarify the relationship between the two documents. If Business_Rules.md is the authoritative source, the RAG pipeline should index it instead of (or in addition to) the Glossary §8. Update AI_Operations_Assistant.md §6 accordingly.

---

### M4. Business_Flows error codes referenced but not in Business_Rules

**Files:** `Business_Flows.md:64` (`AreaErrors.CounterNotFound`) vs `Business_Rules.md`
**Severity:** Medium — error code cited in flow is not formally catalogued.

Business_Flows F1 Business Rules references `AreaErrors.CounterNotFound` but this error code does not appear in Business_Rules.md's enumeration. The document claims reconciliation against actual handler code, so either the handler doesn't exist, or the error code was added after Business_Rules was last reconciled.

**Recommended fix:** Either add the error code as a new rule in Business_Rules.md, or update Business_Flows to match what Business_Rules actually documents.

---

### M5. Business_Flows F8 does not cover Component-level operations for set-menu

**Files:** `Business_Flows.md` (§F8)
**Severity:** Medium — F8 lifecycle covers OrderItem only, but F2 and Business_Rules mention Component-level tracking (MarkReadyComponent, MarkDoneComponent) that isn't reflected in the lifecycle diagram.

Business_Flows F2 Phase 3 mentions "the Kitchen can use `MarkReadyComponent` for set menu components" (line 101). Business_Rules BR-168-172 cover set-menu selection rules. But F8's lifecycle diagram and endpoint table only cover OrderItem-level operations (StartCook, MarkReady, MarkDone, Cancel). There is no separate lifecycle for set-menu components.

If component-level tracking exists in code, F8 should document it. If not, the mention in F2 is a dangling reference.

**Recommended fix:** Either add Component-level lifecycle endpoints to F8, or clarify in F2 that `MarkReadyComponent` is a UI convenience that marks all items within a component simultaneously (not a distinct status), and remove the term from F2 if it doesn't exist in code.

---

## Low

### L1. Business_Flows v4 title "fix 2" lacks changelog

**File:** `Business_Flows.md:4`
**Severity:** Low

The version line reads "v4 — *Reconciled 2026-07-04 (fix 2)*" with no explanation of what fix 1 or fix 2 addressed. A brief changelog or link to the diff would help readers understand what changed since v3.

---

### L2. "LATE" flag on KDS mentioned without endpoint or spec

**File:** `Business_Flows.md:102`
**Severity:** Low

Business_Flows F2 Phase 3: "The KDS detects delayed items via polling — any item exceeding expected prep time is flagged LATE (derived, not stored)."

The LATE flag is described as "derived, not stored" but (a) no endpoint for polling delayed items is specified, (b) no expected-prep-time configuration or default is documented anywhere, and (c) no business rule in Business_Rules.md mentions LATE detection or prep-time expectations.

**Recommended fix:** Either (a) add an explicit note that LATE detection is a UI-only concept (FE calculates from `SentAt` vs current time) or (b) add a brief spec section documenting the derivation logic.

---

### L3. UomConversion CRUD in Versioning matrix but absent from Business_Flows

**File:** `Versioning_Strategy.md:683` (section 17 matrix) vs `Business_Flows.md`
**Severity:** Low

The Versioning Bump Full Matrix includes `UomConversion CRUD` → `MENU` scope but Business_Flows F1 Stage 2 only mentions creating Units of Measurement via `POST /api/uoms`. UomConversion (conversion rates between UOMs) is not documented in the flows. If it exists in code, the flow should mention it.

---

### L4. Versioning mentions pgvector for Postgres but RPOM may use SQL Server

**File:** `Versioning_Strategy.md` (§4, §8)
**Severity:** Low — may cause confusion if a developer sets up the wrong DB.

Versioning_Strategy.md consistently references **Postgres** (`ON CONFLICT DO UPDATE`, `pgvector`). The AI spec also references Postgres. The memory file context notes that F2TECH projects use SQL Server but doesn't specify RPOM's DB. If RPOM uses Postgres, this is fine. If RPOM uses SQL Server, the `ON CONFLICT` UPSERT pattern and `vector(1536)` column type are not compatible and would need rewriting.

This is a "known" issue since the documents are consistent with each other (both reference Postgres), but the mismatch with the environment-available MCP tool (`mcp__f2tech-sql`) which connects to SQL Server is worth noting.

---

### L5. Business_Rules BR-119 nuance: permission-gated, not restricted to opener

**File:** `Business_Rules.md` (§2, BR-119)
**Severity:** Low — correctly documented as nuance, but may surprise readers.

BR-119 says "Only the opener or a manager may close the cash drawer" but the verification note clarifies: "cash_drawer:close permission gates the close endpoint; handler does not restrict to opener specifically — any permission-holder can close." This is a gap between the spec statement and code behavior that should be resolved (either by fixing the handler or updating the rule text).

---

### L6. Versioning event "Item Availability TOGGLE" listed as not yet implemented

**File:** `Versioning_Strategy.md` (§6 MENU events, item #27)
**Severity:** Low — accurate as of reconciliation.

The MENU bump table lists event #27 "Item Availability TOGGLE" as "Chưa implement — handler chưa tồn tại." Business_Flows F5 describes this flow using `POST /api/kitchen/items/{itemId}/lock-area` and `POST /api/kitchen/items/{itemId}/unlock-area`. If these endpoints exist in code, the versioning bump for them should also exist. If they don't exist, Business_Flows should mark F5 as not yet implemented.

---

### L7. Versioning CONFIG scope bump described but no CONFIG events in Business_Flows

**File:** `Versioning_Strategy.md` (§6 CONFIG, §17 matrix) vs `Business_Flows.md`
**Severity:** Low

`UpdateRoundingConfig` is listed in the full matrix as bumping CONFIG scope, but no rounding-config endpoint or flow appears in Business_Flows. This is an administrative feature outside the main flows, so the omission is understandable. Consider a brief mention in F1 or in the Cross-Cutting section.

---

## Positive

### P1. Pricing resolution consistency across documents

**Files:** `Pricing.md` (§8) vs `Versioning_Strategy.md` (§6 PRICING)
**Positive:** The most-specific-wins resolution algorithm (specificity 0→3, computed from Time×Day×Area dimensions) is described in Pricing.md and consistently referenced by Versioning_Strategy.md PRICING bump events (#5-9: PriceVariant/Entry CRUD). The bump-on-save contract is explicitly confirmed in Pricing.md §15.1: "mọi CRUD handler bump `VersionScopes.Pricing`."

---

### P2. Versioning bump matrix comprehensively covers all Business_Flows handlers

**Files:** `Versioning_Strategy.md` (§17) vs `Business_Flows.md` (all flows)
**Positive:** Every write handler mentioned in Business_Flows (OpenTicket, CloseTicket, MergeTicket, SplitTicket, AddCartItem, SendOrder, StartCook, MarkReady, MarkDone, CancelOrderItem, TransferTable, AcquireTableLock, ReleaseTableLock, CancelTicket, CreateReservation, etc.) appears in the Full Matrix (§17) with the correct scope bumps. No handler mentioned in flows is missing from the matrix.

---

### P3. Business_Rules verification status is transparent and well-documented

**File:** `Business_Rules.md` (§18 summary)
**Positive:** Every rule is consistently marked "Verified" / "Not found in code" / "nuance" with file references. The summary table (§18) provides a clean overview: ~165 verified rules, ~20 from spec not yet in code. This transparency builds reader trust. The BR-xxx numbering is preserved for traceability even when rules are superseded.

---

### P4. Cross-doc entity names are consistent

**Files:** All five
**Positive:** Entity names are used consistently: `PriceTable`, `PriceVariant`, `PriceEntry`, `Ticket`, `Order`, `CartItem`, `OrderItem`, `ItemAreaLock`, `CashDrawerSession`, `DiscountPolicy`, `TicketInvoice`. No case or naming mismatches across documents. The `PascalCase` convention from memory rules is followed everywhere.

---

### P5. Polling-based sync consistently referenced

**Files:** `Business_Flows.md` (Cross-Cutting), `Versioning_Strategy.md` (all), `Pricing.md` (§15.1)
**Positive:** All three documents consistently reference the polling-based version sync approach (no WebSocket). Business_Flows lists the scopes and intervals, Versioning_Strategy specifies the `domain_versions` table and bump rules, and Pricing.md confirms that each CRUD handler bumps `Pricing` scope. No document claims WebSocket/SignalR exists.

---

### P6. F7 Staff Scheduling consistent "not implemented" across all documents

**Files:** `Business_Flows.md:295-303` vs `Business_Rules.md` (§17, BR-248-264)
**Positive:** All three mentions of Staff Scheduling (F7) are consistent: Business_Flows explicitly states "[NOT IMPLEMENTED]" with a list of absent entities; Business_Rules marks all 14 BR-248→264 rules as "Not found in code." No document claims this feature is implemented or partially implemented.

---

### P7. E5 Reopen Bill removal propagated correctly

**Files:** `Business_Flows.md:522-533`
**Positive:** The removal of E5 (Reopen Bill) is clearly documented with a "REMOVED" strikethrough header and replacement workflows. The closed/cancelled terminal state is consistently enforced in Business_Rules (BR-C005: "A closed or cancelled ticket is terminal. No mutation is permitted.") and Business_Flows (Cross-Cutting Edge Case Patterns: "Closed bill needs correction — Cannot reopen").

---

## Summary

| Severity | Count | Key issues |
|---|---|---|
| **Critical** | 0 | — |
| **High** | 3 | Discount apply endpoint mismatch (H1); AI permission naming incompatible with RBAC pattern (H2); Missing 9th report endpoint in flows (H3) |
| **Medium** | 5 | "DEFERRED" vs "Locked V1" terminology (M1); F1 config rules lack BR numbers (M2); RAG indexes Glossary BR not Business_Rules.md (M3); Error codes undocumented (M4); Set-menu component lifecycle not in F8 (M5) |
| **Low** | 7 | Changelog missing (L1); LATE flag underspecified (L2); UomConversion undocumented in flows (L3); Postgres vs SQL Server (L4); BR-119 nuance (L5); Item Availability toggle hammer (L6); RoundingConfig undocumented (L7) |
| **Positive** | 7 | Pricing resolution consistency (P1); Full coverage of versioning bumps (P2); Verification transparency (P3); Entity name consistency (P4); Polling sync consensus (P5); Scheduling "not implemented" consensus (P6); E5 removal propagation (P7) |

**Top actionable items (in priority order):**
1. Reconcile the discount apply endpoint path (H1) — pick one path, update the other document.
2. Resolve AI permission naming to match (or be documented as separate from) the `{aggregate}:{action}` pattern (H2).
3. Either add ItemSalesDetail to Business_Flows F3 or merge it with Item Report (H3).
4. Add F1 configuration BR numbers to Business_Rules.md (M2).
5. Clarify the RAG indexing source (Glossary vs dedicated Business_Rules.md) in the AI spec (M3).
