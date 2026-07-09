# Verification: Project_Introduction.md

**Target:** `/Users/tuyetlangsa/CapstoneProject/docs/00-product/Project_Introduction.md`
**Verification against (cross-referenced sources):**
- `Product_Brief.md` (PB)
- `TechStack.md` (TS)
- `System_Overview.md` (SO)
- `Features_and_Screens.md` (FS)
- `Rpom-backend/README.md` (RM)

**Verification date:** 2026-07-04
**Overall status:** RECONCILED WITH ERRORS (3 incorrect claims, 4 misleading-presentation issues)

---

## 1. Project Information

| Claim | Result | Evidence |
|-------|--------|----------|
| Project name: RPOM | ✅ | PB §1, SO §1, RM §1 — identical |
| Group: SP26SE — Capstone Project | ⚠️ Not verified | No source file references "SP26SE". Accept as team-asserted. |
| Software type: Web application | ✅ | PB §1: "web-based", SO §1: "nền tảng web" |

---

## 2. Project Team

### Supervisor

| Claim | Result | Evidence |
|-------|--------|----------|
| Than Thi Ngoc Van | ✅ | PB §10: "Supervisor: Than Thi Ngoc Van" |
| VanTTN2@fe.edu.vn | ⚠️ Unverified | Email only appears in Project_Introduction.md; no cross-source confirmation |
| Lecturer | ✅ | PB §10 lists as "Supervisor" — consistent |

### Team Members

| Claim | Result | Evidence |
|-------|--------|----------|
| Duong Hoang Long — Leader / Backend Developer | ✅ | PB §10: "Duong Hoang Long — Team Leader / Backend Developer" |
| Luong Hong My — Backend Developer | ✅ | PB §10: "Luong Hong My — Backend Developer" |
| Nguyen Duc Thinh — Frontend Developer | ✅ | PB §10: "Nguyen Duc Thinh — Frontend Developer" |
| Emails (longdh..., mylh..., thinhnd...) | ⚠️ Unverified | Only appear in Project_Introduction.md; phone numbers also unconfirmed from source files |

---

## 3. Product Background

| Claim | Result | Evidence |
|-------|--------|----------|
| Vietnam F&B expanding; legacy POS + paper workflows | ✅ | PB §2 Problem Statement — same narrative |
| RPOM combines operations + reporting + AI Assistant | ✅ | PB §1, PB §4 — matches solution description |
| AI: conversational + proactive push notifications | ✅ | PB §1: "conversational LLM agent... proactively pushes notifications" — describes *design intent* accurately even though AI is deferred |

### Key Features List (9 items)

| # | Feature | Verdict | Evidence |
|---|---------|---------|----------|
| 1 | POS & bill lifecycle management | ✅ Implemented | FS Subsystem 2, 4 — all features marked Implemented |
| 2 | Real-time KDS | ✅ Implemented | FS Subsystem 3 — all KDS features Implemented |
| 3 | Multi-method payment (cash + QR) | ✅ Implemented | FS FE-48 to FE-51 — Implemented |
| 4 | Predefined operational reports | ✅ Implemented | FS FE-57 to FE-63 — Implemented |
| 5 | AI Operations Assistant | ❌ **NOT implemented (DEFERRED)** | FS: FE-62 "DEFERRED", FE-93 "DEFERRED". SO §4.1: "AI Assistant... chat sidebar" listed but FS confirms deferred. Domain entities exist, no endpoints or UI. |
| 6 | Customer Self-Order via QR (NextGuest) | ❌ **NOT implemented (DEFERRED)** | FS: "All Guest self-order features are DEFERRED." FE-87 to FE-92 all DEFERRED. |
| 7 | Table reservation management | ✅ Implemented | FS FE-67 to FE-70 — Implemented |
| 8 | Staff scheduling | ❌ **NOT implemented (DEFERRED)** | FS: "All Staff Scheduling features are DEFERRED." FE-71 to FE-80 all DEFERRED. |
| 9 | Ingredient / BOM / Stock management | ✅ Implemented | FS FE-81 to FE-86 — Implemented |

> **ISSUE:** The document presents all 9 features as current capabilities ("Key features of the system:"), but 3 of them (AI, NextGuest, Scheduling) are **deferred with no code in v1**. This is misleading.

---

## 4. Existing Systems (Competitive Analysis)

| Claim | Result | Evidence |
|-------|--------|----------|
| KiotViet: well-established, cloud, VN payments | ✅ | PB §6 Competitive Landscape |
| KiotViet: not restaurant-specialized, no AI, basic KDS | ✅ | PB: "Partial" for restaurant-specific; AI: "None" |
| iPOS.vn: restaurant-specific, strong table/KDS | ✅ | PB: "Yes" for restaurant-specific, "Good" for KDS |
| iPOS.vn: fixed reports, no AI, expensive | ✅ | PB: AI "None"; reports implied by limited comparison |
| Square: mature, integrated payments, reports | ✅ | PB matches |
| Square: not VN-localized, no AI, USD | ✅ | PB: VN localization "No"; AI "None" |
| RPOM differentiator: AI Assistant | ✅ | PB §1, PB §4 — identical positioning |

All qualitative competitive claims **verified** against Product_Brief.md.

---

## 5. Technology Stack

| Layer | Claim in Doc | Actual (from source) | Verdict |
|-------|-------------|---------------------|---------|
| **Frontend** | React SPA (JavaScript) | **Two apps:** POS = React 19 + Vite 8 (SPA); ERP = Next.js 16 (SSR/hybrid) | ⚠️ **Oversimplified.** Conflates two different frameworks/architectures under "React SPA." ERP is Next.js, not a pure SPA. |
| **Backend API** | ASP.NET Core 10 + Minimal API + MediatR CQRS + FluentValidation | RM: ".NET 10 + Minimal API + MediatR + FluentValidation". TS: same. | ✅ Correct |
| **Real-time** | SignalR (WebSocket) | **Polling-based version sync. NO SignalR.** SO §1: "RPOM dùng polling-based sync, không WebSocket/SignalR". SO reconciliation: "Real-time: SignalR → Polling-based version sync (no WebSocket)". FS design decision #18: "Polling-based version sync... NO WebSocket/SignalR." | ❌ **INCORRECT.** SignalR was replaced before v1. |
| **Database** | PostgreSQL 17 + pgvector | RM: "Postgres 17 + pgvector". TS: "PostgreSQL 17 + pgvector". SO: same. | ✅ Correct |
| **Background Jobs** | Quartz.NET | RM, TS, SO — all confirm Quartz.NET 3 | ✅ Correct |
| **AI/LLM** | Anthropic Claude SDK | RM, TS, SO — all confirm Anthropic.SDK 5.4.2 | ✅ Correct |
| **Auth** | JWT + BCrypt + permission-based RBAC | RM: "JWT auth + BCrypt (custom — permission-based)". TS: same. SO: "JWT + BCrypt with flat permissions" | ✅ Correct |
| **Logging** | Serilog → Seq | RM, TS, SO — all confirm | ✅ Correct |
| **Printing** | ESC/POS over TCP/IP | SO §1: "TCP/IP (ESC/POS protocol)". PB §8: "ESC/POS over TCP/IP" | ✅ Correct |
| **Payment** | VNPay REST API (sandbox) | **SePay (webhook-based).** TS: "SePay webhook — QR payment gateway". SO §1 external systems: "SePay (QR Payment Gateway)". SO reconciliation: "Payment: VNPay → SePay (webhook-based)". FS FE-50: "Process QR payment (generate QR code via SePay)." | ❌ **INCORRECT.** VNPay was replaced by SePay before v1. |

### Stack Summary
- **3 CORRECT** entries: Backend API, Database, Background Jobs, AI/LLM, Auth, Logging, Printing = 7 correct
- **2 INCORRECT** entries: Real-time (SignalR vs polling), Payment (VNPay vs SePay)
- **1 MISLEADING** entry: Frontend (conflates two frameworks)

---

## 6. Project Scope — Features by Actor

### Owner

| Claim | Verdict | Evidence |
|-------|---------|----------|
| Configure spatial layout (Counter/Area/Table) | ✅ | FS FE-66, FE-07, FE-08 — Implemented |
| Manage menu catalog (Items, Categories, Choice Categories, Set Menus) | ✅ | FS FE-09, FE-11, FE-12, FE-13 — Implemented |
| Configure pricing strategies (Price Tables, Variants, Entries) | ✅ | FS FE-14 — Implemented |
| Manage discount policies | ✅ | FS FE-23 — Implemented |
| Control access and permissions | ✅ | FS FE-19 to FE-22 — Implemented |
| Manage operational config (Shifts, Kitchen Stations, Printers, Payment Methods) | ✅/⚠️ | Implemented: FE-17 (Shifts), FE-88 (Kitchen Stations); **Partial:** FE-18 (printers — API exists, UI partial), FE-16 (payment methods — data model only, no config UI) |
| Manage raw-material items, unit conversions, BOM | ✅ | FS FE-81, FE-82, FE-83 — Implemented |
| Manual stock adjustments | ✅ | FS FE-84 — Implemented |

### Order Staff

| Claim | Verdict | Evidence |
|-------|---------|----------|
| View floor plan, open bills | ✅ | FS FE-24, FE-25 — Implemented |
| Take orders, SET_MENU, send to kitchen | ✅ | FS FE-26, FE-27, FE-29 — Implemented |
| Table operations (transfer, merge, split) | ✅ | FS FE-33, FE-34, FE-35 — Implemented |
| Cancel items, damaged-dish refund | ✅ | FS FE-31 — Implemented |
| Phone reservations, seat arriving guests | ✅ | FS FE-67 to FE-70 — Implemented |
| Generate Customer Self-Order QR | ❌ | FS FE-87 (was FE-87) — **DEFERRED** |

### Cashier

| Claim | Verdict | Evidence |
|-------|---------|----------|
| Open/close shifts with cash count | ✅ | FS FE-04, FE-05 — Implemented |
| Review bills, apply discount policies | ✅ | FS FE-44, FE-45, FE-46 — Implemented |
| Multi-method payments (cash + QR) | ✅ | FS FE-48 to FE-51 — Implemented |
| Capture VAT invoice information | ✅ | FS FE-52 — Implemented |
| Manage reservations | ✅ | FS FE-67 to FE-70 — Implemented |

### Kitchen Staff

| Claim | Verdict | Evidence |
|-------|---------|----------|
| KDS real-time | ✅ | FS FE-36 — Implemented |
| Update cooking status | ✅ | FS FE-39 — Implemented |
| Toggle item availability (OOS) | ✅ | FS FE-43 — Implemented |
| Track prep time, delayed-order alerts | ✅ | FS FE-41 — Implemented |

### Manager

| Claim | Verdict | Evidence |
|-------|---------|----------|
| View live reports | ✅ | FS FE-57 to FE-61 — Implemented |
| Use AI Operations Assistant | ❌ | FS FE-62 — **DEFERRED** |
| Receive proactive AI notifications | ❌ | FS FE-93 — **DEFERRED** |
| Export reports to Excel/PDF | ✅ | FS FE-63 — Implemented |
| Build weekly staff schedules, approve swaps | ❌ | FS FE-71 to FE-80 — all **DEFERRED** |

### Guest (Customer Self-Order)

| Claim | Verdict | Evidence |
|-------|---------|----------|
| View menu scoped to Area | ❌ | FS Subsystem 7 — all **DEFERRED** |
| Add/edit/remove items in shared cart | ❌ | Same |
| Send order to kitchen | ❌ | Same |
| View bill total | ❌ | Same |

---

## 6.2 Limitations and Exclusions

| Code | Description | Verdict | Evidence |
|------|-------------|---------|----------|
| LE-01 | Dine-in only, no delivery integration | ✅ | SO §1: same. FS Out of Scope: "3rd-party delivery integration" |
| LE-02 | Single-tenant, single restaurant | ✅ | SO §1: "Single-tenant (1 nhà hàng), không multi-branch" |
| LE-03 | AI tool-bound, read-only | ✅ | SO §1: "AI: tool-bound (chỉ đọc)" |
| LE-04 | Single warehouse, no batch/lot/expiry | ✅ | SO §1: "1 warehouse, không batch/lot tracking, không FIFO" |
| LE-05 | No cost/COGS calculation | ✅ | FS Out of Scope: "Cost / COGS calculation" |
| LE-06 | No supplier/purchase-order | ✅ | FS Out of Scope: "Supplier / Purchase Order management" |
| LE-07 | Modifiers do not affect stock | ⚠️ Not confirmed | No source file explicitly states this rule. Design assumption. F2TECH CLAUDE.md and Rpom-backend CLAUDE.md both say "Modifier IS an Item" — an Item *could* have BOM and stock deduction, but Project_Introduction.md claims modifiers are excluded. Needs design confirmation. |
| LE-08 | NextGuest: no phone payment, no cancellation, no discount | ✅ | FS: all NextGuest DEFERRED (constraints are moot until implemented) |
| LE-09 | NextGuest: anonymous token, no OTP/account | ✅ | FS: NextGuest DEFERRED |
| LE-10 | No reopen flow, CLOSED is terminal | ✅ | FS: "Removed" for FE-56. FS Out of Scope: "Refund/void after ticket is CLOSED" |
| LE-11 | VAT: data capture only, no live integration | ✅ | FS Design Decision #8: "provider integration out of scope". FS Out of Scope: "E-invoice integration with tax authority providers" |

---

## 7. Document-Level Issues

### 7.1 Reconciliation Completeness

The document claims "Reconciled 2026-07-04 — updated technology stack (Postgres + pgvector, .NET 10, Quartz.NET, Anthropic Claude SDK)."

However, the reconciliation was **incomplete**:

| What was updated | What was missed |
|-----------------|-----------------|
| Database: SQL Server → PostgreSQL 17 + pgvector | Real-time: SignalR → **Polling (no WebSocket)** |
| Background jobs: Hangfire → Quartz.NET | Payment: VNPay → **SePay** |
| AI: added Claude SDK | Feature list: AI, NextGuest, Scheduling still listed as current |
| Stack versions: .NET 10, etc. | Frontend description: conflates POS (React SPA) + ERP (Next.js) |

### 7.2 "8 subsystems" Claim

The stack table says "8 subsystems, ~119 screens":
- FS confirms 8 subsystems (0-7) per subsystem map — ✅ correct count
- "~119 screens" comes from PB §4 (9+42+15+8+14+14+12+5 = 119) — this is the **planned/designed** number, not implemented
- FS Part 2 shows ~68 screens/windows actually implemented (S6 and S7 fully deferred; S1 has 17 of 42 planned)
- ⚠️ The 119 number is aspirational, not current-state

---

## 8. Summary

| Category | ✅ Correct | ⚠️ Unverified / Partial | ❌ Incorrect |
|----------|-----------|------------------------|-------------|
| Project Info | 2 | 1 | 0 |
| Team | 3 | 1 (emails/phones) | 0 |
| Product Background | 3 | 0 | 0 |
| Key Features | 6 | 0 | 3 (AI, NextGuest, Scheduling deferred) |
| Competition | 7 | 0 | 0 |
| Stack | 7 | 1 (Frontend) | 2 (SignalR, VNPay) |
| Owner Features | 7 | 1 (partial items) | 0 |
| Order Staff Features | 5 | 0 | 1 (QR gen deferred) |
| Cashier Features | 5 | 0 | 0 |
| Kitchen Features | 4 | 0 | 0 |
| Manager Features | 2 | 0 | 3 (AI, AI notif, Scheduling) |
| Guest Features | 0 | 0 | 4 (all deferred) |
| Limitations | 10 | 1 (LE-07) | 0 |

**Critical fixes needed (3):**
1. Real-time: SignalR → **Polling-based version sync** (no WebSocket)
2. Payment: VNPay → **SePay webhook**
3. Key features list must mark AI, NextGuest, Staff Scheduling as **deferred (not in v1)**

**Recommended improvements (2):**
1. Frontend: split into two rows (POS: React SPA; ERP: Next.js) rather than conflating
2. "~119 screens" should distinguish planned vs implemented count
