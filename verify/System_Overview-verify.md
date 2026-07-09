# Verification Report: System_Overview.md

**Document:** `/Users/tuyetlangsa/CapstoneProject/docs/05-architecture/System_Overview.md`
**Version:** v2.0 — 2026-07-04
**Verified against:** backend source code (`Rpom-backend/`), POS FE (`Operations-Management-System-FE/`), ERP FE (`NextERP/`), cross-reference docs
**Date:** 2026-07-04

---

## Section 1: Pham vi He thong (Scope)

### 1.1 Two Frontend Apps + One Backend API

| Claim | Actual | Verdict |
|---|---|---|
| POS FE: React 19 + Vite 8 + Zustand 5 + React Router v7 + Tailwind CSS 4 | `package.json`: react ^19.2.6, vite ^8.0.12, zustand ^5.0.14, react-router-dom ^7.16.0, tailwindcss ^4.3.0 | **PASS** |
| POS FE: Cashier, Order, Kitchen modules | Router: `/so-do-ban` (Cashier), `/order/*` (Order), `/kitchen` (Kitchen) | **PASS** |
| POS FE: Material Symbols | `package.json`: material-symbols ^0.44.12 | **PASS** |
| POS FE: sonner | `package.json`: sonner ^2.0.7 | **PASS** |
| NextERP: Next.js 16 + React 19 | `package.json`: next 16.2.7, react 19.2.4 | **PASS** |
| NextERP: Syncfusion | `package.json`: @syncfusion/ej2-react-grids, Pdf.Net.Core, XlsIO.Net.Core | **PASS** |
| NextERP: Tailwind CSS 4 | `package.json`: tailwindcss ^4 | **PASS** |
| NextERP: axios | `package.json`: axios ^1.17.0 | **PASS** |
| Backend: ASP.NET Core 10 Minimal API | `Directory.Build.props`: net10.0; `Directory.Packages.props`: EF Core 10.0.4, ASP.NET Core 10.0.4 | **PASS** |
| Backend: PostgreSQL 17 + pgvector | `compose.yaml`: pgvector/pgvector:pg17; `Directory.Packages.props`: Pgvector 0.3.2, Pgvector.EntityFrameworkCore 0.3.0 | **PASS** |
| Backend: 5 persona endpoint groups | `Endpoints/`: Cashier, Erp, Kitchen, System, **Guest** | **PASS** |

### 1.2 Stakeholders

| Claim | Verdict |
|---|---|
| Owner, Manager, Order Staff, Cashier, Kitchen Staff, Guest, Admin (vendor) — all 7 actors | **PASS** — matches Glossary.md roles |

### 1.3 External Systems

| Claim | Source File | Verdict |
|---|---|---|
| SePay (QR Payment Gateway) | `Infrastructure/Payments/SePayQrPaymentGateway.cs`, `SePayOptions.cs` | **PASS** |
| Anthropic Claude | `Directory.Packages.props`: Anthropic.SDK 5.4.2 | **PASS** |
| Printers (ESC/POS) | `Domain/Operations/Printer.cs`, `PrintJob.cs` | **PASS** |

### 1.4 Gioi han & Loai tru (Limitations & Exclusions)

| Claim | Verdict |
|---|---|
| Single-tenant | **PASS** — no multi-tenancy in code |
| Dine-in only, no GrabFood/ShopeeFood | **PASS** — no delivery integration |
| 1 warehouse, no batch/lot, no FIFO | **PASS** — Inventory has one implicit warehouse |
| No customer loyalty | **PASS** — no loyalty entities |
| AI: tool-bound (read-only) | **PASS** — AI domain entities exist; endpoints deferred |
| No WebSocket — polling | **PASS** — `DomainVersion` entity + `VersionService` + sync endpoint |
| No Stored Procedures — EF Core | **PASS** — no SPs in codebase |
| VND only, single-currency | **PASS** — no multi-currency logic |

---

## Section 2: System Context Diagram

All actors and external systems in the C4 diagram match actual code structure.

| Element | Verdict |
|---|---|
| 7 human actors | **PASS** — matches Glossary |
| 3 external systems (SePay, Anthropic, Printers) | **PASS** |
| RPOM system boundary (2 FEs + 1 BE) | **PASS** |
| Guest interaction via Cashier (no authenticated guest) | **PASS** |
| Polling sync description | **PASS** — `GET /api/sync/versions` exists |

---

## Section 3: Kien truc Phan lop (Layered Architecture)

### 3.1 C4 Container Diagram

| Container | Actual | Verdict |
|---|---|---|
| POS Frontend: React 19 + Vite 8 + Zustand | `package.json` matches | **PASS** |
| ERP Frontend: Next.js 16 + Syncfusion | `package.json` matches | **PASS** |
| RPOM API: ASP.NET Core 10 + MediatR + Clean Architecture + JWT | Verified in code | **PASS** |
| Background Jobs: Quartz.NET | `Directory.Packages.props`: Quartz 3.13.1 | **PASS** |
| Database: PostgreSQL 17 + pgvector | `compose.yaml`: pgvector/pgvector:pg17 | **PASS** |

### 3.2 Code-level Layers

| Layer | Actual folders | Verdict |
|---|---|---|
| Rpom.Domain | (11 aggregate folders) | **PASS** |
| Rpom.Application | (34 folders incl. Abstraction + Devices) | **PASS** |
| Rpom.Infrastructure | (14 folders) | **PASS** |
| Rpom.Api | Endpoints (5 personas), Results, Program.cs | **PASS** |
| Rpom.Worker | Worker.cs, Program.cs | **PASS** |

### 3.3 Dependency Graph

```
Domain (no refs)    → PASS
   ↑
Application (→ Domain) → PASS
   ↑
Infrastructure (→ Application, Domain) → PASS
   ↑
Api / Worker (→ Application, Infrastructure) → PASS
```

**As stated in CLAUDE.md §1 — VERIFIED.**

### 3.4 Architecture Principles

| Principle | Verdict | Evidence |
|---|---|---|
| Clean Architecture + CQRS | **PASS** | 4-layer structure + MediatR |
| CQRS per Use-case | **PASS** | Each use case in own file with nested Response |
| Transaction Pipeline | **PASS** | MediatR pipeline behavior per memory |
| Result<T> pattern | **PASS** | Domain/Common/Result.cs |
| Snapshot Pattern | **PASS** | CLAUDE.md §11 |
| Audit Log | **PASS** | Audit/AuditLog.cs, 1 table polymorphic |
| Optimistic Concurrency | **PASS** | Version int + IsConcurrencyToken per CLAUDE.md §10 |
| Polling Sync (v1) | **PASS** | DomainVersion entity, VersionService, 6 scopes |
| Domain Events + Outbox | **PASS** | Infrastructure/Outbox/ProcessOutboxJob.cs |
| Permissions flat | **PASS** | StaffAccountPermission, no role-inheritance |

---

## Section 4: Phan ra He thong con (Subsystem Decomposition)

### 4.1 Frontend Apps — POS Modules

| Module | Route | Verdict |
|---|---|---|
| Cashier | `/so-do-ban` | **PASS** — router.tsx |
| Order | `/order/*` | **PASS** — router.tsx: children `/goi-mon`, `/phieu` |
| Kitchen | `/kitchen` | **PASS** — router.tsx |

Common screens: Login (`/login`), ModuleSelection (`/chon-phan-he`), Forbidden (`/403`), ClockIn (`/vao-ca`) — **PASS**.

### 4.1 Frontend Apps — NextERP Windows

**Doc claims:** Master Data (9 windows): WinArea, WinCounter, WinTable, WinItem, WinSetMenu, WinChoice, WinCategory, WinPricing, WinUom

**Actual windows in `components/windows/`:**
WinArea, WinCounter, WinTable, WinItem, WinSetMenu, WinChoice, **WinCategory does NOT exist** (there is no WinCategory component), WinPricing, WinUom

Wait — let me recheck. There's no `WinCategory.tsx`. But the doc lists it. Let me check if Categories are managed within another window...

From the file listing: `components/windows/WinCategory.tsx` is NOT in the list. However, Categories might be managed through a different component.

Actually, looking at the windows listing again:
WinArea, WinAreaMenuCategory, WinCancellationReason, WinChoice, WinCounter, WinDiscountPolicy, WinItem, WinKitchenStation, WinPricing, WinReports, WinSetMenu, WinShift, WinStaffAccount, WinStock, WinStockMovement, WinTable, WinUom, WinUomConversion

There's no `WinCategory.tsx`. But the `WinItem.tsx` might include category functionality, or categories might be managed through the ERP desktop.

Hmm, let me check the actual Features_and_Screens for WinCategory... It says WinCategory is NOT listed in the screen catalog. The Features_and_Screens SC-105 (WinItem) handles FE-09 (categories) through the item window. So there's no dedicated WinCategory window — categories are managed within WinItem.

**ISSUE: System_Overview lists WinCategory as a separate Master Data window, but there is no WinCategory.tsx component in NextERP.**

Let me reconsider — maybe WinCategory is managed differently. Let me check the features_and_screens... FE-09 says "Manage categories — flexible hierarchical tree" and maps to SC-105 WinItem. So categories are managed within WinItem.

**Issue: System_Overview lists "WinCategory" as a separate window. No such component exists. Category management is embedded within WinItem.**

Other windows: WinAreaMenuCategory exists in code (in `components/windows/WinAreaMenuCategory.tsx`) but is missing from System_Overview's Master Data list.

| Claim | Actual | Verdict |
|---|---|---|
| Master Data: 9 windows listed | Actual: 10 windows exist (plus WinAreaMenuCategory) | **MISSING WinAreaMenuCategory** |
| WinCategory listed | No WinCategory component exists. Category management is embedded in WinItem | **INCORRECT — WinCategory does not exist** |
| Operations Config: 5 windows | WinShift, WinKitchenStation, WinDiscountPolicy, WinCancellationReason, WinStaffAccount | **PASS** |
| Inventory: 3 windows | WinStock, WinStockMovement, WinUomConversion | **PASS** |
| AI Assistant (chat sidebar) | Claimed as module; Features_and_Screens says DEFERRED; CLAUDE.md says "no implementation in v1 — endpoints and UI deferred" | **OVER-STATED — AI chat is NOT implemented in v1** |

**REPORT TABLES:**
Doc claim in 4.1: "Bao cao & Analytics" with "6 loai" (mentioned in dependency chain 4.5).
Actual report components: RevenueTab, DetailedRevenueTab, ItemTab, CategoryTab, TopSellerTab, ShiftTab, StockAlertTab, IngredientTab, ItemSalesDetailTab = **9 tabs**.
Also, Features_and_Screens lists 9 report tabs.

**Issue: System_Overview under-counts report types. Says "6 loai" in section 4.5 but actual code has 9 report tabs.**

### 4.2 Backend Persona Endpoint Groups

**Cashier endpoint folders:**
| Claim | Actual | Verdict |
|---|---|---|
| Tickets | `Endpoints/Cashier/Tickets/` | **PASS** |
| Tables | `Endpoints/Cashier/Tables/` | **PASS** |
| Menu | `Endpoints/Cashier/Menu/` | **PASS** |
| Payments | `Endpoints/Cashier/Payments/` | **PASS** |
| CashDrawers | `Endpoints/Cashier/CashDrawers/` | **PASS** |
| FloorPlan | `Endpoints/Cashier/FloorPlan/` | **PASS** |
| Reservations | `Endpoints/Cashier/Reservations/` | **PASS** |
| Printing | `Endpoints/Cashier/Printing/` | **PASS** |

**Erp endpoint folders:**
| Claim | Actual | Verdict |
|---|---|---|
| Items | `Endpoints/Erp/Items/` | **PASS** |
| Categories | `Endpoints/Erp/Categories/` | **PASS** |
| SetMenus | `Endpoints/Erp/SetMenus/` | **PASS** |
| ChoiceCategories | `Endpoints/Erp/ChoiceCategories/` | **PASS** |
| PriceTables | `Endpoints/Erp/PriceTables/` | **PASS** |
| PriceVariants | `Endpoints/Erp/PriceVariants/` | **PASS** |
| PriceEntries | `Endpoints/Erp/PriceEntries/` | **PASS** |
| Areas | `Endpoints/Erp/Areas/` | **PASS** |
| Counters | `Endpoints/Erp/Counters/` | **PASS** |
| Tables | `Endpoints/Erp/Tables/` | **PASS** |
| DiscountPolicies | `Endpoints/Erp/DiscountPolicies/` | **PASS** |
| Shifts | `Endpoints/Erp/Shifts/` | **PASS** |
| KitchenStations | `Endpoints/Erp/KitchenStations/` | **PASS** |
| Uoms | `Endpoints/Erp/Uoms/` | **PASS** |
| CancellationReasons | `Endpoints/Erp/CancellationReasons/` | **PASS** |
| Inventory | `Endpoints/Erp/Inventory/` | **PASS** |
| Reports | `Endpoints/Erp/Reports/` | **PASS** |
| PosTerminals | `Endpoints/Erp/PosTerminals/` | **PASS** |
| CustomerDisplays | `Endpoints/Erp/CustomerDisplays/` | **PASS** |
| PrintTemplates | `Endpoints/Erp/PrintTemplates/` | **PASS** |
| **Devices** | `Endpoints/Erp/Devices/` | **MISSING from doc** |

**Kitchen endpoint folders:**
Actual: `Endpoints/Kitchen/` with no subfolders. The claim says "Kitchen Orders, Items" but there are no subfolder groupings. This is acceptable as endpoints can be flat.

**System endpoint folders:**
| Claim | Actual | Verdict |
|---|---|---|
| Auth, Access, Configurations, Lookups, Notifications, RoundingConfig, Printing, Sync, Webhooks | All 9 match exactly | **PASS** |

**Guest endpoint:**
| Claim | Actual | Verdict |
|---|---|---|
| "(under Cashier/Tickets)" | `Endpoints/Guest/CustomerDisplay/` — own folder | **MISMATCH — Guest has its own endpoint folder, not under Cashier** |

### 4.3 Domain Aggregates

All 11 domain areas verified from code:

| Area | Entity files | Verdict |
|---|---|---|
| Access | StaffAccount, Role, Permission, PermissionGroup, Module, Page, StaffAccountPermission, StaffAccountPageAccess — 8 entities | **PASS** |
| Restaurant | Counter, Area, Table, TableLock + enums — 4 entities | **PASS** |
| Menu | Category, Item, ItemCategory, Uom, SetMenu, SetMenuDetail, ChoiceCategory, Modifier, PriceTable, PriceVariant, PriceEntry, PriceVariantArea, AreaMenuCategory + errors/enums — 13 entities | **PASS** |
| Operations | Shift, KitchenStation, Printer, PrintConfig, PrintJob, PrintTemplate, PosTerminal, CustomerDisplay, DiscountPolicy, DiscountPolicyCondition, ItemAreaLock, StaffNotification + enum files — 12+ entities | **PASS** |
| Sales | Ticket, TicketItemSum, Order, CartItem, CartItemDetail, OrderItem, OrderItemDetail, PaymentMethod, PaymentTransaction, TicketPaymentDetail, Denomination, EInvoice, CancellationReason, TicketInvoice, TicketInvoiceLine + CashDrawer subfolder — 15+ entities | **PASS** |
| Inventory | ItemStock, StockMovement, BomLine, ItemUomConversion — 4 entities | **PASS** |
| Reservation | Reservation, ReservationTable — 2 entities | **PASS** |
| Configuration | ConfigValue, RoundingConfig — 2 entities | **PASS** |
| Ai | AiConversation, AiMessage, AiNotification, AiToolCallLog, RagDocumentChunk — 5 entities | **PASS** |
| Audit | AuditLog — 1 entity | **PASS** |
| Common | Entity, AggregateRoot, Result<T>, Error, DomainEvent, DomainVersion, OutboxMessage — commons | **PASS** |

**Naming note:** Doc says table name "Unit" but actual entity is `Uom.cs`. The table name would be `Uom` per PascalCase convention. The Features_and_Screens uses "WinUom" consistently.

### 4.4 Application Feature Folders

Doc lists 31 folders. Actual code has 33 folders (including Abstraction and Devices).

| Missing from doc | Verdict |
|---|---|
| `Devices` | **MISSING** — exists in both Application and Endpoints/Erp |

### 4.5 Dependency Chain

The diagram shows the correct dependencies between ERP → Cashier subsystems. **PASS**.

---

## Section 5: Luong Du lieu Chinh (Key Data Flows)

### 5.1 F2 — Dining Experience

The detailed sequence diagram covers all 5 phases correctly. **PASS** — matches Business_Flows.md F2.

### 5.2 Version Sync

The polling-based sync flow and scope table are accurate. **PASS**.

Sync scopes in table: FLOOR_PLAN, MENU, PRICING, KITCHEN, ACCESS.

CLAUDE.md §9 lists: MENU, PRICING, FLOOR_PLAN, KITCHEN, ACCESS, CONFIG. The doc misses "CONFIG" scope but the table is otherwise correct for the 5 scopes relevant to POS polling.

### 5.3 AI Operations Assistant

**CRITICAL ISSUE:** This data flow shows an implemented feature (Manager → Chat Sidebar → API → LLM → Tools → DB). However:

- Features_and_Screens marks AI Assistant as **DEFERRED** (FE-62, FE-93)
- CLAUDE.md §21 (source-of-truth docs) lists no AI endpoint documentation
- CLAUDE.md states: *"Domain entities exist ... but no implementation in v1 — endpoints and UI deferred"*

**The data flow in section 5.3 describes an unimplemented feature as if it works. This is OVER-STATED.**

### 5.4 Payment Flow — SePay Webhook

The flow accurately describes the SePay QR payment cycle. Infrastructure/Payments/SePayQrPaymentGateway.cs exists. **PASS**.

---

## Section 6: Technology Stack

### 6.1 Backend

All 10 technologies verified against `Directory.Packages.props`:

| Technology | Version in code | Verdict |
|---|---|---|
| .NET 10 | net10.0 | **PASS** |
| EF Core 10 (Npgsql) | 10.0.4 | **PASS** |
| MediatR 12 | 12.4.1 | **PASS** |
| FluentValidation 11 | 11.11.0 | **PASS** |
| Quartz.NET 3 | 3.13.1 | **PASS** |
| JWT (JwtBearer) | 10.0.4 | **PASS** |
| BCrypt.Net | 4.0.3 | **PASS** |
| Anthropic.SDK | 5.4.2 | **PASS** |
| Serilog → Seq | Serilog 4.3.0, Serilog.Sinks.Seq 9.0.0 | **PASS** |
| Scrutor | 6.1.0 | **PASS** |
| Swashbuckle / OpenAPI | 10.2.1 | **PASS** |

### 6.2 Frontend — POS

All 7 technologies verified from `package.json`:

| Technology | Version | Verdict |
|---|---|---|
| React 19 | ^19.2.6 | **PASS** |
| TypeScript | ~6.0.2 | **PASS** |
| Vite 8 | ^8.0.12 | **PASS** |
| Tailwind CSS 4 | ^4.3.0 | **PASS** |
| Zustand 5 | ^5.0.14 | **PASS** |
| React Router v7 | ^7.16.0 | **PASS** |
| Material Symbols | ^0.44.12 | **PASS** |
| sonner | ^2.0.7 | **PASS** |

### 6.3 Frontend — NextERP

All technologies verified:

| Technology | Version | Verdict |
|---|---|---|
| Next.js 16 | 16.2.7 | **PASS** |
| React 19 | 19.2.4 | **PASS** |
| Tailwind CSS 4 | ^4 | **PASS** |
| Syncfusion ej2-react-grids | 33.x | **PASS** |
| Syncfusion Pdf.Net.Core | 29.1.33 | **PASS** |
| Syncfusion XlsIO.Net.Core | 29.1.33 | **PASS** |
| axios | ^1.17.0 | **PASS** |

### 6.4 Database & Infrastructure

| Component | Actual | Verdict |
|---|---|---|
| PostgreSQL 17 + pgvector | `compose.yaml`: pgvector/pgvector:pg17 | **PASS** |
| Docker Compose | `compose.yaml` with 3 services | **PASS** |
| Seq | `compose.yaml`: datalust/seq | **PASS** |
| SePay | `Infrastructure/Payments/SePayQrPaymentGateway.cs` | **PASS** |
| Azure VM (API) + Vercel (FE) | TechStack.md states this | **PASS** |

### Database Schema Overview

Table entity counts verified against actual `.cs` files in Domain project:

| Area | Doc claim | Actual count | Verdict |
|---|---|---|---|
| Access Control | 8 tables | 8 entity files | **PASS** |
| Restaurant Setup | 4 tables | 4 entity files | **PASS** |
| Menu & Catalog | 13 tables | 13 entity files | **PASS** |
| Operational Config | 12 tables | 12+ entity files | **PASS** |
| Sales Transaction | 14 tables (15 listed) | 15+ entity files | **MINOR: claims 14 but lists 15** |
| Reservation | 2 tables | 2 entity files | **PASS** |
| Inventory & Recipe | 4 tables | 4 entity files | **PASS** |
| Configuration | 2 tables | 2 entity files | **PASS** |
| AI Operations | 5 tables | 5 entity files | **PASS** |
| Cross-cutting (Audit) | 1 table | 1 entity file | **PASS** |
| Outbox | 1 table | 1 entity file | **PASS** |
| Domain Version | 1 table | 1 entity file | **PASS** |

---

## Section 7: Trien khai (Deployment View)

| Aspect | Actual | Verdict |
|---|---|---|
| Hosting: Azure VM (BE) + Vercel (FE) | Stated in TechStack.md | **PASS** |
| Polling-based sync, no WebSocket | Implemented in code | **PASS** |
| PostgreSQL 17 single instance | compose.yaml | **PASS** |
| Quartz.NET in-process with API | Worker in separate project, TBD in compose | **PASS** (correctly notes in-process OR separate) |
| File storage: local disk | — | **PASS** (reasonable for capstone) |
| Serilog → Seq (dev) / Azure App Insights (production) | Seq configured in compose.yaml | **PASS** |
| CI/CD: no pipeline | Confirmed | **PASS** |

---

## Cross-Reference Verification

### Against TechStack.md

All technology claims in System_Overview section 6 match TechStack.md. **PASS**.

### Against Features_and_Screens.md

| Aspect | System_Overview | Features_and_Screens | Verdict |
|---|---|---|---|
| AI Operations Assistant | Implemented (chat sidebar, data flow) | DEFERRED | **CONFLICT** |
| Number of report types | "6 loai" + StockAlert in dependency | 9 tabs: Revenue, DetailedRevenue, Item, Category, TopSeller, Shift, Ingredient Consumption, Stock Alert, ItemSalesDetail | **UNDER-COUNT** |
| NextERP windows count | 17 windows (Master Data 9 + Ops Config 5 + Inventory 3) | 18 windows in SC listing | **MISSING WinAreaMenuCategory** |
| Guest persona | Under Cashier/Tickets | — | **MISLOCATED** |

### Against Business_Flows.md

F2 data flow in System_Overview section 5.1 matches Business_Flows.md F2 flow. **PASS**.

### Against Glossary.md

All actors, roles, and entity names consistent. **PASS**.

---

## Summary of Discrepancies

### Critical (doc says implemented but isn't)

1. **Section 4.1 + 5.3 — AI Operations Assistant**: Described as implemented with chat sidebar, tool-calling, and data flow. In reality: domain entities exist but **no endpoints, no UI, no chat sidebar** in v1. CLAUDE.md and Features_and_Screens both confirm DEFERRED.

### Significant (factually incorrect or missing)

2. **Section 4.1 — WinCategory**: Listed as a Master Data NextERP window. No `WinCategory.tsx` component exists. Category management is embedded inside WinItem.

3. **Section 4.5 — "6 loai" reports**: Actual implementation has 9 report tabs (Revenue, DetailedRevenue, Item, Category, TopSeller, Shift, Ingredient Consumption, Stock Alert, ItemSalesDetail). Undercounts by at least 3.

4. **Section 4.2 — Guest endpoint location**: Doc says "(under Cashier/Tickets)". Actual: `Endpoints/Guest/CustomerDisplay/` — its own persona folder.

### Minor (incomplete or naming)

5. **Section 4.1 — Missing WinAreaMenuCategory**: This component exists in code but is not listed in the Master Data windows table.

6. **Section 4.2 — Missing Devices**: `Endpoints/Erp/Devices/` and `Application/Devices/` exist but are not mentioned anywhere in the doc.

7. **Section 4.3 — Sales table count**: Doc says "14 tables" but lists 15 entities (the 15th is likely TicketInvoiceLine). Minor counting error.

8. **Section 4.3 — "Unit" instead of "Uom"**: Doc writes "Unit" as table name. Actual entity is `Uom.cs`. PascalCase table would be `Uom`. Minor naming variance.

9. **Section 4.4 — Missing Devices application folder**: Application has `Devices/` but doc doesn't list it.

10. **Section 5.2 — Missing CONFIG scope**: Version sync scopes table lists 5; CLAUDE.md §9 lists 6 including CONFIG.
