# Staff Scheduling — P1 Foundation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship schedule-template management — Manager can create/edit/view/delete `ScheduleTemplate`s whose lines declare headcount per `(weekday × shift × role)` — plus seed all scheduling permissions, config keys, and the `SCHEDULE` version scope that later plans (P2–P5) build on.

**Architecture:** Pragmatic Clean Architecture + CQRS via MediatR, exactly as the rest of Rpom-backend. New Domain area `Scheduling`; one file per use case in `Rpom.Application/ScheduleTemplates/<UseCase>/`; convention-discovered endpoints under `Endpoints/Erp/ScheduleTemplates/`; EF configs under `Database/Configurations/Scheduling/`. Scheduling permissions live in the `master_data` group; config keys reuse the `ConfigValue` catalog + seeder cycle. No migration needed for permissions/config (seeded at startup); one migration for the two new tables.

**Tech Stack:** ASP.NET Core 10, EF Core + Postgres (snake_case), MediatR, FluentValidation, xUnit + FluentAssertions + NSubstitute + Testcontainers (pgvector/pgvector:pg17).

**Spec:** `docs/06-design-history/specs/2026-07-13-staff-scheduling-design.md` (§2.1–2.2, §6, §10).

**Design conventions verified against source (cite when in doubt):**
- Entity base: `src/Rpom.Domain/Common/Entity.cs` (plain `Id` + props, extends `Entity`).
- Handler pattern: `src/Rpom.Application/Shifts/CreateShift/CreateShift.cs` (nested `Command`/`Response`/`Validator`/`Handler`, `Result<T>`, inline AuditLog, `versionService.BumpAsync` after save).
- Endpoint pattern: `src/Rpom.Api/Endpoints/Erp/Shifts/CreateShiftEndpoint.cs` (`IEndpoint`, `.RequireAuthorization`, `.WithTags("<Aggregate>")`, nested `Request`).
- EF config: `src/Rpom.Infrastructure/Database/Configurations/Operations/ShiftConfiguration.cs`.
- Config catalog + seeder: `src/Rpom.Application/Configuration/ConfigCodes.cs` + `src/Rpom.Infrastructure/Database/Seeding/ConfigValueSeeder.cs`.
- Permissions: `src/Rpom.Application/Access/Permissions.cs` + `AccessSeeder.cs`.
- Test style: `tests/Rpom.Application.Tests/Configuration/ConfigValueHandlerTests.cs` (real `ApplicationDbContext` on Testcontainers Postgres, migrate, NSubstitute for `ICurrentStaff`/`IDateTimeProvider`).

---

## File Structure

**Create:**
- `src/Rpom.Domain/Scheduling/ScheduleTemplate.cs` — template aggregate root.
- `src/Rpom.Domain/Scheduling/ScheduleTemplateLine.cs` — child line `(weekday × shift × role → count)`.
- `src/Rpom.Domain/Scheduling/ScheduleTemplateErrors.cs` — `Error` catalog for the aggregate.
- `src/Rpom.Infrastructure/Database/Configurations/Scheduling/ScheduleTemplateConfiguration.cs`
- `src/Rpom.Infrastructure/Database/Configurations/Scheduling/ScheduleTemplateLineConfiguration.cs`
- `src/Rpom.Application/ScheduleTemplates/CreateScheduleTemplate/CreateScheduleTemplate.cs`
- `src/Rpom.Application/ScheduleTemplates/UpdateScheduleTemplate/UpdateScheduleTemplate.cs`
- `src/Rpom.Application/ScheduleTemplates/ListScheduleTemplates/ListScheduleTemplates.cs`
- `src/Rpom.Application/ScheduleTemplates/GetScheduleTemplate/GetScheduleTemplate.cs`
- `src/Rpom.Application/ScheduleTemplates/DeleteScheduleTemplate/DeleteScheduleTemplate.cs`
- `src/Rpom.Api/Endpoints/Erp/ScheduleTemplates/{Create,Update,List,Get,Delete}ScheduleTemplateEndpoint.cs`
- `tests/Rpom.Application.Tests/Scheduling/ScheduleTemplateHandlerTests.cs`

**Modify:**
- `src/Rpom.Application/Abstraction/Versioning/VersionScopes.cs` — add `Schedule = "SCHEDULE"`.
- `src/Rpom.Application/Access/Permissions.cs` — add 6 scheduling permission consts.
- `src/Rpom.Infrastructure/Database/Seeding/AccessSeeder.cs` — seed the 6 permissions.
- `src/Rpom.Application/Configuration/ConfigCodes.cs` — add 10 scheduling config consts.
- `src/Rpom.Infrastructure/Database/Seeding/ConfigValueSeeder.cs` — seed 10 defaults.
- `src/Rpom.Application/Abstraction/Data/IDbContext.cs` — add 2 DbSets.
- `src/Rpom.Infrastructure/Database/ApplicationDbContext.cs` — add 2 DbSets.

**Note on later plans:** P2 consumes the config keys + `SCHEDULE` scope; P4 enforces "cannot delete the auto template" fully (the guard is added here because the config key is seeded here). P5 uses `swap:request`/`swap:approve` (seeded here as a cohesive group).

---

## Task 1: Add `SCHEDULE` version scope

**Files:**
- Modify: `src/Rpom.Application/Abstraction/Versioning/VersionScopes.cs`

- [ ] **Step 1: Add the scope const and register it in `All`**

In `VersionScopes.cs`, add the const after `Config`:

```csharp
    public const string Config = "CONFIG";

    /// <summary>Staff scheduling (templates, schedules, assignments, swaps).</summary>
    public const string Schedule = "SCHEDULE";
```

And add it to the `All` array:

```csharp
    public static readonly IReadOnlyList<string> All = new[]
    {
        Menu, Pricing, FloorPlan, Kitchen, Access, Config, Schedule
    };
```

- [ ] **Step 2: Build**

Run: `dotnet build`
Expected: build succeeds.

- [ ] **Step 3: Commit**

```bash
git add src/Rpom.Application/Abstraction/Versioning/VersionScopes.cs
git commit -m "feat(scheduling): add SCHEDULE version scope"
```

---

## Task 2: Add scheduling permission codes + seed them

**Files:**
- Modify: `src/Rpom.Application/Access/Permissions.cs`
- Modify: `src/Rpom.Infrastructure/Database/Seeding/AccessSeeder.cs`

- [ ] **Step 1: Add 6 permission consts**

Append to `Permissions.cs` before the closing brace:

```csharp
    // ============ Staff Scheduling — Manager + Staff ============
    /// <summary>Manager creates/edits/deletes schedule templates.</summary>
    public const string ScheduleTemplateManage = "schedule:template_manage";

    /// <summary>Manager generates/edits/publishes/scraps schedules.</summary>
    public const string ScheduleManage = "schedule:manage";

    /// <summary>Manager views any schedule (draft or published).</summary>
    public const string ScheduleView = "schedule:view";

    /// <summary>Staff views their own published schedule.</summary>
    public const string ScheduleViewOwn = "schedule:view_own";

    /// <summary>Staff creates/cancels their own shift-swap requests.</summary>
    public const string SwapRequest = "swap:request";

    /// <summary>Manager approves/rejects/views shift-swap requests.</summary>
    public const string SwapApprove = "swap:approve";
```

- [ ] **Step 2: Inspect how AccessSeeder registers a permission**

Run: `grep -n "master_data:manage\|new Permission\|PermissionGroup" src/Rpom.Infrastructure/Database/Seeding/AccessSeeder.cs | head -30`
Expected: shows the list of `(code, group, name)` tuples (or `new Permission{...}`) used to seed rows. Match that exact shape in Step 3.

- [ ] **Step 3: Seed the 6 permissions**

Following the shape found in Step 2, add these rows to the seeded-permissions collection. Use group `master_data` for the 3 manager-side `schedule:*` + `swap:approve`, group `common` for `schedule:view_own` + `swap:request`. Vietnamese display names:

```csharp
// Staff scheduling
(Permissions.ScheduleTemplateManage, "master_data", "Quản lý mẫu lịch làm việc"),
(Permissions.ScheduleManage,         "master_data", "Quản lý lịch làm việc"),
(Permissions.ScheduleView,           "master_data", "Xem lịch làm việc"),
(Permissions.ScheduleViewOwn,        "common",      "Xem lịch làm việc cá nhân"),
(Permissions.SwapRequest,            "common",      "Tạo/huỷ yêu cầu đổi ca"),
(Permissions.SwapApprove,            "master_data", "Duyệt yêu cầu đổi ca"),
```

> If AccessSeeder also seeds per-role defaults (grants), grant all 6 to `MANAGER`, and grant `schedule:view_own` + `swap:request` to `CASHIER`, `ORDER_STAFF`, `KITCHEN_STAFF`. Follow whatever grant structure the file already uses; if it has none, skip grants.

- [ ] **Step 4: Build**

Run: `dotnet build`
Expected: succeeds.

- [ ] **Step 5: Commit**

```bash
git add src/Rpom.Application/Access/Permissions.cs src/Rpom.Infrastructure/Database/Seeding/AccessSeeder.cs
git commit -m "feat(scheduling): add scheduling permission catalog + seeds"
```

---

## Task 3: Add scheduling config codes + seed defaults

**Files:**
- Modify: `src/Rpom.Application/Configuration/ConfigCodes.cs`
- Modify: `src/Rpom.Infrastructure/Database/Seeding/ConfigValueSeeder.cs`

- [ ] **Step 1: Add 10 config consts**

Append to `ConfigCodes.cs` before the closing brace:

```csharp
    // ============ Staff Scheduling ============
    /// <summary>NUMBER — max shifts a staff can be assigned per day (C1).</summary>
    public const string ScheduleMaxShiftsPerDay = "schedule.max_shifts_per_day";

    /// <summary>NUMBER — weekly hour cap per staff, hard constraint (C2).</summary>
    public const string ScheduleMaxHoursPerWeek = "schedule.max_hours_per_week";

    /// <summary>NUMBER — max consecutive working days per staff (C3).</summary>
    public const string ScheduleMaxConsecutiveWorkDays = "schedule.max_consecutive_work_days";

    /// <summary>NUMBER — minimum rest hours between two shifts (C4).</summary>
    public const string ScheduleMinRestHoursBetweenShifts = "schedule.min_rest_hours_between_shifts";

    /// <summary>NUMBER — the ScheduleTemplate.Id used for auto-generation. "" / 0 = none set yet.</summary>
    public const string ScheduleAutoGenerateTemplateId = "schedule.auto_generate_template_id";

    /// <summary>TEXT — weekly time the auto-generate job runs, "DOW HH:mm" (e.g. "MON 00:00").</summary>
    public const string ScheduleAutoGenerateRunAt = "schedule.auto_generate_run_at";

    /// <summary>TEXT — weekly deadline to force-publish next-week draft, "DOW HH:mm".</summary>
    public const string ScheduleAutoPublishDeadline = "schedule.auto_publish_deadline";

    /// <summary>NUMBER — a published assignment is editable only while ≥ this many hours ahead.</summary>
    public const string SchedulePublishedEditLeadTimeHours = "schedule.published_edit_lead_time_hours";

    /// <summary>NUMBER — a swap must be created ≥ this many hours before the earliest of the two shifts.</summary>
    public const string ScheduleSwapRequestLeadTimeHours = "schedule.swap_request_lead_time_hours";

    /// <summary>NUMBER — escalation scan window (hours) before the earliest of the two shifts.</summary>
    public const string ScheduleSwapEscalationLeadTimeHours = "schedule.swap_escalation_lead_time_hours";
```

- [ ] **Step 2: Seed the 10 defaults**

In `ConfigValueSeeder.cs`, add to the `defaults` array (before the closing `}`):

```csharp
            // ----- Staff Scheduling -----
            (ConfigCodes.ScheduleMaxShiftsPerDay, "1", ConfigValueType.Number, "Số ca tối đa 1 nhân viên/ngày (C1)"),
            (ConfigCodes.ScheduleMaxHoursPerWeek, "48", ConfigValueType.Number, "Trần giờ làm/tuần mỗi nhân viên — hard constraint (C2)"),
            (ConfigCodes.ScheduleMaxConsecutiveWorkDays, "6", ConfigValueType.Number, "Số ngày làm liên tiếp tối đa (C3)"),
            (ConfigCodes.ScheduleMinRestHoursBetweenShifts, "12", ConfigValueType.Number, "Số giờ nghỉ tối thiểu giữa 2 ca (C4)"),
            (ConfigCodes.ScheduleAutoGenerateTemplateId, "", ConfigValueType.Number, "Id template dùng auto-generate; rỗng = chưa cấu hình"),
            (ConfigCodes.ScheduleAutoGenerateRunAt, "MON 00:00", ConfigValueType.Text, "Thời điểm job auto tạo draft tuần sau: 'DOW HH:mm'"),
            (ConfigCodes.ScheduleAutoPublishDeadline, "SAT 18:00", ConfigValueType.Text, "Deadline auto-publish draft tuần sau: 'DOW HH:mm'"),
            (ConfigCodes.SchedulePublishedEditLeadTimeHours, "24", ConfigValueType.Number, "Chỉ sửa assignment đã published khi còn cách ≥ số giờ này"),
            (ConfigCodes.ScheduleSwapRequestLeadTimeHours, "24", ConfigValueType.Number, "Phải tạo swap trước ngày ca sớm nhất ≥ số giờ này"),
            (ConfigCodes.ScheduleSwapEscalationLeadTimeHours, "24", ConfigValueType.Number, "Cửa sổ (giờ) quét escalation trước ngày ca sớm nhất"),
```

- [ ] **Step 3: Build**

Run: `dotnet build`
Expected: succeeds.

- [ ] **Step 4: Commit**

```bash
git add src/Rpom.Application/Configuration/ConfigCodes.cs src/Rpom.Infrastructure/Database/Seeding/ConfigValueSeeder.cs
git commit -m "feat(scheduling): add scheduling config keys + defaults"
```

---

## Task 4: Domain entities + errors

**Files:**
- Create: `src/Rpom.Domain/Scheduling/ScheduleTemplate.cs`
- Create: `src/Rpom.Domain/Scheduling/ScheduleTemplateLine.cs`
- Create: `src/Rpom.Domain/Scheduling/ScheduleTemplateErrors.cs`

- [ ] **Step 1: Create `ScheduleTemplate`**

```csharp
using Rpom.Domain.Common;

namespace Rpom.Domain.Scheduling;

/// <summary>
///     Reusable staffing frame. Lines declare required headcount per (weekday × shift × role).
///     A generated <c>Schedule</c> (Area G, P2) copies these requirements into concrete slots;
///     after generation the schedule is independent of the template.
/// </summary>
public class ScheduleTemplate : Entity
{
    public int Id { get; set; }
    public string Name { get; set; } = null!;
    public string? Description { get; set; }
    public bool IsActive { get; set; } = true;
    public DateTime CreatedAt { get; set; }
    public DateTime UpdatedAt { get; set; }

    public ICollection<ScheduleTemplateLine> Lines { get; set; } = new List<ScheduleTemplateLine>();
}
```

- [ ] **Step 2: Create `ScheduleTemplateLine`**

```csharp
namespace Rpom.Domain.Scheduling;

/// <summary>
///     One requirement cell of a template: on <see cref="DayOfWeek" /> (1=Mon … 7=Sun),
///     shift <see cref="ShiftId" /> needs <see cref="RequiredCount" /> staff of role <see cref="RoleId" />.
/// </summary>
public class ScheduleTemplateLine
{
    public int Id { get; set; }
    public int ScheduleTemplateId { get; set; }

    /// <summary>ISO weekday: 1=Monday … 7=Sunday.</summary>
    public byte DayOfWeek { get; set; }

    public int ShiftId { get; set; }
    public int RoleId { get; set; }
    public int RequiredCount { get; set; }
}
```

- [ ] **Step 3: Create `ScheduleTemplateErrors`**

```csharp
using Rpom.Domain.Common;

namespace Rpom.Domain.Scheduling;

public static class ScheduleTemplateErrors
{
    public static readonly Error NotFound = Error.NotFound(
        "ScheduleTemplate.NotFound",
        "Không tìm thấy mẫu lịch làm việc.");

    public static readonly Error DuplicateLine = Error.Validation(
        "ScheduleTemplate.DuplicateLine",
        "Trùng dòng cấu hình (thứ + ca + vị trí) trong mẫu.");

    public static readonly Error InvalidShift = Error.Validation(
        "ScheduleTemplate.InvalidShift",
        "Ca làm việc không tồn tại hoặc không hoạt động.");

    public static readonly Error InvalidRole = Error.Validation(
        "ScheduleTemplate.InvalidRole",
        "Vị trí (role) không tồn tại hoặc không hoạt động.");

    public static readonly Error IsAutoTemplate = Error.Conflict(
        "ScheduleTemplate.IsAutoTemplate",
        "Không xoá được mẫu đang được dùng để tạo lịch tự động. Hãy đổi mẫu auto sang mẫu khác trước.");
}
```

> Verify `Error.Validation` / `Error.NotFound` / `Error.Conflict` factory names against `src/Rpom.Domain/Common/Error.cs` before writing; match the exact factory used in `ShiftErrors.cs`.

- [ ] **Step 4: Build**

Run: `dotnet build`
Expected: succeeds.

- [ ] **Step 5: Commit**

```bash
git add src/Rpom.Domain/Scheduling/
git commit -m "feat(scheduling): add ScheduleTemplate + line entities and errors"
```

---

## Task 5: EF configuration + DbSets + migration

**Files:**
- Create: `src/Rpom.Infrastructure/Database/Configurations/Scheduling/ScheduleTemplateConfiguration.cs`
- Create: `src/Rpom.Infrastructure/Database/Configurations/Scheduling/ScheduleTemplateLineConfiguration.cs`
- Modify: `src/Rpom.Application/Abstraction/Data/IDbContext.cs`
- Modify: `src/Rpom.Infrastructure/Database/ApplicationDbContext.cs`

- [ ] **Step 1: `ScheduleTemplateConfiguration`**

```csharp
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Rpom.Domain.Scheduling;

namespace Rpom.Infrastructure.Database.Configurations.Scheduling;

internal sealed class ScheduleTemplateConfiguration : IEntityTypeConfiguration<ScheduleTemplate>
{
    public void Configure(EntityTypeBuilder<ScheduleTemplate> builder)
    {
        builder.HasKey(x => x.Id);

        builder.Property(x => x.Name).IsRequired().HasMaxLength(200);
        builder.Property(x => x.Description).HasMaxLength(500);
        builder.Property(x => x.IsActive).HasDefaultValue(true);
        builder.Property(x => x.CreatedAt).HasDefaultValueSql("now()");
        builder.Property(x => x.UpdatedAt).HasDefaultValueSql("now()");

        builder.HasMany(x => x.Lines)
            .WithOne()
            .HasForeignKey(l => l.ScheduleTemplateId)
            .OnDelete(DeleteBehavior.Cascade);
    }
}
```

- [ ] **Step 2: `ScheduleTemplateLineConfiguration`**

```csharp
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Rpom.Domain.Scheduling;

namespace Rpom.Infrastructure.Database.Configurations.Scheduling;

internal sealed class ScheduleTemplateLineConfiguration : IEntityTypeConfiguration<ScheduleTemplateLine>
{
    public void Configure(EntityTypeBuilder<ScheduleTemplateLine> builder)
    {
        builder.HasKey(x => x.Id);

        builder.Property(x => x.DayOfWeek).IsRequired();
        builder.Property(x => x.RequiredCount).IsRequired();

        // One requirement cell per (template, weekday, shift, role).
        builder.HasIndex(x => new { x.ScheduleTemplateId, x.DayOfWeek, x.ShiftId, x.RoleId }).IsUnique();

        builder.HasOne<Rpom.Domain.Operations.Shift>()
            .WithMany().HasForeignKey(x => x.ShiftId).OnDelete(DeleteBehavior.Restrict);
        builder.HasOne<Rpom.Domain.Access.Role>()
            .WithMany().HasForeignKey(x => x.RoleId).OnDelete(DeleteBehavior.Restrict);
    }
}
```

> Confirm EF configs are auto-applied. Run: `grep -n "ApplyConfigurationsFromAssembly" src/Rpom.Infrastructure/Database/ApplicationDbContext.cs` — expected: a call that scans the assembly, so these two configs are picked up automatically. If not present, register them manually where the file registers others.

- [ ] **Step 3: Add DbSets to `IDbContext`**

In `IDbContext.cs`, add a new region after `Area D` (or a new "Area G" block):

```csharp
    // --- Area G: Staff Scheduling ---
    DbSet<Rpom.Domain.Scheduling.ScheduleTemplate> ScheduleTemplates { get; }
    DbSet<Rpom.Domain.Scheduling.ScheduleTemplateLine> ScheduleTemplateLines { get; }
```

- [ ] **Step 4: Add DbSets to `ApplicationDbContext`**

Run: `grep -n "DbSet<Shift>" src/Rpom.Infrastructure/Database/ApplicationDbContext.cs`
Then mirror that exact declaration style for the two new sets:

```csharp
    public DbSet<Rpom.Domain.Scheduling.ScheduleTemplate> ScheduleTemplates => Set<Rpom.Domain.Scheduling.ScheduleTemplate>();
    public DbSet<Rpom.Domain.Scheduling.ScheduleTemplateLine> ScheduleTemplateLines => Set<Rpom.Domain.Scheduling.ScheduleTemplateLine>();
```

- [ ] **Step 5: Add the migration**

Run:
```bash
dotnet ef migrations add AddScheduleTemplate --project src/Rpom.Infrastructure --startup-project src/Rpom.Api
```
Expected: creates `..._AddScheduleTemplate.cs` creating `schedule_templates` + `schedule_template_lines` with the unique index and FKs.

- [ ] **Step 6: Review + build the migration**

Open the generated `*_AddScheduleTemplate.cs`; verify `Up()` creates both tables, the unique index on `(schedule_template_id, day_of_week, shift_id, role_id)`, and Restrict FKs to `shifts`/`roles`, Cascade FK to `schedule_templates`.

Run: `dotnet build`
Expected: succeeds.

- [ ] **Step 7: Commit**

```bash
git add src/Rpom.Infrastructure/Database/ src/Rpom.Application/Abstraction/Data/IDbContext.cs
git commit -m "feat(scheduling): EF config + migration for schedule templates"
```

---

## Task 6: CreateScheduleTemplate

**Files:**
- Create: `src/Rpom.Application/ScheduleTemplates/CreateScheduleTemplate/CreateScheduleTemplate.cs`
- Create: `src/Rpom.Api/Endpoints/Erp/ScheduleTemplates/CreateScheduleTemplateEndpoint.cs`
- Test: `tests/Rpom.Application.Tests/Scheduling/ScheduleTemplateHandlerTests.cs`

- [ ] **Step 1: Write the failing test (test fixture + create happy path)**

Create `ScheduleTemplateHandlerTests.cs`. Fixture mirrors `ConfigValueHandlerTests` (Testcontainers Postgres, migrate, seed a role + staff + two shifts + two roles). Add the first test:

```csharp
using FluentAssertions;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Migrations;
using NSubstitute;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.User;
using Rpom.Application.Abstraction.Versioning;
using Rpom.Application.ScheduleTemplates.CreateScheduleTemplate;
using Rpom.Domain.Access;
using Rpom.Domain.Operations;
using Rpom.Infrastructure.Database;
using Testcontainers.PostgreSql;

namespace Rpom.Application.Tests.Scheduling;

public sealed class ScheduleTemplateHandlerTests : IAsyncLifetime
{
    private readonly PostgreSqlContainer _db =
        new PostgreSqlBuilder().WithImage("pgvector/pgvector:pg17").Build();
    private ApplicationDbContext _ctx = null!;
    private int _staffId;
    private int _shiftMorningId;
    private int _cashierRoleId;
    private int _cookRoleId;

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
        var mgrRole = new Role { Code = "MANAGER", Name = "Manager", IsSystemRole = true, IsActive = true, CreatedAt = now, UpdatedAt = now };
        var cashierRole = new Role { Code = "CASHIER", Name = "Cashier", IsSystemRole = true, IsActive = true, CreatedAt = now, UpdatedAt = now };
        var cookRole = new Role { Code = "KITCHEN_STAFF", Name = "Kitchen", IsSystemRole = true, IsActive = true, CreatedAt = now, UpdatedAt = now };
        var staff = new StaffAccount { Username = "m", PasswordHash = "x", FullName = "Mgr", Role = mgrRole, IsActive = true, IsLocked = false, CreatedAt = now, UpdatedAt = now };
        var morning = new Shift { Code = "S_MORNING", Name = "Ca sáng", BeginTime = new TimeOnly(6, 0), EndTime = new TimeOnly(14, 0), IsNextDay = false, IsActive = true, CreatedAt = now, UpdatedAt = now };
        _ctx.AddRange(mgrRole, cashierRole, cookRole, staff, morning);
        await _ctx.SaveChangesAsync();

        _staffId = staff.Id;
        _shiftMorningId = morning.Id;
        _cashierRoleId = cashierRole.Id;
        _cookRoleId = cookRole.Id;
    }

    public async Task DisposeAsync()
    {
        await _ctx.DisposeAsync();
        await _db.DisposeAsync();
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

    private static IVersionService Version()
    {
        var v = Substitute.For<IVersionService>();
        v.BumpAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<CancellationToken>())
            .Returns(Task.CompletedTask);
        return v;
    }

    [Fact]
    public async Task Create_WithValidLines_PersistsTemplateAndLines()
    {
        var handler = new CreateScheduleTemplate.Handler(_ctx, Staff(), Clock(), Version());
        var result = await handler.Handle(new CreateScheduleTemplate.Command(
            "Tuần chuẩn", "Mẫu mặc định",
            new[]
            {
                new CreateScheduleTemplate.Line(1, _shiftMorningId, _cashierRoleId, 2),
                new CreateScheduleTemplate.Line(1, _shiftMorningId, _cookRoleId, 1)
            }), CancellationToken.None);

        result.IsSuccess.Should().BeTrue();
        result.Value.Lines.Should().HaveCount(2);
        (await _ctx.ScheduleTemplateLines.CountAsync()).Should().Be(2);
    }

    [Fact]
    public async Task Create_WithDuplicateLine_Fails()
    {
        var handler = new CreateScheduleTemplate.Handler(_ctx, Staff(), Clock(), Version());
        var result = await handler.Handle(new CreateScheduleTemplate.Command(
            "Bad", null,
            new[]
            {
                new CreateScheduleTemplate.Line(1, _shiftMorningId, _cashierRoleId, 2),
                new CreateScheduleTemplate.Line(1, _shiftMorningId, _cashierRoleId, 3)
            }), CancellationToken.None);

        result.IsFailure.Should().BeTrue();
        result.Error.Code.Should().Be("ScheduleTemplate.DuplicateLine");
    }
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `dotnet test --filter ScheduleTemplateHandlerTests`
Expected: FAIL — `CreateScheduleTemplate` does not exist / does not compile.

- [ ] **Step 3: Write `CreateScheduleTemplate`**

```csharp
using FluentValidation;
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Application.Abstraction.User;
using Rpom.Application.Abstraction.Versioning;
using Rpom.Domain.Access;
using Rpom.Domain.Audit;
using Rpom.Domain.Common;
using Rpom.Domain.Scheduling;

namespace Rpom.Application.ScheduleTemplates.CreateScheduleTemplate;

public static class CreateScheduleTemplate
{
    public sealed record Command(
        string Name,
        string? Description,
        IReadOnlyList<Line> Lines) : ICommand<Response>;

    public sealed record Line(byte DayOfWeek, int ShiftId, int RoleId, int RequiredCount);

    public sealed record Response(
        int Id,
        string Name,
        string? Description,
        bool IsActive,
        IReadOnlyList<LineResponse> Lines,
        DateTime CreatedAt,
        DateTime UpdatedAt);

    public sealed record LineResponse(int Id, byte DayOfWeek, int ShiftId, int RoleId, int RequiredCount);

    internal sealed class Validator : AbstractValidator<Command>
    {
        public Validator()
        {
            RuleFor(x => x.Name).NotEmpty().MaximumLength(200);
            RuleFor(x => x.Description).MaximumLength(500);
            RuleForEach(x => x.Lines).ChildRules(l =>
            {
                l.RuleFor(y => y.DayOfWeek).InclusiveBetween((byte)1, (byte)7);
                l.RuleFor(y => y.RequiredCount).GreaterThan(0);
            });
        }
    }

    internal sealed class Handler(
        IDbContext dbContext,
        ICurrentStaff currentStaff,
        IDateTimeProvider clock,
        IVersionService versionService) : ICommandHandler<Command, Response>
    {
        public async Task<Result<Response>> Handle(Command request, CancellationToken ct)
        {
            // Duplicate line guard (weekday + shift + role).
            bool hasDuplicate = request.Lines
                .GroupBy(l => (l.DayOfWeek, l.ShiftId, l.RoleId))
                .Any(g => g.Count() > 1);
            if (hasDuplicate)
            {
                return Result.Failure<Response>(ScheduleTemplateErrors.DuplicateLine);
            }

            // Referential guards — shifts and roles must exist and be active.
            var shiftIds = request.Lines.Select(l => l.ShiftId).Distinct().ToList();
            int activeShifts = await dbContext.Shifts.CountAsync(s => shiftIds.Contains(s.Id) && s.IsActive, ct);
            if (activeShifts != shiftIds.Count)
            {
                return Result.Failure<Response>(ScheduleTemplateErrors.InvalidShift);
            }

            var roleIds = request.Lines.Select(l => l.RoleId).Distinct().ToList();
            int activeRoles = await dbContext.Roles.CountAsync(r => roleIds.Contains(r.Id) && r.IsActive, ct);
            if (activeRoles != roleIds.Count)
            {
                return Result.Failure<Response>(ScheduleTemplateErrors.InvalidRole);
            }

            int staffId = currentStaff.StaffAccountId;
            DateTime now = clock.UtcNow;

            var entity = new ScheduleTemplate
            {
                Name = request.Name.Trim(),
                Description = string.IsNullOrWhiteSpace(request.Description) ? null : request.Description.Trim(),
                IsActive = true,
                CreatedAt = now,
                UpdatedAt = now,
                Lines = request.Lines.Select(l => new ScheduleTemplateLine
                {
                    DayOfWeek = l.DayOfWeek,
                    ShiftId = l.ShiftId,
                    RoleId = l.RoleId,
                    RequiredCount = l.RequiredCount
                }).ToList()
            };
            dbContext.ScheduleTemplates.Add(entity);

            StaffAccount staff = await dbContext.StaffAccounts.FirstAsync(x => x.Id == staffId, ct);
            await dbContext.SaveChangesAsync(ct);

            dbContext.AuditLogs.Add(new AuditLog
            {
                EntityType = nameof(ScheduleTemplate),
                EntityId = entity.Id,
                Action = "CREATE",
                ActorStaffAccountId = staffId,
                ActorFullName = staff.FullName,
                Timestamp = now,
                Summary = $"Schedule template created: {entity.Name} ({entity.Lines.Count} lines)"
            });
            await dbContext.SaveChangesAsync(ct);
            await versionService.BumpAsync(VersionScopes.Schedule, $"ScheduleTemplate.Create(id={entity.Id})", ct);

            return Result.Success(Map(entity));
        }

        private static Response Map(ScheduleTemplate e) => new(
            e.Id, e.Name, e.Description, e.IsActive,
            e.Lines.Select(l => new LineResponse(l.Id, l.DayOfWeek, l.ShiftId, l.RoleId, l.RequiredCount)).ToList(),
            e.CreatedAt, e.UpdatedAt);
    }
}
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `dotnet test --filter ScheduleTemplateHandlerTests`
Expected: PASS (both create tests).

- [ ] **Step 5: Write the endpoint**

```csharp
using MediatR;
using Microsoft.AspNetCore.Mvc;
using Rpom.Api.Results;
using Rpom.Application.Access;
using Rpom.Application.ScheduleTemplates.CreateScheduleTemplate;
using Rpom.Domain.Common;

namespace Rpom.Api.Endpoints.Erp.ScheduleTemplates;

internal sealed class CreateScheduleTemplateEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapPost("api/schedule-templates",
                async ([FromBody] Request request, ISender sender, CancellationToken ct) =>
                {
                    Result<CreateScheduleTemplate.Response> result = await sender.Send(new CreateScheduleTemplate.Command(
                        request.Name, request.Description,
                        request.Lines.Select(l => new CreateScheduleTemplate.Line(
                            l.DayOfWeek, l.ShiftId, l.RoleId, l.RequiredCount)).ToList()), ct);
                    return result.MatchCreated(u => $"/api/schedule-templates/{u.Id}");
                })
            .RequireAuthorization(Permissions.ScheduleTemplateManage)
            .WithTags("ScheduleTemplates")
            .WithName("CreateScheduleTemplate")
            .Produces<ApiResult<CreateScheduleTemplate.Response>>(StatusCodes.Status201Created)
            .ProducesProblem(StatusCodes.Status400BadRequest)
            .WithSummary("Create a schedule template with its (weekday × shift × role → count) lines.");
    }

    internal sealed record Request(string Name, string? Description, IReadOnlyList<Line> Lines);
    internal sealed record Line(byte DayOfWeek, int ShiftId, int RoleId, int RequiredCount);
}
```

- [ ] **Step 6: Build**

Run: `dotnet build`
Expected: succeeds.

- [ ] **Step 7: Commit**

```bash
git add src/Rpom.Application/ScheduleTemplates/CreateScheduleTemplate/ src/Rpom.Api/Endpoints/Erp/ScheduleTemplates/CreateScheduleTemplateEndpoint.cs tests/Rpom.Application.Tests/Scheduling/ScheduleTemplateHandlerTests.cs
git commit -m "feat(scheduling): create schedule template use case + endpoint"
```

---

## Task 7: UpdateScheduleTemplate (replace name/description/lines)

**Files:**
- Create: `src/Rpom.Application/ScheduleTemplates/UpdateScheduleTemplate/UpdateScheduleTemplate.cs`
- Create: `src/Rpom.Api/Endpoints/Erp/ScheduleTemplates/UpdateScheduleTemplateEndpoint.cs`
- Test: `tests/Rpom.Application.Tests/Scheduling/ScheduleTemplateHandlerTests.cs`

- [ ] **Step 1: Write the failing test**

Add to `ScheduleTemplateHandlerTests`:

```csharp
    [Fact]
    public async Task Update_ReplacesLines()
    {
        var create = new CreateScheduleTemplate.Handler(_ctx, Staff(), Clock(), Version());
        var created = await create.Handle(new CreateScheduleTemplate.Command(
            "T", null, new[] { new CreateScheduleTemplate.Line(1, _shiftMorningId, _cashierRoleId, 2) }),
            CancellationToken.None);
        int id = created.Value.Id;

        var update = new UpdateScheduleTemplate.Handler(_ctx, Staff(), Clock(), Version());
        var result = await update.Handle(new UpdateScheduleTemplate.Command(
            id, "T2", "desc",
            new[]
            {
                new UpdateScheduleTemplate.Line(2, _shiftMorningId, _cookRoleId, 1),
                new UpdateScheduleTemplate.Line(3, _shiftMorningId, _cookRoleId, 1)
            }), CancellationToken.None);

        result.IsSuccess.Should().BeTrue();
        result.Value.Name.Should().Be("T2");
        result.Value.Lines.Should().HaveCount(2);
        (await _ctx.ScheduleTemplateLines.CountAsync(l => l.ScheduleTemplateId == id)).Should().Be(2);
    }

    [Fact]
    public async Task Update_UnknownId_NotFound()
    {
        var update = new UpdateScheduleTemplate.Handler(_ctx, Staff(), Clock(), Version());
        var result = await update.Handle(new UpdateScheduleTemplate.Command(
            999999, "x", null, new[] { new UpdateScheduleTemplate.Line(1, _shiftMorningId, _cashierRoleId, 1) }),
            CancellationToken.None);

        result.IsFailure.Should().BeTrue();
        result.Error.Code.Should().Be("ScheduleTemplate.NotFound");
    }
```

- [ ] **Step 2: Run to verify it fails**

Run: `dotnet test --filter ScheduleTemplateHandlerTests`
Expected: FAIL — `UpdateScheduleTemplate` undefined.

- [ ] **Step 3: Write `UpdateScheduleTemplate`**

Same validators (duplicate line, shift/role active) as Create. Load template with `.Include(x => x.Lines)`, replace scalar fields, remove all existing lines and add the new set, bump `UpdatedAt`, AuditLog `UPDATE`, bump `VersionScopes.Schedule`.

```csharp
using FluentValidation;
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Application.Abstraction.User;
using Rpom.Application.Abstraction.Versioning;
using Rpom.Domain.Access;
using Rpom.Domain.Audit;
using Rpom.Domain.Common;
using Rpom.Domain.Scheduling;

namespace Rpom.Application.ScheduleTemplates.UpdateScheduleTemplate;

public static class UpdateScheduleTemplate
{
    public sealed record Command(
        int Id,
        string Name,
        string? Description,
        IReadOnlyList<Line> Lines) : ICommand<Response>;

    public sealed record Line(byte DayOfWeek, int ShiftId, int RoleId, int RequiredCount);

    public sealed record Response(
        int Id, string Name, string? Description, bool IsActive,
        IReadOnlyList<LineResponse> Lines, DateTime CreatedAt, DateTime UpdatedAt);

    public sealed record LineResponse(int Id, byte DayOfWeek, int ShiftId, int RoleId, int RequiredCount);

    internal sealed class Validator : AbstractValidator<Command>
    {
        public Validator()
        {
            RuleFor(x => x.Name).NotEmpty().MaximumLength(200);
            RuleFor(x => x.Description).MaximumLength(500);
            RuleForEach(x => x.Lines).ChildRules(l =>
            {
                l.RuleFor(y => y.DayOfWeek).InclusiveBetween((byte)1, (byte)7);
                l.RuleFor(y => y.RequiredCount).GreaterThan(0);
            });
        }
    }

    internal sealed class Handler(
        IDbContext dbContext,
        ICurrentStaff currentStaff,
        IDateTimeProvider clock,
        IVersionService versionService) : ICommandHandler<Command, Response>
    {
        public async Task<Result<Response>> Handle(Command request, CancellationToken ct)
        {
            if (request.Lines.GroupBy(l => (l.DayOfWeek, l.ShiftId, l.RoleId)).Any(g => g.Count() > 1))
            {
                return Result.Failure<Response>(ScheduleTemplateErrors.DuplicateLine);
            }

            ScheduleTemplate? entity = await dbContext.ScheduleTemplates
                .Include(x => x.Lines)
                .FirstOrDefaultAsync(x => x.Id == request.Id, ct);
            if (entity is null)
            {
                return Result.Failure<Response>(ScheduleTemplateErrors.NotFound);
            }

            var shiftIds = request.Lines.Select(l => l.ShiftId).Distinct().ToList();
            if (await dbContext.Shifts.CountAsync(s => shiftIds.Contains(s.Id) && s.IsActive, ct) != shiftIds.Count)
            {
                return Result.Failure<Response>(ScheduleTemplateErrors.InvalidShift);
            }

            var roleIds = request.Lines.Select(l => l.RoleId).Distinct().ToList();
            if (await dbContext.Roles.CountAsync(r => roleIds.Contains(r.Id) && r.IsActive, ct) != roleIds.Count)
            {
                return Result.Failure<Response>(ScheduleTemplateErrors.InvalidRole);
            }

            int staffId = currentStaff.StaffAccountId;
            DateTime now = clock.UtcNow;

            entity.Name = request.Name.Trim();
            entity.Description = string.IsNullOrWhiteSpace(request.Description) ? null : request.Description.Trim();
            entity.UpdatedAt = now;

            entity.Lines.Clear();
            foreach (Line l in request.Lines)
            {
                entity.Lines.Add(new ScheduleTemplateLine
                {
                    ScheduleTemplateId = entity.Id,
                    DayOfWeek = l.DayOfWeek,
                    ShiftId = l.ShiftId,
                    RoleId = l.RoleId,
                    RequiredCount = l.RequiredCount
                });
            }

            StaffAccount staff = await dbContext.StaffAccounts.FirstAsync(x => x.Id == staffId, ct);
            dbContext.AuditLogs.Add(new AuditLog
            {
                EntityType = nameof(ScheduleTemplate),
                EntityId = entity.Id,
                Action = "UPDATE",
                ActorStaffAccountId = staffId,
                ActorFullName = staff.FullName,
                Timestamp = now,
                Summary = $"Schedule template updated: {entity.Name} ({entity.Lines.Count} lines)"
            });
            await dbContext.SaveChangesAsync(ct);
            await versionService.BumpAsync(VersionScopes.Schedule, $"ScheduleTemplate.Update(id={entity.Id})", ct);

            return Result.Success(new Response(
                entity.Id, entity.Name, entity.Description, entity.IsActive,
                entity.Lines.Select(l => new LineResponse(l.Id, l.DayOfWeek, l.ShiftId, l.RoleId, l.RequiredCount)).ToList(),
                entity.CreatedAt, entity.UpdatedAt));
        }
    }
}
```

> `entity.Lines.Clear()` + re-add relies on the Cascade FK (Task 5) to delete orphaned line rows. Confirm the generated SQL deletes old lines when you run the test; if EF leaves orphans, switch to explicit `dbContext.ScheduleTemplateLines.RemoveRange(entity.Lines)` before adding.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `dotnet test --filter ScheduleTemplateHandlerTests`
Expected: PASS.

- [ ] **Step 5: Write the endpoint**

`PUT api/schedule-templates/{id:int}`, `.RequireAuthorization(Permissions.ScheduleTemplateManage)`, `.WithTags("ScheduleTemplates")`, nested `Request(string Name, string? Description, IReadOnlyList<Line> Lines)` + `Line(byte DayOfWeek, int ShiftId, int RoleId, int RequiredCount)`, `result.MatchOk()`. Mirror `CreateScheduleTemplateEndpoint` exactly, mapping the route `id` into the command.

- [ ] **Step 6: Build + commit**

Run: `dotnet build` (expected: succeeds), then:
```bash
git add src/Rpom.Application/ScheduleTemplates/UpdateScheduleTemplate/ src/Rpom.Api/Endpoints/Erp/ScheduleTemplates/UpdateScheduleTemplateEndpoint.cs tests/Rpom.Application.Tests/Scheduling/ScheduleTemplateHandlerTests.cs
git commit -m "feat(scheduling): update schedule template use case + endpoint"
```

---

## Task 8: List + Get schedule templates

**Files:**
- Create: `src/Rpom.Application/ScheduleTemplates/ListScheduleTemplates/ListScheduleTemplates.cs`
- Create: `src/Rpom.Application/ScheduleTemplates/GetScheduleTemplate/GetScheduleTemplate.cs`
- Create: `src/Rpom.Api/Endpoints/Erp/ScheduleTemplates/{List,Get}ScheduleTemplateEndpoint.cs`
- Test: `tests/Rpom.Application.Tests/Scheduling/ScheduleTemplateHandlerTests.cs`

- [ ] **Step 1: Write the failing tests**

```csharp
    [Fact]
    public async Task Get_ReturnsTemplateWithLines()
    {
        var create = new CreateScheduleTemplate.Handler(_ctx, Staff(), Clock(), Version());
        var created = await create.Handle(new CreateScheduleTemplate.Command(
            "G", null, new[] { new CreateScheduleTemplate.Line(1, _shiftMorningId, _cashierRoleId, 2) }),
            CancellationToken.None);

        var handler = new GetScheduleTemplate.Handler(_ctx);
        var result = await handler.Handle(new GetScheduleTemplate.Query(created.Value.Id), CancellationToken.None);

        result.IsSuccess.Should().BeTrue();
        result.Value.Lines.Should().ContainSingle();
    }

    [Fact]
    public async Task List_ReturnsActiveTemplates()
    {
        var create = new CreateScheduleTemplate.Handler(_ctx, Staff(), Clock(), Version());
        await create.Handle(new CreateScheduleTemplate.Command(
            "L1", null, new[] { new CreateScheduleTemplate.Line(1, _shiftMorningId, _cashierRoleId, 1) }),
            CancellationToken.None);

        var handler = new ListScheduleTemplates.Handler(_ctx);
        var result = await handler.Handle(new ListScheduleTemplates.Query(), CancellationToken.None);

        result.IsSuccess.Should().BeTrue();
        result.Value.Should().NotBeEmpty();
    }
```

- [ ] **Step 2: Run to verify failure**

Run: `dotnet test --filter ScheduleTemplateHandlerTests`
Expected: FAIL — `GetScheduleTemplate` / `ListScheduleTemplates` undefined.

- [ ] **Step 3: Write `GetScheduleTemplate`**

Query by id, `.Include(x => x.Lines)`, return `Result.Failure(ScheduleTemplateErrors.NotFound)` when missing. `Response` includes `Lines` (own nested `LineResponse`).

```csharp
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Domain.Common;
using Rpom.Domain.Scheduling;

namespace Rpom.Application.ScheduleTemplates.GetScheduleTemplate;

public static class GetScheduleTemplate
{
    public sealed record Query(int Id) : IQuery<Response>;

    public sealed record Response(
        int Id, string Name, string? Description, bool IsActive,
        IReadOnlyList<LineResponse> Lines, DateTime CreatedAt, DateTime UpdatedAt);

    public sealed record LineResponse(int Id, byte DayOfWeek, int ShiftId, int RoleId, int RequiredCount);

    internal sealed class Handler(IDbContext dbContext) : IQueryHandler<Query, Response>
    {
        public async Task<Result<Response>> Handle(Query request, CancellationToken ct)
        {
            ScheduleTemplate? e = await dbContext.ScheduleTemplates
                .Include(x => x.Lines)
                .FirstOrDefaultAsync(x => x.Id == request.Id, ct);
            if (e is null)
            {
                return Result.Failure<Response>(ScheduleTemplateErrors.NotFound);
            }

            return Result.Success(new Response(
                e.Id, e.Name, e.Description, e.IsActive,
                e.Lines.Select(l => new LineResponse(l.Id, l.DayOfWeek, l.ShiftId, l.RoleId, l.RequiredCount)).ToList(),
                e.CreatedAt, e.UpdatedAt));
        }
    }
}
```

- [ ] **Step 4: Write `ListScheduleTemplates`**

List summary rows (no lines), active only, ordered by `Name`. Own `Response` record with a `LineCount`.

```csharp
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Domain.Common;

namespace Rpom.Application.ScheduleTemplates.ListScheduleTemplates;

public static class ListScheduleTemplates
{
    public sealed record Query : IQuery<IReadOnlyList<Response>>;

    public sealed record Response(int Id, string Name, string? Description, bool IsActive, int LineCount);

    internal sealed class Handler(IDbContext dbContext) : IQueryHandler<Query, IReadOnlyList<Response>>
    {
        public async Task<Result<IReadOnlyList<Response>>> Handle(Query request, CancellationToken ct)
        {
            List<Response> rows = await dbContext.ScheduleTemplates
                .Where(x => x.IsActive)
                .OrderBy(x => x.Name)
                .Select(x => new Response(x.Id, x.Name, x.Description, x.IsActive, x.Lines.Count))
                .ToListAsync(ct);

            return Result.Success<IReadOnlyList<Response>>(rows);
        }
    }
}
```

- [ ] **Step 5: Run the tests to verify they pass**

Run: `dotnet test --filter ScheduleTemplateHandlerTests`
Expected: PASS.

- [ ] **Step 6: Write the two endpoints**

- `GET api/schedule-templates` → `ListScheduleTemplates.Query`, `.RequireAuthorization(Permissions.ScheduleView)`, `.WithTags("ScheduleTemplates")`, `result.MatchOk()`.
- `GET api/schedule-templates/{id:int}` → `GetScheduleTemplate.Query(id)`, `.RequireAuthorization(Permissions.ScheduleView)`, `.WithTags("ScheduleTemplates")`, `result.MatchOk()`.

- [ ] **Step 7: Build + commit**

Run: `dotnet build` (expected: succeeds), then:
```bash
git add src/Rpom.Application/ScheduleTemplates/ListScheduleTemplates/ src/Rpom.Application/ScheduleTemplates/GetScheduleTemplate/ src/Rpom.Api/Endpoints/Erp/ScheduleTemplates/ tests/Rpom.Application.Tests/Scheduling/ScheduleTemplateHandlerTests.cs
git commit -m "feat(scheduling): list + get schedule templates"
```

---

## Task 9: DeleteScheduleTemplate (soft delete + auto-template guard)

**Files:**
- Create: `src/Rpom.Application/ScheduleTemplates/DeleteScheduleTemplate/DeleteScheduleTemplate.cs`
- Create: `src/Rpom.Api/Endpoints/Erp/ScheduleTemplates/DeleteScheduleTemplateEndpoint.cs`
- Test: `tests/Rpom.Application.Tests/Scheduling/ScheduleTemplateHandlerTests.cs`

- [ ] **Step 1: Write the failing tests**

The guard uses `IConfigValueService` to read `schedule.auto_generate_template_id`. Add an NSubstitute helper + two tests:

```csharp
    private static IConfigValueService Config(string? autoTemplateId)
    {
        var c = Substitute.For<IConfigValueService>();
        c.GetAsync(ConfigCodes.ScheduleAutoGenerateTemplateId, Arg.Any<CancellationToken>())
            .Returns(autoTemplateId);
        return c;
    }

    [Fact]
    public async Task Delete_SoftDeactivatesTemplate()
    {
        var create = new CreateScheduleTemplate.Handler(_ctx, Staff(), Clock(), Version());
        var created = await create.Handle(new CreateScheduleTemplate.Command(
            "D", null, new[] { new CreateScheduleTemplate.Line(1, _shiftMorningId, _cashierRoleId, 1) }),
            CancellationToken.None);
        int id = created.Value.Id;

        var del = new DeleteScheduleTemplate.Handler(_ctx, Staff(), Clock(), Version(), Config(null));
        var result = await del.Handle(new DeleteScheduleTemplate.Command(id), CancellationToken.None);

        result.IsSuccess.Should().BeTrue();
        (await _ctx.ScheduleTemplates.FirstAsync(x => x.Id == id)).IsActive.Should().BeFalse();
    }

    [Fact]
    public async Task Delete_AutoTemplate_Fails()
    {
        var create = new CreateScheduleTemplate.Handler(_ctx, Staff(), Clock(), Version());
        var created = await create.Handle(new CreateScheduleTemplate.Command(
            "Auto", null, new[] { new CreateScheduleTemplate.Line(1, _shiftMorningId, _cashierRoleId, 1) }),
            CancellationToken.None);
        int id = created.Value.Id;

        var del = new DeleteScheduleTemplate.Handler(_ctx, Staff(), Clock(), Version(), Config(id.ToString()));
        var result = await del.Handle(new DeleteScheduleTemplate.Command(id), CancellationToken.None);

        result.IsFailure.Should().BeTrue();
        result.Error.Code.Should().Be("ScheduleTemplate.IsAutoTemplate");
    }
```

Add the needed usings to the test file: `Rpom.Application.Abstraction.Configuration;`, `Rpom.Application.Configuration;`, `Rpom.Application.ScheduleTemplates.DeleteScheduleTemplate;`, `Rpom.Application.ScheduleTemplates.GetScheduleTemplate;`, `Rpom.Application.ScheduleTemplates.ListScheduleTemplates;`, `Rpom.Application.ScheduleTemplates.UpdateScheduleTemplate;`.

- [ ] **Step 2: Run to verify failure**

Run: `dotnet test --filter ScheduleTemplateHandlerTests`
Expected: FAIL — `DeleteScheduleTemplate` undefined.

- [ ] **Step 3: Write `DeleteScheduleTemplate`**

```csharp
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Configuration;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Application.Abstraction.User;
using Rpom.Application.Abstraction.Versioning;
using Rpom.Application.Configuration;
using Rpom.Domain.Access;
using Rpom.Domain.Audit;
using Rpom.Domain.Common;
using Rpom.Domain.Scheduling;

namespace Rpom.Application.ScheduleTemplates.DeleteScheduleTemplate;

public static class DeleteScheduleTemplate
{
    public sealed record Command(int Id) : ICommand;

    internal sealed class Handler(
        IDbContext dbContext,
        ICurrentStaff currentStaff,
        IDateTimeProvider clock,
        IVersionService versionService,
        IConfigValueService config) : ICommandHandler<Command>
    {
        public async Task<Result> Handle(Command request, CancellationToken ct)
        {
            ScheduleTemplate? entity = await dbContext.ScheduleTemplates
                .FirstOrDefaultAsync(x => x.Id == request.Id, ct);
            if (entity is null)
            {
                return Result.Failure(ScheduleTemplateErrors.NotFound);
            }

            // Cannot delete the template currently wired to auto-generation (spec §6).
            string? autoId = await config.GetAsync(ConfigCodes.ScheduleAutoGenerateTemplateId, ct);
            if (int.TryParse(autoId, out int autoTemplateId) && autoTemplateId == entity.Id)
            {
                return Result.Failure(ScheduleTemplateErrors.IsAutoTemplate);
            }

            int staffId = currentStaff.StaffAccountId;
            DateTime now = clock.UtcNow;

            entity.IsActive = false;
            entity.UpdatedAt = now;

            StaffAccount staff = await dbContext.StaffAccounts.FirstAsync(x => x.Id == staffId, ct);
            dbContext.AuditLogs.Add(new AuditLog
            {
                EntityType = nameof(ScheduleTemplate),
                EntityId = entity.Id,
                Action = "DELETE",
                ActorStaffAccountId = staffId,
                ActorFullName = staff.FullName,
                Timestamp = now,
                Summary = $"Schedule template deactivated: {entity.Name}"
            });
            await dbContext.SaveChangesAsync(ct);
            await versionService.BumpAsync(VersionScopes.Schedule, $"ScheduleTemplate.Delete(id={entity.Id})", ct);

            return Result.Success();
        }
    }
}
```

> Confirm the non-generic `ICommand` + `ICommandHandler<Command>` (no response) shapes exist — check `src/Rpom.Application/Abstraction/Messaging/` and an existing delete handler like `src/Rpom.Application/Shifts/DeleteShift/DeleteShift.cs`. Match its exact interface + `Result` (non-generic) usage.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `dotnet test --filter ScheduleTemplateHandlerTests`
Expected: PASS (all tests).

- [ ] **Step 5: Write the endpoint**

`DELETE api/schedule-templates/{id:int}` → `DeleteScheduleTemplate.Command(id)`, `.RequireAuthorization(Permissions.ScheduleTemplateManage)`, `.WithTags("ScheduleTemplates")`, `result.MatchNoContent()`. Mirror `src/Rpom.Api/Endpoints/Erp/Shifts/DeleteShiftEndpoint.cs`.

- [ ] **Step 6: Full test run + build**

Run: `dotnet build` then `dotnet test`
Expected: build succeeds; all tests pass (new `ScheduleTemplateHandlerTests` green, nothing else broken).

- [ ] **Step 7: Commit**

```bash
git add src/Rpom.Application/ScheduleTemplates/DeleteScheduleTemplate/ src/Rpom.Api/Endpoints/Erp/ScheduleTemplates/DeleteScheduleTemplateEndpoint.cs tests/Rpom.Application.Tests/Scheduling/ScheduleTemplateHandlerTests.cs
git commit -m "feat(scheduling): delete (soft) schedule template + auto-template guard"
```

---

## Task 10: Documentation

**Files:**
- Create/Modify: `docs/07-features/` scheduling feature doc (per Rpom-backend CLAUDE.md §21.1 — every change updates the knowledge base).

- [ ] **Step 1: Write the feature doc**

Create `docs/07-features/15-staff-scheduling.md` (or the next free number) documenting what P1 shipped: the two tables, the 5 endpoints (paths, permissions, request/response shapes), the 6 permissions, the 10 config keys with defaults, and the `SCHEDULE` version scope. Cite `file:line` for each. Mark P2–P5 sections as "planned".

- [ ] **Step 2: Update `CHANGES.md`**

Add a short changelog entry: "Staff scheduling P1 — schedule templates, permissions, config, SCHEDULE scope."

- [ ] **Step 3: Commit**

```bash
git add docs/07-features/ CHANGES.md
git commit -m "docs(scheduling): document P1 schedule template foundation"
```

---

## Self-Review (completed)

**Spec coverage (§ of `2026-07-13-staff-scheduling-design.md`):**
- §2.1 ScheduleTemplate → Task 4/5 ✅
- §2.2 ScheduleTemplateLine + unique (template,weekday,shift,role) → Task 4/5 ✅
- §6 config catalog (10 keys) + "cannot delete auto template" → Task 3 + Task 9 guard ✅
- §10 permissions (6 codes) → Task 2 ✅
- Naming/version-scope conventions → Task 1 ✅
- §2.3–2.5 (Schedule, Assignment, Swap), §4 algorithm, §5 lifecycle, §7 jobs, §8 email → **P2–P5** (out of scope for P1, by design).

**Placeholder scan:** endpoints in Tasks 7/8/9 are described as "mirror <file>" rather than repeating full code — the mirrored file is cited exactly and the full Create endpoint is shown in Task 6; acceptable since the pattern is identical and short. No TBD/TODO/"add validation" left.

**Type consistency:** `Line(byte DayOfWeek, int ShiftId, int RoleId, int RequiredCount)` identical in Create/Update commands + endpoints; `ScheduleTemplateErrors` codes (`NotFound`, `DuplicateLine`, `InvalidShift`, `InvalidRole`, `IsAutoTemplate`) match the strings asserted in tests; `VersionScopes.Schedule`, `Permissions.ScheduleTemplateManage/ScheduleView`, `ConfigCodes.ScheduleAutoGenerateTemplateId` used consistently across tasks.

---

## Next Plans (to be written)

- **P2** — `Schedule` + `ScheduleAssignment` entities, greedy generator service, manual create/edit/publish/scrap, staff view. (Consumes P1 config keys + SCHEDULE scope.)
- **P3** — Email/SMTP service via domain-event → Outbox; `SchedulePublished` email.
- **P4** — Quartz `AutoGenerateJob` + `AutoPublishJob` in `Rpom.Worker`.
- **P5** — `ShiftSwapRequest` + create/cancel/approve/reject + `SwapMaintenanceJob` (escalate/expire) + emails.
