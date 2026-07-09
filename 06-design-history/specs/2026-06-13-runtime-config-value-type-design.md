# Runtime Config + ValueType — Design

> **Status:** ✅ Implemented — feature present in source code (verified 2026-07-03). Dated design record; source code is the current truth.

**Date:** 2026-06-13
**Status:** Approved (brainstorm)
**Scope target:** Rpom-backend (`ConfigValue` aggregate)

## Problem

Restaurant-facing configuration is partly hardcoded in the backend and partly seeded
into a DB table that nothing reads. The owner has no reliable config surface, and the
frontend cannot render a config screen generically because each `ConfigValue` row has
no declared data type — the FE would have to hardcode "this code is a number, that one
is a checkbox".

Two concrete gaps:

1. **No `ValueType` on `ConfigValue`** → FE cannot decide widget (checkbox / text input /
   number input / time picker) or validate input from data alone.
2. **Genuinely hardcoded business values** still live in code:
   - Table lock TTL = `60` seconds — `ITableOperationGuard.cs:15` (`const int TtlSeconds`).
   - Pagination max page size = `500` — `ListItems.cs:43` (`InclusiveBetween(1, 500)`).

## Goals

- Add a `ValueType` column to `ConfigValue` so the FE renders + validates config purely
  from data, no hardcoding on the frontend.
- Move the two hardcoded business values into the `ConfigValue` catalog and read them at
  runtime (with a code-level fallback for safety).
- Return `ValueType` from the read API; validate updates against the declared type.

## Non-Goals

- **`RoundingConfig` stays a separate table.** It is already DB-backed with its own update
  endpoint — not hardcoded — so it is out of scope. No merge.
- **Infrastructure / security config stays in `appsettings.json`** (JWT secret + token
  lifetimes, bootstrap owner credentials, outbox interval/batch, connection string,
  Serilog). These are not restaurant-business config and must not be owner-editable via web.
- **VAT / service-charge defaults are NOT wired into business logic.** `restaurant.vat_default_percent`
  and `restaurant.service_charge_default_percent` remain seeded as-is; they get a `ValueType`
  and appear in the config list, but no handler consumes them in this iteration (VAT is
  per-`Item.VatPercent`, SC is per-`Area.ServiceChargePercent` — unchanged).
- No caching. `IConfigValueService` keeps reading the DB on each call (capstone scale).

## Design

### 1. Schema change — extend `ConfigValue`

Add one column:

```
ValueType  varchar(10) NOT NULL    -- closed set: BOOL | TEXT | NUMBER | TIME
```

- Closed set of 4 types. `BOOL` and `TIME` are supported by the framework for future
  configs even though no current code uses them; current rows are only `TEXT` / `NUMBER`.
- The set is mirrored as a code constant catalog `ConfigValueType` (string consts), used
  by the seeder and the update validator.

Entity (`Rpom.Domain/Configuration/ConfigValue.cs`) gains:

```csharp
/// <summary>Render/validation hint for the config UI: BOOL | TEXT | NUMBER | TIME.</summary>
public string ValueType { get; set; } = null!;
```

EF config (`ConfigValueConfiguration.cs`): `Property(x => x.ValueType).HasMaxLength(10).IsRequired();`

### 2. Migration

Additive, single migration:

1. Add `ValueType` column `NOT NULL DEFAULT 'TEXT'`.
2. Data-backfill existing rows to their correct type (UPDATE in `Up()`): set the
   `NUMBER` codes; the rest remain `TEXT` from the default.
3. Drop the temporary default so future inserts must set `ValueType` explicitly.

Capstone is single-tenant and the column is additive — no backwards-compat risk to the
old flow. `IConfigValueService` already returns a fallback when a code is missing.

### 3. Catalog (`ConfigCodes` + `ConfigValueType`) and seeder

12 codes total (10 existing + 2 migrated-from-hardcode):

| Code | ValueType | Note |
|---|---|---|
| `restaurant.name` | TEXT | |
| `restaurant.address` | TEXT | |
| `restaurant.tax_code` | TEXT | |
| `restaurant.phone` | TEXT | |
| `restaurant.vat_default_percent` | NUMBER | seeded only, not wired |
| `restaurant.service_charge_default_percent` | NUMBER | seeded only, not wired |
| `reservation.pre_buffer_minutes` | NUMBER | read by GetFloorPlan |
| `reservation.grace_period_minutes` | NUMBER | read by GetFloorPlan |
| `kitchen.late_threshold_minutes` | NUMBER | seeded only |
| `printer.copies_default` | NUMBER | seeded only |
| **`table.lock_ttl_seconds`** | NUMBER | **new** — default `60` |
| **`pagination.max_page_size`** | NUMBER | **new** — default `500` |

`ConfigValueSeeder` tuple gains a `ValueType` field; the two new rows are added. Seeder
stays idempotent (inserts missing rows only); existing-row `ValueType` is set by the
migration backfill, not the seeder.

### 4. Wire the two migrated configs at runtime

- **Table lock TTL:** `ITableOperationGuard.TtlSeconds` const is removed as the source of
  truth. The TTL is read via `IConfigValueService.GetIntAsync(ConfigCodes.TableLockTtlSeconds, 60)`
  at the call sites that currently use the const (`TableOperationGuard.cs:16`,
  `AcquireTableLock.cs:48,102`). Fallback `60` preserved. Because these run inside request
  handlers that already have DI, the guard/handler reads config once per operation.
- **Pagination max:** `ListItems` validator's hardcoded upper bound `500` is replaced by a
  `RuleFor(x => x.PageSize).MustAsync(...)` that reads
  `GetIntAsync(ConfigCodes.PaginationMaxPageSize, 500)` and rejects a `PageSize` above the
  configured max (lower bound `>= 1` unchanged). Validators already run in the MediatR
  validation pipeline, so the async read fits there; the handler is untouched.

### 5. API contract

- **`GetConfigValues.ConfigValueItem`** adds `string ValueType`. FE groups rows by the
  dot-namespace prefix (`restaurant.*`, `reservation.*`, `kitchen.*`, `printer.*`,
  `table.*`, `pagination.*`) for section headings — no extra `Group` column needed.
- **`UpdateConfigValue.Validator`** validates the incoming `Value` against the row's
  declared `ValueType`:
  - `NUMBER` → must parse as decimal (invariant culture).
  - `BOOL` → must be `true` / `false`.
  - `TIME` → must parse as `HH:mm`.
  - `TEXT` → no format constraint.
  - `null`/empty handling: an empty `Value` is allowed (means "unset", caller falls back),
    matching current `ConfigValue.Value` nullability.
  - The validator must load the row's `ValueType` (the command only carries `Code` + `Value`),
    so validation happens in the handler against the fetched row, returning
    `ConfigErrors.InvalidValueForType` (new error) on mismatch — keeping the existing
    `ConfigErrors.NotFound` path intact.

### 6. FE render map (data-driven, no FE hardcoding)

| ValueType | Widget | FE validation |
|---|---|---|
| `BOOL` | checkbox / toggle | — |
| `TEXT` | text input | — |
| `NUMBER` | number input | numeric only |
| `TIME` | time picker | `HH:mm` |

## Components / boundaries

- `ConfigValue` entity + EF config — storage shape.
- `ConfigCodes` (code catalog) + `ConfigValueType` (type catalog) — the closed sets.
- `ConfigValueSeeder` — idempotent defaults incl. `ValueType`.
- `IConfigValueService` — unchanged interface; new code reads via existing typed accessors.
- `GetConfigValues` / `UpdateConfigValue` handlers — contract + type validation.
- Consumers (`TableOperationGuard`, `AcquireTableLock`, `ListItems`) — read config instead
  of constants.

## Error handling

- Update with a value not matching `ValueType` → `Result.Failure(ConfigErrors.InvalidValueForType)`
  (new), HTTP 400 via existing `Match*` extension.
- Update of unknown code → existing `ConfigErrors.NotFound` (unchanged).
- Missing/unparseable config at read time → typed accessor fallback (existing behavior).

## Testing

- **Unit (Application):** `UpdateConfigValue.Validator`/handler — NUMBER rejects `"abc"`,
  accepts `"12.5"`; BOOL accepts `"true"`, rejects `"yes"`; TIME accepts `"08:30"`, rejects
  `"25:00"`; TEXT accepts anything; empty allowed.
- **Unit:** `GetConfigValues` returns `ValueType` for every row.
- **Behavior:** `ListItems` rejects `PageSize` above configured max; table-lock TTL honored
  from config (fallback when unset).
- **Migration smoke:** drop + migrate, assert 12 rows with correct `ValueType`, the 2 new
  codes present with defaults `60` / `500`.

## Files to touch (indicative)

- `src/Rpom.Domain/Configuration/ConfigValue.cs` — add property.
- `src/Rpom.Domain/Configuration/ConfigErrors.cs` — add `InvalidValueForType`.
- `src/Rpom.Application/Configuration/ConfigCodes.cs` — 2 new codes + new `ConfigValueType`.
- `src/Rpom.Infrastructure/Database/Configurations/Configuration/ConfigValueConfiguration.cs`.
- `src/Rpom.Infrastructure/Database/Seeding/ConfigValueSeeder.cs` — ValueType + 2 rows.
- New EF migration.
- `src/Rpom.Application/Configuration/GetConfigValues/GetConfigValues.cs` — response field.
- `src/Rpom.Application/Configuration/UpdateConfigValue/UpdateConfigValue.cs` — type validation.
- `src/Rpom.Application/Abstraction/Tables/ITableOperationGuard.cs` + `src/Rpom.Infrastructure/Tables/TableOperationGuard.cs` + `src/Rpom.Application/Cashier/AcquireTableLock/AcquireTableLock.cs` — read TTL from config.
- `src/Rpom.Application/Items/ListItems/ListItems.cs` — read max page size from config.
- Tests under `tests/Rpom.Application.Tests/`.
