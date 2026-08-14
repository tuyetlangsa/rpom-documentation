# Bootstrap Default Accounts and Role Access Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Seed the approved create-once demo account roster, make role permission/page defaults the single source of truth, restrict Manager to Inventory/Reports/Schedule, preserve the Print Service API scope, and align the demo runbook usernames.

**Architecture:** Keep `AccessSeeder` responsible only for access catalogs, add focused bootstrap user and Print Service seeders, and resolve all account grants through `RolePermissionDefaults`/`RolePageDefaults`. Add dedicated Inventory permissions and Schedule read-only lookups so Manager can use its four approved ERP pages without receiving broad master-data or account-management permissions.

**Tech Stack:** .NET 9, ASP.NET Core Minimal APIs, EF Core/PostgreSQL, xUnit/FluentAssertions/Testcontainers, Next.js 16/TypeScript, Markdown runbooks.

## Global Constraints

- The approved design is `docs/superpowers/specs/2026-08-15-bootstrap-default-accounts-and-role-access-design.md`.
- Human bootstrap usernames are exactly `owner`, `admin`, `manager01`, `manager02`, `cashier01`, `cashier02`, `order01`, `order02`, `kitchen01`, `kitchen02`.
- All ten human bootstrap passwords are hard-coded as `123`; `print-service` continues to use `Bootstrap__PrintServicePassword`.
- Existing usernames are strict no-ops on every rerun: no password, role, profile, permission, or page mutation.
- `owner` uses `OWNER`; `admin` uses `ADMIN_VENDOR`; both receive every catalog permission and page at creation time.
- Manager has only `staff:login`, Inventory, Reporting, Schedule, and Swap permissions, and exactly four NextERP pages.
- Print Service has exactly `print:service_access` and zero pages.
- `RolePermissionDefaults` and `RolePageDefaults` are the only role-template sources.
- No restaurant master data, transaction history, or ATC fixture is added to essential startup seeding.
- No schema change is required; migration deletion/baseline regeneration remains a separate destructive task.
- Preserve unrelated dirty/untracked files in every repository.

---

### Task 1: Establish the canonical permission and page templates

**Files:**
- Create: `Rpom-backend/tests/Rpom.Application.Tests/Access/RoleDefaultContractTests.cs`
- Modify: `Rpom-backend/src/Rpom.Application/Access/PermissionGroups.cs`
- Modify: `Rpom-backend/src/Rpom.Application/Access/Permissions.cs`
- Modify: `Rpom-backend/src/Rpom.Application/Access/Pages.cs`
- Modify: `Rpom-backend/src/Rpom.Application/Access/RolePermissionDefaults.cs`
- Modify: `Rpom-backend/src/Rpom.Application/Access/RolePageDefaults.cs`
- Modify: `Rpom-backend/src/Rpom.Infrastructure/Database/Seeding/Essential/AccessSeeder.cs`

**Interfaces:**
- Produces: `Permissions.InventoryView`, `Permissions.InventoryManage`, `Permissions.All`.
- Produces: `Pages.All` including `Pages.NextErpSchedule`.
- Produces: `RolePermissionDefaults.ForRole(string)` and `RolePageDefaults.ForRole(string)` for all six system roles.
- Consumed by: bootstrap seeder, role-default APIs, demo staff seeder, authorization tests.

- [ ] **Step 1: Write failing contract tests for exact role defaults**

Create `RoleDefaultContractTests.cs` with independent tests that assert:

```csharp
[Fact]
public void ManagerPermissions_AreExactlyInventoryReportsAndSchedule()
{
    string[] expected =
    [
        Permissions.StaffLogin,
        Permissions.InventoryView, Permissions.InventoryManage,
        Permissions.ReportRevenue, Permissions.ReportShift,
        Permissions.ReportItemConsumption, Permissions.ReportExportExcel,
        Permissions.ScheduleTemplateManage, Permissions.ScheduleManage,
        Permissions.ScheduleView, Permissions.ScheduleViewOwn,
        Permissions.SwapRequest, Permissions.SwapApprove
    ];

    RolePermissionDefaults.ForRole(Roles.Manager)
        .Should().BeEquivalentTo(expected);
}

[Fact]
public void ManagerPages_AreExactlyTheFourApprovedErpPages()
{
    RolePageDefaults.ForRole(Roles.Manager).Should().BeEquivalentTo(
    [
        Pages.NextErpStock,
        Pages.NextErpStockMovement,
        Pages.NextErpReports,
        Pages.NextErpSchedule
    ]);
}

[Theory]
[InlineData(Roles.Owner)]
[InlineData(Roles.AdminVendor)]
public void FullAccessRoles_ReceiveEveryDeclaredPermissionAndPage(string role)
{
    RolePermissionDefaults.ForRole(role).Should().BeEquivalentTo(Permissions.All);
    RolePageDefaults.ForRole(role).Should().BeEquivalentTo(Pages.All);
}
```

Add exact template assertions for Cashier, Order Staff, and Kitchen Staff by copying every permission/page code from design sections 5.3–6.5 into the expected arrays. Add negative assertions that Cashier lacks `MasterDataManage`, Order Staff lacks `PaymentCash`, Kitchen Staff lacks `OrderItemMarkDone`, and Manager lacks both `MasterDataView` and `StaffAccountManage`.

- [ ] **Step 2: Run the focused tests and verify RED**

Run from `Rpom-backend`:

```bash
dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj \
  --filter FullyQualifiedName~RoleDefaultContractTests
```

Expected: compilation/test failure because Inventory permissions, `Permissions.All`, `Pages.All`, the Schedule page grant, and the approved templates do not exist yet.

- [ ] **Step 3: Add Inventory catalog constants and complete-page enumeration**

Add `PermissionGroups.Inventory = "INVENTORY"`. Add:

```csharp
public const string InventoryView = "inventory:view";
public const string InventoryManage = "inventory:manage";
```

Expose cached `Permissions.All` from all public literal string fields on `Permissions`. Expose cached `Pages.All` the same way. Use only literal fields so the `All` property does not include itself.

Add the Inventory group and both permission definitions to `AccessSeeder`. Add the existing `Pages.NextErpSchedule` constant to the page catalog as `Lịch làm việc`; remove the stale comment that says the built page is future/unseeded.

- [ ] **Step 4: Replace role templates with the approved exact maps**

In `RolePermissionDefaults`:

- Return `Permissions.All` for `OWNER` and `ADMIN_VENDOR`.
- Use the exact Manager, Cashier, Order Staff, and Kitchen Staff lists from the design.
- Return an empty list for unknown roles.

In `RolePageDefaults`:

- Return `Pages.All` for `OWNER` and `ADMIN_VENDOR`.
- Set Manager to exactly Stock, Stock Movement, Reports, Schedule.
- Keep exactly five Cashier, three Order, and three Kitchen pages.
- Return an empty list for unknown roles.

- [ ] **Step 5: Run focused and existing access tests and verify GREEN**

```bash
dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj \
  --filter "FullyQualifiedName~RoleDefaultContractTests|FullyQualifiedName~AccountManagementTests|FullyQualifiedName~PageAccessTests"
```

Expected: all selected tests pass; update the two existing role-default handler tests only where their exact expected templates intentionally changed.

- [ ] **Step 6: Commit Task 1 in the backend repository**

```bash
git add src/Rpom.Application/Access/PermissionGroups.cs \
  src/Rpom.Application/Access/Permissions.cs \
  src/Rpom.Application/Access/Pages.cs \
  src/Rpom.Application/Access/RolePermissionDefaults.cs \
  src/Rpom.Application/Access/RolePageDefaults.cs \
  src/Rpom.Infrastructure/Database/Seeding/Essential/AccessSeeder.cs \
  tests/Rpom.Application.Tests/Access/RoleDefaultContractTests.cs \
  tests/Rpom.Application.Tests/Access/AccountManagementTests.cs \
  tests/Rpom.Application.Tests/Access/PageAccessTests.cs
git commit -m "feat(access): define canonical role access templates"
```

---

### Task 2: Create focused create-once account seeders

**Files:**
- Create: `Rpom-backend/src/Rpom.Infrastructure/Database/Seeding/Essential/BootstrapStaffSeeder.cs`
- Create: `Rpom-backend/src/Rpom.Infrastructure/Database/Seeding/Essential/PrintServiceAccountSeeder.cs`
- Modify: `Rpom-backend/src/Rpom.Infrastructure/Database/Seeding/Essential/AccessSeeder.cs`
- Modify: `Rpom-backend/src/Rpom.Infrastructure/Database/Seeding/BootstrapOptions.cs`
- Modify: `Rpom-backend/src/Rpom.Infrastructure/DependencyInjection.cs`
- Modify: `Rpom-backend/src/Rpom.Api/Program.cs`
- Modify: `Rpom-backend/src/Rpom.Api/appsettings.json`
- Modify: `Rpom-backend/compose.prod.yaml`
- Modify: `Rpom-backend/scripts/setup-env.sh`
- Modify: `Rpom-backend/tests/Rpom.Application.Tests/Seeding/SeedTestHost.cs`
- Modify: `Rpom-backend/tests/Rpom.Application.Tests/Seeding/EssentialSeedRulesTests.cs`

**Interfaces:**
- Produces: `BootstrapStaffSeeder.SeedAsync(CancellationToken)`.
- Produces: `PrintServiceAccountSeeder.SeedAsync(CancellationToken)`.
- Consumes: role/page templates from Task 1 and `BootstrapOptions.PrintService*`.
- Startup order: access catalogs → bootstrap staff → Print Service → other essential catalogs.

- [ ] **Step 1: Replace the old one-owner assertions with failing roster tests**

In `EssentialSeedRulesTests`, replace `WithDemoOff_NoDemoDataIsSeeded`'s staff count of one with the exact human roster count, while keeping all restaurant data counts at zero. Add tests:

```csharp
[Fact]
public async Task BootstrapRoster_HasExactUsersRolesNamesAndPassword()
{
    var expected = new[]
    {
        new { Username = "owner", FullName = "Chủ nhà hàng", Role = Roles.Owner },
        new { Username = "admin", FullName = "Quản trị hệ thống", Role = Roles.AdminVendor },
        new { Username = "manager01", FullName = "Nguyễn Minh Quân", Role = Roles.Manager },
        new { Username = "manager02", FullName = "Trần Thu Hà", Role = Roles.Manager },
        new { Username = "cashier01", FullName = "Lê Thảo Nguyên", Role = Roles.Cashier },
        new { Username = "cashier02", FullName = "Phạm Ngọc Mai", Role = Roles.Cashier },
        new { Username = "order01", FullName = "Nguyễn Hoàng Nam", Role = Roles.OrderStaff },
        new { Username = "order02", FullName = "Trần Khánh Linh", Role = Roles.OrderStaff },
        new { Username = "kitchen01", FullName = "Võ Đức Anh", Role = Roles.KitchenStaff },
        new { Username = "kitchen02", FullName = "Đặng Minh Khoa", Role = Roles.KitchenStaff }
    };

    var actual = await _host.Db.StaffAccounts
        .Where(x => expected.Select(e => e.Username).Contains(x.Username))
        .Select(x => new { x.Username, x.FullName, Role = x.Role.Code, x.PasswordHash })
        .ToListAsync();

    actual.Should().HaveCount(expected.Length);
    foreach (var row in actual)
        BCrypt.Net.BCrypt.Verify("123", row.PasswordHash).Should().BeTrue(row.Username);
}
```

Also assert each user's granted permission codes and page codes are exactly `RolePermissionDefaults.ForRole(role)` and `RolePageDefaults.ForRole(role)`. Assert `print-service` has one permission and zero pages when the test host configures a Print Service password.

- [ ] **Step 2: Add failing create-once mutation tests**

Add a helper on `SeedTestHost` to resolve and call the individual essential seeders. Add a test that:

1. Removes `inventory:view` from `manager01`.
2. Changes `manager01.FullName`, role, and password hash.
3. Runs seeding again.
4. Asserts none of those account-owned values were restored.

Add a separate idempotency assertion that account, permission-grant, and page-grant row counts do not change on an unmodified second run.

- [ ] **Step 3: Run seeding tests and verify RED**

```bash
dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj \
  --filter FullyQualifiedName~EssentialSeedRulesTests
```

Expected: failures because only the old Owner is created, Owner uses the configured password, no Admin/eight staff exist, and AccessSeeder still synchronizes Owner/Rush grants.

- [ ] **Step 4: Implement `BootstrapStaffSeeder`**

Implement a fixed roster array with the ten approved username/full-name/role triples and constant password `123`.

For each roster row:

1. Case-insensitively check whether username exists.
2. If it exists, continue without loading or editing its grants.
3. Resolve the system role; throw a clear seed-order exception if missing.
4. Create the active, unlocked account with BCrypt through `IPasswordHasher`.
5. Save to obtain its ID.
6. Resolve the role's permission/page defaults and insert exactly those grants.

Do not add a post-pass over all roster accounts. Grants are created only in the same branch that creates the account.

- [ ] **Step 5: Extract Print Service and reduce AccessSeeder to catalogs**

Move Print Service creation into `PrintServiceAccountSeeder` while preserving:

- Username from `BootstrapOptions.PrintServiceUsername`.
- Password from `BootstrapOptions.PrintServicePassword`.
- Role `ADMIN_VENDOR`.
- Exactly `print:service_access`.
- No page access.
- Strict no-op if username already exists.

Remove Owner creation/sync, Print Service creation, `BackfillRushPermissionAsync`, `SyncOwnerPermissionsAsync`, and `SyncOwnerPageAccessAsync` from `AccessSeeder`. Remove human Owner fields from `BootstrapOptions`; retain only Print Service fields.

Remove the obsolete Owner password/profile entries from `appsettings.json`, `compose.prod.yaml`, and `scripts/setup-env.sh`. Do not change the Print Service secret handling.

- [ ] **Step 6: Wire startup and tests in the exact order**

Register both new seeders in `DependencyInjection.AddSeeding`. In `Program.cs` call:

```csharp
await accessSeeder.SeedAsync();
await bootstrapStaffSeeder.SeedAsync();
await printServiceAccountSeeder.SeedAsync();
```

before System Lookup, Config, and Rounding seeders. Mirror the same registration/order in `SeedTestHost`; set `PrintServicePassword = "PrintSvc!123"` so its exact grant can be asserted.

- [ ] **Step 7: Run seeding tests and verify GREEN**

```bash
dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj \
  --filter FullyQualifiedName~EssentialSeedRulesTests
```

Expected: exact roster, authentication, grants, Print Service isolation, create-once mutation preservation, and idempotency tests all pass.

- [ ] **Step 8: Commit Task 2 in the backend repository**

```bash
git add src/Rpom.Infrastructure/Database/Seeding/Essential \
  src/Rpom.Infrastructure/Database/Seeding/BootstrapOptions.cs \
  src/Rpom.Infrastructure/DependencyInjection.cs \
  src/Rpom.Api/Program.cs src/Rpom.Api/appsettings.json \
  compose.prod.yaml scripts/setup-env.sh \
  tests/Rpom.Application.Tests/Seeding/SeedTestHost.cs \
  tests/Rpom.Application.Tests/Seeding/EssentialSeedRulesTests.cs
git commit -m "feat(seeding): add create-once bootstrap account roster"
```

---

### Task 3: Remove the duplicate DemoStaff access map and enforce the production demo guard

**Files:**
- Create: `Rpom-backend/src/Rpom.Infrastructure/Database/Seeding/SeedExecutionPolicy.cs`
- Create: `Rpom-backend/tests/Rpom.Application.Tests/Seeding/SeedExecutionPolicyTests.cs`
- Modify: `Rpom-backend/src/Rpom.Infrastructure/Database/Seeding/Demo/DemoStaffSeeder.cs`
- Modify: `Rpom-backend/src/Rpom.Api/Program.cs`
- Modify: `Rpom-backend/compose.prod.yaml`
- Modify: `Rpom-backend/tests/Rpom.Application.Tests/Seeding/DemoSeedRulesTests.cs`

**Interfaces:**
- Produces: `SeedExecutionPolicy.ShouldRunDemo(string environmentName, bool demoEnabled)`.
- Demo staff consumes the same `RolePermissionDefaults` and `RolePageDefaults` as bootstrap.

- [ ] **Step 1: Write failing production-guard tests**

```csharp
[Theory]
[InlineData("Development", true, true)]
[InlineData("Development", false, false)]
[InlineData("Staging", true, true)]
public void NonProduction_ReturnsConfiguredDemoDecision(
    string environment, bool enabled, bool expected)
{
    SeedExecutionPolicy.ShouldRunDemo(environment, enabled).Should().Be(expected);
}

[Fact]
public void Production_WithDemoEnabled_FailsFast()
{
    var act = () => SeedExecutionPolicy.ShouldRunDemo("Production", true);
    act.Should().Throw<InvalidOperationException>()
        .WithMessage("*Seed:Demo=true*Production*");
}
```

Add a Demo seed rule asserting that any bootstrap usernames already present before `DemoStaffSeeder` remain on their canonical grant sets and are not backfilled by the demo seeder.

- [ ] **Step 2: Run focused tests and verify RED**

```bash
dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj \
  --filter "FullyQualifiedName~SeedExecutionPolicyTests|FullyQualifiedName~DemoSeedRulesTests"
```

Expected: missing policy type and/or DemoStaff grant mutation failure.

- [ ] **Step 3: Implement the policy and use it in Program**

`SeedExecutionPolicy.ShouldRunDemo` must throw before resolving/running `DemoDataSeeder` when environment is Production and the flag is true. Otherwise it returns the flag.

Use it in `Program.cs` and set `Seed__Demo: "false"` explicitly under the production API environment in `compose.prod.yaml`.

- [ ] **Step 4: Make DemoStaffSeeder consume canonical templates without touching existing users**

Delete `BuildRolePermissionMap`. Track only accounts inserted during the current call and grant them through `RolePermissionDefaults`/`RolePageDefaults`. Never query all roster usernames for a post-pass. Existing bootstrap `cashier01/02`, `order01/02`, `kitchen01/02`, and `manager01/02` must remain untouched if Demo seeding is accidentally enabled outside Production.

- [ ] **Step 5: Run focused tests and verify GREEN**

```bash
dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj \
  --filter "FullyQualifiedName~SeedExecutionPolicyTests|FullyQualifiedName~DemoSeedRulesTests"
```

- [ ] **Step 6: Commit Task 3 in the backend repository**

```bash
git add src/Rpom.Infrastructure/Database/Seeding/SeedExecutionPolicy.cs \
  src/Rpom.Infrastructure/Database/Seeding/Demo/DemoStaffSeeder.cs \
  src/Rpom.Api/Program.cs compose.prod.yaml \
  tests/Rpom.Application.Tests/Seeding/SeedExecutionPolicyTests.cs \
  tests/Rpom.Application.Tests/Seeding/DemoSeedRulesTests.cs
git commit -m "fix(seeding): isolate demo execution and shared staff defaults"
```

---

### Task 4: Enforce Inventory-specific authorization at API boundaries

**Files:**
- Modify: `Rpom-backend/src/Rpom.Api/Rpom.Api.csproj`
- Modify: `Rpom-backend/tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj`
- Create: `Rpom-backend/tests/Rpom.Application.Tests/Authorization/EndpointAuthorizationContractTests.cs`
- Modify: `Rpom-backend/src/Rpom.Api/Endpoints/Erp/Inventory/GetStockDashboardEndpoint.cs`
- Modify: `Rpom-backend/src/Rpom.Api/Endpoints/Erp/Inventory/ListStockMovementsEndpoint.cs`
- Modify: `Rpom-backend/src/Rpom.Api/Endpoints/Erp/Inventory/CreateStockMovementEndpoint.cs`
- Modify: `Rpom-backend/src/Rpom.Api/Endpoints/System/Lookups/GetStockableItemsEndpoint.cs`
- Modify: `Rpom-backend/src/Rpom.Api/Endpoints/Erp/Items/ListUomConversionsEndpoint.cs`

**Interfaces:**
- Read-only Inventory API metadata uses `Permissions.InventoryView`.
- Stock mutation API metadata uses `Permissions.InventoryManage`.
- Tests can inspect internal Minimal API endpoint types through `InternalsVisibleTo`.

- [ ] **Step 1: Expose API internals to the existing test assembly and add the project reference**

Add `<InternalsVisibleTo Include="Rpom.Application.Tests"/>` to `Rpom.Api.csproj` and a project reference from `Rpom.Application.Tests.csproj` to `src/Rpom.Api/Rpom.Api.csproj`.

- [ ] **Step 2: Write failing endpoint-metadata tests**

Create a helper that maps one `IEndpoint` into a minimal `WebApplication`, reads the resulting `RouteEndpoint`, and returns its single `IAuthorizeData.Policy`.

Add assertions:

```csharp
[Theory]
[InlineData(typeof(GetStockDashboardEndpoint), Permissions.InventoryView)]
[InlineData(typeof(ListStockMovementsEndpoint), Permissions.InventoryView)]
[InlineData(typeof(GetStockableItemsEndpoint), Permissions.InventoryView)]
[InlineData(typeof(ListUomConversionsEndpoint), Permissions.InventoryView)]
[InlineData(typeof(CreateStockMovementEndpoint), Permissions.InventoryManage)]
public void InventoryEndpoints_UseOnlyInventoryPolicies(Type endpointType, string expected)
{
    PolicyFor((IEndpoint)Activator.CreateInstance(endpointType)!).Should().Be(expected);
}
```

Also encode the four Print Service endpoint policies in this contract test to prove they all require `PrintServiceAccess`.

- [ ] **Step 3: Run endpoint contract tests and verify RED**

```bash
dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj \
  --filter FullyQualifiedName~EndpointAuthorizationContractTests
```

Expected: Inventory endpoints report `master_data:view/manage` or authentication-only rather than the new policies.

- [ ] **Step 4: Replace endpoint policies**

Use `Permissions.InventoryView` on the four read/lookup endpoints and `Permissions.InventoryManage` on stock movement creation. Do not broaden unrelated item/UOM mutation endpoints.

- [ ] **Step 5: Run endpoint contract and seeding tests and verify GREEN**

```bash
dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj \
  --filter "FullyQualifiedName~EndpointAuthorizationContractTests|FullyQualifiedName~EssentialSeedRulesTests"
```

- [ ] **Step 6: Commit Task 4 in the backend repository**

```bash
git add src/Rpom.Api/Rpom.Api.csproj \
  src/Rpom.Api/Endpoints/Erp/Inventory \
  src/Rpom.Api/Endpoints/System/Lookups/GetStockableItemsEndpoint.cs \
  src/Rpom.Api/Endpoints/Erp/Items/ListUomConversionsEndpoint.cs \
  tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj \
  tests/Rpom.Application.Tests/Authorization/EndpointAuthorizationContractTests.cs
git commit -m "feat(inventory): authorize stock APIs with scoped permissions"
```

---

### Task 5: Give Schedule its own safe role/staff lookups

**Files:**
- Create: `Rpom-backend/src/Rpom.Api/Endpoints/System/Lookups/GetScheduleAssignableRolesEndpoint.cs`
- Create: `Rpom-backend/src/Rpom.Api/Endpoints/System/Lookups/GetScheduleStaffCandidatesEndpoint.cs`
- Modify: `Rpom-backend/tests/Rpom.Application.Tests/Authorization/EndpointAuthorizationContractTests.cs`
- Modify: `NextERP/lib/api/schedule.ts`
- Modify: `NextERP/components/windows/WinSchedule.tsx`
- Modify: `NextERP/components/schedule/ShiftAssignModal.tsx`

**Interfaces:**
- `GET /api/lookups/schedule-roles` → existing `ListAssignableRoles.Response`, requires `schedule:manage`.
- `GET /api/lookups/schedule-staff?roleId={id}&search={text}` → existing paged staff row shape, requires `schedule:manage`.
- Existing account administration endpoints remain protected by `staff_account:manage`.

- [ ] **Step 1: Add failing endpoint authorization contracts**

Add both new endpoint types to `EndpointAuthorizationContractTests`, expecting `Permissions.ScheduleManage`. Keep explicit tests that `ListStaffAccountsEndpoint` and `ListAssignableRolesEndpoint` still require `Permissions.StaffAccountManage`.

- [ ] **Step 2: Run the contract tests and verify RED**

```bash
dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj \
  --filter FullyQualifiedName~EndpointAuthorizationContractTests
```

Expected: new endpoint types do not exist.

- [ ] **Step 3: Implement the two Schedule lookup endpoints**

Map `/api/lookups/schedule-roles` to `ListAssignableRoles.Query`. Map `/api/lookups/schedule-staff` to `ListStaffAccounts.Query(roleId, search, 1, 200)`. Protect both with `Permissions.ScheduleManage`, use unique endpoint names, and document that they are read-only support for `WinSchedule`.

- [ ] **Step 4: Switch NextERP Schedule away from account-admin endpoints**

Add to `scheduleApi`:

```ts
listAssignableRoles: () =>
  http.get<ListAssignableRolesResponse>("/api/lookups/schedule-roles"),
listStaffCandidates: (roleId: number, search?: string) =>
  http.get<PagedStaffAccounts>("/api/lookups/schedule-staff", {
    params: { roleId, search },
  }),
```

In `WinSchedule`, replace `accessApi.listAssignableRoles()` with `scheduleApi.listAssignableRoles()`. In `ShiftAssignModal`, replace `accessApi.listAccounts(...)` with `scheduleApi.listStaffCandidates(...)`. Remove unused `accessApi` imports.

- [ ] **Step 5: Verify backend contracts and the NextERP production build**

From `Rpom-backend`:

```bash
dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj \
  --filter FullyQualifiedName~EndpointAuthorizationContractTests
```

From `NextERP`:

```bash
npm run build
```

Expected: backend contracts pass and Next.js production build completes with no TypeScript error.

- [ ] **Step 6: Commit backend and frontend changes separately**

Backend:

```bash
git add src/Rpom.Api/Endpoints/System/Lookups/GetScheduleAssignableRolesEndpoint.cs \
  src/Rpom.Api/Endpoints/System/Lookups/GetScheduleStaffCandidatesEndpoint.cs \
  tests/Rpom.Application.Tests/Authorization/EndpointAuthorizationContractTests.cs
git commit -m "feat(schedule): add scoped assignment lookups"
```

NextERP:

```bash
git add lib/api/schedule.ts components/windows/WinSchedule.tsx \
  components/schedule/ShiftAssignModal.tsx
git commit -m "fix(schedule): use schedule-scoped staff lookups"
```

---

### Task 6: Align both active runbook documents with the bootstrap roster

**Files:**
- Modify: `docs/superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md`
- Modify: `docs/superpowers/specs/2026-08-14-isolate-atc-and-operations-kitchens-design.md`

**Interfaces:**
- Runbook Owner login: `owner / 123`.
- Sale cashier: `cashier02 / 123`.
- Preparation/advanced-flow cashier: `cashier01 / 123`.
- ATC/KDS boundary remains `kitchen01/BN` versus `kitchen02/BN2`.

- [ ] **Step 1: Record the failing username scan**

Run from `docs`:

```bash
rg -n 'owner01|cashier03' \
  superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md \
  superpowers/specs/2026-08-14-isolate-atc-and-operations-kitchens-design.md
```

Expected: matches for both obsolete usernames.

- [ ] **Step 2: Update every account reference and prerequisite**

Mechanically replace `owner01` with `owner` and `cashier03` with `cashier01` in both documents. Review surrounding prose so browser/profile descriptions remain correct: `cashier02` stays the main Sale cashier, while `cashier01` owns `CASHIER-OPS`, preparation history, Set Menu verification, merge, and return flows.

Update account checklists to exactly the roster usernames used by the runbook. Do not alter table/item/station isolation or timing.

- [ ] **Step 3: Verify no obsolete or unknown account remains**

```bash
! rg -n 'owner01|cashier03' \
  superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md \
  superpowers/specs/2026-08-14-isolate-atc-and-operations-kitchens-design.md

rg -o '(owner|admin|manager0[12]|cashier0[12]|order0[12]|kitchen0[12]) / 123' \
  superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md \
  superpowers/specs/2026-08-14-isolate-atc-and-operations-kitchens-design.md \
  | sort -u
```

Expected: first command succeeds with no output; second command lists only approved roster usernames.

- [ ] **Step 4: Commit only the two runbook files in the docs repository**

```bash
git add superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md \
  superpowers/specs/2026-08-14-isolate-atc-and-operations-kitchens-design.md
git commit -m "docs: align demo runbook with bootstrap accounts"
```

---

### Task 7: Full verification and handoff

**Files:**
- Verify only; fix only defects caused by Tasks 1–6.

**Interfaces:**
- Backend solution and test suite.
- NextERP production build.
- Seeder/runbook invariants from the approved spec.

- [ ] **Step 1: Run the full backend test suite**

From `Rpom-backend`:

```bash
dotnet test Rpom.slnx
```

Expected: all tests pass. If Docker/Testcontainers is unavailable, report that exact infrastructure blocker and still run all non-container test classes with an exclusion filter.

- [ ] **Step 2: Build the backend and NextERP**

```bash
dotnet build Rpom.slnx --no-restore
```

From `NextERP`:

```bash
npm run build
```

Expected: both builds complete successfully without compilation/type errors.

- [ ] **Step 3: Run final invariant scans**

From `Rpom-backend`:

```bash
! rg -n 'BackfillRushPermissionAsync|BuildRolePermissionMap' \
  src/Rpom.Infrastructure/Database/Seeding

rg -n 'Seed__Demo: "false"' compose.prod.yaml
```

From `docs`:

```bash
! rg -n 'owner01|cashier03' \
  superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md \
  superpowers/specs/2026-08-14-isolate-atc-and-operations-kitchens-design.md
```

Expected: obsolete backfill/duplicate role map and old usernames are absent; production demo flag is explicitly false.

- [ ] **Step 4: Review repository diffs without touching unrelated changes**

Run `git status --short` and `git diff --check` separately in `Rpom-backend`, `NextERP`, and `docs`. Confirm only planned files were committed and pre-existing dirty/untracked files remain untouched.

- [ ] **Step 5: Report the final result**

Report:

- Exact roster created.
- Manager's final permission/page set.
- Print Service's four authorized API operations.
- Create-once behavior proof.
- Production demo guard proof.
- Backend test/build and NextERP build results.
- Updated runbook file paths.
- Explicit note that migration baseline deletion has not been performed by this plan.
