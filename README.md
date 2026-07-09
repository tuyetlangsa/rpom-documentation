# RPOM — Project Knowledge Base

**RPOM** = Restaurant POS & Operations Management Platform (FPT Capstone, SU26).

This folder is the **single source of BA/design knowledge** for the project. It is organized by domain into numbered sections. When a document disagrees with the built code, **the source code wins** — the code repos are the runtime truth, these docs are the shared understanding.

> **Reconciliation status:** structure standardized 2026-07-03. Per-document content reconciliation against source code is ongoing — see each file's header note.

---

## How the knowledge is organized

| Section | Contains | Read when you want to… |
|---|---|---|
| [`00-product/`](00-product/) | Product Brief, Project Introduction | understand *why* the product exists, who it's for, the business model |
| [`01-requirements/`](01-requirements/) | Requirements (FR+NFR), Features & Screens, `use-cases/` (KF1–KF3) | know *what* must be built and the screen/use-case catalog |
| [`02-domain/`](02-domain/) | Glossary, Conceptual ERD, Logical ERD (`.md` + `.dbml`) | learn domain terms, roles, permissions, and the data model |
| [`03-processes/`](03-processes/) | Business Flows (consolidated — all flows in one file) | trace *how* real operations run end-to-end |
| [`04-specs/`](04-specs/) | Pricing, Versioning Strategy, AI Operations Assistant, Business Rules | dig into a specific subsystem's design + rules |
| [`05-architecture/`](05-architecture/) | System Overview, Tech Stack | see layered architecture, subsystems, data flows, stack |
| [`diagrams/`](diagrams/) | `.drawio` sources (context, system architecture, screen flows, use-case) | open/edit the diagrams |
| [`06-design-history/`](06-design-history/) | Dated `specs/` + `plans/` (feature design records) | see *why a decision was made on a date* — immutable records |
| [`07-features/`](07-features/) | 14 feature specifications (access, ordering, KDS, reports, discount policies, etc.) | understand a feature's domain model, endpoints, and flow in depth |
| [`_archive/`](_archive/) | Raw research CSVs, backlog fragments, legacy SQL dump | reference original raw inputs (not maintained) |
| [`verify/`](verify/) | Doc review reports and TODO files from reconciliation passes | check doc quality, track fixes needed |

---

## The system, in one screen

RPOM is a multi-subsystem restaurant platform. The backend (`Rpom-backend`, .NET 10) is organized into these domain areas — this is the **canonical map** of what the system does:

| Domain area | Responsibility |
|---|---|
| **Access** | RBAC: staff accounts, permissions (direct-assign, no inheritance), modules/pages, roles |
| **Menu & Catalog** | Categories, items, modifiers, choice categories, set menus, UoM |
| **Pricing** | 3-layer price tables / price entries / price variants (see `04-specs/Pricing.md`) |
| **Restaurant** | Spatial: areas, tables, counters, table locks |
| **Sales** | Tickets, orders, cart items, payments, cash drawer, invoices (VAT) |
| **Operations** | Shifts, discount policies, kitchen stations, printing, POS terminals, customer displays, notifications |
| **Inventory** | BOM/recipes, item stock, UoM conversion, stock movements |
| **Reservation** | Table reservations + reservation-tables |
| **Configuration** | Runtime config values, rounding config |
| **Audit** | Centralized polymorphic audit log |
| **AI** | AI Operations Assistant: conversations, messages, tool-call logs, RAG chunks, notifications |

Frontends: **NextCashier / NextOrder / KDS** (Operations-Management-System-FE), **NextERP** (ERP web / admin). NextGuest (QR self-order) was merged into the POS app and is **DEFERRED** — see Features_and_Screens Subsystem 7.

---

## Design-history status legend

Files in `06-design-history/` carry a status banner:

- ✅ **Implemented** — feature is present in source code (dated design record; code is current truth)
- 📌 **Decision record** — still-relevant architectural decision
- 📋 **Reference catalog** — descriptive inventory kept for reference
- 🚧 **In progress** — active work

---

## Source repos (separate git repos — the runtime truth)

- `Rpom-backend/` — .NET 10 backend (Domain / Application / Infrastructure / Api / Worker)
- `Operations-Management-System-FE/` — Cashier / Order / Kitchen frontends
- `NextERP/` — ERP admin web
- Each repo keeps its own internal `docs/`; those are **not** duplicated here.
