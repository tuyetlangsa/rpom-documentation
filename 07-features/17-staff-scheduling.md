# 17 — Staff Scheduling & Shift Swaps

> Reconciled against source 2026-08-06. Source code is the truth.
>
> Supersedes the "scheduling is NOT implemented" claim that sat in
> `01-requirements/use-cases/KF1_StaffScheduling.md` from 2026-07-04 — the module shipped after
> that reconciliation and the note was never revisited.

---

## 1. Overview

Weekly staffing for the restaurant: a manager builds a **Schedule** for one Mon–Sun week, either by
hand or generated from a reusable **ScheduleTemplate**, then publishes it. Once published, staff can
see their own shifts and ask to **swap** a shift with a same-role colleague, subject to manager
approval.

- **Key entities**: `Schedule`, `ScheduleAssignment`, `ScheduleTemplate`, `ScheduleTemplateLine`, `ShiftSwapRequest`
- **Namespaces**: `Rpom.Domain/Scheduling/`, `Rpom.Application/{Schedules,ScheduleTemplates,SwapRequests,Scheduling}/`
- **Handler count**: Schedules 13, SwapRequests 9, ScheduleTemplates 5, plus shared services under `Scheduling/`
- **Not implemented**: `WorkPosition`, `ShiftPreference` — no entity, no handler. Still open in KF1.

The week is the unit of everything. `Schedule.WeekStartDate` is always a **Monday** and is
filtered-unique among non-deleted rows, so a week has at most one live schedule.

---

## 2. Entity Schema

### 2.1 Schedule (`Schedule.cs`)

| Field | Type | Notes |
|---|---|---|
| `Id` | `int` | PK |
| `WeekStartDate` | `DateOnly` | Always a Monday. Week identity; filtered-unique while not deleted |
| `Status` | `string` | `DRAFT` \| `PUBLISHED` \| `DELETED` (`ScheduleStatus.cs`) |
| `SourceTemplateId` | `int?` | Template it was generated from. Nullable — **the schedule is independent after generation** |
| `GenerationType` | `string` | `AUTO` \| `MANUAL` (`ScheduleGenerationType.cs`) |
| `PublishedAt` | `DateTime?` | Set on publish |
| `CreatedAt` / `UpdatedAt` | `DateTime` | |

`DELETED` is a scrapped draft kept for history, not a hard delete.

### 2.2 ScheduleAssignment (`ScheduleAssignment.cs`)

One materialized slot: on `WorkDate`, shift `ShiftId` needs a person of role `RoleId`.

| Field | Type | Notes |
|---|---|---|
| `Id` | `int` | PK |
| `ScheduleId` | `int` | FK → Schedule |
| `WorkDate` | `DateOnly` | Must fall inside the schedule's week (`Schedule.WorkDateOutOfWeek`) |
| `ShiftId` / `RoleId` | `int` | FK |
| `StaffAccountId` | `int?` | **NULL = unfilled slot (understaffed)** — a first-class state, not an error |
| `Version` | `int` | Optimistic concurrency token, bumped by `ConcurrencyVersionInterceptor` |

The `Version` column is what makes swap approval safe — see §5.3.

### 2.3 ScheduleTemplate + ScheduleTemplateLine

A reusable staffing frame. Each line declares required headcount for one
(weekday × shift × role) cell:

| `ScheduleTemplateLine` field | Notes |
|---|---|
| `DayOfWeek` | **ISO weekday: 1=Monday … 7=Sunday** |
| `ShiftId` / `RoleId` | FK |
| `RequiredCount` | How many staff that cell needs |

Generation copies these requirements into concrete `ScheduleAssignment` rows. Editing the template
afterwards does **not** touch schedules already generated from it.

### 2.4 ShiftSwapRequest (`ShiftSwapRequest.cs`)

| Field | Notes |
|---|---|
| `RequesterStaffAccountId`, `RequesterAssignmentId`, `RequesterAssignmentVersion` | Who asks, which slot, and the slot's version **captured at creation** |
| `TargetStaffAccountId`, `TargetAssignmentId`, `TargetAssignmentVersion` | The colleague's slot, same capture |
| `EarliestShiftStartAt` | MIN shift-start of the two assignments — drives lead-time, escalation and expiry |
| `Status` | `PENDING` \| `APPROVED` \| `REJECTED` \| `CANCELLED` \| `EXPIRED` (`SwapStatus.cs`) |
| `ReviewedByStaffAccountId`, `ReviewNote`, `ReviewedAt` | Manager decision |
| `EscalationEmailSentAt` | Set once the near-expiry mail goes out — guards against duplicate sends |

**Manager-approved, no peer-accept.** The colleague being swapped with is not asked; a manager
decides. That is a deliberate simplification.

---

## 3. Schedule Lifecycle

```
            generate / manual
                   │
                   ▼
                DRAFT ──── publish ────► PUBLISHED
                   │                          │
                   │ scrap                    │ edit within lead time
                   ▼                          ▼
                DELETED                  (assignment changes,
             (kept for history)           reassignment email)
```

**DRAFT** — freely editable. Assignments can be added, edited in batch, or left empty.

**PUBLISHED** — visible to staff, swap requests become possible. Editing is still allowed but only
outside a lead-time window: `schedule.published_edit_lead_time_hours`. Too close to the shift and
the edit is refused with `Schedule.PublishedEditTooLate`.

**DELETED** — a scrapped draft. Frees the week so a new schedule can be created.

---

## 4. Generation (greedy)

`ScheduleGenerator` (`Scheduling/Generation/ScheduleGenerator.cs`) is a **pure function — no DB
access**; the caller supplies all data. Strategy: **most-constrained-first greedy**. For each
(weekday × shift × role) slot it picks the **least-loaded eligible staff** that passes every hard
constraint, and leaves the slot **empty** (`StaffAccountId = null`) when nobody qualifies.

It deliberately does not backtrack or optimise globally — an understaffed slot is surfaced for a
human to resolve rather than forced.

Hard constraints come from config (`GenerationPolicy`):

| Config key | Meaning |
|---|---|
| `schedule.max_shifts_per_day` | Max shifts one person can work in a day |
| `schedule.max_hours_per_week` | Weekly hour ceiling per person |
| `schedule.max_consecutive_work_days` | Consecutive-day ceiling |
| `schedule.min_rest_hours_between_shifts` | Minimum rest gap between two shifts |

### 4.1 Constraint warnings on manual edits

Manual assignment goes through `AssignmentConstraintWarnings`, which returns codes at two
severities (`ERROR` / `WARNING`):

`ROLE_MISMATCH`, `STAFF_INVALID`, `SHIFT_OVERLAP`, `MIN_REST`, `MAX_SHIFTS_PER_DAY`,
`MAX_HOURS_PER_WEEK`, `MAX_CONSECUTIVE_DAYS`

`PreviewScheduleAssignment` (`GET api/schedules/assignments/{id}/preview`) runs exactly these checks
**without saving**, so the UI can warn the manager before they commit a reassignment.

---

## 5. Swap Flow

### 5.1 Requesting

```
POST api/swap-requests        Permission: swap:request
GET  api/swap-requests/candidates
```

`ListSwapCandidates` returns the assignments a requester may target — same role, published
schedule, not their own. Guards on create:

| Error | Cause |
|---|---|
| `Swap.NotOwnAssignment` | Requester does not own the source assignment |
| `Swap.NotPublished` | Schedule is still DRAFT |
| `Swap.RoleMismatch` | Target assignment is a different role |
| `Swap.SameStaff` | Target is the requester |
| `Swap.AlreadyPending` | A pending request already covers this assignment |
| `Swap.LeadTimeTooLate` | Shift starts sooner than `schedule.swap_request_lead_time_hours` |

### 5.2 Review

```
POST api/swap-requests/{id}/approve   Permission: swap:approve
POST api/swap-requests/{id}/reject    Permission: swap:approve
POST api/swap-requests/{id}/cancel    Permission: swap:request  (requester withdraws)
```

`Swap.NotRequester` guards cancel; `Swap.NotPending` guards all three against double-review.

### 5.3 Why the version snapshot matters

`RequesterAssignmentVersion` and `TargetAssignmentVersion` are captured when the request is created.
On approve, both are re-checked against the live `ScheduleAssignment.Version`. If a manager
reassigned either slot while the request sat pending, approval fails with `Swap.AssignmentChanged`
rather than silently swapping a slot that no longer means what the requester agreed to.

This is the optimistic-concurrency pattern from `RPOM_Versioning_Strategy.md` §17 applied across a
**human-latency** gap — the window here is hours or days, not milliseconds, which is exactly why a
snapshot beats a lock.

---

## 6. Background Jobs

All Quartz, registered in `Rpom.Infrastructure/DependencyInjection.cs:145-149`.

| Job | Cadence | Handler | Purpose |
|---|---|---|---|
| `AutoGenerateScheduleJob` | every **15 min** | `AutoGenerateSchedule` | Generates next week's draft from `schedule.auto_generate_template_id` at `schedule.auto_generate_run_at` |
| `AutoPublishScheduleJob` | every **15 min** | `AutoPublishSchedule` | Publishes a pending draft once `schedule.auto_publish_deadline` passes |
| `SwapMaintenanceJob` | every **60 min** | `RunSwapMaintenance` | Sends the near-expiry escalation mail once `schedule.swap_escalation_lead_time_hours` is reached; `EscalationEmailSentAt` prevents duplicates |
| `ExpireSwapsOnWorkDateJob` | daily **00:00** (`0 0 0 * * ?`) | `ExpireSwapsOnWorkDate` | Moves still-pending requests whose work date arrived to `EXPIRED` |

The two 15-minute jobs poll rather than schedule precisely, so the configured run-at / deadline is a
threshold that gets crossed, not an exact firing time. Expect up to 15 minutes of lag.

---

## 7. Domain Events & Email

| Event | Handler | Sent to |
|---|---|---|
| `SchedulePublishedDomainEvent` | `SchedulePublishedEmailHandler` | Staff with assignments in the week |
| `ScheduleAssignmentReassignedDomainEvent` | `ScheduleAssignmentReassignedEmailHandler` | The staff losing and gaining the slot |
| `SwapRequestCreatedDomainEvent` | `SwapRequestCreatedEmailHandler` | Approvers |
| `SwapReviewedDomainEvent` | `SwapReviewedEmailHandler` | The requester |

Dispatched through the standard outbox (`ProcessOutboxJob`), so mail delivery is retried and
idempotent — see `05-architecture/` for the outbox mechanics.

---

## 8. API Endpoints

### 8.1 Schedules

| Method | Route | Permission | Handler |
|---|---|---|---|
| GET | `api/schedules` | `ScheduleView` | `ListSchedules` |
| GET | `api/schedules/{id}` | `ScheduleView` | `GetSchedule` |
| GET | `api/schedules/mine` | `ScheduleViewOwn` | `GetMySchedule` |
| POST | `api/schedules/generate` | `ScheduleManage` | `GenerateSchedule` |
| POST | `api/schedules/duplicate` | `ScheduleManage` | `DuplicateSchedule` — copy another week's plan into a new week |
| POST | `api/schedules/{id}/publish` | `ScheduleManage` | `PublishSchedule` |
| DELETE | `api/schedules/{id}` | `ScheduleManage` | `ScrapSchedule` (→ `DELETED`) |
| POST | `api/schedules/{scheduleId}/assignments` | `ScheduleManage` | `AddScheduleAssignment` — add one slot |
| PUT | `api/schedules/assignments/{assignmentId}` | `ScheduleManage` | `EditScheduleAssignment` |
| PUT | `api/schedules/{scheduleId}/assignments/batch` | `ScheduleManage` | `EditScheduleAssignmentsBatch` — grid save; rejects `Schedule.DuplicateBatchAssignment` |
| GET | `api/schedules/assignments/{assignmentId}/preview` | `ScheduleManage` | `PreviewScheduleAssignment` — dry-run constraint check |

### 8.2 Schedule templates

| Method | Route | Permission |
|---|---|---|
| GET | `api/schedule-templates` | `ScheduleView` |
| GET | `api/schedule-templates/{id}` | `ScheduleView` |
| POST | `api/schedule-templates` | `ScheduleTemplateManage` |
| PUT | `api/schedule-templates/{id}` | `ScheduleTemplateManage` |
| DELETE | `api/schedule-templates/{id}` | `ScheduleTemplateManage` |
| GET | `api/lookups/schedule-templates` | authenticated | Returns **active + inactive** — management screens need both |

### 8.3 Swap requests

| Method | Route | Permission |
|---|---|---|
| GET | `api/swap-requests` | `SwapApprove` |
| GET | `api/swap-requests/mine` | `SwapRequest` |
| GET | `api/swap-requests/candidates` | `SwapRequest` |
| POST | `api/swap-requests` | `SwapRequest` |
| POST | `api/swap-requests/{id}/approve` | `SwapApprove` |
| POST | `api/swap-requests/{id}/reject` | `SwapApprove` |
| POST | `api/swap-requests/{id}/cancel` | `SwapRequest` |

---

## 9. Error Codes Reference

### ScheduleErrors (`ScheduleErrors.cs`)

| Code | Cause |
|---|---|
| `Schedule.NotFound` | |
| `Schedule.NotDraft` | Draft-only operation on a published/deleted schedule |
| `Schedule.AlreadyPublished` | Publishing twice |
| `Schedule.WeekNotMonday` | `WeekStartDate` is not a Monday |
| `Schedule.WeekAlreadyHasSchedule` | A live schedule already exists for that week |
| `Schedule.WeekNotFutureEnough` | Week is too close/past to plan |
| `Schedule.WorkDateOutOfWeek` | Assignment date outside the schedule's Mon–Sun range |
| `Schedule.AssignmentNotFound` | |
| `Schedule.InvalidShift` / `Schedule.InvalidRole` | FK not active/valid |
| `Schedule.DuplicateBatchAssignment` | Same slot twice in one batch payload |
| `Schedule.PublishedEditTooLate` | Edit inside `schedule.published_edit_lead_time_hours` |
| `Schedule.ConcurrencyConflict` | Assignment `Version` moved under the caller |
| `Schedule.TemplateNotFound` | |

### ScheduleTemplateErrors

`ScheduleTemplate.NotFound`, `.DuplicateLine`, `.InvalidShift`, `.InvalidRole`, `.IsAutoTemplate`
(the template wired to `schedule.auto_generate_template_id` cannot be deleted out from under the job).

### ShiftSwapRequestErrors

`Swap.NotFound`, `.NotPending`, `.NotPublished`, `.NotOwnAssignment`, `.NotRequester`,
`.RoleMismatch`, `.SameStaff`, `.AlreadyPending`, `.LeadTimeTooLate`, `.AssignmentChanged`,
`.RequesterAssignmentNotFound`, `.TargetAssignmentNotFound`

---

## 10. Configuration Keys

All under `schedule.*` in `ConfigCodes.cs:76-85`, editable from the ERP config window
(see `14-configuration-sync.md`).

| Key | Used by |
|---|---|
| `schedule.max_shifts_per_day` | generation + manual constraint check |
| `schedule.max_hours_per_week` | generation + manual constraint check |
| `schedule.max_consecutive_work_days` | generation + manual constraint check |
| `schedule.min_rest_hours_between_shifts` | generation + manual constraint check |
| `schedule.auto_generate_template_id` | `AutoGenerateSchedule` job |
| `schedule.auto_generate_run_at` | `AutoGenerateSchedule` job |
| `schedule.auto_publish_deadline` | `AutoPublishSchedule` job |
| `schedule.published_edit_lead_time_hours` | `Schedule.PublishedEditTooLate` |
| `schedule.swap_request_lead_time_hours` | `Swap.LeadTimeTooLate` |
| `schedule.swap_escalation_lead_time_hours` | `RunSwapMaintenance` escalation mail |

---

## 11. Key Files Reference

| Concern | Path |
|---|---|
| Entities, enums, errors, events | `src/Rpom.Domain/Scheduling/` |
| Schedule use cases (13) | `src/Rpom.Application/Schedules/` |
| Swap use cases (9) | `src/Rpom.Application/SwapRequests/` |
| Template use cases (5) | `src/Rpom.Application/ScheduleTemplates/` |
| Greedy generator (pure) | `src/Rpom.Application/Scheduling/Generation/ScheduleGenerator.cs` |
| Draft assembly service | `src/Rpom.Application/Scheduling/ScheduleDraftService.cs` |
| Constraint checks | `src/Rpom.Application/Scheduling/AssignmentConstraintWarnings.cs` |
| Week/time helpers | `src/Rpom.Application/Scheduling/ScheduleWeek.cs`, `WeeklyMoment.cs` |
| Email event handlers | `src/Rpom.Application/Scheduling/EventHandlers/` |
| Quartz job wiring | `src/Rpom.Infrastructure/Scheduling/`, registered in `Rpom.Infrastructure/DependencyInjection.cs:145-149` |
| Endpoints | `src/Rpom.Api/Endpoints/` — Schedules, ScheduleTemplates, SwapRequests |

---

## 12. Open Items

- `WorkPosition` and `ShiftPreference` from the v1 requirements are still unimplemented — decide whether they remain in scope.
- The greedy generator has no test for the "no eligible staff" path being preferred over violating a hard constraint; worth locking in, since leaving a slot empty is a deliberate design choice.
