# Schedule Module — Consolidated Deferred Design (Area G)

**Status:** 🟫 **DEFERRED to v2** — no domain entities, handlers, or endpoints exist in v1 source code.
**Consolidated:** 2026-07-13
**Purpose:** Single source of truth for the Staff Scheduling design that was brainstormed but deferred. Gathers everything from 4 scattered sources so a future v2 build does not have to re-derive it. Also flags the 3 open gaps that still need brainstorming before build.

> This is a **concept + backlog level** design. It was never taken down to physical schema — `Logical_ERD.dbml` has **no** Area G tables (only forward-reference notes). Treat every schema detail below as *planned*, not *decided-final*.

---

## 0. Provenance (where each part came from)

| Section | Source of truth |
|---|---|
| Data model + relationships | `docs/02-domain/Conceptual_ERD.md:128, :385-391` |
| Generate-schedule flow | `docs/_archive/RPOM_Business_Processes.csv` row D.2 |
| Shift-swap flow | `docs/_archive/RPOM_Business_Processes.csv` row D.3 |
| User-story backlog (21 stories) | `docs/_archive/RPOM_Backlog_KF1_TenCard.txt` |
| Concurrency strategy | memory `project-logical-erd-concurrency` |
| Deferral confirmation | `docs/01-requirements/use-cases/KF1_StaffScheduling.md:12, :237` |

---

## 1. Data Model (Conceptual ERD — Area G)

7 planned entities. Relationships as chốt:

```
ScheduleTemplate ──1:N── Schedule
Schedule         ──1:N── ScheduleAssignment
WorkPosition     ──1:N── StaffAccount         (default_position)
StaffAccount     ──M:N── Shift                (weekly preference, via StaffWeeklyShiftPreference)
ScheduleAssignment ──1:N── ShiftSwapRequest
```

| Entity | Role |
|---|---|
| **WorkPosition** | Master data — a working position (e.g. waiter, cashier, kitchen). Each `StaffAccount` has a `default_position`. |
| **ScheduleTemplate** | The reusable frame for a week. |
| **ScheduleTemplateLine** | One cell of the template: `(weekday × shift × position → headcount needed)`. |
| **Schedule** | A concrete week's schedule, generated FROM a template. Status `DRAFT → PUBLISHED → (DELETED)`. |
| **ScheduleAssignment** | One assignment row: `staff × shift × day`. Carries `Version int` for optimistic locking. |
| **StaffWeeklyShiftPreference** | Staff-declared preference per shift: `UNAVAIL / AVAIL / PREFERRED`. |
| **ShiftSwapRequest** | A swap between two published assignments. State machine in §3. |

---

## 2. Generate-Schedule Flow (Business Process D.2)

The agreed implementation flow for "generate schedule from template":

1. Manager opens **Schedule Management** → **"Generate New Schedule"** → picks **date range + template**.
2. System runs **greedy auto-draft** = `most-constrained-first + 12 rules (DR-1..12) + labor caps`.
3. System creates **1 Schedule (DRAFT)** + N **ScheduleAssignment** rows.
4. Manager reviews — empty cells flagged **understaffed** + warnings shown.
5. Manager edits via **drag-drop** (with suggestions; **override-with-warning** allowed).
6. Manager taps **Publish** → status `PUBLISHED`, staff notified.
7. Editing a published schedule is still allowed → every change auto-notifies affected staff.

**Edge cases (chốt):**

- No staff satisfies the slot constraints → leave empty + flag understaffed. System does NOT auto-hire; Manager fills manually (override warning if needed).
- Manager wants a redo → **"Scrap draft"** → status `DELETED` → generate again.
- New range overlaps an existing PUBLISHED schedule → **BR-SC1 blocks**: *"Date range overlap Schedule X"*.
- Staff suddenly UNAVAILABLE (sick) → Manager edits the published schedule, swaps cover, staff notified.

---

## 3. Shift-Swap Flow (Business Process D.3)

State machine (chốt):

```
Staff A request              → PENDING_PEER
  Staff B accept             → PENDING_MANAGER
    Manager approve          → APPROVED   (swap staff_id on both assignments; both staff notified)
  Staff B decline            → DECLINED   (A informed; A may try another colleague)
  Manager reject             → REJECTED   (with reason; A + B informed)
Staff A withdraw (B not yet responded) → CANCELLED
```

**Concurrency guard:** if either of the two assignments was changed while the request was pending → optimistic lock detects it → swap fails with *"schedule changed, refresh"*.

---

## 4. Concurrency Strategy (memory `project-logical-erd-concurrency`)

- **ScheduleAssignment** uses **`Version int` (optimistic locking)** — NOT polling (`UpdatedAt` cursor).
- **Why:** Manager batch-edit + Staff swap request create real write conflicts, but scheduling is not a realtime-polled screen, so no polling cursor needed.
- Pattern (same as Ticket/Order):
  ```sql
  UPDATE ScheduleAssignment SET ..., Version = Version + 1, UpdatedAt = sysutcdatetime()
  WHERE Id = @id AND Version = @oldVersion;   -- 0 rows → 409 conflict
  ```

---

## 5. User-Story Backlog (21 stories — `RPOM_Backlog_KF1_TenCard.txt`)

**Owner**
- `US-OWN-01` — CRUD Work Position
- `US-OWN-02` — Gán default_position cho nhân viên
- `US-OWN-03` — Tạo/sửa Schedule Template

**Manager (scheduling)**
- `US-MGR-S01` — Cấu hình ô template (thứ × ca × vị trí → số người)
- `US-MGR-S02` — Generate bản nháp lịch từ template
- `US-MGR-S03` — Review bản nháp (ô trống/understaffed + cảnh báo)
- `US-MGR-S04` — Sửa bản nháp (kéo-thả + gợi ý + override cảnh báo)
- `US-MGR-S05` — Publish lịch
- `US-MGR-S06` — Sửa lịch đã publish + auto notify
- `US-MGR-S07` — Duyệt/từ chối yêu cầu đổi ca
- `US-MGR-S08` — Scrap (xoá) bản nháp trước khi publish

**Staff**
- `US-STF-01` — Khai báo weekly shift preference (UNAVAIL/AVAIL/PREFERRED)
- `US-STF-02` — Xem lịch làm việc của mình
- `US-STF-03` — Nhận notification khi lịch thay đổi
- `US-STF-04` — Gửi yêu cầu đổi ca với đồng nghiệp
- `US-STF-05` — Accept/decline yêu cầu đổi ca
- `US-STF-06` — Rút lại yêu cầu đổi ca (PENDING_PEER)

**System**
- `US-SYS-S01` — Thuật toán greedy auto-draft
- `US-SYS-S02` — Áp 12 draft rule (DR-1..12) khi auto-fill
- `US-SYS-S03` — Notify nhân viên ảnh hưởng khi sửa lịch publish
- `US-SYS-S04` — Notify 2 nhân viên khi swap được duyệt

---

## 6. ⛔ Open Gaps — brainstorm needed before v2 build

These were **never fully chốt** and must be resolved before implementation:

1. **12 draft rules (DR-1..12) — content missing.** Only the label "12 rules" survives in the sources; the actual rule definitions were dropped during the docs reconcile pass. **Biggest gap.** Need a fresh brainstorm to re-specify each rule.
2. **Labor caps — not concrete.** `Product_Brief` mentions `44h/week, 8h/day` but these were never turned into enforceable rules with rounding/edge behavior.
3. **Physical schema — not designed.** No Area G tables in `Logical_ERD.dbml`. Columns, PKs, FKs, indexes, and the `Version` / `UpdatedAt` field placement all still need to be laid out per the naming convention ([[feedback-naming]]).

---

## 7. Cross-references

- Deferral is recorded in: `KF1_StaffScheduling.md:12` (breaking change note), `:237` (open item), `Requirements.md` (FR-MGR-06, FR-SYS-01..04 all DEFERRED), `Features_and_Screens.md:180`, `Product_Brief-verify.md:80`.
- Concurrency: memory `project-logical-erd-concurrency`.
- Naming for future schema: memory `feedback-naming`.
