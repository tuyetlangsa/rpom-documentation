# RPOM — Tech Stack

> Reconciled against source code 2026-07-03 (`Rpom-backend/Directory.Packages.props`, FE `package.json`). Source code is the truth.

## 2.1 Dịch vụ / thư viện bên thứ 3

| Dịch vụ | Mục đích |
|---------|----------|
| **Anthropic Claude** (`Anthropic.SDK` 5.4.2) | AI Operations Assistant — conversational AI, tool-using agent |
| **pgvector** (Postgres extension) + `Pgvector.EntityFrameworkCore` | Vector store cho RAG — index tài liệu business |
| **Syncfusion** (`Pdf.Net.Core`, `XlsIO.Net.Core` 29.x; `ej2-react-grids` trên ERP) | UI components (ERP Web) + export PDF/Excel |
| **Seq** (`Serilog.Sinks.Seq`) | Centralized log viewer |
| **SePay** webhook | QR payment gateway (`HandleSePayWebhook`, `SePayWebhookEndpoint`, `IQrPaymentGateway`) |

## 2.2 Công nghệ Development

| Lớp | Công nghệ chính |
|-----|----------------|
| Backend | **.NET 10** (ASP.NET Core Minimal API), **EF Core 10** (Npgsql), **MediatR 12** (CQRS), **FluentValidation 11**, **Quartz.NET 3** (background jobs + outbox), **Scrutor** (DI scan), **Swashbuckle/OpenAPI** (Swagger) |
| Auth | JWT (`Microsoft.AspNetCore.Authentication.JwtBearer`) + **BCrypt.Net** — permission-based, không dùng role-inheritance |
| Frontend — POS (Cashier/Order/Kitchen) | **React 19** + TypeScript + **Vite 8** + **Tailwind CSS 4** + **Zustand** |
| Frontend — ERP | **Next.js 16** + React 19 + TypeScript + Tailwind CSS 4 + **Syncfusion** + axios |
| Database | **PostgreSQL 17** + pgvector |
| Logging | **Serilog → Seq** |
| Testing | **xUnit** + **Testcontainers.PostgreSql** + FluentAssertions + NSubstitute + coverlet |

## 2.3 Quản lý Source Code & DevOps

| Mục | Chi tiết |
|-----|----------|
| Version control | Git (mỗi service là repo riêng: `Rpom-backend`, `Operations-Management-System-FE`, `NextERP`) |
| Container | Docker Compose (`compose.yaml`) — API + Postgres + Seq |
| CI/CD | Chưa có pipeline chính thức |

## 2.4 Môi trường Deploy

| Môi trường | Hạ tầng |
|-----------|---------|
| Production | Azure VM (backend), Vercel (frontend) |
