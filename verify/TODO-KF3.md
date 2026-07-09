# KF3 — Action Items & Gap Resolution

**Generated:** 2026-07-04
**Source:** `KF3-verify.md` findings

---

## P0 — Must Fix (blocks feature completeness)

### 1. Payment Method CRUD endpoints (US-OWN-PY-01)

**Problem:** PaymentMethod entity exists (`Rpom.Domain/Sales/PaymentMethod.cs`) but no ERP endpoints for Owner to manage (enable/disable) payment methods.

**Evidence:**
- Entity: `Rpom.Domain/Sales/PaymentMethod.cs` — fields `Id, Code, Name, IsActive, DisplayOrder`
- Codes enum: `Rpom.Domain/Sales/PaymentMethodCodes.cs` — `CASH`, `QR`
- No endpoint files under `Endpoints/Erp/` for payment methods
- No handler folders under `Rpom.Application/` for payment methods
- `Features_and_Screens.md` FE-16 marks as "Partial (data model exists)"

**Action needed:**
- [ ] Create `Endpoints/Erp/PaymentMethods/` with List, Get, Update endpoints (Update to toggle IsActive)
- [ ] Create `Rpom.Application/PaymentMethods/` with corresponding handlers
- [ ] Add permission codes: `payment_method:view`, `payment_method:manage`
- [ ] Add page code `nexterp.payment_methods` to Pages.cs
- [ ] Update KF3 doc use case catalog with new section and endpoints
- [ ] Update `Features_and_Screens.md` status from "Partial" to "Implemented"
- [ ] Update `Requirements.md` if needed

**Estimate:** ~0.5 day (simple CRUD, no complex logic)

---

## P1 — Should Fix (correctness / clarity)

### 2. Export Report — Verify Concrete Implementation

**Problem:** `IReportExportService` interface exists but concrete implementation in Infrastructure layer not verified.

**Evidence:**
- Interface: `Rpom.Application/Abstraction/Export/IReportExportService.cs`
- Endpoint: `Rpom.Api/Endpoints/Erp/Reports/ExportReportEndpoint.cs`
- No handler folder under `Rpom.Application/` — the endpoint may call the interface directly
- Cannot confirm if the service actually generates Excel/PDF files

**Action needed:**
- [ ] Search `Rpom.Infrastructure/` for `*Export*` or `*ReportExport*` files
- [ ] If missing, implement `IReportExportService` using ClosedXML (Excel) + QuestPDF or similar (PDF)
- [ ] If existing, no action required — just mark as verified

**Estimate:** 1-2 days (implementation) or 0.5h (verification)

### 3. Add GetPriceVariant to Use Case Catalog

**Problem:** `GET /api/price-variants/{id}` endpoint and `GetPriceVariant` handler exist but are not listed in the KF3 doc's pricing use case table (§3.I).

**Evidence:**
- Endpoint: `Rpom.Api/Endpoints/Erp/PriceVariants/GetPriceVariantEndpoint.cs`
- Handler: `Rpom.Application/PriceVariants/GetPriceVariant/GetPriceVariant.cs`
- Doc §3.I skips from UC-PR-06 (List) to UC-PR-07 (Create) — no Get

**Action needed:**
- [ ] Insert UC-PR-06b: "Get Price Variant" — `GET /api/price-variants/{id:int}` — `GetPriceVariant.Query`

### 4. Fix PrintTemplates Handler Path in Doc

**Problem:** Doc §3.N says `Rpom.Application/PrintTemplates/` but actual path is `Rpom.Application/Printing/`.

**Evidence:**
- `Rpom.Application/Printing/ListPrintTemplates/ListPrintTemplates.cs`
- `Rpom.Application/Printing/UploadPrintTemplate/UploadPrintTemplate.cs`
- `Rpom.Application/Printing/DeletePrintTemplate/DeletePrintTemplate.cs`

**Action needed:**
- [ ] Update KF3 doc §3.N section header to show `Rpom.Application/Printing/` instead of `Rpom.Application/PrintTemplates/`

### 5. Update Open Items Section in KF3 Doc

**Problem:** Doc §8 lists AI as "in development" but Requirements.md §A.5 explicitly marks AI as DEFERRED (no v1 implementation).

**Evidence:**
- Requirements.md FR-MGR-03: "AI Operations Assistant — DEFERRED. Domain entities exist but no API endpoints or chat UI in v1."
- Requirements.md FR-MGR-14: "AI proactive notifications — DEFERRED. No cron jobs or notification endpoints in v1."
- KF3 doc §8: "AI model integration — domain entities exist but LLM integration endpoints/handlers are in development."
- No AI endpoint or handler files exist anywhere in the source.

**Action needed:**
- [ ] Change §8 bullet from "in development" to "DEFERRED — entities exist, no endpoints or handlers in v1"
- [ ] Add explicit DEFERRED marker to UC-AI-01 through UC-AI-06

---

## P2 — Nice to Have (improvement)

### 6. Verify Export Implementation Deep-Dive

If export is found to be working in Infrastructure, no action needed. If not:
- [ ] Add to `TODO-KF3.md` as a P1 item for v1.1

### 7. Consider Payment Method Hard Delete

Currently PosTerminals and CustomerDisplays use `Inactivate` (soft-delete) pattern. For Payment Methods, consider whether Owner can hard-delete or only toggle `IsActive`. Recommendation: toggle only (consistent with other config entities).

---

## Summary

| Priority | Items | Target |
|---|---|---|
| P0 | 1 | Before v1 release |
| P1 | 4 | Before v1.1 |
| P2 | 1 | Future iteration |
