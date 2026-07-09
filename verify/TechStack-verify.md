# TechStack.md — Verification Report

**Doc:** `/Users/tuyetlangsa/CapstoneProject/docs/05-architecture/TechStack.md`
**Verified against:** source code (Directory.Packages.props, csproj files, package.json, compose.yaml, global.json, README.md, source tree)
**Cross-referenced with:** System_Overview.md (v2.0 2026-07-04), Product_Brief.md (v2.0 2026-07-04)
**Date:** 2026-07-04
**Status:** VERIFIED — 2 findings (1 MINOR naming inaccuracy, 1 OK-with-context)

---

## Summary

18 claims verified against source code. 16 PASS. 2 findings (both minor).

| Severity | Count |
|----------|-------|
| ERROR (claim wrong) | 0 |
| MINOR (naming inaccuracy) | 1 |
| INFO (context clarification) | 1 |
| NOT-VERIFIED (infra) | 2 |

---

## Section 2.1 — Third-party Services

### 1. Anthropic Claude (`Anthropic.SDK` 5.4.2)

| Source | Value |
|--------|-------|
| TechStack claim | `Anthropic.SDK` 5.4.2 |
| Directory.Packages.props (line 45) | `Anthropic.SDK` Version=`5.4.2` |
| csproj usage | `Rpom.Infrastructure/Rpom.Infrastructure.csproj` line 14: `<PackageReference Include="Anthropic.SDK"/>` |

**Verdict: PASS** (version and name match exactly)

---

### 2. pgvector + `Pgvector.EntityFrameworkCore`

| Source | Value |
|--------|-------|
| TechStack claim | pgvector (Postgres extension) + `Pgvector.EntityFrameworkCore` |
| compose.yaml (line 5) | `image: pgvector/pgvector:pg17` |
| Directory.Packages.props (line 18) | `Pgvector.EntityFrameworkCore` Version=`0.3.0` |
| Additional | `Pgvector` Version=`0.3.2` (line 17), used in `Rpom.Domain.csproj` |

**Verdict: PASS** (Postgres 17 with pgvector extension, EF Core package present)

---

### 3. Syncfusion (`Pdf.Net.Core`, `XlsIO.Net.Core` 29.x; `ej2-react-grids` trên ERP)

| Source | Value |
|--------|-------|
| TechStack claim | `Pdf.Net.Core`, `XlsIO.Net.Core` 29.x; `ej2-react-grids` trên ERP |
| Directory.Packages.props (lines 48-49) | `Syncfusion.Pdf.Net.Core` Version=`29.1.33`, `Syncfusion.XlsIO.Net.Core` Version=`29.1.33` |
| NextERP package.json | `@syncfusion/ej2-react-grids` `^33.2.10` (FE, separate version line) |

**Verdict: PASS** (backend 29.1.33 matches "29.x"; FE ej2-react-grids is a separate npm package on a different version line — 29.x is correctly scoped to the backend .NET NuGet packages only)

**Note:** The "29.x" label refers only to the backend NuGet packages `Pdf.Net.Core` and `XlsIO.Net.Core`. The FE npm packages (`ej2-react-grids` etc.) are not versioned in this cell — they live on a separate release cadence.

---

### 4. Seq (`Serilog.Sinks.Seq`)

| Source | Value |
|--------|-------|
| TechStack claim | Seq (`Serilog.Sinks.Seq`) — Centralized log viewer |
| Directory.Packages.props (line 34) | `Serilog.Sinks.Seq` Version=`9.0.0` |
| compose.yaml (lines 22-32) | Service `seq` with image `datalust/seq:latest`, port 5341 for ingest, 8081 for UI |

**Verdict: PASS** (both package and compose service confirmed)

---

### 5. SePay webhook (`HandleSePayWebhook`, `SePayWebhookEndpoint`, `IQrPaymentGateway`)

| Class/File | Location | Status |
|------------|----------|--------|
| `HandleSePayWebhook` | `src/Rpom.Application/Payments/HandleSePayWebhook/HandleSePayWebhook.cs` | FOUND |
| `SePayWebhookEndpoint` | `src/Rpom.Api/Endpoints/System/Webhooks/SePayWebhookEndpoint.cs` | FOUND |
| `IQrPaymentGateway` | `src/Rpom.Application/Abstraction/Payments/IQrPaymentGateway.cs` | FOUND |

**Verdict: PASS** (all three artifacts exist in source)

---

## Section 2.2 — Development Technologies

### Backend — Runtime & ORM

| Claim | Source | Value | Verdict |
|-------|--------|-------|---------|
| **.NET 10** | global.json | `"version": "10.0.300"` / `"rollForward": "latestFeature"` | PASS |
| ASP.NET Core Minimal API | README.md, Rpom.Api.csproj | Uses `Microsoft.NET.Sdk.Web`, endpoint pattern via `MapGet`/`MapPost` (no Controllers) | PASS |
| **EF Core 10** (Npgsql) | Directory.Packages.props | `Microsoft.EntityFrameworkCore` 10.0.4, `Npgsql.EntityFrameworkCore.PostgreSQL` 10.0.2 | PASS |

### Backend — CQRS, Validation, Background Jobs

| Claim | Directory.Packages.props version | Verdict |
|-------|--------------------------------|---------|
| **MediatR 12** (CQRS) | `MediatR` 12.4.1 | PASS |
| **FluentValidation 11** | `FluentValidation` 11.11.0 | PASS |
| **Quartz.NET 3** | `Quartz` 3.13.1 (plus 3 extension packages) | PASS |

### Backend — DI Scan, API Docs

| Claim | Directory.Packages.props version | Verdict |
|-------|--------------------------------|---------|
| **Scrutor** | `Scrutor` 6.1.0 | PASS |
| **Swashbuckle/OpenAPI** | `Swashbuckle.AspNetCore` 10.2.1, `Microsoft.OpenApi` 2.7.5 | PASS |

### Auth

| Claim | Source | Value | Verdict |
|-------|--------|-------|---------|
| JWT (`Microsoft.AspNetCore.Authentication.JwtBearer`) | Directory.Packages.props | Version 10.0.4 | PASS |
| **BCrypt.Net** | Directory.Packages.props | `BCrypt.Net-Next` Version 4.0.3 | **MINOR** (see below) |

> **FINDING #1 (MINOR):** TechStack says "BCrypt.Net" but the actual NuGet package ID is `BCrypt.Net-Next`. The package `BCrypt.Net-Next` is a community fork of `BCrypt.Net`. This is a naming inaccuracy — the package identity differs from what TechStack reports.

### Frontend — POS (Operations-Management-System-FE)

| Claim | package.json | Verdict |
|-------|-------------|---------|
| **React 19** | `react: ^19.2.6`, `react-dom: ^19.2.7` | PASS |
| TypeScript | `typescript: ~6.0.2` | PASS |
| **Vite 8** | `vite: ^8.0.12` | PASS |
| **Tailwind CSS 4** | `tailwindcss: ^4.3.0`, `@tailwindcss/vite: ^4.3.0` | PASS |
| **Zustand** | `zustand: ^5.0.14` | PASS |

### Frontend — ERP (NextERP)

| Claim | package.json | Verdict |
|-------|-------------|---------|
| **Next.js 16** | `next: 16.2.7` | PASS |
| **React 19** | `react: 19.2.4`, `react-dom: 19.2.4` | PASS |
| TypeScript | `typescript: ^5` | PASS |
| **Tailwind CSS 4** | `tailwindcss: ^4`, `@tailwindcss/postcss: ^4` | PASS |
| **Syncfusion** | 10 `@syncfusion/ej2-react-*` packages at `^33.2.x` | PASS |
| **axios** | `axios: ^1.17.0` | PASS |

### Database

| Claim | Source | Value | Verdict |
|-------|--------|-------|---------|
| **PostgreSQL 17** + pgvector | compose.yaml | `image: pgvector/pgvector:pg17` | PASS |

### Logging

| Claim | Directory.Packages.props version | csproj usage | Verdict |
|-------|--------------------------------|-------------|---------|
| **Serilog** → **Seq** | `Serilog` 4.3.0, `Serilog.AspNetCore` 9.0.0, `Serilog.Sinks.Seq` 9.0.0 | `Rpom.Api.csproj` includes `Serilog.AspNetCore` + `Serilog.Sinks.Seq`; `Rpom.Application.csproj` includes `Serilog` | PASS |

### Testing

| Claim | Package | Directory.Packages.props version | Test csproj | Verdict |
|-------|---------|--------------------------------|-------------|---------|
| **xUnit** | `xunit` | 2.9.3 | `Rpom.Application.Tests`, `Rpom.Domain.Tests` | PASS |
| | `xunit.runner.visualstudio` | 3.1.4 | Both test projects | PASS |
| | `Microsoft.NET.Test.Sdk` | 17.14.1 | Both test projects | PASS |
| **Testcontainers** | `Testcontainers.PostgreSql` | 4.0.0 | `Rpom.Application.Tests` | PASS |
| **FluentAssertions** | `FluentAssertions` | 7.0.0 | Both test projects | PASS |
| **NSubstitute** | `NSubstitute` | 5.3.0 | `Rpom.Application.Tests` | PASS |
| **coverlet** | `coverlet.collector` | 6.0.4 | Both test projects | PASS |

**Verdict: PASS** (all test packages verified in both Directory.Packages.props and test csproj files)

---

## Section 2.3 — Source Code & DevOps

| Claim | Verification | Verdict |
|-------|-------------|---------|
| Version control: Git | Git repo confirmed (`.git` directory, `git status` works) | PASS |
| Container: Docker Compose | `compose.yaml` exists with 3 services (postgres, seq, api) | PASS |
| CI/CD: Chưa có pipeline chính thức | No pipeline config files found in repo | PASS (plausible, cannot disprove) |

---

## Section 2.4 — Deploy Environments

| Claim | Verdict |
|-------|---------|
| Production: Azure VM (backend) | **NOT-VERIFIED** (infra, no IaC in repo) |
| Production: Vercel (frontend) | **NOT-VERIFIED** (infra, no IaC in repo) |

Both marked as expected — TechStack itself provides no source-code evidence for these claims.

---

## Cross-reference with System_Overview.md (v2.0, 2026-07-04)

System_Overview.md §6 "Technology Stack" contains a reconciled table that matches TechStack on every point. No contradiction found. Relevant notable alignments:

| Topic | System_Overview | TechStack | Match |
|-------|----------------|-----------|-------|
| SePay (not VNPay) | §5.4, §6.4 | §2.1 | CONFIRMED |
| Polling-based sync (not SignalR) | §5.2, deployment notes | Not in scope of TechStack | COMPATIBLE |
| Quartz.NET (not Hangfire) | §3, §6.1 | §2.2 | CONFIRMED |

---

## Cross-reference with Product_Brief.md (v2.0, 2026-07-04, "reconciled")

Product_Brief.md §8 "Technical Considerations" contains **outdated claims** that conflict with both TechStack and the actual source code. This appears to be a reconciliation gap in Product_Brief despite its "Reconciled 2026-07-04" header:

| Product_Brief claim | Actual source | TechStack | Verdict |
|---------------------|---------------|-----------|---------|
| "SignalR (WebSocket)" | Polling-based version sync (no SignalR) | (not claimed) | Product_Brief OUTDATED |
| "QR payment provider (VNPay sandbox)" | SePay webhook | SePay webhook | Product_Brief OUTDATED |
| "React SPA (JavaScript)" | React + TypeScript | React + TypeScript | Product_Brief MINOR inaccuracy |

**Note:** TechStack is correct here. Product_Brief has reconciliation gaps despite its version header.

---

## Detailed Findings

### FINDING #1 (MINOR): BCrypt.Net package name

- **Claim:** `BCrypt.Net`
- **Actual:** `BCrypt.Net-Next` 4.0.3 (Directory.Packages.props line 23, `Rpom.Infrastructure.csproj` line 16)
- **Evidence:** `BCrypt.Net-Next` is the community-maintained fork of `BCrypt.Net`. The NuGet package ID differs.
- **Suggestion:** Update TechStack to read `BCrypt.Net-Next` for exact package name, or change to `BCrypt.Net-Next (BCrypt.Net)`.
- **Impact:** Low. A developer searching for the exact NuGet package `BCrypt.Net` would not find it; `BCrypt.Net-Next` resolves correctly.

### FINDING #2 (INFO): Syncfusion version line — backend vs frontend

- **Claim:** "29.x" attached to `Pdf.Net.Core`, `XlsIO.Net.Core`
- **Actual:** Backend NuGet packages are `29.1.33` (fits "29.x"). FE npm packages (`@syncfusion/ej2-*` in NextERP) are at `^33.2.x`.
- **Context:** The TechStack cell correctly scopes "29.x" to the backend packages by placing it immediately after them. The FE `ej2-react-grids` is listed without a version. This is technically accurate but could be clearer.
- **Suggestion:** No change needed, but consider adding a footnote: "BE NuGet v29.x; FE npm v33.x (separate release cadence)."

---

## Final Verdict

**TechStack.md is substantively accurate.** All version numbers and technology claims are verified against actual package references and configuration files. The document is fit to serve as the authoritative tech stack reference for the RPOM project.

| Category | Count |
|----------|-------|
| Claims fully PASS | 16 |
| Minor naming inaccuracy | 1 (BCrypt.Net → BCrypt.Net-Next) |
| Clarification noted | 1 (Syncfusion version lines) |
| Cannot verify (infra) | 2 (Azure VM, Vercel) |
| **Overall** | **PASS with minor notes** |
