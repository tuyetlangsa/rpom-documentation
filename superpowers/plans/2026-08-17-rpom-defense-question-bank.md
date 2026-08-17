# RPOM Defense Question Bank Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development
> (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use
> checkbox (`- [ ]`) syntax for tracking.

**Goal:** Produce and validate an exactly 100-question Vietnamese RPOM defense study guide.

**Architecture:** One cross-cutting Markdown guide is divided into nine numbered domains. Every
question uses the same four-part answer contract so it works both as oral rehearsal and as a deeper
reference. Accuracy is checked against the current feature specifications and source-linked runtime
guides.

**Tech Stack:** Markdown, `rg`, shell-based structural checks, RPOM documentation repository.

## Global Constraints

- Exactly 100 uniquely numbered questions.
- Preserve the approved 8/8/15/15/12/10/12/9/11 distribution.
- Each question must contain `Câu hỏi`, `Trả lời mẫu`, `Nếu hội đồng hỏi sâu`, and `Tránh`.
- No generic textbook answer may replace project-specific behavior.
- Do not claim deferred or unimplemented behavior is available.

---

### Task 1: Create the question-bank framework and product/access groups

**Files:**
- Create: `04-specs/RPOM_Capstone_Defense_100_Questions.md`

- [ ] Write the usage guide and questions 1–16.
- [ ] Check product scope, roles, permission and page-access claims against current docs.

### Task 2: Add menu, pricing, discount and sale groups

**Files:**
- Modify: `04-specs/RPOM_Capstone_Defense_100_Questions.md`

- [ ] Write questions 17–46.
- [ ] Check price specificity, snapshots, discount recompute, Ticket/Order lifecycle and table-lock behavior.

### Task 3: Add KDS, ATC, inventory and return groups

**Files:**
- Modify: `04-specs/RPOM_Capstone_Defense_100_Questions.md`

- [ ] Write questions 47–68.
- [ ] Check ATC formula/estimator/isolation and stock ledger/restock behavior.

### Task 4: Add payment, invoice, reservation, report and AI groups

**Files:**
- Modify: `04-specs/RPOM_Capstone_Defense_100_Questions.md`

- [ ] Write questions 69–89.
- [ ] Check QR idempotency, invoice snapshots, MInvoice lifecycle, reservation windows and AI grounding.

### Task 5: Add architecture group and validate the whole document

**Files:**
- Modify: `04-specs/RPOM_Capstone_Defense_100_Questions.md`

- [ ] Write questions 90–100.
- [ ] Assert numbering is exactly 1–100 with no duplicates or gaps.
- [ ] Assert all four required labels occur exactly 100 times.
- [ ] Run `git diff --check` and inspect the final diff.
