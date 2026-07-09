# Module/Page UI Authorization Implementation Plan

> **Status:** ✅ Implemented — feature present in source code (verified 2026-07-03). Dated design record; source code is the current truth.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a second, navigation-only authorization layer (Module → Page, per-account) so the FE can gate which screens a user may open, served via a bulk `my-menu` endpoint, while existing permissions remain the only server-side gate on actions.

**Architecture:** Mirror the existing `Permission` / `PermissionGroup` / `StaffAccountPermission` triad with a new triad `Module` / `Page` / `StaffAccountPageAccess`. Catalog defined in code (`Modules.cs`, `Pages.cs`) and seeded idempotently by `AccessSeeder`. Three endpoints under the System persona: read own menu, read full grid for an account, replace an account's page grants. Mutation bumps the existing `ACCESS` version scope and writes `AuditLog`.

**Tech Stack:** ASP.NET Core 10, EF Core + Postgres (snake_case naming convention), MediatR (CQRS), FluentValidation, xUnit + FluentAssertions + NSubstitute + Testcontainers.PostgreSql.

**Spec:** `docs/superpowers/specs/2026-06-20-module-page-ui-authorization-design.md`

---

## File Structure

**Domain (`src/Rpom.Domain/Access/`)**
- Create `Module.cs` — catalog entity.
- Create `Page.cs` — catalog entity, belongs to a `Module`.
- Create `StaffAccountPageAccess.cs` — per-account junction.
- Modify `StaffAccount.cs` — add `StaffAccountPageAccesses` navigation.
- Modify `AccessErrors.cs` — add `UnknownPageCode` error.

**Application (`src/Rpom.Application/Access/`)**
- Create `Modules.cs` — module code catalog.
- Create `Pages.cs` — page code catalog.
- Create `RolePageDefaults.cs` — role → default page-code map.
- Modify `Permissions.cs` — add `PageAccessAssign` const.
- Create `GetMyMenu/GetMyMenu.cs` — query handler (current account's accessible tree).
- Create `GetStaffPageAccess/GetStaffPageAccess.cs` — query handler (full grid for an account).
- Create `SetStaffPageAccess/SetStaffPageAccess.cs` — command handler (full-replace grants).
- Modify `Abstraction/Data/IDbContext.cs` — add 3 DbSets.

**Infrastructure (`src/Rpom.Infrastructure/Database/`)**
- Create `Configurations/Access/ModuleConfiguration.cs`
- Create `Configurations/Access/PageConfiguration.cs`
- Create `Configurations/Access/StaffAccountPageAccessConfiguration.cs`
- Modify `ApplicationDbContext.cs` — add 3 DbSets.
- Modify `Seeding/AccessSeeder.cs` — seed modules/pages + grant all pages to bootstrap Owner.
- Create migration `AddModulePageAuthorization`.

**Api (`src/Rpom.Api/Endpoints/System/Access/`)**
- Create `GetMyMenuEndpoint.cs`
- Create `GetStaffPageAccessEndpoint.cs`
- Create `SetStaffPageAccessEndpoint.cs`
- Modify `AccessSeeder` permission catalog (in Infrastructure) to seed `page_access:assign`.

**Tests (`tests/Rpom.Application.Tests/Access/`)**
- Create `PageAccessTests.cs` — handler tests against a real Postgres container.

---

## Task 1: Domain entities for the Module/Page triad

**Files:**
- Create: `src/Rpom.Domain/Access/Module.cs`
- Create: `src/Rpom.Domain/Access/Page.cs`
- Create: `src/Rpom.Domain/Access/StaffAccountPageAccess.cs`
- Modify: `src/Rpom.Domain/Access/StaffAccount.cs`

- [ ] **Step 1: Create `Module.cs`**

Mirror `PermissionGroup` (catalog, no `IsActive`).

```csharp
using Rpom.Domain.Common;

namespace Rpom.Domain.Access;

/// <summary>
///     UI module — top tier of the navigation-access tree (nexterp, cashier, order, kitchen).
///     Catalog only: dev-seeded, not user-editable, does NOT gate API calls (permissions do that).
///     A module is "visible" to an account iff the account has access to ≥1 of its Pages.
/// </summary>
public class Module : Entity
{
    public int Id { get; set; }

    /// <summary>Machine-readable: nexterp, cashier, order, kitchen.</summary>
    public string Code { get; set; } = null!;

    public string Name { get; set; } = null!;
    public short DisplayOrder { get; set; }

    public virtual ICollection<Page> Pages { get; set; } = new List<Page>();
}
```

- [ ] **Step 2: Create `Page.cs`**

Mirror `Permission`. No `Path`, no `IsActive`.

```csharp
using Rpom.Domain.Common;

namespace Rpom.Domain.Access;

/// <summary>
///     UI page — second tier of the navigation-access tree, belongs to one Module.
///     The atomic unit granted to an account via StaffAccountPageAccess (mirrors Permission).
///     FE owns the pageCode → route mapping; BE stores only Code.
/// </summary>
public class Page : Entity
{
    public int Id { get; set; }

    /// <summary>Module-prefixed, globally unique: cashier.tickets, cashier.floor_plan.</summary>
    public string Code { get; set; } = null!;

    public string Name { get; set; } = null!;
    public int ModuleId { get; set; }
    public short DisplayOrder { get; set; }

    public virtual Module Module { get; set; } = null!;

    public virtual ICollection<StaffAccountPageAccess> StaffAccountPageAccesses { get; set; } =
        new List<StaffAccountPageAccess>();
}
```

- [ ] **Step 3: Create `StaffAccountPageAccess.cs`**

Exact mirror of `StaffAccountPermission`.

```csharp
using Rpom.Domain.Common;

namespace Rpom.Domain.Access;

/// <summary>
///     THE page-access assignment table. Direct M:N: account ↔ page.
///     Composite PK (StaffAccountId, PageId). Navigation gate is a single membership test.
///     No "IsGranted" override — assignment exists or it doesn't. Append-only contract.
/// </summary>
public class StaffAccountPageAccess : Entity
{
    public int StaffAccountId { get; set; }
    public int PageId { get; set; }
    public DateTime CreatedAt { get; set; }

    public virtual StaffAccount StaffAccount { get; set; } = null!;
    public virtual Page Page { get; set; } = null!;
}
```

- [ ] **Step 4: Add navigation to `StaffAccount.cs`**

In `src/Rpom.Domain/Access/StaffAccount.cs`, after the existing `StaffAccountPermissions` collection (line 40-41), add:

```csharp
    public virtual ICollection<StaffAccountPageAccess> StaffAccountPageAccesses { get; set; } =
        new List<StaffAccountPageAccess>();
```

- [ ] **Step 5: Build to verify the domain compiles**

Run: `dotnet build src/Rpom.Domain/Rpom.Domain.csproj`
Expected: Build succeeded, 0 errors.

- [ ] **Step 6: Commit**

```bash
git add src/Rpom.Domain/Access/Module.cs src/Rpom.Domain/Access/Page.cs src/Rpom.Domain/Access/StaffAccountPageAccess.cs src/Rpom.Domain/Access/StaffAccount.cs
git commit -m "feat(access): add Module/Page/StaffAccountPageAccess domain entities"
```

---

## Task 2: EF configurations + DbContext wiring

**Files:**
- Create: `src/Rpom.Infrastructure/Database/Configurations/Access/ModuleConfiguration.cs`
- Create: `src/Rpom.Infrastructure/Database/Configurations/Access/PageConfiguration.cs`
- Create: `src/Rpom.Infrastructure/Database/Configurations/Access/StaffAccountPageAccessConfiguration.cs`
- Modify: `src/Rpom.Infrastructure/Database/ApplicationDbContext.cs:26-30`
- Modify: `src/Rpom.Application/Abstraction/Data/IDbContext.cs:26-30`

- [ ] **Step 1: Create `ModuleConfiguration.cs`**

```csharp
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Rpom.Domain.Access;

namespace Rpom.Infrastructure.Database.Configurations.Access;

internal sealed class ModuleConfiguration : IEntityTypeConfiguration<Module>
{
    public void Configure(EntityTypeBuilder<Module> builder)
    {
        builder.HasKey(x => x.Id);

        builder.Property(x => x.Code).IsRequired().HasMaxLength(50);
        builder.Property(x => x.Name).IsRequired().HasMaxLength(200);
        builder.Property(x => x.DisplayOrder).HasDefaultValue((short)0);

        builder.HasIndex(x => x.Code).IsUnique();
    }
}
```

- [ ] **Step 2: Create `PageConfiguration.cs`**

Mirror `PermissionConfiguration`.

```csharp
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Rpom.Domain.Access;

namespace Rpom.Infrastructure.Database.Configurations.Access;

internal sealed class PageConfiguration : IEntityTypeConfiguration<Page>
{
    public void Configure(EntityTypeBuilder<Page> builder)
    {
        builder.HasKey(x => x.Id);

        builder.Property(x => x.Code).IsRequired().HasMaxLength(100);
        builder.Property(x => x.Name).IsRequired().HasMaxLength(200);
        builder.Property(x => x.DisplayOrder).HasDefaultValue((short)0);

        builder.HasIndex(x => x.Code).IsUnique();
        builder.HasIndex(x => x.ModuleId);

        builder.HasOne(x => x.Module)
            .WithMany(x => x.Pages)
            .HasForeignKey(x => x.ModuleId)
            .OnDelete(DeleteBehavior.Cascade);
    }
}
```

- [ ] **Step 3: Create `StaffAccountPageAccessConfiguration.cs`**

Exact mirror of `StaffAccountPermissionConfiguration`.

```csharp
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Rpom.Domain.Access;

namespace Rpom.Infrastructure.Database.Configurations.Access;

internal sealed class StaffAccountPageAccessConfiguration : IEntityTypeConfiguration<StaffAccountPageAccess>
{
    public void Configure(EntityTypeBuilder<StaffAccountPageAccess> builder)
    {
        builder.HasKey(x => new { x.StaffAccountId, x.PageId });

        builder.Property(x => x.CreatedAt).HasDefaultValueSql("now()");

        builder.HasIndex(x => x.PageId).HasDatabaseName("ix_staff_account_page_access_page_id");

        builder.HasOne(x => x.StaffAccount)
            .WithMany(x => x.StaffAccountPageAccesses)
            .HasForeignKey(x => x.StaffAccountId)
            .OnDelete(DeleteBehavior.Cascade);

        builder.HasOne(x => x.Page)
            .WithMany(x => x.StaffAccountPageAccesses)
            .HasForeignKey(x => x.PageId)
            .OnDelete(DeleteBehavior.Cascade);
    }
}
```

- [ ] **Step 4: Add DbSets to `ApplicationDbContext.cs`**

In `src/Rpom.Infrastructure/Database/ApplicationDbContext.cs`, in the Area A block (after line 26 `public DbSet<StaffAccountPermission> StaffAccountPermissions => Set<StaffAccountPermission>();`), add:

```csharp
    public DbSet<Module> Modules => Set<Module>();
    public DbSet<Page> Pages => Set<Page>();
    public DbSet<StaffAccountPageAccess> StaffAccountPageAccesses => Set<StaffAccountPageAccess>();
```

(Configurations are picked up automatically by the existing `ApplyConfigurationsFromAssembly` call at line 109 — no manual registration.)

- [ ] **Step 5: Add DbSets to `IDbContext.cs`**

In `src/Rpom.Application/Abstraction/Data/IDbContext.cs`, in the `// --- Area A: Access (RBAC) ---` block (after line 30 `DbSet<StaffAccountPermission> StaffAccountPermissions { get; }`), add:

```csharp
    DbSet<Module> Modules { get; }
    DbSet<Page> Pages { get; }
    DbSet<StaffAccountPageAccess> StaffAccountPageAccesses { get; }
```

- [ ] **Step 6: Build to verify wiring compiles**

Run: `dotnet build src/Rpom.Infrastructure/Rpom.Infrastructure.csproj`
Expected: Build succeeded, 0 errors.

- [ ] **Step 7: Commit**

```bash
git add src/Rpom.Infrastructure/Database/Configurations/Access/ModuleConfiguration.cs src/Rpom.Infrastructure/Database/Configurations/Access/PageConfiguration.cs src/Rpom.Infrastructure/Database/Configurations/Access/StaffAccountPageAccessConfiguration.cs src/Rpom.Infrastructure/Database/ApplicationDbContext.cs src/Rpom.Application/Abstraction/Data/IDbContext.cs
git commit -m "feat(access): EF config + DbSets for Module/Page/StaffAccountPageAccess"
```

---

## Task 3: Code catalogs (Modules, Pages, RolePageDefaults) + new permission

**Files:**
- Create: `src/Rpom.Application/Access/Modules.cs`
- Create: `src/Rpom.Application/Access/Pages.cs`
- Create: `src/Rpom.Application/Access/RolePageDefaults.cs`
- Modify: `src/Rpom.Application/Access/Permissions.cs:83`

- [ ] **Step 1: Create `Modules.cs`**

```csharp
namespace Rpom.Application.Access;

/// <summary>
///     Module code catalog — top tier of the navigation-access tree. Seeded by AccessSeeder.
///     Codes used as <c>Module.Code</c> column values. Mirrors <see cref="Roles" />.
/// </summary>
public static class Modules
{
    public const string NextErp = "nexterp";
    public const string Cashier = "cashier";
    public const string Order = "order";
    public const string Kitchen = "kitchen";
}
```

- [ ] **Step 2: Create `Pages.cs`**

Codes are module-prefixed and globally unique. This is the initial set from the spec §4.2 (FE confirms final list; adding a page later = a new const + a seed row, no migration).

```csharp
namespace Rpom.Application.Access;

/// <summary>
///     Page code catalog — second tier of the navigation-access tree, grouped by module.
///     Codes used as <c>Page.Code</c> column values, seeded by AccessSeeder. Mirrors
///     <see cref="Permissions" />. FE maps each code to a route; BE stores only the code.
/// </summary>
public static class Pages
{
    // ============ NextERP ============
    public const string NextErpDashboard = "nexterp.dashboard";
    public const string NextErpItems = "nexterp.items";
    public const string NextErpCategories = "nexterp.categories";
    public const string NextErpMenu = "nexterp.menu";
    public const string NextErpPriceTables = "nexterp.price_tables";
    public const string NextErpDiscountPolicies = "nexterp.discount_policies";
    public const string NextErpAreasTables = "nexterp.areas_tables";
    public const string NextErpCounters = "nexterp.counters";
    public const string NextErpShifts = "nexterp.shifts";
    public const string NextErpKitchenStations = "nexterp.kitchen_stations";
    public const string NextErpInventory = "nexterp.inventory";
    public const string NextErpStaffAccounts = "nexterp.staff_accounts";
    public const string NextErpRolesPermissions = "nexterp.roles_permissions";
    public const string NextErpConfig = "nexterp.config";
    public const string NextErpReports = "nexterp.reports";

    // ============ Cashier ============
    public const string CashierFloorPlan = "cashier.floor_plan";
    public const string CashierTickets = "cashier.tickets";
    public const string CashierPayment = "cashier.payment";
    public const string CashierCashDrawer = "cashier.cash_drawer";

    // ============ Order ============
    public const string OrderFloorPlan = "order.floor_plan";
    public const string OrderTickets = "order.tickets";
    public const string OrderMenu = "order.menu";

    // ============ Kitchen ============
    public const string KitchenKds = "kitchen.kds";
    public const string KitchenStations = "kitchen.stations";
    public const string KitchenIngredients = "kitchen.ingredients";
}
```

- [ ] **Step 3: Create `RolePageDefaults.cs`**

Static map role → default page codes. Used by the "reset to role default" path of the assign endpoint, and later by `CreateStaffAccount`.

```csharp
namespace Rpom.Application.Access;

/// <summary>
///     Default page-access template per role. NOT a runtime gate — a convenience
///     default applied when resetting an account's page access (and, later, when
///     creating a new account). Owner is intentionally omitted: the bootstrap Owner
///     is seeded with ALL pages by AccessSeeder, and custom roles get an empty default.
/// </summary>
public static class RolePageDefaults
{
    public static readonly IReadOnlyDictionary<string, IReadOnlyList<string>> ByRole =
        new Dictionary<string, IReadOnlyList<string>>
        {
            [Roles.Manager] = new[]
            {
                Pages.NextErpDashboard, Pages.NextErpItems, Pages.NextErpCategories,
                Pages.NextErpMenu, Pages.NextErpPriceTables, Pages.NextErpDiscountPolicies,
                Pages.NextErpAreasTables, Pages.NextErpCounters, Pages.NextErpShifts,
                Pages.NextErpKitchenStations, Pages.NextErpInventory, Pages.NextErpStaffAccounts,
                Pages.NextErpRolesPermissions, Pages.NextErpConfig, Pages.NextErpReports,
                Pages.CashierFloorPlan, Pages.CashierTickets, Pages.CashierPayment,
                Pages.CashierCashDrawer
            },
            [Roles.Cashier] = new[]
            {
                Pages.CashierFloorPlan, Pages.CashierTickets, Pages.CashierPayment,
                Pages.CashierCashDrawer
            },
            [Roles.OrderStaff] = new[]
            {
                Pages.OrderFloorPlan, Pages.OrderTickets, Pages.OrderMenu
            },
            [Roles.KitchenStaff] = new[]
            {
                Pages.KitchenKds, Pages.KitchenStations, Pages.KitchenIngredients
            }
        };

    /// <summary>Default page codes for a role, or empty if the role has no template.</summary>
    public static IReadOnlyList<string> ForRole(string roleCode) =>
        ByRole.TryGetValue(roleCode, out IReadOnlyList<string>? pages)
            ? pages
            : Array.Empty<string>();
}
```

- [ ] **Step 4: Add `PageAccessAssign` permission**

In `src/Rpom.Application/Access/Permissions.cs`, in the Access Control block (after line 83 `public const string PermissionAssign = "permission:assign";`), add:

```csharp
    public const string PageAccessAssign = "page_access:assign";
```

- [ ] **Step 5: Build**

Run: `dotnet build src/Rpom.Application/Rpom.Application.csproj`
Expected: Build succeeded, 0 errors.

- [ ] **Step 6: Commit**

```bash
git add src/Rpom.Application/Access/Modules.cs src/Rpom.Application/Access/Pages.cs src/Rpom.Application/Access/RolePageDefaults.cs src/Rpom.Application/Access/Permissions.cs
git commit -m "feat(access): module/page code catalogs + page_access:assign permission"
```

---

## Task 4: Seed modules/pages + new permission + grant all pages to bootstrap Owner

**Files:**
- Modify: `src/Rpom.Infrastructure/Database/Seeding/AccessSeeder.cs`

- [ ] **Step 1: Add the new permission to the catalog array**

In `SeedPermissionsAsync`, in the `catalog` array, after the line for `Permissions.PermissionAssign` (currently line 141), add:

```csharp
            (Permissions.PageAccessAssign, "Assign page access to accounts", PermissionGroups.Access),
```

- [ ] **Step 2: Add module/page seed calls to `SeedAsync`**

In `SeedAsync`, between `await SeedPermissionsAsync(...)` and `await SeedRolesAsync(...)` (line 36-37), add two calls:

```csharp
        await SeedModulesAsync(db, cancellationToken);
        await SeedPagesAsync(db, cancellationToken);
```

So the body reads:

```csharp
        await SeedPermissionGroupsAsync(db, cancellationToken);
        await SeedPermissionsAsync(db, cancellationToken);
        await SeedModulesAsync(db, cancellationToken);
        await SeedPagesAsync(db, cancellationToken);
        await SeedRolesAsync(db, clock, cancellationToken);
        await SeedBootstrapOwnerAsync(db, passwordHasher, clock, cancellationToken);
```

- [ ] **Step 3: Add `SeedModulesAsync` method**

Add after `SeedPermissionsAsync` (before the `// ----- Step 3: Roles` region). Add the `using Rpom.Domain.Access;` is already present at the top.

```csharp
    // ----- Step 2b: Modules ---------------------------------------------------

    private static async Task SeedModulesAsync(ApplicationDbContext db, CancellationToken ct)
    {
        var modules = new (string Code, string Name, short Order)[]
        {
            (Modules.NextErp, "NextERP", 10),
            (Modules.Cashier, "Cashier", 20),
            (Modules.Order, "Order", 30),
            (Modules.Kitchen, "Kitchen", 40)
        };

        var existing = (await db.Modules.Select(x => x.Code).ToListAsync(ct)).ToHashSet();

        foreach ((string Code, string Name, short Order) m in modules)
        {
            if (existing.Contains(m.Code))
            {
                continue;
            }

            db.Modules.Add(new Module { Code = m.Code, Name = m.Name, DisplayOrder = m.Order });
        }

        await db.SaveChangesAsync(ct);
    }
```

- [ ] **Step 4: Add `SeedPagesAsync` method**

Add right after `SeedModulesAsync`. The catalog maps each page code to its module code; `ModuleId` resolved from seeded modules.

```csharp
    // ----- Step 2c: Pages -----------------------------------------------------

    private static async Task SeedPagesAsync(ApplicationDbContext db, CancellationToken ct)
    {
        Dictionary<string, int> moduleIdByCode =
            await db.Modules.ToDictionaryAsync(x => x.Code, x => x.Id, ct);

        var catalog = new (string Code, string Name, string Module)[]
        {
            (Pages.NextErpDashboard, "Dashboard", Modules.NextErp),
            (Pages.NextErpItems, "Items", Modules.NextErp),
            (Pages.NextErpCategories, "Categories", Modules.NextErp),
            (Pages.NextErpMenu, "Menu", Modules.NextErp),
            (Pages.NextErpPriceTables, "Price Tables", Modules.NextErp),
            (Pages.NextErpDiscountPolicies, "Discount Policies", Modules.NextErp),
            (Pages.NextErpAreasTables, "Areas & Tables", Modules.NextErp),
            (Pages.NextErpCounters, "Counters", Modules.NextErp),
            (Pages.NextErpShifts, "Shifts", Modules.NextErp),
            (Pages.NextErpKitchenStations, "Kitchen Stations", Modules.NextErp),
            (Pages.NextErpInventory, "Inventory", Modules.NextErp),
            (Pages.NextErpStaffAccounts, "Staff Accounts", Modules.NextErp),
            (Pages.NextErpRolesPermissions, "Roles & Permissions", Modules.NextErp),
            (Pages.NextErpConfig, "Configuration", Modules.NextErp),
            (Pages.NextErpReports, "Reports", Modules.NextErp),

            (Pages.CashierFloorPlan, "Floor Plan", Modules.Cashier),
            (Pages.CashierTickets, "Tickets", Modules.Cashier),
            (Pages.CashierPayment, "Payment", Modules.Cashier),
            (Pages.CashierCashDrawer, "Cash Drawer", Modules.Cashier),

            (Pages.OrderFloorPlan, "Floor Plan", Modules.Order),
            (Pages.OrderTickets, "Tickets", Modules.Order),
            (Pages.OrderMenu, "Menu", Modules.Order),

            (Pages.KitchenKds, "Kitchen Display", Modules.Kitchen),
            (Pages.KitchenStations, "Stations", Modules.Kitchen),
            (Pages.KitchenIngredients, "Ingredients", Modules.Kitchen)
        };

        var existing = (await db.Pages.Select(x => x.Code).ToListAsync(ct)).ToHashSet();

        short order = 0;
        foreach ((string Code, string Name, string Module) p in catalog)
        {
            if (existing.Contains(p.Code))
            {
                order++;
                continue;
            }

            db.Pages.Add(new Page
            {
                Code = p.Code,
                Name = p.Name,
                ModuleId = moduleIdByCode[p.Module],
                DisplayOrder = order++
            });
        }

        await db.SaveChangesAsync(ct);
    }
```

- [ ] **Step 5: Grant all pages to a freshly-created bootstrap Owner**

In `SeedBootstrapOwnerAsync`, after the block that grants every permission to the new Owner (after line 272 `await db.SaveChangesAsync(ct);` that follows the permission loop, and before the `logger.LogInformation` call), add a page-grant block:

```csharp
        // Grant every page to bootstrap Owner (full navigation access).
        List<int> allPageIds = await db.Pages.Select(x => x.Id).ToListAsync(ct);
        foreach (int pageId in allPageIds)
        {
            db.StaffAccountPageAccesses.Add(new StaffAccountPageAccess
            {
                StaffAccountId = owner.Id,
                PageId = pageId,
                CreatedAt = now
            });
        }

        await db.SaveChangesAsync(ct);
```

- [ ] **Step 6: Sync pages for an existing bootstrap Owner on restart**

In `SeedBootstrapOwnerAsync`, the early-return branch for an existing owner currently calls `await SyncOwnerPermissionsAsync(...)` then `return`. Update that branch to also sync pages:

Find (around line 232-235):

```csharp
        if (owner is not null)
        {
            // Sync: ensure existing bootstrap Owner has every permission newly added
            // to the catalog (e.g. when devs add a new permission code between releases).
            await SyncOwnerPermissionsAsync(db, owner.Id, clock.UtcNow, ct);
            return;
        }
```

Replace the body with:

```csharp
        if (owner is not null)
        {
            // Sync: ensure existing bootstrap Owner has every permission newly added
            // to the catalog (e.g. when devs add a new permission code between releases).
            await SyncOwnerPermissionsAsync(db, owner.Id, clock.UtcNow, ct);
            await SyncOwnerPageAccessAsync(db, owner.Id, clock.UtcNow, ct);
            return;
        }
```

- [ ] **Step 7: Add `SyncOwnerPageAccessAsync` method**

Add right after the existing `SyncOwnerPermissionsAsync` method (mirror it exactly):

```csharp
    /// <summary>
    ///     Idempotent page-access sync — grants every Page row that the bootstrap
    ///     Owner doesn't already have. Used on app restart to pick up newly added pages.
    /// </summary>
    private static async Task SyncOwnerPageAccessAsync(
        ApplicationDbContext db, int ownerId, DateTime now, CancellationToken ct)
    {
        List<int> allPageIds = await db.Pages.Select(x => x.Id).ToListAsync(ct);
        var grantedIds = (await db.StaffAccountPageAccesses
            .Where(x => x.StaffAccountId == ownerId)
            .Select(x => x.PageId)
            .ToListAsync(ct)).ToHashSet();

        foreach (int pageId in allPageIds)
        {
            if (grantedIds.Contains(pageId))
            {
                continue;
            }

            db.StaffAccountPageAccesses.Add(new StaffAccountPageAccess
            {
                StaffAccountId = ownerId,
                PageId = pageId,
                CreatedAt = now
            });
        }

        await db.SaveChangesAsync(ct);
    }
```

- [ ] **Step 8: Build**

Run: `dotnet build src/Rpom.Infrastructure/Rpom.Infrastructure.csproj`
Expected: Build succeeded, 0 errors.

- [ ] **Step 9: Commit**

```bash
git add src/Rpom.Infrastructure/Database/Seeding/AccessSeeder.cs
git commit -m "feat(access): seed modules/pages + grant all pages to bootstrap Owner"
```

---

## Task 5: Migration

**Files:**
- Create: `src/Rpom.Infrastructure/Database/Migrations/*_AddModulePageAuthorization.cs` (generated)

- [ ] **Step 1: Generate the migration**

Run:
```bash
dotnet ef migrations add AddModulePageAuthorization --project src/Rpom.Infrastructure --startup-project src/Rpom.Api
```
Expected: A new `*_AddModulePageAuthorization.cs` + `.Designer.cs` created under `src/Rpom.Infrastructure/Database/Migrations/`.

- [ ] **Step 2: Review the generated migration**

Open the generated `*_AddModulePageAuthorization.cs`. Confirm `Up()` creates three tables (snake_case names: `module`, `page`, `staff_account_page_access`), with:
- `page` FK → `module` (cascade),
- `staff_account_page_access` composite PK (`staff_account_id`, `page_id`), FKs → `staff_account` and `page` (cascade),
- unique index on `module.code` and `page.code`,
- index `ix_staff_account_page_access_page_id`.

Confirm `Down()` drops all three. There are **no** new NOT NULL columns on existing tables, so no data backfill concern.

- [ ] **Step 3: Build to confirm the migration compiles**

Run: `dotnet build src/Rpom.Infrastructure/Rpom.Infrastructure.csproj`
Expected: Build succeeded, 0 errors.

- [ ] **Step 4: Commit**

```bash
git add src/Rpom.Infrastructure/Database/Migrations/
git commit -m "feat(access): migration AddModulePageAuthorization"
```

---

## Task 6: `GetMyMenu` query handler + endpoint (with test)

**Files:**
- Create: `src/Rpom.Application/Access/GetMyMenu/GetMyMenu.cs`
- Create: `src/Rpom.Api/Endpoints/System/Access/GetMyMenuEndpoint.cs`
- Test: `tests/Rpom.Application.Tests/Access/PageAccessTests.cs`

- [ ] **Step 1: Create the test file with the harness + first failing test**

This sets up a Postgres container (mirror `ConfigValueHandlerTests`). The first test asserts `GetMyMenu` returns only modules/pages the account is granted.

Create `tests/Rpom.Application.Tests/Access/PageAccessTests.cs`:

```csharp
using FluentAssertions;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Migrations;
using NSubstitute;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.User;
using Rpom.Application.Abstraction.Versioning;
using Rpom.Application.Access;
using Rpom.Application.Access.GetMyMenu;
using Rpom.Application.Access.GetStaffPageAccess;
using Rpom.Application.Access.SetStaffPageAccess;
using Rpom.Domain.Access;
using Rpom.Infrastructure.Database;
using Testcontainers.PostgreSql;

namespace Rpom.Application.Tests.Access;

public sealed class PageAccessTests : IAsyncLifetime
{
    private readonly PostgreSqlContainer _db =
        new PostgreSqlBuilder().WithImage("pgvector/pgvector:pg17").Build();
    private ApplicationDbContext _ctx = null!;
    private int _cashierStaffId;
    private int _emptyStaffId;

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
        var role = new Role { Code = Roles.Cashier, Name = "Cashier", IsSystemRole = true, IsActive = true, CreatedAt = now, UpdatedAt = now };

        var cashierModule = new Module { Code = Modules.Cashier, Name = "Cashier", DisplayOrder = 20 };
        var kitchenModule = new Module { Code = Modules.Kitchen, Name = "Kitchen", DisplayOrder = 40 };
        var pTickets = new Page { Code = Pages.CashierTickets, Name = "Tickets", Module = cashierModule, DisplayOrder = 1 };
        var pPayment = new Page { Code = Pages.CashierPayment, Name = "Payment", Module = cashierModule, DisplayOrder = 2 };
        var pKds = new Page { Code = Pages.KitchenKds, Name = "Kitchen Display", Module = kitchenModule, DisplayOrder = 1 };

        var cashier = new StaffAccount { Username = "c", PasswordHash = "x", FullName = "Cashier", Role = role, IsActive = true, IsLocked = false, CreatedAt = now, UpdatedAt = now };
        var empty = new StaffAccount { Username = "e", PasswordHash = "x", FullName = "Empty", Role = role, IsActive = true, IsLocked = false, CreatedAt = now, UpdatedAt = now };

        _ctx.AddRange(role, cashierModule, kitchenModule, pTickets, pPayment, pKds, cashier, empty);
        await _ctx.SaveChangesAsync();

        // Cashier granted only the two cashier pages (NOT the kitchen page).
        _ctx.StaffAccountPageAccesses.Add(new StaffAccountPageAccess { StaffAccountId = cashier.Id, PageId = pTickets.Id, CreatedAt = now });
        _ctx.StaffAccountPageAccesses.Add(new StaffAccountPageAccess { StaffAccountId = cashier.Id, PageId = pPayment.Id, CreatedAt = now });
        await _ctx.SaveChangesAsync();

        _cashierStaffId = cashier.Id;
        _emptyStaffId = empty.Id;
    }

    public async Task DisposeAsync()
    {
        await _ctx.DisposeAsync();
        await _db.DisposeAsync();
    }

    [Fact]
    public async Task GetMyMenu_ReturnsOnlyGrantedModulesAndPages()
    {
        var handler = new GetMyMenu.Handler(_ctx, Staff(_cashierStaffId));

        var result = await handler.Handle(new GetMyMenu.Query(), CancellationToken.None);

        result.IsSuccess.Should().BeTrue();
        result.Value.Modules.Should().ContainSingle();
        GetMyMenu.ModuleNode module = result.Value.Modules[0];
        module.Code.Should().Be(Modules.Cashier);
        module.Pages.Select(p => p.Code).Should().BeEquivalentTo(new[] { Pages.CashierTickets, Pages.CashierPayment });
    }

    [Fact]
    public async Task GetMyMenu_EmptyAccount_ReturnsNoModules()
    {
        var handler = new GetMyMenu.Handler(_ctx, Staff(_emptyStaffId));

        var result = await handler.Handle(new GetMyMenu.Query(), CancellationToken.None);

        result.IsSuccess.Should().BeTrue();
        result.Value.Modules.Should().BeEmpty();
    }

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
}
```

> Note: `Clock()` and `Version()` helpers are unused until Task 8 — they are included now to keep the harness complete and avoid editing the helper region twice. The C# compiler does not error on unused private static methods (at most a warning), so the file compiles.

- [ ] **Step 2: Run the tests to verify they fail to compile (handler doesn't exist yet)**

Run: `dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj --filter "FullyQualifiedName~PageAccessTests"`
Expected: BUILD FAILS — `GetMyMenu`, `GetStaffPageAccess`, `SetStaffPageAccess` not found. (We implement `GetMyMenu` now; the other two namespaces resolve in Tasks 7-8.)

- [ ] **Step 3: Create `GetMyMenu.cs`**

```csharp
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Application.Abstraction.User;
using Rpom.Domain.Common;

namespace Rpom.Application.Access.GetMyMenu;

public static class GetMyMenu
{
    public sealed record Query : IQuery<Response>;

    public sealed record Response(IReadOnlyList<ModuleNode> Modules);

    public sealed record ModuleNode(
        string Code,
        string Name,
        short DisplayOrder,
        IReadOnlyList<PageNode> Pages);

    public sealed record PageNode(string Code, string Name, short DisplayOrder);

    internal sealed class Handler(IDbContext db, ICurrentStaff currentStaff)
        : IQueryHandler<Query, Response>
    {
        public async Task<Result<Response>> Handle(Query request, CancellationToken ct)
        {
            int staffId = currentStaff.StaffAccountId;

            // Pages granted to this account, with their module — projected flat then grouped.
            var rows = await db.StaffAccountPageAccesses
                .Where(spa => spa.StaffAccountId == staffId)
                .Select(spa => new
                {
                    ModuleCode = spa.Page.Module.Code,
                    ModuleName = spa.Page.Module.Name,
                    ModuleOrder = spa.Page.Module.DisplayOrder,
                    PageCode = spa.Page.Code,
                    PageName = spa.Page.Name,
                    PageOrder = spa.Page.DisplayOrder
                })
                .ToListAsync(ct);

            var modules = rows
                .GroupBy(r => new { r.ModuleCode, r.ModuleName, r.ModuleOrder })
                .OrderBy(g => g.Key.ModuleOrder)
                .Select(g => new ModuleNode(
                    g.Key.ModuleCode,
                    g.Key.ModuleName,
                    g.Key.ModuleOrder,
                    g.OrderBy(p => p.PageOrder)
                        .Select(p => new PageNode(p.PageCode, p.PageName, p.PageOrder))
                        .ToList()))
                .ToList();

            return Result.Success(new Response(modules));
        }
    }
}
```

- [ ] **Step 4: Create `GetMyMenuEndpoint.cs`**

```csharp
using MediatR;
using Rpom.Api.Results;
using Rpom.Application.Access.GetMyMenu;
using Rpom.Domain.Common;

namespace Rpom.Api.Endpoints.System.Access;

internal sealed class GetMyMenuEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapGet("api/access/my-menu", async (ISender sender, CancellationToken ct) =>
            {
                Result<GetMyMenu.Response> result = await sender.Send(new GetMyMenu.Query(), ct);
                return result.MatchOk();
            })
            .RequireAuthorization()
            .WithTags("Access")
            .WithName("GetMyMenu")
            .Produces<ApiResult<GetMyMenu.Response>>()
            .WithSummary("Return the module/page navigation tree the current account can access.")
            .WithDescription(
                "Request: none (Bearer token). Response: 200 OK — JSON GetMyMenu.Response (modules → pages). "
                + "Source for FE sidebar + route guard.");
    }
}
```

- [ ] **Step 5: Run the two `GetMyMenu` tests**

Run: `dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj --filter "FullyQualifiedName~PageAccessTests.GetMyMenu"`
Expected: Still FAILS TO BUILD because `GetStaffPageAccess`/`SetStaffPageAccess` usings in the test file are unresolved. This is expected — those handlers come in Tasks 7-8. Do not try to fix by deleting the usings.

> Build-gating note: because the test file references all three handlers, the test project won't build until Task 8. To verify `GetMyMenu` in isolation now, build the two production projects instead:

Run: `dotnet build src/Rpom.Application/Rpom.Application.csproj && dotnet build src/Rpom.Api/Rpom.Api.csproj`
Expected: Build succeeded, 0 errors.

- [ ] **Step 6: Commit**

```bash
git add src/Rpom.Application/Access/GetMyMenu/ src/Rpom.Api/Endpoints/System/Access/GetMyMenuEndpoint.cs tests/Rpom.Application.Tests/Access/PageAccessTests.cs
git commit -m "feat(access): GetMyMenu query + endpoint"
```

---

## Task 7: `GetStaffPageAccess` query handler + endpoint (full grid)

**Files:**
- Create: `src/Rpom.Application/Access/GetStaffPageAccess/GetStaffPageAccess.cs`
- Create: `src/Rpom.Api/Endpoints/System/Access/GetStaffPageAccessEndpoint.cs`
- Test: append to `tests/Rpom.Application.Tests/Access/PageAccessTests.cs`

- [ ] **Step 1: Add a failing test**

Append this `[Fact]` inside the `PageAccessTests` class (after the `GetMyMenu_EmptyAccount_...` test):

```csharp
    [Fact]
    public async Task GetStaffPageAccess_ReturnsFullCatalogWithGrantedFlags()
    {
        var handler = new GetStaffPageAccess.Handler(_ctx);

        var result = await handler.Handle(
            new GetStaffPageAccess.Query(_cashierStaffId), CancellationToken.None);

        result.IsSuccess.Should().BeTrue();

        // Full catalog: both modules present, all pages listed.
        result.Value.Modules.Should().HaveCount(2);
        var allPages = result.Value.Modules.SelectMany(m => m.Pages).ToList();
        allPages.Should().HaveCount(3);

        // Granted flags reflect the cashier's two grants only.
        allPages.Single(p => p.Code == Pages.CashierTickets).Granted.Should().BeTrue();
        allPages.Single(p => p.Code == Pages.CashierPayment).Granted.Should().BeTrue();
        allPages.Single(p => p.Code == Pages.KitchenKds).Granted.Should().BeFalse();
    }

    [Fact]
    public async Task GetStaffPageAccess_UnknownAccount_NotFound()
    {
        var handler = new GetStaffPageAccess.Handler(_ctx);

        var result = await handler.Handle(
            new GetStaffPageAccess.Query(999999), CancellationToken.None);

        result.IsFailure.Should().BeTrue();
        result.Error.Code.Should().Be("Access.StaffNotFound");
    }
```

- [ ] **Step 2: Create `GetStaffPageAccess.cs`**

```csharp
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Domain.Access;
using Rpom.Domain.Common;

namespace Rpom.Application.Access.GetStaffPageAccess;

public static class GetStaffPageAccess
{
    public sealed record Query(int StaffAccountId) : IQuery<Response>;

    public sealed record Response(IReadOnlyList<ModuleGroup> Modules);

    public sealed record ModuleGroup(string Code, string Name, IReadOnlyList<PageRow> Pages);

    public sealed record PageRow(string Code, string Name, bool Granted);

    internal sealed class Handler(IDbContext db) : IQueryHandler<Query, Response>
    {
        public async Task<Result<Response>> Handle(Query request, CancellationToken ct)
        {
            bool exists = await db.StaffAccounts
                .AnyAsync(x => x.Id == request.StaffAccountId, ct);
            if (!exists)
            {
                return Result.Failure<Response>(AccessErrors.StaffNotFound);
            }

            var grantedPageIds = (await db.StaffAccountPageAccesses
                .Where(x => x.StaffAccountId == request.StaffAccountId)
                .Select(x => x.PageId)
                .ToListAsync(ct)).ToHashSet();

            var modules = await db.Modules
                .OrderBy(m => m.DisplayOrder)
                .Select(m => new
                {
                    m.Code,
                    m.Name,
                    Pages = m.Pages
                        .OrderBy(p => p.DisplayOrder)
                        .Select(p => new { p.Id, p.Code, p.Name })
                        .ToList()
                })
                .ToListAsync(ct);

            var response = new Response(modules
                .Select(m => new ModuleGroup(
                    m.Code,
                    m.Name,
                    m.Pages
                        .Select(p => new PageRow(p.Code, p.Name, grantedPageIds.Contains(p.Id)))
                        .ToList()))
                .ToList());

            return Result.Success(response);
        }
    }
}
```

- [ ] **Step 3: Create `GetStaffPageAccessEndpoint.cs`**

```csharp
using MediatR;
using Rpom.Api.Results;
using Rpom.Application.Access;
using Rpom.Application.Access.GetStaffPageAccess;
using Rpom.Domain.Common;

namespace Rpom.Api.Endpoints.System.Access;

internal sealed class GetStaffPageAccessEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapGet("api/access/staff-accounts/{id:int}/page-access",
                async (int id, ISender sender, CancellationToken ct) =>
                {
                    Result<GetStaffPageAccess.Response> result =
                        await sender.Send(new GetStaffPageAccess.Query(id), ct);
                    return result.MatchOk();
                })
            .RequireAuthorization(Permissions.PageAccessAssign)
            .WithTags("Access")
            .WithName("GetStaffPageAccess")
            .Produces<ApiResult<GetStaffPageAccess.Response>>()
            .ProducesProblem(StatusCodes.Status404NotFound)
            .WithSummary("Return the full module/page catalog with granted flags for an account.")
            .WithDescription(
                "Request: route id (int). Response: 200 OK — JSON GetStaffPageAccess.Response "
                + "(every module/page, each flagged granted for the target account). 404 if account not found.");
    }
}
```

- [ ] **Step 4: Build production projects**

Run: `dotnet build src/Rpom.Application/Rpom.Application.csproj && dotnet build src/Rpom.Api/Rpom.Api.csproj`
Expected: Build succeeded, 0 errors. (Test project still won't build until Task 8 adds `SetStaffPageAccess`.)

- [ ] **Step 5: Commit**

```bash
git add src/Rpom.Application/Access/GetStaffPageAccess/ src/Rpom.Api/Endpoints/System/Access/GetStaffPageAccessEndpoint.cs tests/Rpom.Application.Tests/Access/PageAccessTests.cs
git commit -m "feat(access): GetStaffPageAccess query + endpoint"
```

---

## Task 8: `SetStaffPageAccess` command handler + endpoint (full-replace + audit + version bump)

**Files:**
- Modify: `src/Rpom.Domain/Access/AccessErrors.cs`
- Create: `src/Rpom.Application/Access/SetStaffPageAccess/SetStaffPageAccess.cs`
- Create: `src/Rpom.Api/Endpoints/System/Access/SetStaffPageAccessEndpoint.cs`
- Test: append to `tests/Rpom.Application.Tests/Access/PageAccessTests.cs`

- [ ] **Step 1: Add `UnknownPageCode` error**

In `src/Rpom.Domain/Access/AccessErrors.cs`, before the closing brace, add:

```csharp

    public static readonly Error UnknownPageCode = Error.BadRequest(
        "Access.UnknownPageCode",
        "Mã trang không hợp lệ.");
```

- [ ] **Step 2: Add failing tests**

Append these `[Fact]` methods inside `PageAccessTests`:

```csharp
    [Fact]
    public async Task SetStaffPageAccess_FullReplace_AddsAndRemoves()
    {
        var handler = new SetStaffPageAccess.Handler(_ctx, Staff(_cashierStaffId), Clock(), Version());

        // Cashier currently has {tickets, payment}. Replace with {payment, kds}.
        var result = await handler.Handle(
            new SetStaffPageAccess.Command(
                _cashierStaffId,
                new[] { Pages.CashierPayment, Pages.KitchenKds }),
            CancellationToken.None);

        result.IsSuccess.Should().BeTrue();
        result.Value.GrantedPageCodes.Should().BeEquivalentTo(new[] { Pages.CashierPayment, Pages.KitchenKds });

        var persisted = await _ctx.StaffAccountPageAccesses
            .Where(x => x.StaffAccountId == _cashierStaffId)
            .Select(x => x.Page.Code)
            .ToListAsync();
        persisted.Should().BeEquivalentTo(new[] { Pages.CashierPayment, Pages.KitchenKds });
    }

    [Fact]
    public async Task SetStaffPageAccess_UnknownPageCode_Fails()
    {
        var handler = new SetStaffPageAccess.Handler(_ctx, Staff(_cashierStaffId), Clock(), Version());

        var result = await handler.Handle(
            new SetStaffPageAccess.Command(_cashierStaffId, new[] { "does.not.exist" }),
            CancellationToken.None);

        result.IsFailure.Should().BeTrue();
        result.Error.Code.Should().Be("Access.UnknownPageCode");
    }

    [Fact]
    public async Task SetStaffPageAccess_UnknownAccount_NotFound()
    {
        var handler = new SetStaffPageAccess.Handler(_ctx, Staff(_cashierStaffId), Clock(), Version());

        var result = await handler.Handle(
            new SetStaffPageAccess.Command(999999, new[] { Pages.CashierPayment }),
            CancellationToken.None);

        result.IsFailure.Should().BeTrue();
        result.Error.Code.Should().Be("Access.StaffNotFound");
    }

    [Fact]
    public async Task SetStaffPageAccess_BumpsAccessVersion()
    {
        var version = Version();
        var handler = new SetStaffPageAccess.Handler(_ctx, Staff(_cashierStaffId), Clock(), version);

        await handler.Handle(
            new SetStaffPageAccess.Command(_cashierStaffId, new[] { Pages.CashierPayment }),
            CancellationToken.None);

        await version.Received(1).BumpAsync(
            VersionScopes.Access, Arg.Any<string>(), Arg.Any<CancellationToken>());
    }
```

- [ ] **Step 3: Create `SetStaffPageAccess.cs`**

Full-replace semantics: validate account exists, resolve page codes to ids (fail on unknown), diff current vs requested, add/remove rows, write AuditLog, save, then bump ACCESS.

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

namespace Rpom.Application.Access.SetStaffPageAccess;

public static class SetStaffPageAccess
{
    public sealed record Command(
        int StaffAccountId,
        IReadOnlyList<string> PageCodes) : ICommand<Response>;

    public sealed record Response(int StaffAccountId, IReadOnlyList<string> GrantedPageCodes);

    internal sealed class Validator : AbstractValidator<Command>
    {
        public Validator()
        {
            RuleFor(x => x.StaffAccountId).GreaterThan(0);
            RuleFor(x => x.PageCodes).NotNull();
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

            // Distinct requested codes → resolve to page ids; any unknown code fails the whole op.
            var requestedCodes = request.PageCodes.Distinct().ToList();
            Dictionary<string, int> pageIdByCode = await db.Pages
                .Where(p => requestedCodes.Contains(p.Code))
                .ToDictionaryAsync(p => p.Code, p => p.Id, ct);

            if (pageIdByCode.Count != requestedCodes.Count)
            {
                return Result.Failure<Response>(AccessErrors.UnknownPageCode);
            }

            var requestedIds = pageIdByCode.Values.ToHashSet();

            List<StaffAccountPageAccess> current = await db.StaffAccountPageAccesses
                .Where(x => x.StaffAccountId == request.StaffAccountId)
                .ToListAsync(ct);
            var currentIds = current.Select(x => x.PageId).ToHashSet();

            DateTime now = clock.UtcNow;

            // Remove grants no longer requested.
            foreach (StaffAccountPageAccess row in current.Where(x => !requestedIds.Contains(x.PageId)))
            {
                db.StaffAccountPageAccesses.Remove(row);
            }

            // Add newly requested grants.
            foreach (int pageId in requestedIds.Where(id => !currentIds.Contains(id)))
            {
                db.StaffAccountPageAccesses.Add(new StaffAccountPageAccess
                {
                    StaffAccountId = request.StaffAccountId,
                    PageId = pageId,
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
                Summary = $"Page access set ({requestedCodes.Count} pages) for account #{request.StaffAccountId}"
            });

            await db.SaveChangesAsync(ct);

            await versionService.BumpAsync(
                VersionScopes.Access,
                $"StaffAccountPageAccess.Set(staffId={request.StaffAccountId})",
                ct);

            return Result.Success(new Response(request.StaffAccountId, requestedCodes));
        }
    }
}
```

- [ ] **Step 4: Create `SetStaffPageAccessEndpoint.cs`**

```csharp
using MediatR;
using Microsoft.AspNetCore.Mvc;
using Rpom.Api.Results;
using Rpom.Application.Access;
using Rpom.Application.Access.SetStaffPageAccess;
using Rpom.Domain.Common;

namespace Rpom.Api.Endpoints.System.Access;

internal sealed class SetStaffPageAccessEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapPut("api/access/staff-accounts/{id:int}/page-access",
                async (int id, [FromBody] Request request, ISender sender, CancellationToken ct) =>
                {
                    Result<SetStaffPageAccess.Response> result =
                        await sender.Send(
                            new SetStaffPageAccess.Command(id, request.PageCodes ?? []), ct);
                    return result.MatchOk();
                })
            .RequireAuthorization(Permissions.PageAccessAssign)
            .WithTags("Access")
            .WithName("SetStaffPageAccess")
            .Produces<ApiResult<SetStaffPageAccess.Response>>()
            .ProducesProblem(StatusCodes.Status400BadRequest)
            .ProducesProblem(StatusCodes.Status404NotFound)
            .WithSummary("Full-replace the page-access grants for an account.")
            .WithDescription(
                "Request: route id (int); JSON body { pageCodes: string[] }. Replaces the account's "
                + "entire page-access set. Response: 200 OK — JSON SetStaffPageAccess.Response. "
                + "400 if any page code is unknown; 404 if account not found.");
    }

    internal sealed record Request(IReadOnlyList<string>? PageCodes);
}
```

- [ ] **Step 5: Run the full `PageAccessTests` suite**

Run: `dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj --filter "FullyQualifiedName~PageAccessTests"`
Expected: PASS — all 8 tests green (2 GetMyMenu, 2 GetStaffPageAccess, 4 SetStaffPageAccess).

- [ ] **Step 6: Commit**

```bash
git add src/Rpom.Domain/Access/AccessErrors.cs src/Rpom.Application/Access/SetStaffPageAccess/ src/Rpom.Api/Endpoints/System/Access/SetStaffPageAccessEndpoint.cs tests/Rpom.Application.Tests/Access/PageAccessTests.cs
git commit -m "feat(access): SetStaffPageAccess command + endpoint (full-replace, audit, version bump)"
```

---

## Task 9: "Reset to role default" support on the assign endpoint

The spec (§4.4) wires `RolePageDefaults` into the assign endpoint as a "reset to role default" operation. Implemented as a query the FE calls to pre-fill the grid, then submits via the existing PUT — no new mutation.

**Files:**
- Create: `src/Rpom.Application/Access/GetRolePageDefault/GetRolePageDefault.cs`
- Create: `src/Rpom.Api/Endpoints/System/Access/GetRolePageDefaultEndpoint.cs`
- Test: append to `tests/Rpom.Application.Tests/Access/PageAccessTests.cs`

- [ ] **Step 1: Add a failing test**

Append inside `PageAccessTests`:

```csharp
    [Fact]
    public async Task GetRolePageDefault_Cashier_ReturnsCashierTemplate()
    {
        var handler = new GetRolePageDefault.Handler();

        var result = await handler.Handle(
            new GetRolePageDefault.Query(Roles.Cashier), CancellationToken.None);

        result.IsSuccess.Should().BeTrue();
        result.Value.PageCodes.Should().BeEquivalentTo(new[]
        {
            Pages.CashierFloorPlan, Pages.CashierTickets, Pages.CashierPayment, Pages.CashierCashDrawer
        });
    }

    [Fact]
    public async Task GetRolePageDefault_UnknownRole_ReturnsEmpty()
    {
        var handler = new GetRolePageDefault.Handler();

        var result = await handler.Handle(
            new GetRolePageDefault.Query("NO_SUCH_ROLE"), CancellationToken.None);

        result.IsSuccess.Should().BeTrue();
        result.Value.PageCodes.Should().BeEmpty();
    }
```

Add the using at the top of the test file:

```csharp
using Rpom.Application.Access.GetRolePageDefault;
```

- [ ] **Step 2: Create `GetRolePageDefault.cs`**

Pure lookup against the `RolePageDefaults` map — no DB.

```csharp
using Rpom.Application.Abstraction.Messaging;
using Rpom.Domain.Common;

namespace Rpom.Application.Access.GetRolePageDefault;

public static class GetRolePageDefault
{
    public sealed record Query(string RoleCode) : IQuery<Response>;

    public sealed record Response(string RoleCode, IReadOnlyList<string> PageCodes);

    internal sealed class Handler : IQueryHandler<Query, Response>
    {
        public Task<Result<Response>> Handle(Query request, CancellationToken ct)
        {
            IReadOnlyList<string> pages = RolePageDefaults.ForRole(request.RoleCode);
            return Task.FromResult(Result.Success(new Response(request.RoleCode, pages)));
        }
    }
}
```

- [ ] **Step 3: Create `GetRolePageDefaultEndpoint.cs`**

```csharp
using MediatR;
using Rpom.Api.Results;
using Rpom.Application.Access;
using Rpom.Application.Access.GetRolePageDefault;
using Rpom.Domain.Common;

namespace Rpom.Api.Endpoints.System.Access;

internal sealed class GetRolePageDefaultEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapGet("api/access/role-page-defaults/{roleCode}",
                async (string roleCode, ISender sender, CancellationToken ct) =>
                {
                    Result<GetRolePageDefault.Response> result =
                        await sender.Send(new GetRolePageDefault.Query(roleCode), ct);
                    return result.MatchOk();
                })
            .RequireAuthorization(Permissions.PageAccessAssign)
            .WithTags("Access")
            .WithName("GetRolePageDefault")
            .Produces<ApiResult<GetRolePageDefault.Response>>()
            .WithSummary("Return the default page-access template for a role.")
            .WithDescription(
                "Request: route roleCode (string). Response: 200 OK — JSON GetRolePageDefault.Response "
                + "(default page codes; empty for roles without a template). FE uses this to pre-fill the "
                + "page-access grid before submitting via PUT page-access.");
    }
}
```

- [ ] **Step 4: Run the full suite**

Run: `dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj --filter "FullyQualifiedName~PageAccessTests"`
Expected: PASS — all 10 tests green.

- [ ] **Step 5: Commit**

```bash
git add src/Rpom.Application/Access/GetRolePageDefault/ src/Rpom.Api/Endpoints/System/Access/GetRolePageDefaultEndpoint.cs tests/Rpom.Application.Tests/Access/PageAccessTests.cs
git commit -m "feat(access): GetRolePageDefault query + endpoint (reset-to-default support)"
```

---

## Task 10: Full build, smoke verification, and changelog

**Files:**
- Modify: `CHANGES.md` (repo root)

- [ ] **Step 1: Full solution build**

Run: `dotnet build`
Expected: Build succeeded, 0 errors across all projects.

- [ ] **Step 2: Run the full test suite**

Run: `dotnet test`
Expected: All tests pass (existing tests + 10 new `PageAccessTests`).

- [ ] **Step 3: Smoke-test seeding on a fresh DB (drop schema + migrate + seed)**

Per CLAUDE.md §17.5. Start the API against a local/dev Postgres with an empty schema and confirm `AccessSeeder` runs without error and creates 4 modules + 25 pages, and the bootstrap Owner receives all pages.

Run: `dotnet run --project src/Rpom.Api`
Expected: Logs show `AccessSeeder finished.`; no exceptions. Stop with Ctrl-C.

Verify via psql (or any client):
```sql
SELECT count(*) FROM module;                       -- expect 4
SELECT count(*) FROM page;                          -- expect 25
SELECT count(*) FROM staff_account_page_access
WHERE staff_account_id = (SELECT id FROM staff_account WHERE username = '<bootstrap owner username>');
-- expect 25
```

- [ ] **Step 4: Add a CHANGES.md entry**

Per CLAUDE.md §30. Open `CHANGES.md` at the repo root and add a dated entry at the top of the change list (match the file's existing format). Example entry to insert:

```markdown
## 2026-06-20 — Module/Page UI Authorization

- New navigation-access layer (independent of permissions): `Module` / `Page` / `StaffAccountPageAccess`.
- Endpoints: `GET /api/access/my-menu`, `GET|PUT /api/access/staff-accounts/{id}/page-access`, `GET /api/access/role-page-defaults/{roleCode}`.
- New permission `page_access:assign`. Bootstrap Owner seeded with all pages. PUT bumps `ACCESS` version.
```

- [ ] **Step 5: Commit**

```bash
git add CHANGES.md
git commit -m "docs: changelog for module/page UI authorization"
```

---

## Notes for the implementer

- **Permission check on `staff_account` lookups:** `GetStaffPageAccess` and `SetStaffPageAccess` operate on an arbitrary `{id}`; the endpoints are gated by `page_access:assign`, which is the intended Owner-only capability. No additional self-only restriction is required.
- **No server enforcement of page access on data APIs** — that is intentional (spec §1 non-goal). Do not add endpoint→page middleware.
- **`order` module has no `OrderItemMarkDone`-style page nuance** — the page list mirrors FE screens, not permissions. If the FE's real screen list differs, adjust `Pages.cs` + the seeder catalog together (add const + seed row); no migration needed for catalog-only additions.
- **`Module` is a reserved-sounding name but is fine** — it's a domain class in `Rpom.Domain.Access`, not a C# keyword. Existing `using Rpom.Domain.Access;` makes it resolve; no conflict with `System.Reflection.Module` unless that namespace is also imported in the same file (it isn't in any touched file).
```
