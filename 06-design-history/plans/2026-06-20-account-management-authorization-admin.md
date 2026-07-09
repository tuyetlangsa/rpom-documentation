# Account Management & Authorization Admin Implementation Plan

> **Status:** ✅ Implemented — feature present in source code (verified 2026-07-03). Dated design record; source code is the current truth.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the ERP admin screen (NextERP) and the backend APIs to manage staff accounts and grant Role-filtered navigation (Module/Page) + permission access, with a Save that overwrites the account's info + page grants + permission grants.

**Architecture:** Backend adds 10 CQRS use cases under `Rpom.Application/Access` + endpoints under `Rpom.Api/Endpoints/System/Access` (no new DB entity/migration — reuses `StaffAccount`/`Role`/`Permission`/`Module`/`Page` + the page-access triad). It mirrors the already-built `GetStaffPageAccess`/`SetStaffPageAccess`/`GetRolePageDefault`. Frontend adds one `WinStaffAccount` desktop window (Syncfusion Grid + TreeView + state-based tabs + Dialog), a typed `lib/api/access.ts`, and `types/api/access.ts`. The FE Save orchestrates three sequential calls (Option A).

**Tech Stack:** Backend — ASP.NET Core 10, EF Core + Postgres, MediatR (CQRS), FluentValidation, xUnit + FluentAssertions + NSubstitute + Testcontainers.PostgreSql. Frontend — Next.js 16, React 19, Syncfusion EJ2 React, axios, Tailwind.

**Spec:** `docs/superpowers/specs/2026-06-20-account-management-authorization-admin-design.md`

**Repos:** Backend = `~/CapstoneProject/Rpom-backend` (branch `feature/cashier-pricing`). Frontend = `~/CapstoneProject/NextERP`.

---

## File Structure

**Backend (`Rpom-backend`)**
- Modify `src/Rpom.Domain/Access/AccessErrors.cs` — add `UsernameDuplicate`, `RoleNotFound`, `UnknownPermissionCode`.
- Create `src/Rpom.Application/Access/RolePermissionDefaults.cs` — role → default permission codes.
- Create one folder+file per use case under `src/Rpom.Application/Access/<UseCase>/<UseCase>.cs`:
  `ListRoles`, `ListStaffAccounts`, `GetStaffAccount`, `CreateStaffAccount`, `UpdateStaffAccount`,
  `ResetPassword`, `GetStaffPermissions`, `SetStaffPermissions`, `GetRolePermissionDefault`.
- Create one endpoint per use case under `src/Rpom.Api/Endpoints/System/Access/<UseCase>Endpoint.cs`.
- Create `tests/Rpom.Application.Tests/Access/AccountManagementTests.cs` — one Testcontainer fixture, grows per task.

**Frontend (`NextERP`)**
- Create `types/api/access.ts` — request/response types.
- Create `lib/api/access.ts` — typed axios client for all endpoints.
- Create `components/windows/WinStaffAccount.tsx` — the window (main + detail dialog + tabs).
- Modify the window registry / start menu to register `WinStaffAccount` (follow existing `Win*` registration).

---

## PHASE A — BACKEND

All backend tasks run in `~/CapstoneProject/Rpom-backend`. Commit convention: author is the repo default; **never add a Co-Authored-By Claude line** (CLAUDE.md §19).

---

### Task 1: New errors + RolePermissionDefaults catalog

**Files:**
- Modify: `src/Rpom.Domain/Access/AccessErrors.cs`
- Create: `src/Rpom.Application/Access/RolePermissionDefaults.cs`

- [ ] **Step 1: Add the three errors**

In `src/Rpom.Domain/Access/AccessErrors.cs`, before the closing brace of the `AccessErrors` class, add:

```csharp

    public static readonly Error UsernameDuplicate = Error.Conflict(
        "Access.UsernameDuplicate",
        "Tên đăng nhập đã tồn tại.");

    public static readonly Error RoleNotFound = Error.NotFound(
        "Access.RoleNotFound",
        "Không tìm thấy vai trò.");

    public static readonly Error UnknownPermissionCode = Error.BadRequest(
        "Access.UnknownPermissionCode",
        "Mã quyền không hợp lệ.");
```

- [ ] **Step 2: Create `RolePermissionDefaults.cs`**

Mirror `RolePageDefaults.cs`. Uses `Permissions.*` and `Roles.*` consts (already exist).

```csharp
namespace Rpom.Application.Access;

/// <summary>
///     Default permission-code template per role. NOT a runtime gate — a convenience
///     applied via the "Apply role default" button on the permission tab. Owner is
///     omitted (bootstrap Owner gets everything); unknown roles get an empty default.
/// </summary>
public static class RolePermissionDefaults
{
    public static readonly IReadOnlyDictionary<string, IReadOnlyList<string>> ByRole =
        new Dictionary<string, IReadOnlyList<string>>
        {
            [Roles.Manager] = new[]
            {
                Permissions.MasterDataView, Permissions.MasterDataManage,
                Permissions.TicketOpen, Permissions.TicketViewDetail, Permissions.TicketTransfer,
                Permissions.TicketMerge, Permissions.TicketSplit, Permissions.TicketCancel,
                Permissions.TicketApplyDiscount, Permissions.TicketClose,
                Permissions.OrderAddItems, Permissions.OrderSendKitchen,
                Permissions.CashDrawerOpen, Permissions.CashDrawerClose,
                Permissions.PaymentCash, Permissions.PaymentQr, Permissions.PaymentCancelPending,
                Permissions.CashierFloorPlan, Permissions.CashierViewTicket, Permissions.CashierViewMenu,
                Permissions.ReportRevenue, Permissions.ReportShift, Permissions.ReportItemConsumption,
                Permissions.ReportExportExcel, Permissions.ConfigView, Permissions.NotificationView
            },
            [Roles.Cashier] = new[]
            {
                Permissions.CashDrawerOpen, Permissions.CashDrawerClose,
                Permissions.PaymentCash, Permissions.PaymentQr, Permissions.PaymentCancelPending,
                Permissions.TicketOpen, Permissions.TicketViewDetail, Permissions.CashierViewTicket,
                Permissions.TicketApplyDiscount, Permissions.TicketClose, Permissions.EInvoiceIssue,
                Permissions.OrderAddItems, Permissions.OrderSendKitchen,
                Permissions.CashierFloorPlan, Permissions.CashierViewMenu, Permissions.NotificationView
            },
            [Roles.OrderStaff] = new[]
            {
                Permissions.TicketOpen, Permissions.TicketViewDetail,
                Permissions.OrderAddItems, Permissions.OrderSendKitchen,
                Permissions.OrderItemCancelPending, Permissions.OrderItemMarkDone,
                Permissions.ReservationCreate, Permissions.ReservationCancel,
                Permissions.NotificationView
            },
            [Roles.KitchenStaff] = new[]
            {
                Permissions.KdsView, Permissions.OrderItemStartCooking, Permissions.OrderItemMarkReady,
                Permissions.OrderItemProcessReturn, Permissions.ItemToggleAvailability
            }
        };

    /// <summary>Default permission codes for a role, or empty if the role has no template.</summary>
    public static IReadOnlyList<string> ForRole(string roleCode) =>
        ByRole.TryGetValue(roleCode, out IReadOnlyList<string>? perms)
            ? perms
            : Array.Empty<string>();
}
```

- [ ] **Step 3: Build**

Run: `dotnet build src/Rpom.Application/Rpom.Application.csproj`
Expected: Build succeeded, 0 errors.

- [ ] **Step 4: Commit**

```bash
git add src/Rpom.Domain/Access/AccessErrors.cs src/Rpom.Application/Access/RolePermissionDefaults.cs
git commit -m "feat(access): add account/role errors + RolePermissionDefaults catalog"
```

---

### Task 2: `ListRoles` query + endpoint + test harness

**Files:**
- Create: `src/Rpom.Application/Access/ListRoles/ListRoles.cs`
- Create: `src/Rpom.Api/Endpoints/System/Access/ListRolesEndpoint.cs`
- Create: `tests/Rpom.Application.Tests/Access/AccountManagementTests.cs`

- [ ] **Step 1: Create the test fixture + failing test**

Mirror `tests/Rpom.Application.Tests/Access/PageAccessTests.cs` for the Testcontainer setup. This file grows across Tasks 2–9; only `ListRoles` is referenced now.

```csharp
using FluentAssertions;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Migrations;
using NSubstitute;
using Rpom.Application.Abstraction.Authentication;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.User;
using Rpom.Application.Abstraction.Versioning;
using Rpom.Application.Access;
using Rpom.Application.Access.ListRoles;
using Rpom.Domain.Access;
using Rpom.Infrastructure.Database;
using Testcontainers.PostgreSql;

namespace Rpom.Application.Tests.Access;

public sealed class AccountManagementTests : IAsyncLifetime
{
    private readonly PostgreSqlContainer _db =
        new PostgreSqlBuilder().WithImage("pgvector/pgvector:pg17").Build();
    private ApplicationDbContext _ctx = null!;
    private int _cashierRoleId;
    private int _ownerStaffId;
    private int _cashierStaffId;

    public async Task InitializeAsync()
    {
        await _db.StartAsync();
        var options = new DbContextOptionsBuilder<ApplicationDbContext>()
            .UseNpgsql(
                _db.GetConnectionString(),
                o => o.MigrationsHistoryTable(HistoryRepository.DefaultTableName, Schemas.Default).UseVector())
            .UseSnakeCaseNamingConvention()
            .Options;
        _ctx = new ApplicationDbContext(options);
        await _ctx.Database.MigrateAsync();

        DateTime now = DateTime.UtcNow;
        var ownerRole = new Role { Code = Roles.Owner, Name = "Owner", IsSystemRole = true, IsActive = true, CreatedAt = now, UpdatedAt = now };
        var cashierRole = new Role { Code = Roles.Cashier, Name = "Cashier", IsSystemRole = true, IsActive = true, CreatedAt = now, UpdatedAt = now };

        var owner = new StaffAccount { Username = "owner", PasswordHash = "x", FullName = "Owner", Role = ownerRole, IsActive = true, IsLocked = false, CreatedAt = now, UpdatedAt = now };
        var cashier = new StaffAccount { Username = "cashier01", PasswordHash = "x", FullName = "Nguyen Van A", Phone = "0901", Role = cashierRole, IsActive = true, IsLocked = false, CreatedAt = now, UpdatedAt = now };

        // A permission + group so permission tests later have catalog rows.
        var grp = new PermissionGroup { Code = "pos", Name = "POS", DisplayOrder = 1 };
        var permOpen = new Permission { Code = Permissions.TicketOpen, Name = "Open ticket", PermissionGroup = grp, DisplayOrder = 1 };
        var permClose = new Permission { Code = Permissions.TicketClose, Name = "Close ticket", PermissionGroup = grp, DisplayOrder = 2 };

        _ctx.AddRange(ownerRole, cashierRole, owner, cashier, grp, permOpen, permClose);
        await _ctx.SaveChangesAsync();

        _cashierRoleId = cashierRole.Id;
        _ownerStaffId = owner.Id;
        _cashierStaffId = cashier.Id;
    }

    public async Task DisposeAsync()
    {
        await _ctx.DisposeAsync();
        await _db.DisposeAsync();
    }

    [Fact]
    public async Task ListRoles_ReturnsRolesWithAccountCounts()
    {
        var handler = new ListRoles.Handler(_ctx);

        var result = await handler.Handle(new ListRoles.Query(), CancellationToken.None);

        result.IsSuccess.Should().BeTrue();
        result.Value.Roles.Should().HaveCount(2);
        result.Value.Roles.Single(r => r.Code == Roles.Cashier).AccountCount.Should().Be(1);
        result.Value.Roles.Single(r => r.Code == Roles.Owner).AccountCount.Should().Be(1);
    }

    // ---- shared test helpers (used by later tasks) ----

    private ICurrentStaff Staff() => Staff(_ownerStaffId);

    private static ICurrentStaff Staff(int id)
    {
        var s = Substitute.For<ICurrentStaff>();
        s.StaffAccountId.Returns(id);
        return s;
    }

    private static IDateTimeProvider Clock()
    {
        var c = Substitute.For<IDateTimeProvider>();
        c.UtcNow.Returns(_ => DateTime.UtcNow);
        return c;
    }

    private static IVersionService Version()
    {
        var v = Substitute.For<IVersionService>();
        v.BumpAsync(Arg.Any<string>(), Arg.Any<string>(), Arg.Any<CancellationToken>())
            .Returns(Task.CompletedTask);
        return v;
    }

    private static IPasswordHasher Hasher()
    {
        var h = Substitute.For<IPasswordHasher>();
        h.Hash(Arg.Any<string>()).Returns(ci => "HASH:" + ci.Arg<string>());
        return h;
    }
}
```

> Note: `Staff()`, `Clock()`, `Version()`, `Hasher()` are used by later tasks; unused private methods only warn, they don't fail the build.

- [ ] **Step 2: Run the test — expect compile failure (handler missing)**

Run: `dotnet build tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj`
Expected: FAIL — `ListRoles` not found.

- [ ] **Step 3: Create `ListRoles.cs`**

```csharp
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Domain.Common;

namespace Rpom.Application.Access.ListRoles;

public static class ListRoles
{
    public sealed record Query : IQuery<Response>;

    public sealed record Response(IReadOnlyList<RoleRow> Roles);

    public sealed record RoleRow(int Id, string Code, string Name, bool IsSystemRole, int AccountCount);

    internal sealed class Handler(IDbContext db) : IQueryHandler<Query, Response>
    {
        public async Task<Result<Response>> Handle(Query request, CancellationToken ct)
        {
            var rows = await db.Roles
                .Where(r => r.IsActive)
                .OrderBy(r => r.Name)
                .Select(r => new RoleRow(
                    r.Id,
                    r.Code,
                    r.Name,
                    r.IsSystemRole,
                    db.StaffAccounts.Count(s => s.RoleId == r.Id)))
                .ToListAsync(ct);

            return Result.Success(new Response(rows));
        }
    }
}
```

- [ ] **Step 4: Create `ListRolesEndpoint.cs`**

```csharp
using MediatR;
using Rpom.Api.Results;
using Rpom.Application.Access;
using Rpom.Application.Access.ListRoles;
using Rpom.Domain.Common;

namespace Rpom.Api.Endpoints.System.Access;

internal sealed class ListRolesEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapGet("api/access/roles", async (ISender sender, CancellationToken ct) =>
            {
                Result<ListRoles.Response> result = await sender.Send(new ListRoles.Query(), ct);
                return result.MatchOk();
            })
            .RequireAuthorization(Permissions.StaffAccountManage)
            .WithTags("Access")
            .WithName("ListRoles")
            .Produces<ApiResult<ListRoles.Response>>()
            .WithSummary("List active roles with account counts (left tree + role selector).");
    }
}
```

- [ ] **Step 5: Run the test**

Run: `dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj --filter "FullyQualifiedName~AccountManagementTests.ListRoles"`
Expected: PASS.

- [ ] **Step 6: Commit**

```bash
git add src/Rpom.Application/Access/ListRoles/ src/Rpom.Api/Endpoints/System/Access/ListRolesEndpoint.cs tests/Rpom.Application.Tests/Access/AccountManagementTests.cs
git commit -m "feat(access): ListRoles query + endpoint"
```

---

### Task 3: `ListStaffAccounts` (paged, role filter + search)

**Files:**
- Create: `src/Rpom.Application/Access/ListStaffAccounts/ListStaffAccounts.cs`
- Create: `src/Rpom.Api/Endpoints/System/Access/ListStaffAccountsEndpoint.cs`
- Test: append to `AccountManagementTests.cs`

- [ ] **Step 1: Append failing tests + using**

Add to the top usings of `AccountManagementTests.cs`:
```csharp
using Rpom.Application.Access.ListStaffAccounts;
```
Add inside the class (after the ListRoles test):

```csharp
    [Fact]
    public async Task ListStaffAccounts_FilterByRole_ReturnsOnlyThatRole()
    {
        var handler = new ListStaffAccounts.Handler(_ctx);

        var result = await handler.Handle(
            new ListStaffAccounts.Query(_cashierRoleId, null, 1, 50), CancellationToken.None);

        result.IsSuccess.Should().BeTrue();
        result.Value.Items.Should().ContainSingle()
            .Which.Username.Should().Be("cashier01");
        result.Value.TotalCount.Should().Be(1);
    }

    [Fact]
    public async Task ListStaffAccounts_Search_MatchesUsernameOrFullName()
    {
        var handler = new ListStaffAccounts.Handler(_ctx);

        var result = await handler.Handle(
            new ListStaffAccounts.Query(null, "nguyen", 1, 50), CancellationToken.None);

        result.IsSuccess.Should().BeTrue();
        result.Value.Items.Should().ContainSingle()
            .Which.Username.Should().Be("cashier01");
    }

    [Fact]
    public async Task ListStaffAccounts_NoFilter_ReturnsAll()
    {
        var handler = new ListStaffAccounts.Handler(_ctx);

        var result = await handler.Handle(
            new ListStaffAccounts.Query(null, null, 1, 50), CancellationToken.None);

        result.Value.TotalCount.Should().Be(2);
    }
```

- [ ] **Step 2: Run — expect compile failure**

Run: `dotnet build tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj`
Expected: FAIL — `ListStaffAccounts` not found.

- [ ] **Step 3: Create `ListStaffAccounts.cs`**

```csharp
using FluentValidation;
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Domain.Common;

namespace Rpom.Application.Access.ListStaffAccounts;

public static class ListStaffAccounts
{
    public sealed record Query(
        int? RoleId,
        string? Search,
        int PageNumber,
        int PageSize) : IQuery<Page<Row>>;

    public sealed record Row(
        int Id,
        string Username,
        string FullName,
        string? Phone,
        string RoleCode,
        string RoleName,
        bool IsActive,
        bool IsLocked);

    internal sealed class Validator : AbstractValidator<Query>
    {
        public Validator()
        {
            RuleFor(x => x.PageNumber).GreaterThanOrEqualTo(1);
            RuleFor(x => x.PageSize).InclusiveBetween(1, 500);
        }
    }

    internal sealed class Handler(IDbContext db) : IQueryHandler<Query, Page<Row>>
    {
        public async Task<Result<Page<Row>>> Handle(Query request, CancellationToken ct)
        {
            IQueryable<Domain.Access.StaffAccount> q = db.StaffAccounts.AsQueryable();

            if (request.RoleId.HasValue)
            {
                q = q.Where(x => x.RoleId == request.RoleId.Value);
            }

            if (!string.IsNullOrWhiteSpace(request.Search))
            {
                string s = request.Search.Trim().ToLower();
                q = q.Where(x => x.Username.ToLower().Contains(s) || x.FullName.ToLower().Contains(s));
            }

            int total = await q.CountAsync(ct);

            List<Row> rows = await q
                .OrderBy(x => x.Username)
                .Skip((request.PageNumber - 1) * request.PageSize)
                .Take(request.PageSize)
                .Select(x => new Row(
                    x.Id, x.Username, x.FullName, x.Phone,
                    x.Role.Code, x.Role.Name, x.IsActive, x.IsLocked))
                .ToListAsync(ct);

            return Result.Success(new Page<Row>(rows, total, request.PageNumber, request.PageSize));
        }
    }
}
```

- [ ] **Step 4: Create `ListStaffAccountsEndpoint.cs`**

```csharp
using MediatR;
using Rpom.Api.Results;
using Rpom.Application.Access;
using Rpom.Application.Access.ListStaffAccounts;
using Rpom.Domain.Common;

namespace Rpom.Api.Endpoints.System.Access;

internal sealed class ListStaffAccountsEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapGet("api/access/staff-accounts",
                async (int? roleId, string? search, int? pageNumber, int? pageSize,
                    ISender sender, CancellationToken ct) =>
                {
                    Result<Page<ListStaffAccounts.Row>> result = await sender.Send(
                        new ListStaffAccounts.Query(roleId, search, pageNumber ?? 1, pageSize ?? 50), ct);
                    return result.MatchOk();
                })
            .RequireAuthorization(Permissions.StaffAccountManage)
            .WithTags("Access")
            .WithName("ListStaffAccounts")
            .Produces<ApiResult<Page<ListStaffAccounts.Row>>>()
            .WithSummary("List staff accounts (paged) filtered by role + search.");
    }
}
```

- [ ] **Step 5: Run the tests**

Run: `dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj --filter "FullyQualifiedName~AccountManagementTests.ListStaffAccounts"`
Expected: PASS (3 tests).

- [ ] **Step 6: Commit**

```bash
git add src/Rpom.Application/Access/ListStaffAccounts/ src/Rpom.Api/Endpoints/System/Access/ListStaffAccountsEndpoint.cs tests/Rpom.Application.Tests/Access/AccountManagementTests.cs
git commit -m "feat(access): ListStaffAccounts paged query + endpoint"
```

---

### Task 4: `GetStaffAccount` (detail)

**Files:**
- Create: `src/Rpom.Application/Access/GetStaffAccount/GetStaffAccount.cs`
- Create: `src/Rpom.Api/Endpoints/System/Access/GetStaffAccountEndpoint.cs`
- Test: append to `AccountManagementTests.cs`

- [ ] **Step 1: Append failing tests + using**

Add using: `using Rpom.Application.Access.GetStaffAccount;`
Add tests:

```csharp
    [Fact]
    public async Task GetStaffAccount_ReturnsDetail()
    {
        var handler = new GetStaffAccount.Handler(_ctx);

        var result = await handler.Handle(
            new GetStaffAccount.Query(_cashierStaffId), CancellationToken.None);

        result.IsSuccess.Should().BeTrue();
        result.Value.Username.Should().Be("cashier01");
        result.Value.RoleCode.Should().Be(Roles.Cashier);
    }

    [Fact]
    public async Task GetStaffAccount_UnknownId_NotFound()
    {
        var handler = new GetStaffAccount.Handler(_ctx);

        var result = await handler.Handle(
            new GetStaffAccount.Query(999999), CancellationToken.None);

        result.IsFailure.Should().BeTrue();
        result.Error.Code.Should().Be("Access.StaffNotFound");
    }
```

- [ ] **Step 2: Run — expect compile failure**

Run: `dotnet build tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj`
Expected: FAIL — `GetStaffAccount` not found.

- [ ] **Step 3: Create `GetStaffAccount.cs`**

```csharp
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Domain.Access;
using Rpom.Domain.Common;

namespace Rpom.Application.Access.GetStaffAccount;

public static class GetStaffAccount
{
    public sealed record Query(int Id) : IQuery<Response>;

    public sealed record Response(
        int Id,
        string Username,
        string FullName,
        string? Phone,
        string? Email,
        int RoleId,
        string RoleCode,
        string RoleName,
        bool IsActive,
        bool IsLocked,
        DateTime? LastLoginAt,
        DateTime CreatedAt,
        DateTime UpdatedAt);

    internal sealed class Handler(IDbContext db) : IQueryHandler<Query, Response>
    {
        public async Task<Result<Response>> Handle(Query request, CancellationToken ct)
        {
            Response? row = await db.StaffAccounts
                .Where(x => x.Id == request.Id)
                .Select(x => new Response(
                    x.Id, x.Username, x.FullName, x.Phone, x.Email,
                    x.RoleId, x.Role.Code, x.Role.Name,
                    x.IsActive, x.IsLocked, x.LastLoginAt, x.CreatedAt, x.UpdatedAt))
                .FirstOrDefaultAsync(ct);

            return row is null
                ? Result.Failure<Response>(AccessErrors.StaffNotFound)
                : Result.Success(row);
        }
    }
}
```

- [ ] **Step 4: Create `GetStaffAccountEndpoint.cs`**

```csharp
using MediatR;
using Rpom.Api.Results;
using Rpom.Application.Access;
using Rpom.Application.Access.GetStaffAccount;
using Rpom.Domain.Common;

namespace Rpom.Api.Endpoints.System.Access;

internal sealed class GetStaffAccountEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapGet("api/access/staff-accounts/{id:int}",
                async (int id, ISender sender, CancellationToken ct) =>
                {
                    Result<GetStaffAccount.Response> result =
                        await sender.Send(new GetStaffAccount.Query(id), ct);
                    return result.MatchOk();
                })
            .RequireAuthorization(Permissions.StaffAccountManage)
            .WithTags("Access")
            .WithName("GetStaffAccount")
            .Produces<ApiResult<GetStaffAccount.Response>>()
            .ProducesProblem(StatusCodes.Status404NotFound)
            .WithSummary("Get one staff account detail.");
    }
}
```

> Route `GET api/access/staff-accounts/{id:int}` does not collide with `GET api/access/staff-accounts` (list) — the int constraint disambiguates. It also does not collide with the page-access GET `api/access/staff-accounts/{id:int}/page-access` (different sub-path).

- [ ] **Step 5: Run the tests**

Run: `dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj --filter "FullyQualifiedName~AccountManagementTests.GetStaffAccount"`
Expected: PASS (2 tests).

- [ ] **Step 6: Commit**

```bash
git add src/Rpom.Application/Access/GetStaffAccount/ src/Rpom.Api/Endpoints/System/Access/GetStaffAccountEndpoint.cs tests/Rpom.Application.Tests/Access/AccountManagementTests.cs
git commit -m "feat(access): GetStaffAccount query + endpoint"
```

---

### Task 5: `CreateStaffAccount`

**Files:**
- Create: `src/Rpom.Application/Access/CreateStaffAccount/CreateStaffAccount.cs`
- Create: `src/Rpom.Api/Endpoints/System/Access/CreateStaffAccountEndpoint.cs`
- Test: append to `AccountManagementTests.cs`

- [ ] **Step 1: Append failing tests + using**

Add using: `using Rpom.Application.Access.CreateStaffAccount;`
Add tests:

```csharp
    [Fact]
    public async Task CreateStaffAccount_Succeeds_HashesPassword()
    {
        var handler = new CreateStaffAccount.Handler(_ctx, Staff(), Clock(), Version(), Hasher());

        var result = await handler.Handle(
            new CreateStaffAccount.Command("newuser", "secret1", "New User", "0911", "n@x.vn", _cashierRoleId),
            CancellationToken.None);

        result.IsSuccess.Should().BeTrue();
        var created = await _ctx.StaffAccounts.FirstAsync(x => x.Username == "newuser");
        created.PasswordHash.Should().Be("HASH:secret1");
        created.RoleId.Should().Be(_cashierRoleId);
        created.IsActive.Should().BeTrue();
    }

    [Fact]
    public async Task CreateStaffAccount_DuplicateUsername_Fails()
    {
        var handler = new CreateStaffAccount.Handler(_ctx, Staff(), Clock(), Version(), Hasher());

        var result = await handler.Handle(
            new CreateStaffAccount.Command("cashier01", "secret1", "Dup", null, null, _cashierRoleId),
            CancellationToken.None);

        result.IsFailure.Should().BeTrue();
        result.Error.Code.Should().Be("Access.UsernameDuplicate");
    }

    [Fact]
    public async Task CreateStaffAccount_UnknownRole_Fails()
    {
        var handler = new CreateStaffAccount.Handler(_ctx, Staff(), Clock(), Version(), Hasher());

        var result = await handler.Handle(
            new CreateStaffAccount.Command("u2", "secret1", "U2", null, null, 999999),
            CancellationToken.None);

        result.IsFailure.Should().BeTrue();
        result.Error.Code.Should().Be("Access.RoleNotFound");
    }
```

- [ ] **Step 2: Run — expect compile failure**

Run: `dotnet build tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj`
Expected: FAIL — `CreateStaffAccount` not found.

- [ ] **Step 3: Create `CreateStaffAccount.cs`**

```csharp
using FluentValidation;
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Authentication;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Application.Abstraction.User;
using Rpom.Application.Abstraction.Versioning;
using Rpom.Domain.Access;
using Rpom.Domain.Audit;
using Rpom.Domain.Common;

namespace Rpom.Application.Access.CreateStaffAccount;

public static class CreateStaffAccount
{
    public sealed record Command(
        string Username,
        string Password,
        string FullName,
        string? Phone,
        string? Email,
        int RoleId) : ICommand<Response>;

    public sealed record Response(int Id, string Username, string FullName, int RoleId);

    internal sealed class Validator : AbstractValidator<Command>
    {
        public Validator()
        {
            RuleFor(x => x.Username).NotEmpty().MaximumLength(100);
            RuleFor(x => x.Password).NotEmpty().MinimumLength(6);
            RuleFor(x => x.FullName).NotEmpty().MaximumLength(200);
            RuleFor(x => x.Phone).MaximumLength(20);
            RuleFor(x => x.Email).MaximumLength(200);
            RuleFor(x => x.RoleId).GreaterThan(0);
        }
    }

    internal sealed class Handler(
        IDbContext db,
        ICurrentStaff currentStaff,
        IDateTimeProvider clock,
        IVersionService versionService,
        IPasswordHasher passwordHasher) : ICommandHandler<Command, Response>
    {
        public async Task<Result<Response>> Handle(Command request, CancellationToken ct)
        {
            string username = request.Username.Trim();
            string usernameLower = username.ToLower();
            bool dup = await db.StaffAccounts.AnyAsync(x => x.Username.ToLower() == usernameLower, ct);
            if (dup)
            {
                return Result.Failure<Response>(AccessErrors.UsernameDuplicate);
            }

            bool roleExists = await db.Roles.AnyAsync(r => r.Id == request.RoleId, ct);
            if (!roleExists)
            {
                return Result.Failure<Response>(AccessErrors.RoleNotFound);
            }

            DateTime now = clock.UtcNow;
            var entity = new StaffAccount
            {
                Username = username,
                PasswordHash = passwordHasher.Hash(request.Password),
                FullName = request.FullName.Trim(),
                Phone = string.IsNullOrWhiteSpace(request.Phone) ? null : request.Phone.Trim(),
                Email = string.IsNullOrWhiteSpace(request.Email) ? null : request.Email.Trim(),
                RoleId = request.RoleId,
                IsActive = true,
                IsLocked = false,
                CreatedAt = now,
                UpdatedAt = now
            };
            db.StaffAccounts.Add(entity);
            await db.SaveChangesAsync(ct); // first save → entity.Id assigned

            // AuditLog is append-only (INSERT only) — so insert it AFTER we know entity.Id,
            // never UPDATE a prior row. Both saves run inside the handler's transaction
            // (TransactionPipelineBehavior), so this stays atomic — same pattern as AccessSeeder.
            StaffAccount actor = await db.StaffAccounts.FirstAsync(x => x.Id == currentStaff.StaffAccountId, ct);
            db.AuditLogs.Add(new AuditLog
            {
                EntityType = nameof(StaffAccount),
                EntityId = entity.Id,
                Action = "CREATE",
                ActorStaffAccountId = actor.Id,
                ActorFullName = actor.FullName,
                Timestamp = now,
                Summary = $"Staff account created: {username}"
            });
            await db.SaveChangesAsync(ct);

            await versionService.BumpAsync(VersionScopes.Access, $"StaffAccount.Create(id={entity.Id})", ct);

            return Result.Success(new Response(entity.Id, entity.Username, entity.FullName, entity.RoleId));
        }
    }
}
```

> The two-step AuditLog EntityId backfill avoids guessing the identity before `SaveChangesAsync`. It runs in the same handler/transaction (TransactionPipelineBehavior wraps the whole handler), so it's atomic.

- [ ] **Step 4: Create `CreateStaffAccountEndpoint.cs`**

```csharp
using MediatR;
using Microsoft.AspNetCore.Mvc;
using Rpom.Api.Results;
using Rpom.Application.Access;
using Rpom.Application.Access.CreateStaffAccount;
using Rpom.Domain.Common;

namespace Rpom.Api.Endpoints.System.Access;

internal sealed class CreateStaffAccountEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapPost("api/access/staff-accounts",
                async ([FromBody] Request request, ISender sender, CancellationToken ct) =>
                {
                    Result<CreateStaffAccount.Response> result = await sender.Send(
                        new CreateStaffAccount.Command(
                            request.Username, request.Password, request.FullName,
                            request.Phone, request.Email, request.RoleId), ct);
                    return result.MatchOk();
                })
            .RequireAuthorization(Permissions.StaffAccountManage)
            .WithTags("Access")
            .WithName("CreateStaffAccount")
            .Produces<ApiResult<CreateStaffAccount.Response>>()
            .ProducesProblem(StatusCodes.Status400BadRequest)
            .ProducesProblem(StatusCodes.Status409Conflict)
            .WithSummary("Create a staff account (password BCrypt-hashed).");
    }

    internal sealed record Request(
        string Username, string Password, string FullName, string? Phone, string? Email, int RoleId);
}
```

- [ ] **Step 5: Run the tests**

Run: `dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj --filter "FullyQualifiedName~AccountManagementTests.CreateStaffAccount"`
Expected: PASS (3 tests).

- [ ] **Step 6: Commit**

```bash
git add src/Rpom.Application/Access/CreateStaffAccount/ src/Rpom.Api/Endpoints/System/Access/CreateStaffAccountEndpoint.cs tests/Rpom.Application.Tests/Access/AccountManagementTests.cs
git commit -m "feat(access): CreateStaffAccount command + endpoint"
```

---

### Task 6: `UpdateStaffAccount`

**Files:**
- Create: `src/Rpom.Application/Access/UpdateStaffAccount/UpdateStaffAccount.cs`
- Create: `src/Rpom.Api/Endpoints/System/Access/UpdateStaffAccountEndpoint.cs`
- Test: append to `AccountManagementTests.cs`

- [ ] **Step 1: Append failing tests + using**

Add using: `using Rpom.Application.Access.UpdateStaffAccount;`
Add tests:

```csharp
    [Fact]
    public async Task UpdateStaffAccount_UpdatesFieldsAndRole()
    {
        var handler = new UpdateStaffAccount.Handler(_ctx, Staff(), Clock(), Version());

        var result = await handler.Handle(
            new UpdateStaffAccount.Command(_cashierStaffId, "Nguyen Van A2", "0999", "a2@x.vn", _cashierRoleId, true, true),
            CancellationToken.None);

        result.IsSuccess.Should().BeTrue();
        var reloaded = await _ctx.StaffAccounts.FirstAsync(x => x.Id == _cashierStaffId);
        reloaded.FullName.Should().Be("Nguyen Van A2");
        reloaded.IsLocked.Should().BeTrue();
    }

    [Fact]
    public async Task UpdateStaffAccount_UnknownId_NotFound()
    {
        var handler = new UpdateStaffAccount.Handler(_ctx, Staff(), Clock(), Version());

        var result = await handler.Handle(
            new UpdateStaffAccount.Command(999999, "X", null, null, _cashierRoleId, true, false),
            CancellationToken.None);

        result.IsFailure.Should().BeTrue();
        result.Error.Code.Should().Be("Access.StaffNotFound");
    }

    [Fact]
    public async Task UpdateStaffAccount_UnknownRole_Fails()
    {
        var handler = new UpdateStaffAccount.Handler(_ctx, Staff(), Clock(), Version());

        var result = await handler.Handle(
            new UpdateStaffAccount.Command(_cashierStaffId, "X", null, null, 999999, true, false),
            CancellationToken.None);

        result.IsFailure.Should().BeTrue();
        result.Error.Code.Should().Be("Access.RoleNotFound");
    }
```

- [ ] **Step 2: Run — expect compile failure**

Run: `dotnet build tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj`
Expected: FAIL — `UpdateStaffAccount` not found.

- [ ] **Step 3: Create `UpdateStaffAccount.cs`**

```csharp
using FluentValidation;
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Application.Abstraction.User;
using Rpom.Application.Abstraction.Versioning;
using Rpom.Domain.Access;
using Rpom.Domain.Audit;
using Rpom.Domain.Common;

namespace Rpom.Application.Access.UpdateStaffAccount;

public static class UpdateStaffAccount
{
    public sealed record Command(
        int Id,
        string FullName,
        string? Phone,
        string? Email,
        int RoleId,
        bool IsActive,
        bool IsLocked) : ICommand<Response>;

    public sealed record Response(
        int Id, string Username, string FullName, string? Phone, string? Email,
        int RoleId, string RoleCode, string RoleName, bool IsActive, bool IsLocked,
        DateTime? LastLoginAt, DateTime CreatedAt, DateTime UpdatedAt);

    internal sealed class Validator : AbstractValidator<Command>
    {
        public Validator()
        {
            RuleFor(x => x.Id).GreaterThan(0);
            RuleFor(x => x.FullName).NotEmpty().MaximumLength(200);
            RuleFor(x => x.Phone).MaximumLength(20);
            RuleFor(x => x.Email).MaximumLength(200);
            RuleFor(x => x.RoleId).GreaterThan(0);
        }
    }

    internal sealed class Handler(
        IDbContext db,
        ICurrentStaff currentStaff,
        IDateTimeProvider clock,
        IVersionService versionService) : ICommandHandler<Command, Response>
    {
        public async Task<Result<Response>> Handle(Command request, CancellationToken ct)
        {
            StaffAccount? entity = await db.StaffAccounts
                .Include(x => x.Role)
                .FirstOrDefaultAsync(x => x.Id == request.Id, ct);
            if (entity is null)
            {
                return Result.Failure<Response>(AccessErrors.StaffNotFound);
            }

            if (entity.RoleId != request.RoleId)
            {
                bool roleExists = await db.Roles.AnyAsync(r => r.Id == request.RoleId, ct);
                if (!roleExists)
                {
                    return Result.Failure<Response>(AccessErrors.RoleNotFound);
                }
            }

            DateTime now = clock.UtcNow;
            entity.FullName = request.FullName.Trim();
            entity.Phone = string.IsNullOrWhiteSpace(request.Phone) ? null : request.Phone.Trim();
            entity.Email = string.IsNullOrWhiteSpace(request.Email) ? null : request.Email.Trim();
            entity.RoleId = request.RoleId;
            entity.IsActive = request.IsActive;
            entity.IsLocked = request.IsLocked;
            entity.UpdatedAt = now;

            StaffAccount actor = await db.StaffAccounts.FirstAsync(x => x.Id == currentStaff.StaffAccountId, ct);
            db.AuditLogs.Add(new AuditLog
            {
                EntityType = nameof(StaffAccount),
                EntityId = entity.Id,
                Action = "UPDATE",
                ActorStaffAccountId = actor.Id,
                ActorFullName = actor.FullName,
                Timestamp = now,
                Summary = $"Staff account updated: {entity.Username}"
            });

            await db.SaveChangesAsync(ct);
            await versionService.BumpAsync(VersionScopes.Access, $"StaffAccount.Update(id={entity.Id})", ct);

            Role role = await db.Roles.FirstAsync(r => r.Id == entity.RoleId, ct);
            return Result.Success(new Response(
                entity.Id, entity.Username, entity.FullName, entity.Phone, entity.Email,
                entity.RoleId, role.Code, role.Name, entity.IsActive, entity.IsLocked,
                entity.LastLoginAt, entity.CreatedAt, entity.UpdatedAt));
        }
    }
}
```

- [ ] **Step 4: Create `UpdateStaffAccountEndpoint.cs`**

```csharp
using MediatR;
using Microsoft.AspNetCore.Mvc;
using Rpom.Api.Results;
using Rpom.Application.Access;
using Rpom.Application.Access.UpdateStaffAccount;
using Rpom.Domain.Common;

namespace Rpom.Api.Endpoints.System.Access;

internal sealed class UpdateStaffAccountEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapPut("api/access/staff-accounts/{id:int}",
                async (int id, [FromBody] Request request, ISender sender, CancellationToken ct) =>
                {
                    Result<UpdateStaffAccount.Response> result = await sender.Send(
                        new UpdateStaffAccount.Command(
                            id, request.FullName, request.Phone, request.Email,
                            request.RoleId, request.IsActive, request.IsLocked), ct);
                    return result.MatchOk();
                })
            .RequireAuthorization(Permissions.StaffAccountManage)
            .WithTags("Access")
            .WithName("UpdateStaffAccount")
            .Produces<ApiResult<UpdateStaffAccount.Response>>()
            .ProducesProblem(StatusCodes.Status400BadRequest)
            .ProducesProblem(StatusCodes.Status404NotFound)
            .WithSummary("Update a staff account's info, role, and active/locked flags.");
    }

    internal sealed record Request(
        string FullName, string? Phone, string? Email, int RoleId, bool IsActive, bool IsLocked);
}
```

- [ ] **Step 5: Run the tests**

Run: `dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj --filter "FullyQualifiedName~AccountManagementTests.UpdateStaffAccount"`
Expected: PASS (3 tests).

- [ ] **Step 6: Commit**

```bash
git add src/Rpom.Application/Access/UpdateStaffAccount/ src/Rpom.Api/Endpoints/System/Access/UpdateStaffAccountEndpoint.cs tests/Rpom.Application.Tests/Access/AccountManagementTests.cs
git commit -m "feat(access): UpdateStaffAccount command + endpoint"
```

---

### Task 7: `ResetPassword`

**Files:**
- Create: `src/Rpom.Application/Access/ResetPassword/ResetPassword.cs`
- Create: `src/Rpom.Api/Endpoints/System/Access/ResetPasswordEndpoint.cs`
- Test: append to `AccountManagementTests.cs`

- [ ] **Step 1: Append failing tests + using**

Add using: `using Rpom.Application.Access.ResetPassword;`
Add tests:

```csharp
    [Fact]
    public async Task ResetPassword_RehashesPassword()
    {
        var handler = new ResetPassword.Handler(_ctx, Staff(), Clock(), Hasher());

        var result = await handler.Handle(
            new ResetPassword.Command(_cashierStaffId, "newpass1"), CancellationToken.None);

        result.IsSuccess.Should().BeTrue();
        var reloaded = await _ctx.StaffAccounts.FirstAsync(x => x.Id == _cashierStaffId);
        reloaded.PasswordHash.Should().Be("HASH:newpass1");
    }

    [Fact]
    public async Task ResetPassword_UnknownId_NotFound()
    {
        var handler = new ResetPassword.Handler(_ctx, Staff(), Clock(), Hasher());

        var result = await handler.Handle(
            new ResetPassword.Command(999999, "newpass1"), CancellationToken.None);

        result.IsFailure.Should().BeTrue();
        result.Error.Code.Should().Be("Access.StaffNotFound");
    }
```

- [ ] **Step 2: Run — expect compile failure**

Run: `dotnet build tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj`
Expected: FAIL — `ResetPassword` not found.

- [ ] **Step 3: Create `ResetPassword.cs`**

Returns `Result` (no value).

```csharp
using FluentValidation;
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Authentication;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Application.Abstraction.User;
using Rpom.Domain.Access;
using Rpom.Domain.Audit;
using Rpom.Domain.Common;

namespace Rpom.Application.Access.ResetPassword;

public static class ResetPassword
{
    public sealed record Command(int StaffAccountId, string NewPassword) : ICommand;

    internal sealed class Validator : AbstractValidator<Command>
    {
        public Validator()
        {
            RuleFor(x => x.StaffAccountId).GreaterThan(0);
            RuleFor(x => x.NewPassword).NotEmpty().MinimumLength(6);
        }
    }

    internal sealed class Handler(
        IDbContext db,
        ICurrentStaff currentStaff,
        IDateTimeProvider clock,
        IPasswordHasher passwordHasher) : ICommandHandler<Command>
    {
        public async Task<Result> Handle(Command request, CancellationToken ct)
        {
            StaffAccount? entity = await db.StaffAccounts
                .FirstOrDefaultAsync(x => x.Id == request.StaffAccountId, ct);
            if (entity is null)
            {
                return Result.Failure(AccessErrors.StaffNotFound);
            }

            DateTime now = clock.UtcNow;
            entity.PasswordHash = passwordHasher.Hash(request.NewPassword);
            entity.UpdatedAt = now;

            StaffAccount actor = await db.StaffAccounts.FirstAsync(x => x.Id == currentStaff.StaffAccountId, ct);
            db.AuditLogs.Add(new AuditLog
            {
                EntityType = nameof(StaffAccount),
                EntityId = entity.Id,
                Action = "RESET_PASSWORD",
                ActorStaffAccountId = actor.Id,
                ActorFullName = actor.FullName,
                Timestamp = now,
                Summary = $"Password reset for: {entity.Username}"
            });

            await db.SaveChangesAsync(ct);
            return Result.Success();
        }
    }
}
```

- [ ] **Step 4: Create `ResetPasswordEndpoint.cs`**

```csharp
using MediatR;
using Microsoft.AspNetCore.Mvc;
using Rpom.Api.Results;
using Rpom.Application.Access;
using Rpom.Application.Access.ResetPassword;
using Rpom.Domain.Common;

namespace Rpom.Api.Endpoints.System.Access;

internal sealed class ResetPasswordEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapPut("api/access/staff-accounts/{id:int}/password",
                async (int id, [FromBody] Request request, ISender sender, CancellationToken ct) =>
                {
                    Result result = await sender.Send(new ResetPassword.Command(id, request.NewPassword), ct);
                    return result.MatchNoContent();
                })
            .RequireAuthorization(Permissions.StaffAccountManage)
            .WithTags("Access")
            .WithName("ResetPassword")
            .ProducesProblem(StatusCodes.Status400BadRequest)
            .ProducesProblem(StatusCodes.Status404NotFound)
            .WithSummary("Reset a staff account's password (BCrypt).");
    }

    internal sealed record Request(string NewPassword);
}
```

- [ ] **Step 5: Run the tests**

Run: `dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj --filter "FullyQualifiedName~AccountManagementTests.ResetPassword"`
Expected: PASS (2 tests).

- [ ] **Step 6: Commit**

```bash
git add src/Rpom.Application/Access/ResetPassword/ src/Rpom.Api/Endpoints/System/Access/ResetPasswordEndpoint.cs tests/Rpom.Application.Tests/Access/AccountManagementTests.cs
git commit -m "feat(access): ResetPassword command + endpoint"
```

---

### Task 8: `GetStaffPermissions` (full catalog + granted flags)

**Files:**
- Create: `src/Rpom.Application/Access/GetStaffPermissions/GetStaffPermissions.cs`
- Create: `src/Rpom.Api/Endpoints/System/Access/GetStaffPermissionsEndpoint.cs`
- Test: append to `AccountManagementTests.cs`

- [ ] **Step 1: Append failing tests + using**

Add using: `using Rpom.Application.Access.GetStaffPermissions;`
First grant the cashier one permission in the test (so a granted flag is exercised). Add tests:

```csharp
    [Fact]
    public async Task GetStaffPermissions_ReturnsCatalogWithGrantedFlags()
    {
        // grant TicketOpen to cashier
        int permOpenId = await _ctx.Permissions.Where(p => p.Code == Permissions.TicketOpen).Select(p => p.Id).FirstAsync();
        _ctx.StaffAccountPermissions.Add(new StaffAccountPermission { StaffAccountId = _cashierStaffId, PermissionId = permOpenId, CreatedAt = DateTime.UtcNow });
        await _ctx.SaveChangesAsync();

        var handler = new GetStaffPermissions.Handler(_ctx);
        var result = await handler.Handle(new GetStaffPermissions.Query(_cashierStaffId), CancellationToken.None);

        result.IsSuccess.Should().BeTrue();
        var allPerms = result.Value.Groups.SelectMany(g => g.Permissions).ToList();
        allPerms.Single(p => p.Code == Permissions.TicketOpen).Granted.Should().BeTrue();
        allPerms.Single(p => p.Code == Permissions.TicketClose).Granted.Should().BeFalse();
    }

    [Fact]
    public async Task GetStaffPermissions_UnknownAccount_NotFound()
    {
        var handler = new GetStaffPermissions.Handler(_ctx);
        var result = await handler.Handle(new GetStaffPermissions.Query(999999), CancellationToken.None);

        result.IsFailure.Should().BeTrue();
        result.Error.Code.Should().Be("Access.StaffNotFound");
    }
```

- [ ] **Step 2: Run — expect compile failure**

Run: `dotnet build tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj`
Expected: FAIL — `GetStaffPermissions` not found.

- [ ] **Step 3: Create `GetStaffPermissions.cs`** (mirror `GetStaffPageAccess`)

```csharp
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Domain.Access;
using Rpom.Domain.Common;

namespace Rpom.Application.Access.GetStaffPermissions;

public static class GetStaffPermissions
{
    public sealed record Query(int StaffAccountId) : IQuery<Response>;

    public sealed record Response(IReadOnlyList<Group> Groups);

    public sealed record Group(string Code, string Name, IReadOnlyList<PermissionRow> Permissions);

    public sealed record PermissionRow(string Code, string Name, bool Granted);

    internal sealed class Handler(IDbContext db) : IQueryHandler<Query, Response>
    {
        public async Task<Result<Response>> Handle(Query request, CancellationToken ct)
        {
            bool exists = await db.StaffAccounts.AnyAsync(x => x.Id == request.StaffAccountId, ct);
            if (!exists)
            {
                return Result.Failure<Response>(AccessErrors.StaffNotFound);
            }

            var grantedIds = (await db.StaffAccountPermissions
                .Where(x => x.StaffAccountId == request.StaffAccountId)
                .Select(x => x.PermissionId)
                .ToListAsync(ct)).ToHashSet();

            var groups = await db.PermissionGroups
                .OrderBy(g => g.DisplayOrder)
                .Select(g => new
                {
                    g.Code,
                    g.Name,
                    Permissions = g.Permissions
                        .OrderBy(p => p.DisplayOrder)
                        .Select(p => new { p.Id, p.Code, p.Name })
                        .ToList()
                })
                .ToListAsync(ct);

            var response = new Response(groups
                .Select(g => new Group(
                    g.Code,
                    g.Name,
                    g.Permissions
                        .Select(p => new PermissionRow(p.Code, p.Name, grantedIds.Contains(p.Id)))
                        .ToList()))
                .ToList());

            return Result.Success(response);
        }
    }
}
```

> `PermissionGroup.Permissions` navigation exists (seen in `PermissionGroup.cs`).

- [ ] **Step 4: Create `GetStaffPermissionsEndpoint.cs`**

```csharp
using MediatR;
using Rpom.Api.Results;
using Rpom.Application.Access;
using Rpom.Application.Access.GetStaffPermissions;
using Rpom.Domain.Common;

namespace Rpom.Api.Endpoints.System.Access;

internal sealed class GetStaffPermissionsEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapGet("api/access/staff-accounts/{id:int}/permissions",
                async (int id, ISender sender, CancellationToken ct) =>
                {
                    Result<GetStaffPermissions.Response> result =
                        await sender.Send(new GetStaffPermissions.Query(id), ct);
                    return result.MatchOk();
                })
            .RequireAuthorization(Permissions.PermissionAssign)
            .WithTags("Access")
            .WithName("GetStaffPermissions")
            .Produces<ApiResult<GetStaffPermissions.Response>>()
            .ProducesProblem(StatusCodes.Status404NotFound)
            .WithSummary("Full permission catalog with granted flags for an account.");
    }
}
```

- [ ] **Step 5: Run the tests**

Run: `dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj --filter "FullyQualifiedName~AccountManagementTests.GetStaffPermissions"`
Expected: PASS (2 tests).

- [ ] **Step 6: Commit**

```bash
git add src/Rpom.Application/Access/GetStaffPermissions/ src/Rpom.Api/Endpoints/System/Access/GetStaffPermissionsEndpoint.cs tests/Rpom.Application.Tests/Access/AccountManagementTests.cs
git commit -m "feat(access): GetStaffPermissions query + endpoint"
```

---

### Task 9: `SetStaffPermissions` (full-replace) + `GetRolePermissionDefault`

**Files:**
- Create: `src/Rpom.Application/Access/SetStaffPermissions/SetStaffPermissions.cs`
- Create: `src/Rpom.Api/Endpoints/System/Access/SetStaffPermissionsEndpoint.cs`
- Create: `src/Rpom.Application/Access/GetRolePermissionDefault/GetRolePermissionDefault.cs`
- Create: `src/Rpom.Api/Endpoints/System/Access/GetRolePermissionDefaultEndpoint.cs`
- Test: append to `AccountManagementTests.cs`

- [ ] **Step 1: Append failing tests + usings**

Add usings:
```csharp
using Rpom.Application.Access.SetStaffPermissions;
using Rpom.Application.Access.GetRolePermissionDefault;
```
Add tests:

```csharp
    [Fact]
    public async Task SetStaffPermissions_FullReplace_AddsAndRemoves()
    {
        // start: grant TicketClose
        int closeId = await _ctx.Permissions.Where(p => p.Code == Permissions.TicketClose).Select(p => p.Id).FirstAsync();
        _ctx.StaffAccountPermissions.Add(new StaffAccountPermission { StaffAccountId = _cashierStaffId, PermissionId = closeId, CreatedAt = DateTime.UtcNow });
        await _ctx.SaveChangesAsync();

        var handler = new SetStaffPermissions.Handler(_ctx, Staff(), Clock(), Version());
        var result = await handler.Handle(
            new SetStaffPermissions.Command(_cashierStaffId, new[] { Permissions.TicketOpen }),
            CancellationToken.None);

        result.IsSuccess.Should().BeTrue();
        var persisted = await _ctx.StaffAccountPermissions
            .Where(x => x.StaffAccountId == _cashierStaffId).Select(x => x.Permission.Code).ToListAsync();
        persisted.Should().BeEquivalentTo(new[] { Permissions.TicketOpen });
    }

    [Fact]
    public async Task SetStaffPermissions_UnknownCode_Fails()
    {
        var handler = new SetStaffPermissions.Handler(_ctx, Staff(), Clock(), Version());
        var result = await handler.Handle(
            new SetStaffPermissions.Command(_cashierStaffId, new[] { "does:not_exist" }),
            CancellationToken.None);

        result.IsFailure.Should().BeTrue();
        result.Error.Code.Should().Be("Access.UnknownPermissionCode");
    }

    [Fact]
    public async Task SetStaffPermissions_BumpsAccessVersion()
    {
        var version = Version();
        var handler = new SetStaffPermissions.Handler(_ctx, Staff(), Clock(), version);
        await handler.Handle(
            new SetStaffPermissions.Command(_cashierStaffId, new[] { Permissions.TicketOpen }),
            CancellationToken.None);

        await version.Received(1).BumpAsync(VersionScopes.Access, Arg.Any<string>(), Arg.Any<CancellationToken>());
    }

    [Fact]
    public async Task GetRolePermissionDefault_Cashier_ReturnsTemplate()
    {
        var handler = new GetRolePermissionDefault.Handler();
        var result = await handler.Handle(new GetRolePermissionDefault.Query(Roles.Cashier), CancellationToken.None);

        result.IsSuccess.Should().BeTrue();
        result.Value.PermissionCodes.Should().Contain(Permissions.PaymentCash);
    }

    [Fact]
    public async Task GetRolePermissionDefault_UnknownRole_ReturnsEmpty()
    {
        var handler = new GetRolePermissionDefault.Handler();
        var result = await handler.Handle(new GetRolePermissionDefault.Query("NOPE"), CancellationToken.None);

        result.Value.PermissionCodes.Should().BeEmpty();
    }
```

- [ ] **Step 2: Run — expect compile failure**

Run: `dotnet build tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj`
Expected: FAIL — `SetStaffPermissions` / `GetRolePermissionDefault` not found.

- [ ] **Step 3: Create `SetStaffPermissions.cs`** (mirror `SetStaffPageAccess`)

```csharp
using FluentValidation;
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Application.Abstraction.User;
using Rpom.Application.Abstraction.Versioning;
using Rpom.Domain.Access;
using Rpom.Domain.Audit;
using Rpom.Domain.Common;

namespace Rpom.Application.Access.SetStaffPermissions;

public static class SetStaffPermissions
{
    public sealed record Command(
        int StaffAccountId,
        IReadOnlyList<string> PermissionCodes) : ICommand<Response>;

    public sealed record Response(int StaffAccountId, IReadOnlyList<string> GrantedPermissionCodes);

    internal sealed class Validator : AbstractValidator<Command>
    {
        public Validator()
        {
            RuleFor(x => x.StaffAccountId).GreaterThan(0);
            RuleFor(x => x.PermissionCodes).NotNull();
        }
    }

    internal sealed class Handler(
        IDbContext db,
        ICurrentStaff currentStaff,
        IDateTimeProvider clock,
        IVersionService versionService) : ICommandHandler<Command, Response>
    {
        public async Task<Result<Response>> Handle(Command request, CancellationToken ct)
        {
            StaffAccount? target = await db.StaffAccounts
                .FirstOrDefaultAsync(x => x.Id == request.StaffAccountId, ct);
            if (target is null)
            {
                return Result.Failure<Response>(AccessErrors.StaffNotFound);
            }

            var requestedCodes = request.PermissionCodes.Distinct().ToList();
            Dictionary<string, int> permIdByCode = await db.Permissions
                .Where(p => requestedCodes.Contains(p.Code))
                .ToDictionaryAsync(p => p.Code, p => p.Id, ct);

            if (permIdByCode.Count != requestedCodes.Count)
            {
                return Result.Failure<Response>(AccessErrors.UnknownPermissionCode);
            }

            var requestedIds = permIdByCode.Values.ToHashSet();

            List<StaffAccountPermission> current = await db.StaffAccountPermissions
                .Where(x => x.StaffAccountId == request.StaffAccountId)
                .ToListAsync(ct);
            var currentIds = current.Select(x => x.PermissionId).ToHashSet();

            DateTime now = clock.UtcNow;

            foreach (StaffAccountPermission row in current.Where(x => !requestedIds.Contains(x.PermissionId)))
            {
                db.StaffAccountPermissions.Remove(row);
            }

            foreach (int permId in requestedIds.Where(id => !currentIds.Contains(id)))
            {
                db.StaffAccountPermissions.Add(new StaffAccountPermission
                {
                    StaffAccountId = request.StaffAccountId,
                    PermissionId = permId,
                    CreatedAt = now
                });
            }

            StaffAccount actor = await db.StaffAccounts.FirstAsync(x => x.Id == currentStaff.StaffAccountId, ct);
            db.AuditLogs.Add(new AuditLog
            {
                EntityType = nameof(StaffAccount),
                EntityId = request.StaffAccountId,
                Action = "UPDATE",
                ActorStaffAccountId = actor.Id,
                ActorFullName = actor.FullName,
                Timestamp = now,
                Summary = $"Permissions set ({requestedCodes.Count}) for account #{request.StaffAccountId}"
            });

            await db.SaveChangesAsync(ct);
            await versionService.BumpAsync(
                VersionScopes.Access, $"StaffAccountPermission.Set(staffId={request.StaffAccountId})", ct);

            return Result.Success(new Response(request.StaffAccountId, requestedCodes));
        }
    }
}
```

- [ ] **Step 4: Create `SetStaffPermissionsEndpoint.cs`**

```csharp
using MediatR;
using Microsoft.AspNetCore.Mvc;
using Rpom.Api.Results;
using Rpom.Application.Access;
using Rpom.Application.Access.SetStaffPermissions;
using Rpom.Domain.Common;

namespace Rpom.Api.Endpoints.System.Access;

internal sealed class SetStaffPermissionsEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapPut("api/access/staff-accounts/{id:int}/permissions",
                async (int id, [FromBody] Request request, ISender sender, CancellationToken ct) =>
                {
                    Result<SetStaffPermissions.Response> result = await sender.Send(
                        new SetStaffPermissions.Command(id, request.PermissionCodes ?? []), ct);
                    return result.MatchOk();
                })
            .RequireAuthorization(Permissions.PermissionAssign)
            .WithTags("Access")
            .WithName("SetStaffPermissions")
            .Produces<ApiResult<SetStaffPermissions.Response>>()
            .ProducesProblem(StatusCodes.Status400BadRequest)
            .ProducesProblem(StatusCodes.Status404NotFound)
            .WithSummary("Full-replace the permission grants for an account.");
    }

    internal sealed record Request(IReadOnlyList<string>? PermissionCodes);
}
```

- [ ] **Step 5: Create `GetRolePermissionDefault.cs`** (mirror `GetRolePageDefault`)

```csharp
using Rpom.Application.Abstraction.Messaging;
using Rpom.Domain.Common;

namespace Rpom.Application.Access.GetRolePermissionDefault;

public static class GetRolePermissionDefault
{
    public sealed record Query(string RoleCode) : IQuery<Response>;

    public sealed record Response(string RoleCode, IReadOnlyList<string> PermissionCodes);

    internal sealed class Handler : IQueryHandler<Query, Response>
    {
        public Task<Result<Response>> Handle(Query request, CancellationToken ct)
        {
            IReadOnlyList<string> perms = RolePermissionDefaults.ForRole(request.RoleCode);
            return Task.FromResult(Result.Success(new Response(request.RoleCode, perms)));
        }
    }
}
```

- [ ] **Step 6: Create `GetRolePermissionDefaultEndpoint.cs`**

```csharp
using MediatR;
using Rpom.Api.Results;
using Rpom.Application.Access;
using Rpom.Application.Access.GetRolePermissionDefault;
using Rpom.Domain.Common;

namespace Rpom.Api.Endpoints.System.Access;

internal sealed class GetRolePermissionDefaultEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapGet("api/access/role-permission-defaults/{roleCode}",
                async (string roleCode, ISender sender, CancellationToken ct) =>
                {
                    Result<GetRolePermissionDefault.Response> result =
                        await sender.Send(new GetRolePermissionDefault.Query(roleCode), ct);
                    return result.MatchOk();
                })
            .RequireAuthorization(Permissions.PermissionAssign)
            .WithTags("Access")
            .WithName("GetRolePermissionDefault")
            .Produces<ApiResult<GetRolePermissionDefault.Response>>()
            .WithSummary("Default permission codes for a role (pre-fill the permission grid).");
    }
}
```

- [ ] **Step 7: Run the tests**

Run: `dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj --filter "FullyQualifiedName~AccountManagementTests"`
Expected: PASS — all AccountManagementTests green.

- [ ] **Step 8: Commit**

```bash
git add src/Rpom.Application/Access/SetStaffPermissions/ src/Rpom.Application/Access/GetRolePermissionDefault/ src/Rpom.Api/Endpoints/System/Access/SetStaffPermissionsEndpoint.cs src/Rpom.Api/Endpoints/System/Access/GetRolePermissionDefaultEndpoint.cs tests/Rpom.Application.Tests/Access/AccountManagementTests.cs
git commit -m "feat(access): SetStaffPermissions + GetRolePermissionDefault"
```

---

### Task 10: Backend full verification

**Files:** none (verification only).

- [ ] **Step 1: Full build**

Run: `dotnet build`
Expected: 0 warnings, 0 errors.

- [ ] **Step 2: Full test suite**

Run: `dotnet test`
Expected: all pass (existing + new AccountManagementTests).

- [ ] **Step 3: Smoke — boot app, confirm routes register**

The app auto-migrates + seeds on startup (`Program.cs`). Boot it and confirm no exceptions and the new routes are mapped:
```bash
ASPNETCORE_ENVIRONMENT=Development dotnet run --project src/Rpom.Api &
sleep 12
curl -s -o /dev/null -w "%{http_code}\n" http://localhost:5000/api/access/roles   # expect 401 (auth required) — proves route exists
pkill -f "Rpom.Api"
```
Expected: `401` (route exists, needs auth). A `404` means the endpoint didn't register — investigate.

- [ ] **Step 4: Commit (changelog)**

Add a `## N. Account Management & Authorization Admin (backend)` entry to `CHANGES.md` (match the file's existing dated-section format; number after the current last section). List the 10 endpoints + RolePermissionDefaults + 3 errors + test count.

```bash
git add CHANGES.md
git commit -m "docs: changelog for account management backend"
```

---

## PHASE B — FRONTEND (NextERP)

All frontend tasks run in `~/CapstoneProject/NextERP`. **Before editing, confirm the dev has checked out a branch in NextERP** (its own repo). Follow `components/windows/WinSetMenu.tsx` and `WinPricing.tsx` for chrome + Syncfusion idioms. Build check: `npm run build` (or `npx tsc --noEmit` for a fast type check).

---

### Task 11: API types + client

**Files:**
- Create: `types/api/access.ts`
- Create: `lib/api/access.ts`

- [ ] **Step 1: Create `types/api/access.ts`**

Mirror existing `types/api/*.ts`. These match the backend response/request shapes from Phase A.

```typescript
// Roles
export interface RoleRow {
  id: number;
  code: string;
  name: string;
  isSystemRole: boolean;
  accountCount: number;
}
export interface ListRolesResponse { roles: RoleRow[]; }

// Account grid
export interface StaffAccountRow {
  id: number;
  username: string;
  fullName: string;
  phone: string | null;
  roleCode: string;
  roleName: string;
  isActive: boolean;
  isLocked: boolean;
}
export interface PagedStaffAccounts {
  items: StaffAccountRow[];
  pageNumber: number | null;
  totalPages: number | null;
  totalCount: number;
}

// Account detail
export interface StaffAccountDetail {
  id: number;
  username: string;
  fullName: string;
  phone: string | null;
  email: string | null;
  roleId: number;
  roleCode: string;
  roleName: string;
  isActive: boolean;
  isLocked: boolean;
  lastLoginAt: string | null;
  createdAt: string;
  updatedAt: string;
}

export interface CreateStaffAccountRequest {
  username: string;
  password: string;
  fullName: string;
  phone?: string | null;
  email?: string | null;
  roleId: number;
}
export interface UpdateStaffAccountRequest {
  fullName: string;
  phone?: string | null;
  email?: string | null;
  roleId: number;
  isActive: boolean;
  isLocked: boolean;
}

// Page access (existing backend; types defined here for this screen)
export interface PageRow { code: string; name: string; granted: boolean; }
export interface PageModuleGroup { code: string; name: string; pages: PageRow[]; }
export interface StaffPageAccessResponse { modules: PageModuleGroup[]; }
export interface RolePageDefaultResponse { roleCode: string; pageCodes: string[]; }

// Permissions
export interface PermissionRow { code: string; name: string; granted: boolean; }
export interface PermissionGroupRow { code: string; name: string; permissions: PermissionRow[]; }
export interface StaffPermissionsResponse { groups: PermissionGroupRow[]; }
export interface RolePermissionDefaultResponse { roleCode: string; permissionCodes: string[]; }
```

- [ ] **Step 2: Create `lib/api/access.ts`**

Mirror `lib/api/setMenu.ts` shape (uses the shared `http`).

```typescript
"use client";

import { http } from "@/lib/http/client";
import type {
  ListRolesResponse,
  PagedStaffAccounts,
  StaffAccountDetail,
  CreateStaffAccountRequest,
  UpdateStaffAccountRequest,
  StaffPageAccessResponse,
  RolePageDefaultResponse,
  StaffPermissionsResponse,
  RolePermissionDefaultResponse,
} from "@/types/api/access";

export const accessApi = {
  // roles + accounts
  listRoles: () => http.get<ListRolesResponse>("/api/access/roles"),
  listAccounts: (params: { roleId?: number; search?: string; pageNumber?: number; pageSize?: number }) =>
    http.get<PagedStaffAccounts>("/api/access/staff-accounts", { params }),
  getAccount: (id: number) => http.get<StaffAccountDetail>(`/api/access/staff-accounts/${id}`),
  createAccount: (body: CreateStaffAccountRequest) =>
    http.post<{ id: number; username: string; fullName: string; roleId: number }>("/api/access/staff-accounts", body),
  updateAccount: (id: number, body: UpdateStaffAccountRequest) =>
    http.put<StaffAccountDetail>(`/api/access/staff-accounts/${id}`, body),
  resetPassword: (id: number, newPassword: string) =>
    http.put<null>(`/api/access/staff-accounts/${id}/password`, { newPassword }),

  // page access (Menu tab)
  getPageAccess: (id: number) => http.get<StaffPageAccessResponse>(`/api/access/staff-accounts/${id}/page-access`),
  setPageAccess: (id: number, pageCodes: string[]) =>
    http.put<{ staffAccountId: number; grantedPageCodes: string[] }>(`/api/access/staff-accounts/${id}/page-access`, { pageCodes }),
  getRolePageDefault: (roleCode: string) =>
    http.get<RolePageDefaultResponse>(`/api/access/role-page-defaults/${encodeURIComponent(roleCode)}`),

  // permissions (Quyền chức năng tab)
  getPermissions: (id: number) => http.get<StaffPermissionsResponse>(`/api/access/staff-accounts/${id}/permissions`),
  setPermissions: (id: number, permissionCodes: string[]) =>
    http.put<{ staffAccountId: number; grantedPermissionCodes: string[] }>(`/api/access/staff-accounts/${id}/permissions`, { permissionCodes }),
  getRolePermissionDefault: (roleCode: string) =>
    http.get<RolePermissionDefaultResponse>(`/api/access/role-permission-defaults/${encodeURIComponent(roleCode)}`),
};
```

- [ ] **Step 3: Type-check**

Run: `npx tsc --noEmit`
Expected: no errors in the new files.

- [ ] **Step 4: Commit**

```bash
git add types/api/access.ts lib/api/access.ts
git commit -m "feat(access): NextERP api client + types for account management"
```

---

### Task 12: `WinStaffAccount` — main window (role tree + account grid + toolbar)

**Files:**
- Create: `components/windows/WinStaffAccount.tsx`

Build the window shell first (no detail dialog yet — added in Task 13). Mirror `WinSetMenu.tsx`
chrome (`WinToolbar`/`TB`, `StatusBar`, `LoadingBar`/`ErrorBar`, `ChromeIcons`) and `WinPricing.tsx`
TreeView usage.

- [ ] **Step 1: Create the component skeleton with role tree + account grid**

```tsx
"use client";

import { useCallback, useMemo, useState } from "react";
import {
  ColumnDirective,
  ColumnsDirective,
  Filter,
  GridComponent,
  Inject,
  Sort,
} from "@syncfusion/ej2-react-grids";
import { TreeViewComponent, type FieldsSettingsModel } from "@syncfusion/ej2-react-navigations";
import { ensureSyncfusionLicense } from "@/lib/syncfusion-license";
import { WinToolbar, TB } from "@/components/ui/WinToolbar";
import { StatusBar } from "@/components/ui/StatusBar";
import { LoadingBar, ErrorBar } from "@/components/ui/ResourceBars";
import { accessApi } from "@/lib/api/access";
import { useResource } from "@/lib/http/useResource";
import type { StaffAccountRow } from "@/types/api/access";

ensureSyncfusionLicense();

export function WinStaffAccount() {
  const rolesRes = useResource(() => accessApi.listRoles());
  const roles = rolesRes.data?.roles ?? [];

  const [roleId, setRoleId] = useState<number | null>(null);
  const [search, setSearch] = useState("");

  const accountsRes = useResource(
    () => accessApi.listAccounts({ roleId: roleId ?? undefined, search: search || undefined, pageNumber: 1, pageSize: 200 }),
    { deps: [roleId, search] }
  );
  const accounts = accountsRes.data?.items ?? [];

  // Role tree: synthetic "Tất cả" root + one node per role.
  type TreeNode = { id: string; text: string; expanded?: boolean; child?: TreeNode[] };
  const treeData = useMemo<TreeNode[]>(
    () => [{
      id: "all",
      text: `Tất cả (${roles.reduce((s, r) => s + r.accountCount, 0)})`,
      expanded: true,
      child: roles.map(r => ({ id: `r-${r.id}`, text: `${r.name} (${r.accountCount})` })),
    }],
    [roles]
  );
  const treeFields: FieldsSettingsModel = useMemo(
    () => ({ dataSource: treeData as unknown as { [key: string]: object }[], id: "id", text: "text", child: "child" as never }),
    [treeData]
  );
  const handleTreeSelect = useCallback((args: { nodeData: { id: string | number } }) => {
    const raw = String(args.nodeData.id);
    setRoleId(raw === "all" ? null : Number(raw.replace("r-", "")));
  }, []);

  const [selectedAccountId, setSelectedAccountId] = useState<number | null>(null);

  const handleRowClick = useCallback((args: { data: StaffAccountRow }) => {
    setSelectedAccountId(args.data.id);
  }, []);

  return (
    <div style={{ display: "flex", flexDirection: "column", height: "100%" }}>
      <WinToolbar>
        <TB icon="plus" label="Thêm" onClick={() => setSelectedAccountId(0)} />
        <TB icon="edit" label="Sửa" onClick={() => { /* open selected (Task 13) */ }} />
        <TB icon="lock" label="Khoá/Mở" onClick={() => { /* toggle lock (Task 13) */ }} />
        <TB icon="key" label="Reset mật khẩu" onClick={() => { /* reset (Task 13) */ }} />
        <input
          className="tb-search"
          placeholder="🔍 Tìm username / họ tên"
          value={search}
          onChange={e => setSearch(e.target.value)}
          style={{ marginLeft: "auto" }}
        />
      </WinToolbar>

      <div style={{ flex: 1, display: "flex", minHeight: 0 }}>
        <div style={{ width: 220, borderRight: "1px solid var(--border)", overflow: "auto" }}>
          {rolesRes.loading && <LoadingBar text="Đang tải vai trò..." />}
          <TreeViewComponent key={`roles-${roles.length}`} fields={treeFields} nodeSelected={handleTreeSelect} />
        </div>

        <div style={{ flex: 1, display: "flex", flexDirection: "column", minHeight: 0 }}>
          {accountsRes.isApiError && <ErrorBar text={accountsRes.error ?? "Lỗi tải danh sách"} />}
          <div style={{ flex: 1, overflow: "hidden" }}>
            <GridComponent
              key={`accounts-${roleId}-${accounts.length}`}
              dataSource={accounts}
              allowSorting
              allowFiltering
              filterSettings={{ type: "Menu" }}
              recordClick={handleRowClick}
              height="100%"
            >
              <ColumnsDirective>
                <ColumnDirective field="id" headerText="ID" width="60" isPrimaryKey visible={false} />
                <ColumnDirective field="username" headerText="Tên đăng nhập" width="160" />
                <ColumnDirective field="fullName" headerText="Họ tên" width="220" />
                <ColumnDirective field="phone" headerText="Điện thoại" width="130" />
                <ColumnDirective field="roleName" headerText="Vai trò" width="130" />
                <ColumnDirective
                  field="isActive"
                  headerText="Trạng thái"
                  width="120"
                  template={(r: StaffAccountRow) =>
                    r.isLocked ? "🔒 Khoá" : r.isActive ? "● Hoạt động" : "○ Vô hiệu"}
                />
              </ColumnsDirective>
              <Inject services={[Sort, Filter]} />
            </GridComponent>
          </div>
          <StatusBar text={`${accountsRes.data?.totalCount ?? 0} tài khoản${roleId ? "" : " · tất cả vai trò"}`} />
        </div>
      </div>

      {/* Detail dialog mounted in Task 13 when selectedAccountId !== null */}
    </div>
  );
}
```

> Verify the exact prop names of `WinToolbar`/`TB`/`StatusBar`/`LoadingBar`/`ErrorBar` by reading `components/ui/WinToolbar.tsx`, `StatusBar.tsx`, `ResourceBars.tsx` before finalizing — adjust the JSX to match their real signatures (e.g. `TB` icon keys, whether `StatusBar` takes `text` or children). The structure stays the same.

- [ ] **Step 2: Type-check**

Run: `npx tsc --noEmit`
Expected: no errors. (If `TB`/`StatusBar` prop names differ, fix to match the real components.)

- [ ] **Step 3: Commit**

```bash
git add components/windows/WinStaffAccount.tsx
git commit -m "feat(access): WinStaffAccount main window (role tree + account grid)"
```

---

### Task 13: Detail dialog — form + role selector + record navigator

**Files:**
- Modify: `components/windows/WinStaffAccount.tsx`

- [ ] **Step 1: Add dialog state, current-record index, and the DialogComponent**

Add imports at top:
```tsx
import { DialogComponent } from "@syncfusion/ej2-react-popups";
import { DropDownListComponent } from "@syncfusion/ej2-react-dropdowns";
import { useEffect } from "react";
import { Field } from "@/components/ui/DetailPanel";
import { formatApiError } from "@/lib/http/formatError";
import type { StaffAccountDetail } from "@/types/api/access";
```

Inside the component, after `selectedAccountId` state, add the editable form state + load + navigator. The dialog is **open when `selectedAccountId !== null`**; `0` = create mode.

```tsx
  const isCreate = selectedAccountId === 0;
  const dialogOpen = selectedAccountId !== null;

  const [form, setForm] = useState<{
    username: string; password: string; fullName: string; phone: string; email: string;
    roleId: number | null; isActive: boolean; isLocked: boolean;
  }>({ username: "", password: "", fullName: "", phone: "", email: "", roleId: null, isActive: true, isLocked: false });
  const [saveError, setSaveError] = useState<string | null>(null);

  // index of the open account within the current grid result (for the ◀ i/n ▶ navigator)
  const currentIndex = useMemo(
    () => accounts.findIndex(a => a.id === selectedAccountId),
    [accounts, selectedAccountId]
  );

  // load detail when opening an existing account
  useEffect(() => {
    if (selectedAccountId === null || selectedAccountId === 0) {
      if (selectedAccountId === 0) {
        setForm({ username: "", password: "", fullName: "", phone: "", email: "", roleId: roleId ?? roles[0]?.id ?? null, isActive: true, isLocked: false });
      }
      return;
    }
    let active = true;
    accessApi.getAccount(selectedAccountId).then(res => {
      if (!active || !res.isSuccess || !res.data) return;
      const d: StaffAccountDetail = res.data;
      setForm({ username: d.username, password: "", fullName: d.fullName, phone: d.phone ?? "", email: d.email ?? "", roleId: d.roleId, isActive: d.isActive, isLocked: d.isLocked });
    });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [selectedAccountId]);

  const gotoIndex = useCallback((i: number) => {
    if (i >= 0 && i < accounts.length) setSelectedAccountId(accounts[i].id);
  }, [accounts]);

  const closeDialog = useCallback(() => { setSelectedAccountId(null); setSaveError(null); }, []);
```

- [ ] **Step 2: Render the dialog body (form + role + navigator)**

Replace the `{/* Detail dialog mounted in Task 13 ... */}` comment with:

```tsx
      {dialogOpen && (
        <DialogComponent
          width="760px"
          header={isCreate ? "Tạo tài khoản mới" : `Chi tiết người dùng: ${form.fullName}`}
          visible={dialogOpen}
          showCloseIcon
          close={closeDialog}
          isModal
        >
          <div style={{ display: "flex", alignItems: "center", gap: 8, padding: "6px 0", borderBottom: "1px solid var(--border)" }}>
            <button className="tb-btn" onClick={handleSave}>💾 Lưu</button>
            <button className="tb-btn" onClick={closeDialog}>↩ Bỏ qua</button>
            {!isCreate && <button className="tb-btn" onClick={handleResetPassword}>🔑 Reset mật khẩu</button>}
            {!isCreate && currentIndex >= 0 && (
              <span style={{ marginLeft: "auto", display: "flex", alignItems: "center", gap: 6 }}>
                <button className="tb-btn" disabled={currentIndex <= 0} onClick={() => gotoIndex(currentIndex - 1)}>◀</button>
                <span>{currentIndex + 1} / {accounts.length}</span>
                <button className="tb-btn" disabled={currentIndex >= accounts.length - 1} onClick={() => gotoIndex(currentIndex + 1)}>▶</button>
              </span>
            )}
          </div>

          <div style={{ display: "flex", gap: 16, padding: "12px 0" }}>
            <div style={{ flex: 1 }}>
              <Field label="Họ tên *"><input value={form.fullName} onChange={e => setForm(f => ({ ...f, fullName: e.target.value }))} /></Field>
              <Field label="Tên đăng nhập *">
                <input value={form.username} disabled={!isCreate} onChange={e => setForm(f => ({ ...f, username: e.target.value }))} />
              </Field>
              {isCreate && (
                <Field label="Mật khẩu *"><input type="password" value={form.password} onChange={e => setForm(f => ({ ...f, password: e.target.value }))} /></Field>
              )}
              <Field label="Điện thoại"><input value={form.phone} onChange={e => setForm(f => ({ ...f, phone: e.target.value }))} /></Field>
              <Field label="Email"><input value={form.email} onChange={e => setForm(f => ({ ...f, email: e.target.value }))} /></Field>
              <div style={{ marginTop: 8, display: "flex", gap: 16 }}>
                <label><input type="checkbox" checked={form.isActive} onChange={e => setForm(f => ({ ...f, isActive: e.target.checked }))} /> Kích hoạt</label>
                <label><input type="checkbox" checked={form.isLocked} onChange={e => setForm(f => ({ ...f, isLocked: e.target.checked }))} /> Khoá</label>
              </div>
            </div>
            <div style={{ width: 220, borderLeft: "1px solid var(--border)", paddingLeft: 16 }}>
              <div className="label">VAI TRÒ</div>
              <DropDownListComponent
                dataSource={roles.map(r => ({ text: r.name, value: r.id }))}
                fields={{ text: "text", value: "value" }}
                value={form.roleId ?? undefined}
                change={(e: { value: number }) => setForm(f => ({ ...f, roleId: e.value }))}
              />
            </div>
          </div>

          {saveError && <ErrorBar text={saveError} />}

          {/* Permission tabs injected in Task 14 */}
        </DialogComponent>
      )}
```

- [ ] **Step 3: Add `handleResetPassword` and a placeholder `handleSave`**

Add inside the component (real Save orchestration completed in Task 14):

```tsx
  const handleResetPassword = useCallback(async () => {
    if (selectedAccountId === null || selectedAccountId === 0) return;
    const pwd = window.prompt("Mật khẩu mới (≥ 6 ký tự):");
    if (!pwd) return;
    const res = await accessApi.resetPassword(selectedAccountId, pwd);
    if (!res.isSuccess) { setSaveError(formatApiError(res)); return; }
    window.alert("Đã đặt lại mật khẩu.");
  }, [selectedAccountId]);

  const handleSave = useCallback(async () => {
    setSaveError("Save hoàn thiện ở Task 14");
  }, []);
```

- [ ] **Step 4: Type-check**

Run: `npx tsc --noEmit`
Expected: no errors. Verify `Field` (DetailPanel) and `DropDownListComponent` change-event signature against the real files; adjust the `change` handler typing if needed.

- [ ] **Step 5: Commit**

```bash
git add components/windows/WinStaffAccount.tsx
git commit -m "feat(access): account detail dialog (form + role + record navigator)"
```

---

### Task 14: Permission tabs (checkbox trees) + apply-role-default + Save orchestration

**Files:**
- Modify: `components/windows/WinStaffAccount.tsx`

- [ ] **Step 1: Load page-access + permissions when an existing account opens**

Add state + effect (after the detail-load effect). New accounts (id 0) start with empty trees until first save.

```tsx
  type CheckTree = { nodes: { id: string; text: string; child?: { id: string; text: string }[] }[]; checked: string[] };
  const [pageTree, setPageTree] = useState<CheckTree>({ nodes: [], checked: [] });
  const [permTree, setPermTree] = useState<CheckTree>({ nodes: [], checked: [] });
  const [bottomTab, setBottomTab] = useState<"menu" | "perm">("menu");

  useEffect(() => {
    if (selectedAccountId === null || selectedAccountId === 0) {
      setPageTree({ nodes: [], checked: [] });
      setPermTree({ nodes: [], checked: [] });
      return;
    }
    let active = true;
    accessApi.getPageAccess(selectedAccountId).then(res => {
      if (!active || !res.isSuccess || !res.data) return;
      const checked: string[] = [];
      const nodes = res.data.modules.map(m => ({
        id: `m-${m.code}`, text: m.name,
        child: m.pages.map(p => { if (p.granted) checked.push(p.code); return { id: p.code, text: p.name }; }),
      }));
      setPageTree({ nodes, checked });
    });
    accessApi.getPermissions(selectedAccountId).then(res => {
      if (!active || !res.isSuccess || !res.data) return;
      const checked: string[] = [];
      const nodes = res.data.groups.map(g => ({
        id: `g-${g.code}`, text: g.name,
        child: g.permissions.map(p => { if (p.granted) checked.push(p.code); return { id: p.code, text: p.name }; }),
      }));
      setPermTree({ nodes, checked });
    });
    return () => { active = false; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [selectedAccountId]);
```

- [ ] **Step 2: Render the two tabs with checkbox `TreeViewComponent`**

Replace the `{/* Permission tabs injected in Task 14 */}` comment with a state-based tab switcher (matching the `WinPricing` `bottomTab` idiom) and two checkbox trees. Use `showCheckBox`, `autoCheck` for tri-state parent↔child, and read `getAllCheckedNodes()` from a ref at save time.

```tsx
          <div style={{ display: "flex", gap: 2, alignItems: "center", borderBottom: "1px solid var(--border)" }}>
            <button className={bottomTab === "menu" ? "tab-active" : "tab"} onClick={() => setBottomTab("menu")}>Menu — Module/Page</button>
            <button className={bottomTab === "perm" ? "tab-active" : "tab"} onClick={() => setBottomTab("perm")}>Quyền chức năng</button>
            <button className="tb-btn" style={{ marginLeft: "auto" }} onClick={handleApplyRoleDefault}>⟳ Áp dụng mặc định theo role</button>
          </div>

          <div style={{ maxHeight: 240, overflow: "auto" }}>
            {bottomTab === "menu" ? (
              <TreeViewComponent
                key={`pagetree-${selectedAccountId}-${pageTree.nodes.length}`}
                ref={pageTreeRef}
                fields={{ dataSource: pageTree.nodes as unknown as { [k: string]: object }[], id: "id", text: "text", child: "child" as never }}
                showCheckBox
                autoCheck
                checkedNodes={pageTree.checked}
              />
            ) : (
              <TreeViewComponent
                key={`permtree-${selectedAccountId}-${permTree.nodes.length}`}
                ref={permTreeRef}
                fields={{ dataSource: permTree.nodes as unknown as { [k: string]: object }[], id: "id", text: "text", child: "child" as never }}
                showCheckBox
                autoCheck
                checkedNodes={permTree.checked}
              />
            )}
          </div>
```

Add refs near the other state:
```tsx
  const pageTreeRef = useRef<TreeViewComponent>(null);
  const permTreeRef = useRef<TreeViewComponent>(null);
```
And add `useRef` to the React import.

> `checkedNodes` is the controlled initial check set; on Save we read the live checks via the ref's `getAllCheckedNodes()` which returns checked node ids. Leaf ids are the page/permission codes; parent ids are prefixed `m-`/`g-` and are filtered out (they are not real codes). Verify the exact ref method name (`getAllCheckedNodes`) against the installed Syncfusion version in `node_modules/@syncfusion/ej2-navigations` before finalizing.

- [ ] **Step 3: Implement `handleApplyRoleDefault`**

```tsx
  const handleApplyRoleDefault = useCallback(async () => {
    const role = roles.find(r => r.id === form.roleId);
    if (!role) return;
    if (bottomTab === "menu") {
      const res = await accessApi.getRolePageDefault(role.code);
      if (res.isSuccess && res.data) setPageTree(t => ({ ...t, checked: res.data!.pageCodes }));
    } else {
      const res = await accessApi.getRolePermissionDefault(role.code);
      if (res.isSuccess && res.data) setPermTree(t => ({ ...t, checked: res.data!.permissionCodes }));
    }
  }, [roles, form.roleId, bottomTab]);
```

- [ ] **Step 4: Implement the real `handleSave` (Option A — 3 sequential calls)**

Replace the placeholder `handleSave` from Task 13:

```tsx
  const collectCheckedCodes = (ref: React.RefObject<TreeViewComponent>): string[] => {
    const ids = (ref.current?.getAllCheckedNodes() ?? []) as string[];
    // keep only leaf codes (drop module/group parent ids prefixed m-/g-)
    return ids.filter(id => !id.startsWith("m-") && !id.startsWith("g-"));
  };

  const handleSave = useCallback(async () => {
    setSaveError(null);
    if (!form.fullName.trim() || !form.roleId) { setSaveError("Họ tên và vai trò là bắt buộc."); return; }
    if (isCreate && (!form.username.trim() || form.password.length < 6)) {
      setSaveError("Tên đăng nhập bắt buộc và mật khẩu ≥ 6 ký tự."); return;
    }

    // 1. create or update account
    let accountId = selectedAccountId!;
    if (isCreate) {
      const res = await accessApi.createAccount({
        username: form.username.trim(), password: form.password, fullName: form.fullName.trim(),
        phone: form.phone || null, email: form.email || null, roleId: form.roleId,
      });
      if (!res.isSuccess || !res.data) { setSaveError(formatApiError(res)); return; }
      accountId = res.data.id;
    } else {
      const res = await accessApi.updateAccount(accountId, {
        fullName: form.fullName.trim(), phone: form.phone || null, email: form.email || null,
        roleId: form.roleId, isActive: form.isActive, isLocked: form.isLocked,
      });
      if (!res.isSuccess) { setSaveError(formatApiError(res)); return; }
    }

    // 2. overwrite page grants
    const pageRes = await accessApi.setPageAccess(accountId, collectCheckedCodes(pageTreeRef));
    if (!pageRes.isSuccess) { setSaveError(formatApiError(pageRes)); return; }

    // 3. overwrite permission grants
    const permRes = await accessApi.setPermissions(accountId, collectCheckedCodes(permTreeRef));
    if (!permRes.isSuccess) { setSaveError(formatApiError(permRes)); return; }

    closeDialog();
    accountsRes.reload();
  }, [form, isCreate, selectedAccountId, closeDialog, accountsRes]);
```

- [ ] **Step 5: Type-check**

Run: `npx tsc --noEmit`
Expected: no errors. Adjust `getAllCheckedNodes` typing / ref generic to the real Syncfusion types if the compiler complains.

- [ ] **Step 6: Commit**

```bash
git add components/windows/WinStaffAccount.tsx
git commit -m "feat(access): permission tabs (checkbox trees) + role-default + Save overwrite"
```

---

### Task 15: Register the window + manual smoke

**Files:**
- Modify: the NextERP window/start-menu registry (find how `WinSetMenu` is registered).

- [ ] **Step 1: Find the registry and register `WinStaffAccount`**

Run: `grep -rn "WinSetMenu" components app lib --include=*.tsx --include=*.ts | grep -v "components/windows/WinSetMenu.tsx"`
This reveals where windows are registered (start menu / desktop registry). Add a `WinStaffAccount` entry the same way (label e.g. "Quản lý tài khoản", an icon from `ChromeIcons`/lucide, and the component).

- [ ] **Step 2: Build**

Run: `npm run build`
Expected: build succeeds.

- [ ] **Step 3: Manual smoke (dev runs both apps)**

Per CLAUDE.md §2.6 the "works" verdict is the dev's. Provide these steps for the dev:
1. Start backend: `dotnet run --project src/Rpom.Api` (in Rpom-backend).
2. Start NextERP: `npm run dev` (in NextERP), log in as the bootstrap Owner.
3. Open "Quản lý tài khoản": confirm role tree loads, grid filters by role, search works.
4. Open an account → form loads, both tabs show trees with correct pre-checked nodes.
5. Toggle some checks, "Áp dụng mặc định theo role", then Save → reopen and confirm persistence.
6. Create a new account, assign role default, Save → appears in grid, can log in.
7. Reset password → log in with the new password.

- [ ] **Step 4: Commit**

```bash
git add -A
git commit -m "feat(access): register WinStaffAccount window"
```

---

## Notes for the implementer

- **Two repos, two branches.** Phase A commits in `Rpom-backend` (`feature/cashier-pricing`); Phase B in `NextERP` — confirm/create a branch there before Task 11 (CLAUDE.md §2.5).
- **Backend is fully testable on its own** (Phase A ends green at Task 10). Phase B consumes it.
- **Syncfusion specifics to verify against the installed version** before finalizing the relevant task: `TreeViewComponent` `showCheckBox`/`autoCheck`/`checkedNodes`/`getAllCheckedNodes()`; `DropDownListComponent` `change` event arg; `DialogComponent` props. The plan's structure holds; only adapt prop/method names if the version differs.
- **UI chrome prop names** (`WinToolbar`, `TB`, `StatusBar`, `LoadingBar`, `ErrorBar`, `Field`): read the real `components/ui/*` files and match — the JSX shapes in this plan are representative.
- **Save is non-atomic by design** (spec §4.5). A mid-sequence failure leaves a partial save; re-Save overwrites to the intended state. Don't add a combined endpoint unless the dev asks.
- **No `Math.random()`/`Date.now()` concerns** here — FE only; backend uses `IDateTimeProvider`.
```
