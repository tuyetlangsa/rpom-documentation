# RPOM — Project Introduction

**Project:** Restaurant POS and Operations Management Platform (RPOM)
**Date:** 2026-07-04 (Reconciled)
**Status:** Reconciled — trimmed from original Report 1, updated to current project state.

> **Reconciled 2026-07-04**. Trimmed from original Report 1 (January 2026). Removed report boilerplate, updated team/stack, retained project background and scope.

---

## 1. Project Information

- **Project name:** Build a Restaurant POS and Operations Management Platform with AI support (RPOM)
- **Group:** SP26SE — Capstone Project
- **Software type:** Web application

## 2. Project Team

### Supervisor

| Full Name | Email | Phone Number | Title |
|---|---|---|---|
| Than Thi Ngoc Van | VanTTN2@fe.edu.vn | — | Lecturer |

### Team Members

| Full Name | Email | Phone Number | Role |
|---|---|---|---|
| Duong Hoang Long | longdhse182281@fpt.edu.vn | 0582311097 | Leader / Backend Developer |
| Luong Hong My | mylhse184354@fpt.edu.vn | 0772543889 | Backend Developer |
| Nguyen Duc Thinh | thinhndse194492@fpt.edu.vn | 0708877326 | Frontend Developer |

---

## 3. Product Background

In Vietnam, the food and beverage (F&B) industry is rapidly expanding, yet many small and mid-sized restaurants still rely on traditional point-of-sale (POS) systems and manual workflows to manage daily operations. These legacy systems primarily focus on basic data recording and fixed reports, which fall short in offering managers the flexibility to explore data dynamically. Communication between front-of-house staff and the kitchen frequently depends on paper-based notes, resulting in miscommunication, slower service, and human errors.

To address these challenges, our team proposes **RPOM** — a Restaurant POS and Operations Management Platform that combines real-time operations management with traditional reporting. An **AI Operations Assistant** (conversational chat + proactive notifications) is planned for v2.

**Key features of the system:**
- **Streamlined POS and bill lifecycle management** — accurate order handling, table operations (transfer, merge, split), damaged-dish refund.
- **Real-time Kitchen Display System (KDS)** — auto-routes orders to kitchen stations, tracks preparation status from New to Done.
- **Multi-method payment processing** — cash and QR-based payments, VAT invoice data capture, shift cash count with variance.
- **Predefined operational reports** — revenue over time, top-selling items, category revenue, ingredient consumption, stock level alerts.
- **AI Operations Assistant** — conversational LLM agent (Anthropic Claude SDK) accessible as a chat sidebar on every screen. Uses a whitelisted tool layer for live data and RAG over business documentation. Also proactively pushes notifications (low-stock alerts, end-of-day summaries). **(deferred — not in v1)**
- **Customer Self-Order via QR (NextGuest)** — guests scan a table QR, view menu, order, and view bill total without installing an app. **(deferred — not in v1)**
- **Table reservation management** — phone bookings with derived table-hold, multi-table booking, seat management.
- **Staff scheduling** — weekly rosters from reusable templates with auto-draft generator respecting labor-hour limits, shift swap requests. **(deferred — not in v1)**
- **Ingredient / BOM / Stock management** — raw-material items, per-item unit conversion, recipe (Bill of Materials), stock adjustments (STOCK_IN, ADJUST_IN, ADJUST_OUT), automatic deduction on cooking.

By combining operational efficiency with intelligent insights, RPOM empowers restaurant owners and managers to focus on customer experience and strategic decisions rather than logistical bottlenecks.

---

## 4. Existing Systems

### 4.1. KiotViet (https://www.kiotviet.vn)

**Pros:** Well-established Vietnamese POS provider; cloud-based; comprehensive inventory and predefined reporting; native VN payment integrations (VNPay, MoMo, ZaloPay).

**Cons:** General-purpose — not restaurant-specialized; no AI agent or conversational interface; KDS capabilities basic; fixed dashboards.

### 4.2. iPOS.vn (https://ipos.vn)

**Pros:** Restaurant-specific; strong table management and KDS; integrates with delivery platforms.

**Cons:** Fixed reporting — no ad-hoc exploration; no AI agent; expensive for small venues; feature-heavy UX.

### 4.3. Square for Restaurants (https://squareup.com/us/en/restaurants)

**Pros:** Mature international product; integrated payment processing; strong reporting.

**Cons:** Not localized for Vietnam; no AI conversational interface; USD pricing; English-only support.

**RPOM's differentiator:** Restaurant-specific feature depth (real-time KDS, BOM/stock management, table operations) with Vietnamese localization and a unified web platform across all roles.

---

## 5. Technology Stack

| Layer | Technology |
|---|---|
| **Frontend — POS** | React 19 + TypeScript + Vite 8 (SPA) |
| **Frontend — ERP** | Next.js 16 + React 19 + TypeScript (SSR/hybrid) |
| **Backend API** | ASP.NET Core 10 + Minimal API + MediatR CQRS + FluentValidation |
| **Real-time** | Polling-based version sync (no WebSocket) — DomainVersion table, 5 scopes, 2-60s intervals |
| **Database** | PostgreSQL 17 + pgvector |
| **Background Jobs** | Quartz.NET |
| **AI/LLM** | Anthropic Claude SDK — data model ready, implementation deferred |
| **Auth** | JWT + BCrypt + permission-based RBAC |
| **Logging** | Serilog → Seq |
| **Printing** | ESC/POS over TCP/IP |
| **Payment** | SePay (webhook-based QR payment gateway) |

---

## 6. Project Scope

### 6.1. Major Features by Actor

#### Owner
- Configure spatial layout (Counter/Area/Table)
- Manage menu catalog (Items, Categories, Choice Categories, Set Menus)
- Configure pricing strategies (Price Tables, Variants, Entries)
- Manage discount policies (bill-level, quantity-based)
- Control access and permissions (Roles, Staff Accounts, Permission overrides)
- Manage operational config (Shifts, Kitchen Stations, Printers, Payment Methods)
- Manage raw-material items, unit conversions, BOM/recipes
- Perform manual stock adjustments (STOCK_IN, ADJUST_IN, ADJUST_OUT)

#### Order Staff
- View floor plan, open bills
- Take orders, configure SET_MENU items, send to kitchen
- Table operations (transfer, merge, split)
- Cancel items with reason, damaged-dish refund
- Record phone reservations, seat arriving guests
- Generate Customer Self-Order QR (deferred)

#### Cashier
- Open/close shifts with cash count by denomination
- Review bills, apply discount policies
- Process multi-method payments (cash + QR)
- Capture VAT invoice information
- Manage reservations

#### Kitchen Staff
- View incoming orders on KDS in real-time
- Update cooking status (PENDING → PROCESSING → READY → DONE)
- Toggle item availability (out-of-stock alert to FOH)
- Track preparation time, view delayed-order alerts

#### Manager
- View live reports (revenue, items, categories, top sellers)
- Use AI Operations Assistant (conversational chat on every screen) (deferred)
- Receive proactive AI notifications (low-stock alerts, EOD summaries) (deferred)
- Export reports to Excel/PDF
- Build weekly staff schedules, approve shift swaps (deferred)

#### Guest (Customer Self-Order — anonymous, QR-based) (all deferred)
- View menu scoped to Area
- Add/edit/remove items in shared cart (real-time sync)
- Send order to kitchen
- View bill total

### 6.2. Limitations and Exclusions

| Code | Description |
|---|---|
| LE-01 | Dine-in only — no 3rd-party delivery integration (GrabFood, ShopeeFood, etc.) |
| LE-02 | Single-tenant, single restaurant — no multi-branch support |
| LE-03 | AI Operations Assistant is tool-bound — whitelisted read-only tools only; no free-form SQL or write actions |
| LE-04 | Inventory: single warehouse — no multi-warehouse, no batch/lot tracking, no expiry tracking |
| LE-05 | Inventory: no cost/COGS calculation — quantity-only tracking |
| LE-06 | Inventory: no supplier or purchase-order management |
| LE-07 | Inventory: modifiers do not affect stock — Extra cheese adds price only, no ingredient deduction |
| LE-08 | Customer Self-Order: guests cannot pay through phone; no item cancellation after send; no discount application |
| LE-09 | Customer Self-Order: anonymous token-based — no phone OTP, no customer account |
| LE-10 | Post-payment: no reopen flow — CLOSED is hard terminal; corrections require a new Ticket |
| LE-11 | VAT invoice: data capture only — no live integration with VNPT/MISA/Viettel |

---

**Document Status:** Reconciled — 2026-07-04
**Last Updated:** 2026-07-04 — Fixed feature status (AI, NextGuest, Staff Scheduling → DEFERRED). Replaced SignalR with polling + VNPay with SePay. Split frontend into 2 rows (POS: React+Vite, ERP: Next.js). Updated document opening and differentiator section.
