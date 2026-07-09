# TODO — Business_Flows.md Fix Items

**Priority labels:** P0 = wrong/inaccurate (must fix), P1 = path/method nit (should fix), P2 = cosmetic/stale

---

## P0 — Inaccurate Status / Content

### [P0] F3 overview table status is wrong
- **What:** Says "Implemented (Reports + AI Chat)" but AI Operations Assistant is **DEFERRED** (no endpoints, handlers, or FE components exist)
- **Fix:** Change to "Partially implemented (reports only; AI Assistant deferred)" or similar
- **Cross-ref:** Requirements.md FR-MGR-03 correctly marked DEFERRED
- **File:** Business_Flows.md line 17

### [P0] F3 Main Flow describes AI as if implemented
- **What:** ~15 lines describe AI Assistant behavior (tool-bound, RAG-grounded, Vietnamese answers, sources cited)
- **Fix:** Remove all AI Assistant text from F3, or move to a "Deferred Features" section. Replace with note: "AI Operations Assistant is DEFERRED — see Requirements.md FR-MGR-03"
- **File:** Business_Flows.md lines 173-175

---

## P1 — Endpoint Path/Method Mismatches

### [P1] F1 — SetMenu configurator
- **Doc:** `POST /api/set-menus/{itemId}`
- **Code:** `PUT /api/items/{itemId}/set-menu`
- **Fix:** Update to `PUT /api/items/{itemId}/set-menu`

### [P1] F1 — Price Variants
- **Doc:** `POST /api/price-variants`
- **Code:** `POST /api/price-tables/{priceTableId}/variants`
- **Fix:** Update to `POST /api/price-tables/{priceTableId}/variants`

### [P1] F1 — Price Entries
- **Doc:** `POST /api/price-entries`
- **Code:** `PUT /api/price-variants/{priceVariantId}/entries`
- **Fix:** Update to `PUT /api/price-variants/{priceVariantId}/entries`

### [P1] F1 — Printer registration
- **Doc:** `POST /api/printers/register`
- **Code:** `POST /api/print/printers/register`
- **Fix:** Update to `POST /api/print/printers/register`

### [P1] F1 — Printer config
- **Doc:** `POST /api/printers/config`
- **Code:** `PUT /api/cashier/print-config`
- **Fix:** Update to `PUT /api/cashier/print-config`

### [P1] F1 — Create Staff Account
- **Doc:** `POST /api/staff-accounts`
- **Code:** `POST /api/access/staff-accounts`
- **Fix:** Update to `POST /api/access/staff-accounts`

### [P1] F1 — Staff Account Permissions
- **Doc:** `PUT /api/staff-accounts/{id}/permissions`
- **Code:** `PUT /api/access/staff-accounts/{id}/permissions`
- **Fix:** Update to `PUT /api/access/staff-accounts/{id}/permissions`

### [P1] E1 — Cancel Order Item path
- **Doc:** `POST /api/cashier/tickets/{id}/cancel-order-item`
- **Code:** `POST /api/cashier/tickets/{ticketId:long}/order-items/cancel`
- **Fix:** Update to `POST /api/cashier/tickets/{ticketId}/order-items/cancel`

### [P1] E3 — Merge Bills path
- **Doc:** `POST /api/cashier/tickets/{destinationId}/merge` with `{ sourceTicketId }`
- **Code:** `POST /api/cashier/tickets/merge` with `{ sourceTicketId, destinationTicketId }`
- **Fix:** Update to `POST /api/cashier/tickets/merge` with body `{ sourceTicketId, destinationTicketId }`

### [P1] E4 — Split Bill paths
- **Doc preview:** `GET /api/cashier/tickets/{id}/split-preview`
- **Code:** `POST /api/cashier/tickets/split/preview`
- **Doc split:** `POST /api/cashier/tickets/{id}/split`
- **Code:** `POST /api/cashier/tickets/split`
- **Fix:** Update both paths

---

## P2 — Notable Observations

### [P2] F8 — Cashier StartCook endpoint commented out
- The `Cashier/Tickets/StartCookOrderItemEndpoint.cs` is **completely commented out** (inactive)
- The doc claims Order Staff can start-cook via this endpoint, but it's disabled
- **Fix:** Either note that only Kitchen can StartCook, or re-enable the endpoint
- Also applies to `Cashier/Tickets/MarkReadyOrderItemEndpoint.cs`

### [P2] F8 — "POST /api/cashier/tickets/{id}/mark-ready" endpoint
- Doc claims `POST /api/cashier/tickets/{id}/order-items/mark-ready` exists for Order Staff
- Code: Cashier version is commented out. Only `Kitchen/MarkReadyOrderItemEndpoint` is active
- Same resolution as above

### [P2] F8 Status colors table
- The table shows FE color conventions (Gray/Orange/Blue/Green/Red)
- Not verified against FE code. If wrong, remove or note as approximate.

### [P2] F1 Stage 8 — Role dropdown values
- Doc says "Role from the dropdown (Owner / Manager / Cashier / Order Staff / Kitchen Staff, or custom)"
- The actual role enum appears to be OWNER, MANAGER, ADMIN_VENDOR + custom (from KF3)
- Should verify and align

---

## Summary Statistics

| Priority | Count |
|---|---|
| P0 (wrong) | 2 |
| P1 (path nit) | 10 |
| P2 (observation) | 4 |
| **Total** | **16** |

---

**Generated:** 2026-07-04
**Based on:** Verification against Application handlers, API endpoints, Domain entities, FE code
