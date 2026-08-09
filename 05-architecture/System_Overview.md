# RPOM — Tổng quan Kiến trúc Hệ thống (System Overview)

**Project:** Restaurant POS and Operations Management Platform (RPOM)
**Document type:** System Architecture Overview
**Version:** v2.0 — 2026-07-04
**Status:** Reconciled

> **Reconciled 2026-07-04** against source code (README, CLAUDE.md, solution structure, endpoint patterns, compose.yaml, FE package.json). Source code is the truth.

---

## Mục lục

1. [Phạm vi hệ thống](#1-phạm-vi-hệ-thống)
2. [System Context Diagram](#2-system-context-diagram)
3. [Kiến trúc phân lớp (Layered Architecture)](#3-kiến-trúc-phân-lớp)
4. [Phân rã hệ thống con (Subsystem Decomposition)](#4-phân-rã-hệ-thống-con)
5. [Luồng dữ liệu chính (Key Data Flows)](#5-luồng-dữ-liệu-chính)
6. [Technology Stack](#6-technology-stack)
7. [Triển khai (Deployment View)](#7-triển-khai)

---

## 1. Phạm vi Hệ thống

RPOM là một **nền tảng web** quản lý nhà hàng full-service, gồm 2 frontend app và 1 backend API:

```
┌──────────────────────────────────────────────────────────┐
│  RPOM System — 2 Frontend Apps + 1 Backend API            │
│                                                           │
│  Operations-Management-System-FE  (POS, React SPA)        │
│    ├── Cashier module   (thu ngân)                         │
│    ├── Order module     (phục vụ bàn)                      │
│    └── Kitchen module   (KDS)                              │
│                                                           │
│  NextERP (Next.js 16)  — Admin/Back-office                │
│    ├── Quản lý master data (menu, pricing, staff)          │
│    ├── Quản lý vận hành (khu vực, bàn, ca, bếp)           │
│    ├── Báo cáo & Analytics                                 │
│    ├── AI Operations Assistant (implemented — vertical spine 1.1)│
│    └── Inventory (nguyên vật liệu, stock)                  │
│                                                           │
│  Rpom-backend (ASP.NET Core 10 Minimal API)               │
│    ├── 5 persona endpoint groups (Cashier, Erp, Kitchen,   │
│    │   System, Guest)                                      │
│    └── PostgreSQL 17 + pgvector (single DB)               │
└──────────────────────────────────────────────────────────┘
```

### Các bên liên quan (Stakeholders)

| Actor | Vai trò | Tương tác với hệ thống |
|---|---|---|
| **Owner** | Chủ nhà hàng | Cấu hình master data (NextERP), quản lý truy cập, chiến lược giá |
| **Manager** | Quản lý vận hành | Báo cáo, xem stock (NextERP) |
| **Order Staff** | Nhân viên phục vụ | Mở bàn, take order, gửi bếp, thao tác bàn (POS - Order module) |
| **Cashier** | Thu ngân | Xử lý thanh toán, mở/đóng ca (POS - Cashier module) |
| **Kitchen Staff** | Nhân viên bếp | KDS — nhận order, cập nhật trạng thái món (POS - Kitchen module) |
| **Guest** | Khách hàng (ẩn danh) | Thanh toán QR qua POS; không có self-order riêng |
| **Admin (vendor)** | Nhà cung cấp phần mềm | Provision, hỗ trợ kỹ thuật |

### Hệ thống ngoài (External Systems)

| External System | Mục đích | Giao thức |
|---|---|---|
| **SePay** (QR Payment Gateway) | Xử lý thanh toán QR qua webhook | REST API (webhook) |
| **Azure OpenAI** | AI Operations Assistant (implemented — vertical spine 1.1) | blocking JSON via Azure.AI.OpenAI |
| **Printers** (ESC/POS) | In receipt + phiếu bếp | TCP/IP (ESC/POS protocol) |

### Giới hạn & Loại trừ

- Single-tenant (1 nhà hàng), không multi-branch
- Dine-in only — không tích hợp GrabFood/ShopeeFood
- 1 warehouse, không batch/lot tracking, không FIFO
- Không customer loyalty database
- AI Operations Assistant: implemented (vertical spine 1.1) — domain entities, AgentService, Azure OpenAI chat, 9 tools, endpoints, and sidebar UI
- Không WebSocket real-time — dùng polling domain version (xem mục Sync phiên bản)
- Không Stored Procedures — business logic trong handler C# / EF Core
- VND only, single-currency

---

## 2. System Context Diagram

```mermaid
C4Context
    title RPOM System Context Diagram

    Person(owner, "Owner", "Chủ nhà hàng")
    Person(manager, "Manager", "Quản lý vận hành")
    Person(orderstaff, "Order Staff", "Nhân viên phục vụ")
    Person(cashier, "Cashier", "Thu ngân")
    Person(kitchen, "Kitchen Staff", "Nhân viên bếp")
    Person(guest, "Guest", "Khách (qua QR thanh toán)")
    Person(admin, "Admin (Vendor)", "Nhà cung cấp PM")

    System(rpom, "RPOM System", "Restaurant POS & Operations Mgmt")
    System_Ext(sepay, "SePay QR Gateway", "Webhook-based QR payment")
    System_Ext(llm, "Azure OpenAI", "AI Operations Assistant (implemented)")
    System_Ext(printer, "Printers", "Kitchen / Receipt (ESC/POS)")

    Rel(owner, rpom, "Cấu hình master data, quản lý truy cập", "HTTPS")
    Rel(manager, rpom, "Xem báo cáo", "HTTPS")
    Rel(orderstaff, rpom, "Mở bàn, order, gửi bếp", "HTTPS (polling)")
    Rel(cashier, rpom, "Thanh toán, mở/đóng ca", "HTTPS (polling)")
    Rel(kitchen, rpom, "KDS — nhận & cập nhật món", "HTTPS (polling)")
    Rel(guest, rpom, "Thanh toán QR (qua Cashier)", "HTTPS")
    Rel(admin, rpom, "Provision tenant, support", "HTTPS")

    Rel(rpom, sepay, "Tạo QR, webhook callback", "REST")
    Rel(rpom, llm, "AI chat", "blocking JSON")
    Rel(rpom, printer, "In phiếu bếp + receipt", "TCP/IP")
```

**Ghi chú:**
- RPOM dùng **polling-based sync**, không WebSocket/SignalR. FE poll `GET /api/sync/versions?scopes=...` để phát hiện thay đổi dữ liệu từ thiết bị/tab khác
- Guest không có tài khoản — thanh toán QR qua POS, do Cashier thao tác
- Admin (vendor) hoạt động trên cổng riêng, không tham gia vận hành hàng ngày

### Các luồng tương tác chính (theo actor)

```
Owner / Manager (NextERP):
  ├── Quản lý không gian: Counter → Area → Table (floor plan)
  ├── Quản lý menu: Category tree → Items (SINGLE/SET_MENU) → Choice Categories
  ├── Chiến lược giá: PriceTable → PriceVariant → PriceEntry
  ├── Chính sách giảm giá: DiscountPolicy (TICKET_THRESHOLD | QUANTITY_ITEM)
  ├── Quản lý truy cập: Permission Catalog → Roles → Staff Accounts
  ├── Nguyên vật liệu + BOM + Stock Adjustment (Inventory)
  ├── Cấu hình vận hành: printers, shifts, kitchen stations, payment methods
  ├── Báo cáo (9 loại): Revenue, DetailedRevenue, Item, Category, TopSeller, Shift, IngredientConsumption, StockAlert, ItemSalesDetail
  ├── AI Operations Assistant (implemented — vertical spine 1.1)
  └── Stock Dashboard + Stock Movements

Order Staff / Cashier (POS — Operations Management System FE):
  ├── Cashier module: vào ca → sơ đồ bàn → mở phiếu → order → gửi bếp → thanh toán → đóng phiếu
  ├── Order module: sơ đồ bàn → mở phiếu → order → gửi bếp
  ├── Exceptions: Cancel item, Transfer, Merge, Split, Refund line
  ├── Cash drawer: open/close session, shift selection
  ├── Payment: Cash + QR (SePay webhook)
  └── In: provisional bill, food check, receipt

Kitchen Staff (POS — Kitchen module):
  ├── KDS: New → In Progress → Done lifecycle (StartCook → MarkReady → MarkDone)
  ├── Toggle item availability → out-of-stock per area
  └── View ingredients per order item
```

---

## 3. Kiến trúc Phân lớp (Layered Architecture)

```mermaid
C4Container
    title RPOM Container Diagram — Layered Architecture

    Person(user, "User", "Staff / Manager / Owner")

    System_Boundary(rpom, "RPOM Platform") {
        Container(posfe, "POS Frontend", "React 19 + Vite 8 + Zustand", "Cashier / Order / Kitchen modules")
        Container(erp, "ERP Frontend", "Next.js 16 + Syncfusion", "Admin, Reports")
        Container(api, "RPOM API", "ASP.NET Core 10 Minimal API", "MediatR CQRS, Clean Architecture, JWT auth")
        Container(cron, "Background Jobs", "Quartz.NET", "Outbox dispatch, background jobs")
        ContainerDb(db, "Database", "PostgreSQL 17 + pgvector", "Single database. pgvector extension for RAG embeddings")
    }

    System_Ext(sepay, "SePay", "QR payment webhook")
    System_Ext(llm, "Azure OpenAI", "AI API (implemented)")
    System_Ext(printer, "Printers", "ESC/POS")

    Rel(user, posfe, "HTTPS", "SPA delivery")
    Rel(user, erp, "HTTPS", "Next.js delivery")
    Rel(posfe, api, "REST JSON", "API calls (polling sync)")
    Rel(erp, api, "REST JSON", "API calls")
    Rel(api, db, "SQL", "EF Core, Npgsql")
    Rel(api, sepay, "REST", "Create QR codes")
    Rel(api, llm, "blocking JSON", "AI chat")
    Rel(api, printer, "TCP/IP", "Print jobs via PrintJob queue")
    Rel(cron, db, "SQL", "Outbox processing")
```

### Các lớp kiến trúc (Code-level)

```
┌─────────────────────────────────────────────────────────┐
│  Presentation Layer (2 apps)                             │
│                                                          │
│  POS App (Operations-Management-System-FE)               │
│  src/pages/ — module pages                               │
│  src/components/ — shared UI components                  │
│  src/services/ — HTTP service layer                      │
│  src/store/ — Zustand state                              │
│  src/config/router.tsx — React Router v7 config          │
│                                                          │
│  ERP App (NextERP)                                       │
│  app/page.tsx — main shell (desktop metaphor)            │
│  components/windows/ — MDI windows (WinItem, WinPricing) │
│  components/reports/ — 6 report tabs                     │
│  components/desktop/ — DesktopShell, Taskbar, StartMenu  │
├─────────────────────────────────────────────────────────┤
│  API Layer (Rpom.Api)                                    │
│  Endpoints/<Persona>/<Aggregate>/<UseCase>Endpoint.cs    │
│  Convention-based discovery, Minimal API pattern         │
│  Personas: Cashier, Erp, Kitchen, System, (Guest)        │
│  Results/ — Result<T> → HTTP extensions                 │
├─────────────────────────────────────────────────────────┤
│  Application Layer (Rpom.Application)                    │
│  <Aggregate>/<UseCase>/<UseCase>.cs — CQRS per use-case │
│  Abstraction/ — IDbContext, IPermissionService, ...     │
│  Behaviors/ — Validation, Logging, Transaction pipelines│
│  Common/ — Money, Page<T>, ...                          │
├─────────────────────────────────────────────────────────┤
│  Domain Layer (Rpom.Domain)                              │
│  <Aggregate>/ — entities + errors + value objects        │
│  Access, Ai, Audit, Configuration, EInvoicing, Inventory, Menu  │
│  Operations, Reservation, Restaurant, Sales, Scheduling         │
│  Common/ — Entity, AggregateRoot, Result<T>, DomainEvent │
├─────────────────────────────────────────────────────────┤
│  Infrastructure Layer (Rpom.Infrastructure)              │
│  Database/ — EF Core DbContext, configs, migrations      │
│  Authentication/ — JWT, BCrypt, permission claims        │
│  Payments/ — SePay QR gateway client                     │
│  Pricing/ — RoundingConfig, Money helper impl            │
│  Versioning/ — DomainVersion bump implementation         │
│  Outbox/ — ProcessOutboxJob (Quartz)                     │
│  Tables/ — TableOperationGuard (lock/acquire)            │
│  User/ — CurrentStaff, CurrentTerminal                   │
│  Inventory/ — StockMovementService                       │
│  Export/ — IReportExportService                          │
├─────────────────────────────────────────────────────────┤
│  Worker Layer (Rpom.Worker)                              │
│  Quartz.NET host — outbox dispatch, future cron jobs     │
└─────────────────────────────────────────────────────────┘
```

### Dependency graph

```
Domain         (no refs)
   ↑
Application    (→ Domain, abstractions)
   ↑
Infrastructure (→ Application, Domain)
   ↑
Api / Worker   (→ Application, Infrastructure)
```

### Nguyên tắc kiến trúc

| Nguyên tắc | Áp dụng |
|---|---|
| **Clean Architecture + CQRS** | 4-layer phân tách rõ: Domain → Application → Infrastructure → Api/Worker |
| **CQRS per Use-case** | Mỗi use case có Request/Response DTO riêng — không share DTO giữa List/Get/Create/Update |
| **Transaction Pipeline** | Mọi IBaseCommand được tự động wrap trong DB transaction qua MediatR pipeline behavior |
| **Result<T> pattern** | Handler không throw cho expected failure — dùng `Result.Failure(error)` / `Result.Success(value)` |
| **Snapshot Pattern** | Khi Order được gửi, snapshot toàn bộ pricing fields (ItemCode, ItemName, UnitPrice, VAT%, SC%) để audit immutability |
| **Audit Log** | 1 bảng polymorphic `AuditLog` — mọi thay đổi trạng thái đều được ghi log (CREATE, UPDATE, DELETE + business action) |
| **Optimistic Concurrency** | `Version` int + EF `IsConcurrencyToken` trên Ticket + các entity cần multi-user |
| **Polling Sync (v1)** | Domain version per scope (MENU, PRICING, FLOOR_PLAN, KITCHEN, ACCESS, CONFIG) — FE poll version, chỉ GET payload khi version thay đổi |
| **Domain Events + Outbox** | Aggregate raise event → `InsertOutboxMessagesInterceptor` persist vào `OutboxMessages` → Quartz `ProcessOutboxJob` dispatch |
| **Permissions flat** | Flat string permissions (vd `ticket:view_cashier`). JWT chỉ chứa `sub`; per-request transform query permissions từ DB |

---

## 4. Phân rã Hệ thống con (Subsystem Decomposition)

### 4.1 Frontend Apps

**App 1: Operations-Management-System-FE** (React 19 + Vite 8 — POS)

| Module | Route | Persona Endpoint | Mô tả |
|---|---|---|---|
| **Cashier** | `/so-do-ban`, `/vao-ca` | `Cashier` | Thu ngân: floor plan, menu order, bill, payments, cash drawer |
| **Order** | `/order/*` | `Cashier` | Phục vụ bàn: floor plan, menu order, bill (không thanh toán) |
| **Kitchen** | `/kitchen` | `Kitchen` | KDS: order queue, item lifecycle, availability lock |

Cashier và Order dùng chung component (`FloorMap`, `MenuOrderPage`, `OrderDetailTab`, `TableBillPanel`), phân biệt bằng route layout và `useIsOrderStaffApp()`.

**App 2: NextERP** (Next.js 16 — Admin/Back-office)

| Module | Windows / Components | Mô tả |
|---|---|---|
| **Master Data** | WinArea, WinAreaMenuCategory, WinCounter, WinTable, WinItem, WinSetMenu, WinChoice, WinPricing, WinUom | Quản lý menu, không gian, giá |
| **Operations Config** | WinShift, WinKitchenStation, WinDiscountPolicy, WinCancellationReason, WinStaffAccount | Cấu hình vận hành, phân quyền |
| **Inventory** | WinStock, WinStockMovement, WinUomConversion | Nguyên vật liệu, tồn kho, BOM |
| **Reports** | Revenue, DetailedRevenue, Item, Category, TopSeller, Shift, IngredientConsumption, StockAlert, ItemSalesDetail | 9 loại báo cáo |
| **AI Assistant** | (implemented — vertical spine 1.1) | AgentService, Azure OpenAI, 9 tools, sidebar UI |

### 4.2 Backend Persona (Endpoint Groups)

| Persona | Endpoint Folder | Aggregate Tags | FE App |
|---|---|---|---|
| **Cashier** | `Endpoints/Cashier/` | Tickets, Tables, Menu, Payments, CashDrawers, FloorPlan, Reservations, Printing | POS (Cashier + Order modules) |
| **Erp** | `Endpoints/Erp/` | Items, Categories, SetMenus, ChoiceCategories, PriceTables, PriceVariants, PriceEntries, Areas, Counters, Tables, DiscountPolicies, Shifts, KitchenStations, Uoms, CancellationReasons, Inventory, Reports, PosTerminals, CustomerDisplays, PrintTemplates, Devices | NextERP |
| **Kitchen** | `Endpoints/Kitchen/` | Kitchen Orders, Items | POS (Kitchen module) |
| **System** | `Endpoints/System/` | Auth, Access, Configurations, Lookups, Notifications, RoundingConfig, Printing, Sync, Webhooks | Shared (POS + NextERP) |
| **Guest** | `Endpoints/Guest/` | CustomerDisplay | POS |

### 4.3 Domain Aggregates (Rpom.Domain)

| Area | Entities | Mô tả |
|---|---|---|
| **Access** | `StaffAccount`, `Role`, `Permission`, `PermissionGroup`, `Module`, `Page`, `StaffAccountPermission`, `StaffAccountPageAccess` | Authentication & authorization |
| **Restaurant** | `Counter`, `Area`, `Table`, `TableLock` | Physical layout |
| **Menu** | `Category`, `Item`, `ItemCategory`, `Uom`, `SetMenu`, `SetMenuDetail`, `ChoiceCategory`, `Modifier`, `PriceTable`, `PriceVariant`, `PriceVariantArea`, `PriceEntry`, `AreaMenuCategory` | Menu & pricing |
| **Operations** | `Shift`, `KitchenStation`, `Printer`, `PrintConfig`, `PrintJob`, `PrintTemplate`, `PosTerminal`, `CustomerDisplay`, `DiscountPolicy`, `DiscountPolicyCondition`, `ItemAreaLock`, `StaffNotification` | Operational config |
| **Sales** | `Ticket`, `TicketItemSum`, `Order`, `OrderItem`, `OrderItemDetail`, `CartItem`, `CartItemDetail`, `PaymentMethod`, `PaymentTransaction`, `TicketPaymentDetail`, `Denomination`, `CancellationReason`, `EInvoice`, `TicketInvoice`, `TicketInvoiceLine` | Core sales transaction |
| **Inventory** | `ItemStock`, `StockMovement`, `BomLine`, `ItemUomConversion` | Ingredients & stock |
| **Reservation** | `Reservation`, `ReservationTable` | Table booking |
| **Configuration** | `ConfigValue`, `RoundingConfig` | System configuration |
| **Ai** | `AiConversation`, `AiMessage`, `AiNotification`, `AiToolCallLog`, `LockSuggestion`, `LockSuggestionItem`, `LockSuggestionIngredient`, `RestaurantKnowledge`, `RagDocumentChunk`, `AiRestaurantContext` | AI operations & lock suggestions |
| **Scheduling** | `Schedule`, `ScheduleAssignment`, `ScheduleTemplate`, `ScheduleTemplateLine`, `ShiftSwapRequest` | Staff scheduling & shift swaps |
| **EInvoicing** | `EInvoice` (in Sales) | E-invoice for tickets |
| **Audit** | `AuditLog` | Polymorphic audit |
| **Common** | `Entity`, `AggregateRoot`, `Result<T>`, `Error`, `DomainEvent`, `DomainVersion`, `OutboxMessage` | Shared primitives |

### 4.4 Application Feature Folders (Rpom.Application)

```
Access               — Auth, login, permission check
Areas                — Area CRUD
CancellationReasons  — Cancel reason CRUD
CashDrawers          — Cash drawer open/close/current
Cashier              — Cashier-specific endpoints
Categories           — Category CRUD
ChoiceCategories     — Choice category + modifier management
Configuration        — System config CRUD
Counters             — Counter CRUD
CustomerDisplays     — Customer display registration
Devices              — Device status management
DiscountPolicies     — Discount policy CRUD
Inventory            — Stock dashboard, movements
Items                — Item CRUD, ListItems
Kitchen              — Kitchen display data, order lifecycle
KitchenStations      — Kitchen station CRUD
Lookups              — Enum/lookup data
Operations           — Operations data
Payments             — Cash/QR payment, SePay webhook, delete
PosTerminals         — POS terminal CRUD
PriceEntries         — Price entry CRUD
PriceTables          — Price table CRUD
PriceVariants        — Price variant CRUD
Printing             — Print job enqueue
Reports              — 9 report types
Reservation          — Reservation CRUD + seat
SetMenus             — Set menu CRUD + validation
Shifts               — Shift CRUD
Sync                 — Domain version sync API
Tables               — Table CRUD + lock
Tickets              — Core ticket/cart/order flow
Uoms                 — Unit of measure CRUD
```

### 4.5 Dependency Chain

```
  Area menu config (Erp)
         │
         ├──→ Menu + Pricing (Erp) → Cashier (GetMenu)
         │
         ├──→ Floor plan config (Erp) → Cashier/Order (GetFloorPlan)
         │
         ├──→ Discount policies (Erp) → Cashier (ApplyDiscount)
         │
         ├──→ Inventory (Erp) → Kitchen (stock deduction on StartCook)
         │
         ├──→ Access control (System) → All endpoints (auth)
         │
         └──→ Reports (Erp) ←─ Sales data from Cashier transactions
```

---

## 5. Luồng Dữ liệu Chính (Key Data Flows)

### 5.1 F2 — Dining Experience (luồng chính)

```mermaid
sequenceDiagram
    actor OS as Order Staff
    participant S as RPOM API
    participant DB as Postgres
    participant KS as Kitchen Staff
    participant CH as Cashier

    Note over OS,CH: Phase 1 — Seating
    OS->>S: Select Counter → open Floor Plan
    OS->>S: Acquire table lock (POST /api/cashier/tables/{id}/lock, TTL)
    OS->>S: Open Ticket (POST /api/cashier/tickets)
    S->>DB: Insert Ticket (OPEN), snapshot SC% from Area
    S-->>OS: Ticket OPEN

    Note over OS,CH: Phase 2 — Ordering
    OS->>S: Get menu (GET /api/cashier/menu?tableId=)
    loop Add items
        OS->>S: Add CartItem (POST /api/cashier/tickets/{id}/cart-items)
        S->>S: CartRecomputeService recompute totals
    end
    OS->>S: Send Order (POST /api/cashier/tickets/{id}/send-order)
    S->>S: CartItems → OrderItems (snapshot), Order DRAFT→SENT
    S->>S: Auto-apply DiscountPolicy, TicketRecomputeService recompute

    Note over OS,CH: Phase 3 — Kitchen
    KS->>S: StartCook (POST .../order-items/start-cook)
    S->>DB: OrderItem PENDING→PROCESSING, deduct stock (BOM)
    KS->>S: MarkReady → PROCESSING→READY
    OS->>S: MarkDone → READY→DONE

    Note over OS,CH: Phase 4 — Payment
    CH->>S: Review bill (GET /api/cashier/tickets/{id})
    CH->>S: Apply discount (POST .../apply-discount)
    loop Multi-payment
        CH->>S: Cash payment (POST .../payments/cash)
        CH->>S: QR payment (POST .../payments/qr → SePay)
        S-->>SePay: Generate QR code
        SePay-->>S: Webhook callback on payment status
    end

    Note over OS,CH: Phase 5 — Closing
    CH->>S: Confirm → Close Ticket (POST .../close)
    S->>DB: Ticket OPEN→CLOSED
    S->>DB: Release table lock, bump DomainVersion
    S-->>CH: Print receipt (via PrintJob queue)
```

### 5.2 Version Sync — Polling-based Real-time

```mermaid
sequenceDiagram
    participant FE1 as POS (Tab A)
    participant API as RPOM API
    participant DB as Postgres
    participant FE2 as POS (Tab B)

    Note over FE1,FE2: Multi-tab sync without WebSocket

    FE1->>API: Write operation (POST /api/cashier/tickets)
    API->>DB: Insert + bump DomainVersion (FLOOR_PLAN scope)
    DB-->>API: Commit
    API-->>FE1: 200 OK
    FE1->>FE1: syncAfterWrite(['FLOOR_PLAN'])

    Note over FE2: Poll loop (every 2s)
    FE2->>API: GET /api/sync/versions?scopes=FLOOR_PLAN
    API->>DB: Read DomainVersion
    DB-->>API: version = 43
    API-->>FE2: { versions: { FLOOR_PLAN: 43 } }
    Note over FE2: 43 !== cached 42 → reload floor plan data
    FE2->>API: GET /api/cashier/floor-plan?counterId=
    API-->>FE2: Updated floor plan data
```

**Sync scopes:**

| Scope | BE bump khi | FE poll interval | Mục đích |
|---|---|---|---|
| `FLOOR_PLAN` | Sơ đồ bàn, trạng thái bàn/phiếu | ~2s | Đồng bộ POS đa tab |
| `MENU` | Thực đơn (Item, Category) | ~2s | Cập nhật menu |
| `PRICING` | Bảng giá | ~2s | Cập nhật giá |
| `KITCHEN` | Hàng đợi bếp | ~2s | KDS real-time |
| `ACCESS` | Quyền / page access | 60s | Đồng bộ phân quyền |
| `CONFIG` | Cấu hình hệ thống (ConfigValue) | 60s | Đồng bộ cấu hình cho POS |

### 5.3 AI Operations Assistant (implemented — vertical spine 1.1)

> **Implemented as vertical spine 1.1.** Domain entities exist (`AiConversation`, `AiMessage`, `AiToolCallLog`, `AiNotification`, `RagDocumentChunk`), `AgentService` + `AzureChatCompletionClient` are wired up with 9 tools + `presentReport`, and the chat sidebar UI is functional. Conversation history persists to DB (`AiConversation` + `AiMessage` tables). See `AI_Operations_Assistant.md` for full spec.

### 5.4 Payment Flow — SePay Webhook

```mermaid
sequenceDiagram
    participant C as Cashier
    participant API as RPOM API
    participant SEPAY as SePay
    participant DB as Postgres

    C->>API: Create QR Payment (POST /api/cashier/tickets/{id}/payments/qr)
    API->>SEPAY: Generate QR code via SePay API
    SEPAY-->>API: QR code + transaction ref
    API-->>C: QR data (display QR on screen)

    Note over C: Customer scans QR via banking app
    Customer->>SEPAY: Transfer money
    SEPAY->>API: Webhook POST /api/webhooks/sepay
    API->>API: HandleSePayWebhook.validate() + process()
    API->>DB: Update PaymentTransaction status
    API->>DB: Bump DomainVersion (FLOOR_PLAN)
    API-->>SEPAY: 200 OK

    Note over C: Polling detects payment
    C->>API: GET /api/cashier/tickets/{id} → payment reflected
```

---

## 6. Technology Stack

### 6.1 Backend

| Layer | Technology | Purpose |
|---|---|---|
| **Runtime** | .NET 10 | ASP.NET Core Minimal API |
| **ORM** | EF Core 10 (Npgsql) | Database access, migrations |
| **CQRS** | MediatR 12 | Command/Query dispatch, pipeline behaviors |
| **Validation** | FluentValidation 11 | Input validation pipeline |
| **Background Jobs** | Quartz.NET 3 | Outbox processing, future cron jobs |
| **Auth** | JWT (`Microsoft.AspNetCore.Authentication.JwtBearer`) + BCrypt.Net | Token-based auth, permission claims transformer |
| **AI** | Azure.AI.OpenAI | Azure OpenAI chat completions (implemented — vertical spine 1.1) |
| **Logging** | Serilog → Seq | Structured logging viewer |
| **DI Scan** | Scrutor | Assembly-scan registration |
| **API Docs** | Swashbuckle / OpenAPI | Swagger UI |

### 6.2 Frontend — POS

| Technology | Purpose |
|---|---|
| **React 19** + TypeScript | UI framework |
| **Vite 8** | Build tool |
| **Tailwind CSS 4** | Styling |
| **Zustand 5** | State management |
| **React Router v7** | Routing (`createBrowserRouter`) |
| **Material Symbols** | Icons |
| **sonner** | Toast notifications |

### 6.3 Frontend — NextERP

| Technology | Purpose |
|---|---|
| **Next.js 16** + React 19 + TypeScript | UI framework (desktop metaphor) |
| **Tailwind CSS 4** | Styling |
| **Syncfusion** (`ej2-react-grids`, `Pdf.Net.Core`, `XlsIO.Net.Core`) | Grid, export PDF/Excel |
| **axios** | HTTP client |

### 6.4 Database & Infrastructure

| Component | Technology | Purpose |
|---|---|---|
| **Database** | PostgreSQL 17 + pgvector | Primary data store + vector embeddings |
| **Container** | Docker Compose | Local dev (API + Postgres + Seq) |
| **Log Viewer** | Seq | Centralized log management |
| **Payment Gateway** | SePay (webhook) | QR payment processing |
| **Cloud** | Azure VM (API) + Vercel (FE) | Production deployment |

### Database Schema Overview

Domain entities mapped via EF Core to PostgreSQL tables. All tables use PascalCase naming without Hungarian prefix.

```
Aggregate areas (12 areas):

Access Control (8 tables):        StaffAccount, Role, Permission, PermissionGroup,
                                  Module, Page, StaffAccountPermission, StaffAccountPageAccess

Restaurant Setup (4 tables):      Counter, Area, Table, TableLock

Menu & Catalog (13 tables):       Category, Item, ItemCategory, Uom, SetMenu,
                                  SetMenuDetail, ChoiceCategory, Modifier,
                                  PriceTable, PriceVariant, PriceEntry, PriceVariantArea,
                                  AreaMenuCategory

Operational Config (12 tables):   Shift, KitchenStation, Printer, PrintConfig, PrintJob,
                                  PrintTemplate, PosTerminal, CustomerDisplay,
                                  DiscountPolicy, DiscountPolicyCondition,
                                  ItemAreaLock, StaffNotification

Sales Transaction (15 tables):    PaymentMethod, CancellationReason, Denomination,
                                  Ticket, TicketItemSum,
                                  Order, CartItem, CartItemDetail,
                                  OrderItem, OrderItemDetail,
                                  PaymentTransaction, TicketPaymentDetail,
                                  EInvoice, TicketInvoice, TicketInvoiceLine

Reservation (2 tables):           Reservation, ReservationTable

Inventory & Recipe (4 tables):    ItemUomConversion, BomLine, ItemStock, StockMovement

Configuration (2 tables):         ConfigValue, RoundingConfig

AI Operations (10 tables):       AiConversation, AiMessage, AiNotification,
                                  AiToolCallLog, LockSuggestion, LockSuggestionItem,
                                  LockSuggestionIngredient, RestaurantKnowledge,
                                  RagDocumentChunk, AiRestaurantContext

Scheduling (5 tables):           Schedule, ScheduleAssignment, ScheduleTemplate,
                                  ScheduleTemplateLine, ShiftSwapRequest

Cross-cutting (1 table):          AuditLog

Outbox (1 table):                 OutboxMessage

Domain Version (1 table):         DomainVersion
```

---

## 7. Triển khai (Deployment View)

```mermaid
graph TB
    subgraph "Restaurant Site"
        subgraph "POS Terminals"
            POS1["Order Staff PC"]
            POS2["Cashier PC"]
        end
        subgraph "Kitchen"
            KDS1["KDS Display"]
            PRN1["Kitchen Printer"]
        end
        subgraph "Receipt"
            PRN2["Receipt Printer"]
        end
        subgraph "Back Office"
            ERP1["Manager PC (NextERP)"]
        end
    end

    subgraph "Cloud / Server"
        subgraph "Frontend Hosting (Vercel)"
            SPAPOS["POS App (React SPA)"]
            NEXTERP["NextERP (Next.js)"]
        end
        subgraph "App Server (Azure VM)"
            NGINX["Nginx Reverse Proxy"]
            API["RPOM API (ASP.NET Core 10)"]
            CRON["Quartz.NET Jobs"]
        end
        subgraph "Data Layer"
            PG["PostgreSQL 17 + pgvector"]
        end
    end

    subgraph "External Services"
        SEPAY["SePay API"]
        CLAUDE["Azure OpenAI"]
    end

    POS1 -->|HTTPS| SPAPOS
    POS2 -->|HTTPS| SPAPOS
    KDS1 -->|HTTPS| SPAPOS
    ERP1 -->|HTTPS| NEXTERP

    SPAPOS -->|HTTPS| API
    NEXTERP -->|HTTPS| API
    API --> PG
    API -->|HTTPS| SEPAY
    API -->|HTTPS blocking JSON| CLAUDE
    API -->|TCP/IP| PRN1
    API -->|TCP/IP| PRN2
    CRON --> PG
```

### Deployment notes

| Aspect | Decision |
|---|---|
| **Hosting** | Azure VM cho backend; Vercel cho frontend (2 apps). Đủ cho single-tenant capstone |
| **Real-time** | Polling-based sync, không WebSocket. FE poll domain versions (nhẹ) mỗi 2-60s |
| **Database** | PostgreSQL 17 single instance. pgvector extension cho RAG embeddings (cùng DB) |
| **Background Jobs** | Quartz.NET chạy in-process với API (hoặc Worker riêng). Hiện tại xử lý outbox dispatch |
| **File storage** | Local disk cho image uploads; cloud blob storage khi scale |
| **Logging** | Serilog → Seq container (dev) / Azure Application Insights (production) |
| **CI/CD** | Chưa có pipeline chính thức |

---

## Phụ lục: Source of Truth

### Key files

| File | Content |
|---|---|
| `Rpom-backend/CLAUDE.md` | Architecture rules, endpoint pattern, DB schema, CQRS pattern, permissions, versioning |
| `Rpom-backend/README.md` | Stack, solution layout, docker quick-start |
| `Rpom-backend/src/` | Clean Architecture projects: Domain, Application, Infrastructure, Api, Worker |
| `Rpom-backend/compose.yaml` | Services: Postgres 17 + pgvector, Seq, API |
| `Operations-Management-System-FE/src/` | POS frontend: pages, components, services, Zustand stores |
| `Operations-Management-System-FE/CLAUDE.md` | FE conventions, routing, auth pipelines, sync version pattern |
| `NextERP/` | Admin frontend: components/windows, components/reports |
| `docs/05-architecture/TechStack.md` | Verified tech stack reconciled 2026-07-03 |

---

## Document Status

- **Version:** v2.0 — 2026-07-04
- **Reconciliation:** Rewritten against actual source code. Previous version (v1.0) contained artifacts from spec-phase design (SQL Server, SignalR, Hangfire, VNPay, Scheduling subsystem) that were not implemented or differ from actual implementation.
- **Key changes from v1.0:**
  - Database: SQL Server + PostgreSQL → **PostgreSQL 17 + pgvector** (single DB)
  - Real-time: SignalR → **Polling-based version sync** (no WebSocket)
  - Background jobs: Hangfire → **Quartz.NET**
  - Payment: VNPay → **SePay** (webhook-based)
  - Auth: Session-based → **JWT + BCrypt** with flat permissions
  - API: Controllers → **Minimal API** (convention-based discovery)
  - Stored Procedures → **EF Core** (no SPs)
  - Frontend state: React Context → **Zustand 5**
  - Removed Scheduling subsystem (not implemented in code)
  - Removed separate NextGuest app (QR payment handled within POS)
  - Updated subsystem decomposition to match actual endpoint personas and domain aggregates
