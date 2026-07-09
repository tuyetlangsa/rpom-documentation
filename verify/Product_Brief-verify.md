# Verification Report: Product_Brief.md

**Verifier:** Claude (Verification agent)
**Date:** 2026-07-04
**Target:** `/Users/tuyetlangsa/CapstoneProject/docs/00-product/Product_Brief.md`
**Source of truth:** Source code (`Rpom-backend/`, `Operations-Management-System-FE/`, `NextERP/`), `System_Overview.md`, `Features_and_Screens.md`, `TechStack.md`, `README.md`, `Glossary.md`

---

## 1. Claims verified correct (✅)

| Claim | Source in Product_Brief | Evidence |
|---|---|---|
| RPOM is a **web-based Restaurant POS & Operations Management Platform** | Line 13 | README.md, System_Overview.md confirmed |
| **Problem:** legacy POS, paper-based kitchen, static reports | Lines 17-21 | Validated business context; not code-verifiable but consistent |
| **Target Users:** Owner, Manager, Order Staff, Cashier, Kitchen Staff | Lines 38-40 | All 5 roles exist in Glossary §1 + Access domain entities (`Role.cs` seed set) |
| **Secondary Users:** Admin (vendor), Guest, Customer | Lines 42-45 | Glossary confirms all three |
| **Team:** Duong Hoang Long, Luong Hong My, Nguyen Duc Thinh, Supervisor Than Thi Ngoc Van | Lines 293-296 | `user_profile.md` confirms |
| **Backend Stack:** ASP.NET Core 10 + Minimal API + MediatR CQRS + FluentValidation | Lines 249-260 | `Directory.Packages.props` confirms versions: MediatR 12.4.1, FluentValidation 11.11.0; `README.md` confirms Minimal API |
| **Database:** PostgreSQL 17 + pgvector | Lines 249-260 | `compose.yaml` uses `pgvector/pgvector:pg17`; multiple integration tests use same image; RagDocumentChunk has `vector(1536)` column |
| **Background Jobs:** Quartz.NET | Line 255 | `Directory.Packages.props`: Quartz 3.13.1; `Rpom.Worker/` exists with `Worker.cs` + `Program.cs` |
| **Auth:** JWT + BCrypt + permission-based RBAC | Line 256 | `Directory.Packages.props`: `Microsoft.AspNetCore.Authentication.JwtBearer` 10.0.4, `BCrypt.Net-Next` 4.0.3; CLAUDE.md §6 confirms RBAC |
| **Logging:** Serilog → Seq | Line 257 | `appsettings.json` configures Seq sink; compose.yaml includes Seq service on port 8081 |
| **Printing:** ESC/POS over TCP/IP | Line 258 | `PrintJob`, `Printer`, `PrintConfig`, `PrintTemplate` entities exist in `Rpom.Domain/Operations/` |
| **ERP Frontend:** Next.js 16 + Syncfusion | System_Overview §4.1 | `NextERP/package.json`: Next.js 16.2.7 + `@syncfusion/ej2-react-grids` etc. |
| **POS Frontend:** React 19 + Vite + Zustand | System_Overview §4.1 | `Operations-Management-System-FE/package.json`: React 19, Vite 8, Zustand 5, React Router v7 |
| **Tailwind CSS 4** on both FEs | System_Overview §6 | Both FEs have `tailwindcss: ^4` |
| **SePay** payment gateway (not VNPay) | System_Overview §2 | `HandleSePayWebhook.cs` handler + `SePayWebhookEndpoint.cs` endpoint exist |
| **Capabilities:** POS/KDS/Payment | Lines 120-128 | All confirmed: Ticket/OrderItem/CartItem entities; KitchenStation; PaymentMethod/PaymentTransaction/TicketPaymentDetail |
| **Inventory & BOM** | Lines 128-129 | `BomLine.cs`, `ItemStock.cs`, `StockMovement.cs`, `ItemUomConversion.cs` all exist in Domain/Inventory/ |
| **Reservation** (phone booking) | Line 127 | `Reservation.cs`, `ReservationTable.cs`, `ReservationStatus.cs` exist in Domain/Reservation/ |
| **~70 tables across 10 domains** | Line 263 | System_Overview §6.4 schema overview shows ~67 tables. Close enough. |
| **Clean Architecture** 4-layer | Lines 185-248 | `Rpom.Domain/Application/Infrastructure/Api/Worker` structure confirmed in README |
| **VAT invoice data capture** | Lines 250-270 | `EInvoice.cs` entity exists in Domain/Sales/ |
| **Permission-based RBAC** (flat, no role inheritance) | Lines 267-269 | `StaffAccountPermission.cs` + CLAUDE.md §6 confirm |
| **Polling sync scopes** (FLOOR_PLAN, MENU, PRICING, KITCHEN, ACCESS) | System_Overview §5.2 | `DomainVersion.cs` + `DomainVersionScopes.cs` + `VersionService.cs` confirmed |

---

## 2. Claims incorrect (❌)

### ❌ 2.1 SignalR / WebSocket for real-time

**Product_Brief Line 253:**
> | **Real-time** | SignalR (WebSocket) — KDS, cart sync, OOS alerts |

**Evidence:**
- `grep -r "SignalR\|signalr\|WebSocket\|websocket" /Users/tuyetlangsa/CapstoneProject/Rpom-backend/ --include="*.cs" --include="*.csproj" --include="*.json" --include="*.yaml" --include="*.yml"` — **ZERO results**
- `grep -r "SignalR\|signalr\|WebSocket" /Users/tuyetlangsa/CapstoneProject/Operations-Management-System-FE/ --include="*.ts" --include="*.tsx" --include="*.json"` — **ZERO results**
- No `Microsoft.AspNetCore.SignalR` package in `Directory.Packages.props`
- System_Overview.md §1: *"Không WebSocket real-time — dùng polling domain version (xem mục Sync phiên bản)"*
- System_Overview.md §5.2: Documents polling-based sync with FE poll intervals 2-60s
- TechStack.md: No mention of SignalR
- **Actual implementation:** Polling-based version sync via `DomainVersion` table + 5 scopes. **NO WebSocket.**

### ❌ 2.2 AI Operations Assistant described as implemented / core feature

**Product_Brief describes AI as if it is working (multiple locations):**
- Line 13: *"AI Operations Assistant — a conversational LLM agent accessible from a chat sidebar on every ERP screen"*
- Line 20: *"AI Operations Assistant (reactive chat on every screen + proactive cron-driven notifications)"*
- Lines 130-131: Key Capability #6 includes AI as built
- Lines 138-139: *"RPOM embeds a broad-scope AI Operations Assistant"*
- Lines 140-142: **Unique Value Proposition** is about AI
- Lines 168-169: Pillar 3 is "AI OPERATIONS ASSISTANT"
- Lines 183-184: Success Metric #3 with specific targets (>=75% correct, >=90% refuse rate, <=5s p95)
- Lines 191-192: *"The AI Operations Assistant demonstrably works on verified-correct data"*

**Evidence of actual status:**
- `find /Users/tuyetlangsa/CapstoneProject/Rpom-backend/src/Rpom.Application -path '*/Ai/*'` — **ZERO handler files**
- `find /Users/tuyetlangsa/CapstoneProject/Rpom-backend/src/Rpom.Api -path '*/Ai/*'` — **ZERO endpoint files**
- `grep -r "Anthropic\|ClaudeClient\|IClaude"` in source code — **ZERO usage** (NuGet package `Anthropic.SDK` 5.4.2 is pulled into `Rpom.Infrastructure.csproj` but never imported in any `.cs` file)
- Features_and_Screens.md marks:
  - **FE-62** (AI Operations Assistant — chat sidebar): **DEFERRED**
  - **FE-93** (AI proactive notifications): **DEFERRED**
- **Only AI domain entities exist** (AiConversation, AiMessage, AiNotification, AiToolCallLog, RagDocumentChunk) + EF configs + migration-generated tables

### ❌ 2.3 Staff Scheduling described as implemented

**Product_Brief Lines 133-134 (Key Capability #8):**
> **Staff Scheduling** — Schedule templates, auto-draft respecting labor-law caps (44h/week, 8h/day), manager review/publish, shift swap requests with colleague-accept + manager-approve.

**Also:** Subsystem 6 in the table (line 114) claims 12 screens. Minimum Viable Solution (line 153) calls it "Buffer (safe to thin)."

**Evidence:**
- `find /Users/tuyetlangsa/CapstoneProject/Rpom-backend/src -path '*Schedule*' -o -path '*ShiftSwap*' -o -path '*WorkPosition*'` — **ZERO results**
- Features_and_Screens marks ALL 10 scheduling features (**FE-71 to FE-80**) as **DEFERRED**
- Features_and_Screens Subsystem 6: *"All Staff Scheduling features are DEFERRED. No WorkPosition, ScheduleTemplate, ScheduleAssignment, ShiftSwap, or Schedule entities exist in source code. No endpoints, no UI."*
- Desk Decision #16: *"Staff Scheduling: Deferred entirely — no code in v1."*

### ❌ 2.4 NextGuest / Customer Self-Order described as implemented

**Product_Brief Lines 132-133 (Key Capability #7):**
> **Customer Self-Order via QR (NextGuest)** — Guests scan QR, view menu, add/edit/remove items in the shared cart, send to kitchen, view bill total — all anonymously via token authentication.

**Also:** Subsystem 7 in the table (line 114) claims 5 screens.

**Evidence:**
- `find /Users/tuyetlangsa/CapstoneProject/Rpom-backend/src -path '*Guest*' -o -path '*NextGuest*'` — **No dedicated domain/handler/endpoint files**
- Features_and_Screens marks ALL 5 Guest features (**FE-88 to FE-92**) as **DEFERRED**
- Features_and_Screens: *"All Guest self-order features are DEFERRED. No guest QR token, no self-order endpoints, no guest FE app in v1."*
- System_Overview.md §1: *"Guest — Khách hàng (ẩn danh) | Thanh toán QR qua POS; không có self-order riêng"*
- The `GuestQrToken` field exists on `Ticket.cs` (data model readiness), but no handler/endpoint implements the flow

### ❌ 2.5 ~119 screens overstated

**Product_Brief Line 103:**
> The platform is organized into 8 subsystems across ~119 screens

**Table at Lines 105-115 claims:**
| # | Subsystem | Screens |
|---|---|---|
| 0 | Common | 9 |
| 1 | Master Data | 42 |
| 2 | POS | 15 |
| 3 | KDS | 8 |
| 4 | Cashier | 14 |
| 5 | Reports | 14 |
| 6 | Staff Scheduling | 12 |
| 7 | NextGuest | 5 |

**Actual counts from Features_and_Screens Part 2 (Screen/Window List):**
| Subsystem | Claimed | Actual implemented |
|---|---|---|
| 0 Common | 9 | 6 screens + 2 static pages = ~8 |
| 1 Master Data | 42 | 17 NextERP windows (SC-101 to SC-118, minus 1 duplicate) |
| 2 POS | 15 | ~16 routes/screens |
| 3 KDS | 8 | ~10 screens |
| 4 Cashier | 14 | ~14 screens |
| 5 Reports | 14 | 1 WinReports with ~9 tabs (not 14 individual screens) |
| 6 Scheduling | 12 | **0** (DEFERRED) |
| 7 NextGuest | 5 | **0** (DEFERRED) |
| **Total** | **119** | **~66 implemented** (or ~83 including deferred) |

### ❌ 2.6 Frontend: single "React SPA (JavaScript)"

**Product_Brief Lines 236, 249:**
> **Platform:** Web application (React SPA + ASP.NET Core Web API).
> | **Frontend** | React SPA (JavaScript) — 8 subsystems, ~119 screens |

**Evidence:**
- System_Overview.md §1: *"2 Frontend Apps + 1 Backend API"*
- **App 1:** `Operations-Management-System-FE` — React 19 + Vite 8 + **TypeScript** (not JavaScript)
- **App 2:** `NextERP` — Next.js 16 + **TypeScript**
- The system has TWO separate frontend apps, not a single React SPA. TypeScript, not JavaScript.

### ❌ 2.7 Subsystem 1 claims 42 screens (2.5x overstatement)

**Product_Brief Line 108:**
> | 1 | Master Data Management | Owner | 42 |

**Evidence:** Features_and_Screens lists exactly 17 NextERP windows for Subsystem 1 (SC-101 to SC-118). Plus 5 "(win: null)" windows marked "coming soon" (Floor Plan Editor, Service Charge Config, Restaurant Profile, Staff Scheduling, AI Operations Assistant).

---

## 3. Claims unverifiable (⚠️)

| Claim | Location | Reason |
|---|---|---|
| **Problem statement** (handwritten notes, static reports) | Lines 27-30 | BA business research — not code-verifiable |
| **Pain points** (miscommunication, human error) | Lines 51-55 | Empirical claims, not code-verifiable |
| **Competitive advantages vs KiotViet/iPOS.vn/Square** | Lines 203-217 | External market claims — not verifiable from codebase |
| **Pricing tiers** (Basic/Standard/Premium) | Lines 225-228 | Marked as "illustrative — not a commercialization plan" |
| **~119 screens** line total matches 8 subsystem counts | Line 103 | Subsystem counts are wrong (see §2.5) |
| **AI latency <= 5s p95** | Line 183 | AI is deferred, no data to verify |
| **AI >= 75% correct/useful** | Line 183 | AI is deferred, no data to verify |

---

## 4. Cross-doc conflicts

### Conflict A: SignalR vs Polling — Product_Brief CONTRADICTS all other docs

| Doc | Real-time claim |
|---|---|
| **Product_Brief** (Line 253) | SignalR (WebSocket) — KDS, cart sync, OOS alerts |
| **System_Overview** ($1, $5.2) | Polling-based version sync. NO WebSocket. NO SignalR. |
| **TechStack** | No mention of SignalR |
| **Features_and_Screens** | Polling-based version sync (note at bottom) |
| **Source code** | Zero SignalR references anywhere |

### Conflict B: AI Operations Assistant — Product_Brief CONTRADICTS Features_and_Screens

| Doc | AI status |
|---|---|
| **Product_Brief** | Core feature (Pillar 3), unique value proposition, with success metrics |
| **Features_and_Screens** | FE-62 (AI chat) = DEFERRED, FE-93 (AI notifications) = DEFERRED |
| **Source code** | Domain entities exist only; zero handlers/endpoints; Anthropic.SDK NuGet unused |

### Conflict C: Staff Scheduling — Product_Brief CONTRADICTS Features_and_Screens

| Doc | Scheduling status |
|---|---|
| **Product_Brief** | Key Capability #8 with detailed description; 12 screens; "Buffer (safe to thin)" |
| **Features_and_Screens** | ALL 10 features DEFERRED; "deferred entirely — no code in v1" |
| **Source code** | Zero scheduling entities/handlers/endpoints in any repo |

### Conflict D: NextGuest — Product_Brief CONTRADICTS Features_and_Screens

| Doc | NextGuest status |
|---|---|
| **Product_Brief** | Key Capability #7 with detailed description; 5 screens; anonymous QR self-order |
| **Features_and_Screens** | ALL 5 features DEFERRED; "no guest QR token, no self-order endpoints, no guest FE app" |
| **System_Overview** | Guest = anonymous, QR payment through POS; "không có self-order riêng" |

### Conflict E: FE architecture — Product_Brief oversimplifies

| Doc | Frontend claim |
|---|---|
| **Product_Brief** | Single "React SPA (JavaScript)" |
| **System_Overview** | 2 separate apps: POS (React 19 + Vite 8 + TS) + ERP (Next.js 16 + TS) |
| **Source code** | Two independent repos with different tech stacks |

---

## 5. Features NOT in code: REMOVED vs DEFERRED

### Deferred (data model may exist, but NO handlers/endpoints/UI)

| Feature | Brief claim | Actual status | Evidence |
|---|---|---|---|
| **AI Operations Assistant (chat sidebar)** | Implemented core feature + Pillar 3 | **DEFERRED** | Entities exist; zero handlers/endpoints; FE-62 = DEFERRED in Features_and_Screens |
| **AI proactive notifications** | Low-stock alerts, EOD summaries | **DEFERRED** | Entities exist; zero handlers/endpoints; FE-93 = DEFERRED |
| **Staff Scheduling** (all 10 features) | 12 screens, auto-draft, labor caps, shift-swap | **FULLY DEFERRED** | Zero code; FE-71..FE-80 all DEFERRED |
| **NextGuest** (all 5 self-order features) | QR scan, menu, cart, send, bill | **FULLY DEFERRED** | Zero code; FE-88..FE-92 all DEFERRED |

### Removed from scope (no code, explicitly removed/out-of-scope)

| Feature | Removed in | Evidence |
|---|---|---|
| **Multi-branch** | System_Overview $1 | "Single-tenant (1 nhà hàng), không multi-branch" |
| **VNPay** | System_Overview $7 | Changed to SePay (webhook-based) |
| **Stored Procedures** | System_Overview $1 | "Không Stored Procedures — business logic trong handler C# / EF Core" |
| **Hangfire** | System_Overview $7 | Replaced by Quartz.NET |
| **Session-based auth** | System_Overview $7 | Replaced by JWT + BCrypt |
| **Multi-currency** | Glossary $9 | "VND only, single-currency" |
| **3rd-party delivery** (GrabFood/etc.) | Glossary $9 | "dine-in only" |
| **Controllers pattern** | System_Overview $7 | Replaced by Minimal API convention-based discovery |

---

## 6. Summary

**Classification of Product_Brief.md accuracy:**
- ✅ Correct claims: ~65% (stack, architecture, team, domain concepts)
- ❌ Incorrect claims: ~25% (SignalR, AI status, Scheduling status, NextGuest status, screen count, FE architecture description)
- ⚠️ Unverifiable: ~10% (business/competitive claims)

**The doc claims "Reconciled against built features — 2026-07-04" (Line 7) but contains 5+ material errors:**
1. SignalR vs Polling — CONTRADICTS the reconciled System_Overview AND TechStack AND source code
2. AI Operations Assistant as implemented — but it's DEFERRED per Features_and_Screens
3. Staff Scheduling as implemented — but it's DEFERRED per Features_and_Screens
4. NextGuest as implemented — but it's DEFERRED per Features_and_Screens
5. ~119 screens — actually ~66 implemented, overstated by ~80%

**The "Reconciled" label appears to be premature** — the doc was updated with some correct stack/architecture changes (Postgres, Quartz.NET, SePay, etc.) but failed to reconcile the AI/NextGuest/Scheduling features and the SignalR claim.
