# RPOM — High-Level System Architecture

> Restaurant POS/Operations Management — System Context & Container Overview

## System Architecture Diagram

```mermaid
graph TB
    %% ===== ACTORS =====
    subgraph Actors["👥 Actors"]
        direction TB
        Cashier["🧑‍💼 Cashier"]
        KitchenStaff["👨‍🍳 Kitchen Staff<br/>(KDS)"]
        OrderStaff["📋 Order Staff"]
        Manager["📊 Manager / Owner<br/>(ERP)"]
        Customer["🍽️ Customer<br/>(Guest Display)"]
    end

    %% ===== RPOM SYSTEM =====
    subgraph RPOM["🏢 RPOM System"]
        direction TB

        subgraph Frontend["Frontend — React SPA (Cloudflare Pages)"]
            direction LR
            CashierModule["Cashier Module<br/>Floor Map · Cart · Tickets<br/>Payment · E-Invoice · Cash Drawer"]
            OrderModule["Order Staff Module<br/>Floor Map · Cart · Send Order"]
            KitchenModule["Kitchen KDS Module<br/>Order Queue · Cook Lifecycle<br/>Ingredient Locking"]
        end

        subgraph Backend["Backend — ASP.NET Core 10 API"]
            direction TB

            subgraph API["API Layer (Minimal API)"]
                direction LR
                ErpEndpoints["Erp Endpoints<br/>Items · Areas · Schedules<br/>Reports · AI · Config"]
                CashierEndpoints["Cashier Endpoints<br/>Tickets · Payment · Reservation<br/>E-Invoice · Cash Docs"]
                KitchenEndpoints["Kitchen Endpoints<br/>Orders · Menu · Ingredients<br/>Lock Suggestions"]
                SystemEndpoints["System Endpoints<br/>Auth · Access · Config<br/>Sync · Notifications"]
                WebhookEndpoints["Webhook Endpoints<br/>SePay Callback"]
            end

            subgraph AppLogic["Application Layer (CQRS + MediatR)"]
                direction LR
                Commands["Commands<br/>OpenTicket · SendOrder<br/>CreatePayment · PublishEInvoice"]
                Queries["Queries<br/>GetMenu · ListTickets<br/>GetKitchenOrders · Reports"]
                DomainEvents["Domain Events<br/>Outbox Pattern"]
            end

            subgraph BackgroundJobs["Background Jobs (Quartz.NET)"]
                direction LR
                OutboxProcessor["Outbox Processor<br/>10s interval"]
                EInvoiceJob["E-Invoice Publish<br/>15s interval"]
                ScheduleJobs["Schedule Jobs<br/>Auto-Generate / Auto-Publish<br/>15min interval"]
                KitchenJobs["Kitchen Jobs<br/>MarkLate 30s · AutoUnlock daily"]
                AiJobs["AI Lock Suggestion<br/>60s interval"]
                SwapJobs["Swap Maintenance<br/>hourly · daily expiry"]
            end
        end

        subgraph Infra["Infrastructure Layer"]
            direction LR
            EFCore["EF Core<br/>Npgsql + pgvector"]
            Auth["JWT Auth<br/>BCrypt · HMAC-SHA256"]
            Pricing["Pricing Engine<br/>Recompute · Rounding<br/>Discount · VAT · SC"]
            Versioning["Version Sync<br/>7 scopes · polling"]
        end
    end

    %% ===== DATA STORES =====
    subgraph DataStores["💾 Data Stores"]
        direction LR
        PostgreSQL[("🐘 PostgreSQL 17<br/>pgvector extension<br/>89 tables · 12 domains")]
        Seq["📊 Seq<br/>Structured Logging"]
    end

    %% ===== EXTERNAL SYSTEMS =====
    subgraph External["🌐 External Systems"]
        direction TB
        SePay["💳 SePay<br/>VietQR Payment<br/>QR Generation · Webhook"]
        MInvoice["🧾 MInvoice<br/>E-Invoicing<br/>Publish · Cancel · PDF"]
        AzureOpenAI["🤖 Azure OpenAI<br/>Chat Completions<br/>Embeddings (RAG)<br/>Function Calling"]
        Cloudinary["☁️ Cloudinary<br/>Image / Video Upload"]
        SMTP["📧 SMTP Server<br/>Email Delivery"]
        QuickMaster["🔍 QuickMasterAPI<br/>Tax Code Lookup"]
    end

    %% ===== CONNECTIONS: ACTORS → FRONTEND =====
    Cashier -->|"uses"| CashierModule
    KitchenStaff -->|"uses"| KitchenModule
    OrderStaff -->|"uses"| OrderModule
    Manager -->|"uses"| ErpEndpoints
    Customer -->|"polls"| KitchenModule

    %% ===== CONNECTIONS: FRONTEND → BACKEND =====
    CashierModule -->|"REST + JWT"| CashierEndpoints
    OrderModule -->|"REST + JWT"| CashierEndpoints
    KitchenModule -->|"REST + JWT"| KitchenEndpoints
    CashierModule -.->|"polling 60s"| Versioning
    KitchenModule -.->|"polling 5-8s"| SystemEndpoints

    %% ===== CONNECTIONS: BACKEND INTERNAL =====
    API -->|"MediatR"| AppLogic
    AppLogic -->|"SaveChanges"| EFCore
    AppLogic -->|"Raise Event"| DomainEvents
    DomainEvents -->|"Outbox Table"| OutboxProcessor
    BackgroundJobs -.->|"Quartz Triggers"| AppLogic

    %% ===== CONNECTIONS: BACKEND → DATA =====
    EFCore -->|"read/write"| PostgreSQL
    Backend -.->|"Serilog"| Seq

    %% ===== CONNECTIONS: BACKEND → EXTERNAL =====
    WebhookEndpoints -->|"receives callback"| SePay
    CashierEndpoints -->|"generate QR"| SePay
    CashierEndpoints -->|"publish/cancel"| MInvoice
    ErpEndpoints -->|"chat/embed/tools"| AzureOpenAI
    KitchenEndpoints -->|"lock suggestions"| AzureOpenAI
    ErpEndpoints -->|"upload media"| Cloudinary
    SystemEndpoints -->|"send email"| SMTP
    CashierEndpoints -->|"lookup tax code"| QuickMaster

    %% ===== STYLES =====
    classDef actor fill:#4A90D9,stroke:#2C5F8A,color:#fff,font-weight:bold
    classDef frontend fill:#67B168,stroke:#3D7A3E,color:#fff
    classDef backend fill:#F5A623,stroke:#C17D0E,color:#fff
    classDef infra fill:#F8E8A0,stroke:#D4B84A,color:#333
    classDef datastore fill:#DDA0DD,stroke:#9B59B6,color:#333
    classDef external fill:#FF6B6B,stroke:#C0392B,color:#fff
    classDef job fill:#87CEEB,stroke:#4682B4,color:#333

    class Cashier,KitchenStaff,OrderStaff,Manager,Customer actor
    class CashierModule,OrderModule,KitchenModule frontend
    class ErpEndpoints,CashierEndpoints,KitchenEndpoints,SystemEndpoints,WebhookEndpoints backend
    class Commands,Queries,DomainEvents backend
    class EFCore,Auth,Pricing,Versioning infra
    class PostgreSQL,Seq datastore
    class SePay,MInvoice,AzureOpenAI,Cloudinary,SMTP,QuickMaster external
    class OutboxProcessor,EInvoiceJob,ScheduleJobs,KitchenJobs,AiJobs,SwapJobs job
```

## Architecture Summary

### Layer Responsibilities

| Layer | Technology | Responsibility |
|---|---|---|
| **Frontend** | React 19 + Vite + Zustand + Tailwind | SPA with 3 role-based modules (Cashier, Order Staff, Kitchen KDS). Deployed on Cloudflare Pages. Communicates via REST + JWT. Real-time sync via version polling (no WebSocket). |
| **API** | ASP.NET Core 10 Minimal API | Convention-based endpoint discovery, permission-based authorization, Result\<T\> error handling. |
| **Application** | CQRS via MediatR | One file per use case (Command/Query + Response + Handler). FluentValidation. Domain events via Outbox pattern. |
| **Infrastructure** | EF Core + PostgreSQL | Persistence, external integrations, background jobs (Quartz.NET), auth (JWT + BCrypt). |
| **Domain** | Pure C# | Entities, Value Objects, Errors, Domain Events. Zero dependencies. |

### External Integrations

| Provider | Purpose | Direction |
|---|---|---|
| **SePay** | VietQR payment generation + webhook callback | Bidirectional |
| **MInvoice** | E-invoice publish, cancel, PDF, status check | Outbound API |
| **Azure OpenAI** | Chat completions, embeddings (RAG), function calling for AI assistant & lock suggestions | Outbound API |
| **Cloudinary** | Image/video upload and CDN delivery | Outbound API |
| **SMTP** | Email delivery (best-effort) | Outbound |
| **QuickMasterAPI** | Tax code lookup for e-invoice buyer info | Outbound API |

### Background Jobs (Quartz.NET — in-process)

| Job | Interval | Purpose |
|---|---|---|
| ProcessOutbox | 10s | Dispatch domain events from OutboxMessages table |
| EInvoicePublish | 15s | Process pending e-invoices |
| MarkLateOrderItems | 30s | Flag overdue kitchen orders |
| LockSuggestion | 60s | AI-driven ingredient lock analysis |
| AutoGenerateSchedule | 15min | Generate staff schedules from templates |
| AutoPublishSchedule | 15min | Auto-publish draft schedules |
| SwapMaintenance | hourly | Escalate stale swap requests |
| ExpireSwapsOnWorkDate | daily 00:00 | Expire swaps past work date |
| AutoUnlockAllItems | daily 00:00 | Reset kitchen item locks |

### Data Architecture

- **PostgreSQL 17** with **pgvector** extension for RAG embeddings
- **89 entity tables** across 12 domain areas
- **Outbox pattern** for reliable domain event delivery
- **Version-based polling** for cross-device synchronization (7 scopes: MENU, PRICING, FLOOR_PLAN, KITCHEN, ACCESS, CONFIG, SCHEDULE)
- **AuditLog** — single polymorphic table for all mutations
