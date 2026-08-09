# Staff Scheduling — P4 Automation (Quartz) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans. Steps use `- [ ]`. **Prerequisites: P1 + P2 + P3 merged.**

**Goal:** Make next-week scheduling hands-off: auto-generate next week's draft from the configured template (skip if one already exists) and auto-publish that draft if it is still a draft past the configured deadline.

**Architecture:** Two thin Quartz `IJob`s in Infrastructure fire on a **fixed short interval** and each just `sender.Send(...)` a MediatR command. The command reads the configured weekly moment (`"MON 00:00"` / `"SAT 18:00"`) and decides whether to act — so timing lives in DB config, not in a startup cron (Quartz uses an in-memory store here, `DependencyInjection.cs:137`). Both commands are idempotent (skip if the week already has a live schedule / is no longer a draft), so re-firing is safe. The draft-building logic from P2's `GenerateSchedule` is extracted into a shared `ScheduleDraftService` (DRY) used by both manual and auto generation.

**Tech Stack:** Quartz.NET (existing), MediatR, EF Core, xUnit + NSubstitute + Testcontainers.

**Spec:** `docs/06-design-history/specs/2026-07-13-staff-scheduling-design.md` §6, §7.

**Verified source patterns:**
- Cron job: `MarkLateOrderItemsJob.cs` (`IJob` → `sender.Send(command)`, `[DisallowConcurrentExecution]`) + `ConfigureMarkLateOrderItemsJob.cs` (`IConfigureOptions<QuartzOptions>`, `AddJob` + `AddTrigger().WithSimpleSchedule(...)`).
- Registration: `services.ConfigureOptions<ConfigureXJob>()` in `DependencyInjection.cs:115-117`.

---

## File Structure

**Create — Application:**
- `src/Rpom.Application/Scheduling/ScheduleDraftService.cs` — shared "build draft assignments from template+week" (extracted from P2).
- `src/Rpom.Application/Scheduling/WeeklyMoment.cs` — parse `"DOW HH:mm"` + compute the moment within a week.
- `src/Rpom.Application/Schedules/AutoGenerateSchedule/AutoGenerateSchedule.cs`
- `src/Rpom.Application/Schedules/AutoPublishSchedule/AutoPublishSchedule.cs`

**Create — Infrastructure:**
- `src/Rpom.Infrastructure/Scheduling/AutoGenerateScheduleJob.cs` + `ConfigureAutoGenerateScheduleJob.cs`
- `src/Rpom.Infrastructure/Scheduling/AutoPublishScheduleJob.cs` + `ConfigureAutoPublishScheduleJob.cs`

**Modify:**
- `src/Rpom.Application/Schedules/GenerateSchedule/GenerateSchedule.cs` — call `ScheduleDraftService` (refactor).
- `src/Rpom.Infrastructure/DependencyInjection.cs` — `ConfigureOptions<>` for the two jobs + register `ScheduleDraftService`.

---

## Task 1: `WeeklyMoment` helper

- [ ] **Step 1: Write the failing test**

`tests/Rpom.Application.Tests/Scheduling/WeeklyMomentTests.cs`:

```csharp
using FluentAssertions;
using Rpom.Application.Scheduling;

namespace Rpom.Application.Tests.Scheduling;

public sealed class WeeklyMomentTests
{
    [Fact]
    public void Parse_MonMidnight()
    {
        var m = WeeklyMoment.Parse("MON 00:00");
        m.DayOfWeek.Should().Be(DayOfWeek.Monday);
        m.TimeOfDay.Should().Be(new TimeOnly(0, 0));
    }

    [Fact]
    public void MomentInWeekOf_ReturnsCorrectDateTime()
    {
        // Week of Mon 2026-07-20; "SAT 18:00" → 2026-07-25 18:00.
        var m = WeeklyMoment.Parse("SAT 18:00");
        DateTime moment = m.MomentInWeekOf(new DateOnly(2026, 7, 20));
        moment.Should().Be(new DateTime(2026, 7, 25, 18, 0, 0));
    }

    [Fact]
    public void Parse_Invalid_Throws()
    {
        Action act = () => WeeklyMoment.Parse("garbage");
        act.Should().Throw<FormatException>();
    }
}
```

- [ ] **Step 2: Run to verify failure** — `dotnet test --filter WeeklyMomentTests` → FAIL.

- [ ] **Step 3: Implement**

```csharp
using System.Globalization;

namespace Rpom.Application.Scheduling;

/// <summary>A recurring weekly moment expressed as "DOW HH:mm" (e.g. "MON 00:00", "SAT 18:00").</summary>
public sealed record WeeklyMoment(DayOfWeek DayOfWeek, TimeOnly TimeOfDay)
{
    private static readonly Dictionary<string, DayOfWeek> Days = new(StringComparer.OrdinalIgnoreCase)
    {
        ["MON"] = DayOfWeek.Monday, ["TUE"] = DayOfWeek.Tuesday, ["WED"] = DayOfWeek.Wednesday,
        ["THU"] = DayOfWeek.Thursday, ["FRI"] = DayOfWeek.Friday, ["SAT"] = DayOfWeek.Saturday,
        ["SUN"] = DayOfWeek.Sunday
    };

    public static WeeklyMoment Parse(string value)
    {
        string[] parts = (value ?? "").Trim().Split(' ', StringSplitOptions.RemoveEmptyEntries);
        if (parts.Length != 2
            || !Days.TryGetValue(parts[0], out DayOfWeek dow)
            || !TimeOnly.TryParse(parts[1], CultureInfo.InvariantCulture, out TimeOnly time))
        {
            throw new FormatException($"Invalid weekly moment: '{value}'. Expected 'DOW HH:mm'.");
        }

        return new WeeklyMoment(dow, time);
    }

    /// <summary>The concrete DateTime of this moment within the Mon–Sun week starting <paramref name="monday" />.</summary>
    public DateTime MomentInWeekOf(DateOnly monday)
    {
        int offset = ((int)DayOfWeek + 6) % 7; // Mon->0 … Sun->6
        DateOnly date = monday.AddDays(offset);
        return date.ToDateTime(TimeOfDay);
    }
}
```

- [ ] **Step 4: Run the test** → PASS. **Commit** `feat(scheduling): WeeklyMoment parser`.

---

## Task 2: Extract `ScheduleDraftService` (DRY refactor of P2)

- [ ] **Step 1: Create `ScheduleDraftService.cs`**

Move the "load template lines + shifts + eligible staff + policy → run generator → materialize `ScheduleAssignment` list" logic out of `GenerateSchedule.Handler` (P2 Task 4 `BuildAndRunGeneratorAsync`) into a reusable service. Interface `IScheduleDraftService` in `Rpom.Application/Abstraction/Scheduling/`, impl here.

```csharp
// src/Rpom.Application/Abstraction/Scheduling/IScheduleDraftService.cs
using Rpom.Domain.Scheduling;

namespace Rpom.Application.Abstraction.Scheduling;

public interface IScheduleDraftService
{
    /// <summary>Runs the greedy generator for a week+template and returns materialized (unsaved) assignments.
    /// Returns null when the template is missing/inactive.</summary>
    Task<IReadOnlyList<ScheduleAssignment>?> BuildAssignmentsAsync(int templateId, DateOnly weekStartDate, DateTime now, CancellationToken ct);
}
```

```csharp
// src/Rpom.Application/Scheduling/ScheduleDraftService.cs
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Configuration;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Scheduling;
using Rpom.Application.Configuration;
using Rpom.Application.Scheduling.Generation;
using Rpom.Domain.Scheduling;

namespace Rpom.Application.Scheduling;

internal sealed class ScheduleDraftService(IDbContext db, IConfigValueService config) : IScheduleDraftService
{
    public async Task<IReadOnlyList<ScheduleAssignment>?> BuildAssignmentsAsync(
        int templateId, DateOnly weekStartDate, DateTime now, CancellationToken ct)
    {
        ScheduleTemplate? template = await db.ScheduleTemplates
            .Include(t => t.Lines)
            .FirstOrDefaultAsync(t => t.Id == templateId && t.IsActive, ct);
        if (template is null)
        {
            return null;
        }

        var requirements = template.Lines
            .Select(l => new ScheduleGenerator.SlotRequirement(l.DayOfWeek, l.ShiftId, l.RoleId, l.RequiredCount))
            .ToList();

        var shiftIds = requirements.Select(r => r.ShiftId).Distinct().ToList();
        var shifts = await db.Shifts.Where(s => shiftIds.Contains(s.Id))
            .ToDictionaryAsync(s => s.Id, s => new ScheduleGenerator.ShiftInfo(s.BeginTime, s.EndTime, s.IsNextDay), ct);

        var roleIds = requirements.Select(r => r.RoleId).Distinct().ToList();
        var staff = await db.StaffAccounts
            .Where(s => roleIds.Contains(s.RoleId) && s.IsActive && !s.IsLocked)
            .Select(s => new ScheduleGenerator.EligibleStaff(s.Id, s.RoleId))
            .ToListAsync(ct);

        var policy = new ScheduleGenerator.GenerationPolicy(
            await config.GetIntAsync(ConfigCodes.ScheduleMaxShiftsPerDay, 1, ct),
            await config.GetIntAsync(ConfigCodes.ScheduleMaxHoursPerWeek, 48, ct),
            await config.GetIntAsync(ConfigCodes.ScheduleMaxConsecutiveWorkDays, 6, ct),
            await config.GetIntAsync(ConfigCodes.ScheduleMinRestHoursBetweenShifts, 12, ct));

        IReadOnlyList<ScheduleGenerator.GeneratedSlot> slots = ScheduleGenerator.Generate(
            new ScheduleGenerator.Input(weekStartDate, requirements, staff, shifts, policy));

        return slots.Select(s => new ScheduleAssignment
        {
            WorkDate = s.WorkDate, ShiftId = s.ShiftId, RoleId = s.RoleId,
            StaffAccountId = s.StaffAccountId, CreatedAt = now, UpdatedAt = now
        }).ToList();
    }
}
```

- [ ] **Step 2: Register in DI** — `services.AddScoped<IScheduleDraftService, ScheduleDraftService>();` in `Rpom.Application/DependencyInjection.cs` (Application-layer services are registered there; confirm and match).

- [ ] **Step 3: Refactor `GenerateSchedule.Handler`** to inject `IScheduleDraftService` and replace its `BuildAndRunGeneratorAsync` call with `await draftService.BuildAssignmentsAsync(template.Id, week, now, ct)`; the template-existence check stays (it already validated the template earlier). Keep behavior identical.

- [ ] **Step 4: Run P2 tests** — `dotnet test --filter ScheduleLifecycleHandlerTests` → still PASS (behavior unchanged).

- [ ] **Step 5: Commit** `refactor(scheduling): extract ScheduleDraftService for reuse`.

---

## Task 3: `AutoGenerateSchedule` command

- [ ] **Step 1: Failing tests**

```csharp
// in a new ScheduleAutomationHandlerTests (Testcontainers; seed auto template + staff)
[Fact]
public async Task AutoGenerate_BeforeRunAtMoment_Skips()
{
    // clock = Monday 00:00 but run-at "TUE 00:00" (future) → skip
    var handler = new AutoGenerateSchedule.Handler(_ctx, ClockAt(_monday0000), Version(), Draft(), ConfigAuto(templateId: _templateId, runAt: "TUE 00:00"));
    var result = await handler.Handle(new AutoGenerateSchedule.Command(), CancellationToken.None);
    result.IsSuccess.Should().BeTrue();
    result.Value.Generated.Should().BeFalse();
    (await _ctx.Schedules.CountAsync()).Should().Be(0);
}

[Fact]
public async Task AutoGenerate_PastRunAt_NoExisting_CreatesAutoDraftForNextWeek()
{
    var handler = new AutoGenerateSchedule.Handler(_ctx, ClockAt(_monday0900), Version(), Draft(), ConfigAuto(_templateId, "MON 00:00"));
    var result = await handler.Handle(new AutoGenerateSchedule.Command(), CancellationToken.None);
    result.Value.Generated.Should().BeTrue();
    var s = await _ctx.Schedules.SingleAsync();
    s.GenerationType.Should().Be("AUTO");
    s.Status.Should().Be("DRAFT");
}

[Fact]
public async Task AutoGenerate_WhenLiveScheduleExists_Skips()
{
    // pre-insert a manual draft for next week
    // ... seed ...
    var handler = new AutoGenerateSchedule.Handler(_ctx, ClockAt(_monday0900), Version(), Draft(), ConfigAuto(_templateId, "MON 00:00"));
    var result = await handler.Handle(new AutoGenerateSchedule.Command(), CancellationToken.None);
    result.Value.Generated.Should().BeFalse();
    (await _ctx.Schedules.CountAsync(s => s.Status != "DELETED")).Should().Be(1);
}

[Fact]
public async Task AutoGenerate_NoAutoTemplateConfigured_Skips()
{
    var handler = new AutoGenerateSchedule.Handler(_ctx, ClockAt(_monday0900), Version(), Draft(), ConfigAuto(null, "MON 00:00"));
    var result = await handler.Handle(new AutoGenerateSchedule.Command(), CancellationToken.None);
    result.Value.Generated.Should().BeFalse();
}
```

`ConfigAuto(int? templateId, string runAt)` stubs `IConfigValueService.GetAsync` for `ScheduleAutoGenerateTemplateId` (→ templateId?.ToString() ?? "") and `ScheduleAutoGenerateRunAt` (→ runAt), plus C1–C4 defaults. `Draft()` returns the real `ScheduleDraftService` over `_ctx`. `ClockAt(dt)` stubs `IDateTimeProvider.UtcNow`.

- [ ] **Step 2: Run to verify failure** → FAIL.

- [ ] **Step 3: Implement `AutoGenerateSchedule`**

```csharp
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Configuration;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Application.Abstraction.Scheduling;
using Rpom.Application.Abstraction.Versioning;
using Rpom.Application.Configuration;
using Rpom.Application.Scheduling;
using Rpom.Domain.Common;
using Rpom.Domain.Scheduling;

namespace Rpom.Application.Schedules.AutoGenerateSchedule;

public static class AutoGenerateSchedule
{
    public sealed record Command : ICommand<Response>;
    public sealed record Response(bool Generated, int? ScheduleId, string Reason);

    internal sealed class Handler(
        IDbContext db,
        IDateTimeProvider clock,
        IVersionService versionService,
        IScheduleDraftService draftService,
        IConfigValueService config) : ICommandHandler<Command, Response>
    {
        public async Task<Result<Response>> Handle(Command request, CancellationToken ct)
        {
            string? autoIdRaw = await config.GetAsync(ConfigCodes.ScheduleAutoGenerateTemplateId, ct);
            if (!int.TryParse(autoIdRaw, out int templateId) || templateId <= 0)
            {
                return Result.Success(new Response(false, null, "No auto template configured"));
            }

            DateTime now = clock.UtcNow;
            DateOnly today = DateOnly.FromDateTime(now);
            DateOnly thisMonday = ScheduleWeek.MondayOf(today);
            DateOnly nextMonday = thisMonday.AddDays(7);

            WeeklyMoment runAt = WeeklyMoment.Parse(
                await config.GetStringAsync(ConfigCodes.ScheduleAutoGenerateRunAt, "MON 00:00", ct));
            if (now < runAt.MomentInWeekOf(thisMonday))
            {
                return Result.Success(new Response(false, null, "Before run-at moment"));
            }

            bool exists = await db.Schedules
                .AnyAsync(s => s.WeekStartDate == nextMonday && s.Status != ScheduleStatus.Deleted, ct);
            if (exists)
            {
                return Result.Success(new Response(false, null, "Next week already has a schedule"));
            }

            IReadOnlyList<ScheduleAssignment>? assignments =
                await draftService.BuildAssignmentsAsync(templateId, nextMonday, now, ct);
            if (assignments is null)
            {
                return Result.Success(new Response(false, null, "Auto template missing/inactive"));
            }

            var schedule = new Schedule
            {
                WeekStartDate = nextMonday,
                Status = ScheduleStatus.Draft,
                SourceTemplateId = templateId,
                GenerationType = ScheduleGenerationType.Auto,
                CreatedAt = now,
                UpdatedAt = now,
                Assignments = assignments.ToList()
            };
            db.Schedules.Add(schedule);

            try
            {
                await db.SaveChangesAsync(ct);
            }
            catch (DbUpdateException)
            {
                // Race with a concurrent manual create — filtered unique index caught it. Treat as skip.
                return Result.Success(new Response(false, null, "Concurrent create — skipped"));
            }

            await versionService.BumpAsync(VersionScopes.Schedule, $"Schedule.AutoGenerate(id={schedule.Id})", ct);
            return Result.Success(new Response(true, schedule.Id, "Generated"));
        }
    }
}
```

> No `ICurrentStaff` here — system-initiated. If an AuditLog is desired, use a system sentinel actor id; check whether other jobs (e.g. `MarkLateOrderItems`) write AuditLog without a staff actor and mirror. Otherwise skip AuditLog for auto-generation.

- [ ] **Step 4: Run tests** → PASS. **Commit** `feat(scheduling): auto-generate next-week draft command`.

---

## Task 4: `AutoPublishSchedule` command

- [ ] **Step 1: Failing tests** — (a) before deadline → skip; (b) past deadline with next-week draft → publishes (status PUBLISHED); (c) past deadline but already published → skip; (d) no next-week schedule → skip.

- [ ] **Step 2: Run to verify failure** → FAIL.

- [ ] **Step 3: Implement `AutoPublishSchedule`**

Mirror `AutoGenerateSchedule` structure. Read `ScheduleAutoPublishDeadline` (`"SAT 18:00"`); if `now < deadline.MomentInWeekOf(thisMonday)` → skip. Load next-week schedule (`WeekStartDate == nextMonday && Status != DELETED`). If none or not `DRAFT` → skip. Else set `Status = PUBLISHED`, `PublishedAt = now`, `UpdatedAt = now`, `schedule.Raise(new SchedulePublishedDomainEvent(schedule.Id))` (P3 email handler consumes → emails staff), `SaveChangesAsync`, bump `SCHEDULE`. `Response(Published, ScheduleId, Reason)`.

- [ ] **Step 4: Run tests** → PASS. **Commit** `feat(scheduling): auto-publish next-week draft past deadline`.

---

## Task 5: Quartz jobs + registration

- [ ] **Step 1: `AutoGenerateScheduleJob` + config**

```csharp
// src/Rpom.Infrastructure/Scheduling/AutoGenerateScheduleJob.cs
using MediatR;
using Microsoft.Extensions.Logging;
using Quartz;
using Rpom.Application.Schedules.AutoGenerateSchedule;

namespace Rpom.Infrastructure.Scheduling;

[DisallowConcurrentExecution]
internal sealed class AutoGenerateScheduleJob(ISender sender, ILogger<AutoGenerateScheduleJob> logger) : IJob
{
    public async Task Execute(IJobExecutionContext context)
    {
        var result = await sender.Send(new AutoGenerateSchedule.Command(), context.CancellationToken);
        if (result.IsSuccess)
            logger.LogInformation("AutoGenerate: generated={Gen} reason={Reason}", result.Value.Generated, result.Value.Reason);
        else
            logger.LogWarning("AutoGenerate failed: {Error}", result.Error.Code);
    }
}
```

```csharp
// src/Rpom.Infrastructure/Scheduling/ConfigureAutoGenerateScheduleJob.cs
using Microsoft.Extensions.Options;
using Quartz;

namespace Rpom.Infrastructure.Scheduling;

/// <summary>Runs the auto-generate check every 15 minutes; the command decides whether it's time.</summary>
internal sealed class ConfigureAutoGenerateScheduleJob : IConfigureOptions<QuartzOptions>
{
    public void Configure(QuartzOptions options)
    {
        string jobName = typeof(AutoGenerateScheduleJob).FullName!;
        options
            .AddJob<AutoGenerateScheduleJob>(c => c.WithIdentity(jobName))
            .AddTrigger(c => c.ForJob(jobName)
                .WithSimpleSchedule(s => s.WithIntervalInMinutes(15).RepeatForever()));
    }
}
```

- [ ] **Step 2: `AutoPublishScheduleJob` + config** — identical shape, sending `AutoPublishSchedule.Command()`, logging `Published`/`Reason`, 15-minute interval.

- [ ] **Step 3: Register** in `DependencyInjection.cs` next to the other `ConfigureOptions`:

```csharp
        services.ConfigureOptions<Scheduling.ConfigureAutoGenerateScheduleJob>();
        services.ConfigureOptions<Scheduling.ConfigureAutoPublishScheduleJob>();
```

- [ ] **Step 4: Build** — `dotnet build` (expected: succeeds). **Commit** `feat(scheduling): Quartz auto-generate + auto-publish jobs`.

---

## Task 6: Documentation

- [ ] Update `docs/07-features/15-staff-scheduling.md` (automation: run-at/deadline config semantics, skip rules, 15-min job cadence), `CHANGES.md`, commit `docs(scheduling): document P4 automation`.

---

## Self-Review (completed)

**Spec coverage (§6/§7):** always-on auto (no toggle; driven by `auto_generate_template_id`) ✅ · auto only next week + skip-if-exists ✅ (Task 3) · auto-publish next-week draft past deadline ✅ (Task 4) · timing via `run_at`/`deadline` config, checked in-command ✅ (Task 1/3/4) · idempotent re-firing ✅ · Quartz job pattern matches `MarkLateOrderItemsJob` ✅.

**Placeholder scan:** Task 4 step 3 + Task 5 step 2 mirror fully-shown siblings (Task 3 / Task 5 step 1) — concrete, no undefined refs.

**Type consistency:** `AutoGenerateSchedule.Response(Generated, ScheduleId, Reason)` / `AutoPublishSchedule.Response(Published, ScheduleId, Reason)` used in jobs + tests. `WeeklyMoment.Parse/MomentInWeekOf` consistent. `IScheduleDraftService.BuildAssignmentsAsync` signature identical in P2 refactor (Task 2) + P4 (Task 3). `ScheduleGenerationType.Auto` = "AUTO".

**Risk flags:** (1) AuditLog for system-initiated actions — decide sentinel actor vs skip (Task 3 note). (2) Quartz in-memory store means jobs restart-safe only because commands are idempotent — acceptable for capstone; the persistent-store TODO in `DependencyInjection.cs` is out of scope.
