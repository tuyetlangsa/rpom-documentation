# Printing & Devices

> **Source-code verified**: 2026-08-24

## 1. Overview

The Printing & Devices feature covers three tightly integrated subsystems:

| Subsystem | Purpose |
|---|---|
| **Printing** | Physical receipt/kitchen-slip printing via a queue-based architecture. A Windows Print Service polls pending jobs, fetches print data, binds it into a `.repx` template shipped on disk with the service, and sends it to the Windows spooler. |
| **POS Terminal** | Register POS client machines, heartbeat tracking, activate/deactivate. |
| **Customer Display** | Register customer-facing screens (1:1 bound to a POS terminal), token activation, polling for QR/payment state, idle media display. |

All three subsystems are managed from the **ERP back-office** (NextERP), with some runtime flows exposed to the POS (print trigger, print config at cashier and KDS) and the guest-facing customer display.

**Design decisions**: the printing subsystem was reworked on 2026-08-06. The full rationale — the end-to-end
flow, why `KET_THUC` reads an immutable snapshot, why templates moved out of the database, and every
accepted trade-off — is recorded in `Rpom-backend/docs/superpowers/specs/2026-08-06-print-decisions-design.md`.
This document reflects the result of that design; read the spec for the "why."

**Follow-up (2026-08-07)**: closing a ticket, printing its final bill, and reprinting a closed bill were
split into three independent mechanisms — one misnamed config (`print.auto_close_after_payment`, which
never closed anything) is retired in favour of two correctly-named ones, and the enqueue endpoint no longer
closes the ticket, which is what makes reprint possible. Rationale:
`Rpom-backend/docs/superpowers/specs/2026-08-07-final-bill-print-flow-design.md`. §6.2.2, §6.2.3, §6.5,
§11.2 and §12 below reflect this change.

---

## 2. Entity Map

### 2.1 Printer

File: `Rpom-backend/src/Rpom.Domain/Operations/Printer.cs`

| Field | Type | Notes |
|---|---|---|
| `Id` | int | PK |
| `Code` | string(20) | Auto-derived from PrinterName (truncated to 20). **Not** globally unique — see scoped indexes below |
| `Name` | string(100) | Display name |
| `Type` | string(20) | `KITCHEN` OR `CASHIER` (see PrinterType.cs) |
| `KitchenStationId` | int? | FK to KitchenStation. Set when Type=KITCHEN, NULL when CASHIER |
| `CounterId` | int? | FK to Counter. Set when Type=CASHIER, NULL when KITCHEN |
| `IpAddress` | string(45)? | IPv4 (15) or IPv6 (45) max |
| `PrinterName` | string(100)? | OS-level printer name (Windows printer share name) |
| `PrintCopy` | smallint | Default 1. Number of copies per job |
| `IsActive` | bool | Default true |
| `CreatedAt` | DateTime | |
| `UpdatedAt` | DateTime | |
| Navigation: `KitchenStation` | virtual | |
| Navigation: `Counter` | virtual | |

**Check constraint** (PrinterConfiguration.cs line 23-25):
```sql
CONSTRAINT ck_printer_type CHECK (type IN ('KITCHEN', 'CASHIER'))
```

**XOR constraint**: `KitchenStationId` and `CounterId` are mutually exclusive:
- `KITCHEN` → `KitchenStationId` set, `CounterId` NULL
- `CASHIER` → `CounterId` set, `KitchenStationId` NULL

This is enforced at the application layer in handler code, not via DB check constraint (the columns are nullable, so a CHECK with `(counter_id IS NOT NULL) <> (kitchen_station_id IS NOT NULL)` cannot be added because both CAN be NULL for an old/untyped printer — currently handled in `RegisterPrinters` handler which determines type from which scope parameter is passed).

**Indexes** (PrinterConfiguration.cs):
- `(CounterId, PrinterName)` unique filtered — `ux_printer_counter_name` WHERE `counter_id IS NOT NULL AND printer_name IS NOT NULL` (line 30-34)
- `(KitchenStationId, PrinterName)` unique filtered — `ux_printer_station_name` WHERE `kitchen_station_id IS NOT NULL AND printer_name IS NOT NULL` (line 36-40)
- `Type` — line 42
- `KitchenStationId` — line 43
- `CounterId` — line 44

**Uniqueness scoped to (scope, printer name)** (changed 2026-08-13, commit `bf82a66`): Printer identity is `(scope, PrinterName)`, not `Code`. The old global unique on `Code` rejected two legitimate scenarios: the same printer name seen by both a counter and a kitchen PC, and two different printers whose names share a 20-char prefix (truncated `Code` collision). `RegisterPrinters` saves a whole scope in one call, so either collision failed the entire registration and left the station with no printers at all. The new filtered unique indexes enforce that within a scope (counter or kitchen station), each `PrinterName` is unique — which is what the domain actually requires.

### 2.2 PrintType (enum constants)

File: `Rpom-backend/src/Rpom.Domain/Operations/PrintType.cs`

| Constant | Value | Usage |
|---|---|---|
| `TamTinh` | `TAM_TINH` | Provisional bill (tạm tính) — cashier-triggered |
| `KetThuc` | `KET_THUC` | Final paid bill (kết thúc) — auto on full payment (if configured) or cashier-triggered |
| `Bep` | `BEP` | Kitchen order slip (in bếp) — auto on SendOrder |
| `KiemMon` | `KIEM_MON` | Item-check slip (phiếu kiểm món) — cashier-triggered, no money on it |

`KIEM_MON` was added 2026-08-06. It was previously implemented only in the Operations FE (`FoodCheckPrintModal.tsx`, via `window.print()`) with no backend counterpart; it was kept because it reflects real restaurant practice, even though it appears in no FR (see `Features_and_Screens.md` FE-47/FE-54, which cover `TAM_TINH`/`KET_THUC` but not this type). See design spec §2.3.

These constants are reused across `Printer.Type`, `PrintConfig.PrintType`, and `PrintJob.PrintType`.

### 2.3 PrintEntityType (enum constants)

File: `Rpom-backend/src/Rpom.Domain/Operations/PrintEntityType.cs`

| Constant | Value | Meaning |
|---|---|---|
| `Ticket` | `TICKET` | `EntityId` → Ticket.Id (for TAM_TINH / KET_THUC / KIEM_MON) |
| `OrderItem` | `ORDER_ITEM` | `EntityId` → OrderItem.Id (for BEP, regular item) |
| `OrderItemDetail` | `ORDER_ITEM_DETAIL` | `EntityId` → OrderItemDetail.Id (for BEP, set-menu component) |

### 2.4 PrintConfig

File: `Rpom-backend/src/Rpom.Domain/Operations/PrintConfig.cs`

| Field | Type | Notes |
|---|---|---|
| `Id` | int | PK |
| `CounterId` | int? | Cashier scope (XOR with KitchenStationId) |
| `KitchenStationId` | int? | Kitchen scope (XOR with CounterId) |
| `PrintType` | string(20) | `TAM_TINH` \| `KET_THUC` \| `BEP` \| `KIEM_MON` |
| `PrinterName` | string(100) | Windows printer name selected by staff |
| `UpdatedAt` | DateTime | |
| Navigation: `Counter` | virtual | |
| Navigation: `KitchenStation` | virtual | |

**Check constraints** (PrintConfigConfiguration.cs lines 19-22):
```sql
CONSTRAINT ck_print_config_type CHECK (print_type IN ('TAM_TINH', 'KET_THUC', 'BEP', 'KIEM_MON'))
CONSTRAINT ck_print_config_scope CHECK ((counter_id IS NOT NULL) <> (kitchen_station_id IS NOT NULL))
```

**Unique indexes** (lines 26-33):
- `ux_print_config_counter_type` on `(CounterId, PrintType)` WHERE `counter_id IS NOT NULL`
- `ux_print_config_kitchen_type` on `(KitchenStationId, PrintType)` WHERE `kitchen_station_id IS NOT NULL`

One row per (scope, print type). `SavePrintConfig` handler upserts.

### 2.5 PrintJob

File: `Rpom-backend/src/Rpom.Domain/Operations/PrintJob.cs`

| Field | Type | Notes |
|---|---|---|
| `Id` | long (bigint) | PK — high-volume queue, uses bigint |
| `PrintType` | string(20) | `TAM_TINH` \| `KET_THUC` \| `BEP` \| `KIEM_MON` |
| `EntityType` | string(20) | `TICKET` \| `ORDER_ITEM` \| `ORDER_ITEM_DETAIL` |
| `EntityId` | long | The id of the entity to render |
| `PrinterName` | string(100) | Resolved from PrintConfig at enqueue time |
| `CounterId` | int? | Cashier scope (XOR with KitchenStationId) |
| `KitchenStationId` | int? | Kitchen scope (XOR with CounterId) |
| `Status` | string(20) | `PENDING` \| `PRINTED` \| `FAILED` (default PENDING) |
| `ErrorMessage` | string(1000)? | Failure detail. NULL until FAILED. |
| `CreatedAt` | DateTime | Poll cursor — ordering by CreatedAt |
| `PrintedAt` | DateTime? | Set when status → PRINTED |
| Navigation: `Counter` | virtual | |
| Navigation: `KitchenStation` | virtual | |

**Check constraints** (PrintJobConfiguration.cs lines 23-28):
```sql
CONSTRAINT ck_print_job_type CHECK (print_type IN ('TAM_TINH', 'KET_THUC', 'BEP', 'KIEM_MON'))
CONSTRAINT ck_print_job_status CHECK (status IN ('PENDING', 'PRINTED', 'FAILED'))
CONSTRAINT ck_print_job_scope CHECK ((counter_id IS NOT NULL) <> (kitchen_station_id IS NOT NULL))
```

Migration: `20260806151719_AddKiemMonPrintType` widened both check constraints to add `KIEM_MON`.

### 2.6 PrintJobStatus (enum constants)

File: `Rpom-backend/src/Rpom.Domain/Operations/PrintJobStatus.cs`

| Constant | Value |
|---|---|
| `Pending` | `PENDING` |
| `Printed` | `PRINTED` |
| `Failed` | `FAILED` |

Lifecycle: `PENDING → PRINTED | FAILED`. No retry — reprint = brand new PrintJob.

### 2.7 PosTerminal

File: `Rpom-backend/src/Rpom.Domain/Operations/PosTerminal.cs`

| Field | Type | Notes |
|---|---|---|
| `Id` | int | PK |
| `Name` | string(100) | Display name |
| `DeviceToken` | string(64) | Secret token, generated as GUID N (32 hex chars) on register |
| `LastSeenAt` | DateTime? | Heartbeat — updated when terminal creates QR |
| `IsActive` | bool | Default true |
| `CreatedAt` | DateTime | |
| `UpdatedAt` | DateTime | |

`CounterId` was dropped by migration `20260720212735_DropPosTerminalCounter` — a POS terminal is no longer bound to a single counter. The operating counter is decided at runtime by the cashier's open `CashDrawerSession` and the ticket being handled.

**Indexes** (PosTerminalConfiguration.cs):
- `DeviceToken` unique — line 19

### 2.8 CustomerDisplay

File: `Rpom-backend/src/Rpom.Domain/Operations/CustomerDisplay.cs`

| Field | Type | Notes |
|---|---|---|
| `Id` | int | PK |
| `PosTerminalId` | int | FK to PosTerminal (1:1) |
| `Name` | string(100) | Display name |
| `DeviceToken` | string(64) | Secret token, generated as GUID N on register |
| `ActivatedClientId` | string(64)? | Client-generated identifier that claimed this token. NULL = not activated |
| `ActivatedAt` | DateTime? | When first activation happened |
| `IdleMediaUrl` | string(500)? | URL to image/video displayed when idle. NULL → fallback to global config |
| `LastSeenAt` | DateTime? | Heartbeat — updated on every poll |
| `IsActive` | bool | Default true |
| `CreatedAt` | DateTime | |
| `UpdatedAt` | DateTime | |
| Navigation: `PosTerminal` | virtual | |

**Indexes** (CustomerDisplayConfiguration.cs):
- `DeviceToken` unique — line 21
- `PosTerminalId` unique — line 22 (enforces 1:1 with PosTerminal)

---

## 3. Sub-feature: Printer Registration

### 3.1 Flow

Printer registration is performed by the **Windows Print Service**, not by the ERP user. When the Print Service starts (or on a configurable interval), it enumerates the Windows printers it sees and calls `RegisterPrinters` to sync them to the server.

**Endpoint**: `POST /api/print/printers/register`
**Permission**: `print:service_access` (service-account scope only)
**Handler**: `RegisterPrinters.cs`

**Request**:
```json
{
  "counterId": null,
  "kitchenStationId": 3,
  "printers": [
    { "printerName": "EPSON TM-T88VI", "ipAddress": "192.168.1.50" },
    { "printerName": "Zebra ZD621", "ipAddress": "192.168.1.51" }
  ]
}
```

**Logic**:
1. Scope validation — exactly one of `CounterId` or `KitchenStationId` must be set. If both or neither → `PrintConfigErrors.InvalidScope` (`RegisterPrinters.cs:23-25`).
2. Type derivation — if `CounterId` is set → type=`CASHIER`, else → type=`KITCHEN` (`line 28`).
3. Load existing printers for that scope (`lines 30-32`).
4. For each incoming printer: match by `PrinterName`. If new → insert. If existing → update `IpAddress` + reactivate (`lines 36-67`).
5. Any existing printer NOT in the incoming list → mark `IsActive = false` (`lines 63-66`). This handles printer removal at the OS level.
6. Code is auto-derived as `PrinterName[..20]` (truncated to 20 chars, `line 43`).

The service enumerates and reports **every** printer it sees, unconditionally, once at startup — it never decides which printer serves which print type. Staff make that assignment separately (§4). See design spec §2.7.

### 3.2 Printer Type XOR Assignment

Design rationale: a physical printer either prints kitchen slips (BEP) for a kitchen station, OR prints cashier receipts (TAM_TINH/KET_THUC/KIEM_MON) for a counter. It cannot do both simultaneously because:

- **Physical location**: kitchen printers are in the kitchen area, cashier printers at the counter. Routing a kitchen slip to a cashier printer (or vice versa) makes no operational sense.
- **Config scope**: `PrintConfig` maps a `PrintType` + `CounterId` (or `KitchenStationId`) to a `PrinterName`. If a printer were assigned to both, the config lookup would be ambiguous.
- **Print Service scope**: each Print Service instance is deployed per counter OR per kitchen station, not both. The service registers only the printers it manages.

This is enforced by the `RegisterPrinters` handler (`RegisterPrinters.cs:23-25`) and by the `PrintConfig.SavePrintConfig` handler which validates that the printer is registered for the correct scope (`SavePrintConfig.cs:25-29`).

---

## 4. Sub-feature: Print Config

### 4.1 Flow

The cashier maps a (Counter, PrintType) to a specific Windows printer name for `TAM_TINH`/`KET_THUC`/`KIEM_MON`; the KDS does the same for `(KitchenStation, BEP)`. This mapping is used at enqueue time to resolve which printer to send the job to. There is no NextERP printer-config window — this is a cashier/KDS runtime flow, not a back-office one (see design spec §1.1).

**Endpoint (cashier)**: `PUT /api/cashier/print-config`
**Permission**: `print:config_manage`
**Handler**: `SavePrintConfig.cs`

**Request**:
```json
{
  "counterId": 1,
  "kitchenStationId": null,
  "printType": "TAM_TINH",
  "printerName": "EPSON TM-T88VI"
}
```

**Logic**:
1. Scope validation — exactly one of `CounterId` / `KitchenStationId` (`SavePrintConfig.cs:21-23`).
2. Printer validation — the printer must already be registered for that scope AND be active (`lines 25-29`). If not → `PrintConfigErrors.PrinterNotRegistered`.
3. Upsert by unique index `(scope, PrintType)` — update `PrinterName` if exists, insert otherwise (`lines 32-49`).

The same `SavePrintConfig` endpoint serves both the cashier and kitchen pickers — it already accepts either scope, so no kitchen-specific save endpoint was needed when `KIEM_MON`/kitchen printers were added.

### 4.2 Config Scope Rules

| PrintType | Scope | Example |
|---|---|---|
| `KIEM_MON` | Counter | Item-check slip at counter 1 |
| `TAM_TINH` | Counter | Provisional bill at counter 1 |
| `KET_THUC` | Counter | Final bill at counter 1 |
| `BEP` | KitchenStation | Kitchen slip for kitchen station 3 |

Each scope can have at most one printer per PrintType (enforced by unique filtered indexes).

### 4.3 Counter Printers (read)

**Endpoint (cashier)**: `GET /api/cashier/printers?counterId=`
**Handler**: `GetCounterPrinters.cs`

Returns active printers registered for a given counter. Used by the cashier UI to populate the printer picker dropdown in the config window.

### 4.4 Kitchen Station Printers (read)

**Endpoint (kitchen)**: `GET /api/kitchen/printers?kitchenStationId=`
**Permission**: `print:config_manage`
**Handler**: `GetKitchenStationPrinters.cs`

Added 2026-08-06 to give the KDS a printer picker mirroring the cashier one. Deliberately its own use case rather than a generalized `GetCounterPrinters` — per the project's CQRS rule, each use case owns its own `Response` even when the shape is nearly identical (`GetKitchenStationPrinters.cs:8-13`: `Query(KitchenStationId)` → `Response(IReadOnlyList<PrinterItem>)`, filtered on `Printer.KitchenStationId` + `IsActive` + non-null `PrinterName`).

`print:config_manage` was granted to the `KitchenStaff` demo role for this (`DemoStaffSeeder.cs:286`) — the same permission the cashier uses for its own config screen, so no new permission was introduced.

---

## 5. Templates ship with the Print Service, not the database

Until 2026-08-06 there was a DB-side `PrintTemplate` table with an upload/list/delete flow through NextERP and
an incremental-sync endpoint the Print Service would poll (`GetUpdatedTemplates?sinceVersion=`). That whole
subsystem — entity, EF config, `PrintTemplateErrors`, the four use cases, their four endpoints, the
`print:template_manage` permission, and the `print_templates` table — was **deleted**
(migration `20260806153513_DropPrintTemplates`).

**Why**: operational configuration (which printer serves which print type) changes as hardware and staffing
change, and must stay visible and editable centrally — that's what §2.4 and `PrintConfig` are for. A bill
layout, by contrast, is drawn once with DevExpress Report Designer on a Windows machine, and editing it means
opening that same tool on that same machine. Syncing it through the database and an ERP upload screen added a
whole versioning mechanism for an asset that is edited by copying a file. The four `.repx` files now ship on
disk with the Windows Print Service; changing a layout means replacing the file and restarting the service.

Full rationale: design spec §2.8.

---

## 6. Sub-feature: Print Jobs (Queue)

### 6.1 Why a Queue (Not Direct Print)

Design decision: print jobs are **queued** in the database rather than printed synchronously from the API handler. Reasons:

1. **Decoupling**: the API server (ASP.NET Core on Linux) cannot directly access Windows printer spoolers. The Windows Print Service is a separate process (Windows desktop app) that polls the queue.
2. **Resilience**: if the printer is offline or the Print Service is down, the queued job persists in `PENDING` status. It will be picked up when the service recovers — no data loss.
3. **Back-pressure**: the queue caps `Take` at 100 jobs per poll (`GetPrintJobs.cs:22`), preventing a flood of jobs from overwhelming a printer.
4. **Reprint**: reprints are new PrintJobs with a new `Id` and `CreatedAt`. There is no retry mechanism on a FAILED job — the cashier must trigger a reprint.

### 6.2 Enqueue Sources

There are two enqueue paths:

#### 6.2.1 Kitchen Jobs (auto on SendOrder)

When the cashier sends orders to the kitchen (`SendOrder` handler), `IPrintJobEnqueuer.EnqueueKitchenJobsAsync` is called.

The enqueuer (`PrintJobEnqueuer.cs`) performs:

1. **Regular items** (have `KitchenStationId`): creates one `PrintJob` per `OrderItem` with `EntityType = ORDER_ITEM`, routed to the printer configured for that station's `BEP` print type (`lines 32-45`).
2. **Set-menu containers** (null `KitchenStationId`): the container item itself has no station. Instead, each `OrderItemDetail` is checked — if the detail's `Item.KitchenStationId` is non-null, a `PrintJob` with `EntityType = ORDER_ITEM_DETAIL` is created, routed to that station's printer (`lines 48-72`).
3. **Skip logic**: items with no station are silently skipped. If a station has no `PrintConfig` → that job is skipped (kitchen printing is best-effort).

One slip per order item, never a combined slip, because items route to different kitchen stations and cannot share one (design spec §1.1). Each slip still carries the order context (order number, ticket code, table, area) via `GetPrintData` (§6.3.2).

Note: `EnqueueKitchenJobsAsync` does NOT call `SaveChanges`. The calling handler (`SendOrder`) owns the transaction, so the print jobs are persisted atomically alongside the order state changes.

#### 6.2.2 Final Bill (auto on CloseTicket, config-gated)

**Config renamed 2026-08-07**: `print.auto_close_after_payment` → `print.auto_print_on_close`
(`ConfigCodes.cs:50`). The old name was simply wrong — despite reading as "auto-close the ticket once
payment is complete," it never closed anything. Its only consumer was, and still is, **inside**
`CloseTicket` itself, after the ticket is already closing; it gates whether the print job is enqueued, not
whether the ticket closes. No payment handler has ever called `CloseTicket`. The rename makes the constant
say what it does: **this flag gates the print, not the close.** See design spec
`2026-08-07-final-bill-print-flow-design.md` §1.1 for the full history of the naming error.

When a ticket is closed, `CloseTicket` checks the `print.auto_print_on_close` config value
(`CloseTicket.cs:236-240`). **Only if it is `"true"`** does it call `IPrintJobEnqueuer.EnqueueFinalBillAsync`
(`CloseTicket.cs:242-244`) to enqueue a `KET_THUC` print job.

This config **defaults to `true`** (`ConfigValueSeeder.cs:68-69`) — out of the box, closing a ticket prints
its final bill, which is what the FE's "Kết thúc" button relies on. Setting it to `false` suppresses the
auto-print; the cashier then has to trigger `KET_THUC` explicitly via §6.2.3 — which, since 2026-08-07, is a
pure enqueue that does not touch ticket status.

The enqueuer looks up `PrintConfig` for `(CounterId, KET_THUC)`; **if none is configured it silently skips** —
the ticket still closes, no job is created, and nothing surfaces to the cashier. That silence is deliberate
(§13.6): a missing printer must never block closing a bill.

**Migration note**: on an existing database the retired `print.auto_close_after_payment` row is not deleted —
`ConfigValueSeeder` is additive, never destructive — it simply becomes an orphan that nothing reads anymore.
`print.auto_print_on_close` is inserted fresh with its default `true`. A deployment that had deliberately set
the old flag to `false` (to suppress auto-print) will find auto-print **back on** after this change, because
the new row is seeded independently of the old row's value. Anyone in that situation must set
`print.auto_print_on_close` to `false` to restore the previous behaviour.

**New, independent config**: `pos.auto_close_on_full_payment` (`ConfigCodes.cs:57`), seeded `false`
(`ConfigValueSeeder.cs:70-71`). This is the flag that actually answers "should the ticket close itself when
paid?" — and it is read by the **FE**, not the backend (see §6.5). Seeded off deliberately: closing is
destructive and irreversible (no reopen handler exists), so the default keeps it a deliberate cashier
action.

#### 6.2.3 Cashier-Triggered Print

**Endpoint (cashier)**: `POST /api/print/jobs`
**Permission**: `print:trigger`
**Handler**: `EnqueuePrintJob.cs`

Used for `TAM_TINH` (provisional bill), `KIEM_MON` (item-check slip), and `KET_THUC` (final bill — both the
manual "In kết thúc" trigger and reprint of an already-closed ticket, per §6.5). `EnqueuePrintJob.Handler`
accepts exactly these three types (`EnqueuePrintJob.cs:29-34`) — `BEP` is rejected here because kitchen jobs
only ever come from `SendOrder` via `PrintJobEnqueuer` (§6.2.1), never a direct cashier trigger.

**This is now a pure enqueue (changed 2026-08-07).** The close-then-print branch that used to call
`CloseTicket` before enqueueing `KET_THUC` was deleted from `EnqueuePrintJobEndpoint.cs`; the endpoint stamps
the printer from `PrintConfig` and inserts a `PENDING` job, nothing else. `EnqueuePrintJob.Handler` has no
ticket-status check anywhere in it (`EnqueuePrintJob.cs:16-56`) — it works identically whether the ticket is
OPEN or CLOSED.

**Why this matters for reprint**: a reprint targets a ticket that is already `CLOSED`, and `CloseTicket.cs:53`
rejects any ticket that is not `OPEN` (`TicketErrors.NotOpen`). As long as this endpoint called `CloseTicket`
first, reprinting a closed bill was structurally impossible — the close call would fail every time before the
print job was ever created. Deleting the close step is what makes §6.5's "In lại" button work at all. The old
branch had no callers to begin with: no FE code ever sent `KET_THUC` to this endpoint expecting a close: the
real close flow always went through the dedicated `POST /api/cashier/tickets/{id}/close` endpoint plus
§6.2.2's auto-print.

The counter is derived server-side from `Ticket.CounterId` (denormalized), not from the request (`EnqueuePrintJob.cs:38-41`). This prevents a cashier from printing another counter's bill.

If no `PrintConfig` exists for the scope → `PrintJobErrors.ConfigMissing` (`line 53`).

### 6.3 Print Service Poll & Process

The Windows Print Service repeatedly polls:

| Action | Endpoint | Purpose |
|---|---|---|
| Poll pending jobs | `GET /api/print/jobs?counterId=&kitchenStationId=&take=20` | Get next batch of PENDING jobs |
| Fetch print data | `GET /api/print/data?type=&entityType=&entityId=` | Get the payload to render (bill/order/item-check data) |
| Report outcome | `POST /api/print/jobs/{id}/status` | Mark job PRINTED or FAILED |

All these endpoints require `print:service_access` permission (service-account). There is no template-sync
endpoint — the `.repx` files the service binds against live on its own disk (§5).

The poll filters by **scope only, never by print type**: a counter service takes every `PENDING` job for its
counter and reads `printType` off each job to pick the `.repx` and the `GetPrintData` query. Adding a
type filter would only force multiple round trips where one suffices (design spec §2.9).

#### 6.3.1 GetPrintJobs

File: `GetPrintJobs.cs`

Polls pending jobs filtered by scope (CounterId XOR KitchenStationId) and ordered by `CreatedAt` then `Id`. Capped at `Take` (default 20, max 100). Returns only metadata — the actual print data is fetched separately per job.

#### 6.3.2 GetPrintData

File: `GetPrintData.cs`

Returns the full payload for rendering. All reads are `.AsNoTracking()` (added 2026-08-06 — the endpoint never
mutates, so change tracking bought nothing but overhead). Response shape and data source vary by print type:

| PrintType | Data source | Money fields | Payments |
|---|---|---|---|
| `BEP` | `OrderItem` / `OrderItemDetail` (`HandleBepAsync`, `GetPrintData.cs:81-192`) | N/A — no ticket header | `null` |
| `KIEM_MON` | `TicketItemSum` + `Ticket` header (`HandleKiemMonAsync`, `:194-256`) | all zeroed | `null` |
| `TAM_TINH` | `TicketItemSum` + `Ticket` header, live rows (`HandleProvisionalBillAsync`, `:258-319`) | live | `null` |
| `KET_THUC` | `TicketInvoice` + `TicketInvoiceLine`, immutable close-time snapshot (`HandleFinalBillAsync`, `:321-399`) | snapshot | live `TicketPaymentDetails` (Status=Success) |

Every `Items` element uses the flat `GetPrintData.ItemLine` contract. In addition to item name,
quantity, UOM, unit price, total amount, display order, set-menu name and notes, each line exposes:

| JSON field | Meaning | `TAM_TINH` source | `KET_THUC` source |
|---|---|---|---|
| `discountAmount` | Total line + ticket discount amount allocated to the bucket | `TicketItemSum.TotalDiscount` | `TicketInvoiceLine.TotalDiscount` |
| `lineDiscountPercent` | Effective line discount percentage | `TicketItemSum.LineDiscountPercent` | `TicketInvoiceLine.LineDiscountPercent` |
| `ticketDiscountPercent` | Effective ticket discount percentage | `TicketItemSum.TicketDiscountPercent` | `TicketInvoiceLine.TicketDiscountPercent` |
| `vatPercent` | Snapshotted item VAT rate; receipt `VAT` column source | `TicketItemSum.VatPercent` | `TicketInvoiceLine.VatPercent` |
| `vatAmount` | Total line VAT, including any VAT on service charge | `TicketItemSum.TotalVat` | `TicketInvoiceLine.VatAmount` |

All five fields are non-null decimals. `BEP` and `KIEM_MON` return explicit zeroes. Receipt templates
must bind these values directly: item VAT is calculated after discount by the backend, while VAT on
service charge is calculated separately and included in `vatAmount`.

**BEP (kitchen slip)**:
- `Shop` — restaurant name/address/phone/tax from ConfigValues
- `Order` — order number, sent time, ticket code, table code, area name
- `Items` — a single-element array with item name, qty, uom, notes (and `SetMenuName` if it's a set-menu detail)
- `Ticket` and `Payments` are null

**KIEM_MON (item-check slip)**:
- `Shop` — restaurant info
- `Ticket` — same header shape as the bill (code, table, area, guest count, open time, waiter) but every
  money field (`Subtotal`, `DiscountAmount`, `ServiceChargeAmount`, `VatAmount`, `TotalAmount`,
  `RoundingAdjustment`, `PaidAmount`, `ChangeAmount`) is hard-zeroed — an item-check slip lists what's on the
  table, not what it costs
- `Items` — from `TicketItemSum` ordered by DisplayOrder; `UnitPrice`, `TotalAmount`,
  `discountAmount`, `lineDiscountPercent`, `ticketDiscountPercent`, `vatPercent`, and `vatAmount`
  are all zeroed
- `Payments` — `null`

**TAM_TINH (provisional bill)**:
- `Shop` — restaurant info
- `Ticket` — full live header, read directly off the `Ticket` row (still open, can still change)
- `Items` — from live `TicketItemSum` rows ordered by DisplayOrder, including real prices and the
  five per-line discount/VAT fields documented above
- `Payments` — `null` (no payment has necessarily happened yet)

**KET_THUC (final bill)**:
- `Shop` — restaurant info
- `Ticket` — read from `TicketInvoice`, the immutable snapshot written at ticket-close time, not the live
  `Ticket`/`TicketItemSum` rows; `AreaName` requires a join to `Area` because `TicketInvoice` stores only
  `AreaId` (`GetPrintData.cs:336-341`)
- `Items` — from immutable `TicketInvoiceLine` rows ordered by DisplayOrder, including the five
  close-time discount/VAT snapshot fields documented above
- `Payments` — successful payment details with method name and amount, still read live from
  `TicketPaymentDetails` (payments are not part of the invoice snapshot)

This split (§2.4 of the design spec) means a reprinted receipt always matches what reporting shows, because
both read the same frozen rows — where the provisional bill and item-check slip, by design, still reflect
whatever is on the ticket right now.

#### 6.3.3 UpdatePrintJobStatus

File: `UpdatePrintJobStatus.cs`

Transitions a job from `PENDING` to `PRINTED` or `FAILED`. On `PRINTED`, sets `PrintedAt = now` and clears `ErrorMessage`. On `FAILED`, stores the error message from the Print Service.

This is a terminal state — there is no retry path. If the job fails, the cashier must trigger a reprint from the POS UI (which creates a brand new `PENDING` PrintJob). There is also no job-status visibility for the cashier — see §13.6.

### 6.4 PrintJob Lifecycle Diagram

```
SendOrder                    CloseTicket               Cashier button
    |                       (if auto-close on)        (TAM_TINH / KET_THUC / KIEM_MON)
    v                            v                          v
EnqueueKitchenJobs        EnqueueFinalBill           EnqueuePrintJob
    |                            |                          |
    v                            v                          v
 PrintJob(PENDING)          PrintJob(PENDING)         PrintJob(PENDING)
    |                            |                          |
    +----------------------------+--------------------------+
                             |
                        Print Service polls
                        GET /api/print/jobs (scope filter only)
                             |
                        For each job:
                        1. GET /api/print/data (payload, keyed by printType)
                        2. Load {printType}.repx from local disk (ships with the service)
                        3. Bind payload into report, set PrinterName = job.printerName
                        4. Render + spool (DevExpress, STA thread)
                        5. POST /api/print/jobs/{id}/status
                             |
                     +-------+--------+
                     |                |
                     v                v
               PRINTED            FAILED
               (terminal)     (terminal — reprint as new job)
```

### 6.5 FE Integration (Operations App)

The Operations FE (`Operations-Management-System-FE`) moved off browser printing and onto this queue on 2026-08-06/07 (6 commits: `e8f2131`, `fecb529`, `ff4c850`, `c41c662`, `3e280a5`, `94f9810`).

**Service module** — `Operations-Management-System-FE/src/services/printService.ts` wraps every print-related call the FE makes:
- `enqueuePrintJob` (`printService.ts:51-55`) → `POST /api/print/jobs`
- `listCounterPrinters` (`printService.ts:58-60`) → `GET /api/cashier/printers`
- `listKitchenStationPrinters` (`printService.ts:63-67`) → `GET /api/kitchen/printers`
- `savePrintConfig` (`printService.ts:70-74`) → `PUT /api/cashier/print-config`
- `PRINT_TYPE` constants + `PrintType` type (`printService.ts:5-12`) mirror the backend `PrintType` enum

**Print triggers** — three buttons on the cashier payment screen, wired identically in both `CashPaymentScreen.tsx` and `QrPaymentScreen.tsx` (same payment step used for cash and QR tenders):

| Button label | PrintType | Handler | File:line |
|---|---|---|---|
| "In kiểm món" | `KIEM_MON` | `handlePrint(PRINT_TYPE.kiemMon, ...)` | `CashPaymentScreen.tsx:602`, `QrPaymentScreen.tsx:653` |
| "In tạm tính" | `TAM_TINH` | `handlePrint(PRINT_TYPE.tamTinh, ...)` | `CashPaymentScreen.tsx:603`, `QrPaymentScreen.tsx:654` |
| "In kết thúc" | `KET_THUC` | `handlePrint(PRINT_TYPE.ketThuc, ...)` | `CashPaymentScreen.tsx:620`, `QrPaymentScreen.tsx:672` |

Button labels are defined in the shared `PaymentActionBar.tsx`. Each screen's local `handlePrint` (`CashPaymentScreen.tsx:531-544`, `QrPaymentScreen.tsx:474-487`) calls `enqueuePrintJob({ printType, entityType: 'TICKET', entityId: ticketId })` and surfaces failure via `notify.apiError(res)` — e.g. the `PrintJob.ConfigMissing` 409 from §6.2.3 shows up to the cashier as a toast, not a silent failure.

**"In kết thúc" was a dead button before 2026-08-07.** `PaymentActionBar.tsx` always had a `print-finish` entry in its `ACTIONS` list, labelled "In & kết thúc," with a disabled rule gated on `canCloseTicket` — but its `onClick` fell through to `undefined`; there was no prop to wire it to. Pressing it did nothing. It is now relabelled "In kết thúc" (`PaymentActionBar.tsx:20`), takes a new `onPrintFinal` prop (`PaymentActionBar.tsx:30`), and is gated on `print:trigger` instead of `ticket:close` (`PaymentActionBar.tsx:44`, `canPrint = can(PERMISSIONS.PRINT_TRIGGER)`) — a print action should require the print permission, not the close permission. Both payment screens wire it to `handlePrint(PRINT_TYPE.ketThuc, ...)` (table above), which is the same pure-enqueue call as the other two buttons and does not close the ticket.

**"In lại" (reprint)** — new button in `TicketDetailPanel.tsx` (mounted on `TicketListPage`, the ticket-history screen). `handleReprint` (`TicketDetailPanel.tsx:30-46`) calls the identical `enqueuePrintJob({ printType: PRINT_TYPE.ketThuc, entityType: 'TICKET', entityId: ticketId })`, gated on `print:trigger` (`canPrint`, `TicketDetailPanel.tsx:25`). This works specifically because §6.2.3's endpoint no longer closes: a ticket on this list is already `CLOSED`, and a close-then-print endpoint would reject it every time.

**Auto-close on full payment** — both payment screens read `pos.auto_close_on_full_payment` via the new `getPosSettings()` call on mount (`CashPaymentScreen.tsx:117-124`, `QrPaymentScreen.tsx:171-178`; default `false` if the call fails, so a transient error just means the cashier closes manually). When the flag is on:
- `CashPaymentScreen.tsx:538` — after a successful cash payment, if `isFullyPaid && autoCloseOnFullPayment` (and not a refund), it calls `handleFinish()` — the same function the "Kết thúc" button calls.
- `QrPaymentScreen.tsx:276` — inside `showQrSuccess` (the QR-success handler, `QrPaymentScreen.tsx:254`), if `data.isFullyPaid && autoCloseOnFullPayment`, it calls the `onFinishTicket` prop.

Either path lands on the same `POST /api/cashier/tickets/{id}/close` call the manual button uses, so §6.2.2's auto-print behaviour follows automatically — closing via this flag still prints the final bill if `print.auto_print_on_close` is on. The FE, not the backend, owns this decision (design spec §2.1): no payment handler closes a ticket server-side.

Verified end-to-end on 2026-08-07: closing ticket 10029 produced `print_jobs` row `KET_THUC / TICKET / 10029 / EPSON_QUAY1 / PENDING`, and `GET /api/print/data?type=KET_THUC&entityId=10029` returned the full payload from the `TicketInvoice` snapshot. Separately, `POST /api/print/jobs` with `KET_THUC` against ticket 10029 while its status was `CLOSED` succeeded (`{"printJobId":3,"printerName":"EPSON_QUAY1"}`), producing a second job row for the same ticket alongside the auto-print job — confirming reprint against a closed ticket now works.

The combined close-then-print endpoint described in §13.5 no longer exists — see that section for why it was removed.

**Browser printing removed entirely** — commit `ff4c850` deleted `src/components/ProvisionalBillPrint/`, `src/components/FoodCheckPrint/`, and `src/components/TicketPrint/printStyles.ts` (467 lines, the last of the `window.print()`-based receipt rendering). All physical printing now goes through the queue; there is no client-side fallback if the Print Service is unreachable (see §13.6, "Cashiers cannot see job state").

**Config panels** — one component, `src/components/PrintConfigPanel/PrintConfigPanel.tsx`, serves both scopes (`counterId` or `kitchenStationId` prop, mutually exclusive), listing that scope's registered printers via `listCounterPrinters`/`listKitchenStationPrinters` and saving a printer per print type via `savePrintConfig`.

- **Cashier** — mounted on the floor plan (`FloorMap.tsx`, route `/so-do-ban`), opened by a printer icon in the page header next to "Tải lại". Rendered only when `!isOrderStaffApp && counterId != null`, so the Order persona sharing this page never sees it. Configures `KIEM_MON`, `TAM_TINH`, `KET_THUC`.
  **Why the floor plan** (moved here 2026-08-13; previously `/vao-ca`, and before that planned for the payment screen): printer mapping is counter setup, not shift bookkeeping and not a per-transaction action. The payment screen is unreachable without an active ticket, and the clock-in screen is passed through once at the start of a shift — a cashier whose printer breaks mid-shift had to clock out and back in to reach the panel. The floor plan is the cashier's home screen, always reachable, and already resolves `counterId` for its own data loading.
- **KDS** — mounted in the kitchen header (`KitchenHeader.tsx:195-201`). Trigger button is rendered only when a kitchen station is selected (`KitchenHeader.tsx:110-120`, `station ? (...) : null`). Configures `BEP` only.

**Known gap**: the backend has no endpoint that reads `PrintConfig` back, so neither panel can show which printer is currently assigned — the printer `<select>` starts empty every time the panel opens, even if a mapping was already saved (documented in the component's own doc comment, `PrintConfigPanel.tsx:22-29`). A `GET /api/cashier/print-config` would fix it; it's a follow-up, not a bug to fix now.

---

## 7. Sub-feature: POS Terminal

### 7.1 Registration

**Endpoint (ERP)**: `POST /api/pos-terminals`
**Handler**: `RegisterPosTerminal.cs`

**Request**:
```json
{
  "counterId": 1,
  "name": "Quay so 1 - May POS A"
}
```

**Logic**:
1. Validate counter exists and is active (`RegisterPosTerminal.cs:34-36`).
2. Generate `DeviceToken = Guid.NewGuid().ToString("N")` (32 hex chars, no dashes, `line 42`).
3. Create `PosTerminal` with `IsActive = true` (`lines 38-46`).
4. Write `AuditLog` with action `CREATE` (`lines 50-60`).

The `DeviceToken` is a one-time secret embedded in the POS client software (provisioned at deployment). It is used for heartbeat tracking but NOT for authentication — the POS terminal uses staff credentials for API access; the token is for device identity.

### 7.2 Heartbeat

`LastSeenAt` serves as the heartbeat indicator. It is updated:
- When the terminal initiates a QR payment (creates a `TicketPaymentDetail` with `PosTerminalId`)

There is no dedicated heartbeat endpoint. The heartbeat is piggybacked on operational actions the terminal performs.

### 7.3 Lifecycle

| Action | Endpoint | Handler | Notes |
|---|---|---|---|
| Register | `POST /api/pos-terminals` | `RegisterPosTerminal` | Generate DeviceToken, bind to Counter |
| Read | `GET /api/pos-terminals/{id}` | `GetPosTerminal` | |
| List | `GET /api/pos-terminals` | `ListPosTerminals` | Filter by CounterId, Search, IsActive. Shows HasDisplay flag |
| Update | `PUT /api/pos-terminals/{id}` | `UpdatePosTerminal` | Change name or counter. Audit log with counter transfer note |
| Inactivate | `DELETE /api/pos-terminals/{id}` | `InactivatePosTerminal` | Soft-delete: sets IsActive=false. Audit log with INACTIVATE action |

All mutations write `AuditLog` records.

### 7.4 List Response (HasDisplay)

The `ListPosTerminals` and `GetPosTerminal` responses include `HasDisplay: bool` — computed as `CustomerDisplays.Any(d => d.PosTerminalId == t.Id && d.IsActive)`. This tells the ERP UI whether a customer display is already linked to this terminal, preventing duplicate registration.

---

## 8. Sub-feature: Customer Display

### 8.1 Registration

**Endpoint (ERP)**: `POST /api/customer-displays`
**Handler**: `RegisterCustomerDisplay.cs`

**Request**:
```json
{
  "posTerminalId": 1,
  "name": "Man hinh khach quay 1",
  "idleMediaUrl": "https://cdn.example.com/promo.mp4"
}
```

**Logic**:
1. Validate `PosTerminal` exists and is active (`RegisterCustomerDisplay.cs:34-36`).
2. Verify no active CustomerDisplay is already linked to this `PosTerminalId` (`lines 38-40`). If linked → `CustomerDisplayErrors.TerminalAlreadyLinked`.
3. Generate `DeviceToken = Guid.NewGuid().ToString("N")` (`line 47`).
4. Create `CustomerDisplay` row with `ActivatedClientId = NULL` (not yet claimed) (`lines 42-52`).
5. Write `AuditLog` with action `CREATE` (`lines 57-65`).

The `1:1` binding is enforced by the unique index on `PosTerminalId` (CustomerDisplayConfiguration.cs line 22) and the application-level check above.

### 8.2 Activation (Guest-Facing)

**Endpoint (guest)**: `POST /api/customer-display/activate` — **anonymous**
**Handler**: `ActivateCustomerDisplay.cs`

When the customer display device first boots, it calls activate with its pre-provisioned `DeviceToken` and a self-generated `ClientId`:

```json
{
  "deviceToken": "a1b2c3d4e5f6...",
  "clientId": "display-mac-address-or-uuid"
}
```

**Logic**:
1. Look up `CustomerDisplay` by `DeviceToken` + `IsActive` (`ActivateCustomerDisplay.cs:29-31`). Not found → `CustomerDisplayErrors.InvalidToken`.
2. If `ActivatedClientId` is already set:
   - Match → idempotent (return success) (`lines 35-37`)
   - Mismatch → `CustomerDisplayErrors.AlreadyActivated` (`line 38-39`)
3. If not yet activated → set `ActivatedClientId = clientId`, `ActivatedAt = now` (`lines 40-43`).

**Anti-theft**: the `ActivatedClientId` prevents a stolen `DeviceToken` from being used on a second device. Only the first device that claims the token can use it. The ERP must inactivate the old display and register a new one to replace a device.

### 8.3 Poll (Guest-Facing)

**Endpoint (guest)**: `POST /api/customer-display/poll` — **anonymous**
**Handler**: `PollCustomerDisplayState.cs`

This is the core runtime endpoint. The customer display polls this every ~2-3 seconds to know what to show. Response has three modes:

| Mode | Meaning | When |
|---|---|---|
| `IDLE` | No active QR | Show idle media (image/video from `IdleMediaUrl` or global fallback) |
| `QR` | Pending QR payment | Show QR code for customer to scan |
| `PAID` | Recent successful QR payment | Show "Payment successful" splash for `paid_splash_seconds` |

**Flow**:
1. Validate `DeviceToken` + `ActivatedClientId` match → `CustomerDisplayErrors.InvalidToken` or `NotActivated` (`lines 68-73`).
2. Update `LastSeenAt = now` (heartbeat, `line 76`).
3. Look most recent `TicketPaymentDetail` with `Status=Pending`, `PaymentMethod.Code=QR`, `PosTerminalId` = this display's terminal (`lines 94-99`).
4. If pending QR exists and `ExpiresAt < now` → auto-cancel, write `PAYMENT_QR_EXPIRED` audit log, return IDLE (`lines 101-117`). Bumps `FLOOR_PLAN` version so the cashier UI refreshes.
5. If no pending QR (or gateway is unconfigured) → check for a recent successful QR payment (`lines 119-145`):
   - If `ProcessedAt` is within `paid_splash_seconds` threshold → return `PAID` mode with payment details.
   - Otherwise → return `IDLE`.
6. For QR mode: builds `QrInfo` with `QrImageUrl`, `AccountNumber`, `BankCode`, `AccountName`, `Amount`, `ReferenceCode`, `ExpiresAt` from the payment gateway (`lines 147-161`).

**Config keys used**:
- `customer_display.idle_media_url` (global fallback when `IdleMediaUrl` is null per-display)
- `customer_display.paid_splash_seconds` (default 10, how long to show "paid" after success)
- `device.online_threshold_seconds` (for IsOnline computation, default 120)

### 8.4 Lifecycle

| Action | Endpoint | Handler | Notes |
|---|---|---|---|
| Register | `POST /api/customer-displays` | `RegisterCustomerDisplay` | Bind to PosTerminalId (1:1) |
| Read | `GET /api/customer-displays/{id}` | `GetCustomerDisplay` | |
| List | `GET /api/customer-displays` | `ListCustomerDisplays` | Filter by CounterId, Search, IsActive. Shows IsActivated status |
| Update | `PUT /api/customer-displays/{id}` | `UpdateCustomerDisplay` | Change name or IdleMediaUrl. Audit log |
| Inactivate | `DELETE /api/customer-displays/{id}` | `InactivateCustomerDisplay` | Soft-delete: sets IsActive=false. Audit log |
| Activate | `POST /api/customer-display/activate` | `ActivateCustomerDisplay` | Anonymous. Claims DeviceToken with ClientId |
| Poll | `POST /api/customer-display/poll` | `PollCustomerDisplayState` | Anonymous. Returns IDLE/QR/PAID |

---

## 10. Permissions

Defined in `Permissions.cs` (lines 85-91):

| Permission | Code | Who | Used By |
|---|---|---|---|
| `PrintTrigger` | `print:trigger` | Cashier | `POST /api/print/jobs` |
| `PrintConfigManage` | `print:config_manage` | Cashier / Kitchen Staff / Manager | `PUT /api/cashier/print-config`, `GET /api/cashier/printers`, `GET /api/kitchen/printers` |
| `PrintServiceAccess` | `print:service_access` | Print Service (service account) | All `System/Printing` endpoints (register printers, poll jobs, fetch data, report status) |

There is no `print:template_manage` permission anymore — the ERP template-management endpoints it gated were deleted along with the `PrintTemplate` subsystem (§5).

---

## 11. API Endpoints

### 11.1 Printing — System (Print Service scope — Permission: `print:service_access`)

| Method | Route | Handler | File |
|---|---|---|---|
| POST | `/api/print/printers/register` | `RegisterPrinters` | `RegisterPrintersEndpoint.cs` |
| GET | `/api/print/jobs?counterId=&kitchenStationId=&take=` | `GetPrintJobs` | `GetPrintJobsEndpoint.cs` |
| GET | `/api/print/data?type=&entityType=&entityId=` | `GetPrintData` | `GetPrintDataEndpoint.cs` |
| POST | `/api/print/jobs/{id}/status` | `UpdatePrintJobStatus` | `UpdatePrintJobStatusEndpoint.cs` |

`type` accepts `TAM_TINH` \| `KET_THUC` \| `BEP` \| `KIEM_MON`.

### 11.2 Printing — Cashier & Kitchen Config

| Method | Route | Permission | Handler | File |
|---|---|---|---|---|
| POST | `/api/print/jobs` | `print:trigger` | `EnqueuePrintJob` | `EnqueuePrintJobEndpoint.cs` |
| PUT | `/api/cashier/print-config` | `print:config_manage` | `SavePrintConfig` | `SavePrintConfigEndpoint.cs` |
| GET | `/api/cashier/printers?counterId=` | `print:config_manage` | `GetCounterPrinters` | `GetCounterPrintersEndpoint.cs` |
| GET | `/api/kitchen/printers?kitchenStationId=` | `print:config_manage` | `GetKitchenStationPrinters` | `GetKitchenStationPrintersEndpoint.cs` |
| GET | `/api/cashier/pos-settings` | `print:config_manage` | `GetPosSettings` | `GetPosSettingsEndpoint.cs` |

**Why `GetPosSettings` exists instead of reusing `GET /api/configs`** (added 2026-08-07): `GET /api/configs`
requires `config:view`, a Manager/Owner permission, and returns all 69 config rows — including
`azure_openai.api_key`, `einvoice.password` and `email.smtp_password`. Granting a cashier `config:view` just
so the POS can read one boolean (`autoCloseOnFullPayment`) would expose every secret in the table. This
endpoint returns only `{ "autoCloseOnFullPayment": false, "autoPrintOnClose": true }` and reuses `print:config_manage` — cashiers
already hold it for the printer picker (§4.1), and this serves the same screen family. New POS-facing flags
belong in this response going forward, not in a widened `/api/configs`.

**Response** (2026-08-10, commit `7e816f8`): `autoPrintOnClose` was added to the response so the POS can hide the “In kết thúc” button when `print.auto_print_on_close` is on (CloseTicket already enqueues the final bill). A missing config row reads as **off** (matching `CloseTicket.cs:238-240`, which compares `FirstOrDefault() == "true"`). Reading it as on would hide the button for a ticket that nothing ever prints.

### 11.3 POS Terminals — ERP

| Method | Route | Permission | Handler | File |
|---|---|---|---|---|
| GET | `/api/pos-terminals` | `master_data:view` | `ListPosTerminals` | `ListPosTerminalsEndpoint.cs` |
| GET | `/api/pos-terminals/{id}` | `master_data:view` | `GetPosTerminal` | `GetPosTerminalEndpoint.cs` |
| POST | `/api/pos-terminals` | `master_data:manage` | `RegisterPosTerminal` | `RegisterPosTerminalEndpoint.cs` |
| PUT | `/api/pos-terminals/{id}` | `master_data:manage` | `UpdatePosTerminal` | `UpdatePosTerminalEndpoint.cs` |
| DELETE | `/api/pos-terminals/{id}` | `master_data:manage` | `InactivatePosTerminal` | `InactivatePosTerminalEndpoint.cs` |

### 11.4 Customer Displays — ERP

| Method | Route | Permission | Handler | File |
|---|---|---|---|---|
| GET | `/api/customer-displays` | `master_data:view` | `ListCustomerDisplays` | `ListCustomerDisplaysEndpoint.cs` |
| GET | `/api/customer-displays/{id}` | `master_data:view` | `GetCustomerDisplay` | `GetCustomerDisplayEndpoint.cs` |
| POST | `/api/customer-displays` | `master_data:manage` | `RegisterCustomerDisplay` | `RegisterCustomerDisplayEndpoint.cs` |
| PUT | `/api/customer-displays/{id}` | `master_data:manage` | `UpdateCustomerDisplay` | `UpdateCustomerDisplayEndpoint.cs` |
| DELETE | `/api/customer-displays/{id}` | `master_data:manage` | `InactivateCustomerDisplay` | `InactivateCustomerDisplayEndpoint.cs` |

### 11.5 Customer Displays — Guest (anonymous)

| Method | Route | Handler | File |
|---|---|---|---|
| POST | `/api/customer-display/activate` | `ActivateCustomerDisplay` | `ActivateCustomerDisplayEndpoint.cs` |
| POST | `/api/customer-display/poll` | `PollCustomerDisplayState` | `PollCustomerDisplayStateEndpoint.cs` |

---

## 12. Config Values

Defined in `ConfigCodes.cs` (lines 29-38) and seeded in `ConfigValueSeeder.cs`:

| Code | Type | Default | Description |
|---|---|---|---|
| `customer_display.idle_media_url` | Text | `""` | Global fallback URL for idle media when per-display `IdleMediaUrl` is null |
| `customer_display.paid_splash_seconds` | Number | `10` | How many seconds to show "Thanh toán thành công" after QR success |
| `device.online_threshold_seconds` | Number | `120` | `LastSeenAt` freshness threshold for IsOnline computation |
| `printer.copies_default` | Number | `1` | Default print copies |
| `print.auto_print_on_close` | Bool | `true` | **Renamed 2026-08-07 from `print.auto_close_after_payment`** (old name was wrong — it never closed anything). When true, `CloseTicket` also enqueues the `KET_THUC` job, so closing a ticket prints its receipt. Seeded at `ConfigValueSeeder.cs:68-69`. Set `false` to require an explicit "In kết thúc" print trigger instead (§6.2.3) |
| `pos.auto_close_on_full_payment` | Bool | `false` | New 2026-08-07. Read by the FE via `GET /api/cashier/pos-settings` (§11.2): when a ticket becomes fully paid, the POS closes it automatically instead of waiting for the "Kết thúc" button. Nothing on the backend acts on this — the FE calls the same close endpoint the button calls. Seeded `false` at `ConfigValueSeeder.cs:70-71`; closing is irreversible (no reopen handler), so the default keeps it a deliberate cashier action |

**Migration note**: on an existing database, the retired `print.auto_close_after_payment` row is left in place
as an orphan — the seeder never deletes rows — while `print.auto_print_on_close` is inserted fresh with
default `true`. A deployment that had previously set the old flag to `false` will see auto-print turn back on
after this change and must explicitly set the new flag to `false` to restore the old behaviour. See §6.2.2.

---

## 13. Design Decisions

### 13.1 Why Print Queue (Not Direct Print)

**Chosen**: queue-based (PrintJob table) with polling by a separate Windows Print Service.
**Rejected**: direct print from the ASP.NET Core API handler.

**Rationale**:
- The API server runs on Linux. Windows printer spoolers are not accessible from Linux without a network print server (IPP/SMB), which adds complexity and failure points.
- The queue provides resilience: temporary printer offline, network glitch, or Print Service restart does not lose print jobs. The service picks up where it left off.
- The enqueue operation is fast (single INSERT). The actual print (fetching data, rendering, spooling) happens asynchronously, keeping the API response time low.
- The queue shape (`PENDING → PRINTED | FAILED`) is simple and auditable. A stuck job is easy to detect and reprint.

**Evidence**: `PrintJobEnqueuer.cs` lines 10-94 — only inserts rows, never calls print APIs. The Print Service endpoints (`GetPrintJobs`, `GetPrintData`, `UpdatePrintJobStatus`) are all in `System/Printing/` with `print:service_access` permission.

### 13.2 Why Printer XOR (KitchenStation OR Counter)

**Chosen**: each printer is bound to exactly one scope: either a `KitchenStation` (for BEP) or a `Counter` (for TAM_TINH / KET_THUC / KIEM_MON).
**Rejected**: allow a printer to serve both kitchen and cashier roles.

**Rationale**:
- A physical printer sits in one location. Kitchen printers are in the kitchen; cashier printers are at the counter. Routing the wrong print type would cause operational confusion.
- The `PrintConfig` lookup is scope-specific: `WHERE KitchenStationId = @id AND PrintType = 'BEP'` or `WHERE CounterId = @id AND PrintType = 'TAM_TINH'`. If a printer served both scopes, the config would be ambiguous — which `PrintConfig` row would the system use?
- The Windows Print Service is deployed per scope (one instance per counter, or one per kitchen station). Each service registers only the printers it physically manages.
- The XOR is enforced at the application layer in `RegisterPrinters.cs:23-25` and `SavePrintConfig.cs:21-23`.

**Evidence**: `Printer.cs` line 8-9 — XML doc: "XOR by Type: KITCHEN → KitchenStationId set, CounterId NULL. CASHIER → CounterId set, KitchenStationId NULL."

### 13.3 Why CustomerDisplay.ActivatedClientId (Token Claim)

**Chosen**: first-client activation with `ActivatedClientId`. A DeviceToken can be claimed by only one client.
**Rejected**: pure token-based auth without client binding.

**Rationale**:
- The DeviceToken is a static secret provisioned at registration time. If it leaks (e.g., copied from config file), anyone with the token could impersonate the display.
- `ActivatedClientId` adds a second factor: the client generates a unique ID (e.g., MAC address, hardware-bound UUID) and sends it during activation. The server remembers which client claimed the token.
- If the physical display device is replaced, the ERP must inactivate the old display and register a new one. The token is effectively revoked by deactivation.
- This is a lightweight device-pairing mechanism without full mTLS or certificate management.

**Evidence**: `CustomerDisplay.cs` lines 24-28 — `ActivatedClientId` field. `ActivateCustomerDisplay.cs` lines 33-45 — claim or reject logic.

### 13.4 Why No Dedicated Heartbeat Endpoint

**Chosen**: heartbeat piggybacks on operational requests.
**Rejected**: dedicated `POST /api/pos-terminals/{id}/heartbeat` or `POST /api/customer-display/{id}/heartbeat`.

**Rationale**:
- Fewer API calls reduce server load and simplify the client logic.
- `CustomerDisplay.LastSeenAt` is updated on every poll call (`PollCustomerDisplayState.cs:76`), which already runs every ~2-3 seconds — that's already a heartbeat.
- `PosTerminal.LastSeenAt` is updated when creating a QR payment (`TicketPaymentDetail` with `PosTerminalId`). A dedicated heartbeat would add little value because a terminal that is not processing QR payments is still functional (cash transactions don't need a heartbeat). The threshold-based `IsOnline` is a best-effort indicator anyway.

### 13.5 Why Automatic KET_THUC Close Before Print — SUPERSEDED 2026-08-07

**This decision was reversed.** What follows is kept for history; do not implement against it.

**Was chosen**: the `EnqueuePrintJob` endpoint for KET_THUC first called `CloseTicket`, then enqueued the print job.

**Original rationale**: atomicity — the close-and-print sequence should be a single user action ("In kết
thúc"), and having two separate calls creates a window where the ticket is closed but not printed.

**Why it was reversed**: this made reprint structurally impossible. `CloseTicket.cs:53` rejects any ticket
that is not `OPEN`; a reprint target is, by definition, already `CLOSED`. The one endpoint that could enqueue
a reprint therefore always refused to. It also turned out the atomicity concern was moot in practice — grep
found no FE caller that ever relied on this endpoint to close; the real "Kết thúc" flow always went through
the dedicated close endpoint (§6.2.2). The close-then-print branch had, in effect, no user.

**Now**: `POST /api/print/jobs` is a pure enqueue for all three cashier-triggered types (§6.2.3). Closing is
its own action — the "Kết thúc" button, or the new `pos.auto_close_on_full_payment` flag (§6.5) — and
`CloseTicket` enqueues the final bill itself via `print.auto_print_on_close` (§6.2.2). See design spec
`2026-08-07-final-bill-print-flow-design.md` §1.2, §2.3.

### 13.6 Accepted Trade-offs (2026-08-06 Print Rework)

These are deliberate, recorded in design spec §3 — not oversights to fix later:

- **Duplicate prints on a failed status report.** If the Print Service prints successfully and then fails to `POST .../status` (API restart, network blip), the job stays `PENDING` and the next poll prints it again. There is no local printed-job store and no server-side leasing — a second copy is judged a minor annoyance against the cost of a whole persistence mechanism.
- **Cashiers cannot see job state.** `GetPrintJobs` returns only `PENDING` rows with no `Status`/`ErrorMessage` field, and it requires `print:service_access`, which cashiers do not hold. A failed print is silent — the cashier notices no paper and presses print again. Since browser-print fallback was removed (design spec §2.2), this is the only recovery path; pressing print three times while a printer is offline queues three jobs, and all three print when it recovers.
- **Scope is self-declared.** The Print Service's JWT proves "I am a print service," not "I am counter 1" — the scope (`CounterId`/`KitchenStationId`) comes from its own `appsettings.json`. A misconfigured machine can silently drain another counter's queue. Unlike `PosTerminal`/`CustomerDisplay`, which bind a `DeviceToken` to a scope, the Print Service never adopted that pattern.
- **DevExpress trial watermark.** The report engine is DevExpress XtraReports on a 30-day trial licence (chosen over the free QuestPDF because `.repx` keeps layouts as designer-editable files rather than C#). Trial output carries a watermark until a licence is purchased. See design spec §2.1.

---

## 14. Error Codes

### 14.1 PrintConfigErrors (`PrintConfigErrors.cs`)

| Code | Message (VN) | HTTP | When |
|---|---|---|---|
| `PrintConfig.PrinterNotRegistered` | May in chưa được Print Service đăng ký cho quầy/bếp này | 409 Conflict | Printer not found in active printers for scope |
| `PrintConfig.InvalidScope` | Phải chỉ định đúng một trong hai: quầy (CounterId) hoặc bếp (KitchenStationId) | 400 Failure | Both or neither scope params provided |

### 14.2 PrintJobErrors (`PrintJobErrors.cs`)

| Code | Message (VN) | HTTP | When |
|---|---|---|---|
| `PrintJob.NotFound` | Lệnh in không tồn tại | 404 | PrintJob ID not found |
| `PrintJob.ConfigMissing` | Chưa cấu hình máy in cho loại in này | 409 | No PrintConfig for the scope+type |
| `PrintJob.InvalidPrintType` | Loại in không hợp lệ | 400 | PrintType not TAM_TINH/KET_THUC/BEP/KIEM_MON |
| `PrintJob.InvalidStatus` | Trạng thái lệnh in không hợp lệ | 400 | Status not PRINTED/FAILED |
| `PrintJob.EntityNotFound` | Dữ liệu nguồn của lệnh in không tồn tại | 404 | Ticket/OrderItem/OrderItemDetail not found |

### 14.3 PosTerminalErrors (`PosTerminalErrors.cs`)

| Code | Message (VN) | HTTP | When |
|---|---|---|---|
| `PosTerminal.NotFound` | Không tìm thấy máy POS | 404 | Terminal ID not found |
| `PosTerminal.InvalidToken` | Token máy POS không hợp lệ hoặc đã bị vô hiệu | 404 | Token not found or terminal inactive |

### 14.4 CustomerDisplayErrors (`CustomerDisplayErrors.cs`)

| Code | Message (VN) | HTTP | When |
|---|---|---|---|
| `CustomerDisplay.NotFound` | Không tìm thấy màn hình khách | 404 | Display ID not found |
| `CustomerDisplay.InvalidToken` | Thiết bị màn hình khách không hợp lệ | 404 | Token not found or display inactive |
| `CustomerDisplay.TerminalAlreadyLinked` | Máy POS này đã được gắn với một màn hình khách khác | 409 | PosTerminalId already linked to another active display |
| `CustomerDisplay.AlreadyActivated` | Token này đã được kích hoạt trên một máy khách khác | 409 | Token claimed by different ClientId |
| `CustomerDisplay.NotActivated` | Thiết bị chưa được kích hoạt hoặc không khớp máy đã kích hoạt | 409 | Token not activated or ClientId mismatch |
