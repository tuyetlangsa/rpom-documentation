# Runtime Config + ValueType Implementation Plan

> **Status:** ✅ Implemented — feature present in source code (verified 2026-07-03). Dated design record; source code is the current truth.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a `ValueType` to every `ConfigValue` row so the FE renders/validates a config screen from data alone, and move the two remaining hardcoded business values (table-lock TTL, max page size) into the DB config catalog.

**Architecture:** Extend the existing `ConfigValue` key-value aggregate with a `ValueType` column (closed set `BOOL|TEXT|NUMBER|TIME`). A pure `ConfigValueType.IsValidValue` helper backs both the update validation and future use. The two hardcoded values become config codes read at runtime via the existing `IConfigValueService` typed accessors, with the old constant kept only as a defensive fallback. `RoundingConfig` and `appsettings.json` infra config are out of scope.

**Tech Stack:** .NET 10, EF Core (Npgsql, snake_case), MediatR + FluentValidation pipeline, xUnit + FluentAssertions + NSubstitute, Testcontainers PostgreSQL.

---

## File Structure

**Create**
- `src/Rpom.Application/Configuration/ConfigValueType.cs` — type catalog (consts) + pure `IsValidValue` helper.
- `tests/Rpom.Application.Tests/Configuration/ConfigValueTypeTests.cs` — pure unit tests for the helper.
- `tests/Rpom.Application.Tests/Configuration/ConfigValueHandlerTests.cs` — integration tests for Get/Update handlers.
- `tests/Rpom.Application.Tests/Items/ListItemsValidatorTests.cs` — pure unit test for the page-size rule.
- New EF migration `AddConfigValueType` (generated, then hand-edited).

**Modify**
- `src/Rpom.Domain/Configuration/ConfigValue.cs` — add `ValueType` property.
- `src/Rpom.Domain/Configuration/ConfigErrors.cs` — add `InvalidValueForType`.
- `src/Rpom.Application/Configuration/ConfigCodes.cs` — add `TableLockTtlSeconds`, `PaginationMaxPageSize`.
- `src/Rpom.Infrastructure/Database/Configurations/Configuration/ConfigValueConfiguration.cs` — map `ValueType`.
- `src/Rpom.Infrastructure/Database/Seeding/ConfigValueSeeder.cs` — add `ValueType` to tuples + 2 new rows.
- `src/Rpom.Application/Configuration/GetConfigValues/GetConfigValues.cs` — return `ValueType`.
- `src/Rpom.Application/Configuration/UpdateConfigValue/UpdateConfigValue.cs` — type validation in handler.
- `src/Rpom.Application/Abstraction/Tables/ITableOperationGuard.cs` — rename const to `DefaultTtlSeconds`.
- `src/Rpom.Infrastructure/Tables/TableOperationGuard.cs` — read TTL from config.
- `src/Rpom.Application/Cashier/AcquireTableLock/AcquireTableLock.cs` — read TTL from config.
- `src/Rpom.Application/Cashier/GetFloorPlan/GetFloorPlan.cs` — read TTL from config.
- `tests/Rpom.Application.Tests/Cashier/TableLockTests.cs` — fix constructor calls + const references.
- `src/Rpom.Application/Items/ListItems/ListItems.cs` — read max page size from config.

**Notes for the engineer**
- All commands run from repo root `Rpom-backend/`.
- Integration tests use Testcontainers → **Docker must be running**.
- The DbContext uses `UseSnakeCaseNamingConvention()`, so the C# property `ValueType` maps to column `value_type` and table `ConfigValue` maps to `config_values`. EF configs/migrations use the snake_case names.
- Commit message style (repo `CLAUDE.md` §19): imperative title ≤70 chars, no `Co-Authored-By` line.

---

## Task 1: ConfigValueType catalog + IsValidValue helper

**Files:**
- Create: `src/Rpom.Application/Configuration/ConfigValueType.cs`
- Test: `tests/Rpom.Application.Tests/Configuration/ConfigValueTypeTests.cs`

- [ ] **Step 1: Write the failing test**

Create `tests/Rpom.Application.Tests/Configuration/ConfigValueTypeTests.cs`:

```csharp
using FluentAssertions;
using Rpom.Application.Configuration;

namespace Rpom.Application.Tests.Configuration;

public class ConfigValueTypeTests
{
    [Theory]
    [InlineData("12")]
    [InlineData("12.5")]
    [InlineData("-3")]
    [InlineData("0")]
    public void Number_AcceptsNumeric(string value)
        => ConfigValueType.IsValidValue(ConfigValueType.Number, value).Should().BeTrue();

    [Theory]
    [InlineData("abc")]
    [InlineData("12abc")]
    [InlineData("1,5")] // comma is not the invariant decimal separator
    public void Number_RejectsNonNumeric(string value)
        => ConfigValueType.IsValidValue(ConfigValueType.Number, value).Should().BeFalse();

    [Theory]
    [InlineData("true")]
    [InlineData("false")]
    [InlineData("True")]
    public void Bool_AcceptsBoolean(string value)
        => ConfigValueType.IsValidValue(ConfigValueType.Bool, value).Should().BeTrue();

    [Theory]
    [InlineData("yes")]
    [InlineData("1")]
    public void Bool_RejectsNonBoolean(string value)
        => ConfigValueType.IsValidValue(ConfigValueType.Bool, value).Should().BeFalse();

    [Theory]
    [InlineData("08:30")]
    [InlineData("23:59")]
    public void Time_AcceptsTime(string value)
        => ConfigValueType.IsValidValue(ConfigValueType.Time, value).Should().BeTrue();

    [Theory]
    [InlineData("25:00")]
    [InlineData("notatime")]
    public void Time_RejectsInvalidTime(string value)
        => ConfigValueType.IsValidValue(ConfigValueType.Time, value).Should().BeFalse();

    [Fact]
    public void Text_AcceptsAnything()
        => ConfigValueType.IsValidValue(ConfigValueType.Text, "whatever &^%").Should().BeTrue();

    [Fact]
    public void NullOrEmpty_AlwaysValid_MeansUnset()
    {
        ConfigValueType.IsValidValue(ConfigValueType.Number, null).Should().BeTrue();
        ConfigValueType.IsValidValue(ConfigValueType.Number, "").Should().BeTrue();
        ConfigValueType.IsValidValue(ConfigValueType.Number, "   ").Should().BeTrue();
    }

    [Fact]
    public void All_ContainsExactlyFourTypes()
        => ConfigValueType.All.Should().BeEquivalentTo(new[] { "BOOL", "TEXT", "NUMBER", "TIME" });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `dotnet test tests/Rpom.Application.Tests --filter ConfigValueTypeTests`
Expected: FAIL — `ConfigValueType` does not exist (compile error).

- [ ] **Step 3: Write minimal implementation**

Create `src/Rpom.Application/Configuration/ConfigValueType.cs`:

```csharp
using System.Globalization;

namespace Rpom.Application.Configuration;

/// <summary>
///     Closed set of config value types. Drives FE widget choice (checkbox / text /
///     number / time) and update-time validation. BOOL and TIME are supported for
///     future configs even though current rows are only TEXT / NUMBER.
/// </summary>
public static class ConfigValueType
{
    public const string Bool = "BOOL";
    public const string Text = "TEXT";
    public const string Number = "NUMBER";
    public const string Time = "TIME";

    public static readonly IReadOnlyList<string> All = new[] { Bool, Text, Number, Time };

    /// <summary>
    ///     True if <paramref name="value" /> is valid for <paramref name="valueType" />.
    ///     Null/blank is always valid (means "unset" — caller falls back). TEXT accepts
    ///     anything. NUMBER parses as invariant decimal, BOOL as bool, TIME as HH:mm.
    /// </summary>
    public static bool IsValidValue(string valueType, string? value)
    {
        if (string.IsNullOrWhiteSpace(value))
        {
            return true;
        }

        return valueType switch
        {
            Number => decimal.TryParse(value, NumberStyles.Number, CultureInfo.InvariantCulture, out _),
            Bool => bool.TryParse(value, out _),
            Time => TimeOnly.TryParse(value, CultureInfo.InvariantCulture, out _),
            _ => true // TEXT (and any unknown type) imposes no format constraint
        };
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `dotnet test tests/Rpom.Application.Tests --filter ConfigValueTypeTests`
Expected: PASS (all theories green).

- [ ] **Step 5: Commit**

```bash
git add src/Rpom.Application/Configuration/ConfigValueType.cs tests/Rpom.Application.Tests/Configuration/ConfigValueTypeTests.cs
git commit -m "Add ConfigValueType catalog and value validator"
```

---

## Task 2: Add ValueType to entity, EF config, and new config codes

**Files:**
- Modify: `src/Rpom.Domain/Configuration/ConfigValue.cs`
- Modify: `src/Rpom.Infrastructure/Database/Configurations/Configuration/ConfigValueConfiguration.cs`
- Modify: `src/Rpom.Application/Configuration/ConfigCodes.cs`

- [ ] **Step 1: Add the property to the entity**

In `src/Rpom.Domain/Configuration/ConfigValue.cs`, add after the `Value` property (after line 17):

```csharp
    /// <summary>Render/validation hint for the config UI: BOOL | TEXT | NUMBER | TIME.</summary>
    public string ValueType { get; set; } = null!;
```

- [ ] **Step 2: Map the column in EF config**

In `src/Rpom.Infrastructure/Database/Configurations/Configuration/ConfigValueConfiguration.cs`, add after the `Description` line (line 16):

```csharp
        builder.Property(x => x.ValueType).HasMaxLength(10).IsRequired();
```

- [ ] **Step 3: Add the two new config codes**

In `src/Rpom.Application/Configuration/ConfigCodes.cs`, replace the Printing section (lines 25-27) with:

```csharp
    // ============ Printing ============
    public const string KdsPrintCopiesDefault = "printer.copies_default";

    // ============ Table operation lock ============
    public const string TableLockTtlSeconds = "table.lock_ttl_seconds";

    // ============ Pagination ============
    public const string PaginationMaxPageSize = "pagination.max_page_size";
}
```

(The trailing `}` replaces the original closing brace — do not add a second one.)

- [ ] **Step 4: Verify build**

Run: `dotnet build`
Expected: Build succeeded (the unused-config-code warning is fine; rows are wired in later tasks).

- [ ] **Step 5: Commit**

```bash
git add src/Rpom.Domain/Configuration/ConfigValue.cs src/Rpom.Infrastructure/Database/Configurations/Configuration/ConfigValueConfiguration.cs src/Rpom.Application/Configuration/ConfigCodes.cs
git commit -m "Add ValueType column and table-lock/pagination config codes"
```

---

## Task 3: EF migration — add value_type column + backfill

**Files:**
- Create: EF migration `AddConfigValueType` under `src/Rpom.Infrastructure/Database/Migrations/`

- [ ] **Step 1: Scaffold the migration**

Run:
```bash
dotnet ef migrations add AddConfigValueType --project src/Rpom.Infrastructure --startup-project src/Rpom.Api
```
Expected: a new `*_AddConfigValueType.cs` + `.Designer.cs` and an updated `ApplicationDbContextModelSnapshot.cs`.

- [ ] **Step 2: Replace the generated `Up`/`Down` bodies**

Open the new `*_AddConfigValueType.cs` and replace the `Up` and `Down` method bodies with exactly:

```csharp
protected override void Up(MigrationBuilder migrationBuilder)
{
    // Add the column with a temporary default so existing rows are valid.
    migrationBuilder.AddColumn<string>(
        name: "value_type",
        table: "config_values",
        type: "character varying(10)",
        maxLength: 10,
        nullable: false,
        defaultValue: "TEXT");

    // Backfill numeric codes; the four restaurant.* text codes stay TEXT.
    migrationBuilder.Sql(@"
        UPDATE config_values SET value_type = 'NUMBER'
        WHERE code IN (
            'restaurant.vat_default_percent',
            'restaurant.service_charge_default_percent',
            'reservation.pre_buffer_minutes',
            'reservation.grace_period_minutes',
            'kitchen.late_threshold_minutes',
            'printer.copies_default'
        );");

    // Drop the temporary default so future inserts must set value_type explicitly.
    migrationBuilder.AlterColumn<string>(
        name: "value_type",
        table: "config_values",
        type: "character varying(10)",
        maxLength: 10,
        nullable: false,
        oldClrType: typeof(string),
        oldType: "character varying(10)",
        oldMaxLength: 10,
        oldDefaultValue: "TEXT");
}

protected override void Down(MigrationBuilder migrationBuilder)
{
    migrationBuilder.DropColumn(name: "value_type", table: "config_values");
}
```

Leave the generated `.Designer.cs` and `ApplicationDbContextModelSnapshot.cs` untouched — they already reflect the model with no default, which matches the final column state.

- [ ] **Step 3: Verify build**

Run: `dotnet build`
Expected: Build succeeded.

- [ ] **Step 4: Commit**

```bash
git add src/Rpom.Infrastructure/Database/Migrations/
git commit -m "Add migration for config value_type column with backfill"
```

---

## Task 4: Seed ValueType + two new config rows

**Files:**
- Modify: `src/Rpom.Infrastructure/Database/Seeding/ConfigValueSeeder.cs`

- [ ] **Step 1: Add ValueType to the seed tuples and the two new rows**

In `ConfigValueSeeder.cs`, replace the `defaults` array (lines 25-45) with:

```csharp
        var defaults = new (string Code, string? Value, string ValueType, string Description)[]
        {
            // ----- Restaurant profile -----
            (ConfigCodes.RestaurantName, "RPOM Demo", ConfigValueType.Text, "Tên nhà hàng hiển thị trên bill"),
            (ConfigCodes.RestaurantAddress, "Hồ Chí Minh", ConfigValueType.Text, "Địa chỉ hiển thị trên bill"),
            (ConfigCodes.RestaurantTaxCode, "", ConfigValueType.Text, "Mã số thuế nhà hàng (VAT invoice)"),
            (ConfigCodes.RestaurantPhone, "", ConfigValueType.Text, "SĐT nhà hàng"),
            (ConfigCodes.VatDefaultPercent, "10.00", ConfigValueType.Number, "VAT mặc định (%); Ticket snapshot lúc thanh toán"),
            (ConfigCodes.ServiceChargeDefaultPercent, "5.00", ConfigValueType.Number, "Service charge mặc định (%)"),

            // ----- Reservation hold window -----
            (ConfigCodes.ReservationPreBufferMinutes, "30", ConfigValueType.Number, "Pre-buffer hold window (phút) trước TargetTime"),
            (ConfigCodes.ReservationGracePeriodMinutes, "30", ConfigValueType.Number, "Grace period hold window (phút) sau TargetTime"),

            // ----- Kitchen -----
            (ConfigCodes.KitchenLateThresholdMinutes, "15", ConfigValueType.Number,
                "Ngưỡng (phút) mà PROCESSING dish được hiển thị LATE trên KDS"),

            // ----- Printing -----
            (ConfigCodes.KdsPrintCopiesDefault, "1", ConfigValueType.Number, "Số bản in mặc định cho printer"),

            // ----- Table operation lock -----
            (ConfigCodes.TableLockTtlSeconds, "60", ConfigValueType.Number,
                "Thời gian giữ lock bàn (giây) sau heartbeat cuối"),

            // ----- Pagination -----
            (ConfigCodes.PaginationMaxPageSize, "500", ConfigValueType.Number,
                "Số bản ghi tối đa cho mỗi trang khi list")
        };
```

- [ ] **Step 2: Set ValueType on the inserted row**

In the same file, replace the `db.ConfigValues.Add(...)` block (lines 56-63) with:

```csharp
            db.ConfigValues.Add(new ConfigValue
            {
                Code = d.Code,
                Value = d.Value,
                ValueType = d.ValueType,
                Description = d.Description,
                UpdatedAt = now,
                UpdatedByStaffAccountId = null
            });
```

Add `using Rpom.Application.Configuration;` to the top of the file if not already present (it is — `ConfigCodes` is already imported, so `ConfigValueType` from the same namespace resolves).

- [ ] **Step 3: Verify build**

Run: `dotnet build`
Expected: Build succeeded.

- [ ] **Step 4: Commit**

```bash
git add src/Rpom.Infrastructure/Database/Seeding/ConfigValueSeeder.cs
git commit -m "Seed ValueType and table-lock/pagination config rows"
```

---

## Task 5: GetConfigValues returns ValueType

**Files:**
- Modify: `src/Rpom.Application/Configuration/GetConfigValues/GetConfigValues.cs`
- Test: `tests/Rpom.Application.Tests/Configuration/ConfigValueHandlerTests.cs`

- [ ] **Step 1: Write the failing test**

Create `tests/Rpom.Application.Tests/Configuration/ConfigValueHandlerTests.cs`:

```csharp
using FluentAssertions;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Migrations;
using NSubstitute;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.User;
using Rpom.Application.Configuration;
using Rpom.Application.Configuration.GetConfigValues;
using Rpom.Application.Configuration.UpdateConfigValue;
using Rpom.Domain.Access;
using Rpom.Domain.Configuration;
using Rpom.Infrastructure.Database;
using Testcontainers.PostgreSql;

namespace Rpom.Application.Tests.Configuration;

public sealed class ConfigValueHandlerTests : IAsyncLifetime
{
    private readonly PostgreSqlContainer _db =
        new PostgreSqlBuilder().WithImage("pgvector/pgvector:pg17").Build();
    private ApplicationDbContext _ctx = null!;
    private int _staffId;

    public async Task InitializeAsync()
    {
        await _db.StartAsync();
        var options = new DbContextOptionsBuilder<ApplicationDbContext>()
            .UseNpgsql(
                _db.GetConnectionString(),
                o => o.MigrationsHistoryTable(HistoryRepository.DefaultTableName, Schemas.Default).UseVector())
            .UseSnakeCaseNamingConvention()
            .Options;
        _ctx = new ApplicationDbContext(options);
        await _ctx.Database.MigrateAsync();

        var now = DateTime.UtcNow;
        var role = new Role { Code = "OWNER", Name = "Owner", IsSystemRole = true, IsActive = true, CreatedAt = now, UpdatedAt = now };
        var staff = new StaffAccount { Username = "o", PasswordHash = "x", FullName = "Owner", Role = role, IsActive = true, IsLocked = false, CreatedAt = now, UpdatedAt = now };
        _ctx.AddRange(role, staff);
        _ctx.ConfigValues.Add(new ConfigValue
        {
            Code = "restaurant.vat_default_percent",
            Value = "10.00",
            ValueType = ConfigValueType.Number,
            Description = "VAT",
            UpdatedAt = now
        });
        await _ctx.SaveChangesAsync();
        _staffId = staff.Id;
    }

    public async Task DisposeAsync()
    {
        await _ctx.DisposeAsync();
        await _db.DisposeAsync();
    }

    [Fact]
    public async Task Get_ReturnsValueType()
    {
        var handler = new GetConfigValues.Handler(_ctx);
        var result = await handler.Handle(new GetConfigValues.Query(), CancellationToken.None);

        result.IsSuccess.Should().BeTrue();
        result.Value.Should().ContainSingle()
            .Which.ValueType.Should().Be(ConfigValueType.Number);
    }

    private ICurrentStaff Staff()
    {
        var s = Substitute.For<ICurrentStaff>();
        s.StaffAccountId.Returns(_staffId);
        return s;
    }

    private static IDateTimeProvider Clock()
    {
        var c = Substitute.For<IDateTimeProvider>();
        c.UtcNow.Returns(_ => DateTime.UtcNow);
        return c;
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `dotnet test tests/Rpom.Application.Tests --filter ConfigValueHandlerTests`
Expected: FAIL — `ConfigValueItem` has no `ValueType` member (compile error).

- [ ] **Step 3: Add ValueType to the response + projection**

In `src/Rpom.Application/Configuration/GetConfigValues/GetConfigValues.cs`, replace the `ConfigValueItem` record (lines 12-17) with:

```csharp
    public sealed record ConfigValueItem(
        string Code,
        string? Value,
        string ValueType,
        string? Description,
        DateTime UpdatedAt,
        int? UpdatedByStaffAccountId);
```

And replace the projection (lines 25-26) with:

```csharp
                .Select(x => new ConfigValueItem(
                    x.Code, x.Value, x.ValueType, x.Description, x.UpdatedAt, x.UpdatedByStaffAccountId))
```

- [ ] **Step 4: Run test to verify it passes**

Run: `dotnet test tests/Rpom.Application.Tests --filter ConfigValueHandlerTests`
Expected: PASS (`Get_ReturnsValueType`).

- [ ] **Step 5: Commit**

```bash
git add src/Rpom.Application/Configuration/GetConfigValues/GetConfigValues.cs tests/Rpom.Application.Tests/Configuration/ConfigValueHandlerTests.cs
git commit -m "Return ValueType from GetConfigValues"
```

---

## Task 6: UpdateConfigValue validates value against ValueType

**Files:**
- Modify: `src/Rpom.Domain/Configuration/ConfigErrors.cs`
- Modify: `src/Rpom.Application/Configuration/UpdateConfigValue/UpdateConfigValue.cs`
- Test: `tests/Rpom.Application.Tests/Configuration/ConfigValueHandlerTests.cs` (extend)

- [ ] **Step 1: Add the failing tests**

In `ConfigValueHandlerTests.cs`, add these methods inside the class (after `Get_ReturnsValueType`):

```csharp
    [Fact]
    public async Task Update_NumberWithNonNumeric_Fails()
    {
        var handler = new UpdateConfigValue.Handler(_ctx, Staff(), Clock());
        var result = await handler.Handle(
            new UpdateConfigValue.Command("restaurant.vat_default_percent", "abc"), CancellationToken.None);

        result.IsFailure.Should().BeTrue();
        result.Error.Code.Should().Be("Config.InvalidValueForType");
    }

    [Fact]
    public async Task Update_NumberWithNumeric_Succeeds()
    {
        var handler = new UpdateConfigValue.Handler(_ctx, Staff(), Clock());
        var result = await handler.Handle(
            new UpdateConfigValue.Command("restaurant.vat_default_percent", "12.5"), CancellationToken.None);

        result.IsSuccess.Should().BeTrue();
        result.Value.Value.Should().Be("12.5");
    }

    [Fact]
    public async Task Update_UnknownCode_NotFound()
    {
        var handler = new UpdateConfigValue.Handler(_ctx, Staff(), Clock());
        var result = await handler.Handle(
            new UpdateConfigValue.Command("does.not.exist", "x"), CancellationToken.None);

        result.IsFailure.Should().BeTrue();
        result.Error.Code.Should().Be("Config.NotFound");
    }
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `dotnet test tests/Rpom.Application.Tests --filter ConfigValueHandlerTests`
Expected: FAIL — `Config.InvalidValueForType` does not exist; `Update_NumberWithNonNumeric_Fails` does not get the expected error.

- [ ] **Step 3: Add the new error**

In `src/Rpom.Domain/Configuration/ConfigErrors.cs`, add after `InvalidCode` (line 13):

```csharp
    public static readonly Error InvalidValueForType = Error.BadRequest(
        "Config.InvalidValueForType",
        "Giá trị không hợp lệ với kiểu dữ liệu của config này.");
```

- [ ] **Step 4: Validate in the handler**

In `src/Rpom.Application/Configuration/UpdateConfigValue/UpdateConfigValue.cs`, add `using Rpom.Application.Configuration;` to the usings, then insert the type check immediately after the `NotFound` guard (after line 40, before `string? oldValue = row.Value;`):

```csharp
            if (!ConfigValueType.IsValidValue(row.ValueType, request.Value))
            {
                return Result.Failure<Response>(ConfigErrors.InvalidValueForType);
            }
```

- [ ] **Step 5: Run tests to verify they pass**

Run: `dotnet test tests/Rpom.Application.Tests --filter ConfigValueHandlerTests`
Expected: PASS (all four methods).

- [ ] **Step 6: Commit**

```bash
git add src/Rpom.Domain/Configuration/ConfigErrors.cs src/Rpom.Application/Configuration/UpdateConfigValue/UpdateConfigValue.cs tests/Rpom.Application.Tests/Configuration/ConfigValueHandlerTests.cs
git commit -m "Validate config update value against ValueType"
```

---

## Task 7: Read table-lock TTL from config

**Files:**
- Modify: `src/Rpom.Application/Abstraction/Tables/ITableOperationGuard.cs`
- Modify: `src/Rpom.Infrastructure/Tables/TableOperationGuard.cs`
- Modify: `src/Rpom.Application/Cashier/AcquireTableLock/AcquireTableLock.cs`
- Modify: `src/Rpom.Application/Cashier/GetFloorPlan/GetFloorPlan.cs`
- Modify: `tests/Rpom.Application.Tests/Cashier/TableLockTests.cs`

- [ ] **Step 1: Rename the constant to a fallback default**

In `src/Rpom.Application/Abstraction/Tables/ITableOperationGuard.cs`, replace lines 7 and 14-15:

Line 7 (xmldoc) — replace `<see cref="TtlSeconds" />` with `<see cref="DefaultTtlSeconds" />`.

Lines 14-15 — replace with:

```csharp
    /// <summary>Fallback lock lifetime (seconds) used when the config row is unset.</summary>
    const int DefaultTtlSeconds = 60;
```

- [ ] **Step 2: Read TTL from config in the guard**

In `src/Rpom.Infrastructure/Tables/TableOperationGuard.cs`, replace the whole file with:

```csharp
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Configuration;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Tables;
using Rpom.Application.Configuration;
using Rpom.Domain.Common;
using Rpom.Domain.Restaurant;

namespace Rpom.Infrastructure.Tables;

internal sealed class TableOperationGuard(IDbContext db, IDateTimeProvider clock, IConfigValueService config)
    : ITableOperationGuard
{
    public async Task<Result> EnsureHeldAsync(int tableId, int staffId, CancellationToken ct)
    {
        DateTime now = clock.UtcNow;
        int ttl = await config.GetIntAsync(
            ConfigCodes.TableLockTtlSeconds, ITableOperationGuard.DefaultTtlSeconds, ct);
        DateTime cutoff = now.AddSeconds(-ttl);

        TableLock? lockRow = await db.TableLocks.FirstOrDefaultAsync(l => l.TableId == tableId, ct);
        if (lockRow is null
            || lockRow.StaffAccountId != staffId
            || lockRow.LastHeartbeatAt < cutoff)
        {
            return Result.Failure(TableLockErrors.NotHeld);
        }

        // An active write keeps the lock alive; persisted by the caller's SaveChanges.
        lockRow.LastHeartbeatAt = now;
        return Result.Success();
    }
}
```

- [ ] **Step 3: Read TTL from config in AcquireTableLock**

In `src/Rpom.Application/Cashier/AcquireTableLock/AcquireTableLock.cs`:

Add usings at the top (after the existing `using Rpom.Application.Abstraction.Tables;`):

```csharp
using Rpom.Application.Abstraction.Configuration;
using Rpom.Application.Configuration;
```

Replace the `Handler` constructor (lines 30-34) with:

```csharp
    internal sealed class Handler(
        IDbContext db,
        ICurrentStaff currentStaff,
        IDateTimeProvider clock,
        IVersionService versionService,
        IConfigValueService config) : ICommandHandler<Command, Response>
```

Replace line 48 (`DateTime cutoff = now.AddSeconds(-ITableOperationGuard.TtlSeconds);`) with:

```csharp
            int ttl = await config.GetIntAsync(
                ConfigCodes.TableLockTtlSeconds, ITableOperationGuard.DefaultTtlSeconds, ct);
            DateTime cutoff = now.AddSeconds(-ttl);
```

Replace line 102 (the `ExpiresAt` argument) — change `lockRow.LastHeartbeatAt.AddSeconds(ITableOperationGuard.TtlSeconds)` to:

```csharp
                lockRow.AcquiredAt, lockRow.LastHeartbeatAt.AddSeconds(ttl)));
```

- [ ] **Step 4: Read TTL from config in GetFloorPlan**

In `src/Rpom.Application/Cashier/GetFloorPlan/GetFloorPlan.cs`, just after the existing grace read (lines 82-83), add:

```csharp
            int lockTtl = await config.GetIntAsync(
                ConfigCodes.TableLockTtlSeconds, ITableOperationGuard.DefaultTtlSeconds, ct);
```

Then replace line 145 (`DateTime lockCutoff = now.AddSeconds(-ITableOperationGuard.TtlSeconds);`) with:

```csharp
            DateTime lockCutoff = now.AddSeconds(-lockTtl);
```

If `using Rpom.Application.Configuration;` is not already imported in this file, add it (it already uses `ConfigCodes`, so it is present).

- [ ] **Step 5: Fix the existing table-lock tests**

In `tests/Rpom.Application.Tests/Cashier/TableLockTests.cs`:

Replace the two `ITableOperationGuard.TtlSeconds` references (lines 87 and 134) with `ITableOperationGuard.DefaultTtlSeconds`.

Replace the `Acquire` helper (lines 143-146) with:

```csharp
    private Task<Rpom.Domain.Common.Result<AcquireTableLock.Response>> Acquire(
        int staffId, IVersionService? version = null)
        => new AcquireTableLock.Handler(
                _ctx, Staff(staffId), Clock(),
                version ?? Substitute.For<IVersionService>(), Config())
            .Handle(new AcquireTableLock.Command(_tableId), CancellationToken.None);
```

Replace the two `new TableOperationGuard(_ctx, Clock())` constructions (lines 121 and 137) with `new TableOperationGuard(_ctx, Clock(), Config())`.

Add a `Config()` helper next to the other helpers (after the `Clock()` helper, ~line 160):

```csharp
    // Returns null for every code → GetIntAsync falls back to DefaultTtlSeconds (60).
    private static Rpom.Application.Abstraction.Configuration.IConfigValueService Config()
    {
        var c = Substitute.For<Rpom.Application.Abstraction.Configuration.IConfigValueService>();
        c.GetAsync(Arg.Any<string>(), Arg.Any<CancellationToken>()).Returns((string?)null);
        return c;
    }
```

- [ ] **Step 6: Add a test proving config overrides the TTL**

In `TableLockTests.cs`, add this test method (after `Guard_RejectsStaleLock`):

```csharp
    [Fact]
    public async Task Guard_HonorsConfiguredTtl()
    {
        await Acquire(_staffA);
        // Age the lock to 90s — beyond a configured 30s TTL but within the 60s default.
        var row = await _ctx.TableLocks.FirstAsync(l => l.TableId == _tableId);
        row.LastHeartbeatAt = DateTime.UtcNow.AddSeconds(-90);
        await _ctx.SaveChangesAsync();

        var config = Substitute.For<Rpom.Application.Abstraction.Configuration.IConfigValueService>();
        config.GetAsync("table.lock_ttl_seconds", Arg.Any<CancellationToken>()).Returns("30");
        var guard = new TableOperationGuard(_ctx, Clock(), config);

        (await guard.EnsureHeldAsync(_tableId, _staffA, CancellationToken.None)).IsFailure.Should().BeTrue();
    }
```

- [ ] **Step 7: Run the table-lock tests**

Run: `dotnet test tests/Rpom.Application.Tests --filter TableLockTests`
Expected: PASS (all existing tests plus `Guard_HonorsConfiguredTtl`).

- [ ] **Step 8: Commit**

```bash
git add src/Rpom.Application/Abstraction/Tables/ITableOperationGuard.cs src/Rpom.Infrastructure/Tables/TableOperationGuard.cs src/Rpom.Application/Cashier/AcquireTableLock/AcquireTableLock.cs src/Rpom.Application/Cashier/GetFloorPlan/GetFloorPlan.cs tests/Rpom.Application.Tests/Cashier/TableLockTests.cs
git commit -m "Read table-lock TTL from config with constant fallback"
```

---

## Task 8: Read max page size from config in ListItems

**Files:**
- Modify: `src/Rpom.Application/Items/ListItems/ListItems.cs`
- Test: `tests/Rpom.Application.Tests/Items/ListItemsValidatorTests.cs`

- [ ] **Step 1: Write the failing test**

Create `tests/Rpom.Application.Tests/Items/ListItemsValidatorTests.cs`:

```csharp
using FluentAssertions;
using NSubstitute;
using Rpom.Application.Abstraction.Configuration;
using Rpom.Application.Items.ListItems;

namespace Rpom.Application.Tests.Items;

public class ListItemsValidatorTests
{
    private static ListItems.Validator ValidatorWithMax(int max)
    {
        var config = Substitute.For<IConfigValueService>();
        config.GetAsync("pagination.max_page_size", Arg.Any<CancellationToken>())
            .Returns(max.ToString());
        return new ListItems.Validator(config);
    }

    private static ListItems.Query Query(int pageNumber, int pageSize)
        => new(null, null, null, pageNumber, pageSize);

    [Fact]
    public async Task PageSize_AboveConfiguredMax_Fails()
    {
        var result = await ValidatorWithMax(50).ValidateAsync(Query(1, 100));
        result.IsValid.Should().BeFalse();
    }

    [Fact]
    public async Task PageSize_WithinConfiguredMax_Passes()
    {
        var result = await ValidatorWithMax(50).ValidateAsync(Query(1, 30));
        result.IsValid.Should().BeTrue();
    }

    [Fact]
    public async Task PageNumber_BelowOne_Fails()
    {
        var result = await ValidatorWithMax(50).ValidateAsync(Query(0, 10));
        result.IsValid.Should().BeFalse();
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `dotnet test tests/Rpom.Application.Tests --filter ListItemsValidatorTests`
Expected: FAIL — `ListItems.Validator` has no constructor taking `IConfigValueService` (compile error).

- [ ] **Step 3: Make the validator read the configured max**

In `src/Rpom.Application/Items/ListItems/ListItems.cs`:

Add usings after the existing `using FluentValidation;`:

```csharp
using Rpom.Application.Abstraction.Configuration;
using Rpom.Application.Configuration;
```

Replace the `Validator` class (lines 38-45) with:

```csharp
    internal sealed class Validator : AbstractValidator<Query>
    {
        public Validator(IConfigValueService config)
        {
            RuleFor(x => x.PageNumber).GreaterThanOrEqualTo(1);
            RuleFor(x => x.PageSize).GreaterThanOrEqualTo(1);
            RuleFor(x => x.PageSize)
                .MustAsync(async (size, ct) =>
                    size <= await config.GetIntAsync(ConfigCodes.PaginationMaxPageSize, 500, ct))
                .WithMessage("PageSize vượt quá giới hạn tối đa cho phép.");
        }
    }
```

- [ ] **Step 4: Run test to verify it passes**

Run: `dotnet test tests/Rpom.Application.Tests --filter ListItemsValidatorTests`
Expected: PASS (all three).

- [ ] **Step 5: Commit**

```bash
git add src/Rpom.Application/Items/ListItems/ListItems.cs tests/Rpom.Application.Tests/Items/ListItemsValidatorTests.cs
git commit -m "Read max page size from config in ListItems validator"
```

---

## Final verification

- [ ] **Build the whole solution**

Run: `dotnet build`
Expected: Build succeeded, 0 errors.

- [ ] **Run the full test suite** (Docker running)

Run: `dotnet test`
Expected: All tests pass, including the new Configuration, Items, and updated Cashier tests.

- [ ] **Smoke the migration on a fresh DB**

Run:
```bash
dotnet ef database update --project src/Rpom.Infrastructure --startup-project src/Rpom.Api
```
Then start the API once so `ConfigValueSeeder` runs, and confirm 12 rows:
```bash
psql "$RPOM_DB" -c "SELECT code, value_type FROM config_values ORDER BY code;"
```
Expected: 12 rows; `table.lock_ttl_seconds` and `pagination.max_page_size` present with `value_type = NUMBER`; the four `restaurant.{name,address,tax_code,phone}` rows are `TEXT`; the rest `NUMBER`.
```
```
```

---

## Self-review notes (already applied)

- **Spec coverage:** ValueType column (T2/T3), seeder + 2 hardcoded codes migrated (T2/T4), runtime wiring of TTL across all 4 call sites incl. `GetFloorPlan` (T7), pagination max (T8), GetConfigValues returns type (T5), UpdateConfigValue type validation (T1/T6), RoundingConfig untouched, infra config untouched. VAT/SC defaults get a ValueType but no logic wiring — covered by T4 only, as agreed.
- **Type consistency:** `ConfigValueType.{Bool,Text,Number,Time}` + `IsValidValue` used identically in T1/T4/T6; `ITableOperationGuard.DefaultTtlSeconds` used identically in T7 production + tests; `ConfigCodes.TableLockTtlSeconds` / `PaginationMaxPageSize` consistent across T2/T4/T7/T8.
- **No placeholders:** every step carries full code or an exact command + expected output.
