# Staff Scheduling Module — Design Spec (v2, buildable)

**Status:** ✅ Approved design — ready for implementation planning
**Date:** 2026-07-13
**Supersedes:** `2026-07-13-schedule-module-deferred-design.md` (that file is the *old deferred* concept recap; this file is the *new buildable* design agreed in the 2026-07-13 brainstorm).
**Feature area:** KF1 — Staff Scheduling (Area G)

> Brainstormed and agreed with Dương Hoàng Long on 2026-07-13. This replaces the old WorkPosition + staff-preference + "12 draft rules" concept. Key pivots recorded in §1.

---

## 1. Scope & Key Decisions

**In scope:**
- Schedule **templates** keyed by `(weekday × shift × role → headcount)`.
- **Smart auto-generate** of a week's schedule from a template (greedy, constraint-aware).
- **Always-on automation**: auto-generate next week + auto-publish by deadline (Quartz).
- **Manual** create / edit / publish / scrap of schedules.
- **Shift-swap** requests between staff (manager-approved, same-role only).
- **Email** notifications for all relevant events. A new **email (SMTP) service** is part of this work.

**Explicitly dropped / deferred (pivots from the old concept):**
- ❌ `WorkPosition` — replaced by the existing `Role` entity. Templates require headcount per **Role**.
- ❌ `StaffWeeklyShiftPreference` — staff no longer declare preferred days. They follow the published schedule or swap.
- ❌ In-app / real-time push notifications — **no infrastructure yet**; everything is **email-only** in this scope. In-app push deferred to a later version.
- ❌ Per-staff target hours (full-time vs part-time) — fairness is **equal distribution** for all staff.
- ❌ The old undefined "12 draft rules" — replaced by 4 configurable hard constraints (C1–C4) + 3 fixed hard constraints + 1 soft objective (§4).

**Actors:** Manager (templates, schedules, swap approval), Staff (view own published schedule, create/cancel swap), System (Quartz jobs: generate, publish, swap escalation/expiry).

---

## 2. Data Model

5 new entities. `Shift`, `Role`, `StaffAccount`, `ConfigValue` are reused unchanged.

Naming follows repo convention (PascalCase tables/fields, `Id` PK) — see [[feedback-naming]].

### 2.1 `ScheduleTemplate`
| Field | Type | Notes |
|---|---|---|
| `Id` | int PK | |
| `Name` | nvarchar(200) | |
| `Description` | nvarchar(500)? | |
| `IsActive` | bool | default true |
| `CreatedAt` / `UpdatedAt` | datetime2(3) | |

Reusable frame. One template is designated as the auto-generation source via config (§6).

### 2.2 `ScheduleTemplateLine`
| Field | Type | Notes |
|---|---|---|
| `Id` | int PK | |
| `ScheduleTemplateId` | int FK → ScheduleTemplate | |
| `DayOfWeek` | tinyint | 1=Mon … 7=Sun |
| `ShiftId` | int FK → Shift | |
| `RoleId` | int FK → Role | |
| `RequiredCount` | int | headcount needed for this (day, shift, role) |

**Unique** `(ScheduleTemplateId, DayOfWeek, ShiftId, RoleId)`.
One line = one requirement cell. Headcount varies by weekday (weekends can require more).

### 2.3 `Schedule`
| Field | Type | Notes |
|---|---|---|
| `Id` | int PK | |
| `WeekStartDate` | date | **Always a Monday** — the week's identity |
| `Status` | varchar(20) | `draft` \| `published` \| `deleted` |
| `SourceTemplateId` | int? FK → ScheduleTemplate | template that generated it (nullable) |
| `GenerationType` | varchar(10) | `auto` \| `manual` |
| `PublishedAt` | datetime2(3)? | set on publish |
| `CreatedAt` / `UpdatedAt` | datetime2(3) | |

- **Filtered unique index**: `WeekStartDate WHERE Status <> 'deleted'` → enforces **one live schedule per week** (draft or published, auto or manual) while keeping scrapped drafts for history.
- **Validation:** `WeekStartDate` must be a Monday; the schedule always spans exactly Mon–Sun (7 days). No arbitrary ranges.

### 2.4 `ScheduleAssignment`
| Field | Type | Notes |
|---|---|---|
| `Id` | int PK | |
| `ScheduleId` | int FK → Schedule | |
| `WorkDate` | date | concrete date within the week |
| `ShiftId` | int FK → Shift | |
| `RoleId` | int FK → Role | which role this slot fills |
| `StaffAccountId` | int? FK → StaffAccount | **NULL = empty slot (understaffed)** |
| `Version` | int | optimistic concurrency, bumped on every update |
| `CreatedAt` / `UpdatedAt` | datetime2(3) | |

- **Materialized slots:** generation creates `RequiredCount` rows per `(WorkDate, ShiftId, RoleId)`; filled rows get `StaffAccountId`, the rest stay NULL (understaffed). Drag-drop editing fills a NULL row.
- After generation the schedule is **independent of the template** — later template edits do not alter existing schedules.
- Index: `(ScheduleId)`, `(StaffAccountId, WorkDate)`.

### 2.5 `ShiftSwapRequest`
| Field | Type | Notes |
|---|---|---|
| `Id` | int PK | |
| `RequesterStaffAccountId` | int FK → StaffAccount | Staff A |
| `RequesterAssignmentId` | int FK → ScheduleAssignment | A's slot |
| `TargetAssignmentId` | int FK → ScheduleAssignment | B's slot |
| `TargetStaffAccountId` | int FK → StaffAccount | B (denorm at creation) |
| `Status` | varchar(20) | `pending` \| `approved` \| `rejected` \| `cancelled` \| `expired` |
| `ReviewedByStaffAccountId` | int? FK → StaffAccount | Manager who decided |
| `ReviewNote` | nvarchar(500)? | reject reason |
| `EscalationEmailSentAt` | datetime2(3)? | guards against duplicate escalation mail |
| `CreatedAt` / `ReviewedAt?` / `UpdatedAt` | datetime2(3) | |

- **Hard constraint at creation:** `RequesterAssignment.RoleId == TargetAssignment.RoleId` (swap only between same-role slots). Target must belong to a **different** staff.
- `earliestDate = MIN(RequesterAssignment.WorkDate, TargetAssignment.WorkDate)` — drives lead-time, escalation, expiry.

### 2.6 Relationships
```
ScheduleTemplate   1─N ScheduleTemplateLine
ScheduleTemplate   1─N Schedule                 (SourceTemplateId, nullable)
Schedule           1─N ScheduleAssignment
ScheduleAssignment 1─N ShiftSwapRequest          (as Requester or Target)
Role / Shift / StaffAccount ── referenced, unchanged
```

---

## 3. Week Identity & UI Range Rule

- A schedule is identified by `WeekStartDate` (a Monday). "Next week" (N+1) = the Monday after the current week's Monday.
- **UI (FAP-style):** create/view screens must present schedules by fixed **Mon→Sun** ranges chosen from a year dropdown (e.g. `13/07 → 19/07`, `20/07 → 26/07`, …). No free-form ranges.
- **Grid view:** rows = `Shift`, columns = Mon–Sun dates; each cell lists assigned staff grouped by role + understaffed flags for NULL slots.
- **Visibility:** the moment a schedule is `published`, its assigned staff can see it immediately — regardless of whether that week is N, N+1, or further out. Staff never see `draft`/`deleted`.

---

## 4. Smart-Generate Algorithm (greedy, most-constrained-first)

**Input:** `WeekStartDate` (Monday) + one `ScheduleTemplate`.

1. **Expand slots:** each `ScheduleTemplateLine (DayOfWeek, ShiftId, RoleId, RequiredCount)` → `WorkDate = WeekStartDate + (DayOfWeek − 1)` → create `RequiredCount` empty slots.
2. **Eligible pool per role:** staff with matching `RoleId`, `IsActive == true`, `IsLocked == false`.
3. **Order slots by difficulty:** slot with the **fewest still-eligible candidates** first (most-constrained-first).
4. **Fill each slot:** among candidates passing **all** hard constraints, pick the one with the **least accumulated hours this week**; tie-break by fewest shifts, then lowest `StaffAccountId` (deterministic). Assign, then update that staff's running tally.
5. **Stuck:** no candidate passes → leave `StaffAccountId = NULL` (understaffed).
6. **Persist:** `Schedule (status=draft)` + all assignment rows in one transaction.

**Hard constraints (block assignment; violation → leave slot empty):**
- Fixed: role match · no same-day overlapping shifts · staff active & unlocked.
- Configurable: **C1** `MaxShiftsPerDay` · **C2** `MaxHoursPerWeek` · **C3** `MaxConsecutiveWorkDays` · **C4** `MinRestHoursBetweenShifts`.
- Shift duration computed from `Shift.BeginTime / EndTime / IsNextDay` (overnight shifts add to the next day). C4 is what blocks e.g. a night shift followed by next-morning shift.

**Soft objective:** load balancing — realized by the "least hours this week" pick in step 4. All staff treated equally (no target-hours weighting).

**Manual generate** uses the exact same algorithm; it just lets the Manager pick the template and any week ≥ N+1.

---

## 5. Schedule Lifecycle

```
manual create (pick template + week ≥ N+1)  ┐
auto-generate (N+1 only)                     ┴─→ DRAFT
DRAFT ──edit (drag-drop; override-with-warning)──────────────→ DRAFT
DRAFT ──publish (manual, any week, any time)─────────────────→ PUBLISHED
DRAFT ──auto-publish (N+1 only, past deadline)───────────────→ PUBLISHED
DRAFT ──scrap────────────────────────────────────────────────→ DELETED   (draft only)
PUBLISHED ──edit (if shift ≥ PublishedEditLeadTime away)─────→ PUBLISHED
```

- **Publish** (manual or auto): set `PublishedAt`; **email each staff who has ≥1 assignment** in that schedule.
- **Edit published:** a given assignment can be changed only while its `WorkDate` is still ≥ `PublishedEditLeadTime` from now; email affected (added/removed) staff.
- **Manual editing** (draft or published): system re-checks hard constraints and **warns**, but the Manager may override and save (they own the decision).
- **Scrap:** `draft → deleted` (soft delete). `published` can never be deleted. To rebuild a week, scrap the draft then generate again (the filtered unique index frees the week).

---

## 6. Configuration (reuses `ConfigValue` key-value table)

All settings are single global rows in `ConfigValue` (`Code`, `Value`, `ValueType`). Config surface, not dedicated entities.

| Code | Type | Default | Meaning |
|---|---|---|---|
| `schedule.max_shifts_per_day` | int | 1 | C1 — max shifts per staff per day |
| `schedule.max_hours_per_week` | int | 48 | C2 — weekly hour cap (hard, labor law) |
| `schedule.max_consecutive_work_days` | int | 6 | C3 — max consecutive working days |
| `schedule.min_rest_hours_between_shifts` | int | 12 | C4 — min rest between two shifts |
| `schedule.auto_generate_template_id` | int | *(required, always set)* | the one template used for auto-generation |
| `schedule.auto_generate_run_at` | string | `MON 00:00` | weekly time the auto-generate job runs (creates N+1 draft) |
| `schedule.auto_publish_deadline` | string | `SAT 18:00` | weekly time to force-publish N+1 if still draft |
| `schedule.published_edit_lead_time_hours` | int | 24 | published assignment editable only if this far ahead |
| `schedule.swap_request_lead_time_hours` | int | 24 | swap must be created ≥ this before `earliestDate` |
| `schedule.swap_escalation_lead_time_hours` | int | 24 | escalation scan window before `earliestDate` |

**Automation rules:**
- Auto-generate and auto-publish are **always on** — there is no enable/disable toggle. `auto_generate_template_id` is **always set** to exactly one template.
- Changing the auto template = overwrite `auto_generate_template_id`. **A template referenced by this config cannot be deleted** (reassign first).
- **Skip rule:** at `auto_generate_run_at`, if week N+1 already has a live schedule (draft or published — e.g. Manager created it manually first) → **skip**, create nothing. Otherwise generate a draft from the auto template.
- Auto only ever touches **N+1**. Weeks N+2 and beyond are **manual-only** (both generate and publish).
- **Bootstrap edge case:** at least one template must exist and be assigned to `auto_generate_template_id` before automation can run.

---

## 7. Background Jobs (Quartz.NET)

| Job | Trigger | Behavior |
|---|---|---|
| **AutoGenerateJob** | weekly, from `auto_generate_run_at` | Compute N+1 `WeekStartDate`. If no live schedule for N+1 → run §4 greedy with the auto template → save draft. Else skip. Idempotent. |
| **AutoPublishJob** | weekly, from `auto_publish_deadline` | If N+1 schedule exists and is `draft` → publish it (set `PublishedAt`, email assigned staff). |
| **SwapMaintenanceJob** | daily | (a) **Escalate:** `pending` swaps with `earliestDate` within `swap_escalation_lead_time_hours` and `EscalationEmailSentAt IS NULL` → email Manager + A + B, set `EscalationEmailSentAt`. (b) **Expire:** `pending` swaps whose `earliestDate` has arrived/passed → `status = expired`. |

- **Race safety:** AutoGenerateJob's check-then-insert is protected by the filtered unique index on `WeekStartDate`; a concurrent manual create causes a unique violation which the job swallows as "already exists → skip".

---

## 8. Email Service (new, SMTP)

A new `EmailService` (SMTP) is built as part of this work. RPOM has no email infra today.

**Events → recipients:**
| Event | Recipients |
|---|---|
| Schedule published | staff with ≥1 assignment in that schedule |
| Published schedule edited | staff added/removed by the edit |
| Swap request created | Manager (approver) |
| Swap approved / rejected | Staff A & B |
| Swap escalation (near expiry) | Manager + Staff A & B |

**Rules:**
- Recipient address = `StaffAccount.Email`. Email is **nullable** → staff without an email are **skipped** (logged, not an error).
- Email sending is **best-effort and happens after the DB transaction commits** — a failed send must never roll back a publish/approve. Failures are logged.
- Content/templates are simple text/HTML; exact copy is an implementation detail.

---

## 9. Concurrency

Per [[project-logical-erd-concurrency]] — polling is not used here; optimistic locking is.

- **`ScheduleAssignment.Version`** — optimistic lock for manual edit and swap approval. On swap Accept, both assignments are checked; if either `Version` changed since the request was viewed → fail with *"schedule changed, refresh"* (no partial swap).
- **`Schedule` filtered unique index** on `WeekStartDate` — the single source of truth for "one live schedule per week"; catches the auto-vs-manual create race.
- **Transaction:** generate, publish, edit, and swap-approve each run in a single DB transaction (per [[project-transaction-pipeline]]); email is sent **after** commit.

---

## 10. Permissions (new codes, follow `{aggregate}:{action}`)

| Code | Group | Actor |
|---|---|---|
| `schedule:template_manage` | master_data | Manager |
| `schedule:manage` | master_data | Manager (create/generate/edit/publish/scrap) |
| `schedule:view` | master_data | Manager |
| `schedule:view_own` | common | Staff (own published schedule) |
| `swap:request` | common | Staff (create/cancel own swap) |
| `swap:approve` | master_data | Manager (accept/reject/view swaps) |

Seed these into the permission catalog (KF1 `Permissions.cs`) and grant to the appropriate roles.

---

## 11. Use-Case Diagram Mapping

Maps the actor's diagram to this design:

| Diagram use case | Realized by |
|---|---|
| Create/Edit/View Schedule Template, Manage Schedule Template | §2.1–2.2, `schedule:template_manage` |
| Manage Schedule / View / Edit / Apply Pending Schedule | §5 (`draft`=Pending, "Apply"=Publish) |
| Automatically Seed Staff into Schedule Template (System) | §4 greedy generate + §7 AutoGenerateJob |
| View Schedule, Manage Personal Schedule (Staff) | §3 published-only visibility, `schedule:view_own` |
| Send / Cancel Swap Request (Staff) | §2.5, §5-C, `swap:request` |
| Manage Swap Request → Accept/Reject/View/History (Manager) | §5-C, `swap:approve` |
| Receive … Notification / Push Real-time Notification | §8 **email** (in-app push deferred) |

---

## 12. Open Items / Deferred to later versions

- In-app / real-time push notifications (needs infra).
- Per-staff target hours (full-time vs part-time weighting in load balancing).
- Global-optimal generation (constraint solver) — greedy is intentionally "good enough" for v1.

---

## 13. Cross-references

- Concurrency: [[project-logical-erd-concurrency]]
- Naming: [[feedback-naming]]
- Transaction pipeline: [[project-transaction-pipeline]]
- Old deferred concept (historical): `2026-07-13-schedule-module-deferred-design.md`
