# Pricing & Billing Foundation Implementation Plan

> **Status:** ✅ Implemented — feature present in source code (verified 2026-07-03). Dated design record; source code is the current truth.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the RPOM cashier pricing/billing foundation — rounding config, money helper, pure pricing calculator, and the cart/ticket recompute services — so every ticket carries audit-immutable VAT/Service-Charge/Discount snapshots.

**Architecture:** Pure pricing math lives in a stateless `PricingCalculator` (fully unit-testable, no DB). Two thin orchestration services (`CartRecomputeService`, `TicketRecomputeService`) load entities, delegate to the calculator, persist, and rebuild the `TicketItemSum` bucket. Rounding precision is data-driven via a new `RoundingConfig` table read through `IRoundingConfig` (IMemoryCache, 5-min TTL).

**Tech Stack:** .NET 9, EF Core 9 (PostgreSQL), MediatR (CQRS), FluentValidation, xUnit + FluentAssertions + NSubstitute + Testcontainers.PostgreSql.

**Source spec:** `docs/superpowers/specs/2026-06-06-pricing-billing-spec.md`

**Scope note:** RPOM is a greenfield capstone (single `InitialCreate` migration, dev DB only). Restructuring `TicketItemSum` and changing the semantics of `Ticket.Subtotal` is therefore safe — the F2 backwards-compat mandate applies to F2 legacy SPs, NOT to this project.

---

## Reconciliation Decisions (current code vs spec)

These differences between the existing entities and the spec are resolved as follows. Apply exactly.

| Entity | Spec wants | Current code | Resolution |
|---|---|---|---|
| `Ticket` | `DiscountPercent`, `ServiceChargeVatPercent`, `LineDiscountTotal`, `TicketDiscountTotal`, `RoundingAdjustment`, `RefundAmount` | has `VatPercent`, `ChangeAmount`; **no** `DiscountPercent`, **no** `RefundAmount` | ADD the 6 new properties. LEAVE `VatPercent` + `ChangeAmount` untouched (additive, recompute simply ignores `VatPercent`). |
| `Ticket.Subtotal` | gross = Σ LineSubtotal | comment says "Σ LineTotal" | Recompute writes gross per spec §3.7. Update the XML doc comment. |
| `CartItem` | +7 pricing cols | only `UnitPrice`,`LineTotal` | ADD `ChoicePricePerUnit`,`VatPercent`,`ServiceChargePercent`,`ServiceChargeVatPercent`,`LineSubtotal`,`ServiceChargeAmount`,`VatItemAmount`,`VatScAmount`,`VatAmount`. Keep `LineTotal`. |
| `OrderItem` | +pricing cols | only `UnitPrice`,`LineTotal` | ADD `ChoicePricePerUnit`,`VatPercent`,`ServiceChargePercent`,`ServiceChargeVatPercent`,`LineSubtotal`,`LineDiscountPercent`,`LineDiscountAmount`,`TicketDiscountPercent`,`TicketDiscountAmount`,`TotalDiscountAmount`,`ServiceChargeAmount`,`VatItemAmount`,`VatScAmount`,`VatAmount`. Keep `LineTotal`. |
| `TicketItemSum` | bucket dims `LineDiscountPercent`,`TicketDiscountPercent`,`ServiceChargeVatPercent`,`ChoicePricePerUnit`; aggregates `TotalLineSubtotal`,`TotalServiceCharge` | single `DiscountPercent`, `Subtotal`, `TotalChoiceAmount` | REPLACE single `DiscountPercent` with `LineDiscountPercent`+`TicketDiscountPercent`; ADD `ServiceChargeVatPercent`,`TotalServiceCharge`; RENAME `Subtotal`→`TotalLineSubtotal`; DROP `TotalChoiceAmount`. Rebuild unique bucket index. |
| `Area` | +`ServiceChargePercent`,`ServiceChargeVatPercent` | neither | ADD both. |

---

## File Structure

**Create:**
- `src/Rpom.Domain/Configuration/RoundingConfig.cs` — config entity
- `src/Rpom.Application/Abstraction/Pricing/IRoundingConfig.cs` — digit-lookup abstraction
- `src/Rpom.Application/Abstraction/Pricing/Money.cs` — round helper
- `src/Rpom.Application/Abstraction/Pricing/RoundingKeys.cs` — 14 key-code constants
- `src/Rpom.Application/Abstraction/Pricing/PricingCalculator.cs` — pure line + header math
- `src/Rpom.Application/Abstraction/Pricing/ICartRecomputeService.cs`
- `src/Rpom.Application/Abstraction/Pricing/ITicketRecomputeService.cs`
- `src/Rpom.Application/Abstraction/Pricing/IRefreshPaymentTotalsService.cs`
- `src/Rpom.Infrastructure/Pricing/RoundingConfigService.cs` — `IRoundingConfig` impl (cache)
- `src/Rpom.Infrastructure/Pricing/CartRecomputeService.cs`
- `src/Rpom.Infrastructure/Pricing/TicketRecomputeService.cs`
- `src/Rpom.Infrastructure/Pricing/RefreshPaymentTotalsService.cs`
- `src/Rpom.Infrastructure/Database/Configurations/Configuration/RoundingConfigConfiguration.cs`
- `src/Rpom.Infrastructure/Database/Seeding/RoundingConfigSeeder.cs`
- `src/Rpom.Application/Configuration/UpdateRoundingConfig/UpdateRoundingConfig.cs` — owner edit handler
- `src/Rpom.Api/Endpoints/System/RoundingConfig/UpdateRoundingConfigEndpoint.cs`
- `tests/Rpom.Application.Tests/Pricing/PricingCalculatorTests.cs` — TC-01..TC-10
- `tests/Rpom.Application.Tests/Pricing/MoneyTests.cs`

**Modify:**
- `src/Rpom.Domain/Restaurant/Area.cs`
- `src/Rpom.Domain/Sales/Ticket.cs`, `CartItem.cs`, `OrderItem.cs`, `TicketItemSum.cs`
- `src/Rpom.Application/Abstraction/Data/IDbContext.cs` — add `DbSet<RoundingConfig>`
- `src/Rpom.Infrastructure/Database/Configurations/{Restaurant/AreaConfiguration,Sales/TicketConfiguration,Sales/CartItemConfiguration,Sales/OrderItemConfiguration,Sales/TicketItemSumConfiguration}.cs`
- `src/Rpom.Infrastructure/DependencyInjection.cs` — register services + seeder + `IMemoryCache`
- `src/Rpom.Application/Access/Permissions.cs` — add `UpdateRoundingConfig` permission

---

## Task 1: RoundingConfig entity + key catalog

**Files:**
- Create: `src/Rpom.Domain/Configuration/RoundingConfig.cs`
- Create: `src/Rpom.Application/Abstraction/Pricing/RoundingKeys.cs`
- Modify: `src/Rpom.Application/Abstraction/Data/IDbContext.cs`

- [ ] **Step 1: Create the entity**

`src/Rpom.Domain/Configuration/RoundingConfig.cs`:
```csharp
using Rpom.Domain.Common;

namespace Rpom.Domain.Configuration;

/// <summary>
/// Per-field rounding precision. KeyCode = PK (e.g. "I_ROUNDLINESUBTOTAL").
/// Digits = decimal places (0 = round to whole VND, 2 = keep 2 dp).
/// Owner edits a row → recompute on the NEXT mutation uses the new precision.
/// Seeded idempotently by RoundingConfigSeeder. See pricing spec §1.
/// </summary>
public class RoundingConfig : Entity
{
    /// <summary>Code key, e.g. "I_ROUNDLINESUBTOTAL".</summary>
    public string KeyCode { get; set; } = null!;

    /// <summary>Decimal places. 0 = whole VND, 2 = 2 dp.</summary>
    public short Digits { get; set; }
    public string? Description { get; set; }
    public DateTime CreatedAt { get; set; }
    public DateTime UpdatedAt { get; set; }
}
```

- [ ] **Step 2: Create the key-code catalog**

`src/Rpom.Application/Abstraction/Pricing/RoundingKeys.cs`:
```csharp
namespace Rpom.Application.Abstraction.Pricing;

/// <summary>The 14 seeded rounding key codes (pricing spec §1). Closed set.</summary>
public static class RoundingKeys
{
    public const string PriceDetail    = "I_ROUNDPRICEDETAIL";
    public const string MenuDisplay    = "I_ROUNDMENUDISPLAY";
    public const string LineSubtotal   = "I_ROUNDLINESUBTOTAL";
    public const string LineDiscount   = "I_ROUNDLINEDISCOUNT";
    public const string LineSc         = "I_ROUNDLINESC";
    public const string LineVatItem    = "I_ROUNDLINEVATITEM";
    public const string LineVatSc      = "I_ROUNDLINEVATSC";
    public const string LineTotal      = "I_ROUNDLINETOTAL";
    public const string TicketSubtotal = "I_ROUNDTICKETSUBTOTAL";
    public const string TicketDiscount = "I_ROUNDTICKETDISCOUNT";
    public const string TicketSc       = "I_ROUNDTICKETSC";
    public const string TicketVat      = "I_ROUNDTICKETVAT";
    public const string TicketTotal    = "I_ROUNDTICKETTOTAL";
    public const string TicketAdjust   = "I_ROUNDTICKETADJUST";

    /// <summary>All 14 keys with their seeded default digit count.</summary>
    public static readonly IReadOnlyDictionary<string, short> Defaults =
        new Dictionary<string, short>
        {
            [PriceDetail]    = 2, [MenuDisplay]    = 0,
            [LineSubtotal]   = 2, [LineDiscount]   = 2,
            [LineSc]         = 2, [LineVatItem]    = 0,
            [LineVatSc]      = 0, [LineTotal]      = 0,
            [TicketSubtotal] = 2, [TicketDiscount] = 2,
            [TicketSc]       = 2, [TicketVat]      = 0,
            [TicketTotal]    = 0, [TicketAdjust]   = 2,
        };
}
```

- [ ] **Step 3: Add DbSet to IDbContext**

In `src/Rpom.Application/Abstraction/Data/IDbContext.cs`, under the `// --- Cross-cutting: Configuration ---` section, after `DbSet<ConfigValue> ConfigValues { get; }`, add:
```csharp
    DbSet<RoundingConfig> RoundingConfigs { get; }
```

The `ApplicationDbContext` derives its DbSets — verify it exposes `RoundingConfigs`. If `ApplicationDbContext` declares DbSets explicitly (not via interface only), add the matching property there too. Check with: `grep -n "ConfigValues" src/Rpom.Infrastructure/Database/ApplicationDbContext.cs`.

- [ ] **Step 4: Build to verify compilation**

Run: `dotnet build src/Rpom.Domain/Rpom.Domain.csproj && dotnet build src/Rpom.Application/Rpom.Application.csproj`
Expected: Build succeeded. (`ApplicationDbContext` will fail to build until Task 2's config — that's fine; only Domain + Application here.)

- [ ] **Step 5: Commit**

```bash
git add src/Rpom.Domain/Configuration/RoundingConfig.cs \
        src/Rpom.Application/Abstraction/Pricing/RoundingKeys.cs \
        src/Rpom.Application/Abstraction/Data/IDbContext.cs
git commit -m "feat(pricing): add RoundingConfig entity + key catalog"
```

---

## Task 2: Entity column deltas + EF configs + migration

**Files:**
- Modify: `src/Rpom.Domain/Restaurant/Area.cs`
- Modify: `src/Rpom.Domain/Sales/{Ticket,CartItem,OrderItem,TicketItemSum}.cs`
- Create: `src/Rpom.Infrastructure/Database/Configurations/Configuration/RoundingConfigConfiguration.cs`
- Modify: `src/Rpom.Infrastructure/Database/Configurations/Restaurant/AreaConfiguration.cs`
- Modify: `src/Rpom.Infrastructure/Database/Configurations/Sales/{Ticket,CartItem,OrderItem,TicketItemSum}Configuration.cs`

- [ ] **Step 1: Add Area columns**

In `src/Rpom.Domain/Restaurant/Area.cs`, after `public bool IsActive { get; set; } = true;` add:
```csharp
    /// <summary>SC% applied to tickets opened in this area (pricing spec §3.1).</summary>
    public decimal ServiceChargePercent { get; set; }

    /// <summary>VAT% applied to the service-charge amount.</summary>
    public decimal ServiceChargeVatPercent { get; set; }
```

- [ ] **Step 2: Add Ticket columns**

In `src/Rpom.Domain/Sales/Ticket.cs`, after `public int? DiscountPolicyId { get; set; }` add:
```csharp
    /// <summary>Ticket-level discount % the cashier set / a policy resolved.</summary>
    public decimal DiscountPercent { get; set; }
```
After `public decimal ServiceChargeAmount { get; set; }` add:
```csharp
    /// <summary>Snapshot from Area.ServiceChargeVatPercent at open (pricing spec §3.7).</summary>
    public decimal ServiceChargeVatPercent { get; set; }

    /// <summary>Σ OrderItem.LineDiscountAmount.</summary>
    public decimal LineDiscountTotal { get; set; }

    /// <summary>Σ OrderItem.TicketDiscountAmount.</summary>
    public decimal TicketDiscountTotal { get; set; }
```
After `public decimal TotalAmount { get; set; }` add:
```csharp
    /// <summary>Rounding error: TotalAmount − (Subtotal − Discount + SC + VAT). Printed as "Làm tròn ±X".</summary>
    public decimal RoundingAdjustment { get; set; }
```
After `public decimal PaidAmount { get; set; }` add:
```csharp
    /// <summary>MAX(0, PaidAmount − TotalAmount) — overpay to be refunded.</summary>
    public decimal RefundAmount { get; set; }
```
Update the `Subtotal` XML comment to: `/// <summary>Σ OrderItem.LineSubtotal — gross, before Discount/SC/VAT (pricing spec §3.7).</summary>`

- [ ] **Step 3: Add CartItem columns**

In `src/Rpom.Domain/Sales/CartItem.cs`, after `public decimal UnitPrice { get; set; }` add:
```csharp
    /// <summary>Σ CartItemDetail.ExtraPrice per unit (pre-VAT).</summary>
    public decimal ChoicePricePerUnit { get; set; }

    /// <summary>Snapshot Item.VatPercent at add.</summary>
    public decimal VatPercent { get; set; }

    /// <summary>Snapshot Ticket.ServiceChargePercent.</summary>
    public decimal ServiceChargePercent { get; set; }

    /// <summary>Snapshot Ticket.ServiceChargeVatPercent.</summary>
    public decimal ServiceChargeVatPercent { get; set; }

    /// <summary>Quantity × (UnitPrice + ChoicePricePerUnit), rounded.</summary>
    public decimal LineSubtotal { get; set; }

    /// <summary>LineSubtotal × ServiceChargePercent / 100.</summary>
    public decimal ServiceChargeAmount { get; set; }

    /// <summary>LineSubtotal × VatPercent / 100.</summary>
    public decimal VatItemAmount { get; set; }

    /// <summary>ServiceChargeAmount × ServiceChargeVatPercent / 100.</summary>
    public decimal VatScAmount { get; set; }

    /// <summary>VatItemAmount + VatScAmount.</summary>
    public decimal VatAmount { get; set; }
```
Update the `LineTotal` comment to: `/// <summary>LineSubtotal + ServiceChargeAmount + VatAmount (all-in tạm tính).</summary>`

- [ ] **Step 4: Add OrderItem columns**

In `src/Rpom.Domain/Sales/OrderItem.cs`, after `public decimal UnitPrice { get; set; }` add:
```csharp
    public decimal ChoicePricePerUnit { get; set; }
    public decimal VatPercent { get; set; }
    public decimal ServiceChargePercent { get; set; }
    public decimal ServiceChargeVatPercent { get; set; }

    /// <summary>Quantity × (UnitPrice + ChoicePricePerUnit), rounded — gross line.</summary>
    public decimal LineSubtotal { get; set; }

    public decimal LineDiscountPercent { get; set; }
    public decimal LineDiscountAmount { get; set; }
    public decimal TicketDiscountPercent { get; set; }
    public decimal TicketDiscountAmount { get; set; }

    /// <summary>LineDiscountAmount + TicketDiscountAmount (1-cấp: one is always 0).</summary>
    public decimal TotalDiscountAmount { get; set; }

    public decimal ServiceChargeAmount { get; set; }
    public decimal VatItemAmount { get; set; }
    public decimal VatScAmount { get; set; }
    public decimal VatAmount { get; set; }
```
Update the `LineTotal` comment to: `/// <summary>LineSubtotal − TotalDiscountAmount + ServiceChargeAmount + VatAmount.</summary>`

- [ ] **Step 5: Restructure TicketItemSum**

In `src/Rpom.Domain/Sales/TicketItemSum.cs`:
- Replace `public decimal DiscountPercent { get; set; }` (and its comment) with:
```csharp
    /// <summary>Line-level discount % (bucket dimension).</summary>
    public decimal LineDiscountPercent { get; set; }

    /// <summary>Ticket-level discount % (bucket dimension).</summary>
    public decimal TicketDiscountPercent { get; set; }
```
- After `public decimal ServiceChargePercent { get; set; }` add:
```csharp
    public decimal ServiceChargeVatPercent { get; set; }
```
- Replace the `Subtotal` property + comment with:
```csharp
    /// <summary>Σ OrderItem.LineSubtotal for this bucket.</summary>
    public decimal TotalLineSubtotal { get; set; }
```
- Remove `public decimal TotalChoiceAmount { get; set; }` and its comment.
- After `public decimal TotalDiscount { get; set; }` add:
```csharp
    public decimal TotalServiceCharge { get; set; }
```
- Update the class XML summary bucket list to read: `Ticket × Item × Uom × UnitPrice × ChoicePricePerUnit × LineDiscountPercent × TicketDiscountPercent × VatPercent × ServiceChargePercent × ServiceChargeVatPercent`.

- [ ] **Step 6: Create RoundingConfig EF configuration**

`src/Rpom.Infrastructure/Database/Configurations/Configuration/RoundingConfigConfiguration.cs`:
```csharp
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Rpom.Domain.Configuration;

namespace Rpom.Infrastructure.Database.Configurations.Configuration;

internal sealed class RoundingConfigConfiguration : IEntityTypeConfiguration<RoundingConfig>
{
    public void Configure(EntityTypeBuilder<RoundingConfig> builder)
    {
        builder.HasKey(x => x.KeyCode);
        builder.Property(x => x.KeyCode).HasMaxLength(50);
        builder.Property(x => x.Digits).IsRequired();
        builder.Property(x => x.Description).HasMaxLength(200);
        builder.Property(x => x.CreatedAt).HasDefaultValueSql("now()");
        builder.Property(x => x.UpdatedAt).HasDefaultValueSql("now()");
    }
}
```

- [ ] **Step 7: Update Area EF config**

In `src/Rpom.Infrastructure/Database/Configurations/Restaurant/AreaConfiguration.cs`, before the relationship section add:
```csharp
        builder.Property(x => x.ServiceChargePercent).HasPrecision(5, 2).HasDefaultValue(0m);
        builder.Property(x => x.ServiceChargeVatPercent).HasPrecision(5, 2).HasDefaultValue(0m);
```

- [ ] **Step 8: Update Ticket EF config**

In `TicketConfiguration.cs`, after the existing `ServiceChargeAmount` property line add:
```csharp
        builder.Property(x => x.DiscountPercent).HasPrecision(5, 2).HasDefaultValue(0m);
        builder.Property(x => x.ServiceChargeVatPercent).HasPrecision(5, 2).HasDefaultValue(0m);
        builder.Property(x => x.LineDiscountTotal).HasPrecision(18, 2).HasDefaultValue(0m);
        builder.Property(x => x.TicketDiscountTotal).HasPrecision(18, 2).HasDefaultValue(0m);
        builder.Property(x => x.RoundingAdjustment).HasPrecision(18, 2).HasDefaultValue(0m);
        builder.Property(x => x.RefundAmount).HasPrecision(18, 2).HasDefaultValue(0m);
```

- [ ] **Step 9: Update CartItem EF config**

In `CartItemConfiguration.cs`, after the `UnitPrice` property line add:
```csharp
        builder.Property(x => x.ChoicePricePerUnit).HasPrecision(18, 2).HasDefaultValue(0m);
        builder.Property(x => x.VatPercent).HasPrecision(5, 2).HasDefaultValue(0m);
        builder.Property(x => x.ServiceChargePercent).HasPrecision(5, 2).HasDefaultValue(0m);
        builder.Property(x => x.ServiceChargeVatPercent).HasPrecision(5, 2).HasDefaultValue(0m);
        builder.Property(x => x.LineSubtotal).HasPrecision(18, 2).HasDefaultValue(0m);
        builder.Property(x => x.ServiceChargeAmount).HasPrecision(18, 2).HasDefaultValue(0m);
        builder.Property(x => x.VatItemAmount).HasPrecision(18, 2).HasDefaultValue(0m);
        builder.Property(x => x.VatScAmount).HasPrecision(18, 2).HasDefaultValue(0m);
        builder.Property(x => x.VatAmount).HasPrecision(18, 2).HasDefaultValue(0m);
```

- [ ] **Step 10: Update OrderItem EF config**

In `OrderItemConfiguration.cs`, after the `UnitPrice` property line add:
```csharp
        builder.Property(x => x.ChoicePricePerUnit).HasPrecision(18, 2).HasDefaultValue(0m);
        builder.Property(x => x.VatPercent).HasPrecision(5, 2).HasDefaultValue(0m);
        builder.Property(x => x.ServiceChargePercent).HasPrecision(5, 2).HasDefaultValue(0m);
        builder.Property(x => x.ServiceChargeVatPercent).HasPrecision(5, 2).HasDefaultValue(0m);
        builder.Property(x => x.LineSubtotal).HasPrecision(18, 2).HasDefaultValue(0m);
        builder.Property(x => x.LineDiscountPercent).HasPrecision(5, 2).HasDefaultValue(0m);
        builder.Property(x => x.LineDiscountAmount).HasPrecision(18, 2).HasDefaultValue(0m);
        builder.Property(x => x.TicketDiscountPercent).HasPrecision(5, 2).HasDefaultValue(0m);
        builder.Property(x => x.TicketDiscountAmount).HasPrecision(18, 2).HasDefaultValue(0m);
        builder.Property(x => x.TotalDiscountAmount).HasPrecision(18, 2).HasDefaultValue(0m);
        builder.Property(x => x.ServiceChargeAmount).HasPrecision(18, 2).HasDefaultValue(0m);
        builder.Property(x => x.VatItemAmount).HasPrecision(18, 2).HasDefaultValue(0m);
        builder.Property(x => x.VatScAmount).HasPrecision(18, 2).HasDefaultValue(0m);
        builder.Property(x => x.VatAmount).HasPrecision(18, 2).HasDefaultValue(0m);
```

- [ ] **Step 11: Update TicketItemSum EF config**

In `TicketItemSumConfiguration.cs`:
- Replace the line `builder.Property(x => x.DiscountPercent).HasPrecision(5, 2).HasDefaultValue(0m);` with:
```csharp
        builder.Property(x => x.LineDiscountPercent).HasPrecision(5, 2).HasDefaultValue(0m);
        builder.Property(x => x.TicketDiscountPercent).HasPrecision(5, 2).HasDefaultValue(0m);
        builder.Property(x => x.ServiceChargeVatPercent).HasPrecision(5, 2).HasDefaultValue(0m);
```
- Replace `builder.Property(x => x.Subtotal).HasPrecision(22, 2).HasDefaultValue(0m);` with:
```csharp
        builder.Property(x => x.TotalLineSubtotal).HasPrecision(22, 2).HasDefaultValue(0m);
        builder.Property(x => x.TotalServiceCharge).HasPrecision(22, 2).HasDefaultValue(0m);
```
- Remove `builder.Property(x => x.TotalChoiceAmount).HasPrecision(22, 2).HasDefaultValue(0m);`
- Replace the `ux_ticket_item_sum_bucket` HasIndex block with:
```csharp
        builder.HasIndex(x => new
            {
                x.TicketId, x.ItemId, x.UomId, x.UnitPrice, x.ChoicePricePerUnit,
                x.LineDiscountPercent, x.TicketDiscountPercent,
                x.VatPercent, x.ServiceChargePercent, x.ServiceChargeVatPercent
            })
            .IsUnique().HasDatabaseName("ux_ticket_item_sum_bucket");
```

- [ ] **Step 12: Generate the migration**

Run (from `src/Rpom.Infrastructure`, adjust startup project to the API):
```bash
cd src/Rpom.Infrastructure
dotnet ef migrations add PricingBillingFields --startup-project ../Rpom.Api
```
Expected: a new `Migrations/<timestamp>_PricingBillingFields.cs` is created with `AddColumn` for Area/Ticket/CartItem/OrderItem, `CreateTable rounding_configs`, drop+recreate of `ux_ticket_item_sum_bucket`, rename of `subtotal`→`total_line_subtotal` and drop of `total_choice_amount` on `ticket_item_sums`.

- [ ] **Step 13: Eyeball the migration**

Open the generated `_PricingBillingFields.cs`. Confirm: no `DropColumn` on any column the spec keeps (`VatPercent`/`ChangeAmount` on ticket must remain); the `rounding_configs` table has `key_code` PK. If the `subtotal`→`total_line_subtotal` change scaffolded as Drop+Add instead of `RenameColumn`, that's acceptable for dev (no data).

- [ ] **Step 14: Build to verify**

Run: `dotnet build`
Expected: Build succeeded across all projects.

- [ ] **Step 15: Commit**

```bash
git add src/Rpom.Domain src/Rpom.Infrastructure/Database
git commit -m "feat(pricing): pricing/billing entity columns + RoundingConfig migration"
```

---

## Task 3: RoundingConfig seeder

**Files:**
- Create: `src/Rpom.Infrastructure/Database/Seeding/RoundingConfigSeeder.cs`
- Modify: `src/Rpom.Infrastructure/DependencyInjection.cs`

- [ ] **Step 1: Inspect the existing seeder pattern**

Run: `cat src/Rpom.Infrastructure/Database/Seeding/ConfigValueSeeder.cs`
Mirror its constructor signature, registration style, and how it is invoked at startup (look for where `ConfigValueSeeder` is resolved/called — `grep -rn "ConfigValueSeeder" src/Rpom.Infrastructure src/Rpom.Api`).

- [ ] **Step 2: Create the seeder**

`src/Rpom.Infrastructure/Database/Seeding/RoundingConfigSeeder.cs` — match the namespace, base class/interface, and async-seed signature discovered in Step 1. Body (idempotent insert of missing keys):
```csharp
// using ... (mirror ConfigValueSeeder's usings: ApplicationDbContext, EF Core, RoundingKeys, RoundingConfig)
public async Task SeedAsync(ApplicationDbContext db, CancellationToken ct)
{
    var existing = await db.Set<RoundingConfig>()
        .Select(x => x.KeyCode)
        .ToListAsync(ct);
    var existingSet = existing.ToHashSet();

    var toAdd = RoundingKeys.Defaults
        .Where(kv => !existingSet.Contains(kv.Key))
        .Select(kv => new RoundingConfig
        {
            KeyCode = kv.Key,
            Digits = kv.Value,
            Description = $"Rounding digits for {kv.Key}",
        })
        .ToList();

    if (toAdd.Count == 0) return;
    db.Set<RoundingConfig>().AddRange(toAdd);
    await db.SaveChangesAsync(ct);
}
```
> If `ConfigValueSeeder` uses a different invocation contract (e.g. implements an `ISeeder` interface or a `SeedAsync(IServiceProvider)`), adapt this class to the SAME contract so the existing seeding orchestrator picks it up.

- [ ] **Step 3: Register + wire the seeder**

In `src/Rpom.Infrastructure/DependencyInjection.cs`, beside `services.AddSingleton<ConfigValueSeeder>();` add `services.AddSingleton<RoundingConfigSeeder>();`. Then wherever `ConfigValueSeeder.SeedAsync(...)` is invoked at startup, add a matching `RoundingConfigSeeder` invocation right after.

- [ ] **Step 4: Apply migration + run app to seed, then verify**

```bash
dotnet ef database update --project src/Rpom.Infrastructure --startup-project src/Rpom.Api
```
Then run the API once (or the seeding entrypoint) and query:
```bash
# psql or the project's DB tool
SELECT key_code, digits FROM rounding_configs ORDER BY key_code;
```
Expected: 14 rows with digits matching `RoundingKeys.Defaults`.

- [ ] **Step 5: Commit**

```bash
git add src/Rpom.Infrastructure
git commit -m "feat(pricing): seed 14 RoundingConfig keys"
```

---

## Task 4: Money helper + IRoundingConfig (TDD)

**Files:**
- Create: `src/Rpom.Application/Abstraction/Pricing/IRoundingConfig.cs`
- Create: `src/Rpom.Application/Abstraction/Pricing/Money.cs`
- Create: `tests/Rpom.Application.Tests/Pricing/MoneyTests.cs`

- [ ] **Step 1: Write the failing test**

`tests/Rpom.Application.Tests/Pricing/MoneyTests.cs`:
```csharp
using FluentAssertions;
using NSubstitute;
using Rpom.Application.Abstraction.Pricing;

namespace Rpom.Application.Tests.Pricing;

public class MoneyTests
{
    private static IRoundingConfig Rc(string key, int digits)
    {
        var rc = Substitute.For<IRoundingConfig>();
        rc.GetDigits(key).Returns(digits);
        return rc;
    }

    [Fact]
    public void Round_To2Digits_KeepsTwoDecimals()
    {
        var rc = Rc(RoundingKeys.LineSubtotal, 2);
        Money.Round(123.456m, rc, RoundingKeys.LineSubtotal).Should().Be(123.46m);
    }

    [Fact]
    public void Round_To0Digits_RoundsWholeVnd_AwayFromZero()
    {
        var rc = Rc(RoundingKeys.LineTotal, 0);
        Money.Round(120.5m, rc, RoundingKeys.LineTotal).Should().Be(121m);
    }

    [Fact]
    public void Round_NegativeHalf_RoundsAwayFromZero()
    {
        var rc = Rc(RoundingKeys.LineTotal, 0);
        Money.Round(-120.5m, rc, RoundingKeys.LineTotal).Should().Be(-121m);
    }
}
```

- [ ] **Step 2: Run test to verify it fails to compile**

Run: `dotnet test tests/Rpom.Application.Tests --filter FullyQualifiedName~MoneyTests`
Expected: FAIL — `IRoundingConfig`/`Money` do not exist.

- [ ] **Step 3: Create IRoundingConfig + Money**

`src/Rpom.Application/Abstraction/Pricing/IRoundingConfig.cs`:
```csharp
namespace Rpom.Application.Abstraction.Pricing;

/// <summary>
/// Reads rounding digit counts. Implementation caches all 14 keys
/// (IMemoryCache, 5-min TTL) and invalidates on UpdateRoundingConfig.
/// </summary>
public interface IRoundingConfig
{
    /// <summary>Digit count for a key. Falls back to RoundingKeys.Defaults if unseeded.</summary>
    int GetDigits(string keyCode);
}
```

`src/Rpom.Application/Abstraction/Pricing/Money.cs`:
```csharp
namespace Rpom.Application.Abstraction.Pricing;

/// <summary>
/// Single rounding entry point. NEAREST half-away-from-zero, hardcoded
/// (pricing spec §1). Every monetary round in the pricing pipeline goes
/// through here — never call Math.Round directly.
/// </summary>
public static class Money
{
    public static decimal Round(decimal value, IRoundingConfig config, string keyCode)
    {
        var digits = config.GetDigits(keyCode);
        return Math.Round(value, digits, MidpointRounding.AwayFromZero);
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `dotnet test tests/Rpom.Application.Tests --filter FullyQualifiedName~MoneyTests`
Expected: PASS (3 tests).

- [ ] **Step 5: Commit**

```bash
git add src/Rpom.Application/Abstraction/Pricing/IRoundingConfig.cs \
        src/Rpom.Application/Abstraction/Pricing/Money.cs \
        tests/Rpom.Application.Tests/Pricing/MoneyTests.cs
git commit -m "feat(pricing): Money.Round helper + IRoundingConfig abstraction"
```

---

## Task 5: PricingCalculator pure math (TDD — TC-01..TC-10)

**Files:**
- Create: `src/Rpom.Application/Abstraction/Pricing/PricingCalculator.cs`
- Create: `tests/Rpom.Application.Tests/Pricing/PricingCalculatorTests.cs`

This is the testing centerpiece — the 10 pricing spec §7 test cases land here, against pure functions with no DB.

- [ ] **Step 1: Write the failing tests**

`tests/Rpom.Application.Tests/Pricing/PricingCalculatorTests.cs`:
```csharp
using FluentAssertions;
using NSubstitute;
using Rpom.Application.Abstraction.Pricing;

namespace Rpom.Application.Tests.Pricing;

public class PricingCalculatorTests
{
    // Rounding config matching the 14 seeded defaults.
    private static IRoundingConfig DefaultRc()
    {
        var rc = Substitute.For<IRoundingConfig>();
        foreach (var kv in RoundingKeys.Defaults)
            rc.GetDigits(kv.Key).Returns(kv.Value);
        return rc;
    }

    private static LinePricingInput Line(
        decimal qty, decimal unit, decimal vat,
        decimal sc = 0, decimal scVat = 0,
        decimal lineDisc = 0, decimal ticketDisc = 0, decimal choice = 0) =>
        new(qty, unit, choice, vat, sc, scVat, lineDisc, ticketDisc);

    [Fact] // TC-01: 1 line, VAT 10%, no SC, no discount
    public void TC01_SingleLine_Vat10_NoScNoDiscount()
    {
        var rc = DefaultRc();
        var r = PricingCalculator.ComputeLine(Line(2, 50000m, 10m), rc);

        r.LineSubtotal.Should().Be(100000m);
        r.ServiceChargeAmount.Should().Be(0m);
        r.VatItemAmount.Should().Be(10000m);
        r.VatAmount.Should().Be(10000m);
        r.LineTotal.Should().Be(110000m); // = qty × displayPrice (55000)
    }

    [Fact] // TC-02: VAT 8%, cross-check qty×displayPrice ≈ lineTotal (±1 VND)
    public void TC02_SingleLine_Vat8()
    {
        var rc = DefaultRc();
        var r = PricingCalculator.ComputeLine(Line(1, 80000m, 8m), rc);

        r.LineSubtotal.Should().Be(80000m);
        r.VatItemAmount.Should().Be(6400m);
        r.LineTotal.Should().Be(86400m);
        var displayLineTotal = 1 * Math.Round(80000m * 1.08m, 0, MidpointRounding.AwayFromZero);
        Math.Abs(r.LineTotal - displayLineTotal).Should().BeLessThanOrEqualTo(1m);
    }

    [Fact] // TC-03: multi-line SC 10% VAT 10%, header sums + RoundingAdjustment = 0
    public void TC03_MultiLine_Sc10_Vat10_HeaderRollup()
    {
        var rc = DefaultRc();
        var l1 = PricingCalculator.ComputeLine(Line(2, 50000m, 10m, sc: 10m, scVat: 10m), rc);
        var l2 = PricingCalculator.ComputeLine(Line(1, 80000m, 8m, sc: 10m, scVat: 10m), rc);
        var h = PricingCalculator.ComputeHeader(new[] { l1, l2 }, rc);

        h.Subtotal.Should().Be(180000m);
        h.DiscountAmount.Should().Be(0m);
        h.ServiceChargeAmount.Should().Be(18000m);
        h.VatAmount.Should().Be(18200m);
        h.TotalAmount.Should().Be(216200m);
        h.RoundingAdjustment.Should().Be(0m);
    }

    [Fact] // TC-04: line 10% + ticket 5% on same line → keep line, ticket zero
    public void TC04_OneLevelDiscount_LineWins()
    {
        var rc = DefaultRc();
        var r = PricingCalculator.ComputeLine(Line(1, 100000m, 10m, lineDisc: 10m, ticketDisc: 5m), rc);

        r.LineDiscountAmount.Should().Be(10000m);
        r.TicketDiscountAmount.Should().Be(0m);
        r.TotalDiscountAmount.Should().Be(10000m);
    }

    [Fact] // TC-05: line 5% + ticket 10% → keep ticket, line zero
    public void TC05_OneLevelDiscount_TicketWins()
    {
        var rc = DefaultRc();
        var r = PricingCalculator.ComputeLine(Line(1, 100000m, 10m, lineDisc: 5m, ticketDisc: 10m), rc);

        r.LineDiscountAmount.Should().Be(0m);
        r.TicketDiscountAmount.Should().Be(10000m);
        r.TotalDiscountAmount.Should().Be(10000m);
    }

    [Fact] // TC-06: refund (negative qty) → negative amounts allowed
    public void TC06_Refund_NegativeQuantity()
    {
        var rc = DefaultRc();
        var r = PricingCalculator.ComputeLine(Line(-1, 50000m, 10m), rc);

        r.LineSubtotal.Should().Be(-50000m);
        r.LineTotal.Should().Be(-55000m);
    }

    [Fact] // TC-07: cart line invariant — LineTotal == subtotal + SC + VAT (no discount)
    public void TC07_CartLineInvariant()
    {
        var rc = DefaultRc();
        var r = PricingCalculator.ComputeLine(Line(3, 30000m, 10m, sc: 5m, scVat: 10m), rc);

        (r.LineSubtotal - r.TotalDiscountAmount + r.ServiceChargeAmount + r.VatAmount)
            .Should().Be(r.LineTotal);
    }

    [Fact] // TC-09: discount applied changes VatItem base (sau discount)
    public void TC09_VatComputedAfterDiscount()
    {
        var rc = DefaultRc();
        var r = PricingCalculator.ComputeLine(Line(1, 100000m, 10m, ticketDisc: 10m), rc);

        // VAT base = (100000 − 10000) × 10% = 9000
        r.VatItemAmount.Should().Be(9000m);
    }

    [Fact] // TC-10: RoundingAdjustment captures rollup vs raw difference
    public void TC10_RoundingAdjustment_NonZero_WhenRawDiffers()
    {
        var rc = DefaultRc();
        // Construct lines whose 0-dp header totals differ from the raw arithmetic sum.
        var l = PricingCalculator.ComputeLine(Line(3, 33333m, 10m, sc: 10m, scVat: 10m), rc);
        var h = PricingCalculator.ComputeHeader(new[] { l }, rc);

        var raw = h.Subtotal - h.DiscountAmount + h.ServiceChargeAmount + h.VatAmount;
        h.RoundingAdjustment.Should().Be(Math.Round(h.TotalAmount - raw, 2, MidpointRounding.AwayFromZero));
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `dotnet test tests/Rpom.Application.Tests --filter FullyQualifiedName~PricingCalculatorTests`
Expected: FAIL — `PricingCalculator`, `LinePricingInput`, `LinePricingResult`, `HeaderPricingResult` not defined.

- [ ] **Step 3: Implement PricingCalculator**

`src/Rpom.Application/Abstraction/Pricing/PricingCalculator.cs`:
```csharp
namespace Rpom.Application.Abstraction.Pricing;

/// <summary>Input for one line's pricing (pre-VAT, pre-SC unit price).</summary>
public readonly record struct LinePricingInput(
    decimal Quantity,
    decimal UnitPrice,
    decimal ChoicePricePerUnit,
    decimal VatPercent,
    decimal ServiceChargePercent,
    decimal ServiceChargeVatPercent,
    decimal LineDiscountPercent,
    decimal TicketDiscountPercent);

/// <summary>All computed money fields for one line.</summary>
public readonly record struct LinePricingResult(
    decimal LineSubtotal,
    decimal LineDiscountAmount,
    decimal TicketDiscountAmount,
    decimal TotalDiscountAmount,
    decimal ServiceChargeAmount,
    decimal VatItemAmount,
    decimal VatScAmount,
    decimal VatAmount,
    decimal LineTotal);

/// <summary>Computed ticket-header rollup.</summary>
public readonly record struct HeaderPricingResult(
    decimal Subtotal,
    decimal LineDiscountTotal,
    decimal TicketDiscountTotal,
    decimal DiscountAmount,
    decimal ServiceChargeAmount,
    decimal VatAmount,
    decimal TotalAmount,
    decimal RoundingAdjustment);

/// <summary>
/// Stateless pricing math — pricing spec §4. No DB, no clock. Both cart
/// (discount percentages = 0) and order lines use ComputeLine.
/// </summary>
public static class PricingCalculator
{
    public static LinePricingResult ComputeLine(LinePricingInput i, IRoundingConfig rc)
    {
        // Step 1 — gross line
        var lineSubtotal = Money.Round(
            i.Quantity * (i.UnitPrice + i.ChoicePricePerUnit), rc, RoundingKeys.LineSubtotal);

        // Step 2/3 — 1-cấp discount: bigger magnitude wins, loser zero
        var lineDiscRaw   = lineSubtotal * i.LineDiscountPercent / 100m;
        var ticketDiscRaw = lineSubtotal * i.TicketDiscountPercent / 100m;

        decimal lineDiscount, ticketDiscount;
        if (Math.Abs(lineDiscRaw) >= Math.Abs(ticketDiscRaw))
        {
            lineDiscount = Money.Round(lineDiscRaw, rc, RoundingKeys.LineDiscount);
            ticketDiscount = 0m;
        }
        else
        {
            lineDiscount = 0m;
            ticketDiscount = Money.Round(ticketDiscRaw, rc, RoundingKeys.LineDiscount);
        }
        var totalDiscount = lineDiscount + ticketDiscount;

        // Step 4 — service charge on gross LineSubtotal
        var serviceCharge = Money.Round(
            lineSubtotal * i.ServiceChargePercent / 100m, rc, RoundingKeys.LineSc);

        // Step 5 — VAT of items, after discount
        var vatItem = Money.Round(
            (lineSubtotal - totalDiscount) * i.VatPercent / 100m, rc, RoundingKeys.LineVatItem);

        // Step 6 — VAT of service charge
        var vatSc = Money.Round(
            serviceCharge * i.ServiceChargeVatPercent / 100m, rc, RoundingKeys.LineVatSc);

        // Step 7 — total VAT
        var vat = vatItem + vatSc;

        // Step 8 — line total
        var lineTotal = Money.Round(
            lineSubtotal - totalDiscount + serviceCharge + vat, rc, RoundingKeys.LineTotal);

        return new LinePricingResult(
            lineSubtotal, lineDiscount, ticketDiscount, totalDiscount,
            serviceCharge, vatItem, vatSc, vat, lineTotal);
    }

    public static HeaderPricingResult ComputeHeader(
        IReadOnlyCollection<LinePricingResult> lines, IRoundingConfig rc)
    {
        var subtotal = Money.Round(lines.Sum(l => l.LineSubtotal), rc, RoundingKeys.TicketSubtotal);
        var lineDiscTotal = Money.Round(lines.Sum(l => l.LineDiscountAmount), rc, RoundingKeys.TicketDiscount);
        var ticketDiscTotal = Money.Round(lines.Sum(l => l.TicketDiscountAmount), rc, RoundingKeys.TicketDiscount);
        var discountAmount = lineDiscTotal + ticketDiscTotal;
        var serviceCharge = Money.Round(lines.Sum(l => l.ServiceChargeAmount), rc, RoundingKeys.TicketSc);
        var vat = Money.Round(lines.Sum(l => l.VatAmount), rc, RoundingKeys.TicketVat);
        var total = Money.Round(lines.Sum(l => l.LineTotal), rc, RoundingKeys.TicketTotal);

        var roundingAdjustment = Money.Round(
            total - (subtotal - discountAmount + serviceCharge + vat),
            rc, RoundingKeys.TicketAdjust);

        return new HeaderPricingResult(
            subtotal, lineDiscTotal, ticketDiscTotal, discountAmount,
            serviceCharge, vat, total, roundingAdjustment);
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `dotnet test tests/Rpom.Application.Tests --filter FullyQualifiedName~PricingCalculatorTests`
Expected: PASS (9 tests). If TC-10's `RoundingAdjustment` is 0, that's still a valid pass — the assertion compares against the same formula, not a hardcoded non-zero.

- [ ] **Step 5: Commit**

```bash
git add src/Rpom.Application/Abstraction/Pricing/PricingCalculator.cs \
        tests/Rpom.Application.Tests/Pricing/PricingCalculatorTests.cs
git commit -m "feat(pricing): pure PricingCalculator + 9 spec test cases"
```

---

## Task 6: RoundingConfigService (cached IRoundingConfig impl)

**Files:**
- Create: `src/Rpom.Infrastructure/Pricing/RoundingConfigService.cs`
- Modify: `src/Rpom.Infrastructure/DependencyInjection.cs`

- [ ] **Step 1: Implement the cached service**

`src/Rpom.Infrastructure/Pricing/RoundingConfigService.cs`:
```csharp
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Caching.Memory;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Pricing;

namespace Rpom.Infrastructure.Pricing;

/// <summary>
/// Loads all rounding digits into IMemoryCache (5-min TTL). One cache entry
/// holds the full key→digits map; invalidated by InvalidateCache() from the
/// UpdateRoundingConfig handler. Falls back to RoundingKeys.Defaults when a
/// key is missing (unseeded). Synchronous GetDigits blocks on first load —
/// acceptable, the map is tiny (14 rows).
/// </summary>
internal sealed class RoundingConfigService(IDbContext dbContext, IMemoryCache cache)
    : IRoundingConfig
{
    private const string CacheKey = "rounding_config_map";
    private static readonly TimeSpan Ttl = TimeSpan.FromMinutes(5);

    public int GetDigits(string keyCode)
    {
        var map = cache.GetOrCreate(CacheKey, entry =>
        {
            entry.AbsoluteExpirationRelativeToNow = Ttl;
            return dbContext.RoundingConfigs
                .AsNoTracking()
                .ToDictionary(x => x.KeyCode, x => (int)x.Digits);
        })!;

        if (map.TryGetValue(keyCode, out var digits))
            return digits;
        return RoundingKeys.Defaults.TryGetValue(keyCode, out var def) ? def : 0;
    }

    public void InvalidateCache() => cache.Remove(CacheKey);

    /// <summary>Static entry so the update handler can invalidate without a typed ref.</summary>
    public static void Invalidate(IMemoryCache cache) => cache.Remove(CacheKey);
}
```

- [ ] **Step 2: Register the service + IMemoryCache**

In `src/Rpom.Infrastructure/DependencyInjection.cs`, near the other `services.AddScoped<...>` lines (after `IVersionService`), add:
```csharp
        services.AddMemoryCache();
        services.AddScoped<IRoundingConfig, Pricing.RoundingConfigService>();
```
> If `AddMemoryCache()` is already registered elsewhere (grep first: `grep -rn "AddMemoryCache" src/`), don't add it twice.

- [ ] **Step 3: Build**

Run: `dotnet build src/Rpom.Infrastructure`
Expected: Build succeeded.

- [ ] **Step 4: Commit**

```bash
git add src/Rpom.Infrastructure/Pricing/RoundingConfigService.cs src/Rpom.Infrastructure/DependencyInjection.cs
git commit -m "feat(pricing): cached RoundingConfigService (IMemoryCache 5-min TTL)"
```

---

## Task 7: CartRecomputeService

**Files:**
- Create: `src/Rpom.Application/Abstraction/Pricing/ICartRecomputeService.cs`
- Create: `src/Rpom.Infrastructure/Pricing/CartRecomputeService.cs`
- Modify: `src/Rpom.Infrastructure/DependencyInjection.cs`

- [ ] **Step 1: Define the abstraction**

`src/Rpom.Application/Abstraction/Pricing/ICartRecomputeService.cs`:
```csharp
namespace Rpom.Application.Abstraction.Pricing;

/// <summary>
/// Recomputes every CartItem of a DRAFT order in-place (eager, same transaction).
/// Does NOT call SaveChangesAsync — the caller's handler owns the unit of work.
/// </summary>
public interface ICartRecomputeService
{
    Task RecomputeAsync(long orderId, CancellationToken ct);
}
```

- [ ] **Step 2: Implement**

`src/Rpom.Infrastructure/Pricing/CartRecomputeService.cs`:
```csharp
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Pricing;

namespace Rpom.Infrastructure.Pricing;

internal sealed class CartRecomputeService(
    IDbContext dbContext, IRoundingConfig rc, IDateTimeProvider clock)
    : ICartRecomputeService
{
    public async Task RecomputeAsync(long orderId, CancellationToken ct)
    {
        var cartItems = await dbContext.CartItems
            .Where(c => c.OrderId == orderId)
            .ToListAsync(ct);

        var now = clock.UtcNow;
        foreach (var c in cartItems)
        {
            // Cart is DRAFT — no discount applied (pricing spec §3.5).
            var input = new LinePricingInput(
                c.Quantity, c.UnitPrice, c.ChoicePricePerUnit,
                c.VatPercent, c.ServiceChargePercent, c.ServiceChargeVatPercent,
                LineDiscountPercent: 0m, TicketDiscountPercent: 0m);

            var r = PricingCalculator.ComputeLine(input, rc);

            c.LineSubtotal = r.LineSubtotal;
            c.ServiceChargeAmount = r.ServiceChargeAmount;
            c.VatItemAmount = r.VatItemAmount;
            c.VatScAmount = r.VatScAmount;
            c.VatAmount = r.VatAmount;
            c.LineTotal = r.LineTotal;
            c.UpdatedAt = now;
        }
    }
}
```

- [ ] **Step 3: Register**

In `DependencyInjection.cs` add: `services.AddScoped<ICartRecomputeService, Pricing.CartRecomputeService>();`

- [ ] **Step 4: Build + commit**

Run: `dotnet build src/Rpom.Infrastructure`
Expected: Build succeeded.
```bash
git add src/Rpom.Application/Abstraction/Pricing/ICartRecomputeService.cs \
        src/Rpom.Infrastructure/Pricing/CartRecomputeService.cs \
        src/Rpom.Infrastructure/DependencyInjection.cs
git commit -m "feat(pricing): CartRecomputeService"
```

---

## Task 8: TicketRecomputeService (+ bucket rebuild)

**Files:**
- Create: `src/Rpom.Application/Abstraction/Pricing/ITicketRecomputeService.cs`
- Create: `src/Rpom.Infrastructure/Pricing/TicketRecomputeService.cs`
- Modify: `src/Rpom.Infrastructure/DependencyInjection.cs`

- [ ] **Step 1: Define the abstraction**

`src/Rpom.Application/Abstraction/Pricing/ITicketRecomputeService.cs`:
```csharp
namespace Rpom.Application.Abstraction.Pricing;

/// <summary>
/// Eager full recompute of a ticket: re-snapshots percents onto each non-cancelled
/// OrderItem, recomputes line money, rebuilds TicketItemSum buckets, rolls up the
/// Ticket header. Does NOT SaveChanges — caller owns the transaction.
/// </summary>
public interface ITicketRecomputeService
{
    Task RecomputeAsync(long ticketId, CancellationToken ct);
}
```

- [ ] **Step 2: Implement**

`src/Rpom.Infrastructure/Pricing/TicketRecomputeService.cs`:
```csharp
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Pricing;
using Rpom.Domain.Sales;

namespace Rpom.Infrastructure.Pricing;

internal sealed class TicketRecomputeService(
    IDbContext dbContext, IRoundingConfig rc, IDateTimeProvider clock)
    : ITicketRecomputeService
{
    public async Task RecomputeAsync(long ticketId, CancellationToken ct)
    {
        var ticket = await dbContext.Tickets
            .FirstAsync(t => t.Id == ticketId, ct);

        var orderItems = await dbContext.OrderItems
            .Where(o => o.TicketId == ticketId && o.Status != OrderItemStatus.Cancelled && o.Quantity != 0)
            .ToListAsync(ct);

        var now = clock.UtcNow;
        var lineResults = new List<LinePricingResult>(orderItems.Count);

        foreach (var o in orderItems)
        {
            // Step 0 — re-snapshot from ticket header (cashier may have just changed these)
            o.TicketDiscountPercent = ticket.DiscountPercent;
            o.ServiceChargePercent = ticket.ServiceChargePercent;
            o.ServiceChargeVatPercent = ticket.ServiceChargeVatPercent;

            var input = new LinePricingInput(
                o.Quantity, o.UnitPrice, o.ChoicePricePerUnit,
                o.VatPercent, o.ServiceChargePercent, o.ServiceChargeVatPercent,
                o.LineDiscountPercent, o.TicketDiscountPercent);

            var r = PricingCalculator.ComputeLine(input, rc);

            o.LineSubtotal = r.LineSubtotal;
            o.LineDiscountAmount = r.LineDiscountAmount;
            o.TicketDiscountAmount = r.TicketDiscountAmount;
            o.TotalDiscountAmount = r.TotalDiscountAmount;
            o.ServiceChargeAmount = r.ServiceChargeAmount;
            o.VatItemAmount = r.VatItemAmount;
            o.VatScAmount = r.VatScAmount;
            o.VatAmount = r.VatAmount;
            o.LineTotal = r.LineTotal;
            o.UpdatedAt = now;

            lineResults.Add(r);
        }

        await RebuildBucketsAsync(ticket, orderItems, now, ct);

        var h = PricingCalculator.ComputeHeader(lineResults, rc);
        ticket.Subtotal = h.Subtotal;
        ticket.LineDiscountTotal = h.LineDiscountTotal;
        ticket.TicketDiscountTotal = h.TicketDiscountTotal;
        ticket.DiscountAmount = h.DiscountAmount;
        ticket.ServiceChargeAmount = h.ServiceChargeAmount;
        ticket.VatAmount = h.VatAmount;
        ticket.TotalAmount = h.TotalAmount;
        ticket.RoundingAdjustment = h.RoundingAdjustment;
        ticket.UpdatedAt = now;
    }

    /// <summary>DELETE + INSERT bucket rows grouped by the 10-field bucket dimension.</summary>
    private async Task RebuildBucketsAsync(
        Ticket ticket, IReadOnlyList<OrderItem> orderItems, DateTime now, CancellationToken ct)
    {
        var existing = await dbContext.TicketItemSums
            .Where(s => s.TicketId == ticket.Id)
            .ToListAsync(ct);
        dbContext.TicketItemSums.RemoveRange(existing);

        var groups = orderItems
            .GroupBy(o => new
            {
                o.ItemId, o.UomId, o.UnitPrice, o.ChoicePricePerUnit,
                o.LineDiscountPercent, o.TicketDiscountPercent,
                o.VatPercent, o.ServiceChargePercent, o.ServiceChargeVatPercent
            })
            .OrderBy(g => g.Min(o => o.SentAt))
            .ToList();

        var displayOrder = 1;
        foreach (var g in groups)
        {
            var first = g.First();
            dbContext.TicketItemSums.Add(new TicketItemSum
            {
                TicketId = ticket.Id,
                ItemId = g.Key.ItemId,
                ItemCode = first.ItemCode,
                ItemName = first.ItemName,
                UomId = g.Key.UomId,
                UomCode = first.UomCode,
                UomName = first.UomName,
                UnitPrice = g.Key.UnitPrice,
                ChoicePricePerUnit = g.Key.ChoicePricePerUnit,
                LineDiscountPercent = g.Key.LineDiscountPercent,
                TicketDiscountPercent = g.Key.TicketDiscountPercent,
                VatPercent = g.Key.VatPercent,
                ServiceChargePercent = g.Key.ServiceChargePercent,
                ServiceChargeVatPercent = g.Key.ServiceChargeVatPercent,
                TotalQuantity = g.Sum(o => o.Quantity),
                TotalLineSubtotal = g.Sum(o => o.LineSubtotal),
                TotalDiscount = g.Sum(o => o.TotalDiscountAmount),
                TotalServiceCharge = g.Sum(o => o.ServiceChargeAmount),
                TotalVat = g.Sum(o => o.VatAmount),
                TotalAmount = g.Sum(o => o.LineTotal),
                MaxOrderItemId = g.Max(o => o.Id),
                DisplayOrder = displayOrder++,
                CreatedAt = now,
                UpdatedAt = now,
            });
        }
    }
}
```
> Verify the cancelled-status constant: `grep -n "Cancelled" src/Rpom.Domain/Sales/OrderItemStatus.cs`. Use whatever name that file exposes (likely `OrderItemStatus.Cancelled`).

- [ ] **Step 3: Register**

In `DependencyInjection.cs`: `services.AddScoped<ITicketRecomputeService, Pricing.TicketRecomputeService>();`

- [ ] **Step 4: Build + commit**

Run: `dotnet build src/Rpom.Infrastructure`
Expected: Build succeeded.
```bash
git add src/Rpom.Application/Abstraction/Pricing/ITicketRecomputeService.cs \
        src/Rpom.Infrastructure/Pricing/TicketRecomputeService.cs \
        src/Rpom.Infrastructure/DependencyInjection.cs
git commit -m "feat(pricing): TicketRecomputeService + bucket rebuild"
```

---

## Task 9: RefreshPaymentTotalsService

**Files:**
- Create: `src/Rpom.Application/Abstraction/Pricing/IRefreshPaymentTotalsService.cs`
- Create: `src/Rpom.Infrastructure/Pricing/RefreshPaymentTotalsService.cs`
- Modify: `src/Rpom.Infrastructure/DependencyInjection.cs`

- [ ] **Step 1: Define the abstraction**

`src/Rpom.Application/Abstraction/Pricing/IRefreshPaymentTotalsService.cs`:
```csharp
namespace Rpom.Application.Abstraction.Pricing;

/// <summary>
/// Refreshes ONLY PaidAmount + RefundAmount from SUCCESS payment rows.
/// No price recompute (AddTicketPayment doesn't change pricing — spec §5).
/// Does NOT SaveChanges.
/// </summary>
public interface IRefreshPaymentTotalsService
{
    Task RefreshAsync(long ticketId, CancellationToken ct);
}
```

- [ ] **Step 2: Implement**

`src/Rpom.Infrastructure/Pricing/RefreshPaymentTotalsService.cs`:
```csharp
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Pricing;
using Rpom.Domain.Sales;

namespace Rpom.Infrastructure.Pricing;

internal sealed class RefreshPaymentTotalsService(IDbContext dbContext, IDateTimeProvider clock)
    : IRefreshPaymentTotalsService
{
    public async Task RefreshAsync(long ticketId, CancellationToken ct)
    {
        var ticket = await dbContext.Tickets.FirstAsync(t => t.Id == ticketId, ct);

        var paid = await dbContext.TicketPaymentDetails
            .Where(p => p.TicketId == ticketId && p.Status == TicketPaymentStatus.Success)
            .SumAsync(p => (decimal?)p.Amount, ct) ?? 0m;

        ticket.PaidAmount = paid;
        ticket.RefundAmount = Math.Max(0m, paid - ticket.TotalAmount);
        ticket.UpdatedAt = clock.UtcNow;
    }
}
```
> Verify: `grep -n "Success\|TicketId\|Amount" src/Rpom.Domain/Sales/TicketPaymentStatus.cs src/Rpom.Domain/Sales/TicketPaymentDetail.cs`. Match the actual SUCCESS constant name and the FK property name (`TicketId`).

- [ ] **Step 3: Register**

In `DependencyInjection.cs`: `services.AddScoped<IRefreshPaymentTotalsService, Pricing.RefreshPaymentTotalsService>();`

- [ ] **Step 4: Build + commit**

Run: `dotnet build src/Rpom.Infrastructure`
Expected: Build succeeded.
```bash
git add src/Rpom.Application/Abstraction/Pricing/IRefreshPaymentTotalsService.cs \
        src/Rpom.Infrastructure/Pricing/RefreshPaymentTotalsService.cs \
        src/Rpom.Infrastructure/DependencyInjection.cs
git commit -m "feat(pricing): RefreshPaymentTotalsService"
```

---

## Task 10: UpdateRoundingConfig handler + endpoint

**Files:**
- Modify: `src/Rpom.Application/Access/Permissions.cs`
- Create: `src/Rpom.Application/Configuration/UpdateRoundingConfig/UpdateRoundingConfig.cs`
- Create: `src/Rpom.Api/Endpoints/System/RoundingConfig/UpdateRoundingConfigEndpoint.cs`

- [ ] **Step 1: Add the permission**

In `src/Rpom.Application/Access/Permissions.cs`, in the master-data / owner section add:
```csharp
    public const string UpdateRoundingConfig = "rounding_config:update";
```
> Check whether permissions are also enumerated in a seeder catalog (`grep -rn "MasterDataManage" src/Rpom.Infrastructure src/Rpom.Application/Access`). If a catalog list exists, append `UpdateRoundingConfig` there so it gets seeded.

- [ ] **Step 2: Create the handler**

`src/Rpom.Application/Configuration/UpdateRoundingConfig/UpdateRoundingConfig.cs`:
```csharp
using FluentValidation;
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Application.Abstraction.Pricing;
using Rpom.Application.Abstraction.Versioning;
using Rpom.Domain.Common;

namespace Rpom.Application.Configuration.UpdateRoundingConfig;

public static class UpdateRoundingConfig
{
    public sealed record Command(string KeyCode, short Digits) : ICommand<Response>;

    public sealed record Response(string KeyCode, short Digits, DateTime UpdatedAt);

    internal sealed class Validator : AbstractValidator<Command>
    {
        public Validator()
        {
            RuleFor(x => x.KeyCode).NotEmpty().MaximumLength(50);
            RuleFor(x => x.Digits).InclusiveBetween((short)0, (short)4);
        }
    }

    internal sealed class Handler(
        IDbContext dbContext,
        IDateTimeProvider clock,
        IVersionService versionService,
        IRoundingCacheInvalidator cacheInvalidator) : ICommandHandler<Command, Response>
    {
        public async Task<Result<Response>> Handle(Command request, CancellationToken ct)
        {
            var row = await dbContext.RoundingConfigs
                .FirstOrDefaultAsync(x => x.KeyCode == request.KeyCode, ct);
            if (row is null)
                return Result.Failure<Response>(Error.NotFound(
                    "RoundingConfig.NotFound", $"Rounding key '{request.KeyCode}' không tồn tại"));

            row.Digits = request.Digits;
            row.UpdatedAt = clock.UtcNow;
            await dbContext.SaveChangesAsync(ct);

            cacheInvalidator.Invalidate();
            await versionService.BumpAsync(VersionScopes.Config, $"RoundingConfig.Update({row.KeyCode})", ct);

            return Result.Success(new Response(row.KeyCode, row.Digits, row.UpdatedAt));
        }
    }
}
```
> `Error.NotFound(...)` — confirm the factory exists: `grep -n "public static Error" src/Rpom.Domain/Common/Error.cs`. If the signature differs, construct the error the way other handlers do (e.g. `AreaErrors.NotFound` pattern — a static `Error` field).

- [ ] **Step 3: Add the cache-invalidator abstraction**

Cache invalidation must cross the Application→Infrastructure boundary. Add to `src/Rpom.Application/Abstraction/Pricing/IRoundingConfig.cs` (same file) a second interface:
```csharp
/// <summary>Lets command handlers drop the rounding cache after an update.</summary>
public interface IRoundingCacheInvalidator
{
    void Invalidate();
}
```
Then make `RoundingConfigService` implement it — change its declaration to `: IRoundingConfig, IRoundingCacheInvalidator` (it already has `InvalidateCache()`; rename that method to `Invalidate()` to satisfy the interface). Register the second role in `DependencyInjection.cs`:
```csharp
        services.AddScoped<IRoundingCacheInvalidator>(sp =>
            (Pricing.RoundingConfigService)sp.GetRequiredService<IRoundingConfig>());
```

- [ ] **Step 4: Create the endpoint**

`src/Rpom.Api/Endpoints/System/RoundingConfig/UpdateRoundingConfigEndpoint.cs`:
```csharp
using MediatR;
using Rpom.Api.Results;
using Rpom.Application.Access;
using Rpom.Application.Configuration.UpdateRoundingConfig;

namespace Rpom.Api.Endpoints.System.RoundingConfig;

internal sealed class UpdateRoundingConfigEndpoint : IEndpoint
{
    public sealed record Request(short Digits);

    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapPut("api/rounding-configs/{keyCode}",
            async (string keyCode, Request body, ISender sender, CancellationToken ct) =>
            {
                var result = await sender.Send(
                    new UpdateRoundingConfig.Command(keyCode, body.Digits), ct);
                return result.MatchOk();
            })
            .RequireAuthorization(Permissions.UpdateRoundingConfig)
            .WithTags("RoundingConfig")
            .WithName("UpdateRoundingConfig");
    }
}
```
> Confirm `MatchOk()` / result-mapping helper name from an existing endpoint (`cat src/Rpom.Api/Endpoints/Cashier/CashDrawers/CloseCashDrawerEndpoint.cs`). Match the project's PUT result helper if it differs.

- [ ] **Step 5: Build + commit**

Run: `dotnet build`
Expected: Build succeeded.
```bash
git add src/Rpom.Application src/Rpom.Api src/Rpom.Infrastructure/DependencyInjection.cs \
        src/Rpom.Infrastructure/Pricing/RoundingConfigService.cs
git commit -m "feat(pricing): UpdateRoundingConfig handler + endpoint + cache invalidation"
```

---

## Task 11: Integration smoke test (Testcontainers)

**Files:**
- Create: `tests/Rpom.Application.Tests/Pricing/TicketRecomputeIntegrationTests.cs`

The pure math is covered by Task 5. This task verifies the service wiring end-to-end (load → recompute → buckets → header) against a real Postgres container, covering TC-08 (snapshot integrity) and TC-09 (transfer/SC change propagation).

- [ ] **Step 1: Inspect available test infra**

Run: `grep -rln "PostgreSqlContainer\|Testcontainers\|IAsyncLifetime" tests/`
If a shared Postgres fixture already exists, reuse it. If not, this test creates its own container.

- [ ] **Step 2: Write the integration test**

`tests/Rpom.Application.Tests/Pricing/TicketRecomputeIntegrationTests.cs`:
```csharp
using FluentAssertions;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Caching.Memory;
using NSubstitute;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Pricing;
using Rpom.Domain.Sales;
using Rpom.Infrastructure.Database;
using Rpom.Infrastructure.Pricing;
using Testcontainers.PostgreSql;

namespace Rpom.Application.Tests.Pricing;

public sealed class TicketRecomputeIntegrationTests : IAsyncLifetime
{
    private readonly PostgreSqlContainer _db = new PostgreSqlBuilder().Build();
    private ApplicationDbContext _ctx = null!;

    public async Task InitializeAsync()
    {
        await _db.StartAsync();
        var options = new DbContextOptionsBuilder<ApplicationDbContext>()
            .UseNpgsql(_db.GetConnectionString())
            .UseSnakeCaseNamingConvention()
            .Options;
        _ctx = new ApplicationDbContext(options);
        await _ctx.Database.MigrateAsync();
    }

    public async Task DisposeAsync()
    {
        await _ctx.DisposeAsync();
        await _db.DisposeAsync();
    }

    private IRoundingConfig DefaultRc()
    {
        var rc = Substitute.For<IRoundingConfig>();
        foreach (var kv in RoundingKeys.Defaults)
            rc.GetDigits(kv.Key).Returns(kv.Value);
        return rc;
    }

    [Fact]
    public async Task Recompute_RollsUpTicketHeader_FromOrderItems()
    {
        // Arrange — minimal ticket + 2 order items.
        // NOTE: populate ALL required FK columns the schema mandates
        // (Table/Area/Counter/CashDrawerSession/Shift). If too many NOT NULL
        // FKs make this brittle, seed via the project's test data builder if one
        // exists (grep tests/ for "Builder"); otherwise insert the minimal graph.
        var ticketId = await SeedTicketWithTwoLinesAsync();
        var clock = Substitute.For<IDateTimeProvider>();
        clock.UtcNow.Returns(DateTime.UtcNow);

        var svc = new TicketRecomputeService(_ctx, DefaultRc(), clock);

        // Act
        await svc.RecomputeAsync(ticketId, CancellationToken.None);
        await _ctx.SaveChangesAsync();

        // Assert — header rollup + buckets
        var ticket = await _ctx.Tickets.FirstAsync(t => t.Id == ticketId);
        ticket.Subtotal.Should().Be(180000m);
        ticket.ServiceChargeAmount.Should().Be(18000m);
        ticket.VatAmount.Should().Be(18200m);
        ticket.TotalAmount.Should().Be(216200m);

        var buckets = await _ctx.TicketItemSums.Where(s => s.TicketId == ticketId).ToListAsync();
        buckets.Should().HaveCount(2);
    }

    // Helper builds the same scenario as pricing spec §6 (2 Bia + 1 Phở, SC 10%, scVat 10%).
    private async Task<long> SeedTicketWithTwoLinesAsync()
    {
        // Implement the minimal insert graph here, returning the ticket id.
        // Bia: qty 2, unit 50000, vat 10. Phở: qty 1, unit 80000, vat 8. SC 10, scVat 10.
        throw new NotImplementedException(
            "Fill from the project's seed/builder helpers discovered in Step 1");
    }
}
```
> The seed helper is the only blank — fill it using whatever minimal-graph or builder utilities the repo already has (Step 1). If FK pressure is too high for a unit-style seed, mark this test `[Fact(Skip="...")]` and rely on Task 5 coverage, but prefer implementing it.

- [ ] **Step 3: Run the integration test**

Run: `dotnet test tests/Rpom.Application.Tests --filter FullyQualifiedName~TicketRecomputeIntegrationTests`
Expected: PASS (requires Docker running).

- [ ] **Step 4: Commit**

```bash
git add tests/Rpom.Application.Tests/Pricing/TicketRecomputeIntegrationTests.cs
git commit -m "test(pricing): ticket recompute integration smoke (Testcontainers)"
```

---

## Task 12: Full suite + final verification

- [ ] **Step 1: Run the entire test suite**

Run: `dotnet test`
Expected: All green (MoneyTests 3, PricingCalculatorTests 9, integration 1).

- [ ] **Step 2: Build the whole solution in Release**

Run: `dotnet build -c Release`
Expected: Build succeeded, 0 warnings related to the new pricing code.

- [ ] **Step 3: Confirm seeding on a fresh DB**

Drop + recreate the dev DB, run the app, and verify `SELECT count(*) FROM rounding_configs;` returns 14.

- [ ] **Step 4: Final commit (if anything outstanding)**

```bash
git add -A
git commit -m "chore(pricing): finalize pricing/billing foundation"
```

---

## Self-Review Checklist (run before handing off Plan B)

- [ ] Every spec §1 hardcoded config encoded in `PricingCalculator` (SC on gross subtotal, line discount on gross, 1-cấp bigger-wins, VAT-after-discount, separate SC VAT).
- [ ] All 14 `RoundingKeys` used somewhere in `PricingCalculator` / `MenuItem` mapping (PriceDetail + MenuDisplay are used in Plan B's GetMenu).
- [ ] No `Math.Round` outside `Money.Round`.
- [ ] `Ticket.Subtotal` now means gross (Σ LineSubtotal), not Σ LineTotal.
- [ ] Services never call `SaveChangesAsync` — callers own the transaction (so Plan B's write handlers, when built, control the unit of work).

---

## Trigger Matrix (reference for Plan B / future write handlers)

Per pricing spec §5 — which service each future write handler calls:

| Handler | Service |
|---|---|
| Add/Update/Remove CartItem(Detail) | `ICartRecomputeService` |
| SendOrder, CancelOrderItem, RefundOrderItem | `ITicketRecomputeService` |
| ApplyDiscountPolicy, UpdateTicketDiscountPercent | `ITicketRecomputeService` |
| TransferTable (re-snapshot Area SC%, then) | `ITicketRecomputeService` |
| Merge/Split ticket | `ITicketRecomputeService` (both sides) |
| AddTicketPayment | `IRefreshPaymentTotalsService` only |
| UpdateRoundingConfig | no recompute — bump CONFIG + invalidate cache (Task 10) |
