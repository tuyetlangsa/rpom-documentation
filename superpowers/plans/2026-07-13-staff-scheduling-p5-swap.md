# Staff Scheduling — P5 Shift Swap Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans. Steps use `- [ ]`. **Prerequisites: P1–P4 merged.**

**Goal:** Staff request a shift swap against a specific same-role colleague assignment; the Manager approves (both assignments swap staff) or rejects; a daily job escalates soon-to-expire pending requests by email and expires overdue ones. All notifications by email (P3 `IEmailSender`).

**Architecture:** New `ShiftSwapRequest` aggregate. Manager-only approval (no peer-accept). Swap only between same-role assignments belonging to different staff. Optimistic concurrency: the two assignment `Version`s are captured at request creation; approval fails if either changed since. `EarliestShiftStartAt` is denormalized on the request to drive lead-time, escalation, and expiry cheaply. Emails ride the P3 outbox path (`SwapRequestCreatedDomainEvent` → Manager; `SwapReviewedDomainEvent` → both staff); escalation emails are sent directly from the maintenance job (background, no user transaction).

**Tech Stack:** as P1–P4.

**Spec:** `docs/06-design-history/specs/2026-07-13-staff-scheduling-design.md` §2.5, §3-swap, §5-C, §7 (SwapMaintenance).

**Verified patterns:** entity/EF/migration (P2 Task 1-2); optimistic `Version` via `OriginalValue` + `DbUpdateConcurrencyException` (P2 Task 9); domain-event email handler + DI (P3 Task 4); Quartz job + config + command (P4 Task 5).

---

## File Structure

**Create — Domain (`src/Rpom.Domain/Scheduling/`):** `ShiftSwapRequest.cs`, `SwapStatus.cs`, `ShiftSwapRequestErrors.cs`, `SwapRequestCreatedDomainEvent.cs`, `SwapReviewedDomainEvent.cs`.
**Create — Infrastructure:** `Database/Configurations/Scheduling/ShiftSwapRequestConfiguration.cs`; `Scheduling/SwapRequestCreatedEmailHandler.cs`, `Scheduling/SwapReviewedEmailHandler.cs`; `Scheduling/SwapMaintenanceJob.cs` + `ConfigureSwapMaintenanceJob.cs`.
**Create — Application (`src/Rpom.Application/SwapRequests/<UseCase>/`):** `CreateSwapRequest`, `CancelSwapRequest`, `ApproveSwapRequest`, `RejectSwapRequest`, `ListSwapRequests`, `RunSwapMaintenance`.
**Create — Api (`src/Rpom.Api/Endpoints/Erp/SwapRequests/`):** `{Create,Cancel,Approve,Reject,List}SwapRequestEndpoint.cs`.
**Create — Tests:** `tests/Rpom.Application.Tests/Scheduling/SwapRequestHandlerTests.cs`, `SwapMaintenanceTests.cs`.
**Modify:** `IDbContext.cs` + `ApplicationDbContext.cs` (DbSet); `DependencyInjection.cs` (2 email handlers + job config).

---

## Task 1: Domain entity, status, errors, events

- [ ] **Step 1: `SwapStatus.cs`**

```csharp
namespace Rpom.Domain.Scheduling;

public static class SwapStatus
{
    public const string Pending = "PENDING";
    public const string Approved = "APPROVED";
    public const string Rejected = "REJECTED";
    public const string Cancelled = "CANCELLED";
    public const string Expired = "EXPIRED";
}
```

- [ ] **Step 2: `ShiftSwapRequest.cs`**

```csharp
using Rpom.Domain.Common;

namespace Rpom.Domain.Scheduling;

/// <summary>
///     A staff request to swap their assignment with a same-role colleague's assignment.
///     Manager-approved (no peer-accept). Assignment versions captured at creation so approval
///     fails if either was changed while pending.
/// </summary>
public class ShiftSwapRequest : Entity
{
    public int Id { get; set; }

    public int RequesterStaffAccountId { get; set; }
    public int RequesterAssignmentId { get; set; }
    public int RequesterAssignmentVersion { get; set; }

    public int TargetAssignmentId { get; set; }
    public int TargetStaffAccountId { get; set; }
    public int TargetAssignmentVersion { get; set; }

    /// <summary>MIN shift-start of the two assignments — drives lead-time, escalation, expiry.</summary>
    public DateTime EarliestShiftStartAt { get; set; }

    public string Status { get; set; } = SwapStatus.Pending;
    public int? ReviewedByStaffAccountId { get; set; }
    public string? ReviewNote { get; set; }
    public DateTime? ReviewedAt { get; set; }
    public DateTime? EscalationEmailSentAt { get; set; }

    public DateTime CreatedAt { get; set; }
    public DateTime UpdatedAt { get; set; }
}
```

- [ ] **Step 3: `ShiftSwapRequestErrors.cs`**

```csharp
using Rpom.Domain.Common;

namespace Rpom.Domain.Scheduling;

public static class ShiftSwapRequestErrors
{
    public static readonly Error NotFound = Error.NotFound("Swap.NotFound", "Không tìm thấy yêu cầu đổi ca.");
    public static readonly Error RequesterAssignmentNotFound = Error.NotFound("Swap.RequesterAssignmentNotFound", "Không tìm thấy ca của bạn.");
    public static readonly Error TargetAssignmentNotFound = Error.NotFound("Swap.TargetAssignmentNotFound", "Không tìm thấy ca cần đổi.");
    public static readonly Error NotOwnAssignment = Error.Validation("Swap.NotOwnAssignment", "Ca nguồn không thuộc về bạn.");
    public static readonly Error SameStaff = Error.Validation("Swap.SameStaff", "Không thể đổi ca với chính mình.");
    public static readonly Error RoleMismatch = Error.Validation("Swap.RoleMismatch", "Chỉ đổi được giữa 2 ca cùng vị trí (role).");
    public static readonly Error NotPublished = Error.Validation("Swap.NotPublished", "Chỉ đổi ca trên lịch đã published.");
    public static readonly Error LeadTimeTooLate = Error.Validation("Swap.LeadTimeTooLate", "Đã quá hạn tạo yêu cầu đổi ca cho ca này.");
    public static readonly Error AlreadyPending = Error.Conflict("Swap.AlreadyPending", "Đã có yêu cầu đổi ca đang chờ cho ca này.");
    public static readonly Error NotPending = Error.Conflict("Swap.NotPending", "Yêu cầu không còn ở trạng thái chờ.");
    public static readonly Error NotRequester = Error.Validation("Swap.NotRequester", "Chỉ người tạo mới huỷ được.");
    public static readonly Error AssignmentChanged = Error.Conflict("Swap.AssignmentChanged", "Ca đã thay đổi từ khi tạo yêu cầu, vui lòng tải lại.");
}
```

- [ ] **Step 4: Events**

```csharp
using Rpom.Domain.Common;
namespace Rpom.Domain.Scheduling;

public sealed record SwapRequestCreatedDomainEvent(int SwapRequestId) : DomainEvent;
public sealed record SwapReviewedDomainEvent(int SwapRequestId, bool Approved) : DomainEvent;
```

- [ ] **Step 5: Build + commit** — `dotnet build`; `git commit -m "feat(scheduling): ShiftSwapRequest entity, status, errors, events"`.

---

## Task 2: EF config + DbSet + migration

- [ ] **Step 1: `ShiftSwapRequestConfiguration.cs`**

```csharp
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Rpom.Domain.Scheduling;

namespace Rpom.Infrastructure.Database.Configurations.Scheduling;

internal sealed class ShiftSwapRequestConfiguration : IEntityTypeConfiguration<ShiftSwapRequest>
{
    public void Configure(EntityTypeBuilder<ShiftSwapRequest> builder)
    {
        builder.HasKey(x => x.Id);

        builder.Property(x => x.Status).IsRequired().HasMaxLength(20).HasDefaultValue(SwapStatus.Pending);
        builder.Property(x => x.ReviewNote).HasMaxLength(500);
        builder.Property(x => x.CreatedAt).HasDefaultValueSql("now()");
        builder.Property(x => x.UpdatedAt).HasDefaultValueSql("now()");

        builder.ToTable(t => t.HasCheckConstraint(
            "ck_shift_swap_request_status",
            "status IN ('PENDING', 'APPROVED', 'REJECTED', 'CANCELLED', 'EXPIRED')"));

        builder.HasIndex(x => x.Status);
        builder.HasIndex(x => x.RequesterStaffAccountId);
        builder.HasIndex(x => new { x.Status, x.EarliestShiftStartAt }); // maintenance-job scan

        builder.HasOne<Rpom.Domain.Scheduling.ScheduleAssignment>()
            .WithMany().HasForeignKey(x => x.RequesterAssignmentId).OnDelete(DeleteBehavior.Restrict);
        builder.HasOne<Rpom.Domain.Scheduling.ScheduleAssignment>()
            .WithMany().HasForeignKey(x => x.TargetAssignmentId).OnDelete(DeleteBehavior.Restrict);
        builder.HasOne<Rpom.Domain.Access.StaffAccount>()
            .WithMany().HasForeignKey(x => x.RequesterStaffAccountId).OnDelete(DeleteBehavior.Restrict);
        builder.HasOne<Rpom.Domain.Access.StaffAccount>()
            .WithMany().HasForeignKey(x => x.TargetStaffAccountId).OnDelete(DeleteBehavior.Restrict);
    }
}
```

- [ ] **Step 2: DbSet** in `IDbContext.cs` + `ApplicationDbContext.cs`: `DbSet<Rpom.Domain.Scheduling.ShiftSwapRequest> ShiftSwapRequests`.

- [ ] **Step 3: Migration** — `dotnet ef migrations add AddShiftSwapRequest --project src/Rpom.Infrastructure --startup-project src/Rpom.Api`. Review `Up()`; `dotnet build`.

- [ ] **Step 4: Commit** — `git commit -m "feat(scheduling): EF config + migration for ShiftSwapRequest"`.

---

## Task 3: CreateSwapRequest

**Files:** `src/Rpom.Application/SwapRequests/CreateSwapRequest/CreateSwapRequest.cs`; endpoint; `SwapRequestHandlerTests.cs`.

- [ ] **Step 1: Failing tests** — fixture (Testcontainers): a PUBLISHED schedule with two same-role cashier assignments on different future dates, assigned to staff A and B. Tests: (a) valid create → pending + `EarliestShiftStartAt` set + event; (b) target different role → `Swap.RoleMismatch`; (c) requester assignment not owned by caller → `Swap.NotOwnAssignment`; (d) target is same staff → `Swap.SameStaff`; (e) too close to shift (now > earliest − leadtime) → `Swap.LeadTimeTooLate`; (f) duplicate pending → `Swap.AlreadyPending`.

- [ ] **Step 2: Run to verify failure** → FAIL.

- [ ] **Step 3: Implement**

```csharp
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Configuration;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Application.Abstraction.User;
using Rpom.Application.Abstraction.Versioning;
using Rpom.Application.Configuration;
using Rpom.Domain.Common;
using Rpom.Domain.Scheduling;

namespace Rpom.Application.SwapRequests.CreateSwapRequest;

public static class CreateSwapRequest
{
    public sealed record Command(int RequesterAssignmentId, int TargetAssignmentId) : ICommand<Response>;
    public sealed record Response(int Id, string Status, DateTime EarliestShiftStartAt);

    internal sealed class Handler(
        IDbContext db,
        ICurrentStaff currentStaff,
        IDateTimeProvider clock,
        IVersionService versionService,
        IConfigValueService config) : ICommandHandler<Command, Response>
    {
        public async Task<Result<Response>> Handle(Command request, CancellationToken ct)
        {
            int me = currentStaff.StaffAccountId;

            ScheduleAssignment? mine = await db.ScheduleAssignments.FirstOrDefaultAsync(a => a.Id == request.RequesterAssignmentId, ct);
            if (mine is null) return Result.Failure<Response>(ShiftSwapRequestErrors.RequesterAssignmentNotFound);

            ScheduleAssignment? target = await db.ScheduleAssignments.FirstOrDefaultAsync(a => a.Id == request.TargetAssignmentId, ct);
            if (target is null) return Result.Failure<Response>(ShiftSwapRequestErrors.TargetAssignmentNotFound);

            if (mine.StaffAccountId != me) return Result.Failure<Response>(ShiftSwapRequestErrors.NotOwnAssignment);
            if (target.StaffAccountId == me || target.StaffAccountId is null) return Result.Failure<Response>(ShiftSwapRequestErrors.SameStaff);
            if (mine.RoleId != target.RoleId) return Result.Failure<Response>(ShiftSwapRequestErrors.RoleMismatch);

            // Both must be on a PUBLISHED schedule.
            bool bothPublished = await db.Schedules.CountAsync(s =>
                (s.Id == mine.ScheduleId || s.Id == target.ScheduleId) && s.Status == ScheduleStatus.Published, ct) == 2
                || (mine.ScheduleId == target.ScheduleId &&
                    await db.Schedules.AnyAsync(s => s.Id == mine.ScheduleId && s.Status == ScheduleStatus.Published, ct));
            if (!bothPublished) return Result.Failure<Response>(ShiftSwapRequestErrors.NotPublished);

            // earliest shift start of the two assignments
            var shiftIds = new[] { mine.ShiftId, target.ShiftId };
            var shifts = await db.Shifts.Where(s => shiftIds.Contains(s.Id)).ToDictionaryAsync(s => s.Id, s => s.BeginTime, ct);
            DateTime mineStart = mine.WorkDate.ToDateTime(shifts[mine.ShiftId]);
            DateTime targetStart = target.WorkDate.ToDateTime(shifts[target.ShiftId]);
            DateTime earliest = mineStart < targetStart ? mineStart : targetStart;

            int leadHours = await config.GetIntAsync(ConfigCodes.ScheduleSwapRequestLeadTimeHours, 24, ct);
            DateTime now = clock.UtcNow;
            if (now > earliest.AddHours(-leadHours)) return Result.Failure<Response>(ShiftSwapRequestErrors.LeadTimeTooLate);

            bool dupe = await db.ShiftSwapRequests.AnyAsync(r =>
                r.Status == SwapStatus.Pending &&
                (r.RequesterAssignmentId == mine.Id || r.TargetAssignmentId == mine.Id ||
                 r.RequesterAssignmentId == target.Id || r.TargetAssignmentId == target.Id), ct);
            if (dupe) return Result.Failure<Response>(ShiftSwapRequestErrors.AlreadyPending);

            var swap = new ShiftSwapRequest
            {
                RequesterStaffAccountId = me,
                RequesterAssignmentId = mine.Id,
                RequesterAssignmentVersion = mine.Version,
                TargetAssignmentId = target.Id,
                TargetStaffAccountId = target.StaffAccountId!.Value,
                TargetAssignmentVersion = target.Version,
                EarliestShiftStartAt = earliest,
                Status = SwapStatus.Pending,
                CreatedAt = now,
                UpdatedAt = now
            };
            swap.Raise(new SwapRequestCreatedDomainEvent(swap.Id)); // handler resolves recipient after Id known? see note
            db.ShiftSwapRequests.Add(swap);
            await db.SaveChangesAsync(ct);
            await versionService.BumpAsync(VersionScopes.Schedule, $"Swap.Create(id={swap.Id})", ct);

            return Result.Success(new Response(swap.Id, swap.Status, swap.EarliestShiftStartAt));
        }
    }
}
```

> **Event-Id ordering note:** `swap.Id` is 0 until saved. Raise the event with the entity reference so the Id is correct after save — either move `swap.Raise(new SwapRequestCreatedDomainEvent(swap.Id))` to **after** `SaveChangesAsync` + a second save, OR (cleaner) raise it after the first save: add to context, `SaveChangesAsync`, then `swap.Raise(...)`, then `SaveChangesAsync` again (mirrors how `CreateShift` does its two-phase save for AuditLog). Use the two-save pattern for a correct Id.

- [ ] **Step 4: Run tests** → PASS. **Endpoint**: `POST api/swap-requests` body `{ requesterAssignmentId, targetAssignmentId }`, `.RequireAuthorization(Permissions.SwapRequest)`, `.WithTags("SwapRequests")`, `MatchCreated`. **Build + commit** `feat(scheduling): create swap request`.

---

## Task 4: CancelSwapRequest

- [ ] **Step 1: Failing tests** — (a) requester cancels own pending → `CANCELLED`; (b) non-requester → `Swap.NotRequester`; (c) non-pending → `Swap.NotPending`.
- [ ] **Step 2: verify failure.**
- [ ] **Step 3: Implement** `CreateSwapRequest`-sibling: `Command(int Id) : ICommand`; load; if `RequesterStaffAccountId != currentStaff.StaffAccountId` → `NotRequester`; if `Status != Pending` → `NotPending`; set `Status = Cancelled`, `UpdatedAt = now`; save; bump. `ICommand` (non-generic).
- [ ] **Step 4: tests PASS. Endpoint** `POST api/swap-requests/{id:int}/cancel`, `Permissions.SwapRequest`, `MatchNoContent`. **Commit** `feat(scheduling): cancel swap request`.

---

## Task 5: ApproveSwapRequest (swap both assignments, optimistic on stored versions)

- [ ] **Step 1: Failing tests** — (a) approve pending → both assignments' `StaffAccountId` swapped, status `APPROVED`, event raised; (b) an assignment edited since creation (bump its Version) → approve returns `Swap.AssignmentChanged`; (c) non-pending → `Swap.NotPending`.

- [ ] **Step 2: verify failure.**

- [ ] **Step 3: Implement**

```csharp
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Application.Abstraction.User;
using Rpom.Application.Abstraction.Versioning;
using Rpom.Domain.Common;
using Rpom.Domain.Scheduling;

namespace Rpom.Application.SwapRequests.ApproveSwapRequest;

public static class ApproveSwapRequest
{
    public sealed record Command(int Id) : ICommand;

    internal sealed class Handler(
        IDbContext db, ICurrentStaff currentStaff, IDateTimeProvider clock, IVersionService versionService)
        : ICommandHandler<Command>
    {
        public async Task<Result> Handle(Command request, CancellationToken ct)
        {
            ShiftSwapRequest? swap = await db.ShiftSwapRequests.FirstOrDefaultAsync(x => x.Id == request.Id, ct);
            if (swap is null) return Result.Failure(ShiftSwapRequestErrors.NotFound);
            if (swap.Status != SwapStatus.Pending) return Result.Failure(ShiftSwapRequestErrors.NotPending);

            ScheduleAssignment? a = await db.ScheduleAssignments.FirstOrDefaultAsync(x => x.Id == swap.RequesterAssignmentId, ct);
            ScheduleAssignment? b = await db.ScheduleAssignments.FirstOrDefaultAsync(x => x.Id == swap.TargetAssignmentId, ct);
            if (a is null || b is null) return Result.Failure(ShiftSwapRequestErrors.NotFound);

            // Detect change-since-request: current Version must match the captured version.
            if (a.Version != swap.RequesterAssignmentVersion || b.Version != swap.TargetAssignmentVersion)
            {
                return Result.Failure(ShiftSwapRequestErrors.AssignmentChanged);
            }

            DateTime now = clock.UtcNow;
            (a.StaffAccountId, b.StaffAccountId) = (b.StaffAccountId, a.StaffAccountId);
            a.UpdatedAt = now;
            b.UpdatedAt = now;

            swap.Status = SwapStatus.Approved;
            swap.ReviewedByStaffAccountId = currentStaff.StaffAccountId;
            swap.ReviewedAt = now;
            swap.UpdatedAt = now;
            swap.Raise(new SwapReviewedDomainEvent(swap.Id, true));

            try
            {
                await db.SaveChangesAsync(ct);
            }
            catch (DbUpdateConcurrencyException)
            {
                return Result.Failure(ShiftSwapRequestErrors.AssignmentChanged);
            }

            await versionService.BumpAsync(VersionScopes.Schedule, $"Swap.Approve(id={swap.Id})", ct);
            return Result.Success();
        }
    }
}
```

> `ConcurrencyVersionInterceptor` bumps `a.Version`/`b.Version` on modify. If another writer edits between our read and save, `DbUpdateConcurrencyException` is raised (handled). The explicit `Version != captured` check covers changes that happened while the request sat pending (already committed by then).

- [ ] **Step 4: tests PASS. Endpoint** `POST api/swap-requests/{id:int}/approve`, `.RequireAuthorization(Permissions.SwapApprove)`, `.WithTags("SwapRequests")`, `MatchNoContent`. **Commit** `feat(scheduling): approve swap request (swap assignments + optimistic guard)`.

---

## Task 6: RejectSwapRequest

- [ ] **Step 1: Failing tests** — (a) reject pending with note → `REJECTED`, `ReviewNote` set, event(false) raised; (b) non-pending → `Swap.NotPending`.
- [ ] **Step 2: verify failure.**
- [ ] **Step 3: Implement** — `Command(int Id, string? Note) : ICommand`; load; require pending; set `Status = Rejected`, `ReviewedByStaffAccountId`, `ReviewNote = Note`, `ReviewedAt`, `UpdatedAt`; `swap.Raise(new SwapReviewedDomainEvent(swap.Id, false))`; save; bump. (No assignment change.)
- [ ] **Step 4: tests PASS. Endpoint** `POST api/swap-requests/{id:int}/reject` body `{ note?:string }`, `Permissions.SwapApprove`, `MatchNoContent`. **Commit** `feat(scheduling): reject swap request`.

---

## Task 7: ListSwapRequests (manager all/pending + staff own)

- [ ] **Step 1: Failing tests** — manager query returns pending; staff `mine` query returns only own (as requester or target).
- [ ] **Step 2: verify failure.**
- [ ] **Step 3: Implement** `ListSwapRequests` with `Query(string? Status, bool Mine)` : `IQuery<IReadOnlyList<Response>>`. `Response(int Id, int RequesterStaffAccountId, string RequesterName, int TargetStaffAccountId, string TargetName, DateTime EarliestShiftStartAt, string Status, DateTime CreatedAt)`. When `Mine`, filter `RequesterStaffAccountId == currentStaff || TargetStaffAccountId == currentStaff` (inject `ICurrentStaff`). Optional `Status` filter. Join `StaffAccount` twice for names. Order by `CreatedAt` desc.
- [ ] **Step 4: tests PASS. Endpoints**:
  - `GET api/swap-requests?status=` (manager view) `.RequireAuthorization(Permissions.SwapApprove)`.
  - `GET api/swap-requests/mine?status=` (staff view, `Mine=true`) `.RequireAuthorization(Permissions.SwapRequest)`.
  Both `.WithTags("SwapRequests")`, `MatchOk`. **Commit** `feat(scheduling): list swap requests (manager + staff)`.

---

## Task 8: Swap email handlers

- [ ] **Step 1: `SwapRequestCreatedEmailHandler`** (Infrastructure) — on `SwapRequestCreatedDomainEvent`, load the swap; email every active `StaffAccount` whose `Role.Code == "MANAGER"` with a non-empty email ("Có yêu cầu đổi ca mới cần duyệt"). Mirror P3 Task 4 handler + DI registration (concrete + `IdempotentDomainEventHandler` decorator).

- [ ] **Step 2: `SwapReviewedEmailHandler`** — on `SwapReviewedDomainEvent`, load the swap; email requester + target (both, if they have emails) with approved/rejected wording (include `ReviewNote` when rejected). Mirror P3 pattern + DI.

- [ ] **Step 3: Tests** — extend `SwapRequestHandlerTests`: create → manager email handler sends to seeded manager; approve → reviewed handler sends to A + B. Use `IEmailSender` substitute. **Build.**

- [ ] **Step 4: Commit** `feat(scheduling): swap created + reviewed email notifications`.

---

## Task 9: SwapMaintenance (escalate + expire) + Quartz job

**Files:** `RunSwapMaintenance/RunSwapMaintenance.cs`; `SwapMaintenanceJob.cs` + `ConfigureSwapMaintenanceJob.cs`; `SwapMaintenanceTests.cs`.

- [ ] **Step 1: Failing tests**
  - Escalate: a pending swap whose `EarliestShiftStartAt` is within `SwapEscalationLeadTimeHours` and `EscalationEmailSentAt` null → after run, `EscalationEmailSentAt` set and `IEmailSender` called for manager + A + B; running again does not re-send.
  - Expire: a pending swap whose `EarliestShiftStartAt <= now` → status `EXPIRED`.

- [ ] **Step 2: verify failure.**

- [ ] **Step 3: Implement `RunSwapMaintenance`**

```csharp
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Configuration;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Email;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Application.Configuration;
using Rpom.Domain.Common;
using Rpom.Domain.Scheduling;

namespace Rpom.Application.SwapRequests.RunSwapMaintenance;

public static class RunSwapMaintenance
{
    public sealed record Command : ICommand<Response>;
    public sealed record Response(int Escalated, int Expired);

    internal sealed class Handler(
        IDbContext db, IDateTimeProvider clock, IConfigValueService config, IEmailSender email)
        : ICommandHandler<Command, Response>
    {
        public async Task<Result<Response>> Handle(Command request, CancellationToken ct)
        {
            DateTime now = clock.UtcNow;
            int escalationHours = await config.GetIntAsync(ConfigCodes.ScheduleSwapEscalationLeadTimeHours, 24, ct);
            DateTime escalateBefore = now.AddHours(escalationHours);

            // 1. Escalate: pending, within window, not yet emailed.
            List<ShiftSwapRequest> toEscalate = await db.ShiftSwapRequests
                .Where(r => r.Status == SwapStatus.Pending
                            && r.EscalationEmailSentAt == null
                            && r.EarliestShiftStartAt > now
                            && r.EarliestShiftStartAt <= escalateBefore)
                .ToListAsync(ct);

            foreach (ShiftSwapRequest r in toEscalate)
            {
                await SendEscalationAsync(r, ct);
                r.EscalationEmailSentAt = now;
                r.UpdatedAt = now;
            }

            // 2. Expire: pending whose earliest shift has arrived/passed.
            List<ShiftSwapRequest> toExpire = await db.ShiftSwapRequests
                .Where(r => r.Status == SwapStatus.Pending && r.EarliestShiftStartAt <= now)
                .ToListAsync(ct);

            foreach (ShiftSwapRequest r in toExpire)
            {
                r.Status = SwapStatus.Expired;
                r.UpdatedAt = now;
            }

            await db.SaveChangesAsync(ct);
            return Result.Success(new Response(toEscalate.Count, toExpire.Count));
        }

        private async Task SendEscalationAsync(ShiftSwapRequest r, CancellationToken ct)
        {
            // Recipients: managers + requester + target (those with emails).
            List<string> emails = await (
                from st in db.StaffAccounts
                join role in db.Roles on st.RoleId equals role.Id
                where st.Email != null && st.Email != ""
                      && (role.Code == "MANAGER" || st.Id == r.RequesterStaffAccountId || st.Id == r.TargetStaffAccountId)
                select st.Email!)
                .Distinct().ToListAsync(ct);

            var messages = emails.Select(e => new EmailMessage(
                e, "Yêu cầu đổi ca sắp hết hạn",
                $"Yêu cầu đổi ca #{r.Id} sẽ hết hạn lúc {r.EarliestShiftStartAt:dd/MM/yyyy HH:mm} nếu chưa được duyệt. Vui lòng xử lý."));
            await email.SendManyAsync(messages, ct);
        }
    }
}
```

- [ ] **Step 4: Quartz job** — `SwapMaintenanceJob` (`IJob` → `sender.Send(new RunSwapMaintenance.Command())`, logs `Escalated`/`Expired`) + `ConfigureSwapMaintenanceJob` (interval every 60 minutes) + `services.ConfigureOptions<Scheduling.ConfigureSwapMaintenanceJob>();` in DI. Mirror P4 Task 5.

- [ ] **Step 5: Run tests + full build** — `dotnet test`, `dotnet build`. **Commit** `feat(scheduling): swap escalation + expiry maintenance job`.

---

## Task 10: Documentation

- [ ] Update `docs/07-features/15-staff-scheduling.md` (swap state machine, same-role rule, lead-time/escalation/expiry, endpoints + permissions, email events), `CHANGES.md`. Commit `docs(scheduling): document P5 swap`.

---

## Self-Review (completed)

**Spec coverage:** §2.5 entity incl. same-role + versions + earliest (T1/T2) ✅ · create with lead-time + same-role + not-own + dupe guards (T3) ✅ · cancel (T4) ✅ · manager-only approve swapping both assignments + change-since-pending guard (T5) ✅ · reject + note (T6) ✅ · list manager/staff (T7) ✅ · emails: created→manager, reviewed→A&B, escalation→manager+A&B (T8/T9) ✅ · expire when earliest passes (T9) ✅ · Quartz maintenance job (T9) ✅.

**Placeholder scan:** T4/T6/T7 handlers + all endpoints + T8 handlers are "mirror <fully-shown sibling>" with concrete verbs/routes/permissions — no undefined refs. T3 flags the event-Id two-save ordering explicitly.

**Type consistency:** `SwapStatus.*` constants, `ShiftSwapRequestErrors.*` codes match test assertions. `SwapRequestCreatedDomainEvent(SwapRequestId)` / `SwapReviewedDomainEvent(SwapRequestId, Approved)` consistent across raise + handlers. `EarliestShiftStartAt` used consistently in create + maintenance queries. `RunSwapMaintenance.Response(Escalated, Expired)` matches job log.

**Risk flags:** (1) event-Id ordering in Create (T3 note — use two-save). (2) approve mutates two rows in one save; `ConcurrencyVersionInterceptor` bumps both — verify the captured-version guard + exception path both work in the integration test. (3) manager-recipient resolution assumes Role.Code "MANAGER"; confirm seeded role code.
