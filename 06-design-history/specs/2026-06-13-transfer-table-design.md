# Transfer Table (E2) — Design Spec

> **Status:** ✅ Implemented — feature present in source code (verified 2026-07-03). Dated design record; source code is the current truth.

**Date:** 2026-06-13
**Status:** Approved for planning
**Flow:** E2 — Transfer Table (`docs/RPOM_Business_Flows.md` §E2)
**Scope:** First slice of the larger "Ticket Restructuring" effort (Transfer / Merge / Split). This spec covers **Transfer only**. Merge and Split get their own specs.

---

## 1. Purpose

Move an OPEN ticket from its current table to another table at the **same counter**. The bill ID does not change — only the table (and possibly the area) association changes. When the target table is in a different area, service charge is re-derived per a configurable policy and already-sent items keep their snapshot prices.

---

## 2. Decisions (locked)

| # | Decision | Value |
|---|---|---|
| D1 | Transfer target scope | **Same counter**, any table (AVAILABLE or already OCCUPIED — multiple tickets per table is allowed). |
| D2 | Cross-counter transfer | **Not supported** in v1 (would require re-binding CashDrawerSession/Shift). |
| D3 | Permission | Reuse existing `Permissions.TicketTransfer` (`"ticket:transfer"`). No new permission. |
| D4 | Lock model | Caller must hold the operation lock on the **source** table only. Target table is **not** locked. |
| D5 | Ticket status guard | Ticket must be **OPEN**. |
| D6 | SENT OrderItem prices | **Never re-priced.** Keep snapshot `UnitPrice`/`ChoicePricePerUnit` (matches F2 + snapshot pattern CLAUDE.md §11). |
| D7 | DRAFT CartItems on area change | **Cleared entirely** (menu/price differ across areas). |
| D8 | Service charge policy | Config-driven via new `transfer.use_target_area_service_charge` (BOOL, default **true**). |
| D9 | Source table status | **Untouched** in v1 (the "free the table when no OPEN tickets remain" logic is deferred — tied to Floor Plan / Reservation work not yet built). |
| D10 | Target table status | Set to **OCCUPIED**. |
| D11 | KDS | **No update needed.** `OrderItem` only stores `TicketId`; a future KDS read API resolves the table via `Ticket.TableId`. Never denormalize table onto OrderItem. |

### F2 reference findings (for the record)

- F2's `sp_API_Ticket_MoveTablea` does **not** re-price items and does **not** recompute service charge — it moves the table association (inner SP `sp_Tl_MoveTable_RESTICKET_TABLE`, definition not available), updates the KDS table number on `Kitchen_WorkingData`, and returns the ticket.
- F2 stores SC% on the **ticket header** (`RESTICKET.RETK_SERVICEPER`); neither `RESAREA` nor `RESTABLE` carries an SC% column. So F2 cannot re-derive SC per area on transfer — it keeps the ticket's SC.
- RPOM **does** scope SC per area (`Area.ServiceChargePercent` / `Area.ServiceChargeVatPercent`), so re-snapshotting SC on area change is a deliberate RPOM improvement (CLAUDE.md §14), made optional via D8.

---

## 3. API

```
POST /api/cashier/tickets/{ticketId:long}/transfer-table
```

- `.RequireAuthorization(Permissions.TicketTransfer)`
- `.WithTags("Tickets")`
- `.WithName("TransferTable")`

**Request body**

```json
{ "targetTableId": 42 }
```

**Response (200)**

```json
{
  "ticketId": 1001,
  "tableId": 42,
  "areaId": 7,
  "serviceChargePercent": 5.00,
  "totalAmount": 320000,
  "clearedCartItemCount": 2
}
```

---

## 4. Use case file

`src/Rpom.Application/Cashier/TransferTable/TransferTable.cs`

```csharp
public static class TransferTable
{
    public sealed record Command(long TicketId, int TargetTableId) : ICommand<Response>;

    public sealed record Response(
        long TicketId,
        int TableId,
        int AreaId,
        decimal ServiceChargePercent,
        decimal TotalAmount,
        int ClearedCartItemCount);

    internal sealed class Validator : AbstractValidator<Command>
    {
        public Validator()
        {
            RuleFor(x => x.TicketId).GreaterThan(0);
            RuleFor(x => x.TargetTableId).GreaterThan(0);
        }
    }

    internal sealed class Handler(...) : ICommandHandler<Command, Response> { ... }
}
```

**Endpoint file:** `src/Rpom.Api/Endpoints/Cashier/Tickets/TransferTableEndpoint.cs`

---

## 5. Handler algorithm (single transaction)

1. Load ticket (tracked). If null → `TicketErrors.NotFound`.
2. Guard `ticket.Status == OPEN` → else `TicketErrors.NotOpen`.
3. `guard.EnsureHeldAsync(ticket.TableId, currentStaff.StaffAccountId, ct)` — refreshes the **source** lock heartbeat. On failure return its error (`TableLock.NotHeld`).
4. Load target table with its area (`IsActive` only), projecting `Id, AreaId, Area.CounterId, Area.ServiceChargePercent, Area.ServiceChargeVatPercent`.
   - null → `TableErrors.NotFound`.
   - `targetTable.Id == ticket.TableId` → `TicketErrors.TransferSameTable`.
   - `targetTable.Area.CounterId != ticket.CounterId` → `TicketErrors.TransferCrossCounter`.
5. Capture `oldTableId = ticket.TableId` and `oldAreaId = ticket.AreaId`. Set `ticket.TableId = targetTable.Id`, `ticket.AreaId = targetTable.AreaId`. (`ticket.CounterId` unchanged — same-counter invariant.)
6. **Area changed?** `bool areaChanged = targetTable.AreaId != oldAreaId`.
   - If `areaChanged`:
     - **Clear DRAFT cart.** Find DRAFT orders of this ticket (`Orders WHERE TicketId = @id AND Status = DRAFT`), delete their `CartItem` rows (cascade removes `CartItemDetail`). Count removed → `clearedCartItemCount`. Keep the empty DRAFT order shells (reused by the next AddCartItem).
     - **Service charge:** read `useTargetSc = config.GetBoolAsync(ConfigCodes.TransferUseTargetAreaServiceCharge, true)`.
       - `true` → set `ticket.ServiceChargePercent = targetTable.Area.ServiceChargePercent`, `ticket.ServiceChargeVatPercent = targetTable.Area.ServiceChargeVatPercent`; then `await ticketRecompute.RecomputeAsync(ticket.Id, ct)` (pushes the new SC% onto SENT OrderItems, rebuilds TicketItemSum buckets, rolls up the header — does **not** touch `UnitPrice`).
       - `false` → keep ticket SC unchanged. SENT items are unaffected → **skip recompute**.
   - If not `areaChanged`: keep cart, keep SC, skip recompute. `clearedCartItemCount = 0`.
7. Mark target table `Status = OCCUPIED`, `UpdatedAt = now`. (Idempotent if already OCCUPIED.) Source table untouched (D9).
8. `ticket.UpdatedAt = now`.
9. Add `AuditLog`: `EntityType = nameof(Ticket)`, `EntityId = ticket.Id`, `Action = "TRANSFER"`, `ActorStaffAccountId`, `ActorFullName`, `Timestamp = now`, `Summary = $"Transfer table {oldTableId} → {targetTableId}; SC={(areaChanged ? (useTargetSc ? "target-area" : "kept") : "unchanged")}; clearedCart={clearedCartItemCount}"`.
10. `await db.SaveChangesAsync(ct)`.
11. `await versionService.BumpAsync(VersionScopes.FloorPlan, $"Ticket.Transfer(id={ticket.Id})", ct)`.
12. Return `Response`.

**Transaction note:** `TicketRecomputeService` does not call `SaveChanges` — the handler owns the unit of work. All mutations commit atomically in step 10.

---

## 6. Configuration

New config row (catalog + seeder + migration):

- **`ConfigCodes.TransferUseTargetAreaServiceCharge`** = `"transfer.use_target_area_service_charge"`.
- Seeder default: value `"true"`, type `ConfigValueType.Bool`, description `"Khi chuyển bàn sang khu khác: true = dùng service charge của khu đích; false = giữ service charge của phiếu."`.
- The seeder is idempotent and never overwrites an Owner-edited row. **No EF migration is needed for the row itself** — `ConfigValue` rows are inserted by `ConfigValueSeeder`, which runs at startup and adds only missing codes. (A migration is only required if the `ConfigValue` table schema changes, which it does not here.)

---

## 7. New domain errors

`src/Rpom.Domain/Sales/TicketErrors.cs` — add:

```csharp
public static readonly Error TransferSameTable = Error.Conflict(
    "Ticket.TransferSameTable",
    "Bàn đích trùng với bàn hiện tại của phiếu.");

public static readonly Error TransferCrossCounter = Error.Conflict(
    "Ticket.TransferCrossCounter",
    "Không thể chuyển phiếu sang bàn thuộc quầy khác.");
```

(Reuse `TicketErrors.NotFound`, `TicketErrors.NotOpen`, `TableErrors.NotFound`, and the guard's `TableLock.NotHeld`.)

---

## 8. Full case matrix

### 8.1 Rejected cases (no mutation)

| # | Case | Result |
|---|---|---|
| R1 | `TicketId <= 0` or `TargetTableId <= 0` | Validation failure (400). |
| R2 | Ticket does not exist | `Ticket.NotFound` (404). |
| R3 | Ticket status CLOSED | `Ticket.NotOpen` (409). |
| R4 | Ticket status CANCELLED | `Ticket.NotOpen` (409). |
| R5 | Caller does not hold a live lock on the source table | `TableLock.NotHeld` (409). |
| R6 | Target table id does not exist | `Table.NotFound` (404). |
| R7 | Target table exists but `IsActive = false` | `Table.NotFound` (404). |
| R8 | Target table == source table | `Ticket.TransferSameTable` (409). |
| R9 | Target table belongs to a different counter | `Ticket.TransferCrossCounter` (409). |
| R10 | Concurrent edit bumps `Ticket.Version` mid-save | `DbUpdateConcurrencyException` → 409 (existing interceptor). |

### 8.2 Success cases (mutation)

| # | Case | Behavior |
|---|---|---|
| S1 | **Same area**, target AVAILABLE | `TableId` changes; `AreaId` unchanged; cart kept; SC unchanged; no recompute; target → OCCUPIED; `clearedCartItemCount = 0`. |
| S2 | **Same area**, target already OCCUPIED (other tickets) | Same as S1; target stays OCCUPIED. |
| S3 | **Different area**, config `true`, ticket has SENT items | `TableId` + `AreaId` change; DRAFT cart cleared; SC re-snapshotted from target area; recompute pushes new SC% onto SENT items, rebuilds buckets, rolls up header; target → OCCUPIED. |
| S4 | **Different area**, config `false`, ticket has SENT items | `TableId` + `AreaId` change; DRAFT cart cleared; SC kept; SENT items unchanged → no recompute; target → OCCUPIED. |
| S5 | **Different area**, ticket has only DRAFT cart (no SENT items) | Cart cleared → ticket left with zero items; recompute (if config `true`) yields zero totals; transfer still succeeds. Bill is empty until new items added. |
| S6 | **Different area**, no DRAFT cart present | `clearedCartItemCount = 0`; SC handled per config; SENT items recomputed if config `true`. |
| S7 | Ticket has refund lines (negative-qty OrderItems) or mixed kitchen statuses (PENDING/PROCESSING/READY/DONE) | Recompute handles all non-cancelled, non-zero-qty rows as today (`TicketRecomputeService` filter). No special handling. |
| S8 | Target already OCCUPIED and area differs | Combine S2 + S3/S4 as applicable. |

### 8.3 Side-effect summary per success path

| Effect | Same area | Diff area (SC true) | Diff area (SC false) |
|---|---|---|---|
| `Ticket.TableId` | ✅ | ✅ | ✅ |
| `Ticket.AreaId` | — | ✅ | ✅ |
| Clear DRAFT cart | — | ✅ | ✅ |
| Re-snapshot SC% | — | ✅ | — |
| `TicketRecompute` | — | ✅ | — |
| Target → OCCUPIED | ✅ | ✅ | ✅ |
| Source table status | untouched | untouched | untouched |
| `Ticket.UpdatedAt` | ✅ | ✅ | ✅ |
| AuditLog `TRANSFER` | ✅ | ✅ | ✅ |
| Bump `FLOOR_PLAN` | ✅ | ✅ | ✅ |

---

## 9. Out of scope / deferred

- **Cross-counter transfer** — would require re-binding `CashDrawerSession`/`ShiftId` to the target counter's open drawer; not in v1.
- **Free-the-source-table logic** — flipping the source table to AVAILABLE when it has no remaining OPEN tickets is deferred (D9), to be designed alongside Floor Plan / Reservation.
- **Lock handover** — after a transfer the caller still holds the lock on the *source* table; operating on the moved ticket at its new table requires acquiring the target table lock (FE flow). The stale source lock expires via its TTL. No automatic lock migration in v1.
- **Re-pricing SENT items** — intentionally never done (D6).
- **Merge (E3) and Split (E4)** — separate specs.

---

## 10. Testing

**Unit (handler, mocked `IDbContext`):** R2–R9, S1–S6 behavior assertions (TableId/AreaId set, cart cleared count, SC re-snapshot vs kept, recompute called or not, target OCCUPIED, audit row, version bump). Config flag both values.

**Integration (`WebApplicationFactory` + Postgres Testcontainer):**
- Happy path same-area transfer (S1).
- Cross-area transfer with config `true` → verify SENT item LineTotal recomputed with new SC%, DRAFT cart gone, header totals updated.
- Cross-area transfer with config `false` → verify SC unchanged, SENT item amounts unchanged, cart gone.
- Reject paths R3 (CLOSED), R8 (same table), R9 (cross counter), R5 (no lock).
- Auth: missing `ticket:transfer` → 403.

---

## 11. Implementation checklist

1. Add `ConfigCodes.TransferUseTargetAreaServiceCharge`.
2. Add seeder default row to `ConfigValueSeeder` (BOOL, `"true"`). No migration needed (see §6).
3. Add `TicketErrors.TransferSameTable`, `TicketErrors.TransferCrossCounter`.
4. Create `TransferTable.cs` use case (Command/Response/Validator/Handler).
5. Create `TransferTableEndpoint.cs`.
6. Unit + integration tests.
7. Update `CHANGES.md`.
