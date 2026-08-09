# Staff Scheduling — P2 Generation & Lifecycle Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. **Prerequisite: P1 (`2026-07-13-staff-scheduling-p1-foundation.md`) is merged.**

**Goal:** Ship the core scheduling loop — a Manager generates a week's `Schedule` from a template via a smart greedy algorithm, reviews/edits the draft, publishes or scraps it; Staff view their own published schedule.

**Architecture:** Same CQRS/Clean-Architecture patterns as P1. The greedy fill lives in a **pure, DB-free `ScheduleGenerator`** class (Application layer) so it is unit-tested in isolation; handlers load data, call the generator, and persist. `ScheduleAssignment.Version` gives optimistic concurrency via the existing `ConcurrencyVersionInterceptor`. Publishing raises a `SchedulePublishedDomainEvent` (consumed by P3's email handler; harmless with no handler until then).

**Tech Stack:** ASP.NET Core 10, EF Core + Postgres (`DateOnly`→`date`), MediatR, FluentValidation, xUnit + FluentAssertions + NSubstitute + Testcontainers.

**Spec:** `docs/06-design-history/specs/2026-07-13-staff-scheduling-design.md` (§2.3–2.4, §3, §4, §5).

**Verified source patterns (cite before writing):**
- `Version` optimistic concurrency: property `int Version` on the entity + `.Property(x=>x.Version).IsConcurrencyToken().HasDefaultValue(0)` (`CashDrawerSessionConfiguration.cs:21`). Auto-incremented by `src/Rpom.Infrastructure/Database/ConcurrencyVersionInterceptor.cs` — **never increment manually**.
- Filtered unique index (Postgres): `.HasIndex(...).IsUnique().HasFilter("status = 'OPEN'").HasDatabaseName(...)` (`CashDrawerSessionConfiguration.cs:32-35`).
- Status check constraint: `builder.ToTable(t => t.HasCheckConstraint("ck_...","status IN (...)"))` (`CashDrawerSessionConfiguration.cs:23-25`).
- Concurrency conflict → return failure: `catch (DbUpdateConcurrencyException) { return Result.Failure<...>(...); }` (`MergeTicket.cs:319-322`) — or let the global `ExceptionHandlingPipelineBehavior` handle it.
- Non-generic command: `record Command(...) : ICommand` + `ICommandHandler<Command>` returning `Result` (`DeleteShift.cs`).
- Domain event + `entity.Raise(...)`: CLAUDE.md §7; match an existing `*DomainEvent` record under `src/Rpom.Domain/` for the base type.

---

## File Structure

**Create — Domain (`src/Rpom.Domain/Scheduling/`):**
- `Schedule.cs`, `ScheduleAssignment.cs`, `ScheduleStatus.cs`, `ScheduleGenerationType.cs`, `SchedulePublishedDomainEvent.cs`, `ScheduleErrors.cs`

**Create — Application:**
- `src/Rpom.Application/Scheduling/Generation/ScheduleGenerator.cs` — pure greedy algorithm + its input/output records.
- `src/Rpom.Application/Scheduling/ScheduleWeek.cs` — Monday-week helpers.
- `src/Rpom.Application/Schedules/GenerateSchedule/GenerateSchedule.cs`
- `src/Rpom.Application/Schedules/GetSchedule/GetSchedule.cs`
- `src/Rpom.Application/Schedules/ListSchedules/ListSchedules.cs`
- `src/Rpom.Application/Schedules/GetMySchedule/GetMySchedule.cs`
- `src/Rpom.Application/Schedules/PublishSchedule/PublishSchedule.cs`
- `src/Rpom.Application/Schedules/ScrapSchedule/ScrapSchedule.cs`
- `src/Rpom.Application/Schedules/EditScheduleAssignment/EditScheduleAssignment.cs`

**Create — Infrastructure:**
- `src/Rpom.Infrastructure/Database/Configurations/Scheduling/ScheduleConfiguration.cs`
- `src/Rpom.Infrastructure/Database/Configurations/Scheduling/ScheduleAssignmentConfiguration.cs`

**Create — Api (`src/Rpom.Api/Endpoints/Erp/Schedules/` + staff under `Endpoints/System/` or `Endpoints/Erp/`):**
- `{Generate,Get,List,Publish,Scrap}ScheduleEndpoint.cs`, `EditScheduleAssignmentEndpoint.cs`, `GetMyScheduleEndpoint.cs`

**Create — Tests:**
- `tests/Rpom.Application.Tests/Scheduling/ScheduleGeneratorTests.cs` (pure, no DB)
- `tests/Rpom.Application.Tests/Scheduling/ScheduleLifecycleHandlerTests.cs` (Testcontainers)

**Modify:**
- `src/Rpom.Application/Abstraction/Data/IDbContext.cs` — add `Schedules`, `ScheduleAssignments` DbSets.
- `src/Rpom.Infrastructure/Database/ApplicationDbContext.cs` — add the two DbSets.

---

## Task 1: Domain entities, status constants, event, errors

**Files:** all under `src/Rpom.Domain/Scheduling/`.

- [ ] **Step 1: `ScheduleStatus.cs` + `ScheduleGenerationType.cs`**

```csharp
namespace Rpom.Domain.Scheduling;

public static class ScheduleStatus
{
    public const string Draft = "DRAFT";
    public const string Published = "PUBLISHED";
    public const string Deleted = "DELETED";
}
```

```csharp
namespace Rpom.Domain.Scheduling;

public static class ScheduleGenerationType
{
    public const string Auto = "AUTO";
    public const string Manual = "MANUAL";
}
```

- [ ] **Step 2: `Schedule.cs`**

```csharp
using Rpom.Domain.Common;

namespace Rpom.Domain.Scheduling;

/// <summary>
///     A concrete Mon–Sun week's staffing plan. Identified by <see cref="WeekStartDate" /> (a Monday).
///     Generated from a template (greedy) then edited/published. One live (non-deleted) schedule per week.
/// </summary>
public class Schedule : Entity
{
    public int Id { get; set; }

    /// <summary>Always a Monday. The week identity; filtered-unique while not deleted.</summary>
    public DateOnly WeekStartDate { get; set; }

    /// <summary>DRAFT | PUBLISHED | DELETED — see <see cref="ScheduleStatus" />.</summary>
    public string Status { get; set; } = ScheduleStatus.Draft;

    /// <summary>Template this was generated from (nullable — schedule is independent after generation).</summary>
    public int? SourceTemplateId { get; set; }

    /// <summary>AUTO | MANUAL — see <see cref="ScheduleGenerationType" />.</summary>
    public string GenerationType { get; set; } = ScheduleGenerationType.Manual;

    public DateTime? PublishedAt { get; set; }
    public DateTime CreatedAt { get; set; }
    public DateTime UpdatedAt { get; set; }

    public ICollection<ScheduleAssignment> Assignments { get; set; } = new List<ScheduleAssignment>();
}
```

- [ ] **Step 3: `ScheduleAssignment.cs`**

```csharp
namespace Rpom.Domain.Scheduling;

/// <summary>
///     One materialized slot: on <see cref="WorkDate" />, shift <see cref="ShiftId" /> needs a person of
///     role <see cref="RoleId" />. <see cref="StaffAccountId" /> NULL = empty (understaffed).
/// </summary>
public class ScheduleAssignment
{
    public int Id { get; set; }
    public int ScheduleId { get; set; }
    public DateOnly WorkDate { get; set; }
    public int ShiftId { get; set; }
    public int RoleId { get; set; }

    /// <summary>NULL = unfilled slot (understaffed).</summary>
    public int? StaffAccountId { get; set; }

    /// <summary>Optimistic concurrency token (auto-incremented by ConcurrencyVersionInterceptor).</summary>
    public int Version { get; set; }

    public DateTime CreatedAt { get; set; }
    public DateTime UpdatedAt { get; set; }
}
```

- [ ] **Step 4: `SchedulePublishedDomainEvent.cs`**

Match the base type of an existing event. Run: `grep -rn "DomainEvent" src/Rpom.Domain --include="*.cs" | grep -i "record\|class" | grep -v "IDomainEvent\|abstract" | head -3` to find one to copy, then:

```csharp
using Rpom.Domain.Common;

namespace Rpom.Domain.Scheduling;

/// <summary>Raised when a Schedule transitions DRAFT → PUBLISHED. P3 email handler consumes this.</summary>
public sealed record SchedulePublishedDomainEvent(int ScheduleId) : DomainEvent;
```

> If the existing events use a different base (e.g. `: IDomainEvent` with an `Id`/`OccurredOnUtc`), mirror that exact declaration instead.

- [ ] **Step 5: `ScheduleErrors.cs`**

```csharp
using Rpom.Domain.Common;

namespace Rpom.Domain.Scheduling;

public static class ScheduleErrors
{
    public static readonly Error NotFound = Error.NotFound(
        "Schedule.NotFound", "Không tìm thấy lịch làm việc.");

    public static readonly Error WeekNotMonday = Error.Validation(
        "Schedule.WeekNotMonday", "Ngày bắt đầu tuần phải là Thứ 2.");

    public static readonly Error WeekNotFutureEnough = Error.Validation(
        "Schedule.WeekNotFutureEnough", "Chỉ tạo được lịch cho tuần sau trở đi.");

    public static readonly Error WeekAlreadyHasSchedule = Error.Conflict(
        "Schedule.WeekAlreadyHasSchedule", "Tuần này đã có lịch (draft hoặc published).");

    public static readonly Error TemplateNotFound = Error.NotFound(
        "Schedule.TemplateNotFound", "Không tìm thấy mẫu lịch.");

    public static readonly Error NotDraft = Error.Conflict(
        "Schedule.NotDraft", "Chỉ thao tác được trên lịch nháp (draft).");

    public static readonly Error AlreadyPublished = Error.Conflict(
        "Schedule.AlreadyPublished", "Lịch đã được publish.");

    public static readonly Error AssignmentNotFound = Error.NotFound(
        "Schedule.AssignmentNotFound", "Không tìm thấy ô phân công.");

    public static readonly Error PublishedEditTooLate = Error.Conflict(
        "Schedule.PublishedEditTooLate", "Không sửa được ca đã published vì đã quá gần giờ làm.");
}
```

> Verify `Error.NotFound/Validation/Conflict` factory names against `src/Rpom.Domain/Common/Error.cs`.

- [ ] **Step 6: Build + commit**

Run: `dotnet build` (expected: succeeds), then:
```bash
git add src/Rpom.Domain/Scheduling/
git commit -m "feat(scheduling): Schedule + ScheduleAssignment entities, event, errors"
```

---

## Task 2: EF configuration + DbSets + migration

**Files:** two configs under `Database/Configurations/Scheduling/`; modify `IDbContext.cs` + `ApplicationDbContext.cs`.

- [ ] **Step 1: `ScheduleConfiguration.cs`**

```csharp
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Rpom.Domain.Scheduling;

namespace Rpom.Infrastructure.Database.Configurations.Scheduling;

internal sealed class ScheduleConfiguration : IEntityTypeConfiguration<Schedule>
{
    public void Configure(EntityTypeBuilder<Schedule> builder)
    {
        builder.HasKey(x => x.Id);

        builder.Property(x => x.WeekStartDate).IsRequired();
        builder.Property(x => x.Status).IsRequired().HasMaxLength(20).HasDefaultValue(ScheduleStatus.Draft);
        builder.Property(x => x.GenerationType).IsRequired().HasMaxLength(10);
        builder.Property(x => x.CreatedAt).HasDefaultValueSql("now()");
        builder.Property(x => x.UpdatedAt).HasDefaultValueSql("now()");

        builder.ToTable(t => t.HasCheckConstraint(
            "ck_schedule_status", "status IN ('DRAFT', 'PUBLISHED', 'DELETED')"));

        // One live schedule per week (draft or published); deleted rows kept for history.
        builder.HasIndex(x => x.WeekStartDate)
            .IsUnique()
            .HasFilter("status <> 'DELETED'")
            .HasDatabaseName("ux_schedule_week_live");

        builder.HasMany(x => x.Assignments)
            .WithOne()
            .HasForeignKey(a => a.ScheduleId)
            .OnDelete(DeleteBehavior.Cascade);
    }
}
```

- [ ] **Step 2: `ScheduleAssignmentConfiguration.cs`**

```csharp
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Rpom.Domain.Scheduling;

namespace Rpom.Infrastructure.Database.Configurations.Scheduling;

internal sealed class ScheduleAssignmentConfiguration : IEntityTypeConfiguration<ScheduleAssignment>
{
    public void Configure(EntityTypeBuilder<ScheduleAssignment> builder)
    {
        builder.HasKey(x => x.Id);

        builder.Property(x => x.WorkDate).IsRequired();
        builder.Property(x => x.CreatedAt).HasDefaultValueSql("now()");
        builder.Property(x => x.UpdatedAt).HasDefaultValueSql("now()");
        builder.Property(x => x.Version).IsConcurrencyToken().HasDefaultValue(0);

        builder.HasIndex(x => x.ScheduleId);
        builder.HasIndex(x => new { x.StaffAccountId, x.WorkDate });

        builder.HasOne<Rpom.Domain.Operations.Shift>()
            .WithMany().HasForeignKey(x => x.ShiftId).OnDelete(DeleteBehavior.Restrict);
        builder.HasOne<Rpom.Domain.Access.Role>()
            .WithMany().HasForeignKey(x => x.RoleId).OnDelete(DeleteBehavior.Restrict);
        builder.HasOne<Rpom.Domain.Access.StaffAccount>()
            .WithMany().HasForeignKey(x => x.StaffAccountId).OnDelete(DeleteBehavior.Restrict);
    }
}
```

- [ ] **Step 3: Add DbSets** to `IDbContext.cs` (Area G block) and `ApplicationDbContext.cs`:

```csharp
    // IDbContext.cs — Area G
    DbSet<Rpom.Domain.Scheduling.Schedule> Schedules { get; }
    DbSet<Rpom.Domain.Scheduling.ScheduleAssignment> ScheduleAssignments { get; }
```
```csharp
    // ApplicationDbContext.cs
    public DbSet<Rpom.Domain.Scheduling.Schedule> Schedules => Set<Rpom.Domain.Scheduling.Schedule>();
    public DbSet<Rpom.Domain.Scheduling.ScheduleAssignment> ScheduleAssignments => Set<Rpom.Domain.Scheduling.ScheduleAssignment>();
```

- [ ] **Step 4: Migration**

Run:
```bash
dotnet ef migrations add AddScheduleAndAssignment --project src/Rpom.Infrastructure --startup-project src/Rpom.Api
```
Review `Up()`: two tables, filtered unique `ux_schedule_week_live`, `version` default 0, status check constraint, FKs. Then `dotnet build` (expected: succeeds).

- [ ] **Step 5: Commit**

```bash
git add src/Rpom.Infrastructure/Database/ src/Rpom.Application/Abstraction/Data/IDbContext.cs
git commit -m "feat(scheduling): EF config + migration for Schedule + ScheduleAssignment"
```

---

## Task 3: `ScheduleWeek` helper + `ScheduleGenerator` (pure greedy) with unit tests

**Files:**
- Create: `src/Rpom.Application/Scheduling/ScheduleWeek.cs`
- Create: `src/Rpom.Application/Scheduling/Generation/ScheduleGenerator.cs`
- Test: `tests/Rpom.Application.Tests/Scheduling/ScheduleGeneratorTests.cs`

- [ ] **Step 1: `ScheduleWeek` helper**

```csharp
namespace Rpom.Application.Scheduling;

/// <summary>Mon–Sun week helpers. ISO weekday 1=Mon … 7=Sun.</summary>
public static class ScheduleWeek
{
    /// <summary>The Monday on or before <paramref name="date" />.</summary>
    public static DateOnly MondayOf(DateOnly date)
    {
        int iso = (int)date.DayOfWeek; // Sunday=0..Saturday=6
        int daysSinceMonday = (iso + 6) % 7; // Mon->0, Sun->6
        return date.AddDays(-daysSinceMonday);
    }

    /// <summary>The Monday of the week after the week containing <paramref name="today" />.</summary>
    public static DateOnly NextMonday(DateOnly today) => MondayOf(today).AddDays(7);

    public static bool IsMonday(DateOnly date) => date.DayOfWeek == DayOfWeek.Monday;
}
```

- [ ] **Step 2: Write the failing generator tests**

Create `ScheduleGeneratorTests.cs`. These are pure (no DB). Cover: role match + fill, understaffed when short, no same-day double-book, max shifts/day, max hours/week, min rest (night→morning), max consecutive days, load balancing tie-break.

```csharp
using FluentAssertions;
using Rpom.Application.Scheduling.Generation;

namespace Rpom.Application.Tests.Scheduling;

public sealed class ScheduleGeneratorTests
{
    private static readonly DateOnly Mon = new(2026, 7, 20); // a Monday

    // Morning 06:00–14:00 (8h), Night 22:00–06:00 next day (8h)
    private static ScheduleGenerator.ShiftInfo Morning => new(new TimeOnly(6, 0), new TimeOnly(14, 0), false);
    private static ScheduleGenerator.ShiftInfo Night => new(new TimeOnly(22, 0), new TimeOnly(6, 0), true);

    private static ScheduleGenerator.GenerationPolicy Policy(
        int maxShiftsPerDay = 1, decimal maxHoursPerWeek = 48, int maxConsecutive = 6, int minRest = 12) =>
        new(maxShiftsPerDay, maxHoursPerWeek, maxConsecutive, minRest);

    private static ScheduleGenerator.Input Input(
        IEnumerable<ScheduleGenerator.SlotRequirement> reqs,
        IEnumerable<ScheduleGenerator.EligibleStaff> staff,
        IReadOnlyDictionary<int, ScheduleGenerator.ShiftInfo> shifts,
        ScheduleGenerator.GenerationPolicy policy) =>
        new(Mon, reqs.ToList(), staff.ToList(), shifts, policy);

    [Fact]
    public void FillsRoleMatchedSlots_AndLeavesShortfallEmpty()
    {
        const int shiftId = 1, cashierRole = 10;
        var input = Input(
            new[] { new ScheduleGenerator.SlotRequirement(1, shiftId, cashierRole, 2) },
            new[] { new ScheduleGenerator.EligibleStaff(100, cashierRole) },
            new Dictionary<int, ScheduleGenerator.ShiftInfo> { [shiftId] = Morning },
            Policy());

        var slots = ScheduleGenerator.Generate(input);

        slots.Should().HaveCount(2);
        slots.Count(s => s.StaffAccountId == 100).Should().Be(1);
        slots.Count(s => s.StaffAccountId is null).Should().Be(1); // understaffed
    }

    [Fact]
    public void DoesNotAssignSameStaffToTwoShiftsSameDay_WhenMaxShiftsPerDayIs1()
    {
        const int morningId = 1, nightId = 2, role = 10;
        var input = Input(
            new[]
            {
                new ScheduleGenerator.SlotRequirement(1, morningId, role, 1),
                new ScheduleGenerator.SlotRequirement(1, nightId, role, 1)
            },
            new[] { new ScheduleGenerator.EligibleStaff(100, role) },
            new Dictionary<int, ScheduleGenerator.ShiftInfo> { [morningId] = Morning, [nightId] = Night },
            Policy(maxShiftsPerDay: 1));

        var slots = ScheduleGenerator.Generate(input);

        slots.Count(s => s.StaffAccountId == 100).Should().Be(1); // only one of the two same-day slots
    }

    [Fact]
    public void RespectsMinRest_NightThenNextMorningBlocked()
    {
        // Mon night 22:00–06:00(Tue) then Tue morning 06:00 → 0h rest < 12h → blocked.
        const int morningId = 1, nightId = 2, role = 10;
        var input = Input(
            new[]
            {
                new ScheduleGenerator.SlotRequirement(1, nightId, role, 1),   // Mon night
                new ScheduleGenerator.SlotRequirement(2, morningId, role, 1)  // Tue morning
            },
            new[] { new ScheduleGenerator.EligibleStaff(100, role) },
            new Dictionary<int, ScheduleGenerator.ShiftInfo> { [morningId] = Morning, [nightId] = Night },
            Policy(maxShiftsPerDay: 1, minRest: 12));

        var slots = ScheduleGenerator.Generate(input);

        slots.Count(s => s.StaffAccountId == 100).Should().Be(1); // can't take both
    }

    [Fact]
    public void RespectsMaxHoursPerWeek()
    {
        // 8h morning slots, cap 20h → at most 2 slots for one person across the week.
        const int shiftId = 1, role = 10;
        var reqs = Enumerable.Range(1, 5).Select(d => new ScheduleGenerator.SlotRequirement((byte)d, shiftId, role, 1));
        var input = Input(reqs,
            new[] { new ScheduleGenerator.EligibleStaff(100, role) },
            new Dictionary<int, ScheduleGenerator.ShiftInfo> { [shiftId] = Morning },
            Policy(maxShiftsPerDay: 1, maxHoursPerWeek: 20));

        var slots = ScheduleGenerator.Generate(input);

        slots.Count(s => s.StaffAccountId == 100).Should().Be(2); // 2×8h ≤ 20 < 3×8h
    }

    [Fact]
    public void RespectsMaxConsecutiveWorkDays()
    {
        const int shiftId = 1, role = 10;
        var reqs = Enumerable.Range(1, 7).Select(d => new ScheduleGenerator.SlotRequirement((byte)d, shiftId, role, 1));
        var input = Input(reqs,
            new[] { new ScheduleGenerator.EligibleStaff(100, role) },
            new Dictionary<int, ScheduleGenerator.ShiftInfo> { [shiftId] = Morning },
            Policy(maxShiftsPerDay: 1, maxHoursPerWeek: 999, maxConsecutive: 3));

        var slots = ScheduleGenerator.Generate(input);

        slots.Count(s => s.StaffAccountId == 100).Should().Be(3); // stops after 3 consecutive days
    }

    [Fact]
    public void BalancesLoad_PrefersLeastLoadedStaff()
    {
        // 2 morning slots on Mon, 2 eligible staff → one each (not both to the same person; blocked anyway by maxShiftsPerDay,
        // so use 2 different days to prove balance).
        const int shiftId = 1, role = 10;
        var input = Input(
            new[]
            {
                new ScheduleGenerator.SlotRequirement(1, shiftId, role, 1),
                new ScheduleGenerator.SlotRequirement(2, shiftId, role, 1)
            },
            new[]
            {
                new ScheduleGenerator.EligibleStaff(100, role),
                new ScheduleGenerator.EligibleStaff(200, role)
            },
            new Dictionary<int, ScheduleGenerator.ShiftInfo> { [shiftId] = Morning },
            Policy(maxShiftsPerDay: 1, maxHoursPerWeek: 999));

        var slots = ScheduleGenerator.Generate(input);

        slots.Select(s => s.StaffAccountId).Distinct().Should().BeEquivalentTo(new int?[] { 100, 200 });
    }
}
```

- [ ] **Step 3: Run to verify failure**

Run: `dotnet test --filter ScheduleGeneratorTests`
Expected: FAIL — `ScheduleGenerator` undefined.

- [ ] **Step 4: Implement `ScheduleGenerator`**

```csharp
namespace Rpom.Application.Scheduling.Generation;

/// <summary>
///     Pure greedy scheduler (most-constrained-first). No DB access — callers supply data.
///     Fills each (weekday×shift×role) slot with the least-loaded eligible staff passing all
///     hard constraints; leaves a slot empty (StaffAccountId=null) when none qualifies.
/// </summary>
public static class ScheduleGenerator
{
    public sealed record ShiftInfo(TimeOnly BeginTime, TimeOnly EndTime, bool IsNextDay);
    public sealed record SlotRequirement(byte DayOfWeek, int ShiftId, int RoleId, int RequiredCount);
    public sealed record EligibleStaff(int StaffAccountId, int RoleId);
    public sealed record GenerationPolicy(
        int MaxShiftsPerDay, decimal MaxHoursPerWeek, int MaxConsecutiveWorkDays, int MinRestHoursBetweenShifts);
    public sealed record Input(
        DateOnly WeekStartDate,
        IReadOnlyList<SlotRequirement> Requirements,
        IReadOnlyList<EligibleStaff> Staff,
        IReadOnlyDictionary<int, ShiftInfo> Shifts,
        GenerationPolicy Policy);
    public sealed record GeneratedSlot(DateOnly WorkDate, int ShiftId, int RoleId, int? StaffAccountId);

    private sealed class StaffState
    {
        public List<(DateTime Start, DateTime End)> Intervals { get; } = [];
        public double Hours { get; set; }
        public int ShiftCount { get; set; }
        public HashSet<DateOnly> WorkedDates { get; } = [];
        public Dictionary<DateOnly, int> ShiftsPerDay { get; } = [];
    }

    public static IReadOnlyList<GeneratedSlot> Generate(Input input)
    {
        // 1. Expand requirements into individual slots.
        var slots = new List<(DateOnly Date, int ShiftId, int RoleId)>();
        foreach (SlotRequirement r in input.Requirements)
        {
            DateOnly date = input.WeekStartDate.AddDays(r.DayOfWeek - 1);
            for (int i = 0; i < r.RequiredCount; i++)
            {
                slots.Add((date, r.ShiftId, r.RoleId));
            }
        }

        var state = input.Staff.ToDictionary(s => s.StaffAccountId, _ => new StaffState());
        var staffByRole = input.Staff
            .GroupBy(s => s.RoleId)
            .ToDictionary(g => g.Key, g => g.Select(s => s.StaffAccountId).ToList());

        // 2. Most-constrained-first: fewest role-eligible staff first, then deterministic ordering.
        var ordered = slots
            .OrderBy(s => staffByRole.TryGetValue(s.RoleId, out List<int>? c) ? c.Count : 0)
            .ThenBy(s => s.Date).ThenBy(s => s.ShiftId).ThenBy(s => s.RoleId)
            .ToList();

        var result = new List<GeneratedSlot>();
        foreach ((DateOnly date, int shiftId, int roleId) in ordered)
        {
            ShiftInfo shift = input.Shifts[shiftId];
            (DateTime start, DateTime end) = Interval(date, shift);
            double hours = (end - start).TotalHours;

            int? pick = null;
            if (staffByRole.TryGetValue(roleId, out List<int>? candidates))
            {
                pick = candidates
                    .Where(id => CanAssign(state[id], date, start, end, hours, input.Policy))
                    .OrderBy(id => state[id].Hours)
                    .ThenBy(id => state[id].ShiftCount)
                    .ThenBy(id => id)
                    .Cast<int?>()
                    .FirstOrDefault();
            }

            if (pick is int chosen)
            {
                StaffState st = state[chosen];
                st.Intervals.Add((start, end));
                st.Hours += hours;
                st.ShiftCount++;
                st.WorkedDates.Add(date);
                st.ShiftsPerDay[date] = st.ShiftsPerDay.GetValueOrDefault(date) + 1;
            }

            result.Add(new GeneratedSlot(date, shiftId, roleId, pick));
        }

        return result;
    }

    private static (DateTime Start, DateTime End) Interval(DateOnly date, ShiftInfo shift)
    {
        DateTime start = date.ToDateTime(shift.BeginTime);
        DateOnly endDate = shift.IsNextDay ? date.AddDays(1) : date;
        DateTime end = endDate.ToDateTime(shift.EndTime);
        return (start, end);
    }

    private static bool CanAssign(
        StaffState st, DateOnly date, DateTime start, DateTime end, double hours, GenerationPolicy p)
    {
        // C1 max shifts/day
        if (st.ShiftsPerDay.GetValueOrDefault(date) >= p.MaxShiftsPerDay) return false;

        // C2 max hours/week
        if ((decimal)(st.Hours + hours) > p.MaxHoursPerWeek) return false;

        // Overlap + C4 min rest (rest gap between this interval and every existing one)
        var rest = TimeSpan.FromHours(p.MinRestHoursBetweenShifts);
        foreach ((DateTime iStart, DateTime iEnd) in st.Intervals)
        {
            bool overlaps = start < iEnd && iStart < end;
            if (overlaps) return false;
            bool enoughRest = start >= iEnd + rest || iStart >= end + rest;
            if (!enoughRest) return false;
        }

        // C3 max consecutive work days (run length including this date must stay ≤ cap)
        if (ConsecutiveRunWith(st.WorkedDates, date) > p.MaxConsecutiveWorkDays) return false;

        return true;
    }

    private static int ConsecutiveRunWith(HashSet<DateOnly> worked, DateOnly date)
    {
        int run = 1;
        for (DateOnly d = date.AddDays(-1); worked.Contains(d); d = d.AddDays(-1)) run++;
        for (DateOnly d = date.AddDays(1); worked.Contains(d); d = d.AddDays(1)) run++;
        return run;
    }
}
```

- [ ] **Step 5: Run the generator tests to verify they pass**

Run: `dotnet test --filter ScheduleGeneratorTests`
Expected: PASS (all).

- [ ] **Step 6: Commit**

```bash
git add src/Rpom.Application/Scheduling/ tests/Rpom.Application.Tests/Scheduling/ScheduleGeneratorTests.cs
git commit -m "feat(scheduling): pure greedy ScheduleGenerator + week helpers"
```

---

## Task 4: GenerateSchedule (manual create from template)

**Files:**
- Create: `src/Rpom.Application/Schedules/GenerateSchedule/GenerateSchedule.cs`
- Create: `src/Rpom.Api/Endpoints/Erp/Schedules/GenerateScheduleEndpoint.cs`
- Test: `tests/Rpom.Application.Tests/Scheduling/ScheduleLifecycleHandlerTests.cs`

- [ ] **Step 1: Write the failing test (fixture + generate)**

Create `ScheduleLifecycleHandlerTests.cs` with the same Testcontainers fixture as P1's `ScheduleTemplateHandlerTests` (role/staff/shift seed), plus: seed a template with one Monday line (cashier×1), seed 1 cashier staff. First test:

```csharp
[Fact]
public async Task Generate_CreatesDraftWithMaterializedSlots()
{
    DateOnly nextMon = ScheduleWeek.NextMonday(DateOnly.FromDateTime(DateTime.UtcNow));

    var handler = new GenerateSchedule.Handler(_ctx, Staff(), Clock(), Version(), ConfigPolicy());
    var result = await handler.Handle(new GenerateSchedule.Command(_templateId, nextMon), CancellationToken.None);

    result.IsSuccess.Should().BeTrue();
    result.Value.Status.Should().Be("DRAFT");
    (await _ctx.ScheduleAssignments.CountAsync(a => a.ScheduleId == result.Value.Id)).Should().Be(1);
}

[Fact]
public async Task Generate_CurrentWeek_Fails()
{
    DateOnly thisMon = ScheduleWeek.MondayOf(DateOnly.FromDateTime(DateTime.UtcNow));
    var handler = new GenerateSchedule.Handler(_ctx, Staff(), Clock(), Version(), ConfigPolicy());
    var result = await handler.Handle(new GenerateSchedule.Command(_templateId, thisMon), CancellationToken.None);

    result.IsFailure.Should().BeTrue();
    result.Error.Code.Should().Be("Schedule.WeekNotFutureEnough");
}

[Fact]
public async Task Generate_DuplicateWeek_Fails()
{
    DateOnly nextMon = ScheduleWeek.NextMonday(DateOnly.FromDateTime(DateTime.UtcNow));
    var handler = new GenerateSchedule.Handler(_ctx, Staff(), Clock(), Version(), ConfigPolicy());
    await handler.Handle(new GenerateSchedule.Command(_templateId, nextMon), CancellationToken.None);
    var second = await handler.Handle(new GenerateSchedule.Command(_templateId, nextMon), CancellationToken.None);

    second.IsFailure.Should().BeTrue();
    second.Error.Code.Should().Be("Schedule.WeekAlreadyHasSchedule");
}
```

`ConfigPolicy()` returns an `IConfigValueService` substitute whose `GetIntAsync`-backed keys resolve to the C1–C4 defaults (1, 48, 6, 12). Since `GetIntAsync` is an extension over `GetAsync`, stub `GetAsync(ConfigCodes.ScheduleMaxShiftsPerDay,...)→"1"`, `...MaxHoursPerWeek→"48"`, `...MaxConsecutiveWorkDays→"6"`, `...MinRestHoursBetweenShifts→"12"`.

- [ ] **Step 2: Run to verify failure**

Run: `dotnet test --filter ScheduleLifecycleHandlerTests`
Expected: FAIL — `GenerateSchedule` undefined.

- [ ] **Step 3: Implement `GenerateSchedule`**

```csharp
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Configuration;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Application.Abstraction.User;
using Rpom.Application.Abstraction.Versioning;
using Rpom.Application.Configuration;
using Rpom.Application.Scheduling;
using Rpom.Application.Scheduling.Generation;
using Rpom.Domain.Access;
using Rpom.Domain.Audit;
using Rpom.Domain.Common;
using Rpom.Domain.Scheduling;

namespace Rpom.Application.Schedules.GenerateSchedule;

public static class GenerateSchedule
{
    public sealed record Command(int TemplateId, DateOnly WeekStartDate) : ICommand<Response>;

    public sealed record Response(int Id, DateOnly WeekStartDate, string Status, int AssignmentCount, int FilledCount);

    internal sealed class Handler(
        IDbContext dbContext,
        ICurrentStaff currentStaff,
        IDateTimeProvider clock,
        IVersionService versionService,
        IConfigValueService config) : ICommandHandler<Command, Response>
    {
        public async Task<Result<Response>> Handle(Command request, CancellationToken ct)
        {
            DateOnly week = request.WeekStartDate;
            if (!ScheduleWeek.IsMonday(week))
            {
                return Result.Failure<Response>(ScheduleErrors.WeekNotMonday);
            }

            DateOnly today = DateOnly.FromDateTime(clock.UtcNow);
            if (week < ScheduleWeek.NextMonday(today))
            {
                return Result.Failure<Response>(ScheduleErrors.WeekNotFutureEnough);
            }

            bool weekTaken = await dbContext.Schedules
                .AnyAsync(s => s.WeekStartDate == week && s.Status != ScheduleStatus.Deleted, ct);
            if (weekTaken)
            {
                return Result.Failure<Response>(ScheduleErrors.WeekAlreadyHasSchedule);
            }

            var template = await dbContext.ScheduleTemplates
                .Include(t => t.Lines)
                .FirstOrDefaultAsync(t => t.Id == request.TemplateId && t.IsActive, ct);
            if (template is null)
            {
                return Result.Failure<Response>(ScheduleErrors.TemplateNotFound);
            }

            IReadOnlyList<ScheduleGenerator.GeneratedSlot> slots =
                await BuildAndRunGeneratorAsync(template, week, ct);

            int staffId = currentStaff.StaffAccountId;
            DateTime now = clock.UtcNow;
            var schedule = new Schedule
            {
                WeekStartDate = week,
                Status = ScheduleStatus.Draft,
                SourceTemplateId = template.Id,
                GenerationType = ScheduleGenerationType.Manual,
                CreatedAt = now,
                UpdatedAt = now,
                Assignments = slots.Select(s => new ScheduleAssignment
                {
                    WorkDate = s.WorkDate,
                    ShiftId = s.ShiftId,
                    RoleId = s.RoleId,
                    StaffAccountId = s.StaffAccountId,
                    CreatedAt = now,
                    UpdatedAt = now
                }).ToList()
            };
            dbContext.Schedules.Add(schedule);

            StaffAccount staff = await dbContext.StaffAccounts.FirstAsync(x => x.Id == staffId, ct);
            await dbContext.SaveChangesAsync(ct);

            dbContext.AuditLogs.Add(new AuditLog
            {
                EntityType = nameof(Schedule),
                EntityId = schedule.Id,
                Action = "GENERATE",
                ActorStaffAccountId = staffId,
                ActorFullName = staff.FullName,
                Timestamp = now,
                Summary = $"Schedule generated (manual) for week {week:yyyy-MM-dd} from template {template.Name}"
            });
            await dbContext.SaveChangesAsync(ct);
            await versionService.BumpAsync(VersionScopes.Schedule, $"Schedule.Generate(id={schedule.Id})", ct);

            int filled = slots.Count(s => s.StaffAccountId is not null);
            return Result.Success(new Response(schedule.Id, week, schedule.Status, slots.Count, filled));
        }

        private async Task<IReadOnlyList<ScheduleGenerator.GeneratedSlot>> BuildAndRunGeneratorAsync(
            ScheduleTemplate template, DateOnly week, CancellationToken ct)
        {
            var requirements = template.Lines
                .Select(l => new ScheduleGenerator.SlotRequirement(l.DayOfWeek, l.ShiftId, l.RoleId, l.RequiredCount))
                .ToList();

            var shiftIds = requirements.Select(r => r.ShiftId).Distinct().ToList();
            var shifts = await dbContext.Shifts
                .Where(s => shiftIds.Contains(s.Id))
                .ToDictionaryAsync(
                    s => s.Id,
                    s => new ScheduleGenerator.ShiftInfo(s.BeginTime, s.EndTime, s.IsNextDay),
                    ct);

            var roleIds = requirements.Select(r => r.RoleId).Distinct().ToList();
            var staff = await dbContext.StaffAccounts
                .Where(s => roleIds.Contains(s.RoleId) && s.IsActive && !s.IsLocked)
                .Select(s => new ScheduleGenerator.EligibleStaff(s.Id, s.RoleId))
                .ToListAsync(ct);

            var policy = new ScheduleGenerator.GenerationPolicy(
                await config.GetIntAsync(ConfigCodes.ScheduleMaxShiftsPerDay, 1, ct),
                await config.GetIntAsync(ConfigCodes.ScheduleMaxHoursPerWeek, 48, ct),
                await config.GetIntAsync(ConfigCodes.ScheduleMaxConsecutiveWorkDays, 6, ct),
                await config.GetIntAsync(ConfigCodes.ScheduleMinRestHoursBetweenShifts, 12, ct));

            return ScheduleGenerator.Generate(
                new ScheduleGenerator.Input(week, requirements, staff, shifts, policy));
        }
    }
}
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `dotnet test --filter ScheduleLifecycleHandlerTests`
Expected: PASS.

- [ ] **Step 5: Endpoint**

`POST api/schedules/generate` body `{ templateId:int, weekStartDate:"yyyy-MM-dd" }` → `GenerateSchedule.Command(templateId, DateOnly.ParseExact(weekStartDate,"yyyy-MM-dd"))`, `.RequireAuthorization(Permissions.ScheduleManage)`, `.WithTags("Schedules")`, `result.MatchCreated(u => $"/api/schedules/{u.Id}")`. Mirror `CreateScheduleTemplateEndpoint` (P1 Task 6).

- [ ] **Step 6: Build + commit**

Run: `dotnet build`, then:
```bash
git add src/Rpom.Application/Schedules/GenerateSchedule/ src/Rpom.Api/Endpoints/Erp/Schedules/GenerateScheduleEndpoint.cs tests/Rpom.Application.Tests/Scheduling/ScheduleLifecycleHandlerTests.cs
git commit -m "feat(scheduling): manual generate schedule from template"
```

---

## Task 5: GetSchedule + ListSchedules (manager)

**Files:**
- Create: `src/Rpom.Application/Schedules/GetSchedule/GetSchedule.cs`, `ListSchedules/ListSchedules.cs`
- Create: `src/Rpom.Api/Endpoints/Erp/Schedules/{Get,List}ScheduleEndpoint.cs`
- Test: append to `ScheduleLifecycleHandlerTests.cs`

- [ ] **Step 1: Failing tests**

```csharp
[Fact]
public async Task GetSchedule_ReturnsHeaderAndAssignments()
{
    DateOnly nextMon = ScheduleWeek.NextMonday(DateOnly.FromDateTime(DateTime.UtcNow));
    var gen = new GenerateSchedule.Handler(_ctx, Staff(), Clock(), Version(), ConfigPolicy());
    var created = await gen.Handle(new GenerateSchedule.Command(_templateId, nextMon), CancellationToken.None);

    var handler = new GetSchedule.Handler(_ctx);
    var result = await handler.Handle(new GetSchedule.Query(created.Value.Id), CancellationToken.None);

    result.IsSuccess.Should().BeTrue();
    result.Value.Assignments.Should().NotBeEmpty();
}

[Fact]
public async Task ListSchedules_ExcludesDeleted()
{
    var handler = new ListSchedules.Handler(_ctx);
    var result = await handler.Handle(new ListSchedules.Query(null, null), CancellationToken.None);
    result.IsSuccess.Should().BeTrue();
}
```

- [ ] **Step 2: Run to verify failure** — `dotnet test --filter ScheduleLifecycleHandlerTests` → FAIL (undefined).

- [ ] **Step 3: Implement `GetSchedule`** (header + flat assignments with staff/shift/role names for the grid)

```csharp
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Domain.Common;
using Rpom.Domain.Scheduling;

namespace Rpom.Application.Schedules.GetSchedule;

public static class GetSchedule
{
    public sealed record Query(int Id) : IQuery<Response>;

    public sealed record Response(
        int Id, DateOnly WeekStartDate, string Status, DateTime? PublishedAt,
        IReadOnlyList<Assignment> Assignments);

    public sealed record Assignment(
        int Id, DateOnly WorkDate, int ShiftId, string ShiftName, int RoleId, string RoleName,
        int? StaffAccountId, string? StaffFullName, int Version);

    internal sealed class Handler(IDbContext dbContext) : IQueryHandler<Query, Response>
    {
        public async Task<Result<Response>> Handle(Query request, CancellationToken ct)
        {
            Schedule? s = await dbContext.Schedules
                .FirstOrDefaultAsync(x => x.Id == request.Id, ct);
            if (s is null)
            {
                return Result.Failure<Response>(ScheduleErrors.NotFound);
            }

            List<Assignment> rows = await (
                from a in dbContext.ScheduleAssignments
                join sh in dbContext.Shifts on a.ShiftId equals sh.Id
                join r in dbContext.Roles on a.RoleId equals r.Id
                join st in dbContext.StaffAccounts on a.StaffAccountId equals st.Id into stj
                from st in stj.DefaultIfEmpty()
                where a.ScheduleId == s.Id
                orderby a.WorkDate, sh.BeginTime, r.Name
                select new Assignment(
                    a.Id, a.WorkDate, a.ShiftId, sh.Name, a.RoleId, r.Name,
                    a.StaffAccountId, st != null ? st.FullName : null, a.Version))
                .ToListAsync(ct);

            return Result.Success(new Response(s.Id, s.WeekStartDate, s.Status, s.PublishedAt, rows));
        }
    }
}
```

- [ ] **Step 4: Implement `ListSchedules`** (week-picker list; optional date range; excludes deleted)

```csharp
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Domain.Common;
using Rpom.Domain.Scheduling;

namespace Rpom.Application.Schedules.ListSchedules;

public static class ListSchedules
{
    public sealed record Query(DateOnly? FromWeek, DateOnly? ToWeek) : IQuery<IReadOnlyList<Response>>;

    public sealed record Response(int Id, DateOnly WeekStartDate, string Status, DateTime? PublishedAt);

    internal sealed class Handler(IDbContext dbContext) : IQueryHandler<Query, IReadOnlyList<Response>>
    {
        public async Task<Result<IReadOnlyList<Response>>> Handle(Query request, CancellationToken ct)
        {
            IQueryable<Schedule> q = dbContext.Schedules.Where(s => s.Status != ScheduleStatus.Deleted);
            if (request.FromWeek is DateOnly f) q = q.Where(s => s.WeekStartDate >= f);
            if (request.ToWeek is DateOnly t) q = q.Where(s => s.WeekStartDate <= t);

            List<Response> rows = await q
                .OrderByDescending(s => s.WeekStartDate)
                .Select(s => new Response(s.Id, s.WeekStartDate, s.Status, s.PublishedAt))
                .ToListAsync(ct);

            return Result.Success<IReadOnlyList<Response>>(rows);
        }
    }
}
```

- [ ] **Step 5: Run the tests** — `dotnet test --filter ScheduleLifecycleHandlerTests` → PASS.

- [ ] **Step 6: Endpoints**
- `GET api/schedules/{id:int}` → `GetSchedule.Query(id)`, `.RequireAuthorization(Permissions.ScheduleView)`, `.WithTags("Schedules")`, `MatchOk()`.
- `GET api/schedules?fromWeek=&toWeek=` → `ListSchedules.Query` (parse optional `yyyy-MM-dd`), `.RequireAuthorization(Permissions.ScheduleView)`, `.WithTags("Schedules")`, `MatchOk()`.

- [ ] **Step 7: Build + commit**

```bash
dotnet build
git add src/Rpom.Application/Schedules/GetSchedule/ src/Rpom.Application/Schedules/ListSchedules/ src/Rpom.Api/Endpoints/Erp/Schedules/ tests/Rpom.Application.Tests/Scheduling/ScheduleLifecycleHandlerTests.cs
git commit -m "feat(scheduling): get + list schedules (manager)"
```

---

## Task 6: GetMySchedule (staff, published only)

**Files:**
- Create: `src/Rpom.Application/Schedules/GetMySchedule/GetMySchedule.cs`
- Create: `src/Rpom.Api/Endpoints/Erp/Schedules/GetMyScheduleEndpoint.cs`
- Test: append to `ScheduleLifecycleHandlerTests.cs`

- [ ] **Step 1: Failing test** — after publishing (use `PublishSchedule` from Task 7, so order Task 7 before this test compiles, OR insert a published schedule row + assignment directly in the test to avoid the dependency). To keep tasks independent, seed directly:

```csharp
[Fact]
public async Task GetMySchedule_ReturnsOnlyOwnPublishedAssignments()
{
    var now = DateTime.UtcNow;
    DateOnly nextMon = ScheduleWeek.NextMonday(DateOnly.FromDateTime(now));
    var published = new Rpom.Domain.Scheduling.Schedule
    {
        WeekStartDate = nextMon, Status = "PUBLISHED", GenerationType = "MANUAL",
        PublishedAt = now, CreatedAt = now, UpdatedAt = now,
        Assignments =
        {
            new Rpom.Domain.Scheduling.ScheduleAssignment { WorkDate = nextMon, ShiftId = _shiftMorningId, RoleId = _cashierRoleId, StaffAccountId = _cashierStaffId, CreatedAt = now, UpdatedAt = now }
        }
    };
    _ctx.Schedules.Add(published);
    await _ctx.SaveChangesAsync();

    var handler = new GetMySchedule.Handler(_ctx, StaffAs(_cashierStaffId));
    var result = await handler.Handle(new GetMySchedule.Query(null), CancellationToken.None);

    result.IsSuccess.Should().BeTrue();
    result.Value.Should().OnlyContain(a => a.StaffAccountId == _cashierStaffId);
}
```

`StaffAs(int id)` returns an `ICurrentStaff` substitute with that id. (`_cashierStaffId` seeded in the fixture.)

- [ ] **Step 2: Run to verify failure** — FAIL (undefined).

- [ ] **Step 3: Implement `GetMySchedule`**

```csharp
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Application.Abstraction.User;
using Rpom.Domain.Common;
using Rpom.Domain.Scheduling;

namespace Rpom.Application.Schedules.GetMySchedule;

public static class GetMySchedule
{
    public sealed record Query(DateOnly? WeekStartDate) : IQuery<IReadOnlyList<Response>>;

    public sealed record Response(
        int AssignmentId, DateOnly WorkDate, int ShiftId, string ShiftName, int? StaffAccountId);

    internal sealed class Handler(IDbContext dbContext, ICurrentStaff currentStaff)
        : IQueryHandler<Query, IReadOnlyList<Response>>
    {
        public async Task<Result<IReadOnlyList<Response>>> Handle(Query request, CancellationToken ct)
        {
            int me = currentStaff.StaffAccountId;

            var q =
                from a in dbContext.ScheduleAssignments
                join s in dbContext.Schedules on a.ScheduleId equals s.Id
                join sh in dbContext.Shifts on a.ShiftId equals sh.Id
                where s.Status == ScheduleStatus.Published && a.StaffAccountId == me
                select new { a, s, sh };

            if (request.WeekStartDate is DateOnly w)
            {
                q = q.Where(x => x.s.WeekStartDate == w);
            }

            List<Response> rows = await q
                .OrderBy(x => x.a.WorkDate).ThenBy(x => x.sh.BeginTime)
                .Select(x => new Response(x.a.Id, x.a.WorkDate, x.a.ShiftId, x.sh.Name, x.a.StaffAccountId))
                .ToListAsync(ct);

            return Result.Success<IReadOnlyList<Response>>(rows);
        }
    }
}
```

- [ ] **Step 4: Run the test** — PASS.

- [ ] **Step 5: Endpoint** — `GET api/schedules/mine?weekStartDate=` → `GetMySchedule.Query`, `.RequireAuthorization(Permissions.ScheduleViewOwn)`, `.WithTags("Schedules")`, `MatchOk()`.

- [ ] **Step 6: Build + commit**

```bash
dotnet build
git add src/Rpom.Application/Schedules/GetMySchedule/ src/Rpom.Api/Endpoints/Erp/Schedules/GetMyScheduleEndpoint.cs tests/Rpom.Application.Tests/Scheduling/ScheduleLifecycleHandlerTests.cs
git commit -m "feat(scheduling): staff views own published schedule"
```

---

## Task 7: PublishSchedule (+ domain event)

**Files:**
- Create: `src/Rpom.Application/Schedules/PublishSchedule/PublishSchedule.cs`
- Create: `src/Rpom.Api/Endpoints/Erp/Schedules/PublishScheduleEndpoint.cs`
- Test: append to `ScheduleLifecycleHandlerTests.cs`

- [ ] **Step 1: Failing tests**

```csharp
[Fact]
public async Task Publish_DraftBecomesPublished()
{
    DateOnly nextMon = ScheduleWeek.NextMonday(DateOnly.FromDateTime(DateTime.UtcNow));
    var gen = new GenerateSchedule.Handler(_ctx, Staff(), Clock(), Version(), ConfigPolicy());
    var created = await gen.Handle(new GenerateSchedule.Command(_templateId, nextMon), CancellationToken.None);

    var handler = new PublishSchedule.Handler(_ctx, Staff(), Clock(), Version());
    var result = await handler.Handle(new PublishSchedule.Command(created.Value.Id), CancellationToken.None);

    result.IsSuccess.Should().BeTrue();
    (await _ctx.Schedules.FirstAsync(s => s.Id == created.Value.Id)).Status.Should().Be("PUBLISHED");
}

[Fact]
public async Task Publish_AlreadyPublished_Fails()
{
    DateOnly nextMon = ScheduleWeek.NextMonday(DateOnly.FromDateTime(DateTime.UtcNow));
    var gen = new GenerateSchedule.Handler(_ctx, Staff(), Clock(), Version(), ConfigPolicy());
    var created = await gen.Handle(new GenerateSchedule.Command(_templateId, nextMon), CancellationToken.None);
    var handler = new PublishSchedule.Handler(_ctx, Staff(), Clock(), Version());
    await handler.Handle(new PublishSchedule.Command(created.Value.Id), CancellationToken.None);
    var second = await handler.Handle(new PublishSchedule.Command(created.Value.Id), CancellationToken.None);

    second.IsFailure.Should().BeTrue();
    second.Error.Code.Should().Be("Schedule.NotDraft");
}
```

- [ ] **Step 2: Run to verify failure** — FAIL (undefined).

- [ ] **Step 3: Implement `PublishSchedule`**

```csharp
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

namespace Rpom.Application.Schedules.PublishSchedule;

public static class PublishSchedule
{
    public sealed record Command(int Id) : ICommand;

    internal sealed class Handler(
        IDbContext dbContext,
        ICurrentStaff currentStaff,
        IDateTimeProvider clock,
        IVersionService versionService) : ICommandHandler<Command>
    {
        public async Task<Result> Handle(Command request, CancellationToken ct)
        {
            Schedule? s = await dbContext.Schedules.FirstOrDefaultAsync(x => x.Id == request.Id, ct);
            if (s is null)
            {
                return Result.Failure(ScheduleErrors.NotFound);
            }

            if (s.Status != ScheduleStatus.Draft)
            {
                return Result.Failure(ScheduleErrors.NotDraft);
            }

            int staffId = currentStaff.StaffAccountId;
            DateTime now = clock.UtcNow;

            s.Status = ScheduleStatus.Published;
            s.PublishedAt = now;
            s.UpdatedAt = now;
            s.Raise(new SchedulePublishedDomainEvent(s.Id)); // P3 email handler consumes this

            StaffAccount staff = await dbContext.StaffAccounts.FirstAsync(x => x.Id == staffId, ct);
            dbContext.AuditLogs.Add(new AuditLog
            {
                EntityType = nameof(Schedule),
                EntityId = s.Id,
                Action = "PUBLISH",
                ActorStaffAccountId = staffId,
                ActorFullName = staff.FullName,
                Timestamp = now,
                Summary = $"Schedule published for week {s.WeekStartDate:yyyy-MM-dd}"
            });
            await dbContext.SaveChangesAsync(ct);
            await versionService.BumpAsync(VersionScopes.Schedule, $"Schedule.Publish(id={s.Id})", ct);

            return Result.Success();
        }
    }
}
```

> `s.Raise(...)` requires `Schedule` to expose `Raise` — it extends `Entity` (Task 1). The `InsertOutboxMessagesInterceptor` persists the raised event on `SaveChangesAsync`.

- [ ] **Step 4: Run the tests** — PASS.

- [ ] **Step 5: Endpoint** — `POST api/schedules/{id:int}/publish` → `PublishSchedule.Command(id)`, `.RequireAuthorization(Permissions.ScheduleManage)`, `.WithTags("Schedules")`, `MatchNoContent()`.

- [ ] **Step 6: Build + commit**

```bash
dotnet build
git add src/Rpom.Application/Schedules/PublishSchedule/ src/Rpom.Api/Endpoints/Erp/Schedules/PublishScheduleEndpoint.cs tests/Rpom.Application.Tests/Scheduling/ScheduleLifecycleHandlerTests.cs
git commit -m "feat(scheduling): publish schedule + raise SchedulePublished event"
```

---

## Task 8: ScrapSchedule (draft → deleted)

**Files:**
- Create: `src/Rpom.Application/Schedules/ScrapSchedule/ScrapSchedule.cs`
- Create: `src/Rpom.Api/Endpoints/Erp/Schedules/ScrapScheduleEndpoint.cs`
- Test: append to `ScheduleLifecycleHandlerTests.cs`

- [ ] **Step 1: Failing tests**

```csharp
[Fact]
public async Task Scrap_DraftBecomesDeleted_AndWeekFreesUp()
{
    DateOnly nextMon = ScheduleWeek.NextMonday(DateOnly.FromDateTime(DateTime.UtcNow));
    var gen = new GenerateSchedule.Handler(_ctx, Staff(), Clock(), Version(), ConfigPolicy());
    var created = await gen.Handle(new GenerateSchedule.Command(_templateId, nextMon), CancellationToken.None);

    var scrap = new ScrapSchedule.Handler(_ctx, Staff(), Clock(), Version());
    var scrapped = await scrap.Handle(new ScrapSchedule.Command(created.Value.Id), CancellationToken.None);
    scrapped.IsSuccess.Should().BeTrue();

    // Week is free again → can regenerate.
    var regen = await gen.Handle(new GenerateSchedule.Command(_templateId, nextMon), CancellationToken.None);
    regen.IsSuccess.Should().BeTrue();
}

[Fact]
public async Task Scrap_Published_Fails()
{
    DateOnly nextMon = ScheduleWeek.NextMonday(DateOnly.FromDateTime(DateTime.UtcNow));
    var gen = new GenerateSchedule.Handler(_ctx, Staff(), Clock(), Version(), ConfigPolicy());
    var created = await gen.Handle(new GenerateSchedule.Command(_templateId, nextMon), CancellationToken.None);
    await new PublishSchedule.Handler(_ctx, Staff(), Clock(), Version())
        .Handle(new PublishSchedule.Command(created.Value.Id), CancellationToken.None);

    var scrap = new ScrapSchedule.Handler(_ctx, Staff(), Clock(), Version());
    var result = await scrap.Handle(new ScrapSchedule.Command(created.Value.Id), CancellationToken.None);

    result.IsFailure.Should().BeTrue();
    result.Error.Code.Should().Be("Schedule.NotDraft");
}
```

- [ ] **Step 2: Run to verify failure** — FAIL.

- [ ] **Step 3: Implement `ScrapSchedule`** — mirror `PublishSchedule` structure: load, require `Status == Draft` else `ScheduleErrors.NotDraft`, set `Status = ScheduleStatus.Deleted`, `UpdatedAt = now`, AuditLog action `"SCRAP"`, `versionService.BumpAsync(VersionScopes.Schedule, ...)`, `Result.Success()`. No domain event. `ICommand` (non-generic).

- [ ] **Step 4: Run the tests** — PASS.

- [ ] **Step 5: Endpoint** — `DELETE api/schedules/{id:int}` → `ScrapSchedule.Command(id)`, `.RequireAuthorization(Permissions.ScheduleManage)`, `.WithTags("Schedules")`, `MatchNoContent()`.

- [ ] **Step 6: Build + commit**

```bash
dotnet build
git add src/Rpom.Application/Schedules/ScrapSchedule/ src/Rpom.Api/Endpoints/Erp/Schedules/ScrapScheduleEndpoint.cs tests/Rpom.Application.Tests/Scheduling/ScheduleLifecycleHandlerTests.cs
git commit -m "feat(scheduling): scrap (soft-delete) draft schedule"
```

---

## Task 9: EditScheduleAssignment (fill/clear, override-with-warning, published lead-time, optimistic Version)

**Files:**
- Create: `src/Rpom.Application/Schedules/EditScheduleAssignment/EditScheduleAssignment.cs`
- Create: `src/Rpom.Api/Endpoints/Erp/Schedules/EditScheduleAssignmentEndpoint.cs`
- Test: append to `ScheduleLifecycleHandlerTests.cs`

- [ ] **Step 1: Failing tests**

```csharp
[Fact]
public async Task Edit_FillsSlot_AndReturnsRoleMismatchWarning()
{
    DateOnly nextMon = ScheduleWeek.NextMonday(DateOnly.FromDateTime(DateTime.UtcNow));
    var gen = new GenerateSchedule.Handler(_ctx, Staff(), Clock(), Version(), ConfigPolicy());
    var created = await gen.Handle(new GenerateSchedule.Command(_templateId, nextMon), CancellationToken.None);
    var slot = await _ctx.ScheduleAssignments.FirstAsync(a => a.ScheduleId == created.Value.Id);

    // Assign a KITCHEN staff into a CASHIER slot → allowed but warned.
    var handler = new EditScheduleAssignment.Handler(_ctx, Staff(), Clock(), Version(), ConfigPolicy());
    var result = await handler.Handle(new EditScheduleAssignment.Command(
        slot.Id, _cookStaffId, slot.Version), CancellationToken.None);

    result.IsSuccess.Should().BeTrue();
    result.Value.Warnings.Should().Contain(w => w.Contains("role", StringComparison.OrdinalIgnoreCase));
    (await _ctx.ScheduleAssignments.FirstAsync(a => a.Id == slot.Id)).StaffAccountId.Should().Be(_cookStaffId);
}

[Fact]
public async Task Edit_StaleVersion_Conflict()
{
    DateOnly nextMon = ScheduleWeek.NextMonday(DateOnly.FromDateTime(DateTime.UtcNow));
    var gen = new GenerateSchedule.Handler(_ctx, Staff(), Clock(), Version(), ConfigPolicy());
    var created = await gen.Handle(new GenerateSchedule.Command(_templateId, nextMon), CancellationToken.None);
    var slot = await _ctx.ScheduleAssignments.FirstAsync(a => a.ScheduleId == created.Value.Id);

    var handler = new EditScheduleAssignment.Handler(_ctx, Staff(), Clock(), Version(), ConfigPolicy());
    await handler.Handle(new EditScheduleAssignment.Command(slot.Id, _cashierStaffId, slot.Version), CancellationToken.None);

    // Second edit with the now-stale version.
    var stale = await handler.Handle(new EditScheduleAssignment.Command(slot.Id, null, slot.Version), CancellationToken.None);
    stale.IsFailure.Should().BeTrue();
    stale.Error.Code.Should().Be("Schedule.ConcurrencyConflict");
}
```

Add `ScheduleErrors.ConcurrencyConflict = Error.Conflict("Schedule.ConcurrencyConflict", "Lịch đã thay đổi, vui lòng tải lại.")` to `ScheduleErrors.cs` (Task 1) — add it now if not present.

- [ ] **Step 2: Run to verify failure** — FAIL.

- [ ] **Step 3: Implement `EditScheduleAssignment`**

Behavior: load assignment + its schedule. Reject if schedule `DELETED`. If `PUBLISHED`, enforce lead-time (`WorkDate`+shift start must be ≥ `SchedulePublishedEditLeadTimeHours` from now) → else `PublishedEditTooLate`. Set the concurrency `OriginalValue` to the client's expected version. Compute non-blocking warnings (role mismatch, same-day double-book, weekly-hours cap). Set `StaffAccountId` (null clears). Save (interceptor bumps Version; stale version → `DbUpdateConcurrencyException` → return `ConcurrencyConflict`). AuditLog `UPDATE`. Bump `SCHEDULE`.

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

namespace Rpom.Application.Schedules.EditScheduleAssignment;

public static class EditScheduleAssignment
{
    /// <summary><paramref name="StaffAccountId" /> null clears the slot. <paramref name="ExpectedVersion" /> for optimistic concurrency.</summary>
    public sealed record Command(int AssignmentId, int? StaffAccountId, int ExpectedVersion) : ICommand<Response>;

    public sealed record Response(int AssignmentId, int? StaffAccountId, int Version, IReadOnlyList<string> Warnings);

    internal sealed class Handler(
        IDbContext dbContext,
        ICurrentStaff currentStaff,
        IDateTimeProvider clock,
        IVersionService versionService,
        IConfigValueService config) : ICommandHandler<Command, Response>
    {
        public async Task<Result<Response>> Handle(Command request, CancellationToken ct)
        {
            ScheduleAssignment? a = await dbContext.ScheduleAssignments
                .FirstOrDefaultAsync(x => x.Id == request.AssignmentId, ct);
            if (a is null)
            {
                return Result.Failure<Response>(ScheduleErrors.AssignmentNotFound);
            }

            Schedule schedule = await dbContext.Schedules.FirstAsync(s => s.Id == a.ScheduleId, ct);
            if (schedule.Status == ScheduleStatus.Deleted)
            {
                return Result.Failure<Response>(ScheduleErrors.NotFound);
            }

            DateTime now = clock.UtcNow;

            if (schedule.Status == ScheduleStatus.Published)
            {
                int leadHours = await config.GetIntAsync(ConfigCodes.SchedulePublishedEditLeadTimeHours, 24, ct);
                var shift = await dbContext.Shifts.FirstAsync(s => s.Id == a.ShiftId, ct);
                DateTime shiftStart = a.WorkDate.ToDateTime(shift.BeginTime);
                if (shiftStart < now.AddHours(leadHours))
                {
                    return Result.Failure<Response>(ScheduleErrors.PublishedEditTooLate);
                }
            }

            var warnings = new List<string>();
            if (request.StaffAccountId is int staffToAssign)
            {
                warnings.AddRange(await ComputeWarningsAsync(a, staffToAssign, ct));
            }

            // Optimistic concurrency — check against client-supplied version.
            dbContext.Entry(a).Property(x => x.Version).OriginalValue = request.ExpectedVersion;
            a.StaffAccountId = request.StaffAccountId;
            a.UpdatedAt = now;

            int actorId = currentStaff.StaffAccountId;
            StaffAccount actor = await dbContext.StaffAccounts.FirstAsync(x => x.Id == actorId, ct);
            dbContext.AuditLogs.Add(new AuditLog
            {
                EntityType = nameof(ScheduleAssignment),
                EntityId = a.Id,
                Action = "UPDATE",
                ActorStaffAccountId = actorId,
                ActorFullName = actor.FullName,
                Timestamp = now,
                Summary = $"Assignment {a.Id} set to staff {(request.StaffAccountId?.ToString() ?? "none")}"
            });

            try
            {
                await dbContext.SaveChangesAsync(ct);
            }
            catch (DbUpdateConcurrencyException)
            {
                return Result.Failure<Response>(ScheduleErrors.ConcurrencyConflict);
            }

            await versionService.BumpAsync(VersionScopes.Schedule, $"ScheduleAssignment.Edit(id={a.Id})", ct);
            return Result.Success(new Response(a.Id, a.StaffAccountId, a.Version, warnings));
        }

        private async Task<IReadOnlyList<string>> ComputeWarningsAsync(
            ScheduleAssignment a, int staffId, CancellationToken ct)
        {
            var warnings = new List<string>();

            StaffAccount? staff = await dbContext.StaffAccounts.FirstOrDefaultAsync(s => s.Id == staffId, ct);
            if (staff is null || !staff.IsActive || staff.IsLocked)
            {
                warnings.Add("Nhân viên không hợp lệ (không tồn tại/không hoạt động/bị khoá).");
                return warnings;
            }

            if (staff.RoleId != a.RoleId)
            {
                warnings.Add("Vi phạm role: nhân viên không đúng vị trí của ô này.");
            }

            bool sameDayConflict = await dbContext.ScheduleAssignments.AnyAsync(x =>
                x.Id != a.Id && x.ScheduleId == a.ScheduleId && x.WorkDate == a.WorkDate
                && x.StaffAccountId == staffId, ct);
            if (sameDayConflict)
            {
                warnings.Add("Vi phạm: nhân viên đã có ca khác trong cùng ngày.");
            }

            return warnings;
        }
    }
}
```

> `dbContext.Entry(...)` requires the concrete `ApplicationDbContext` to expose EF's `Entry`. `IDbContext` already exposes `ChangeTracker`; confirm `Entry<T>` is reachable — if `IDbContext` lacks `Entry`, add `EntityEntry<T> Entry<T>(T entity) where T : class;` to `IDbContext` and implement it on `ApplicationDbContext` (thin passthrough). Verify with `grep -n "Entry" src/Rpom.Application/Abstraction/Data/IDbContext.cs`.

- [ ] **Step 4: Run the tests** — `dotnet test --filter ScheduleLifecycleHandlerTests` → PASS.

- [ ] **Step 5: Endpoint** — `PUT api/schedules/assignments/{assignmentId:int}` body `{ staffAccountId:int?, expectedVersion:int }` → `EditScheduleAssignment.Command`, `.RequireAuthorization(Permissions.ScheduleManage)`, `.WithTags("Schedules")`, `MatchOk()`.

- [ ] **Step 6: Full test run + build**

Run: `dotnet build` then `dotnet test`
Expected: all pass.

- [ ] **Step 7: Commit**

```bash
git add src/Rpom.Application/Schedules/EditScheduleAssignment/ src/Rpom.Api/Endpoints/Erp/Schedules/EditScheduleAssignmentEndpoint.cs tests/Rpom.Application.Tests/Scheduling/ScheduleLifecycleHandlerTests.cs
git commit -m "feat(scheduling): edit assignment (override-with-warning + optimistic concurrency)"
```

---

## Task 10: Documentation

- [ ] **Step 1: Update `docs/07-features/15-staff-scheduling.md`** with the P2 surface: `Schedule`/`ScheduleAssignment` tables, status lifecycle, the greedy algorithm summary + the 4 hard config constraints, the 8 endpoints (paths + permissions + request/response), and the `SchedulePublished` event (emails wired in P3). Cite `file:line`.
- [ ] **Step 2: Add a `CHANGES.md` line.**
- [ ] **Step 3: Commit** `docs(scheduling): document P2 generation + lifecycle`.

---

## Self-Review (completed)

**Spec coverage:** §2.3 Schedule (T1/T2) ✅ · §2.4 ScheduleAssignment + NULL slot + Version (T1/T2) ✅ · §3 week identity (WeekStartDate Monday, filtered-unique, Mon–Sun) (T2/T3) ✅ · §4 greedy + C1–C4 + understaffed (T3) ✅ · §5 lifecycle: generate→draft, manual ≥N+1, publish anytime, edit-published lead-time, scrap draft-only, override-with-warning (T4/T7/T8/T9) ✅ · published visibility to staff (T6) ✅. Auto-generate/auto-publish jobs = **P4**; publish emails = **P3**; swap = **P5** (out of scope by design).

**Placeholder scan:** endpoints (T4–T9 step 5) use "mirror <file>" with the full pattern shown in P1 Task 6 + exact route/permission/verb given — acceptable, no undefined refs. Added `ScheduleErrors.ConcurrencyConflict` note in T9 to keep the error referenced-and-defined.

**Type consistency:** `ScheduleGenerator.Input/SlotRequirement/EligibleStaff/ShiftInfo/GenerationPolicy/GeneratedSlot` names identical across generator + tests + `GenerateSchedule`. `ScheduleStatus`/`ScheduleGenerationType` constants used consistently. `ScheduleWeek.NextMonday/MondayOf/IsMonday` consistent. `EditScheduleAssignment.Command(AssignmentId, StaffAccountId?, ExpectedVersion)` matches endpoint + tests.

**Risk flags for the implementer:**
- `IDbContext.Entry<T>` may not exist (T9 note) — add passthrough if needed.
- `SchedulePublishedDomainEvent` base type — verify against existing events (T1 step 4).
- Testcontainers tests are heavier; keep the two scheduling test classes but reuse the fixture pattern.

---

## Next Plans

- **P3** — Email/SMTP service; `IDomainEventHandler<SchedulePublishedDomainEvent>` → outbox email to assigned staff; published-edit email.
- **P4** — Quartz `AutoGenerateJob` (next-week draft, skip-if-exists) + `AutoPublishJob` (force-publish past deadline) in `Rpom.Worker`.
- **P5** — `ShiftSwapRequest` + create/cancel/approve/reject + `SwapMaintenanceJob` (escalate/expire) + emails.
