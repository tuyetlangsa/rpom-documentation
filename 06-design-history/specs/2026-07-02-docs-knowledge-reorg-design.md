# Docs Knowledge Base — Reorganization & Reconciliation Design

> **Status:** 🚧 In progress — this reorganization task (2026-07-03).

**Date:** 2026-07-02
**Status:** 🚧 In progress
**Goal:** Reorganize the parent-repo `docs/` folder into a single, domain-grouped knowledge base whose content matches the *current* system, delete dead files, and consolidate the superpowers design-history.

---

## 1. Principles (locked with the dev)

1. **Source code is the source of truth.** When a doc contradicts the built code (`Rpom-backend`, `Operations-Management-System-FE`), the code wins and the doc is corrected.
2. **Centralize into the parent-repo `docs/`.** But sub-repos (`Rpom-backend`, `Operations-Management-System-FE`, `NextERP`) are **separate git repos** — their internal docs stay in place; they are read-only reference, never relocated.
3. **Numbered subfolders** group knowledge by domain; a `README.md` is the index.
4. **Cut content + delete dead files.** Outdated / dropped material is removed, not just flagged.
5. **Raw research data → `docs/_archive/`** (kept, but out of the knowledge path).
6. **Superpowers specs/plans = immutable dated decision records.** Not rewritten — only a status banner is added; still-true design is extracted into the living specs.

## 2. Target structure

```
docs/
├── README.md                         ← NEW index / map + reconciliation status
│
├── 00-product/
│   ├── Product_Brief.md
│   └── Project_Introduction.md
│
├── 01-requirements/
│   ├── Requirements.md               ← FR + NFR
│   ├── Features_and_Screens.md       ← subsystem map + screen list
│   └── use-cases/
│       ├── KF1_StaffScheduling.md
│       ├── KF2_SalesOperation.md
│       └── KF3_RestaurantConfig.md
│
├── 02-domain/
│   ├── Glossary.md                   ← terms, roles, permissions, entities (+ actors-table folded in)
│   ├── Conceptual_ERD.md
│   ├── Logical_ERD.md
│   └── Logical_ERD.dbml
│
├── 03-processes/
│   └── Business_Flows.md             ← Business_Flows + Playbook MERGED
│
├── 04-specs/
│   ├── Pricing.md
│   ├── Versioning_Strategy.md
│   ├── AI_Operations_Assistant.md
│   └── Business_Rules.md             ← from root BusinessRule_Audit_Operational.md
│
├── 05-architecture/
│   ├── System_Overview.md            ← architecture anchor (freshest)
│   └── TechStack.md
│
├── diagrams/                         ← all .drawio
│
├── 06-design-history/                ← parent-repo superpowers/ consolidated here
│   ├── specs/
│   └── plans/
│
└── _archive/                         ← raw csv/txt/sql research data
```

## 3. Per-file disposition (complete)

### 3.1 Move + reconcile (living knowledge)
| Current | Destination | Reconcile against |
|---|---|---|
| `RPOM_Product_Brief.md` | `00-product/Product_Brief.md` | scope actually built |
| `Report1_ProjectIntroduction.md` | `00-product/Project_Introduction.md` | trim report boilerplate |
| `RPOM_Requirements.md` | `01-requirements/Requirements.md` | Application handlers + FE pages |
| `RPOM_Features_and_Screens.md` | `01-requirements/Features_and_Screens.md` | FE routes/screens + API |
| `KF1_StaffScheduling_UserStories_UseCases.md` | `01-requirements/use-cases/KF1_StaffScheduling.md` | Shifts/Access |
| `KF2_SalesOperation_UserStories_UseCases.md` | `01-requirements/use-cases/KF2_SalesOperation.md` | Cashier/Sales |
| `KF3_RestaurantConfig_UserStories_UseCases.md` | `01-requirements/use-cases/KF3_RestaurantConfig.md` | Configuration/Reports |
| `RPOM_Glossary.md` | `02-domain/Glossary.md` | Domain entities; fold in `actors-table.md` |
| `RPOM_Conceptual_ERD.md` | `02-domain/Conceptual_ERD.md` | Domain entities |
| `RPOM_Logical_ERD.md` | `02-domain/Logical_ERD.md` | **EF entities = truth** |
| `RPOM_Logical_ERD.dbml` | `02-domain/Logical_ERD.dbml` | **EF entities = truth** |
| `RPOM_Business_Flows.md` + `RPOM_Business_Process_Playbook.md` | `03-processes/Business_Flows.md` (**merged**) | Cashier/Sales/Kitchen flows |
| `RPOM_Pricing_Spec.md` | `04-specs/Pricing.md` | Pricing engine (Menu/PriceTable/PriceEntry) |
| `RPOM_Versioning_Strategy.md` | `04-specs/Versioning_Strategy.md` | `DomainVersion` + Sync |
| `RPOM_AI_Operations_Assistant_V1.md` | `04-specs/AI_Operations_Assistant.md` | `Ai/*` entities + Infrastructure |
| `BusinessRule_Audit_Operational.md` (root) | `04-specs/Business_Rules.md` | Audit + validators |
| `RPOM_System_Overview.md` | `05-architecture/System_Overview.md` | solution layout + stack |
| `TechStack_RPOM.md` | `05-architecture/TechStack.md` | `Directory.Packages.props`, package.json |

### 3.2 Move (diagrams, no content edit)
`KF3_SystemConfig_UseCase_Detailed.drawio`, `KF3_SystemConfig_UseCase.drawio`, `NextERP_ScreenFlow.drawio`, `RPOM_Context_Diagram.drawio`, `RPOM_System_Architecture.drawio` → `diagrams/`

### 3.3 Archive → `docs/_archive/`
`RPOM_NV_*.csv` (6), `RPOM_Business_Processes.csv`, `RPOM_Backlog_Cards.csv`, `RPOM_Backlog_*.txt`, `table definitions.sql`, `BusinessRule_Consolidation_Proposal.md` (proposal — outcomes folded into `Business_Rules.md` first)

### 3.4 Delete (dead / cruft)
`dbml-error.log`, `RPOM_KF3_part_a[a-d].txt`, `KF3_SystemConfig_UseCase_DrawingGuide.md`, `RPOM_Conceptual_ERD_Drawing_Guide_Chen.md`, `TechStack_RPOM.docx`, `.idea/`, all `.DS_Store`, `superpowers/notes/*.md` (2 transient scratchpads)

### 3.5 Superpowers design-history
- `docs/superpowers/specs/*` → `docs/06-design-history/specs/` + status banner each
- `docs/superpowers/plans/*` → `docs/06-design-history/plans/` + status banner each
- Status banner: `✅ Implemented` / `⚠️ Superseded by <x>` / `🚧 Partial` — decided by checking the code
- `Rpom-backend/docs/superpowers/*` — **stays in backend repo** (separate repo); referenced, not moved

## 4. Reconciliation approach (per living doc)

For each doc in §3.1: read the doc, read the matching Domain entities / Application handlers / FE routes, then (a) fix statements the code contradicts, (b) delete sections describing dropped/never-built features, (c) add missing built features only where the doc's purpose demands it (no scope creep into unrelated detail). Every entity/field/flow claim must trace to a real file — no guessing.

## 5. Out of scope
- Editing source code, tests, or migrations.
- Relocating or rewriting sub-repo internal docs (`Rpom-backend/docs/*`, `Operations-Management-System-FE/docs/*`).
- Regenerating `.drawio` diagram XML (moved as-is).
- Full rewrite of superpowers specs (banner only).

## 6. Execution order
1. Create folder skeleton + `_archive/`.
2. `git mv` files to destinations (preserve history) — no content change yet.
3. Delete cruft (§3.4) and archive raw data (§3.3).
4. Consolidate superpowers → `06-design-history/` + banners (§3.5).
5. Reconcile each living doc against source code (§3.1, §4).
6. Merge Business_Flows + Playbook.
7. Write `README.md` index.
8. Commit.
