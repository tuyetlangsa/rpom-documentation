# REVIEW: Feature Docs Batch 3/3

**Reviewer:** DOC-REVIEW agent  
**Date:** 2026-07-05  
**Files reviewed:** `10-inventory.md`, `11-reservation.md`, `12-printing-devices.md`, `13-reports-analytics.md`, `14-configuration-sync.md`

---

## Summary of Findings

| Severity | Count |
|---|---|
| CRITICAL | 0 |
| MAJOR | 1 (endpoint path inaccuracies) |
| MINOR | 5 |
| NOTE | 3 |

---

## 10-inventory.md

### MAJOR: Endpoint paths in Section 10.6 do not match actual source code

The "Ingredient Lock" and "System-triggered" endpoint tables list paths that are incorrect. Actual paths from source (verified against `Rpom.Api/Endpoints/Kitchen/*.cs`):

| Doc claims | Actual source path |
|---|---|
| `POST /api/kitchen/lock-ingredient` | `POST /api/kitchen/ingredients/{itemId}/lock` (`LockIngredientEndpoint.cs:13`) |
| `POST /api/kitchen/unlock-ingredient` | `POST /api/kitchen/ingredients/{itemId}/unlock` (`UnlockIngredientEndpoint.cs:12`) |
| `GET /api/kitchen/ingredient-locks` | `GET /api/kitchen/ingredient-locks` (`GetIngredientLocksEndpoint.cs:13`) -- CORRECT |
| `POST /api/kitchen/lock-item-area` | `POST /api/kitchen/items/{itemId}/lock` (`LockItemAreaEndpoint.cs:13`) |
| `POST /api/kitchen/unlock-item-area` | `POST /api/kitchen/items/{itemId}/unlock` (`UnlockItemAreaEndpoint.cs:13`) |
| `POST /api/kitchen/start-cook` | `POST /api/kitchen/order-items/start-cook` (`StartCookOrderItemEndpoint.cs:13`) |
| `POST /api/kitchen/start-cook-component` | `POST /api/kitchen/order-item-components/start-cook` (`StartCookComponentEndpoint.cs:13`) |
| `POST /api/kitchen/process-return` | `POST /api/kitchen/order-items/{orderItemId}/process-return` (`ProcessReturnItemEndpoint.cs:13`) |

**Impact:** Developers referencing the Inventory doc for kitchen endpoint paths will get HTTP 404. The Kitchen doc (`08-kitchen-kds.md`) has the correct paths.

### MINOR: Reason validation missing error code

Section 10.4.1 (line 272) states: `Reason` max 500 characters. However, the error codes table (lines 274-280) has no `StockMovement.ReasonTooLong` or equivalent code. The validator enforces this but there is no documented error for the client to handle.

### Source verification: PASS

- `StockMovement.cs` line 8-12 XML doc confirmed: append-only, signed qty, no-reversal. ✅
- `ItemStock.cs` fields match doc exactly. ✅
- `BomLine.cs` fields match doc exactly. ✅
- `StockMovementService.cs` lines 42-43 confirmed: same-transaction UPSERT. ✅

### Cross-doc consistency: PASS

- DEDUCT happens at StartCook (not SendOrder) -- matches Kitchen doc section 5.2 and Ordering doc section 3.1. ✅
- IngredientLock cascade to ItemAreaLock -- matches Kitchen doc section 8.6. ✅
- Version bumps MENU and FLOOR_PLAN -- matches Config doc bump rules. ✅
- RETURN_IN idempotency check described -- matches Kitchen doc ProcessReturnItem. ✅

---

## 11-reservation.md

### Source verification: PASS

- `Reservation.cs` fields match doc exactly. ✅
- `ReservationStatus.cs` constants: Booked="BOOKED", Arrived="ARRIVED", Cancelled="CANCELLED", NotArrived="NOT_ARRIVED". ✅
- `ReservationErrors.cs` codes match doc exactly. ✅

### Internal consistency: PASS

- All 8 error codes in `ReservationErrors` are documented with correct HTTP status and condition. ✅
- State machine transitions match flows (BOOKED->ARRIVED via Seat, BOOKED->CANCELLED via Cancel, BOOKED->NOT_ARRIVED via lazy-expire). ✅
- Hold window derivation formula `[TargetTime - preBuffer, TargetTime + grace]` is consistent across sections 4, 5, 9, 13. ✅

### Cross-doc consistency: PASS

- Version bumps FLOOR_PLAN -- matches Config doc bump rules section 4.3. ✅
- `CancellationReason` shared lookup -- cross-referenced correctly. ✅

### No issues found.

---

## 12-printing-devices.md

### Source verification: PASS

- `Printer.cs` field names and types match doc exactly. ✅
- `PrintJob.cs` field names and types (Id=long, status lifecycle) match doc exactly. ✅
- `PrintType.cs` constants (TamTinh="TAM_TINH", KetThuc="KET_THUC", Bep="BEP") match doc exactly. ✅
- `PrintConfig.cs` field names match doc exactly. ✅

### Cross-doc consistency: MINOR NOTE

**Section 6.2.2** (line 369-372) states: "When a ticket is closed, `IPrintJobEnqueuer.EnqueueFinalBillAsync` is called (CloseTicket.cs:206)." This implies the enqueue always happens at close time.

**Payment doc section 7** (line 588-589) states: "If `ConfigCodes.PrintAutoCloseAfterPayment` is 'true', an auto-print job for the final bill is enqueued immediately."

The Printing doc's flow description should clarify that the enqueue is gated by the `print.auto_close_after_payment` config key (documented in its own section 12), not unconditional. The two docs are not contradictory but the Printing doc misses the guard condition.

### Internal consistency: PASS

- XOR constraint between CounterId/KitchenStationId is correctly described as application-enforced for Printer, DB-enforced for PrintConfig/PrintJob. ✅
- All 14 error codes across 5 error classes are documented with correct HTTP status and message. ✅
- 8 config values listed in section 12 match Config doc section 8. ✅

---

## 13-reports-analytics.md

### Internal consistency: PASS

- All 9 report endpoints + 1 export endpoint listed in section 9 match individual descriptions in section 3. ✅
- Permission mapping is correct: `report:revenue` gates Revenue/DetailedRevenue, `report:shift` gates Shift, `report:item_consumption` gates the rest. ✅
- Entity reference (section 5) correctly lists primary tables per report. ✅
- Ingredient Consumption description matches Inventory doc section 10.5.2. ✅
- Stock Alert description matches Inventory doc section 10.5.1. ✅

### Completeness: NOTE

Document has 9 sections (numbered 1-9), not 10. Content is comprehensive and well-organized, but technically below the 10-section threshold in the review checklist.

### Cross-doc consistency: PASS

- TicketInvoice as immutable snapshot matches Payment doc section 7 (CloseTicket flow). ✅
- Data sources for Ingredient Consumption (BomLine + ItemStock, not StockMovement) acknowledged as limitation in section 6.6, matching Inventory doc design. ✅

### No significant issues found.

---

## 14-configuration-sync.md

### MAJOR: Config code count mismatch

**Doc says** (section 7.1, line 403): "Seeds all 18 config codes with defaults" AND (section 7.1, line 410) "Seeds all 14 rounding keys" (14 is correct).

**Actual source** (`ConfigCodes.cs`): 19 constants.  
**Actual seeder** (`ConfigValueSeeder.cs`): 19 seed tuples.

The doc's `ConfigCodes` catalog (section 8) correctly lists 19 codes. The summary count of "18" is wrong -- it should be **19**. The `transfer.use_target_area_service_charge` code is present in the catalog and seeder but not counted in the doc's "18" statement.

### Minor: Line range drift in file:line citations

| Doc citation | Claims | Actual | Delta |
|---|---|---|---|
| `ConfigValue.cs` | lines 1-24 | lines 1-27 | +3 lines |
| `RoundingConfig.cs` | lines 1-18 | lines 1-22 | +4 lines |
| `DomainVersion.cs` | lines 1-18 | lines 1-25 | +7 lines |
| `ConfigValueSeeder.cs` | lines 1-88 | lines 1-101 | +13 lines |
| `ConfigValueType.cs` | lines 1-41 | line 42 | +1 line |
| `VersionScopes.cs` | lines 1-24 | line 25 | +1 line |

All entity files have drifted slightly from the original claim. Field names remain accurate.

### Note: UpdateConfigValue CONFIG scope bump

Section 4.6 (line 236) acknowledges: `UpdateConfigValue` is "(not bumped in current code -- handled via handler-specific logic)". This means CONFIG scope is not bumped when config values change, so FE polling for CONFIG scope will not detect config changes. May be intentional or a gap -- the doc is transparent about it.

### Cross-doc consistency: PASS

- All MENU scope bumps referenced in Inventory doc (CreateStockMovement, LockIngredient, etc.) match Config doc section 4.1. ✅
- All FLOOR_PLAN bumps referenced in Reservation doc match Config doc section 4.3. ✅
- All KITCHEN scope bumps referenced in Kitchen doc match Config doc section 4.4. ✅

---

## Cross-Doc Integration Matrix

| Integration | Doc A | Doc B | Status |
|---|---|---|---|
| StockMovement DEDUCT at StartCook | 10-inventory (10.4.2) | 08-kitchen-kds (5.2) | CONSISTENT |
| IngredientLock cascade to ItemAreaLock | 10-inventory (10.4.5) | 08-kitchen-kds (8.6) | CONSISTENT |
| LockIngredient endpoint path | 10-inventory (wrong `/api/kitchen/lock-ingredient`) | 08-kitchen-kds (correct `/api/kitchen/ingredients/{itemId}/lock`) | **INCONSISTENT** (inventory wrong) |
| UnlockIngredient endpoint path | 10-inventory (wrong `/api/kitchen/unlock-ingredient`) | 08-kitchen-kds (correct `/api/kitchen/ingredients/{itemId}/unlock`) | **INCONSISTENT** (inventory wrong) |
| LockItemArea endpoint path | 10-inventory (wrong `/api/kitchen/lock-item-area`) | 08-kitchen-kds (correct `/api/kitchen/items/{itemId}/lock`) | **INCONSISTENT** (inventory wrong) |
| UnlockItemArea endpoint path | 10-inventory (wrong `/api/kitchen/unlock-item-area`) | 08-kitchen-kds (correct `/api/kitchen/items/{itemId}/unlock`) | **INCONSISTENT** (inventory wrong) |
| CloseTicket auto-print guard | 12-printing-devices (6.2.2, no config gate mentioned) | 06-payment-checkout (7, `PrintAutoCloseAfterPayment` gate) | **PARTIAL** (printing doc missing guard condition) |
| TicketInvoice snapshot at close | 13-reports-analytics (1, 5) | 06-payment-checkout (7) | CONSISTENT |
| Config code `reservation.pre_buffer_minutes` | 11-reservation (4) | 14-configuration-sync (8) | CONSISTENT |
| Config code `print.auto_close_after_payment` | 12-printing-devices (12) | 14-configuration-sync (8) | CONSISTENT |
| Version bumps per handler | 10-inventory, 11-reservation mentions | 14-configuration-sync (4) | CONSISTENT |
| Ingredient Consumption report logic | 10-inventory (10.5.2) | 13-reports-analytics (3.8) | CONSISTENT |
| Stock Alert report logic | 10-inventory (10.5.1) | 13-reports-analytics (3.9) | CONSISTENT |

---

## File-by-File Checklist Results

### 10-inventory.md
| Criterion | Result |
|---|---|
| Entity Schema matches API Endpoints | PASS (except kitchen endpoints -- see MAJOR finding) |
| Flow description references correct entity fields | PASS |
| Validation Rules match Error Messages | MINOR ISSUE (Reason > 500 chars no error code) |
| Design Decisions supported by flows | PASS |
| All endpoints present | MAJOR ISSUE (endpoint paths wrong for kitchen) |
| All error codes present | PASS (BomLineErrors, ItemUomConversionErrors, StockMovementErrors all documented) |
| Source file:line citations accurate | PASS (source-verified) |

### 11-reservation.md
| Criterion | Result |
|---|---|
| Entity Schema matches API Endpoints | PASS |
| Flow description references correct entity fields | PASS |
| Validation Rules match Error Messages | PASS |
| Design Decisions supported by flows | PASS |
| All endpoints present | PASS |
| All error codes present | PASS |
| Source file:line citations accurate | PASS (source-verified) |

### 12-printing-devices.md
| Criterion | Result |
|---|---|
| Entity Schema matches API Endpoints | PASS |
| Flow description references correct entity fields | PASS |
| Validation Rules match Error Messages | PASS |
| Design Decisions supported by flows | PASS |
| All endpoints present | PASS |
| All error codes present | PASS |
| Source file:line citations accurate | PASS (source-verified) |

### 13-reports-analytics.md
| Criterion | Result |
|---|---|
| Entity Schema matches API Endpoints | PASS |
| Flow description references correct entity fields | PASS |
| Validation Rules match Error Messages | PASS |
| Design Decisions supported by flows | PASS |
| All endpoints present | PASS |
| All error codes present | N/A (reports use generic errors) |
| Source file:line citations accurate | PASS |

### 14-configuration-sync.md
| Criterion | Result |
|---|---|
| Entity Schema matches API Endpoints | PASS |
| Flow description references correct entity fields | PASS |
| Validation Rules match Error Messages | PASS |
| Design Decisions supported by flows | PASS |
| All endpoints present | PASS |
| All error codes present | PASS (ConfigErrors: 3, RoundingConfigErrors: 1) |
| Source file:line citations accurate | MINOR (line range drift + config code count "18" should be "19") |

---

## Priority Actions

1. **Fix kitchen endpoint paths in `10-inventory.md` section 10.6** -- all 8 paths in the Ingredient Lock and System-triggered tables are wrong.
2. **Fix config code count in `14-configuration-sync.md` section 7.1** -- change "18 config codes" to "19 config codes".
3. **Add missing error code in `10-inventory.md`** -- add `StockMovement.ReasonTooLong` to the error table.
4. **Add config gate note in `12-printing-devices.md` section 6.2.2** -- clarify that `EnqueueFinalBillAsync` is only called when `print.auto_close_after_payment` is "true".
