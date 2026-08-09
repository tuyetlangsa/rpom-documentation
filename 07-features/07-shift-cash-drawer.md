# Feature 07: Shift & Cash Drawer

- **Version:** 1.1
- **Last updated:** 2026-07-12
- **Aggregates:** `Operations.Shift`, `Sales.CashDrawer`, `Documents` (cash vouchers)
- **Personas:** Owner (ERP), Cashier (POS), Manager

---

## Table of Contents

1. [Glossary](#1-glossary)
2. [Business Overview](#2-business-overview)
3. [Shift Definition (CRUD — Owner)](#3-shift-definition-crud--owner)
4. [Cash Drawer Session — State Machine & Flows](#4-cash-drawer-session--state-machine--flows)
5. [Open Shift Flow](#5-open-shift-flow)
6. [Close Shift Flow](#6-close-shift-flow)
7. [Cash Counting & Denomination Lookup](#7-cash-counting--denomination-lookup)
8. [Cash Vouchers (Receive / Payment)](#8-cash-vouchers-receive--payment)
9. [Ticket / CashDrawerSession Integration](#9-ticket--cashdrawersession-integration)
10. [Shift Report (ERP)](#10-shift-report-erp)
11. [Design Decisions & Rationale](#11-design-decisions--rationale)
12. [API Reference](#12-api-reference)
13. [Permission Matrix](#13-permission-matrix)
14. [Error Reference](#14-error-reference)
15. [Appendix: ER Excerpt](#15-appendix-er-excerpt)

---

## 1. Glossary

| Term | Definition |
|------|-----------|
| **Shift** | A named time window (e.g. "S_MORNING 06:00–14:00") defined by the Owner in ERP. Used for revenue attribution ("doanh thu ca sáng"). |
| **Cash Drawer Session** | A session binding a cash drawer to a physical Counter. Tracks opening/closing cash counts and variance. Lifecycle: OPEN -> CLOSED. |
| **Cash Count** | A snapshot of physical cash in the drawer, broken down by VND denomination. Recorded twice per session: OPENING (open) and CLOSING (close). |
| **Denomination** | A VND banknote face value (500k, 200k, 100k, ... 1k). Used as a lookup table for cash counting. |
| **Phase** | `OPENING` or `CLOSING` — distinguishes the two cash counts within a session. |
| **Variance** | `ActualClosingCash - ExpectedClosingCash`. Logged for audit; never blocks closure. |
| **Counter** | A physical POS counter/register. Each counter has at most 1 OPEN cash drawer at any time. |

---

## 2. Business Overview

The Shift & Cash Drawer feature serves two distinct concerns:

1. **Shift (Operations aggregate):** A master-data entity that defines daily work-shift time windows (morning, afternoon, night). The Owner creates and manages shifts in the ERP module. Shifts are assigned to tickets for revenue reporting by shift — the shift is inherited from the OPEN cash drawer session at the counter when the ticket opens. The cashier chooses the shift once at drawer open time (with FE auto-pick of the current time window); all tickets opened under that drawer session share the same shift.

2. **Cash Drawer Session (Sales/CashDrawer aggregate):** A cash-tracking entity that binds a physical cash drawer to a Counter. The Cashier opens a drawer session when starting their shift at a counter, counts the physical cash present in the drawer, and records it. Throughout the shift, the drawer accumulates cash from ticket payments. At the end of the shift, the Cashier counts the cash again, and the system computes the variance.

**Key constraint:** A cashier cannot accept ticket payments (`Ticket.CashDrawerSessionId` NOT NULL) unless a cash drawer session is OPEN at the counter. This ensures every cash transaction is traceable to a specific drawer session for audit purposes.

---

## 3. Shift Definition (CRUD — Owner)

### 3.1 Entity

```csharp
// file: Rpom-backend/src/Rpom.Domain/Operations/Shift.cs
public class Shift : Entity
{
    public int Id { get; set; }
    public string Code { get; set; }         // e.g. S_MORNING, S_AFTERNOON, S_NIGHT
    public string Name { get; set; }          // Display name
    public TimeOnly BeginTime { get; set; }   // e.g. 06:00
    public TimeOnly EndTime { get; set; }     // e.g. 14:00 (if < BeginTime, IsNextDay must be true)
    public bool IsNextDay { get; set; }       // true when EndTime is next calendar day
    public string? Note { get; set; }
    public bool IsActive { get; set; } = true;
    public DateTime CreatedAt { get; set; }
    public DateTime UpdatedAt { get; set; }
}
```

- **Code** is unique (case-insensitive check in handler + DB unique index). Max 20 chars.
- **Name** max 100 chars.
- **IsNextDay** defaults to false. When true, indicates a night shift that wraps past midnight (e.g. 22:00 -> 06:00).
- **Soft-delete** via `IsActive = false`. Hard-delete blocked when the shift is referenced by any `Ticket` or `CashDrawerSession` (FK restrict).

### 3.2 Business Rules (Shift)

| Rule | Description | Source |
|------|-------------|--------|
| BR-S1 | Historically referenced shifts cannot be hard-deleted. Use `IsActive=false` to retire. | `DeleteShift.cs:46-53` |
| BR-S2 | Code must be unique (case-insensitive). DB unique index provides safety net. | `CreateShift.cs:62-68`, `ShiftConfiguration.cs:21` |
| BR-S3 | When `EndTime <= BeginTime`, `IsNextDay` must be true. | Entity invariant — enforced by domain logic, not DB constraint. |
| BR-S4 | Shift CRUD is Owner-only (`master_data_manage` permission). | `CreateShiftEndpoint.cs:24` |
| BR-S5 | Shift version bump triggers `CONFIG` scope (FE poll refresh for ERP UI). | `CreateShift.cs:110` |

### 3.3 Shift CRUD Endpoints

| Method | Route | Handler | Permission |
|--------|-------|---------|------------|
| POST | `/api/shifts` | `CreateShift` | `master_data_manage` |
| GET | `/api/shifts` | `ListShifts` | `master_data_view` |
| GET | `/api/shifts/{id}` | `GetShift` | `master_data_view` |
| PUT | `/api/shifts/{id}` | `UpdateShift` | `master_data_manage` |
| DELETE | `/api/shifts/{id}` | `DeleteShift` | `master_data_manage` |

**List filters:**
- `search?` — matches `Code`, `Name`, `Note` (case-insensitive contains)
- `isActive?` — filters by active status
- Sorted by `BeginTime` ascending

**Lookup endpoint (for selection lists):**
- `GET /api/lookups/shifts` — returns `id`, `code`, `name`, `beginTime`, `endTime`, `isNextDay` for all active shifts, sorted by `BeginTime`. No specific permission beyond authentication.

---

## 4. Cash Drawer Session — State Machine & Flows

### 4.1 Entity

```csharp
// file: Rpom-backend/src/Rpom.Domain/Sales/CashDrawer/CashDrawerSession.cs
public class CashDrawerSession : Entity
{
    public long Id { get; set; }
    public int CounterId { get; set; }
    public int ShiftId { get; set; }
    public int OpenedByStaffAccountId { get; set; }
    public DateTime OpenedAt { get; set; }
    public decimal OpeningCash { get; set; }          // Σ OPENING phase cash counts
    public int? ClosedByStaffAccountId { get; set; }
    public DateTime? ClosedAt { get; set; }
    public decimal? ExpectedClosingCash { get; set; }  // OpeningCash + cashIn - cashOut
    public decimal? ActualClosingCash { get; set; }    // Σ CLOSING phase cash counts
    public decimal? Variance { get; set; }              // Actual − Expected
    public string Status { get; set; }                  // OPEN | CLOSED
    public string? Notes { get; set; }
    public DateTime CreatedAt { get; set; }
    public DateTime UpdatedAt { get; set; }
    public int Version { get; set; }                   // Optimistic concurrency
}
```

### 4.2 Status Machine

```
      ┌──────────────┐
      │    OPEN      │  ← POST /api/cash-drawers (CashDrawerStatus.Open)
      │              │
      ├──────────────┤
      │   (terminal) │
      │   CLOSED     │  ← POST /api/cash-drawers/{id}/close (CashDrawerStatus.Closed)
      └──────────────┘
```

- **OPEN:** The drawer is accepting cash at this counter. Tickets can be opened and payments accepted.
- **CLOSED:** Terminal state. The session has been finalized with counted cash and variance recorded.
- **No other states** (e.g., no suspended, no expired).

### 4.3 Key Constraints

| Constraint | Mechanism | Source |
|-----------|-----------|--------|
| 1 OPEN drawer per counter | Filtered unique index `ux_cash_drawer_session_counter_open` on `(CounterId)` WHERE `Status = 'OPEN'` | `CashDrawerSessionConfiguration.cs:32-35` |
| Status values restricted | Check constraint `ck_cash_drawer_session_status`: `status IN ('OPEN', 'CLOSED')` | `CashDrawerSessionConfiguration.cs:23-25` |
| OPEN drawer required to open ticket | `Ticket.CashDrawerSessionId` is NOT NULL, set from active drawer at counter | `Ticket.cs:31` |
| Optimistic concurrency on OPEN | `Version` field with `IsConcurrencyToken`, guards race condition when two cashiers try to open simultaneously | `CashDrawerSessionConfiguration.cs:21` |
| Shift FK | `ShiftId` -> `Shifts.Id`, `DeleteBehavior.Restrict` | `CashDrawerSessionConfiguration.cs:48-51` |
| Counter FK | `CounterId` -> `Counters.Id`, `DeleteBehavior.Restrict` | `CashDrawerSessionConfiguration.cs:43-46` |

---

## 5. Open Shift Flow

### 5.1 Flow Diagram (text)

```
[Cashier selects Counter] 
       |
       v
[POST /api/cash-drawers/current?counterId=]
       |
       +-- OPEN exists? --> [Navigate to work screen (Table Map)]
       |
       +-- No OPEN --> [Render ClockInPanel]
                         |
                         v
          [Fetch denominations (GET /api/lookups/denominations)]
          [Fetch shifts (GET /api/lookups/shifts)]
                         |
                         v
          [User selects Shift (auto-pick current time window)]
          [User enters cash quantities by denomination]
          [User optionally enters notes]
                         |
                         v
          [POST /api/cash-drawers  { counterId, shiftId, 
                                       openingCashCounts: [{denominationId, quantity}], 
                                       notes? }]
                         |
                         v
          [201 Created] --> [Navigate to work screen]
```

### 5.2 Handler Logic (`OpenCashDrawer.cs`)

```
1. Validate Counter exists + is active
   → CashDrawerErrors.CounterInvalid

2. Pre-check: no OPEN drawer at this counter
   → CashDrawerErrors.CounterAlreadyOpen
   (filtered unique index is the final safety net)

3. Validate Shift exists + active
   → CashDrawerErrors.ShiftInvalid

4. Validate all DenominationIds exist + are active
   → CashDrawerErrors.DenominationInvalid

5. Compute OpeningCash = Σ (FaceValue × Quantity) for each input

6. Create CashDrawerSession:
   - CounterId, ShiftId
   - OpenedByStaffAccountId = currentStaff.StaffAccountId
   - OpenedAt = now
   - OpeningCash = computed total
   - Status = "OPEN"
   - Notes = trimmed or null

7. Add CashDrawerCashCount rows (Phase = OPENING):
   Each row: DenominationId, Phase, Quantity, Subtotal (snapshot)

8. SaveChangesAsync

9. Re-assign orphan tickets:
   Find OPEN tickets at same counter with wrong CashDrawerSessionId
   → Update their CashDrawerSessionId to the new session's Id

10. Write AuditLog (action = "OPEN"):
    Summary includes counter name, opening amount, orphan ticket count

11. SaveChangesAsync (second call)
```

**Source:** `OpenCashDrawer.cs:63-168`

### 5.3 FE Implementation Details (ClockInPanel.tsx)

- **Route:** `/vao-ca`
- **Open mode** (default, no query params):
  - Fetches denominations via `GET /api/lookups/denominations`
  - Fetches shifts via `GET /api/lookups/shifts`
  - Auto-selects the current shift using `pickCurrentShift()` — matches `BeginTime/EndTime` against current time, handling `IsNextDay` wraps.
  - Renders a denomination table (VND denominations sorted ascending, left side) + cash keypad (right side).
  - User selects a denomination row (highlighted), enters quantity via the numpad.
  - Subtotal per denomination displayed.
  - Total computed at footer.
  - Submit button: "Vao ca" — calls `openDrawer()` service.
- **Permission gated:** `cash_drawer:open` via `useCan(PERMISSIONS.CASH_DRAWER_OPEN)`

**Source:** `ClockInPanel.tsx:278-349` (handleOpenDrawer), `ClockInPanel.tsx:160-171` (load denominations)

---

## 6. Close Shift Flow

### 6.1 Flow Diagram (text)

```
[Cashier clicks "Ra ca" from POS header or ClockInPanel?mode=close]
       |
       v
[GET /api/cash-drawers/current?counterId=]
       |
       +-- Not OPEN --> [Show "no open drawer" banner]
       |
       +-- OPEN --> [Render ClockInPanel (close mode)]
                      |
                      v
      [Show banner: opening cash, shift info, opened by]
      [User enters closing cash quantities by denomination]
      [User optionally enters notes]
                      |
                      v
      [POST /api/cash-drawers/{id}/close  { closingCashCounts: [...], notes? }]
                      |
                      v
      [200 OK] --> Variance computed
      [Navigate to Module Selection]
```

### 6.2 Handler Logic (`CloseCashDrawer.cs`)

```
1. Find CashDrawerSession by Id (include CashCounts navigation)
   → CashDrawerErrors.NotFound

2. Check Status == "OPEN"
   → CashDrawerErrors.NotOpen

3. Check no PENDING ticket payments at this counter
   → CashDrawerErrors.HasPendingPayment

4. Validate all DenominationIds exist + are active
   → CashDrawerErrors.DenominationInvalid

5. Compute ActualClosingCash = Σ (FaceValue × Quantity) for CLOSING inputs
   Add CashDrawerCashCount rows (Phase = CLOSING)

6. Compute ExpectedClosingCash:
   cashNet = Σ TicketPaymentDetail.Amount where:
     - Status = "SUCCESS"
     - PaymentMethod.Code = "CASH"
     - Ticket.CounterId = this session's CounterId
     - UpdatedAt >= OpenedAt AND UpdatedAt <= now
   receiveNet = Σ Receive.Amount where CashDrawerSessionId = this session AND Document.Status = "ACTIVE"
   paymentNet = Σ Payment.Amount where CashDrawerSessionId = this session AND Document.Status = "ACTIVE"
   Expected = OpeningCash + cashNet + receiveNet - paymentNet

7. Variance = ActualClosingCash - ExpectedClosingCash

8. Update session:
   ClosedByStaffAccountId = currentStaff.StaffAccountId
   ClosedAt = now
   ExpectedClosingCash = expected
   ActualClosingCash = actual
   Variance = variance
   Status = "CLOSED"
   Notes = existing + separator + new notes (if any)

9. Write AuditLog (action = "CLOSE")
   Summary includes expected, actual, variance

10. SaveChangesAsync
```

**Source:** `CloseCashDrawer.cs:67-183`. Variance formula updated 2026-07-12 to include cash vouchers — see [§8 Cash Vouchers](#8-cash-vouchers-receive--payment).

### 6.3 FE Implementation Details (ClockInPanel.tsx)

- **Route:** `/vao-ca?mode=close`
- **Close mode:**
  - Fetches current drawer with `getCurrentDrawer()`
  - Shows banner: "Ket dang mo" with opening cash amount
  - Same denomination table + cash keypad layout
  - Button label: "Ra ca"
  - On success: navigates to module selection
  - Permission gated: `cash_drawer:close` via `useCan(PERMISSIONS.CASH_DRAWER_CLOSE)`

**Source:** `ClockInPanel.tsx:190-228` (handleCloseDrawer), `ClockInPanel.tsx:530-549` (close banner)

### 6.4 Kitchen / Order Staff Mode

Kitchen and Order Staff modules have a simplified flow:
- When opening: sends `quantity = 0` for ALL denominations (`buildZeroCashCounts()`)
- When closing: also sends `quantity = 0` for all denominations
- No cash keypad is shown; only shift selector + notes
- Rationale: these roles don't handle cash directly but still need a shift session for audit

**Source:** `ClockInPanel.tsx:42-44` (buildZeroCashCounts), `ClockInPanel.tsx:196-208` (close for shift-only)

---

## 7. Cash Counting & Denomination Lookup

### 7.1 Denomination Entity

```csharp
// file: Rpom-backend/src/Rpom.Domain/Sales/Denomination.cs
public class Denomination : Entity
{
    public int Id { get; set; }
    public decimal FaceValue { get; set; }  // VND: 500000, 200000, 100000, ...
    public string Name { get; set; }        // e.g. "500,000 VND"
    public short DisplayOrder { get; set; } // Typically sorted desc by FaceValue
    public bool IsActive { get; set; } = true;
    public DateTime CreatedAt { get; set; }
    public DateTime UpdatedAt { get; set; }
}
```

- `FaceValue` is unique — enforced by DB unique index.
- `IsActive` allows Owner to disable rarely-used denominations.
- Seeded with standard VND denominations.

### 7.2 Cash Count Entity

```csharp
// file: Rpom-backend/src/Rpom.Domain/Sales/CashDrawer/CashDrawerCashCount.cs
public class CashDrawerCashCount : Entity
{
    public int Id { get; set; }
    public long CashDrawerSessionId { get; set; }
    public int DenominationId { get; set; }
    public string Phase { get; set; }          // OPENING | CLOSING
    public int Quantity { get; set; }          // Number of notes
    public decimal Subtotal { get; set; }      // Snapshot: Quantity × FaceValue at count time
    public DateTime CreatedAt { get; set; }
}
```

- **Unique constraint:** `(CashDrawerSessionId, Phase, DenominationId)` — each denomination can only be counted once per phase per session.
- **Subtotal is a snapshot:** retains the face value at the time of counting, surviving later changes to `Denomination.FaceValue`.
- **Phase constraint:** `CHECK (phase IN ('OPENING', 'CLOSING'))`.

**Source:** `CashDrawerCashCountConfiguration.cs:22-23`

### 7.3 VND Denominations

Standard VND banknote denominations used in the system (seeded data):

| Face Value | Name |
|-----------|------|
| 500,000 | 500,000 VND |
| 200,000 | 200,000 VND |
| 100,000 | 100,000 VND |
| 50,000 | 50,000 VND |
| 20,000 | 20,000 VND |
| 10,000 | 10,000 VND |
| 5,000 | 5,000 VND |
| 2,000 | 2,000 VND |
| 1,000 | 1,000 VND |

FE sorts ascending for keypad layout: 1k (top row) -> 500k (side column). The CashKeypad shows:
- Top row: 5 smallest denominations (1k, 2k, 5k, 10k, 20k)
- Side column (right): 4 largest denominations (50k, 100k, 200k, 500k)

**Source:** `CashKeypad.tsx:74-75` (topDenoms slice 0-5, sideDenoms slice 5-9)

### 7.4 Lookup Endpoint

```
GET /api/lookups/denominations
→ Response: [{ id, faceValue, name, displayOrder }]
           (sorted by FaceValue descending, only IsActive)
```

**Source:** `GetDenominations.cs:18-21`

---

## 8. Cash Vouchers (Receive / Payment)

Cash vouchers (phiếu thu / phiếu chi) record cash movements into/out of the drawer that are **not** sale
revenue — e.g. góp quỹ lẻ (float top-up), trả nhà cung cấp (supplier payment), tạm ứng nhân viên (staff
advance). They feed directly into the Close-Shift variance calculation (§8.4) and the Shift Report (§10).

**Spec:** `docs/superpowers/specs/2026-07-05-cash-receive-payment-voucher-design.md`.

### 8.1 New Aggregate: `Documents`

Four tables, all under `Rpom.Domain/Documents/`:

```csharp
// file: Rpom-backend/src/Rpom.Domain/Documents/DocumentType.cs:9-21
public class DocumentType : Entity
{
    public int Id { get; set; }
    public string Code { get; set; }        // e.g. RECEIVE_FLOAT, PAY_SUPPLIER
    public string Name { get; set; }         // Display reason, e.g. "Trả nhà cung cấp"
    public string Direction { get; set; }    // RECEIVE | PAYMENT — fixes which flow may use this type
    public bool IsActive { get; set; }
    public DateTime CreatedAt { get; set; }
    public DateTime UpdatedAt { get; set; }
}

// file: Rpom-backend/src/Rpom.Domain/Documents/Document.cs:10-34
public class Document : Entity
{
    public long Id { get; set; }
    public string Code { get; set; }         // PT-yyyyMMdd-NNN (receive) / PC-yyyyMMdd-NNN (payment). Unique.
    public int DocumentTypeId { get; set; }
    public string Direction { get; set; }    // RECEIVE | PAYMENT — denormalized from DocumentType
    public DateOnly DocumentDate { get; set; }
    public string? Description { get; set; }
    public string Status { get; set; }       // ACTIVE | VOIDED
    public DateTime CreatedAt { get; set; }
    public DateTime UpdatedAt { get; set; }

    public virtual DocumentType DocumentType { get; set; }
    public virtual Receive? Receive { get; set; }
    public virtual Payment? Payment { get; set; }
}

// file: Rpom-backend/src/Rpom.Domain/Documents/Receive.cs:7-20 (phiếu thu)
public class Receive : Entity
{
    public long DocumentId { get; set; }         // Shared PK — equals owning Document.Id
    public long CashDrawerSessionId { get; set; }
    public int CounterId { get; set; }
    public decimal Amount { get; set; }
    public string? PayerName { get; set; }
    public DateTime CreatedAt { get; set; }
}

// file: Rpom-backend/src/Rpom.Domain/Documents/Payment.cs:7-20 (phiếu chi)
public class Payment : Entity
{
    public long DocumentId { get; set; }         // Shared PK — equals owning Document.Id
    public long CashDrawerSessionId { get; set; }
    public int CounterId { get; set; }
    public decimal Amount { get; set; }
    public string? PayeeName { get; set; }
    public DateTime CreatedAt { get; set; }
}
```

**Migration:** `20260712074021_AddCashReceivePaymentVouchers.cs` — creates `document_types`, `documents`,
`payments`, `receives` (Postgres snake_case). Key constraints (`DocumentTypeConfiguration.cs:9-25`,
`DocumentConfiguration.cs:9-33`, `ReceiveConfiguration.cs:9-28`):
- `document_types.code`, `documents.code` — unique indexes.
- `documents`: check constraints `ck_document_status` (`ACTIVE`/`VOIDED`) and `ck_document_direction`
  (`RECEIVE`/`PAYMENT`); index on `(direction, document_date)`; FK `DocumentTypeId` → `Restrict`.
- `receives` / `payments`: FK `CashDrawerSessionId` → `Restrict`; index on `CashDrawerSessionId`.

**Why shared-PK 1:1 instead of a discriminator column:** `Document` is intentionally kept generic — its
class summary (`Document.cs:6-8`) notes it is designed to back future document types (e.g. inventory
in/out) beyond cash vouchers, so it carries no cash-specific fields. `Receive`/`Payment` are the
direction-specific detail rows, using `DocumentId` as their own primary key (`ReceiveConfiguration.cs:11-12`:
`HasKey(x => x.DocumentId)`, `ValueGeneratedNever()`) so EF models the 1:1 relationship without an extra FK
column, and callers can navigate `document.Receive` / `document.Payment` directly instead of switching on a
discriminator.

**Why `CashDrawerSessionId` (and `CounterId`) sit on the detail row, not on `Document`:** cash vouchers are
inherently tied to a specific drawer session and counter, but `Document` is meant to stay reusable by future
document types that won't have a drawer session at all (e.g. an inventory document). Putting the drawer/
counter FK on `Document` would leak a cash-specific concept into the generic header; keeping it on
`Receive`/`Payment` keeps `Document` direction-agnostic.

### 8.2 Seeded DocumentTypes (6) — Seed-Only by Design

Seeded idempotently in `DemoRestaurantSeeder.cs:271-300` (SeedCancellationReasonsAsync) (skips codes that already exist):

| Code | Name | Direction |
|---|---|---|
| `RECEIVE_FLOAT` | Góp quỹ / nạp thêm tiền lẻ | RECEIVE |
| `RECEIVE_OTHER` | Thu khác | RECEIVE |
| `PAY_SUPPLIER` | Trả nhà cung cấp | PAYMENT |
| `PAY_STAFF_ADVANCE` | Tạm ứng nhân viên | PAYMENT |
| `PAY_PETTY` | Chi mua lặt vặt | PAYMENT |
| `PAY_OTHER` | Chi khác | PAYMENT |

There is **no Owner CRUD screen/endpoint for `DocumentType`**, and none is planned — the catalog is
read-only via the `GetDocumentTypes` lookup (§8.3). This is a deliberate scope decision, not a deferral:
the six seeded reasons cover the restaurant's cash movements, and an admin CRUD would add five use cases
carrying no new business logic. Adding or renaming a reason means editing `DemoRestaurantSeeder.SeedCancellationReasonsAsync` and re-seeding.

### 8.3 Create / Void / List / Get

| Use case | Endpoint | Permission | Source |
|---|---|---|---|
| `CreateReceive` | `POST /api/cash-documents/receive` | `cash_document:create_receive` | `CreateReceive.cs:19-119`, `CreateReceiveEndpoint.cs:13-27` |
| `CreatePayment` | `POST /api/cash-documents/payment` | `cash_document:create_payment` | `CreatePayment.cs:19-119`, `CreatePaymentEndpoint.cs:13-36` |
| `VoidCashDocument` | `POST /api/cash-documents/{id}/void` | `cash_document:void` | `VoidCashDocument.cs:20-85`, `VoidCashDocumentEndpoint.cs:13-31` |
| `ListCashDocuments` | `GET /api/cash-documents` | `cash_document:view` | `ListCashDocuments.cs:13-89`, `ListCashDocumentsEndpoint.cs:13-40` |
| `GetCashDocument` | `GET /api/cash-documents/{id}` | `cash_document:view` | `GetCashDocument.cs:10-56`, `GetCashDocumentEndpoint.cs:13-28` |
| `GetDocumentTypes` (lookup) | `GET /api/lookups/document-types?direction=` | any authenticated | `GetDocumentTypes.cs:8-26`, `GetDocumentTypesEndpoint.cs:12-25` |

Permission codes catalog: `Permissions.cs:69-72` (`CashDocumentCreateReceive`, `CashDocumentCreatePayment`,
`CashDocumentVoid`, `CashDocumentView`), seeded under `PermissionGroups.Cashier` in
`AccessSeeder.cs:126-129`. All four codes are in the **Cashier** and **Manager** default templates
(`RolePermissionDefaults.cs`), so both roles can create, void, and view vouchers out of the box; the Owner
receives the full catalog. Cashier is intentionally allowed to void: voiding is only possible while the
drawer session is still OPEN (see the void guard below), so it is in-shift self-correction of a mistyped
amount — it cannot touch a closed, reconciled session, and both the create and the void are audit-logged.
Because permissions are flat per-account grants, an Owner can revoke `cash_document:void` from an
individual cashier at runtime without a code change.

**"OPEN drawer required" rule:** `CreateReceive`/`CreatePayment` both delegate to
`CashDocumentFactory.ResolveAsync` (`CashDocumentFactory.cs:17-37`), which looks up the OPEN
`CashDrawerSession` at the request's `CounterId` and derives `CashDrawerSessionId` from it — the caller
never supplies a session id directly (mirrors `OpenTicket`, §9.1). No OPEN drawer at that counter →
`CashDocument.CashDrawerNotOpen` (409, `CashDocumentErrors.cs:7-9`). The same factory also validates the
`DocumentTypeId` is active **and** its `Direction` matches the endpoint being called (a RECEIVE-direction
type can't be used to create a Payment, and vice versa) → `CashDocument.DocumentTypeInvalid` (400,
`CashDocumentErrors.cs:11-13`) otherwise.

**Void guard:** `VoidCashDocument.Handler` (`VoidCashDocument.cs:40-84`) allows voiding only while the
`Document` is `ACTIVE` (`CashDocument.AlreadyVoided`, 409, if already voided) **and** its owning
`CashDrawerSession` is still `OPEN` (`CashDocument.SessionClosed`, 409, otherwise) — once the drawer
closes, its variance totals are locked and vouchers under it can no longer be voided. Voiding is a
soft-cancel: only `Document.Status` flips to `VOIDED`; the `Receive`/`Payment` detail row is kept for audit
(`VoidCashDocument.cs:17-18`).

**Voucher code generation + concurrency:** `CashDocumentFactory.NextCodeAsync` computes the next sequence
number as `CountAsync(Direction == x && DocumentDate == date) + 1` and formats `PT-yyyyMMdd-NNN` /
`PC-yyyyMMdd-NNN`. The `documents.code` unique index (`DocumentConfiguration.cs:19`) is the correctness
guard: two requests racing for the same direction+date can compute the same `NNN`, and the losing insert
hits the unique violation. Both create handlers catch that `DbUpdateException` on the Document insert and
return `CashDocument.CodeConflict` (409, "Mã phiếu vừa bị trùng do có thao tác đồng thời. Vui lòng thử
lại.") — a clean, retryable error rather than a 500. The client simply retries. Voucher volume per counter
per day is low, so a dedicated sequence table is unnecessary; the same `DbUpdateException`-to-error mapping
precedent is used by `CreateShift`.

**Amount integrity:** `Amount > 0` is enforced both by FluentValidation in the handlers and by DB check
constraints `ck_receive_amount_positive` / `ck_payment_amount_positive` (migration
`AddCashVoucherAmountChecks`), so a non-positive voucher cannot be written even outside the application.

### 8.4 Variance Formula Update (`CloseCashDrawer.cs`)

Closing a drawer now folds ACTIVE cash vouchers into the expected-cash calculation:

```csharp
// file: Rpom-backend/src/Rpom.Application/CashDrawers/CloseCashDrawer/CloseCashDrawer.cs:132-140
decimal receiveNet = await dbContext.Receives
    .Where(r => r.CashDrawerSessionId == entity.Id && r.Document.Status == DocumentStatus.Active)
    .SumAsync(r => (decimal?)r.Amount, ct) ?? 0m;

decimal paymentNet = await dbContext.Payments
    .Where(p => p.CashDrawerSessionId == entity.Id && p.Document.Status == DocumentStatus.Active)
    .SumAsync(p => (decimal?)p.Amount, ct) ?? 0m;

decimal expected = entity.OpeningCash + cashNet + receiveNet - paymentNet;
```

`cashNet` (ticket cash-payment revenue, unchanged from before this feature) is computed just above this
block — see §6.2. Only `ACTIVE` vouchers are summed; a `VOIDED` voucher contributes nothing (and voiding is
only possible while the session is still OPEN — see the void guard above — so a voucher can never be voided
out from under an already-closed drawer's totals). Cash vouchers are **cash-only** — there is no non-cash
(QR/bank) voucher flow — and, like the pre-existing variance rule (§11.2), they never block the close
operation; a large receive/payment total simply shifts `ExpectedClosingCash`, and any resulting mismatch is
still audit-only via `Variance`.

### 8.5 Shift Report — `TotalReceive` / `TotalPayment`

`ShiftReport.Response` gained two fields (`ShiftReport.cs:32-33`), computed the same way as the variance
inputs — summed per closed session, ACTIVE vouchers only (`ShiftReport.cs:70-75`):

```csharp
decimal totalReceive = await db.Receives
    .Where(r => r.CashDrawerSessionId == s.Id && r.Document.Status == DocumentStatus.Active)
    .SumAsync(r => (decimal?)r.Amount, ct) ?? 0m;
decimal totalPayment = await db.Payments
    .Where(p => p.CashDrawerSessionId == s.Id && p.Document.Status == DocumentStatus.Active)
    .SumAsync(p => (decimal?)p.Amount, ct) ?? 0m;
```

These surface in the ERP Shift Report (`GET /api/reports/shift`, §10) alongside `totalRevenue` /
`cashRevenue` / `qrRevenue`, letting Owner/Manager see voucher activity per shift without cross-referencing
`GET /api/cash-documents`.

### 8.6 Out of Scope (decided, not deferred)

These were considered and **deliberately excluded from the product**, not postponed:

- **Cash Drop / banking / destination tracking.** Where cash goes after it leaves the drawer (store safe,
  bank, company account) is an accounting/ERP concern, not POS. The POS records that cash left the drawer —
  a physical hand-off is recorded as an ordinary Payment voucher — and stops there. No destination entity,
  no destination balance, no bank-deposit reconciliation flow.
- **No-Sale** (drawer-open-without-transaction audit event).
- **Non-cash vouchers** — Receive/Payment are cash-only; QR/bank-transfer bill payments have their own flow
  (`CreateQrPayment` + SePay webhook) and never pass through the drawer.
- **`DocumentType` admin CRUD** — the catalog is seed-only by design (§8.2).

---

## 9. Ticket / CashDrawerSession Integration

### 9.1 Constraint: Cannot Accept Payment Without Open Drawer

`Ticket.CashDrawerSessionId` is a **NOT NULL** field. When a ticket is opened:

```csharp
// file: Rpom-backend/src/Rpom.Domain/Sales/Ticket.cs:31
public long CashDrawerSessionId { get; set; }  // NOT NULL
```

The `OpenTicket` handler derives `CashDrawerSessionId` from the counter's OPEN drawer — it does NOT receive it from the request. If no OPEN drawer exists at the counter, ticket opening fails (the Cashier is redirected to ClockIn to open a drawer first).

**Source:** CLAUDE.md §25: "OpenTicket không nhận ShiftId từ request — tự suy từ OPEN drawer (drawer.ShiftId)."

### 9.2 ShiftId on Ticket (Revenue Attribution)

`Ticket.ShiftId` is a **denormalized** value inherited from the OPEN `CashDrawerSession` at the counter when the ticket is opened — `drawer.ShiftId` is copied directly to `ticket.ShiftId` (`OpenTicket.cs:91`). The shift was selected by the Cashier (or auto-picked by the FE from the current time window) at drawer open time, not re-resolved per ticket. This ensures all tickets opened under the same drawer session share the same shift for revenue reporting, and the Cashier does not need to re-select the shift for each ticket.

**Source:** `OpenTicket.cs:74-91` (ShiftId set from drawer.ShiftId), CLAUDE.md §25

### 9.3 Orphan Ticket Reassignment on Drawer Open

When a new drawer is opened at a counter, the handler explicitly finds any existing OPEN tickets at that counter that have a different `CashDrawerSessionId` and updates them. This handles the edge case where tickets were created under a previous session that was force-closed, or where a system error left tickets orphaned.

```csharp
// OpenCashDrawer.cs:136-145
List<Ticket> orphanTickets = await dbContext.Tickets
    .Where(t => t.CounterId == request.CounterId
                && t.Status == TicketStatus.Open
                && t.CashDrawerSessionId != entity.Id)
    .ToListAsync(ct);
foreach (Ticket t in orphanTickets)
{
    t.CashDrawerSessionId = entity.Id;
    t.UpdatedAt = now;
}
```

**Source:** `OpenCashDrawer.cs:136-145`

---

## 10. Shift Report (ERP)

### 10.1 Endpoint

```
GET /api/reports/shift?fromDate=&toDate=&counterId=&shiftId=
→ Response: IReadOnlyList<ShiftReportResponse>
```

**Permission:** `report_shift`

### 10.2 Response Schema

```json
{
  "cashDrawerSessionId": 1,
  "counterId": 2,
  "counterName": "Quay 1",
  "shiftId": 1,
  "shiftName": "Sang",
  "openedByStaffName": "Nguyen Van A",
  "closedByStaffName": "Nguyen Van B",
  "openedAt": "2026-07-05T06:00:00Z",
  "closedAt": "2026-07-05T14:00:00Z",
  "openingCash": 1000000,
  "expectedClosingCash": 5000000,
  "actualClosingCash": 5100000,
  "variance": 100000,
  "totalBills": 42,
  "totalRevenue": 4000000.00,
  "cashRevenue": 3500000.00,
  "qrRevenue": 500000.00
}
```

### 10.3 Query Logic

1. Filter CLOSED `CashDrawerSession` rows where `ClosedAt` falls within the date range.
2. Optionally filter by `CounterId` and/or `ShiftId`.
3. For each session, query all `TicketInvoice` records where `ClosedAt` is within the session's `[OpenedAt, ClosedAt]` window at the same counter.
4. From those tickets, aggregate `TicketPaymentDetail` records to compute cash revenue vs QR revenue.

**Source:** `ShiftReport.cs:33-81`

### 10.4 Default Range

If `fromDate` is null: defaults to 7 days ago (`DateTime.UtcNow.Date.AddDays(-7)`).
If `toDate` is null: defaults to end of today (`DateTime.UtcNow.Date.AddDays(1).AddTicks(-1)`).

---

## 11. Design Decisions & Rationale

### 11.1 Why Cash Drawer is Attached to Counter, Not Staff

**Decision:** `CashDrawerSession` is bound to `CounterId`, not `StaffAccountId`.

**Rationale:**
- The cash drawer is a physical asset of a counter (register). Multiple staff may operate the same counter across shifts.
- The same staff may also open a drawer at different counters on different days.
- Staff check-in / clock-in is a separate HR concern (future `StaffWorkSession` entity, Area G in ERD).
- Cash tracking at the counter level provides a clear audit trail: "at Counter X, between 06:00-14:00, the cash variance was Y."
- Different staff may open and close the same session (e.g., Manager force-close on behalf of Cashier).

**Source:** `CashDrawerSession.cs:9-24` (class summary)

### 11.2 Why Variance is Report-Only (Doesn't Block Close)

**Decision:** Variance is computed and logged but never blocks the close operation.

**Rationale:**
- Variance indicates a cash discrepancy that needs investigation, but forcing the Cashier to resolve it before closing would block the entire POS operation for the next shift.
- The Owner/Manager can review variance reports in ERP and handle discrepancies asynchronously (e.g., deduct from salary, write off).
- The handover between shifts should not be blocked by cash counting errors — the close process itself is part of the audit trail.
- This follows a "post-audit" model rather than "pre-authorization" model for operational efficiency.

**Source:** `CloseCashDrawer.cs:19-20` ("Variance is logged but never blocks closure."), `CashDrawerSession.cs:53-55` ("Logged only — does not block close.")

### 11.3 Why Two Phases (OPENING / CLOSING)

**Decision:** Cash counts use two phases: OPENING (at open) and CLOSING (at close).

**Rationale:**
- The variance formula requires two data points: `Variance = ActualClosing - ExpectedClosing`.
- `ExpectedClosing = OpeningCash + cashIn - cashOut` — where `cashIn` and `cashOut` are derived from ticket payments within the session window.
- Two phases provide clear separation: OPENING counts are set once at session start and never modified; CLOSING counts are set once at session end.
- The unique constraint `(SessionId, Phase, DenominationId)` ensures each denomination is counted exactly once per phase, preventing duplicate entries.
- This design simplifies audit: an auditor can see exactly what cash was declared at open vs. at close, and compare against system-computed cash flow.

**Source:** `CashDrawerCashCount.cs:5-10` (class summary)

### 11.4 Why Open/Close Permissions are Separate

**Decision:** `cash_drawer:open` and `cash_drawer:close` are two distinct permissions.

**Rationale:**
- The staff who opens may be different from the staff who closes (shift handover, manager intervention).
- A Manager may hold `cash_drawer:close` without `cash_drawer:open` to force-close a drawer when the Cashier is unavailable.
- This follows the principle of least privilege: a junior Cashier may open but a senior Cashier must close.

**Source:** `CashDrawerSession.cs:16-19` (summary comment)

### 11.5 Why ShiftId on CashDrawerSession (Migration 20260607232923)

**Decision:** `ShiftId` was added as a FK to `CashDrawerSession` after initial creation.

**Rationale:**
- The shift selection during open determines the drawer's "revenue ownership."
- `Ticket.ShiftId` is inherited from `CashDrawerSession.ShiftId` — all tickets opened under the same drawer session share the same shift. The Cashier selects the shift once at drawer open time (the FE may auto-pick the current time window), and that selection propagates to all subsequent tickets without needing per-ticket input.
- This allows the Cashier (or Manager policy) to decide which shift a drawer session belongs to, which may differ from strict time-of-day for operational reasons.
- FK uses `DeleteBehavior.Restrict` — a shift cannot be deleted while referenced by any drawer session.

**Source:** `20260607232923_AddShiftIdToCashDrawerSession.cs`

### 11.6 Why Ticket Payment for Cash Net Uses UpdatedAt vs OpenedAt Window

**Decision:** Cash net calculation uses `Payment.UpdatedAt >= OpenedAt AND UpdatedAt <= now` rather than `CreatedAt`.

**Rationale:**
- Payment records may be created but not finalized immediately (e.g., PENDING QR payments).
- `UpdatedAt` captures the actual settlement time, which better reflects when cash entered the drawer.
- The window `[OpenedAt, ClosedAt]` ensures only payments that were settled during this session are counted.

**Source:** `CloseCashDrawer.cs:123-129`

### 11.7 Why No Shift Endpoint in Cashier Module for OpenTicket

**Decision:** The Cashier's `OpenTicket` endpoint does NOT receive a `ShiftId` parameter.

**Rationale:**
- `Ticket.ShiftId` is derived from the OPEN drawer session (`drawer.ShiftId`), not from a separate selection.
- This ensures consistency: all tickets opened while a drawer is open share the same shift as the drawer.
- The Cashier selected the shift once at drawer open time; they should not need to re-select for each ticket.

**Source:** CLAUDE.md §25, `OpenTicketEndpoint.cs` (no ShiftId parameter)

---

## 12. API Reference

### 12.1 Shift CRUD (ERP, Tag: "Shifts")

#### `POST /api/shifts`
- **Auth:** `master_data_manage`
- **Request:**
  ```json
  { "code": "S_MORNING", "name": "Sang", "beginTime": "06:00", "endTime": "14:00",
    "isNextDay": false, "note": null, "isActive": true }
  ```
- **Response:** `201 Created` with `CreateShift.Response`

#### `GET /api/shifts`
- **Auth:** `master_data_view`
- **Query:** `search?`, `isActive?`
- **Response:** `200 OK` — `IReadOnlyList<ListShifts.Response>`

#### `GET /api/shifts/{id}`
- **Auth:** `master_data_view`
- **Response:** `200 OK` — `GetShift.Response`, `404` if not found

#### `PUT /api/shifts/{id}`
- **Auth:** `master_data_manage`
- **Request body** (same shape as Create)
- **Response:** `200 OK` — `UpdateShift.Response`

#### `DELETE /api/shifts/{id}`
- **Auth:** `master_data_manage`
- **Response:** `204 No Content`
- **409 Conflict** if shift is referenced by Ticket or CashDrawerSession

### 12.2 Cash Drawer (Cashier, Tag: "CashDrawers")

#### `GET /api/cash-drawers/current?counterId=`
- **Auth:** `staff_login`
- **Response:** `200 OK` — `GetCurrentDrawer.Response` or `null`
- **Fields:** `id`, `counterId`, `shiftId`, `shiftName`, `openedByStaffAccountId`, `openedByStaffName`, `openedAt`, `openingCash`, `status`, `notes`

#### `POST /api/cash-drawers`
- **Auth:** `cash_drawer:open`
- **Request:**
  ```json
  { "counterId": 1, "shiftId": 1,
    "openingCashCounts": [{"denominationId": 5, "quantity": 10}, ...],
    "notes": null }
  ```
- **Response:** `201 Created` — `OpenCashDrawer.Response`
- **400:** CounterInvalid, CashCountsRequired, DenominationInvalid, ShiftInvalid
- **409:** CounterAlreadyOpen

#### `POST /api/cash-drawers/{id}/close`
- **Auth:** `cash_drawer:close`
- **Request:**
  ```json
  { "closingCashCounts": [{"denominationId": 5, "quantity": 12}, ...],
    "notes": null }
  ```
- **Response:** `200 OK` — `CloseCashDrawer.Response`
- **400:** CashCountsRequired, DenominationInvalid
- **404:** NotFound
- **409:** NotOpen, HasPendingPayment

### 12.3 Lookups (System, Tag: "Lookups")

#### `GET /api/lookups/denominations`
- **Auth:** any authenticated user
- **Response:** `200 OK` — `IReadOnlyList<DenominationItem>`
- **Sorted:** by `FaceValue` descending, only `IsActive`

#### `GET /api/lookups/shifts`
- **Auth:** any authenticated user
- **Response:** `200 OK` — `IReadOnlyList<ShiftItem>`
- **Sorted:** by `BeginTime` ascending, only `IsActive`

### 12.4 Reports (ERP, Tag: "Reports")

#### `GET /api/reports/shift`
- **Auth:** `report_shift`
- **Query:** `fromDate?`, `toDate?`, `counterId?`, `shiftId?`
- **Response:** `200 OK` — `IReadOnlyList<ShiftReport.Response>`
- **Default range:** last 7 days to end of today

---

## 13. Permission Matrix

| Permission Code | Endpoint(s) | Persona |
|----------------|-------------|---------|
| `master_data_manage` | Create/Update/Delete Shift | Owner |
| `master_data_view` | List/Get Shift | Owner, Manager |
| `cash_drawer:open` | Open Cash Drawer | Cashier, Manager |
| `cash_drawer:close` | Close Cash Drawer | Cashier, Manager |
| `staff_login` | Get Current Cash Drawer | All POS staff |
| `report_shift` | Shift Report | Owner, Manager |

**Note:** The lookups endpoints (`/api/lookups/denominations`, `/api/lookups/shifts`) require authentication but no specific permission beyond that.

---

## 14. Error Reference

### Shift Errors

| Code | Status | Message (vi) | Trigger |
|------|--------|-------------|---------|
| `Shift.NotFound` | 404 | Khong tim thay ca lam viec. | Get/Update/Delete non-existent shift |
| `Shift.CodeDuplicate` | 409 | Ma ca lam viec da ton tai. | Create/Update with duplicate code |
| `Shift.InUse` | 409 | Khong xoa duoc vi ca lam viec da duoc su dung trong lich su. Hay danh dau khong hoat dong thay vi xoa. | Delete shift referenced by Ticket/CashDrawerSession |

### Cash Drawer Errors

| Code | Status | Message (vi) | Trigger |
|------|--------|-------------|---------|
| `CashDrawer.NotFound` | 404 | Khong tim thay phien quay nay. | Close/get non-existent session |
| `CashDrawer.CounterAlreadyOpen` | 409 | Quay nay da co phien dang mo — khong the mo them. Hay dong phien hien tai truoc. | Open when one already OPEN |
| `CashDrawer.CounterInvalid` | 400 | Quay khong ton tai hoac da ngung hoat dong. | Open with invalid counter |
| `CashDrawer.CashCountsRequired` | 400 | Phai nhap dem tien (menh gia + so luong) khi mo hoac dong phien. | Empty cash counts |
| `CashDrawer.DenominationInvalid` | 400 | Mot so menh gia khong ton tai hoac da tat. | Invalid denomination IDs |
| `CashDrawer.ShiftInvalid` | 400 | Ca lam viec khong ton tai hoac da ngung hoat dong. | Invalid shift ID |
| `CashDrawer.NotOpen` | 409 | Phien quay nay da dong — khong the thao tac tiep. | Close already-closed session |
| `CashDrawer.HasPendingPayment` | 409 | Quay con giao dich thanh toan dang cho (PENDING). Hay hoan tat hoac huy truoc khi dong ca. | Close while PENDING payments exist |

---

## 15. Appendix: ER Excerpt

```
┌─────────────────────┐
│       Shift         │
│─────────────────────│
│ Id (PK)             │──┐
│ Code (UQ)           │  │
│ Name                │  │
│ BeginTime           │  │
│ EndTime             │  │
│ IsNextDay           │  │
│ IsActive            │  │
│ CreatedAt           │  │
│ UpdatedAt           │  │
└─────────────────────┘  │
                         │
┌─────────────────────────────────────┐
│         CashDrawerSession           │
│─────────────────────────────────────│
│ Id (PK)                             │
│ CounterId (FK → Counter)            │
│ ShiftId (FK → Shift) ───────────────┘
│ OpenedByStaffAccountId (FK → Staff) │
│ OpenedAt                            │
│ OpeningCash                         │
│ ClosedByStaffAccountId (FK)         │
│ ClosedAt                            │
│ ExpectedClosingCash                 │
│ ActualClosingCash                   │
│ Variance                            │
│ Status (OPEN | CLOSED)              │
│ Notes                               │
│ Version (Concurrency)               │
│ CreatedAt                           │
│ UpdatedAt                           │
└──────────────────┬──────────────────┘
                   │
                   │ 1:N
                   ▼
┌─────────────────────────────────────┐
│        CashDrawerCashCount          │
│─────────────────────────────────────│
│ Id (PK)                             │
│ CashDrawerSessionId (FK)            │
│ DenominationId (FK → Denomination)   │
│ Phase (OPENING | CLOSING)           │
│ Quantity                            │
│ Subtotal (snapshot)                 │
│ CreatedAt                           │
│                                     │
│ UQ: (CashDrawerSessionId, Phase,    │
│     DenominationId)                 │
└─────────────────────────────────────┘

┌─────────────────────┐
│    Denomination     │
│─────────────────────│
│ Id (PK)             │
│ FaceValue (UQ)      │
│ Name                │
│ DisplayOrder        │
│ IsActive            │
│ CreatedAt           │
│ UpdatedAt           │
└─────────────────────┘

┌─────────────────────────────────────┐
│           Ticket                    │
│─────────────────────────────────────│
│ Id (PK)                             │
│ CashDrawerSessionId (FK) ───────────┼── NOT NULL
│ ShiftId (FK → Shift, denorm)        │
│ CounterId (denorm from Area)        │
│ ...                                 │
│ Status (OPEN | CLOSED | CANCELLED)  │
│ OpenedAt                            │
│ ClosedAt                            │
│ ...                                 │
└─────────────────────────────────────┘

┌─────────────────────┐        ┌──────────────────────────────────────┐
│    DocumentType     │        │              Document                 │
│─────────────────────│        │────────────────────────────────────────│
│ Id (PK)             │──┐     │ Id (PK)                               │
│ Code (UQ)           │  │     │ Code (UQ) — PT-/PC-yyyyMMdd-NNN        │
│ Name                │  │     │ DocumentTypeId (FK) ───────────────────┼──┘
│ Direction           │  │     │ Direction (denorm, RECEIVE|PAYMENT)   │
│  (RECEIVE|PAYMENT)  │  │     │ DocumentDate                          │
│ IsActive            │  │     │ Description                           │
│ CreatedAt           │  │     │ Status (ACTIVE | VOIDED)               │
│ UpdatedAt           │  │     │ CreatedAt / UpdatedAt                  │
└─────────────────────┘  │     └──────────────┬──────────────┬─────────┘
                          │                    │ 1:1          │ 1:1
                          │                    ▼              ▼
                          │     ┌─────────────────────┐  ┌─────────────────────┐
                          │     │      Receive        │  │      Payment        │
                          │     │─────────────────────│  │─────────────────────│
                          │     │ DocumentId (PK/FK)   │  │ DocumentId (PK/FK)   │
                          │     │ CashDrawerSessionId  │  │ CashDrawerSessionId  │
                          │     │  (FK → CashDrawer-   │  │  (FK → CashDrawer-   │
                          │     │  Session)            │  │  Session)            │
                          │     │ CounterId            │  │ CounterId            │
                          │     │ Amount               │  │ Amount               │
                          │     │ PayerName            │  │ PayeeName            │
                          │     │ CreatedAt            │  │ CreatedAt            │
                          │     └─────────────────────┘  └─────────────────────┘
                          └── (used by Document.DocumentTypeId, FK Restrict)
```

**Note:** `Receive`/`Payment` use `DocumentId` as their own primary key (shared with `Document.Id`), not a
separate identity column — see [§8.1](#8-cash-vouchers-receive--payment) for the shared-PK 1:1 rationale.
