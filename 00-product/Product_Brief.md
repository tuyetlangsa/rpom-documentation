# Product Brief: RPOM — Restaurant POS & Operations Management Platform

**Date:** 2026-07-04 (Partially reconciled)
**Author:** Business Analyst (discovery facilitated with the project team)
**Status:** Partially reconciled — see `docs/verify/Product_Brief-verify.md` for outstanding caveats.

> **Partially reconciled 2026-07-04.** Feature status flags corrected (AI, Staff Scheduling, NextGuest -> DEFERRED). Screen count corrected to 64 implemented. Stack updated (polling sync, SePay, 2 frontend apps). Original version: 2026-05-22.

---

## 1. Executive Summary

RPOM is a **web-based Restaurant POS & Operations Management Platform** for **full-service, mid-range Vietnamese restaurants**. It unifies reliable day-to-day **operations management** — ordering, kitchen coordination, payment, table reservation, ingredient/BOM/stock — with **traditional reporting** to replace the disconnected tools and paper workflows that small restaurants juggle today.

An **AI Operations Assistant** (conversational chat sidebar + proactive notifications) is planned for a future release (v2); its data model exists but no handlers, endpoints, or UI have been built.

**Key Points:**
- **Problem:** Full-service restaurants run on legacy POS, paper-based kitchen communication, and static reports that non-technical managers cannot turn into decisions.
- **Solution:** One integrated web platform — POS + operations management + reporting.
- **Target Users:** Full-service mid-range Vietnamese restaurants — Owner, Manager, and operational staff (Order Staff, Cashier, Kitchen Staff).
- **Timeline:** One academic capstone cycle.

---

## 2. Problem Statement

### The Problem

Many small and mid-sized Vietnamese full-service restaurants still operate on legacy POS systems built only for basic data recording and fixed reports. Front-of-house to kitchen communication frequently relies on handwritten notes. Reports are static and require manual interpretation, leaving non-technical managers unable to explore data or make timely, data-driven decisions.

> **BA evidence note:** This problem statement is validated through the **project team's own personal F&B experience** — credible insider knowledge, but a **single-perspective source**. There is confirmation-bias risk.

### Who Experiences This Problem

Owners, managers, and operational staff of full-service restaurants — every role in the daily service loop.

**Primary Users:**
- Restaurant **Owner** — configures the business, controls access, oversees performance.
- Restaurant **Manager** — monitors operations, reads reports, schedules staff.
- **Operational staff** — Order Staff, Cashier, Kitchen Staff running the service loop.

**Secondary Users:**
- Admin (software vendor) — provisions tenants and supports onboarding only.
- Guest (customer) — anonymous, QR-based self-order.
- Customer — interacts only through staff; not a system user.

### Current Situation

Legacy POS for order/payment recording; paper tickets between FOH and kitchen; spreadsheet or POS-exported fixed reports interpreted manually.

**Pain Points:**
- Miscommunication between front-of-house and kitchen.
- Human error in order taking, totalling, and hand-offs.
- Static reports — no dynamic exploration.
- Non-technical managers struggle to extract actionable insight from data.

---

## 3. Target Users

### User Personas

#### Persona 1: The Owner
- **Role:** Restaurant owner. Sets up and maintains master data; controls roles/access.
- **Goals:** Control, oversight, profitability.
- **Pain Points:** Cannot see real business performance; setup is painful.
- **Technical Proficiency:** Low to medium.

#### Persona 2: The Manager
- **Role:** Oversees daily operations, reads reports, manages staff schedules.
- **Goals:** Smooth operations; understand performance.
- **Pain Points:** Static reports are hard to interpret.
- **Technical Proficiency:** Low.

#### Persona 3: Operational Staff
- **Role:** Order Staff / Cashier / Kitchen Staff running the live service loop.
- **Goals:** Fast, accurate service.
- **Pain Points:** Paper-based hand-offs, no real-time visibility.
- **Technical Proficiency:** Low.

### User Needs

**Must Have:**
- Reliable end-to-end operations (ordering → kitchen → payment).
- Real-time FOH ↔ kitchen communication.
- Reports a non-technical manager can understand.

**Should Have:**
- Table reservation handling for phone bookings.
- Multi-method payment.

**Nice to Have:**
- Predictive/forecasting analytics (future).
- Multi-branch consolidation (future).

---

## 4. Proposed Solution

### Solution Overview

RPOM is a single web platform covering the full restaurant operations lifecycle — from table setup and menu configuration, through dine-in ordering, kitchen coordination, payment, ingredient/BOM/stock, and reporting. The platform is organized into 8 subsystems across 64 implemented screens (~17 additional screens in deferred pipeline):

| # | Subsystem | Primary user | Screens | Status |
|---|---|---|---|---|---|
| 0 | Common / Shared | All roles | 6 | Implemented |
| 1 | Master Data Management | Owner | 17 | Implemented |
| 2 | POS / Order Management | Order Staff | 16 | Implemented |
| 3 | KDS (Kitchen Display) | Kitchen Staff | 10 | Implemented |
| 4 | Cashier / Payment | Cashier | 14 | Implemented |
| 5 | Reporting & Analytics | Manager · Owner | 1 (WinReports, 9&#43; tabs) | Implemented |
| 6 | Staff Scheduling | Owner · Manager · Staff | 0 | DEFERRED |
| 7 | NextGuest (Self-Order) | Guest (anonymous) | 0 | DEFERRED |

Full feature list: `docs/01-requirements/Features_and_Screens.md`.

### Key Capabilities

1. **POS & Bill Lifecycle Management** — Open/serve/close the bill across a customer session, with table operations (transfer, merge, split, damaged-dish refund).

2. **Real-time Kitchen Display System (KDS)** — Auto-routes orders to kitchen stations; tracks preparation status (PENDING → PROCESSING → READY → DONE); replaces paper tickets.

3. **Multi-method Payment** — Cash and QR payments, multiple transactions per bill, VAT invoice data capture, shift cash count with variance.

4. **Operations Management — Reservation** — Phone-booking table reservations with derived table-hold.

5. **Inventory & Recipe Management** — Ingredient items, per-item unit conversion, Bill of Materials (BOM), stock adjustments (STOCK_IN / ADJUST_IN / ADJUST_OUT), automatic DEDUCT on cooking.

6. **Reporting & Analytics** — Predefined revenue/item/category/top-sellers reports, ingredient consumption, stock level alerts.

7. **Customer Self-Order via QR (NextGuest)** — DEFERRED. Data model ready but no endpoints or UI built. QR payment is handled by Cashier (in-person scanning).

8. **Staff Scheduling** — DEFERRED. All features (FE-71 to FE-80) postponed past v1. No domain entities, endpoints, or UI exist.

### What Makes This Different

Local incumbents (KiotViet, iPOS.vn) and international products (Square) provide fixed reports only. RPOM focuses on restaurant-specific operations (real-time KDS, BOM/stock management, table operations) with Vietnamese localization and a unified web platform across all roles.

### Minimum Viable Solution

Build order dictated by dependency chain:

**Core (cannot be cut):**
- **System Configuration** (master data) — foundation.
- **Sales Operation** — POS, KDS, Cashier — produces data.
- **Reporting** — consuming data.

**Deferred (beyond v1):**
- **Staff Scheduling** — depends only on configuration; outside critical chain.
- **NextGuest (Customer Self-Order)** — QR self-order subsystem.
- **AI Operations Assistant** — conversational chat + proactive notifications.

---

## 5. Success Metrics

RPOM's success is evaluated on a **two-pillar dependency chain**:

```
   Pillar 1: OPERATIONS MANAGEMENT  (reliable + correct)
              │ produces correct data
              ▼
   Pillar 2: REPORTING  (correct aggregation)
```

### Primary Metrics

**Metric 1 — Operational Reliability (Pillar 1a)**
- Target: All business flows (F1–F7, E1–E4, F10) execute correctly end-to-end; concurrent multi-staff use does not corrupt data.
- Measurement: Scripted flow tests + concurrency test + state-machine review.

**Metric 2 — Data Correctness (Pillar 1b)**
- Target: 100% correct results on defined test scenarios (bill totals, VAT, service charge, report aggregations, stock deduction).

### Secondary Metrics

- Reporting correctness (Pillar 2): charts aggregate verified data accurately.
- Usability: operational staff complete core tasks with minimal training.

### Success Criteria (Must Achieve)

- The critical chain (config → sales → reports) works end-to-end and correctly.

---

## 6. Market & Competition

### Market Context

**Target Market Segment:** Full-service, mid-range Vietnamese restaurants — table service, real kitchen, shift-based staff, customers who book tables.

### Competitive Landscape

| Aspect | KiotViet | iPOS.vn | Square | RPOM |
|---|---|---|---|---|
| Restaurant-specific | Partial | Yes | Partial | Yes |
| KDS | Basic | Good | Basic | Real-time KDS |
| AI conversational | None | None | None | Planned (v2) — Tool-bound LLM + RAG |
| VN localization | Yes | Yes | No | Yes |
| Self-order QR | No | No | Limited | Planned (NextGuest) |
| Inventory/BOM | Limited | Limited | No | Yes (BOM, stock movement) |

### Competitive Advantages

- Restaurant-specific, full-service operations focus.
- Vietnamese localization (VAT invoice, local payment methods, Vietnamese-language).
- Real-time KDS, table operations, BOM/stock management — deeper than general POS providers.

---

## 7. Business Model & Pricing

> **Note:** RPOM is an academic capstone. The business model below is **illustrative** — not a commercialization plan.

### Revenue Model

Tiered SaaS subscription (Basic / Standard / Premium) per restaurant size and feature depth.

---

## 8. Technical Considerations

### Technical Requirements

**Platform:** Web application (React SPA + ASP.NET Core Web API).

**Integrations Required:**
- QR payment provider (SePay webhook).
- AI/LLM service (Anthropic Claude SDK) — data model ready, implementation deferred to v2.
- Printers (ESC/POS over TCP/IP).

**Technical Constraints:**
- 3-person team — 2 backend, 1 frontend.
- 64 implemented screens (+ ~17 deferred) against a single frontend developer.
- One academic cycle of build time.

### Technology Stack

| Layer | Technology |
|---|---|
| **Frontend — POS** | React 19 + TypeScript + Vite 8 (SPA) |
| **Frontend — ERP** | Next.js 16 + React 19 + TypeScript (SSR/hybrid) |
| **Backend API** | ASP.NET Core 10 + Minimal API + MediatR CQRS + FluentValidation |
| **Real-time** | Polling-based version sync (no WebSocket) — DomainVersion table, 5 scopes, FE polls 2-60s |
| **Database** | PostgreSQL 17 + pgvector |
| **Background Jobs** | Quartz.NET — outbox dispatch, report cache refresh |
| **AI/LLM** | Anthropic Claude SDK (tool-using agent) — data model ready, implementation deferred |
| **Auth** | JWT + BCrypt + permission-based RBAC |
| **Logging** | Serilog → Seq |
| **Printing** | ESC/POS over TCP/IP |

### Database Schema

~70 tables across 10 domain areas (Access, Restaurant/Setup, Menu/Catalog, Operations/Config, Sales, Reservation, Inventory, AI, Configuration, Audit). AI tables exist but are unreferenced in application code (deferred). Full detail: `docs/02-domain/Logical_ERD.md`.

### Security & Compliance

- Role/permission-based access control (flat permission strings, direct account-permission mapping).
- Cross-cutting polymorphic AuditLog on all operational/configuration changes.
- Vietnamese VAT invoice data capture.
- Vietnamese labor-hour caps in staff scheduling rules (deferred with Staff Scheduling).

---

## 9. Risks & Mitigation

### High Priority Risks

**Risk 1: Frontend capacity bottleneck**
- Mitigation: Critical-chain priority; aggressive component reuse; KF1 as schedule buffer.

**Risk 2: Scope vs. timeline (3 KFs, ~80 features, 64 implemented screens)**
- Mitigation: Critical-chain-first build order; KF1 as buffer; precise MVP cut-line.

---

## 10. Resource Estimates

### Team

- **Duong Hoang Long** — Team Leader / Backend Developer
- **Luong Hong My** — Backend Developer
- **Nguyen Duc Thinh** — Frontend Developer
- **Supervisor:** Than Thi Ngoc Van

### Timeline

Per academic capstone schedule. Internal phasing: Design (ERD, UI) → Development (config → sales → reports) → Testing → Demo / Defense.

---

## 11. Dependencies

### Internal Dependencies

- System Configuration must exist before Sales can run.
- Sales must produce data before Reports is meaningful.

### External Dependencies

- QR payment provider sandbox (SePay).
- Printer hardware for testing.

---

## Appendix — Research Sources

- `docs/01-requirements/Features_and_Screens.md` (built features)
- `docs/02-domain/Logical_ERD.md` (data model)
- `docs/05-architecture/System_Overview.md` (architecture)
- `docs/00-product/Project_Introduction.md` (project background)
- `Rpom-backend/README.md` (stack, setup)
- `Rpom-backend/CLAUDE.md` (backend architecture rules)

---

**Document Status:** Partially reconciled — see `docs/verify/Product_Brief-verify.md` for caveats.
**Last Updated:** 2026-07-04 — Fixed feature status (AI, Scheduling, NextGuest -> DEFERRED), corrected screen count (119 -> 64), replaced SignalR with polling, replaced VNPay with SePay, split frontend into 2 apps.
