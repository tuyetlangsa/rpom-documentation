# Production Presentation Baseline Seeding Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build an explicitly enabled, production-safe presentation baseline seeder that creates the approved restaurant master data, deterministic menu IDs, pricing, semantic BOMs and opening inventory without creating operational transactions or changing the existing ATC SQL scripts.

**Architecture:** Add a scoped `PresentationBaselineSeeder` and five focused presentation stages under `Database/Seeding/Presentation`. All stages share one scoped `ApplicationDbContext`; the orchestrator owns a single transaction, runs preflight and post-validation, and uses natural-key create-or-verify semantics. A static `PresentationSeedCatalog` is the sole declarative source for IDs, names, prices, materials and BOM rows.

**Tech Stack:** .NET 9, C# 13, EF Core/Npgsql/PostgreSQL 17, xUnit, FluentAssertions, Testcontainers, Docker Compose, Markdown runbooks.

## Global Constraints

- Work only on branch `Long` in `Rpom-backend`, `docs` and `NextERP` if the latter needs a change.
- Preserve all unrelated dirty files; stage and commit only files named by each task.
- `Seed:Demo=true` remains forbidden in Production.
- Presentation baseline runs only when `Seed:PresentationBaseline=true`; production default is false.
- Do not modify `scripts/atc_demo_seed.sql` or `scripts/atc_demo_scenario.sql`.
- Preserve exact ATC IDs `5,10,12,42,60,62,76,89,91` and exact code/name/station contract from the approved design.
- `BN` contains only nine ATC items; non-ATC hot dishes use `BN2`; cold dishes and drinks use `BL`.
- Seed no Ticket, Order, OrderItem, CashDrawerSession, Payment, invoice, e-invoice or report history.
- Seed no `PV-VIP-UUDAI`, `Chọn nước dùng kèm`, `UUDAI_VIP5` or SetMenu row for `CB_TRUA_VAN_PHONG`.
- No random menu, price, material, BOM or opening-stock generation.
- Every code change follows red-green-refactor and receives a focused commit.
- Authoritative data contract: `docs/superpowers/specs/2026-08-15-production-presentation-baseline-seeding-design.md`.

---

## File structure

Backend production code:

- `src/Rpom.Infrastructure/Database/Seeding/SeedOptions.cs`: adds the optional presentation flag.
- `src/Rpom.Infrastructure/Database/Seeding/SeedExecutionPolicy.cs`: separates forbidden full demo from allowed explicit presentation baseline.
- `src/Rpom.Infrastructure/Database/Seeding/Presentation/PresentationSeedCatalog.cs`: immutable records and arrays for the approved topology, items, prices, materials and recipes.
- `src/Rpom.Infrastructure/Database/Seeding/Presentation/PresentationRestaurantSeeder.cs`: shifts, UOMs, counters, areas, tables, stations, reasons and POS terminals.
- `src/Rpom.Infrastructure/Database/Seeding/Presentation/PresentationMenuSeeder.cs`: category tree, fixed item IDs, item-category rows and area menu mapping.
- `src/Rpom.Infrastructure/Database/Seeding/Presentation/PresentationPricingSeeder.cs`: price table/variant/entries and two automatic discount policies.
- `src/Rpom.Infrastructure/Database/Seeding/Presentation/PresentationInventorySeeder.cs`: material items, UOM conversions, BOM lines, opening movements and thresholds.
- `src/Rpom.Infrastructure/Database/Seeding/Presentation/PresentationValidationSeeder.cs`: preflight conflicts and post-seed invariants.
- `src/Rpom.Infrastructure/Database/Seeding/Presentation/PresentationBaselineSeeder.cs`: transaction and stage orchestration.
- `src/Rpom.Infrastructure/DependencyInjection.cs`: scoped registrations.
- `src/Rpom.Api/Program.cs`: conditional startup invocation.
- `compose.prod.yaml`: environment mapping with a false default.
- `scripts/setup-env.sh`: writes a false flag into a newly provisioned `/etc/rpom/prod.env`.

Backend tests:

- `tests/Rpom.Application.Tests/Seeding/SeedExecutionPolicyTests.cs`: flag policy.
- `tests/Rpom.Application.Tests/Seeding/SeedTestHost.cs`: presentation registrations and fixture entry points.
- `tests/Rpom.Application.Tests/Seeding/PresentationSeedContractTests.cs`: declarative catalog shape and exact ID contract.
- `tests/Rpom.Application.Tests/Seeding/PresentationSeedRulesTests.cs`: integrated topology/menu/pricing/inventory invariants.
- `tests/Rpom.Application.Tests/Seeding/PresentationSeedConflictTests.cs`: rollback and conflict behavior.

Documentation/config:

- `deploy-config/production/prod.env`: local server reference, false by default; remains gitignored.
- `deploy-config/production/README.md`: first-run enable/disable sequence.
- `docs/superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md`: removes obsolete ERP master-data preparation and adds the baseline precondition.

---

### Task 1: Add the production presentation flag and execution policy

**Files:**
- Modify: `Rpom-backend/src/Rpom.Infrastructure/Database/Seeding/SeedOptions.cs`
- Modify: `Rpom-backend/src/Rpom.Infrastructure/Database/Seeding/SeedExecutionPolicy.cs`
- Modify: `Rpom-backend/tests/Rpom.Application.Tests/Seeding/SeedExecutionPolicyTests.cs`

**Interfaces:**
- Produces: `SeedOptions.PresentationBaseline : bool`.
- Produces: `SeedExecutionPolicy.ShouldRunPresentation(bool presentationEnabled) : bool`.
- Preserves: `SeedExecutionPolicy.ShouldRunDemo(string environmentName, bool demoEnabled) : bool`.

- [ ] **Step 1: Write failing policy tests**

Add these cases:

```csharp
[Theory]
[InlineData(true, true)]
[InlineData(false, false)]
public void PresentationBaseline_ReturnsExplicitDecision(bool enabled, bool expected)
{
    SeedExecutionPolicy.ShouldRunPresentation(enabled).Should().Be(expected);
}

[Fact]
public void SeedOptions_PresentationBaseline_DefaultsToFalse()
{
    new SeedOptions().PresentationBaseline.Should().BeFalse();
}
```

- [ ] **Step 2: Run the focused tests and confirm RED**

Run:

```bash
dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj \
  --filter FullyQualifiedName~SeedExecutionPolicyTests
```

Expected: compile failure because `PresentationBaseline` and `ShouldRunPresentation` do not exist.

- [ ] **Step 3: Add the minimal option and policy**

Implement:

```csharp
public bool PresentationBaseline { get; set; }
```

and:

```csharp
public static bool ShouldRunPresentation(bool presentationEnabled) => presentationEnabled;
```

Do not weaken the Production exception inside `ShouldRunDemo`.

- [ ] **Step 4: Run focused tests and confirm GREEN**

Run the command from Step 2. Expected: all `SeedExecutionPolicyTests` pass.

- [ ] **Step 5: Commit**

```bash
git add src/Rpom.Infrastructure/Database/Seeding/SeedOptions.cs \
  src/Rpom.Infrastructure/Database/Seeding/SeedExecutionPolicy.cs \
  tests/Rpom.Application.Tests/Seeding/SeedExecutionPolicyTests.cs
git commit -m "feat: add presentation baseline seed flag"
```

---

### Task 2: Define the immutable presentation data contract

**Files:**
- Create: `Rpom-backend/src/Rpom.Infrastructure/Database/Seeding/Presentation/PresentationSeedCatalog.cs`
- Create: `Rpom-backend/tests/Rpom.Application.Tests/Seeding/PresentationSeedContractTests.cs`

**Interfaces:**
- Produces nested immutable specifications:
  - `StationSpec(string Code, string Name, string? Description, short DisplayOrder)`.
  - `CounterSpec(string Name, string? Note, short DisplayOrder, IReadOnlyList<AreaSpec> Areas)`.
  - `AreaSpec(string Name, string? Description, short DisplayOrder, decimal ServiceChargePercent, decimal ServiceChargeVatPercent, IReadOnlyList<TableSpec> Tables)`.
  - `SellableItemSpec(int Id, string Code, string Name, string CategoryCode, string UomCode, decimal VatPercent, string? StationCode, int PrepMinutes, bool IsStockable, bool HasRecipe, decimal Price)`.
  - `MaterialSpec(string Code, string Name, string CategoryCode, string BaseUomCode, decimal OpeningQuantity, decimal LowStockThreshold)`.
  - `BomSpec(string SellableItemCode, string MaterialCode, decimal Quantity, string UomCode)`.
- Produces static read-only collections `Stations`, `Counters`, `SellableItems`, `Materials`, `BomLines` and `AtcItemIds`.

- [ ] **Step 1: Write failing contract tests**

Tests must assert exact high-risk contract values:

```csharp
[Fact]
public void AtcItems_KeepExactIdsCodesNamesAndStation()
{
    var rows = PresentationSeedCatalog.SellableItems
        .Where(x => PresentationSeedCatalog.AtcItemIds.Contains(x.Id))
        .OrderBy(x => x.Id)
        .Select(x => (x.Id, x.Code, x.Name, x.StationCode))
        .ToArray();

    rows.Should().Equal(
        (5, "KV_GOI_005", "Nộm sứa hoa chuối", "BN"),
        (10, "KV_GOI_010", "Gỏi tôm càng", "BN"),
        (12, "KV_GOI_012", "Gỏi gà xé phay", "BN"),
        (42, "MC_COM_042", "Cơm gà Hải Nam", "BN"),
        (60, "MC_PHO_060", "Phở gà", "BN"),
        (62, "MC_PHO_062", "Bún bò Huế", "BN"),
        (76, "MC_MI_076", "Mì xào hải sản", "BN"),
        (89, "LN_LAU_089", "Lẩu hải sản", "BN"),
        (91, "LN_LAU_091", "Lẩu riêu cua bắp bò", "BN"));
}

[Fact]
public void Catalog_HasApprovedShape()
{
    PresentationSeedCatalog.Counters.Should().HaveCount(2);
    PresentationSeedCatalog.Counters.Should().OnlyContain(x => x.Areas.Count == 2);
    PresentationSeedCatalog.Counters.SelectMany(x => x.Areas)
        .SelectMany(x => x.Tables).Should().HaveCount(23);
    PresentationSeedCatalog.SellableItems.Should().HaveCount(57);
    PresentationSeedCatalog.SellableItems.Count(x => x.Id is >= 101 and <= 140)
        .Should().Be(40);
    PresentationSeedCatalog.SellableItems
        .Where(x => x.StationCode == "BN")
        .Select(x => x.Id).Should().BeEquivalentTo(PresentationSeedCatalog.AtcItemIds);
}

[Fact]
public void EveryRecipeHasSemanticBomAndEveryBomMaterialExists()
{
    var materialCodes = PresentationSeedCatalog.Materials.Select(x => x.Code).ToHashSet();
    var recipes = PresentationSeedCatalog.SellableItems.Where(x => x.HasRecipe).ToList();
    recipes.Should().OnlyContain(x =>
        PresentationSeedCatalog.BomLines.Any(b => b.SellableItemCode == x.Code));
    PresentationSeedCatalog.BomLines.Should().OnlyContain(x => materialCodes.Contains(x.MaterialCode));
    PresentationSeedCatalog.BomLines.Should().OnlyContain(x => x.Quantity > 0m);
}
```

- [ ] **Step 2: Run focused tests and confirm RED**

```bash
dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj \
  --filter FullyQualifiedName~PresentationSeedContractTests
```

Expected: compile failure because `PresentationSeedCatalog` does not exist.

- [ ] **Step 3: Implement the catalog records and exact arrays**

Use the exact topology, 57 sellable rows, prices and recipe quantities from design sections 5–14. Use explicit literals; no loops that derive price, ID, material selection or BOM quantity from random values.

The first rows must look like:

```csharp
public static readonly IReadOnlySet<int> AtcItemIds =
    new HashSet<int> { 5, 10, 12, 42, 60, 62, 76, 89, 91 };

public static readonly IReadOnlyList<SellableItemSpec> SellableItems =
[
    new(5, "KV_GOI_005", "Nộm sứa hoa chuối", "KV_GOI", "dia", 8m, "BN", 5, false, true, 99_000m),
    new(10, "KV_GOI_010", "Gỏi tôm càng", "KV_GOI", "dia", 8m, "BN", 5, false, true, 139_000m),
    new(12, "KV_GOI_012", "Gỏi gà xé phay", "KV_GOI", "dia", 8m, "BN", 5, false, true, 89_000m)
];
```

The snippet fixes the record shape and the first three ATC literals. The implemented collection must contain all 57 rows enumerated in design sections 8 and 9; the contract test's `HaveCount(57)` and exact ID assertions prevent a partial collection from passing.

Material codes must be stable uppercase Vietnamese-independent identifiers such as `NVL_THIT_BO_THAN`, `NVL_BANH_PHO_TUOI`, `NVL_NUOC_DUNG_BO`, `NVL_GAO_ST25`. `NVL_GAO_ST25` has opening `10m`, threshold `2m`, base `kg` and no BOM reference.

- [ ] **Step 4: Run contract tests and confirm GREEN**

Run the command from Step 2. Expected: all contract tests pass.

- [ ] **Step 5: Commit**

```bash
git add src/Rpom.Infrastructure/Database/Seeding/Presentation/PresentationSeedCatalog.cs \
  tests/Rpom.Application.Tests/Seeding/PresentationSeedContractTests.cs
git commit -m "feat: define presentation seed catalog"
```

---

### Task 3: Seed the restaurant topology and supporting lookups

**Files:**
- Create: `Rpom-backend/src/Rpom.Infrastructure/Database/Seeding/Presentation/PresentationRestaurantSeeder.cs`
- Modify: `Rpom-backend/tests/Rpom.Application.Tests/Seeding/SeedTestHost.cs`
- Create: `Rpom-backend/tests/Rpom.Application.Tests/Seeding/PresentationSeedRulesTests.cs`

**Interfaces:**
- Consumes: `PresentationSeedCatalog.Stations`, `Counters`.
- Produces: `PresentationRestaurantSeeder.SeedAsync(CancellationToken ct = default) : Task`.
- Produces database rows for shifts, UOMs, three stations, two counters, four areas, 23 tables, seven reasons and two POS terminals.

- [ ] **Step 1: Extend the test host registration and write failing topology tests**

Register `PresentationRestaurantSeeder` as scoped and add `RunPresentationRestaurantAsync()` to a fresh essential-only host. Assert:

```csharp
[Fact]
public async Task RestaurantTopology_MatchesApprovedHierarchy()
{
    var counters = await _host.Db.Counters
        .Include(x => x.Areas).ThenInclude(x => x.Tables)
        .OrderBy(x => x.DisplayOrder).ToListAsync();

    counters.Select(x => x.Name).Should().Equal("Quầy Trung Tâm", "Quầy Sân Vườn");
    counters.Should().OnlyContain(x => x.Areas.Count == 2);
    counters.SelectMany(x => x.Areas).SelectMany(x => x.Tables).Should().HaveCount(23);
}

[Fact]
public async Task OperationalLookups_ContainExactRequiredRows()
{
    (await _host.Db.KitchenStations.Select(x => x.Code).ToListAsync())
        .Should().BeEquivalentTo("BN", "BN2", "BL");
    (await _host.Db.CancellationReasons.Where(x => x.IsActive).Select(x => x.Code).ToListAsync())
        .Should().Contain(["QUALITY", "MERGE"]);
    (await _host.Db.PosTerminals.Select(x => x.DeviceToken).ToListAsync())
        .Should().BeEquivalentTo("rpom-pos-thu-ngan-01-2026", "rpom-pos-thu-ngan-02-2026");
}
```

- [ ] **Step 2: Run focused tests and confirm RED**

```bash
dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj \
  --filter FullyQualifiedName~PresentationSeedRulesTests
```

Expected: compile failure because the restaurant seeder/fixture methods do not exist.

- [ ] **Step 3: Implement create-or-verify helpers and topology seeding**

Use `ApplicationDbContext` and `IDateTimeProvider` as scoped dependencies. Each row follows:

```csharp
private static void VerifyEqual<T>(T actual, T expected, string label)
{
    if (!EqualityComparer<T>.Default.Equals(actual, expected))
        throw new InvalidOperationException($"Presentation seed conflict: {label}");
}
```

Create the three shifts, 13 UOMs, station rows, hierarchy, reasons and POS terminals. Existing natural keys must be verified and never updated. A new table starts `AVAILABLE`, active, with the exact seat counts from the catalog (`T/SV=4`, `VIP/PR=6`).

- [ ] **Step 4: Run focused tests and confirm GREEN**

Run the command from Step 2. Expected: topology and supporting lookup tests pass.

- [ ] **Step 5: Commit**

```bash
git add src/Rpom.Infrastructure/Database/Seeding/Presentation/PresentationRestaurantSeeder.cs \
  tests/Rpom.Application.Tests/Seeding/SeedTestHost.cs \
  tests/Rpom.Application.Tests/Seeding/PresentationSeedRulesTests.cs
git commit -m "feat: seed presentation restaurant topology"
```

---

### Task 4: Seed categories, deterministic items and area menus

**Files:**
- Create: `Rpom-backend/src/Rpom.Infrastructure/Database/Seeding/Presentation/PresentationMenuSeeder.cs`
- Modify: `Rpom-backend/tests/Rpom.Application.Tests/Seeding/SeedTestHost.cs`
- Modify: `Rpom-backend/tests/Rpom.Application.Tests/Seeding/PresentationSeedRulesTests.cs`

**Interfaces:**
- Consumes: restaurant UOM/station/area rows and `PresentationSeedCatalog.SellableItems`.
- Produces: `PresentationMenuSeeder.SeedAsync(CancellationToken ct = default) : Task`.
- Produces roots, leaf categories, 57 sellable items, one main category per item and four root area-menu mappings.
- Produces: `PresentationMenuSeeder.SynchronizeItemIdentityAsync(CancellationToken ct) : Task`.

- [ ] **Step 1: Write failing menu contract tests**

Add integration assertions:

```csharp
[Fact]
public async Task Menu_PreservesAtcAndOperationsRouting()
{
    var atc = await _host.Db.Items.Where(x => PresentationSeedCatalog.AtcItemIds.Contains(x.Id))
        .Select(x => new { x.Id, Station = x.KitchenStation!.Code }).ToListAsync();
    atc.Should().HaveCount(9).And.OnlyContain(x => x.Station == "BN");

    var nonAtcAtBn = await _host.Db.Items
        .Where(x => x.KitchenStation != null && x.KitchenStation.Code == "BN"
                    && !PresentationSeedCatalog.AtcItemIds.Contains(x.Id))
        .Select(x => x.Code).ToListAsync();
    nonAtcAtBn.Should().BeEmpty();
}

[Fact]
public async Task Menu_HasExactCatalogAndFourAreaMappings()
{
    var expectedCodes = PresentationSeedCatalog.SellableItems.Select(x => x.Code).ToHashSet();
    var actualCodes = await _host.Db.Items.Where(x => expectedCodes.Contains(x.Code))
        .Select(x => x.Code).ToListAsync();
    actualCodes.Should().BeEquivalentTo(expectedCodes);
    (await _host.Db.AreaMenuCategories.CountAsync()).Should().Be(4);
    var containerId = await _host.Db.Items.Where(x => x.Code == "CB_TRUA_VAN_PHONG")
        .Select(x => x.Id).SingleAsync();
    (await _host.Db.SetMenus.AnyAsync(x => x.ItemId == containerId)).Should().BeFalse();
}
```

- [ ] **Step 2: Run focused tests and confirm RED**

Run the Task 3 focused command. Expected: assertions fail because categories/items are absent.

- [ ] **Step 3: Implement category paths and explicit item IDs**

For a new item, set `Id = spec.Id` explicitly and create exactly one main category. For an existing code, verify ID/name/UOM/VAT/flags/station/prep instead of updating it. For an occupied fixed ID, throw.

Synchronize the identity after saving:

```csharp
await db.Database.ExecuteSqlRawAsync(
    "SELECT setval(pg_get_serial_sequence('public.items', 'id'), " +
    "GREATEST((SELECT COALESCE(MAX(id), 1) FROM public.items), 1), true)", ct);
```

- [ ] **Step 4: Run focused tests and confirm GREEN**

Expected: exact ATC and operation routing, 57 items, four area mappings and null SetMenu pass.

- [ ] **Step 5: Add a sequence test**

Insert a normal item without an explicit ID after seeding and assert its ID is greater than 143, then remove it inside the test transaction/context cleanup.

- [ ] **Step 6: Commit**

```bash
git add src/Rpom.Infrastructure/Database/Seeding/Presentation/PresentationMenuSeeder.cs \
  tests/Rpom.Application.Tests/Seeding/SeedTestHost.cs \
  tests/Rpom.Application.Tests/Seeding/PresentationSeedRulesTests.cs
git commit -m "feat: seed deterministic presentation menu"
```

---

### Task 5: Seed the approved price table and automatic discounts

**Files:**
- Create: `Rpom-backend/src/Rpom.Infrastructure/Database/Seeding/Presentation/PresentationPricingSeeder.cs`
- Modify: `Rpom-backend/tests/Rpom.Application.Tests/Seeding/SeedTestHost.cs`
- Modify: `Rpom-backend/tests/Rpom.Application.Tests/Seeding/PresentationSeedRulesTests.cs`

**Interfaces:**
- Consumes: `PresentationSeedCatalog.SellableItems` and seeded item IDs.
- Produces: `PresentationPricingSeeder.SeedAsync(CancellationToken ct = default) : Task`.
- Produces `PT-NIEM-YET`, `PV-NIEM-YET`, 57 entries, `GIAM10`, `GIAM100`.

- [ ] **Step 1: Write failing pricing tests**

```csharp
[Fact]
public async Task Pricing_HasOneDefaultVariantAndEverySellableItemPriced()
{
    var table = await _host.Db.PriceTables.Include(x => x.PriceVariants)
        .SingleAsync(x => x.Code == "PT-NIEM-YET");
    table.PriceVariants.Select(x => x.Code).Should().Equal("PV-NIEM-YET");
    (await _host.Db.PriceEntries.CountAsync(x => x.PriceVariantId == table.PriceVariants.Single().Id))
        .Should().Be(57);
}

[Fact]
public async Task Discounts_HaveOnlyTheApprovedAutomaticPolicies()
{
    var codes = await _host.Db.DiscountPolicies.OrderBy(x => x.Code)
        .Select(x => new { x.Code, x.IsAutoApply }).ToListAsync();
    codes.Should().BeEquivalentTo([
        new { Code = "GIAM10", IsAutoApply = true },
        new { Code = "GIAM100", IsAutoApply = true }
    ]);
    (await _host.Db.DiscountPolicies.AnyAsync(x => x.Code == "UUDAI_VIP5")).Should().BeFalse();
}
```

- [ ] **Step 2: Run focused tests and confirm RED**

Expected: no price table and no presentation discount policies.

- [ ] **Step 3: Implement fixed pricing and discount conditions**

Create one unbounded all-area variant. Create one price entry per catalog item using `spec.Price`; `IsVatIncluded=false`. Seed `GIAM10` conditions `(200000, PERCENT, 10)` and `(500000, PERCENT, 15)`, plus `GIAM100` `(1000000, FIXED, 100000)`.

Existing rows must be verified field-by-field. Do not call or reuse `DemoPricingSeeder`.

- [ ] **Step 4: Run focused tests and confirm GREEN**

Expected: both tests pass and every entry price matches its catalog spec.

- [ ] **Step 5: Commit**

```bash
git add src/Rpom.Infrastructure/Database/Seeding/Presentation/PresentationPricingSeeder.cs \
  tests/Rpom.Application.Tests/Seeding/SeedTestHost.cs \
  tests/Rpom.Application.Tests/Seeding/PresentationSeedRulesTests.cs
git commit -m "feat: seed presentation pricing and discounts"
```

---

### Task 6: Seed semantic materials, BOMs and opening inventory

**Files:**
- Create: `Rpom-backend/src/Rpom.Infrastructure/Database/Seeding/Presentation/PresentationInventorySeeder.cs`
- Modify: `Rpom-backend/tests/Rpom.Application.Tests/Seeding/SeedTestHost.cs`
- Modify: `Rpom-backend/tests/Rpom.Application.Tests/Seeding/PresentationSeedRulesTests.cs`

**Interfaces:**
- Consumes: `PresentationSeedCatalog.Materials`, `BomLines` and menu rows.
- Consumes: `IStockMovementService.CreateManualAsync(...)`.
- Produces: materials, per-item `g/ml` conversions, explicit BOM lines, low-stock thresholds and opening STOCK_IN movements.

- [ ] **Step 1: Write failing inventory tests**

```csharp
[Fact]
public async Task Inventory_EveryRecipeHasValidSemanticBom()
{
    var recipeIds = await _host.Db.Items.Where(x => x.HasRecipe).Select(x => x.Id).ToListAsync();
    var bomDishIds = await _host.Db.BomLines.Where(x => x.IsActive)
        .Select(x => x.SellableItemId).Distinct().ToListAsync();
    recipeIds.Except(bomDishIds).Should().BeEmpty();

    var invalid = await _host.Db.BomLines.Where(x =>
        !x.MaterialItem.IsStockable || x.MaterialItem.HasRecipe || x.MaterialItem.KitchenStationId != null)
        .Select(x => x.MaterialItem.Code).ToListAsync();
    invalid.Should().BeEmpty();
}

[Fact]
public async Task Inventory_GaoSt25StartsIsolatedAtTenKg()
{
    var rice = await _host.Db.Items.SingleAsync(x => x.Code == "NVL_GAO_ST25");
    (await _host.Db.ItemStocks.SingleAsync(x => x.ItemId == rice.Id)).CurrentQty.Should().Be(10m);
    (await _host.Db.ItemUomConversions.SingleAsync(x => x.ItemId == rice.Id))
        .FactorToBase.Should().Be(0.001m);
    (await _host.Db.BomLines.AnyAsync(x => x.MaterialItemId == rice.Id)).Should().BeFalse();
}
```

- [ ] **Step 2: Run focused tests and confirm RED**

Expected: material, BOM and stock assertions fail.

- [ ] **Step 3: Implement materials and conversions**

Create each material by code under its approved material category. For base `kg`, create active `g` conversion with factor `0.001m`; for base `l`, create active `ml` conversion with factor `0.001m`; create no fake conversion for `qua`, `lon` or `chai`.

- [ ] **Step 4: Implement exact BOM rows**

Resolve item/material/UOM IDs by code and insert each `BomSpec` exactly once. Verify existing `(SellableItemId, MaterialItemId)` rows match quantity, UOM and active status. No RNG is allowed.

- [ ] **Step 5: Implement opening stock through the domain service**

For each stockable item with zero stock movements:

```csharp
await stockMovementService.CreateManualAsync(
    item.Id,
    StockMovementType.StockIn,
    spec.OpeningQuantity,
    "Tồn đầu kỳ phục vụ vận hành nhà hàng",
    bootstrapStaffId,
    now,
    ct);
```

If any movement exists, skip opening stock for that item. Set `LowStockThreshold` from the explicit material/item spec before creating the movement.

- [ ] **Step 6: Run focused tests and confirm GREEN**

Expected: semantic BOM, conversion and 10kg isolation tests pass.

- [ ] **Step 7: Add idempotent stock assertion**

Run the inventory stage a second time and assert stock movement counts and `ItemStock.CurrentQty` values are unchanged.

- [ ] **Step 8: Commit**

```bash
git add src/Rpom.Infrastructure/Database/Seeding/Presentation/PresentationInventorySeeder.cs \
  tests/Rpom.Application.Tests/Seeding/SeedTestHost.cs \
  tests/Rpom.Application.Tests/Seeding/PresentationSeedRulesTests.cs
git commit -m "feat: seed semantic presentation inventory"
```

---

### Task 7: Add atomic orchestration, validation and startup wiring

**Files:**
- Create: `Rpom-backend/src/Rpom.Infrastructure/Database/Seeding/Presentation/PresentationValidationSeeder.cs`
- Create: `Rpom-backend/src/Rpom.Infrastructure/Database/Seeding/Presentation/PresentationBaselineSeeder.cs`
- Modify: `Rpom-backend/src/Rpom.Infrastructure/DependencyInjection.cs`
- Modify: `Rpom-backend/src/Rpom.Api/Program.cs`
- Modify: `Rpom-backend/tests/Rpom.Application.Tests/Seeding/SeedTestHost.cs`
- Create: `Rpom-backend/tests/Rpom.Application.Tests/Seeding/PresentationSeedConflictTests.cs`
- Modify: `Rpom-backend/tests/Rpom.Application.Tests/Seeding/PresentationSeedRulesTests.cs`

**Interfaces:**
- Produces: `PresentationValidationSeeder.PreflightAsync(CancellationToken ct) : Task`.
- Produces: `PresentationValidationSeeder.ValidateAsync(bool requirePristineOpeningStock, CancellationToken ct) : Task`.
- Produces: `PresentationBaselineSeeder.SeedAsync(CancellationToken ct = default) : Task`.
- Startup consumes `SeedExecutionPolicy.ShouldRunPresentation(seedOptions.PresentationBaseline)`.

- [ ] **Step 1: Write failing orchestration/idempotency tests**

Create a `PresentationSeedFixture` that migrates, runs essential seed and then runs the baseline orchestrator. Assert a second baseline run leaves counts unchanged for counters, areas, tables, items, BOMs, price entries, policies and stock movements.

- [ ] **Step 2: Write failing conflict rollback test**

On an essential-only database, insert a temporary UOM and then item ID 5 with code `XUNG_DOT_ID_5`, run the baseline and assert:

```csharp
Func<Task> act = () => host.RunPresentationBaselineAsync();
await act.Should().ThrowAsync<InvalidOperationException>()
    .WithMessage("*ID 5*KV_GOI_005*");
(await host.Db.Counters.CountAsync()).Should().Be(0,
    "preflight/transaction must not leave a partial restaurant baseline");
```

- [ ] **Step 3: Run focused tests and confirm RED**

```bash
dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj \
  --filter "FullyQualifiedName~PresentationSeedRulesTests|FullyQualifiedName~PresentationSeedConflictTests"
```

Expected: missing orchestrator/validator or partial state behavior.

- [ ] **Step 4: Implement preflight and post-validation**

Preflight checks all explicit IDs and code ownership before writes. Post-validation implements section 18 of the approved design: topology counts, routing exclusivity, catalog count, valid BOM/UOM, price coverage, exactly two approved policies, absence of stage-created objects, POS uniqueness and sequence position.

`requirePristineOpeningStock=true` is used on the initial transaction and integration fixture; rerun idempotency may pass false so legitimate post-demo movement does not become a configuration conflict.

- [ ] **Step 5: Implement the transaction orchestrator**

```csharp
public async Task SeedAsync(CancellationToken ct = default)
{
    await validator.PreflightAsync(ct);
    await using var tx = await db.Database.BeginTransactionAsync(ct);
    try
    {
        await restaurant.SeedAsync(ct);
        await menu.SeedAsync(ct);
        await pricing.SeedAsync(ct);
        await inventory.SeedAsync(ct);
        await menu.SynchronizeItemIdentityAsync(ct);
        await validator.ValidateAsync(requirePristineOpeningStock: true, ct);
        await tx.CommitAsync(ct);
    }
    catch
    {
        await tx.RollbackAsync(ct);
        throw;
    }
}
```

If rerunning immediately is a supported path, compute `requirePristineOpeningStock` before the transaction by checking whether presentation opening movements already exist, rather than hardcoding true.

- [ ] **Step 6: Register scoped services and wire Program startup**

Register all presentation stages with `AddScoped`. In `Program.cs`, create a fresh async scope and resolve `PresentationBaselineSeeder` only when the flag is true. Do not resolve it from the root provider.

- [ ] **Step 7: Run focused tests and confirm GREEN**

Run the command from Step 3. Expected: all presentation integration/conflict/idempotency tests pass.

- [ ] **Step 8: Commit**

```bash
git add src/Rpom.Infrastructure/Database/Seeding/Presentation \
  src/Rpom.Infrastructure/DependencyInjection.cs src/Rpom.Api/Program.cs \
  tests/Rpom.Application.Tests/Seeding/SeedTestHost.cs \
  tests/Rpom.Application.Tests/Seeding/PresentationSeedRulesTests.cs \
  tests/Rpom.Application.Tests/Seeding/PresentationSeedConflictTests.cs
git commit -m "feat: orchestrate production presentation baseline"
```

---

### Task 8: Wire production deployment and update the runbook

**Files:**
- Modify: `Rpom-backend/compose.prod.yaml`
- Modify: `Rpom-backend/scripts/setup-env.sh`
- Modify local ignored file: `deploy-config/production/prod.env`
- Modify: `deploy-config/production/README.md`
- Modify: `docs/superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md`

**Interfaces:**
- Compose maps `/etc/rpom/prod.env` variable `Seed__PresentationBaseline` into API environment.
- Runbook consumes the seeded master-data contract and retains only OMS transaction preparation.

- [ ] **Step 1: Write a failing static deployment assertion**

Run:

```bash
rg -n 'Seed__PresentationBaseline.*false' compose.prod.yaml scripts/setup-env.sh
```

Expected before implementation: no match.

- [ ] **Step 2: Add false-by-default deployment wiring**

In compose:

```yaml
Seed__PresentationBaseline: ${Seed__PresentationBaseline:-false}
```

In the generated env template:

```env
Seed__PresentationBaseline=false
```

Add the same false line and first-run enable/disable instructions to the local deploy-config reference and README. Do not commit real secrets from `prod.env`.

- [ ] **Step 3: Rewrite runbook preparation**

Add a mandatory precondition that presentation baseline and `db-config` have completed. Remove manual ERP creation of `BN2`, tables, item routing, `CB_TRUA_VAN_PHONG`, its base price, `NVL_GAO_ST25`, gram conversion, opening 10kg and POS terminal records.

Retain these manual steps verbatim in meaning:

- enter the two seeded POS tokens into separate Windows profiles;
- register/configure real Windows printers;
- open cashier drawer;
- open `VIP1`;
- prepare `T04/T05` through OMS/KDS;
- build seven real revenue days;
- create `PV-VIP-UUDAI`, `Chọn nước dùng kèm`, Set Menu details and `UUDAI_VIP5` live;
- run unchanged ATC SQL after the required OMS context exists.

- [ ] **Step 4: Run static checks**

```bash
rg -n 'Seed__PresentationBaseline|rpom-pos-thu-ngan-01-2026|rpom-pos-thu-ngan-02-2026' \
  compose.prod.yaml scripts/setup-env.sh \
  ../docs/superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md

rg -n 'Tạo mới.*BN2|Tạo nhiều.*T08|Tạo mới Item.*NVL_GAO_ST25|Tạo máy mới' \
  ../docs/superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md
```

Expected: first command finds the new contract; second command has no obsolete preparation matches.

- [ ] **Step 5: Commit backend deployment files**

```bash
git add compose.prod.yaml scripts/setup-env.sh
git commit -m "chore: wire presentation baseline deployment flag"
```

- [ ] **Step 6: Commit tracked documentation only**

```bash
cd ../docs
git add superpowers/plans/2026-08-13-runbook-demo-5-luong-doc-lap.md
git commit -m "docs: consume seeded presentation baseline in runbook"
```

`deploy-config` is ignored/untracked at the workspace root; report its local update separately instead of forcing it into git.

---

### Task 9: Full verification and review

**Files:**
- Review all files changed by Tasks 1–8.
- Do not edit unrelated dirty files.

**Interfaces:**
- Consumes the completed backend and runbook.
- Produces evidence that the implementation satisfies the approved design.

- [ ] **Step 1: Run formatting/diff checks**

```bash
git diff --check
dotnet format Rpom.slnx --verify-no-changes --no-restore
```

Expected: no whitespace or formatting errors in changed code.

- [ ] **Step 2: Run focused seed tests**

```bash
dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj \
  --filter FullyQualifiedName~Seeding
```

Expected: all essential, demo and presentation seeding tests pass.

- [ ] **Step 3: Run the full backend suite**

```bash
dotnet test Rpom.slnx
```

Expected: Domain and Application test projects pass with zero failures.

- [ ] **Step 4: Verify the ATC scripts are byte-for-byte untouched**

```bash
git diff --exit-code -- scripts/atc_demo_seed.sql scripts/atc_demo_scenario.sql
```

Expected: exit code 0 and no output.

- [ ] **Step 5: Verify branch and scoped status in every repository**

```bash
git branch --show-current
git status --short
git -C ../docs branch --show-current
git -C ../docs status --short
```

Expected: both branches are `Long`; only pre-existing unrelated dirt and the intentionally ignored deploy-config reference remain.

- [ ] **Step 6: Perform a fresh-eye code review**

Check every approved design section against implementation, specifically:

- no transaction tables are inserted;
- only nine items route BN;
- opening stock does not duplicate;
- `NVL_GAO_ST25` is not referenced by BOM;
- explicit IDs and sequence SQL are safe on PostgreSQL;
- startup uses a scope and default false flag;
- errors identify the conflicting natural key/ID;
- runbook no longer tells the presenter to recreate seeded master data.

- [ ] **Step 7: Commit only review fixes, if any**

Use focused commit messages matching the fixed subsystem. Do not create an empty “review” commit.

---

## Execution handoff

The user already selected inline execution in the current session: after this plan is complete, use `superpowers:executing-plans`, `superpowers:test-driven-development`, and `superpowers:verification-before-completion`. Do not dispatch subagents. Execute Tasks 1–9 in order with checkpoints after the policy/catalog foundation, after database integration, and after final verification.
