# Staff Scheduling — P3 Email Service Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans. Steps use `- [ ]`. **Prerequisites: P1 + P2 merged.**

**Goal:** Build a reusable SMTP `IEmailSender` and wire the first outbox-backed domain-event consumer so that publishing a schedule emails each assigned staff member, and editing a published schedule emails the affected staff.

**Architecture:** `IEmailSender` abstraction (Application) + `SmtpEmailSender` (Infrastructure, built-in `System.Net.Mail`, config-driven, dependency-free). Email is sent **after commit, re-delivery-safe** via the existing Outbox: `SchedulePublishedDomainEvent` (raised in P2) is dispatched by `ProcessOutboxJob` to a new `IDomainEventHandler` that loads recipients and sends. This is the **first** domain-event handler in the codebase, so the DI wiring task carries the main risk and has explicit verify steps.

**Tech Stack:** ASP.NET Core 10, `System.Net.Mail.SmtpClient`, EF Core, Quartz (existing outbox job), xUnit + NSubstitute.

**Spec:** `docs/06-design-history/specs/2026-07-13-staff-scheduling-design.md` §8.

**Verified source patterns:**
- Outbox dispatch: `ProcessOutboxJob.cs:43-50` resolves `DomainEventHandlersFactory.GetHandlers(...)` then calls `Handle`. Handlers are types assignable to `IDomainEventHandler<TEvent>` resolved via `serviceProvider.GetRequiredService`.
- Idempotency decorator: `src/Rpom.Infrastructure/Outbox/IdempotentDomainEventHandler.cs`.
- Handler base: `IDomainEventHandler<in TEvent>` (`src/Rpom.Domain/Common/IDomainEventHandler.cs`) + abstract `DomainEventHandler<T>` (`src/Rpom.Domain/Common/DomainEventHandler.cs`).
- Config secrets in `ConfigValue` is established (`EInvoicePassword` in `ConfigValueSeeder.cs`).
- DI: services in `src/Rpom.Infrastructure/DependencyInjection.cs` (`AddScoped<IConfigValueService, ConfigValueService>()` etc.).

---

## File Structure

**Create:**
- `src/Rpom.Application/Abstraction/Email/IEmailSender.cs` — `IEmailSender` + `EmailMessage` record.
- `src/Rpom.Infrastructure/Email/SmtpEmailSender.cs` — SMTP impl.
- `src/Rpom.Infrastructure/Scheduling/SchedulePublishedEmailHandler.cs` — domain-event consumer.
- `tests/Rpom.Application.Tests/Scheduling/SchedulePublishedEmailHandlerTests.cs`

**Modify:**
- `src/Rpom.Application/Configuration/ConfigCodes.cs` + `ConfigValueSeeder.cs` — SMTP config keys.
- `src/Rpom.Infrastructure/DependencyInjection.cs` — register `IEmailSender` + the domain-event handler (+ idempotent decorator).
- `src/Rpom.Application/Schedules/EditScheduleAssignment/EditScheduleAssignment.cs` — raise a published-edit event (P2 file).
- `src/Rpom.Domain/Scheduling/` — add `ScheduleAssignmentReassignedDomainEvent.cs`.

---

## Task 1: SMTP config keys

- [ ] **Step 1: Add consts to `ConfigCodes.cs`**

```csharp
    // ============ Email (SMTP) ============
    public const string EmailEnabled = "email.enabled";
    public const string EmailSmtpHost = "email.smtp_host";
    public const string EmailSmtpPort = "email.smtp_port";
    public const string EmailSmtpUsername = "email.smtp_username";
    public const string EmailSmtpPassword = "email.smtp_password";
    public const string EmailEnableSsl = "email.enable_ssl";
    public const string EmailFromAddress = "email.from_address";
    public const string EmailFromName = "email.from_name";
```

- [ ] **Step 2: Seed defaults in `ConfigValueSeeder.cs`**

```csharp
            // ----- Email (SMTP) -----
            (ConfigCodes.EmailEnabled, "false", ConfigValueType.Bool, "Bật gửi email (SMTP)"),
            (ConfigCodes.EmailSmtpHost, "", ConfigValueType.Text, "SMTP host"),
            (ConfigCodes.EmailSmtpPort, "587", ConfigValueType.Number, "SMTP port"),
            (ConfigCodes.EmailSmtpUsername, "", ConfigValueType.Text, "SMTP username"),
            (ConfigCodes.EmailSmtpPassword, "", ConfigValueType.Text, "SMTP password"),
            (ConfigCodes.EmailEnableSsl, "true", ConfigValueType.Bool, "Bật SSL/TLS cho SMTP"),
            (ConfigCodes.EmailFromAddress, "no-reply@rpom.local", ConfigValueType.Text, "Địa chỉ gửi"),
            (ConfigCodes.EmailFromName, "RPOM", ConfigValueType.Text, "Tên hiển thị người gửi"),
```

- [ ] **Step 3: Build + commit** — `dotnet build`; `git commit -m "feat(email): add SMTP config keys + defaults"`.

---

## Task 2: `IEmailSender` abstraction

- [ ] **Step 1: Create `IEmailSender.cs`**

```csharp
namespace Rpom.Application.Abstraction.Email;

/// <summary>One outbound email. Plain-text body for v1 (HTML optional later).</summary>
public sealed record EmailMessage(string ToAddress, string Subject, string Body);

/// <summary>
///     Sends emails via SMTP. Best-effort: implementations must never throw for a
///     disabled config or a single bad recipient — they log and skip.
/// </summary>
public interface IEmailSender
{
    Task SendAsync(EmailMessage message, CancellationToken ct = default);

    Task SendManyAsync(IEnumerable<EmailMessage> messages, CancellationToken ct = default);
}
```

- [ ] **Step 2: Build + commit** — `dotnet build`; `git commit -m "feat(email): IEmailSender abstraction"`.

---

## Task 3: `SmtpEmailSender` implementation + DI

- [ ] **Step 1: Create `SmtpEmailSender.cs`**

```csharp
using System.Net;
using System.Net.Mail;
using Microsoft.Extensions.Logging;
using Rpom.Application.Abstraction.Configuration;
using Rpom.Application.Abstraction.Email;
using Rpom.Application.Configuration;

namespace Rpom.Infrastructure.Email;

/// <summary>
///     SMTP sender using the built-in <see cref="SmtpClient" /> (dependency-free).
///     Reads config each call (no cache). No-ops when email disabled / host unset.
/// </summary>
internal sealed class SmtpEmailSender(IConfigValueService config, ILogger<SmtpEmailSender> logger) : IEmailSender
{
    public async Task SendAsync(EmailMessage message, CancellationToken ct = default)
    {
        if (!await config.GetBoolAsync(ConfigCodes.EmailEnabled, false, ct))
        {
            logger.LogInformation("Email disabled — skipping send to {To}", message.ToAddress);
            return;
        }

        string host = await config.GetStringAsync(ConfigCodes.EmailSmtpHost, "", ct);
        if (string.IsNullOrWhiteSpace(host) || string.IsNullOrWhiteSpace(message.ToAddress))
        {
            logger.LogWarning("Email skipped — host or recipient empty (to={To})", message.ToAddress);
            return;
        }

        int port = await config.GetIntAsync(ConfigCodes.EmailSmtpPort, 587, ct);
        bool ssl = await config.GetBoolAsync(ConfigCodes.EmailEnableSsl, true, ct);
        string user = await config.GetStringAsync(ConfigCodes.EmailSmtpUsername, "", ct);
        string pass = await config.GetStringAsync(ConfigCodes.EmailSmtpPassword, "", ct);
        string fromAddr = await config.GetStringAsync(ConfigCodes.EmailFromAddress, "no-reply@rpom.local", ct);
        string fromName = await config.GetStringAsync(ConfigCodes.EmailFromName, "RPOM", ct);

        try
        {
            using var client = new SmtpClient(host, port) { EnableSsl = ssl };
            if (!string.IsNullOrWhiteSpace(user))
            {
                client.Credentials = new NetworkCredential(user, pass);
            }

            using var mail = new MailMessage(new MailAddress(fromAddr, fromName), new MailAddress(message.ToAddress))
            {
                Subject = message.Subject,
                Body = message.Body,
                IsBodyHtml = false
            };
            await client.SendMailAsync(mail, ct);
            logger.LogInformation("Email sent to {To}: {Subject}", message.ToAddress, message.Subject);
        }
        catch (Exception ex)
        {
            // Best-effort: log and swallow so a mail failure never breaks a publish/approve.
            logger.LogError(ex, "Email send failed to {To}", message.ToAddress);
        }
    }

    public async Task SendManyAsync(IEnumerable<EmailMessage> messages, CancellationToken ct = default)
    {
        foreach (EmailMessage m in messages)
        {
            await SendAsync(m, ct);
        }
    }
}
```

- [ ] **Step 2: Register in DI** — in `src/Rpom.Infrastructure/DependencyInjection.cs`, next to the other `AddScoped` service lines:

```csharp
        services.AddScoped<IEmailSender, SmtpEmailSender>();
```
(add `using Rpom.Application.Abstraction.Email;` + `using Rpom.Infrastructure.Email;` if needed.)

- [ ] **Step 3: Build + commit** — `dotnet build`; `git commit -m "feat(email): SMTP email sender + DI"`.

---

## Task 4: `SchedulePublishedEmailHandler` (domain-event consumer) + wiring

**Files:** create `src/Rpom.Infrastructure/Scheduling/SchedulePublishedEmailHandler.cs`; modify DI.

- [ ] **Step 1: Verify the handler base**

Run: `cat src/Rpom.Domain/Common/DomainEventHandler.cs`
Expected: an abstract `DomainEventHandler<TDomainEvent> : IDomainEventHandler<TDomainEvent>` that implements the non-generic `Handle(IDomainEvent)` by casting to `Handle(TDomainEvent)`. Extend it in Step 2. If it does not exist, implement `IDomainEventHandler<SchedulePublishedDomainEvent>` directly plus the explicit non-generic `Handle`.

- [ ] **Step 2: Write the failing test**

`SchedulePublishedEmailHandlerTests.cs` — Testcontainers fixture (seed a published schedule with 2 assigned staff who have emails + 1 NULL slot). Use an `IEmailSender` substitute; assert it's called once per distinct staff email.

```csharp
[Fact]
public async Task Handle_EmailsEachAssignedStaffWithEmail()
{
    // Arrange: published schedule, 2 assignments to staff with emails, 1 empty slot.
    // (seed via _ctx directly — see fixture)
    var sender = Substitute.For<IEmailSender>();
    var handler = new SchedulePublishedEmailHandler(_ctx, sender);

    await handler.Handle(new SchedulePublishedDomainEvent(_publishedScheduleId), CancellationToken.None);

    await sender.Received(2).SendAsync(
        Arg.Is<EmailMessage>(m => m.ToAddress == "a@x.com" || m.ToAddress == "b@x.com"),
        Arg.Any<CancellationToken>());
}
```

- [ ] **Step 3: Run to verify failure** — `dotnet test --filter SchedulePublishedEmailHandlerTests` → FAIL (undefined).

- [ ] **Step 4: Implement the handler**

```csharp
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Email;
using Rpom.Domain.Common;
using Rpom.Domain.Scheduling;
using Rpom.Infrastructure.Database;

namespace Rpom.Infrastructure.Scheduling;

internal sealed class SchedulePublishedEmailHandler(ApplicationDbContext db, IEmailSender email)
    : DomainEventHandler<SchedulePublishedDomainEvent>
{
    public override async Task Handle(SchedulePublishedDomainEvent domainEvent, CancellationToken ct = default)
    {
        Schedule? schedule = await db.Schedules.FirstOrDefaultAsync(s => s.Id == domainEvent.ScheduleId, ct);
        if (schedule is null)
        {
            return;
        }

        // Distinct assigned staff with a non-empty email.
        List<(string Email, string Name)> recipients = await (
            from a in db.ScheduleAssignments
            join st in db.StaffAccounts on a.StaffAccountId equals st.Id
            where a.ScheduleId == domainEvent.ScheduleId
                  && a.StaffAccountId != null
                  && st.Email != null && st.Email != ""
            select new { st.Email, st.FullName })
            .Distinct()
            .Select(x => new ValueTuple<string, string>(x.Email!, x.FullName))
            .ToListAsync(ct);

        var messages = recipients.Select(r => new EmailMessage(
            r.Email,
            $"Lịch làm việc tuần {schedule.WeekStartDate:dd/MM/yyyy} đã được công bố",
            $"Chào {r.Name},\n\nLịch làm việc tuần bắt đầu {schedule.WeekStartDate:dd/MM/yyyy} đã được công bố. "
            + "Vui lòng đăng nhập để xem ca của bạn.\n\nRPOM"));

        await email.SendManyAsync(messages, ct);
    }
}
```

- [ ] **Step 5: Register the handler + idempotent decorator in DI**

The outbox factory resolves `IDomainEventHandler<SchedulePublishedDomainEvent>` from DI and `IdempotentDomainEventHandler<T>` wraps it. Mirror whatever registration the codebase expects. In `DependencyInjection.cs`:

```csharp
        services.AddScoped<SchedulePublishedEmailHandler>();
        services.AddScoped<IDomainEventHandler<SchedulePublishedDomainEvent>>(sp =>
            new IdempotentDomainEventHandler<SchedulePublishedDomainEvent>(
                sp.GetRequiredService<SchedulePublishedEmailHandler>(),
                sp.GetRequiredService<ApplicationDbContext>()));
```

> **Verify against the dispatcher.** Read `ProcessOutboxJob.cs` fully. `DomainEventHandlersFactory.GetHandlers` scans the assembly for types assignable to `IDomainEventHandler<TEvent>`. Confirm which assembly it scans and that the registration above makes the handler resolvable. If the factory scans for the concrete handler type (not the interface), register `SchedulePublishedEmailHandler` so it is discoverable and let the idempotency wrap happen as the codebase intends. Adjust this step to match the actual resolution path — this is the one novel integration point.

- [ ] **Step 6: Run the test + full build** — `dotnet test --filter SchedulePublishedEmailHandlerTests` → PASS; `dotnet build`.

- [ ] **Step 7: Commit** — `git commit -m "feat(scheduling): email assigned staff when schedule published"`.

---

## Task 5: Email on published-schedule edit

**Files:** create `src/Rpom.Domain/Scheduling/ScheduleAssignmentReassignedDomainEvent.cs`; modify `EditScheduleAssignment.cs` (P2) + add a handler.

- [ ] **Step 1: Create the event**

```csharp
using Rpom.Domain.Common;

namespace Rpom.Domain.Scheduling;

/// <summary>Raised when a PUBLISHED schedule's assignment changes staff; carries who to notify.</summary>
public sealed record ScheduleAssignmentReassignedDomainEvent(
    int AssignmentId, int? PreviousStaffAccountId, int? NewStaffAccountId, DateOnly WeekStartDate) : DomainEvent;
```

- [ ] **Step 2: Raise it from `EditScheduleAssignment` when the schedule is published**

In the P2 handler, after loading `schedule`, capture `int? previousStaff = a.StaffAccountId;` before reassigning. After setting the new value, if `schedule.Status == ScheduleStatus.Published && previousStaff != request.StaffAccountId`, call `schedule.Raise(new ScheduleAssignmentReassignedDomainEvent(a.Id, previousStaff, request.StaffAccountId, schedule.WeekStartDate));` (load `schedule` tracked, not `AsNoTracking`, so the raised event is captured by the outbox interceptor).

- [ ] **Step 3: Write the handler** `ScheduleAssignmentReassignedEmailHandler` (Infrastructure) — email both `PreviousStaffAccountId` (removed) and `NewStaffAccountId` (added) if they have emails, with a "your shift changed" message. Mirror Task 4's handler + DI registration (both the concrete + idempotent decorator).

- [ ] **Step 4: Test** — extend the email handler tests: publish, edit an assignment, assert the reassigned handler emails old + new staff. Run `dotnet test`. 

- [ ] **Step 5: Build + commit** — `git commit -m "feat(scheduling): email affected staff on published-schedule edit"`.

---

## Task 6: Documentation

- [ ] Update `docs/07-features/15-staff-scheduling.md` (email events table + SMTP config keys), add `CHANGES.md` line, commit `docs(scheduling): document P3 email`.

---

## Self-Review (completed)

**Spec coverage (§8):** SMTP service built ✅ · publish → email assigned staff ✅ (Task 4) · published-edit → email affected staff ✅ (Task 5) · recipients = assigned staff only, skip null email ✅ · best-effort after-commit via outbox ✅. Swap emails (create/review/escalation) = **P5**.

**Placeholder scan:** Task 5 step 3 mirrors Task 4's concrete handler (fully shown) — acceptable. The DI resolution (Task 4 step 5) is explicitly flagged as the verify point, not left vague.

**Type consistency:** `EmailMessage(ToAddress, Subject, Body)` used identically in sender + handlers + tests. `SchedulePublishedDomainEvent.ScheduleId` matches P2. `IEmailSender.SendAsync/SendManyAsync` consistent.

**Risk flag:** the domain-event handler registration/resolution is the first in the codebase — Task 4 step 5 must be verified against `ProcessOutboxJob` + `DomainEventHandlersFactory` before asserting done.
