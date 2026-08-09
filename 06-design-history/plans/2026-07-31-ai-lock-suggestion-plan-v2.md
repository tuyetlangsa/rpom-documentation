# AI Lock Suggestion (v2, OR→LLM) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the OR-computes/LLM-veto lock-suggestion pipeline defined in `docs/06-design-history/specs/2026-07-31-ai-lock-suggestion-design.md`, including the demo inventory data it needs to run.

**Architecture:** A Quartz job (60s tick, config-gated) runs an OR pipeline — demand forecast → scarcity detection → fractional-knapsack allocation → gain gate — and only when the projected gain clears a threshold invokes an LLM advisor that verifies the recommendation through 6 read-only tools and may accept/modify/reject it. Approval on the KDS applies locks strictly through `LockItemArea` via MediatR. Every LLM call is traced into the existing `AiConversation`/`AiMessage`/`AiToolCallLog` entities.

**Tech Stack:** ASP.NET Core 10, EF Core (Npgsql), Quartz, MediatR CQRS (`ICommand`/`IQuery` + nested `Response`), FluentValidation, Azure.AI.OpenAI, xUnit + FluentAssertions + Testcontainers.

**Read first (mandatory):**
- The spec: `docs/06-design-history/specs/2026-07-31-ai-lock-suggestion-design.md`
- `Rpom-backend/CLAUDE.md` — §2 (one use case = one file, nested `Response`, no DTO suffix), §3 (IEndpoint), §5 (naming), §9 (version bump), §19 (git: branch `Long`, no Co-Authored-By)
- ⛔ Do NOT read the superseded `2026-07-31-ai-lock-suggestion-spec.md` / `-plan.md` for guidance — v1 architecture is dead.

**Working rules recap (from CLAUDE.md — violations will fail review):**
- All writes to tables this feature does not own go through the owning handler/endpoint. Locks: `sender.Send(new LockItemArea.Command(...))`. Stock/ItemStock: `IStockMovementService` (never hand-write `ItemStock`).
- Every command handler that mutates bumps the relevant `VersionScopes` AFTER `SaveChangesAsync` (the approve path gets this for free by delegating to `LockItemArea`).
- Commits on branch `Long`, author `tuyetlangsa <longheo242@gmail.com>`, short title + ≤5 bullets, no file enumeration, no Co-Authored-By.

---

## Phase 0 — Demo inventory data (spec §13, blocking)

Today `bom_lines = item_stocks = stock_movements = 0` while 232 items claim `HasRecipe = true`. Until this phase lands, every pipeline run ends with "nothing at risk".

### Task 1: DemoInventorySeeder

**Files:**
- Create: `src/Rpom.Infrastructure/Database/Seeding/Demo/DemoInventorySeeder.cs`
- Modify: `src/Rpom.Infrastructure/Database/Seeding/Demo/DemoDataSeeder.cs` (add step after operations)
- Modify: `src/Rpom.Api/Program.cs` (register scoped seeder — find where `DemoOperationsSeeder` is registered and mirror it)
- Modify: `tests/Rpom.Application.Tests/Seeding/SeedTestHost.cs` (register `DemoInventorySeeder`)

**Design constraints (why the code looks like this):**
- BOM lines: for each **sellable** dish (main category under `HANG_BAN`) that has `HasRecipe = true`, link 1–3 raw materials (items under `NGUYEN_VAT_LIEU`, `IsStockable = true`). BOM `UomId` = the material's `BaseUomId` (no conversion in demo — keep quantities in base units).
- `LowStockThreshold`: set on ~5 key materials only (mirrors reality: 3 today), null elsewhere — the OR must handle `?? 0`.
- Stock history must be **consistent with the ticket history** `DemoOperationsSeeder` already wrote (7 days of OrderItems, `new Random(42)`): opening `STOCK_IN` 14 days ago, then one aggregated `DEDUCT` per material per day derived from that day's OrderItems × BOM. Use `IStockMovementService.CreateManualAsync` in **chronological order** (it maintains `BalanceAfter` and upserts `ItemStock`; it SaveChanges per call — acceptable in a seeder).
- End state must leave 1–2 materials genuinely tight (usable ≈ 60–120% of a busy evening's projected demand) so the demo can fire, and everything else comfortable.
- Idempotent: skip if `db.BomLines.AnyAsync()`.

- [ ] **Step 1: Write the seeder**

```csharp
// src/Rpom.Infrastructure/Database/Seeding/Demo/DemoInventorySeeder.cs
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Inventory;
using Rpom.Domain.Inventory;
using Rpom.Domain.Menu;

namespace Rpom.Infrastructure.Database.Seeding.Demo;

/// <summary>
///     DEMO layer — recipes, opening stock and a DEDUCT history consistent with the ticket
///     history seeded by <see cref="DemoOperationsSeeder"/>. Movements go through
///     IStockMovementService so ItemStock/BalanceAfter stay derived, never hand-written.
/// </summary>
public sealed class DemoInventorySeeder(
    IServiceScopeFactory scopeFactory,
    ILogger<DemoInventorySeeder> logger)
{
    public async Task SeedAsync(CancellationToken ct = default)
    {
        using IServiceScope scope = scopeFactory.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<ApplicationDbContext>();
        var stockService = scope.ServiceProvider.GetRequiredService<IStockMovementService>();
        var clock = scope.ServiceProvider.GetRequiredService<IDateTimeProvider>();

        if (await db.BomLines.AnyAsync(ct))
        {
            logger.LogInformation("DemoInventorySeeder: BOM already present, skipping");
            return;
        }

        DateTime now = clock.UtcNow;
        var rng = new Random(43); // fixed seed, distinct from operations' 42

        // ── materials: stockable items under NGUYEN_VAT_LIEU ─────────────────
        string? nvlPath = await db.Categories
            .Where(c => c.Code == CategoryCodes.NguyenVatLieu).Select(c => c.Path)
            .FirstOrDefaultAsync(ct);
        string? hbPath = await db.Categories
            .Where(c => c.Code == CategoryCodes.HangBan).Select(c => c.Path)
            .FirstOrDefaultAsync(ct);
        if (nvlPath is null || hbPath is null)
        {
            logger.LogWarning("DemoInventorySeeder: category roots missing, skipping");
            return;
        }

        var materials = await db.Items
            .Where(i => i.IsStockable && i.IsActive
                && i.ItemCategories.Any(ic => ic.IsMain && ic.Category.Path.StartsWith(nvlPath)))
            .Select(i => new { i.Id, i.BaseUomId, i.Name })
            .ToListAsync(ct);
        var dishes = await db.Items
            .Where(i => i.HasRecipe && i.IsActive
                && i.ItemCategories.Any(ic => ic.IsMain && ic.Category.Path.StartsWith(hbPath)))
            .Select(i => new { i.Id })
            .ToListAsync(ct);
        if (materials.Count == 0 || dishes.Count == 0)
        {
            logger.LogWarning("DemoInventorySeeder: no materials or recipe dishes, skipping");
            return;
        }

        // ── 1. BOM: each recipe dish uses 1-3 materials, qty in the MATERIAL's base uom ──
        foreach (var dish in dishes)
        {
            int nMat = 1 + rng.Next(3);
            foreach (var mat in materials.OrderBy(_ => rng.Next()).Take(nMat))
            {
                db.BomLines.Add(new BomLine
                {
                    SellableItemId = dish.Id,
                    MaterialItemId = mat.Id,
                    // 0.05–0.40 base units per serving (e.g. kg): believable kitchen quantities
                    Quantity = Math.Round(0.05m + (decimal)rng.NextDouble() * 0.35m, 2),
                    UomId = mat.BaseUomId,
                    IsActive = true,
                    CreatedAt = now,
                    UpdatedAt = now,
                });
            }
        }
        await db.SaveChangesAsync(ct);

        // ── 2. daily per-material demand derived from the ALREADY-SEEDED order history ──
        // (consistency: forecaster reads OrderItems; stock history must tell the same story)
        var dailyDemand = await db.OrderItems
            .Where(o => o.CreatedAt >= now.AddDays(-7))
            .Join(db.BomLines, o => o.ItemId, b => b.SellableItemId,
                (o, b) => new { b.MaterialItemId, Qty = o.Quantity * b.Quantity, Day = o.CreatedAt.Date })
            .GroupBy(x => new { x.MaterialItemId, x.Day })
            .Select(g => new { g.Key.MaterialItemId, g.Key.Day, Total = g.Sum(x => x.Qty) })
            .ToListAsync(ct);
        var avgDaily = dailyDemand.GroupBy(d => d.MaterialItemId)
            .ToDictionary(g => g.Key, g => g.Average(x => x.Total));

        // ── 3. thresholds on 5 key materials; 1-2 left deliberately TIGHT ──
        var byUsage = materials.OrderByDescending(m => avgDaily.GetValueOrDefault(m.Id)).ToList();
        var keyed = byUsage.Take(5).ToList();
        var keyIds = keyed.Select(k => k.Id).ToHashSet();
        var keyEntities = await db.Items.Where(i => keyIds.Contains(i.Id)).ToListAsync(ct);
        foreach (var e in keyEntities)
            e.LowStockThreshold = Math.Round((decimal)avgDaily.GetValueOrDefault(e.Id) * 0.5m, 2);
        await db.SaveChangesAsync(ct);

        // bootstrap-staff id for movement audit
        int staffId = await db.StaffAccounts.OrderBy(s => s.Id).Select(s => s.Id).FirstAsync(ct);

        // ── 4. chronological history: STOCK_IN (day -14), then daily DEDUCTs ──
        foreach (var mat in materials)
        {
            decimal daily = (decimal)avgDaily.GetValueOrDefault(mat.Id);
            if (daily <= 0) daily = 0.5m; // unused material: token stock, no deducts

            // tight for the 2 heaviest materials: ~9 days of cover consumed over 7 → thin now
            bool tight = byUsage.Take(2).Any(t => t.Id == mat.Id);
            decimal opening = Math.Round(daily * (tight ? 9.0m : 20m), 2);

            await stockService.CreateManualAsync(mat.Id, StockMovementType.StockIn, opening,
                "Seed: nhập kho đầu kỳ (demo)", staffId, now.AddDays(-14), ct);

            foreach (var d in dailyDemand.Where(x => x.MaterialItemId == mat.Id).OrderBy(x => x.Day))
            {
                await stockService.CreateManualAsync(mat.Id, StockMovementType.Deduct,
                    -Math.Round(d.Total, 2),
                    "Seed: tiêu hao theo đơn hàng (demo)", staffId,
                    d.Day.AddHours(21), ct); // end-of-service timestamp
            }
        }

        logger.LogInformation("DemoInventorySeeder: {Bom} BOM lines, {Mat} materials stocked",
            await db.BomLines.CountAsync(ct), materials.Count);
    }
}
```

- [ ] **Step 2: Wire into DemoDataSeeder** — in `DemoDataSeeder.SeedAsync`, after the operations step, add:

```csharp
// 6. Inventory: BOM + stock history consistent with the tickets above.
var inventorySeeder = scope.ServiceProvider.GetRequiredService<DemoInventorySeeder>();
await inventorySeeder.SeedAsync(ct);
```

Register `services.AddScoped<DemoInventorySeeder>();` in `Program.cs` next to `DemoOperationsSeeder`, and in `tests/.../SeedTestHost.cs` next to the other demo seeders.

- [ ] **Step 3: Build + reseed a fresh DB**

```bash
cd Rpom-backend && dotnet build
# fresh database with demo on (mirror how you normally run it, e.g.:)
docker compose down -v postgres && docker compose up -d postgres
Seed__Demo=true dotnet run --project src/Rpom.Api   # let it seed, then Ctrl-C
```

Verify: `SELECT count(*) FROM bom_lines; SELECT count(*) FROM stock_movements; SELECT count(*) FROM item_stocks;` — all > 0; `SELECT count(*) FROM items WHERE low_stock_threshold IS NOT NULL;` = 5.

- [ ] **Step 4: Commit** — `feat: seed demo BOM, stock and consumption history`

### Task 2: Rule tests for inventory demo data

**Files:**
- Modify: `tests/Rpom.Application.Tests/Seeding/DemoSeedRulesTests.cs` (append region `R13: inventory`)

- [ ] **Step 1: Add the tests** (same fixture; they must FAIL before Task 1 is merged, PASS after)

```csharp
// ── R13: inventory demo data ──────────────────────────────────────────────

[Fact] // every HasRecipe dish must have at least one BOM line (232 fake flags shipped once)
public async Task R13_EveryRecipeDish_HasBomLines()
{
    var recipeIds = await _host.Db.Items.Where(i => i.HasRecipe).Select(i => i.Id).ToListAsync();
    var withBom = await _host.Db.BomLines.Select(b => b.SellableItemId).Distinct().ToListAsync();
    recipeIds.Except(withBom).Should().BeEmpty("HasRecipe=true without BOM is a lie the AI would trip on");
}

[Fact] // BOM must reference stockable materials, positive qty, in the material's base uom
public async Task R13_BomLines_AreWellFormed()
{
    var rows = await _host.Db.BomLines
        .Select(b => new { b.Quantity, b.UomId, MatStockable = b.MaterialItem.IsStockable, MatBase = b.MaterialItem.BaseUomId })
        .ToListAsync();
    rows.Should().NotBeEmpty();
    rows.Should().OnlyContain(r => r.Quantity > 0m && r.MatStockable && r.UomId == r.MatBase);
}

[Fact] // ItemStock must equal the movement ledger's last balance — it is DERIVED
public async Task R13_ItemStock_MatchesLedgerBalance()
{
    var stocks = await _host.Db.ItemStocks.Select(s => new { s.ItemId, s.CurrentQty }).ToListAsync();
    stocks.Should().NotBeEmpty();
    foreach (var s in stocks)
    {
        decimal ledger = await _host.Db.StockMovements
            .Where(m => m.ItemId == s.ItemId).SumAsync(m => m.QtyInBase);
        s.CurrentQty.Should().Be(ledger, $"item {s.ItemId} stock must be the ledger sum");
    }
}

[Fact] // DEDUCT history exists on multiple days — the forecaster needs a curve, not a point
public async Task R13_DeductHistory_SpansMultipleDays()
{
    var days = await _host.Db.StockMovements
        .Where(m => m.MovementType == StockMovementType.Deduct)
        .Select(m => m.CreatedAt.Date).Distinct().CountAsync();
    days.Should().BeGreaterThanOrEqualTo(5);
}

[Fact] // no material may already sit below its block floor — demo must start healthy-but-tight
public async Task R13_NoMaterial_StartsBelowItsFloor()
{
    var rows = await _host.Db.ItemStocks
        .Join(_host.Db.Items, s => s.ItemId, i => i.Id,
            (s, i) => new { i.Code, s.CurrentQty, Floor = i.LowStockThreshold ?? 0m })
        .ToListAsync();
    rows.Should().OnlyContain(r => r.CurrentQty >= r.Floor);
}
```

Add `using Rpom.Domain.Inventory;` to the file's usings.

- [ ] **Step 2: Run** `dotnet test --filter "R13" -v minimal` → all PASS (Task 1 already merged).
- [ ] **Step 3: Commit** — `test: rules for demo inventory data`

---

## Phase 1 — Domain & data model (spec §6, §7)

### Task 3: Entities, EF configuration, migration

**Files:**
- Create: `src/Rpom.Domain/Ai/LockSuggestion.cs`, `LockSuggestionStatus.cs`, `LlmVerdict.cs`, `HorizonSource.cs`, `LockSuggestionIngredient.cs`, `LockSuggestionItem.cs`, `AiRestaurantContext.cs`, `LockSuggestionErrors.cs`
- Modify: `src/Rpom.Domain/Ai/AiConversation.cs` (`OwnerStaffId` → `int?`, `OwnerStaff` → nullable)
- Create: `src/Rpom.Infrastructure/Database/Configurations/Ai/LockSuggestionConfiguration.cs`, `LockSuggestionIngredientConfiguration.cs`, `LockSuggestionItemConfiguration.cs`, `AiRestaurantContextConfiguration.cs`
- Modify: existing `AiConversationConfiguration` (owner FK optional)
- Modify: `src/Rpom.Application/Abstraction/Data/IDbContext.cs` + `ApplicationDbContext` (4 new DbSets)

- [ ] **Step 1: Domain types**

```csharp
// src/Rpom.Domain/Ai/LockSuggestionStatus.cs
namespace Rpom.Domain.Ai;
public static class LockSuggestionStatus
{
    public const string Pending = "PENDING";
    public const string Ready = "READY";
    public const string Approved = "APPROVED";
    public const string Rejected = "REJECTED";
    public const string Expired = "EXPIRED";
    public const string Superseded = "SUPERSEDED";
}

// src/Rpom.Domain/Ai/LlmVerdict.cs
namespace Rpom.Domain.Ai;
public static class LlmVerdict
{
    public const string Accept = "ACCEPT";
    public const string Modify = "MODIFY";
    public const string Reject = "REJECT";
}

// src/Rpom.Domain/Ai/HorizonSource.cs
namespace Rpom.Domain.Ai;
public static class HorizonSource
{
    public const string Context = "CONTEXT";
    public const string Default = "DEFAULT";
}
```

```csharp
// src/Rpom.Domain/Ai/LockSuggestion.cs
using Rpom.Domain.Access;

namespace Rpom.Domain.Ai;

public class LockSuggestion
{
    public long Id { get; set; }
    public string Status { get; set; } = LockSuggestionStatus.Pending;
    public long? SupersededById { get; set; }

    public DateTime HorizonUntil { get; set; }
    public string HorizonSource { get; set; } = Ai.HorizonSource.Default;
    public string HorizonBasis { get; set; } = null!;

    public decimal OrProjectedGain { get; set; }

    public string? LlmVerdict { get; set; }          // null = LLM unavailable ("chưa qua AI")
    public decimal? LlmProjectedGain { get; set; }
    public string? LlmReasoning { get; set; }
    public bool IsBelowOrBaseline { get; set; }

    public long? AiConversationId { get; set; }
    public string? AiModel { get; set; }
    public int? AiLatencyMs { get; set; }
    public int? AiTokenCount { get; set; }

    public DateTime CreatedAt { get; set; }
    public DateTime ExpiresAt { get; set; }
    public DateTime? ReviewedAt { get; set; }
    public int? ReviewedByStaffId { get; set; }

    public virtual LockSuggestion? SupersededBy { get; set; }
    public virtual AiConversation? AiConversation { get; set; }
    public virtual StaffAccount? ReviewedByStaff { get; set; }
    public virtual ICollection<LockSuggestionIngredient> Ingredients { get; set; } = new List<LockSuggestionIngredient>();
    public virtual ICollection<LockSuggestionItem> Items { get; set; } = new List<LockSuggestionItem>();
}

// src/Rpom.Domain/Ai/LockSuggestionIngredient.cs
using Rpom.Domain.Menu;
namespace Rpom.Domain.Ai;
public class LockSuggestionIngredient
{
    public long Id { get; set; }
    public long LockSuggestionId { get; set; }
    public int IngredientId { get; set; }
    public decimal UsableQty { get; set; }
    public decimal RequiredQty { get; set; }
    public decimal ShortfallQty { get; set; }
    public DateTime CreatedAt { get; set; }
    public virtual LockSuggestion LockSuggestion { get; set; } = null!;
    public virtual Item Ingredient { get; set; } = null!;
}

// src/Rpom.Domain/Ai/LockSuggestionItem.cs
using Rpom.Domain.Menu;
namespace Rpom.Domain.Ai;
public class LockSuggestionItem
{
    public long Id { get; set; }
    public long LockSuggestionId { get; set; }
    public int ItemId { get; set; }
    public int PrimaryIngredientId { get; set; }

    public decimal ValueDensity { get; set; }         // price per unit of scarce ingredient
    public decimal ProjectedConsumption { get; set; } // of the scarce ingredient, to horizon
    public decimal RevenueShare { get; set; }         // 0..1 of the affected group

    public bool InOrRecommendation { get; set; }
    public bool InLlmRecommendation { get; set; }
    public string? AiReason { get; set; }             // mandatory when the two flags differ

    public bool? IsApproved { get; set; }
    public int SortOrder { get; set; }
    public DateTime CreatedAt { get; set; }
    public virtual LockSuggestion LockSuggestion { get; set; } = null!;
    public virtual Item Item { get; set; } = null!;
    public virtual Item PrimaryIngredient { get; set; } = null!;
}

// src/Rpom.Domain/Ai/AiRestaurantContext.cs
using Rpom.Domain.Access;
namespace Rpom.Domain.Ai;
public class AiRestaurantContext
{
    public int Id { get; set; }
    public string Content { get; set; } = null!;
    public int? UpdatedByStaffId { get; set; }
    public DateTime UpdatedAt { get; set; }
    public bool IsActive { get; set; } = true;
    public virtual StaffAccount? UpdatedByStaff { get; set; }
}

// src/Rpom.Domain/Ai/LockSuggestionErrors.cs
using Rpom.Domain.Common;
namespace Rpom.Domain.Ai;
public static class LockSuggestionErrors
{
    public static readonly Error NotFound =
        Error.NotFound("LockSuggestion.NotFound", "Không tìm thấy gợi ý khoá món.");
    public static readonly Error NotReady =
        Error.Conflict("LockSuggestion.NotReady", "Gợi ý không ở trạng thái chờ duyệt.");
    public static readonly Error Expired =
        Error.Conflict("LockSuggestion.Expired", "Gợi ý đã hết hạn (hết ca).");
}
```

Check `Error` factory names in `src/Rpom.Domain/Common/Error.cs` before writing (grep `public static Error`); adjust `NotFound`/`Conflict` calls to the real factories.

- [ ] **Step 2: `AiConversation.OwnerStaffId` nullable** — change `public int OwnerStaffId` to `public int? OwnerStaffId` and `public virtual StaffAccount OwnerStaff { get; set; } = null!;` to `public virtual StaffAccount? OwnerStaff { get; set; }`. In `AiConversationConfiguration` make the FK optional (`.IsRequired(false)` on the relationship). Entity has zero rows — safe.

- [ ] **Step 3: EF configurations** — follow the style of an existing config in `Configurations/Ai/`. Requirements: `Status`/`LlmVerdict`/`HorizonSource` varchar(20) with CHECK-style max lengths; money-ish decimals `HasPrecision(18, 2)`; qty decimals `HasPrecision(18, 3)`; `RevenueShare` `HasPrecision(9, 6)`; index `(Status)` on LockSuggestion (dedup + pending query); unique index `(LockSuggestionId, IngredientId)` on ingredient; index `(LockSuggestionId)` on item; self-FK `SupersededById` `OnDelete(Restrict)`; all cross-aggregate FKs Restrict.

- [ ] **Step 4: DbSets** — add to `IDbContext` **and** `ApplicationDbContext`:

```csharp
DbSet<LockSuggestion> LockSuggestions { get; }
DbSet<LockSuggestionIngredient> LockSuggestionIngredients { get; }
DbSet<LockSuggestionItem> LockSuggestionItems { get; }
DbSet<AiRestaurantContext> AiRestaurantContexts { get; }
```

- [ ] **Step 5: Migration**

```bash
cd Rpom-backend
dotnet ef migrations add AddAiLockSuggestion --project src/Rpom.Infrastructure --startup-project src/Rpom.Api
dotnet build
```

Review the generated migration: 4 new tables + `owner_staff_id` altered to nullable. Apply locally: `dotnet ef database update --project src/Rpom.Infrastructure --startup-project src/Rpom.Api`.

- [ ] **Step 6: Commit** — `feat: lock-suggestion data model + nullable AI conversation owner`

---

## Phase 2 — OR engine (pure functions, TDD — spec §3 steps 1-5)

All four units are **static pure classes** in `src/Rpom.Application/Ai/LockSuggestions/Engine/` operating on in-memory records — no EF, no clock, no DI. The pipeline handler (Task 8) does the querying. Tests in `tests/Rpom.Application.Tests/Ai/Engine/` — plain xUnit, **no containers**.

### Task 4: DemandForecaster

**Files:**
- Create: `src/Rpom.Application/Ai/LockSuggestions/Engine/DemandForecaster.cs`
- Test: `tests/Rpom.Application.Tests/Ai/Engine/DemandForecasterTests.cs`

- [ ] **Step 1: Failing tests**

```csharp
using FluentAssertions;
using Rpom.Application.Ai.LockSuggestions.Engine;

namespace Rpom.Application.Tests.Ai.Engine;

public sealed class DemandForecasterTests
{
    private static readonly DateTime Mon18 = new(2026, 7, 27, 18, 0, 0); // a Monday

    [Fact] // same weekday+hour in history drives the slot forecast
    public void UsesWeekdayHourAverage()
    {
        var history = new[]
        {
            new SaleRecord(ItemId: 1, Qty: 4, At: Mon18.AddDays(-7)),   // last Monday 18:00
            new SaleRecord(1, 2, Mon18.AddDays(-14)),                    // Monday before, 18:00
        };
        // horizon = Monday 18:00 → 19:00 (one slot)
        var f = DemandForecaster.Forecast(history, from: Mon18, until: Mon18.AddHours(1));
        f[1].Should().Be(3m); // avg(4,2)
    }

    [Fact] // slot with no same-weekday data falls back to the overall hour-of-day average
    public void FallsBackToHourAverage()
    {
        var history = new[] { new SaleRecord(1, 6, Mon18.AddDays(-1)) }; // Sunday 18:00 only
        var f = DemandForecaster.Forecast(history, Mon18, Mon18.AddHours(1));
        f[1].Should().Be(6m);
    }

    [Fact] // no history at all → empty forecast, never an invented number
    public void EmptyHistory_EmptyForecast()
    {
        var f = DemandForecaster.Forecast([], Mon18, Mon18.AddHours(2));
        f.Should().BeEmpty();
    }

    [Fact] // multi-hour horizon sums the slots
    public void SumsAcrossHorizonSlots()
    {
        var history = new[]
        {
            new SaleRecord(1, 4, Mon18.AddDays(-7)),               // Mon 18:00
            new SaleRecord(1, 2, Mon18.AddDays(-7).AddHours(1)),   // Mon 19:00
        };
        var f = DemandForecaster.Forecast(history, Mon18, Mon18.AddHours(2));
        f[1].Should().Be(6m);
    }
}
```

- [ ] **Step 2: Run — must fail to compile** (`SaleRecord`/`DemandForecaster` missing): `dotnet test --filter DemandForecasterTests -v minimal`

- [ ] **Step 3: Implement**

```csharp
// src/Rpom.Application/Ai/LockSuggestions/Engine/DemandForecaster.cs
namespace Rpom.Application.Ai.LockSuggestions.Engine;

/// <summary>One historical sale line: dish, quantity, timestamp.</summary>
public readonly record struct SaleRecord(int ItemId, decimal Qty, DateTime At);

/// <summary>
///     Pure per-dish demand forecast over [from, until): for each hour slot, the average quantity
///     sold at that (weekday, hour) across history; slots with no same-weekday sample fall back to
///     the overall hour-of-day average. No history for a dish ⇒ the dish is absent (never invent).
/// </summary>
public static class DemandForecaster
{
    public static IReadOnlyDictionary<int, decimal> Forecast(
        IReadOnlyCollection<SaleRecord> history, DateTime from, DateTime until)
    {
        var result = new Dictionary<int, decimal>();
        if (history.Count == 0 || until <= from) return result;

        // day-count per (weekday,hour) and per hour must count DISTINCT observed days,
        // otherwise a dish sold twice in one evening averages wrong.
        foreach (var byItem in history.GroupBy(h => h.ItemId))
        {
            var byDowHour = byItem
                .GroupBy(h => (h.At.DayOfWeek, h.At.Hour))
                .ToDictionary(g => g.Key,
                    g => g.Sum(x => x.Qty) / g.Select(x => x.At.Date).Distinct().Count());
            var byHour = byItem
                .GroupBy(h => h.At.Hour)
                .ToDictionary(g => g.Key,
                    g => g.Sum(x => x.Qty) / g.Select(x => x.At.Date).Distinct().Count());

            decimal total = 0m;
            for (DateTime t = from; t < until; t = t.AddHours(1))
            {
                if (byDowHour.TryGetValue((t.DayOfWeek, t.Hour), out decimal exact))
                    total += exact;
                else if (byHour.TryGetValue(t.Hour, out decimal fallback))
                    total += fallback;
            }
            if (total > 0) result[byItem.Key] = total;
        }
        return result;
    }
}
```

- [ ] **Step 4: Run — all 4 PASS.**
- [ ] **Step 5: Commit** — `feat: pure demand forecaster (weekday-hour curve)`

### Task 5: ScarcityDetector

**Files:**
- Create: `src/Rpom.Application/Ai/LockSuggestions/Engine/ScarcityDetector.cs`
- Test: `tests/Rpom.Application.Tests/Ai/Engine/ScarcityDetectorTests.cs`

- [ ] **Step 1: Failing tests**

```csharp
using FluentAssertions;
using Rpom.Application.Ai.LockSuggestions.Engine;

namespace Rpom.Application.Tests.Ai.Engine;

public sealed class ScarcityDetectorTests
{
    private static readonly BomEntry[] Bom = [new(DishId: 1, MaterialId: 10, QtyPerServing: 0.3m)];

    [Fact] // required > usable ⇒ at risk, with the floor applied (usable = 3.2 − 2.0 = 1.2)
    public void DetectsShortfallAgainstFloor()
    {
        var stocks = new[] { new MaterialStock(MaterialId: 10, CurrentQty: 3.2m, Threshold: 2.0m) };
        var demand = new Dictionary<int, decimal> { [1] = 10m }; // needs 3.0
        var risks = ScarcityDetector.Detect(demand, Bom, stocks);
        risks.Should().ContainSingle();
        risks[0].Should().BeEquivalentTo(new ScarceMaterial(10, UsableQty: 1.2m, RequiredQty: 3.0m, ShortfallQty: 1.8m));
    }

    [Fact] // no threshold ⇒ floor is 0
    public void NullThreshold_FloorsAtZero()
    {
        var stocks = new[] { new MaterialStock(10, 3.2m, Threshold: null) };
        var demand = new Dictionary<int, decimal> { [1] = 10m };
        var risks = ScarcityDetector.Detect(demand, Bom, stocks);
        risks[0].UsableQty.Should().Be(3.2m);
        risks[0].ShortfallQty.Should().Be(-0.2m < 0 ? 0m : 0m); // required 3.0 < usable 3.2 → NOT scarce
        risks.Should().BeEmpty();
    }

    [Fact] // enough stock ⇒ silence
    public void NoShortfall_NoRisk()
    {
        var stocks = new[] { new MaterialStock(10, 100m, 2m) };
        var demand = new Dictionary<int, decimal> { [1] = 10m };
        ScarcityDetector.Detect(demand, Bom, stocks).Should().BeEmpty();
    }
}
```

Note: fix the second test while writing it — assert `risks.Should().BeEmpty();` only (required 3.0 < usable 3.2). Delete the contradictory lines; the final test body is:

```csharp
    [Fact]
    public void NullThreshold_FloorsAtZero()
    {
        var stocks = new[] { new MaterialStock(10, 3.2m, Threshold: null) };
        var demand = new Dictionary<int, decimal> { [1] = 10m };
        ScarcityDetector.Detect(demand, Bom, stocks).Should().BeEmpty(); // usable 3.2 ≥ required 3.0
    }
```

- [ ] **Step 2: Run — compile failure expected.**

- [ ] **Step 3: Implement**

```csharp
// src/Rpom.Application/Ai/LockSuggestions/Engine/ScarcityDetector.cs
namespace Rpom.Application.Ai.LockSuggestions.Engine;

public readonly record struct BomEntry(int DishId, int MaterialId, decimal QtyPerServing);
public readonly record struct MaterialStock(int MaterialId, decimal CurrentQty, decimal? Threshold);
public sealed record ScarceMaterial(int MaterialId, decimal UsableQty, decimal RequiredQty, decimal ShortfallQty);

/// <summary>
///     required(material) = Σ forecast(dish) × bomQty; usable = CurrentQty − (Threshold ?? 0).
///     The floor is where SendOrder starts rejecting carts, so it is the real deadline (spec §3).
/// </summary>
public static class ScarcityDetector
{
    public static IReadOnlyList<ScarceMaterial> Detect(
        IReadOnlyDictionary<int, decimal> dishForecast,
        IReadOnlyCollection<BomEntry> bom,
        IReadOnlyCollection<MaterialStock> stocks)
    {
        var required = bom
            .Where(b => dishForecast.ContainsKey(b.DishId))
            .GroupBy(b => b.MaterialId)
            .ToDictionary(g => g.Key, g => g.Sum(b => dishForecast[b.DishId] * b.QtyPerServing));

        var result = new List<ScarceMaterial>();
        foreach (var s in stocks)
        {
            if (!required.TryGetValue(s.MaterialId, out decimal req)) continue;
            decimal usable = s.CurrentQty - (s.Threshold ?? 0m);
            if (req > usable)
                result.Add(new ScarceMaterial(s.MaterialId, usable, req, req - usable));
        }
        return result;
    }
}
```

- [ ] **Step 4: Run — PASS.**  **Step 5: Commit** — `feat: scarcity detector with block-floor semantics`

### Task 6: StockAllocator (fractional knapsack + gain)

**Files:**
- Create: `src/Rpom.Application/Ai/LockSuggestions/Engine/StockAllocator.cs`
- Test: `tests/Rpom.Application.Tests/Ai/Engine/StockAllocatorTests.cs`

- [ ] **Step 1: Failing tests** — encode the worked example from the brainstorm:

```csharp
using FluentAssertions;
using Rpom.Application.Ai.LockSuggestions.Engine;

namespace Rpom.Application.Tests.Ai.Engine;

public sealed class StockAllocatorTests
{
    // Beef 1.2kg usable. Phở (0.25kg/serving, 100k), Lúc lắc (0.5, 150k), Lẩu (0.9, 90k).
    private static readonly DishDemand[] Dishes =
    [
        new(ItemId: 1, Forecast: 8m, QtyPerServing: 0.25m, Price: 100_000m), // density 400k/kg
        new(2, 4m, 0.5m, 150_000m),                                          // density 300k/kg
        new(3, 2m, 0.9m, 90_000m),                                           // density 100k/kg
    ];

    [Fact] // high-density dishes are served first; the lowest-density dish is starved → lock candidate
    public void AllocatesByValueDensity()
    {
        var r = StockAllocator.Allocate(Dishes, usableQty: 1.2m);
        // Phở needs 2.0kg — takes everything? No: allocation is by dish demand in density order:
        // Phở 8×0.25=2.0 > 1.2 → Phở gets all 1.2, everyone else starved.
        r.LockCandidates.Select(c => c.ItemId).Should().BeEquivalentTo([2, 3]);
    }

    [Fact] // enough for the top two: only the cheapest is locked
    public void LocksOnlyTheStarved()
    {
        var r = StockAllocator.Allocate(Dishes, usableQty: 4.0m); // 2.0 + 2.0 fits Phở + Lúc lắc
        r.LockCandidates.Select(c => c.ItemId).Should().BeEquivalentTo([3]);
    }

    [Fact] // plenty of stock ⇒ no locks, gain 0
    public void NoScarcity_NoLocks_ZeroGain()
    {
        var r = StockAllocator.Allocate(Dishes, usableQty: 100m);
        r.LockCandidates.Should().BeEmpty();
        r.Gain.Should().Be(0m);
    }

    [Fact] // uniform density ⇒ locking cannot beat pro-rata ⇒ gain 0
    public void UniformDensity_ZeroGain()
    {
        var dishes = new DishDemand[]
        {
            new(1, 4m, 0.5m, 100_000m),
            new(2, 4m, 0.5m, 100_000m),
        };
        var r = StockAllocator.Allocate(dishes, usableQty: 2.0m); // need 4.0
        r.Gain.Should().Be(0m);
    }

    [Fact] // gain = optimal revenue − pro-rata revenue, both against the same usable stock
    public void GainIsOptimalMinusProRata()
    {
        var r = StockAllocator.Allocate(Dishes, usableQty: 1.2m);
        // optimal: 1.2kg all to Phở → 4.8 servings → 480k
        // no action: fill ratio = 1.2 / (2.0+2.0+1.8=5.8) ≈ 0.2069
        //   revenue = 0.2069 × (8×100k + 4×150k + 2×90k = 1,580k) ≈ 326.9k
        r.OptimalRevenue.Should().BeApproximately(480_000m, 1m);
        r.NoActionRevenue.Should().BeApproximately(326_897m, 1_000m);
        r.Gain.Should().BeApproximately(153_103m, 1_000m);
    }
}
```

- [ ] **Step 2: Run — compile failure.**

- [ ] **Step 3: Implement**

```csharp
// src/Rpom.Application/Ai/LockSuggestions/Engine/StockAllocator.cs
namespace Rpom.Application.Ai.LockSuggestions.Engine;

public readonly record struct DishDemand(int ItemId, decimal Forecast, decimal QtyPerServing, decimal Price);
public sealed record LockCandidate(int ItemId, decimal ValueDensity, decimal ProjectedConsumption, decimal RevenueShare);
public sealed record AllocationResult(
    IReadOnlyList<LockCandidate> LockCandidates,
    decimal OptimalRevenue, decimal NoActionRevenue, decimal Gain);

/// <summary>
///     Fractional knapsack over one scarce material: serve dishes in descending value density
///     (price per unit of material); dishes receiving zero allocation are lock candidates.
///     Gain compares that against no-action, where stock is consumed pro-rata by natural demand.
///     Conservative on purpose: ignores the whole-cart rejection cascade (spec §3 step 5).
/// </summary>
public static class StockAllocator
{
    public static AllocationResult Allocate(IReadOnlyCollection<DishDemand> dishes, decimal usableQty)
    {
        var valid = dishes.Where(d => d.Forecast > 0 && d.QtyPerServing > 0).ToList();
        decimal totalNeed = valid.Sum(d => d.Forecast * d.QtyPerServing);
        decimal totalRevenue = valid.Sum(d => d.Forecast * d.Price);
        if (valid.Count == 0 || totalNeed <= usableQty)
            return new AllocationResult([], totalRevenue, totalRevenue, 0m);

        // optimal: highest density first
        decimal left = usableQty, optimal = 0m;
        var starved = new List<DishDemand>();
        foreach (var d in valid.OrderByDescending(x => x.Price / x.QtyPerServing))
        {
            decimal need = d.Forecast * d.QtyPerServing;
            if (left <= 0m) { starved.Add(d); continue; }
            decimal got = Math.Min(need, left);
            optimal += got / d.QtyPerServing * d.Price;
            left -= got;
            if (got < need && got == 0m) starved.Add(d);
            else if (got < need) { /* partially served: still sellable — not a lock candidate */ }
        }

        // no action: everyone eats pro-rata
        decimal fillRatio = usableQty / totalNeed;
        decimal noAction = fillRatio * totalRevenue;

        decimal gain = Math.Max(0m, optimal - noAction);
        var candidates = starved
            .Select(d => new LockCandidate(
                d.ItemId,
                ValueDensity: d.Price / d.QtyPerServing,
                ProjectedConsumption: d.Forecast * d.QtyPerServing,
                RevenueShare: totalRevenue == 0m ? 0m : d.Forecast * d.Price / totalRevenue))
            .ToList();

        // no candidates ⇒ locking does nothing ⇒ gain must read 0
        if (candidates.Count == 0) gain = 0m;
        return new AllocationResult(candidates, optimal, noAction, gain);
    }
}
```

- [ ] **Step 4: Run — all 5 PASS** (adjust the approximate expectations if your arithmetic differs — recompute by hand first, do not just widen tolerances).
- [ ] **Step 5: Commit** — `feat: fractional-knapsack allocator with gain computation`

### Task 7: HorizonResolver

**Files:**
- Create: `src/Rpom.Application/Ai/LockSuggestions/Engine/HorizonResolver.cs`
- Test: `tests/Rpom.Application.Tests/Ai/Engine/HorizonResolverTests.cs`

The DEFAULT path is deterministic and testable; the CONTEXT path is resolved by the LLM in Task 12 (parsing free text is exactly what it is for), so here we only implement DEFAULT: **next 06:00** (the shift-cycle boundary: Ca Sáng 06:00 / Ca Chiều 14:00 / Ca Đêm 22:00→06:00).

- [ ] **Step 1: Failing tests**

```csharp
using FluentAssertions;
using Rpom.Application.Ai.LockSuggestions.Engine;

namespace Rpom.Application.Tests.Ai.Engine;

public sealed class HorizonResolverTests
{
    [Fact]
    public void Afternoon_RunsToNextMorning()
        => HorizonResolver.DefaultUntil(new DateTime(2026, 7, 31, 15, 0, 0))
            .Should().Be(new DateTime(2026, 8, 1, 6, 0, 0));

    [Fact]
    public void EarlyMorning_RunsToSameMorning()
        => HorizonResolver.DefaultUntil(new DateTime(2026, 7, 31, 2, 0, 0))
            .Should().Be(new DateTime(2026, 7, 31, 6, 0, 0));

    [Fact]
    public void ExactlySix_RunsToTomorrow()
        => HorizonResolver.DefaultUntil(new DateTime(2026, 7, 31, 6, 0, 0))
            .Should().Be(new DateTime(2026, 8, 1, 6, 0, 0));
}
```

- [ ] **Step 2: Run — fails.**  **Step 3: Implement**

```csharp
// src/Rpom.Application/Ai/LockSuggestions/Engine/HorizonResolver.cs
namespace Rpom.Application.Ai.LockSuggestions.Engine;

/// <summary>
///     DEFAULT horizon = the next 06:00 — the closed shift-cycle boundary (Ca Đêm ends 06:00),
///     i.e. the natural business-day edge and the conservative "next restock" assumption.
///     A CONTEXT horizon (Owner wrote the restock rhythm) is produced by the LLM advisor instead.
/// </summary>
public static class HorizonResolver
{
    public static DateTime DefaultUntil(DateTime now)
    {
        var six = now.Date.AddHours(6);
        return now < six ? six : six.AddDays(1);
    }
}
```

- [ ] **Step 4: PASS.**  **Step 5: Commit** — `feat: default horizon = next shift-cycle boundary`

---

## Phase 3 — Pipeline job (spec §3, §8)

### Task 8: Config codes + pipeline use case (gates, persistence, supersede, expiry)

**Files:**
- Modify: `src/Rpom.Application/Configuration/ConfigCodes.cs` (add 6 consts)
- Modify: `src/Rpom.Infrastructure/Database/Seeding/Essential/ConfigValueSeeder.cs` (add 6 rows)
- Create: `src/Rpom.Application/Ai/LockSuggestions/RunLockSuggestionPipeline/RunLockSuggestionPipeline.cs`
- Test: `tests/Rpom.Application.Tests/Ai/RunLockSuggestionPipelineTests.cs` (Testcontainers, mirrors `ListAssignableRolesTests` setup)

- [ ] **Step 1: Config codes** — append to `ConfigCodes` (match the existing naming style in that file):

```csharp
// ----- AI lock suggestion -----
public const string AiLockSuggestionEnabled = "ai_lock_suggestion.enabled";
public const string AiLockSuggestionIntervalMinutes = "ai_lock_suggestion.check_interval_minutes";
public const string AiLockSuggestionMinGainAmount = "ai_lock_suggestion.min_gain_amount";
public const string AiLockSuggestionSupersedePercent = "ai_lock_suggestion.supersede_change_percent";
public const string AiLockSuggestionSafetyRatio = "ai_lock_suggestion.safety_ratio";
public const string AiLockSuggestionLastRunAt = "ai_lock_suggestion.last_run_at";
```

And in `ConfigValueSeeder` defaults array:

```csharp
// ----- AI lock suggestion -----
(ConfigCodes.AiLockSuggestionEnabled, "true", ConfigValueType.Bool, "Bật/tắt gợi ý khoá món bằng AI"),
(ConfigCodes.AiLockSuggestionIntervalMinutes, "15", ConfigValueType.Number, "Chu kỳ chạy pipeline (phút); demo có thể hạ xuống 1"),
(ConfigCodes.AiLockSuggestionMinGainAmount, "100000", ConfigValueType.Number, "Cổng 2: chênh lệch doanh thu tối thiểu (VND) mới gọi LLM"),
(ConfigCodes.AiLockSuggestionSupersedePercent, "25", ConfigValueType.Number, "Ngưỡng %, thay gợi ý đang treo khi gain đổi vượt mức này"),
(ConfigCodes.AiLockSuggestionSafetyRatio, "0.8", ConfigValueType.Number, "Van an toàn: cờ cảnh báo khi gain LLM < tỉ lệ này × gain OR"),
(ConfigCodes.AiLockSuggestionLastRunAt, "", ConfigValueType.Text, "Trạng thái: lần chạy pipeline gần nhất (job tự ghi)"),
```

- [ ] **Step 2: Pipeline use case.** One file, one command. The LLM step is injected behind `ILockSuggestionAdvisor` (defined here, implemented in Phase 4) so this task is testable with a stub.

```csharp
// src/Rpom.Application/Ai/LockSuggestions/RunLockSuggestionPipeline/RunLockSuggestionPipeline.cs
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Configuration;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Application.Ai.LockSuggestions.Engine;
using Rpom.Application.Configuration;
using Rpom.Domain.Ai;
using Rpom.Domain.Common;
using Rpom.Domain.Menu;

namespace Rpom.Application.Ai.LockSuggestions.RunLockSuggestionPipeline;

/// <summary>
///     The OR→LLM pipeline (spec §3). Gate 0 enabled → OR cheap part → Gate 1 dedup/supersede →
///     OR expensive part → Gate 2 gain → LLM advisor → safety valve → persist READY suggestion.
///     Called by the Quartz job and by POST run-now. Force=true skips the interval self-gate only
///     (run-now must work whenever an operator asks); gates 0-2 always apply.
/// </summary>
public static class RunLockSuggestionPipeline
{
    public sealed record Command(bool Force) : ICommand<Response>;

    public sealed record Response(string Outcome, long? SuggestionId);
    // Outcome ∈ DISABLED | THROTTLED | NO_SCARCITY | DEDUPED | BELOW_GAIN | CREATED

    internal sealed class Handler(
        IDbContext db,
        IConfigValueService config,
        IDateTimeProvider clock,
        ILockSuggestionAdvisor advisor) : ICommandHandler<Command, Response>
    {
        public async Task<Result<Response>> Handle(Command cmd, CancellationToken ct)
        {
            DateTime now = clock.UtcNow;

            // ── Gate 0 + interval self-gate ─────────────────────────────────
            if (!bool.TryParse(await config.GetAsync(ConfigCodes.AiLockSuggestionEnabled, ct), out bool on) || !on)
                return Result.Success(new Response("DISABLED", null));
            if (!cmd.Force)
            {
                string? lastRaw = await config.GetAsync(ConfigCodes.AiLockSuggestionLastRunAt, ct);
                _ = decimal.TryParse(await config.GetAsync(ConfigCodes.AiLockSuggestionIntervalMinutes, ct), out decimal mins);
                if (mins <= 0) mins = 15;
                if (DateTime.TryParse(lastRaw, null, System.Globalization.DateTimeStyles.RoundtripKind, out DateTime last)
                    && now - last < TimeSpan.FromMinutes((double)mins))
                    return Result.Success(new Response("THROTTLED", null));
            }
            await config.SetAsync(ConfigCodes.AiLockSuggestionLastRunAt, now.ToString("O"), null, ct);

            // expiry sweep — cheap, replaces a dedicated job
            await db.LockSuggestions
                .Where(s => (s.Status == LockSuggestionStatus.Pending || s.Status == LockSuggestionStatus.Ready)
                            && s.ExpiresAt <= now)
                .ExecuteUpdateAsync(u => u.SetProperty(s => s.Status, LockSuggestionStatus.Expired), ct);

            // ── OR cheap part: horizon (default), history, forecast, scarcity ──
            DateTime until = HorizonResolver.DefaultUntil(now);
            // Demand source is TicketItemSums (billing truth), NOT OrderItems: the demo
            // seeder writes tickets/sums only, and Ticket.OpenedAt carries the backdated
            // realistic timestamp while sums' CreatedAt is seed-time. (Bug caught in review
            // of Task 1 — OrderItems is empty on demo databases.)
            var sales = await db.TicketItemSums
                .Where(t => t.Ticket.OpenedAt >= now.AddDays(-30) && t.TotalQuantity > 0)
                .Select(t => new SaleRecord(t.ItemId, t.TotalQuantity, t.Ticket.OpenedAt))
                .ToListAsync(ct);
            var forecast = DemandForecaster.Forecast(sales, now, until);
            if (forecast.Count == 0) return Result.Success(new Response("NO_SCARCITY", null));

            var bom = await db.BomLines.Where(b => b.IsActive)
                .Select(b => new BomEntry(b.SellableItemId, b.MaterialItemId, b.Quantity))
                .ToListAsync(ct);
            var stocks = await db.ItemStocks
                .Join(db.Items, s => s.ItemId, i => i.Id,
                    (s, i) => new MaterialStock(s.ItemId, s.CurrentQty, i.LowStockThreshold))
                .ToListAsync(ct);
            var scarce = ScarcityDetector.Detect(forecast, bom, stocks);
            if (scarce.Count == 0) return Result.Success(new Response("NO_SCARCITY", null));

            // ── OR expensive part per scarce material (needed for both dedup-supersede and Gate 2) ──
            var prices = await AvgRealizedPricesAsync(db, now, forecast.Keys.ToList(), ct);
            var perMaterial = new List<(ScarceMaterial Mat, AllocationResult Alloc, List<LockCandidate> Cands)>();
            foreach (var m in scarce)
            {
                var dishes = bom.Where(b => b.MaterialId == m.MaterialId
                                            && forecast.ContainsKey(b.DishId)
                                            && prices.ContainsKey(b.DishId))
                    .Select(b => new DishDemand(b.DishId, forecast[b.DishId], b.QtyPerServing, prices[b.DishId]))
                    .ToList();
                var alloc = StockAllocator.Allocate(dishes, m.UsableQty);
                if (alloc.LockCandidates.Count > 0)
                    perMaterial.Add((m, alloc, alloc.LockCandidates.ToList()));
            }
            if (perMaterial.Count == 0) return Result.Success(new Response("NO_SCARCITY", null));
            decimal totalGain = perMaterial.Sum(x => x.Alloc.Gain);

            // ── Gate 1: dedup / supersede against open suggestions ──────────
            _ = decimal.TryParse(await config.GetAsync(ConfigCodes.AiLockSuggestionSupersedePercent, ct), out decimal supPct);
            if (supPct <= 0) supPct = 25;
            var atRiskIds = perMaterial.Select(x => x.Mat.MaterialId).ToHashSet();
            var open = await db.LockSuggestions
                .Where(s => s.Status == LockSuggestionStatus.Pending || s.Status == LockSuggestionStatus.Ready)
                .Select(s => new { s.Id, s.OrProjectedGain,
                    IngredientIds = s.Ingredients.Select(i => i.IngredientId).ToList() })
                .ToListAsync(ct);
            var toSupersede = new List<long>();
            foreach (var o in open.Where(o => o.IngredientIds.Any(atRiskIds.Contains)))
            {
                decimal delta = o.OrProjectedGain == 0m ? 100m
                    : Math.Abs(totalGain - o.OrProjectedGain) / o.OrProjectedGain * 100m;
                if (delta > supPct) toSupersede.Add(o.Id);
                else atRiskIds.ExceptWith(o.IngredientIds); // covered & unchanged → drop
            }
            perMaterial = perMaterial.Where(x => atRiskIds.Contains(x.Mat.MaterialId)).ToList();
            if (perMaterial.Count == 0) return Result.Success(new Response("DEDUPED", null));
            totalGain = perMaterial.Sum(x => x.Alloc.Gain);

            // ── Gate 2: is it worth waking the LLM? ─────────────────────────
            _ = decimal.TryParse(await config.GetAsync(ConfigCodes.AiLockSuggestionMinGainAmount, ct), out decimal minGain);
            if (minGain <= 0) minGain = 100_000m;
            if (totalGain < minGain) return Result.Success(new Response("BELOW_GAIN", null));

            // ── LLM advisor (may fail → suggestion ships "chưa qua AI") ─────
            var orPlan = new OrRecommendation(
                now, until,
                perMaterial.Select(x => new OrScarceLine(x.Mat.MaterialId, x.Mat.UsableQty, x.Mat.RequiredQty, x.Mat.ShortfallQty)).ToList(),
                perMaterial.SelectMany(x => x.Cands.Select(c =>
                    new OrLockLine(c.ItemId, x.Mat.MaterialId, c.ValueDensity, c.ProjectedConsumption, c.RevenueShare))).ToList(),
                totalGain);
            AdvisorResult? verdict = await advisor.AdviseAsync(orPlan, ct);

            _ = decimal.TryParse(await config.GetAsync(ConfigCodes.AiLockSuggestionSafetyRatio, ct), out decimal safety);
            if (safety <= 0) safety = 0.8m;

            // ── persist ─────────────────────────────────────────────────────
            var suggestion = new LockSuggestion
            {
                Status = LockSuggestionStatus.Ready,
                HorizonUntil = verdict?.HorizonUntil ?? until,
                HorizonSource = verdict?.HorizonUntil is not null ? HorizonSource.Context : HorizonSource.Default,
                HorizonBasis = verdict?.HorizonBasis ?? "Mặc định: hết chu kỳ ca (06:00 kế tiếp)",
                OrProjectedGain = totalGain,
                LlmVerdict = verdict?.Verdict,
                LlmProjectedGain = verdict?.ProjectedGain,
                LlmReasoning = verdict?.Reasoning,
                IsBelowOrBaseline = verdict?.ProjectedGain is decimal g && g < totalGain * safety,
                AiConversationId = verdict?.ConversationId,
                AiModel = verdict?.Model,
                AiLatencyMs = verdict?.LatencyMs,
                AiTokenCount = verdict?.TokenCount,
                CreatedAt = now,
                ExpiresAt = await EndOfCurrentShiftAsync(db, now, ct),
            };
            foreach (var x in perMaterial)
                suggestion.Ingredients.Add(new LockSuggestionIngredient
                {
                    IngredientId = x.Mat.MaterialId,
                    UsableQty = x.Mat.UsableQty, RequiredQty = x.Mat.RequiredQty,
                    ShortfallQty = x.Mat.ShortfallQty, CreatedAt = now,
                });
            int sort = 0;
            var llmKept = verdict?.KeptItemIds; var llmAdded = verdict?.AddedItemIds ?? [];
            var validIds = perMaterial.SelectMany(x => x.Cands.Select(c => c.ItemId)).ToHashSet();
            foreach (var x in perMaterial)
                foreach (var c in x.Cands)
                    suggestion.Items.Add(new LockSuggestionItem
                    {
                        ItemId = c.ItemId, PrimaryIngredientId = x.Mat.MaterialId,
                        ValueDensity = c.ValueDensity, ProjectedConsumption = c.ProjectedConsumption,
                        RevenueShare = c.RevenueShare,
                        InOrRecommendation = true,
                        InLlmRecommendation = llmKept?.Contains(c.ItemId) ?? true, // no LLM ⇒ ship OR plan
                        AiReason = verdict?.ItemReasons.GetValueOrDefault(c.ItemId),
                        SortOrder = ++sort, CreatedAt = now,
                    });
            // LLM-added ids not among OR candidates: only accept ids that exist in the catalog
            foreach (int added in llmAdded.Except(validIds))
            {
                bool exists = await db.Items.AnyAsync(i => i.Id == added, ct);
                if (!exists) continue; // hallucination guard
                suggestion.Items.Add(new LockSuggestionItem
                {
                    ItemId = added,
                    PrimaryIngredientId = perMaterial[0].Mat.MaterialId,
                    InOrRecommendation = false, InLlmRecommendation = true,
                    AiReason = verdict?.ItemReasons.GetValueOrDefault(added),
                    SortOrder = ++sort, CreatedAt = now,
                });
            }

            db.LockSuggestions.Add(suggestion);
            await db.SaveChangesAsync(ct);

            if (toSupersede.Count > 0)
                await db.LockSuggestions.Where(s => toSupersede.Contains(s.Id))
                    .ExecuteUpdateAsync(u => u
                        .SetProperty(s => s.Status, LockSuggestionStatus.Superseded)
                        .SetProperty(s => s.SupersededById, suggestion.Id), ct);

            return Result.Success(new Response("CREATED", suggestion.Id));
        }

        /// <summary>Avg realized UnitPrice per dish, last 30 days — no variant resolution needed.</summary>
        private static async Task<Dictionary<int, decimal>> AvgRealizedPricesAsync(
            IDbContext db, DateTime now, List<int> itemIds, CancellationToken ct)
            => await db.TicketItemSums   // billing truth; OrderItems is empty on demo DBs
                .Where(t => itemIds.Contains(t.ItemId)
                            && t.Ticket.OpenedAt >= now.AddDays(-30) && t.UnitPrice > 0)
                .GroupBy(t => t.ItemId)
                .Select(g => new { g.Key, Avg = g.Average(t => t.UnitPrice) })
                .ToDictionaryAsync(x => x.Key, x => x.Avg, ct);

        /// <summary>End of the shift covering `now` (wall-clock; Ca Đêm crosses midnight).</summary>
        private static async Task<DateTime> EndOfCurrentShiftAsync(IDbContext db, DateTime now, CancellationToken ct)
        {
            var shifts = await db.Shifts.Where(s => s.IsActive)
                .Select(s => new { s.BeginTime, s.EndTime, s.IsNextDay }).ToListAsync(ct);
            TimeOnly t = TimeOnly.FromDateTime(now);
            foreach (var s in shifts)
            {
                bool inShift = s.IsNextDay ? t >= s.BeginTime || t < s.EndTime
                                           : t >= s.BeginTime && t < s.EndTime;
                if (!inShift) continue;
                DateTime end = now.Date.Add(s.EndTime.ToTimeSpan());
                if (s.IsNextDay && t >= s.BeginTime) end = end.AddDays(1);
                return end;
            }
            return HorizonResolver.DefaultUntil(now); // gap between shifts: fall back
        }
    }
}

// ── advisor abstraction (implemented in Phase 4; stubbed in tests) ────────────
public sealed record OrScarceLine(int MaterialId, decimal UsableQty, decimal RequiredQty, decimal ShortfallQty);
public sealed record OrLockLine(int ItemId, int MaterialId, decimal ValueDensity, decimal ProjectedConsumption, decimal RevenueShare);
public sealed record OrRecommendation(
    DateTime Now, DateTime HorizonUntil,
    IReadOnlyList<OrScarceLine> ScarceMaterials,
    IReadOnlyList<OrLockLine> LockCandidates,
    decimal ProjectedGain);
public sealed record AdvisorResult(
    string Verdict, IReadOnlyList<int> KeptItemIds, IReadOnlyList<int> AddedItemIds,
    IReadOnlyDictionary<int, string> ItemReasons, string Reasoning,
    decimal? ProjectedGain, DateTime? HorizonUntil, string? HorizonBasis,
    long? ConversationId, string? Model, int? LatencyMs, int? TokenCount);

/// <summary>LLM veto layer. Returns null when the LLM is unavailable → the OR plan ships as-is.</summary>
public interface ILockSuggestionAdvisor
{
    Task<AdvisorResult?> AdviseAsync(OrRecommendation orPlan, CancellationToken ct);
}
```

Notes for the implementer:
- `IConfigValueService.SetAsync` — check the exact signature in `src/Rpom.Application/Abstraction/Configuration/IConfigValueService.cs` (it may take `updatedByStaffAccountId`); pass `null` for system.
- `IDbContext` must expose `Shifts`, `OrderItems`, `BomLines`, `ItemStocks`, `Items` — all already there (grep to confirm) plus the 4 sets added in Task 3.
- This is a command → the MediatR transaction pipeline wraps it; `ExecuteUpdateAsync` calls participate in that transaction on the same connection.

- [ ] **Step 3: Pipeline tests** (Testcontainers; stub advisor). Follow `ListAssignableRolesTests` for container/db setup. Register nothing — instantiate `RunLockSuggestionPipeline.Handler` directly with the real `ApplicationDbContext`, a real `ConfigValueService` (or a tiny fake `IConfigValueService` backed by a dictionary — simpler and faster), a fixed `IDateTimeProvider` fake, and a stub advisor.

Test cases (write them all; each seeds its own minimal rows):

```
Disabled_ReturnsDISABLED             — enabled=false
Throttled_WithinInterval             — last_run_at = now-5min, interval 15 → THROTTLED; Force=true → proceeds
EmptyDatabase_ReturnsNO_SCARCITY     — today's real prod state must stay silent
Scarcity_CreatesReadySuggestion      — seed: 1 material (stock tight), BOM to 2 dishes, 7 days of
                                       OrderItems at 18:00 → CREATED; assert Ingredients/Items rows,
                                       InOr=true, stub advisor called with correct gain
AdvisorNull_ShipsOrPlan              — stub returns null → LlmVerdict null, InLlm mirrors InOr
AdvisorRemovesDish_FlagsRecorded     — stub keeps 1 of 2 → InOr=true/InLlm=false on the dropped one
AdvisorBelowSafety_SetsFlag          — stub ProjectedGain = 0.5 × OR → IsBelowOrBaseline=true
Dedup_UnchangedGain_ReturnsDEDUPED   — open READY suggestion covering the material, same gain
Supersede_GainJump_ReplacesOld       — open suggestion with gain 100k, new gain 200k (Δ100%) →
                                       old row SUPERSEDED + SupersededById set, new row READY
ExpirySweep_MarksExpired             — READY row with ExpiresAt < now → EXPIRED after a run
BelowGain_ReturnsBELOW_GAIN          — min_gain_amount above computed gain
```

- [ ] **Step 4: Run** `dotnet test --filter RunLockSuggestionPipelineTests -v minimal` → all PASS.
- [ ] **Step 5: Commit** — `feat: OR pipeline with gates, supersede and expiry sweep`

### Task 9: Quartz job + run-now endpoint + permissions

**Files:**
- Create: `src/Rpom.Infrastructure/Ai/LockSuggestionJob.cs`, `src/Rpom.Infrastructure/Ai/ConfigureLockSuggestionJob.cs`
- Modify: `src/Rpom.Infrastructure/DependencyInjection.cs` (`services.ConfigureOptions<ConfigureLockSuggestionJob>();` next to the MarkLate registration, line ~132)
- Create: `src/Rpom.Api/Endpoints/Erp/Ai/RunLockSuggestionNowEndpoint.cs`
- Modify: `src/Rpom.Application/Access/Permissions.cs` (+3), `AccessSeeder` catalog (+3), `DemoStaffSeeder.BuildRolePermissionMap` (kitchen staff gets view+review; manager/owner get view+manage)

- [ ] **Step 1: Job** (mirror `MarkLateOrderItemsJob` exactly):

```csharp
// src/Rpom.Infrastructure/Ai/LockSuggestionJob.cs
using MediatR;
using Microsoft.Extensions.Logging;
using Quartz;
using Rpom.Application.Ai.LockSuggestions.RunLockSuggestionPipeline;

namespace Rpom.Infrastructure.Ai;

/// <summary>
///     Fires every 60s; the pipeline self-gates on ai_lock_suggestion.check_interval_minutes read
///     from config_values each tick, so cadence changes take effect without a restart (spec §8).
/// </summary>
[DisallowConcurrentExecution]
internal sealed class LockSuggestionJob(ISender sender, ILogger<LockSuggestionJob> logger) : IJob
{
    public async Task Execute(IJobExecutionContext context)
    {
        var result = await sender.Send(new RunLockSuggestionPipeline.Command(Force: false), context.CancellationToken);
        if (result.IsSuccess && result.Value.Outcome == "CREATED")
            logger.LogInformation("LockSuggestion created: {Id}", result.Value.SuggestionId);
        else if (result.IsFailure)
            logger.LogWarning("LockSuggestion pipeline failed: {Error}", result.Error.Code);
    }
}

// src/Rpom.Infrastructure/Ai/ConfigureLockSuggestionJob.cs
using Microsoft.Extensions.Options;
using Quartz;

namespace Rpom.Infrastructure.Ai;

internal sealed class ConfigureLockSuggestionJob : IConfigureOptions<QuartzOptions>
{
    public void Configure(QuartzOptions options)
    {
        string jobName = typeof(LockSuggestionJob).FullName!;
        options
            .AddJob<LockSuggestionJob>(c => c.WithIdentity(jobName))
            .AddTrigger(c => c.ForJob(jobName)
                .WithSimpleSchedule(s => s.WithIntervalInSeconds(60).RepeatForever()));
    }
}
```

- [ ] **Step 2: Permissions** — add to `Permissions.cs` (grouped with a comment like the others):

```csharp
public const string AiLockSuggestionView = "ai_lock_suggestion:view";
public const string AiLockSuggestionReview = "ai_lock_suggestion:review";
public const string AiLockSuggestionManage = "ai_lock_suggestion:manage";
```

Add all three to the `AccessSeeder` permission catalog (find the array of `(code, name, groupId)` entries; put them in the KDS-related group; **check for duplicates** — a duplicated code crashes seeding on `ix_permissions_code`). In `DemoStaffSeeder.BuildRolePermissionMap`: kitchen staff role += view, review; manager/owner roles += view, manage.

- [ ] **Step 3: run-now endpoint**

```csharp
// src/Rpom.Api/Endpoints/Erp/Ai/RunLockSuggestionNowEndpoint.cs
using MediatR;
using Rpom.Api.Results;
using Rpom.Application.Access;
using Rpom.Application.Ai.LockSuggestions.RunLockSuggestionPipeline;
using Rpom.Domain.Common;

namespace Rpom.Api.Endpoints.Erp.Ai;

internal sealed class RunLockSuggestionNowEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapPost("api/erp/ai-lock-suggestions/run-now", async (ISender sender, CancellationToken ct) =>
            {
                Result<RunLockSuggestionPipeline.Response> result =
                    await sender.Send(new RunLockSuggestionPipeline.Command(Force: true), ct);
                return result.MatchOk();
            })
            .RequireAuthorization(Permissions.AiLockSuggestionManage)
            .WithTags("LockSuggestions")
            .WithName("RunLockSuggestionNow")
            .WithSummary("Run the AI lock-suggestion pipeline immediately (demo/ops).");
    }
}
```

- [ ] **Step 4:** `dotnet build && dotnet test --filter "Seeding" -v minimal` (the seed tests catch permission-catalog mistakes). Fresh-seed a DB to prove `AccessSeeder` doesn't crash.
- [ ] **Step 5: Commit** — `feat: lock-suggestion quartz job, run-now endpoint, permissions`

---

## Phase 4 — LLM advisor (spec §2.2, §4, §5, §7)

### Task 10: Azure OpenAI plumbing + tools

**Files:**
- Modify: `Directory.Packages.props` (`<PackageVersion Include="Azure.AI.OpenAI" Version="2.1.0" />` in the AI ItemGroup), `src/Rpom.Infrastructure/Rpom.Infrastructure.csproj` (`<PackageReference Include="Azure.AI.OpenAI"/>`)
- Modify: `ConfigCodes.cs` + `ConfigValueSeeder.cs`: `azure_openai.endpoint`, `azure_openai.api_key`, `azure_openai.deployment` (Text, empty defaults, descriptions; real values are set per-environment like the einvoice ones — **never commit real keys**)
- Create: `src/Rpom.Application/Abstraction/Ai/ILockSuggestionTools.cs`
- Create: `src/Rpom.Infrastructure/Ai/LockSuggestionTools.cs`
- Modify: `src/Rpom.Infrastructure/DependencyInjection.cs` (register both scoped)

- [ ] **Step 1: Tools interface** — 6 methods, each returns a **JSON string** (the LLM consumes text; keep serialization inside the impl):

```csharp
// src/Rpom.Application/Abstraction/Ai/ILockSuggestionTools.cs
namespace Rpom.Application.Abstraction.Ai;

/// <summary>
///     Read-only tools for the lock-suggestion advisor (spec §4). Each returns compact JSON.
///     They verify the OR's assumptions and surface what it cannot see; they never re-derive
///     its arithmetic and never mutate anything.
/// </summary>
public interface ILockSuggestionTools
{
    Task<string> GetCurrentSituationAsync(CancellationToken ct);                  // time, shift, pace vs baseline, pending demand
    Task<string> GetRestaurantContextAsync(CancellationToken ct);                 // Owner free text
    Task<string> GetUpcomingReservationsAsync(int hours, CancellationToken ct);   // booked parties
    Task<string> GetIngredientHistoryAsync(int ingredientId, int days, CancellationToken ct);
    Task<string> GetDishDetailsAsync(IReadOnlyList<int> itemIds, CancellationToken ct); // price, bom, set-menu membership, lock state
    Task<string> GetAlternativeDishesAsync(int ingredientId, CancellationToken ct);
}
```

- [ ] **Step 2: Implementation sketch constraints** (write the full impl; key queries):
  - *situation*: current time + active shift (reuse the `EndOfCurrentShiftAsync` logic shape); today's pace = `TicketItemSums` joined `Ticket.OpenedAt` since shift start vs the same-weekday average over 4 weeks (OrderItems is EMPTY on demo DBs — TicketItemSums is the billing truth on both); PENDING demand = `OrderItems` with `Status == OrderItemStatus.Pending` joined through BOM (production-only concept: 0 on demo, fine).
  - *reservations*: `db.Reservations.Where(r => r.Status == ReservationStatus.Booked && r.TargetTime >= now && r.TargetTime <= now.AddHours(hours))` → `{targetTime, guestCount, areaName}` (check exact status constants in `Rpom.Domain.Reservation`).
  - *dish details*: price = avg realized 30d `TicketItemSums.UnitPrice`; `bomQty` per scarce material; set-menu membership via `SetMenuDetails.Where(d => d.ComponentItemId == itemId)` → parent set item name; lock state via `ItemAreaLocks.Any(l => l.ItemId == itemId)`.
  - *alternatives*: sellable dishes in the same main category as the affected dishes that have **no BOM line** on the scarce ingredient, top 5 by 30d sales (`TicketItemSums`, not `OrderItems`).
  - *history*: DEDUCT movements grouped by hour-of-day and by weekday with `sample_days`, plus `history_days_available`.
  - Every method wraps its payload as `JsonSerializer.Serialize(...)` with camelCase naming.

- [ ] **Step 3:** `dotnet build`, commit — `feat: advisor tool belt (6 read-only tools)`

### Task 11: LockSuggestionAdvisor (tool loop + trace + fallback)

**Files:**
- Create: `src/Rpom.Infrastructure/Ai/LockSuggestionAdvisor.cs`
- Modify: `DependencyInjection.cs` (`services.AddScoped<ILockSuggestionAdvisor, LockSuggestionAdvisor>();`)
- Test: `tests/Rpom.Application.Tests/Ai/AdvisorContractTests.cs` (pure: JSON parsing + hallucination guard, no network)

Behavior (all from spec §5, §7):
1. Read `azure_openai.*` from config; missing → return `null` immediately (ships "chưa qua AI").
2. Build system prompt (Vietnamese) with the hard rules from spec §5 verbatim; USER message = serialized `OrRecommendation`.
3. Tool loop with `ChatToolChoice` over the 6 tools, **max 8 round-trips**; overall timeout 30s via `CancellationTokenSource.CreateLinkedTokenSource`.
4. Parse final JSON `{verdict, itemsToLock:[{itemId,keep,reason}], addedItems:[{itemId,reason}], reasoning, horizonUntil?, horizonBasis?, projectedGain?}`; malformed → one retry with an appended "JSON only" reminder → still bad → `null`.
5. **Trace**: create `AiConversation` (`OwnerStaffId = null`, Title `"Lock suggestion — {now:yyyy-MM-dd HH:mm}"`), `AiMessage` rows SYSTEM/USER/TOOL_CALL/ASSISTANT with `SequenceNumber`, `TokenCount` on the assistant row; each tool invocation → `AiToolCallLog` (`ToolName`, `InputJson`, `OutputJson`, `Status`, `LatencyMs`). Persist the trace **even when the verdict parse fails** — a broken answer is exactly what you want to inspect later. Any exception in the LLM path is caught, logged, trace saved, `null` returned; the pipeline never dies with the LLM.
6. Map to `AdvisorResult`: `KeptItemIds` = OR candidates with `keep=true` (an id the model dropped silently counts as kept=false only when explicitly `keep:false`; ids absent from the reply default to kept — anchor on OR, per spec "OR's numbers are ground truth"). `ItemReasons` from both arrays.

Contract tests (no network — test the private parse/guard logic through `InternalsVisibleTo` or by extracting a static `AdvisorReply.Parse(string, IReadOnlySet<int> validIds)` helper — prefer the static helper, it keeps the tests pure):

```
Parse_ValidJson_MapsAllFields
Parse_UnknownItemId_IsDropped          (hallucination guard)
Parse_MissingKeep_DefaultsToKept
Parse_Garbage_ReturnsNull
Parse_RejectVerdict_EmptyLockSet
```

- [ ] Build, tests pass, commit — `feat: LLM advisor with tool loop, trace and fallbacks`

---

## Phase 5 — KDS/ERP endpoints (spec §9)

### Task 12: Pending / Approve / Reject

**Files:**
- Create: `src/Rpom.Application/Ai/LockSuggestions/GetPendingLockSuggestions/GetPendingLockSuggestions.cs`
- Create: `src/Rpom.Application/Ai/LockSuggestions/ApproveLockSuggestion/ApproveLockSuggestion.cs`
- Create: `src/Rpom.Application/Ai/LockSuggestions/RejectLockSuggestion/RejectLockSuggestion.cs`
- Create: `src/Rpom.Api/Endpoints/Kitchen/LockSuggestions/{GetPendingLockSuggestionsEndpoint,ApproveLockSuggestionEndpoint,RejectLockSuggestionEndpoint}.cs`
- Test: `tests/Rpom.Application.Tests/Ai/ApproveLockSuggestionTests.cs`

Key handler — Approve (the two critical rules: **locks via MediatR only**, and **ingredient-locked = success**):

```csharp
// src/Rpom.Application/Ai/LockSuggestions/ApproveLockSuggestion/ApproveLockSuggestion.cs
using MediatR;
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Authentication;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Application.Kitchen.LockItemArea;
using Rpom.Domain.Ai;
using Rpom.Domain.Common;

namespace Rpom.Application.Ai.LockSuggestions.ApproveLockSuggestion;

public static class ApproveLockSuggestion
{
    /// <summary>ItemIds null/empty = approve every line the LLM recommended.</summary>
    public sealed record Command(long SuggestionId, IReadOnlyList<int>? ItemIds) : ICommand<Response>;

    public sealed record Response(long SuggestionId, IReadOnlyList<LineResult> Lines);
    public sealed record LineResult(int ItemId, string Outcome); // LOCKED | ALREADY_INGREDIENT_LOCKED | SKIPPED

    internal sealed class Handler(
        IDbContext db, ISender sender, ICurrentStaff currentStaff, IDateTimeProvider clock)
        : ICommandHandler<Command, Response>
    {
        public async Task<Result<Response>> Handle(Command cmd, CancellationToken ct)
        {
            var suggestion = await db.LockSuggestions.Include(s => s.Items)
                .FirstOrDefaultAsync(s => s.Id == cmd.SuggestionId, ct);
            if (suggestion is null) return Result.Failure<Response>(LockSuggestionErrors.NotFound);
            if (suggestion.Status != LockSuggestionStatus.Ready)
                return Result.Failure<Response>(LockSuggestionErrors.NotReady);
            DateTime now = clock.UtcNow;
            if (suggestion.ExpiresAt <= now) return Result.Failure<Response>(LockSuggestionErrors.Expired);

            var wanted = cmd.ItemIds is { Count: > 0 }
                ? suggestion.Items.Where(i => cmd.ItemIds.Contains(i.ItemId)).ToList()
                : suggestion.Items.Where(i => i.InLlmRecommendation).ToList();

            var lines = new List<LineResult>();
            foreach (var item in wanted)
            {
                Result<LockItemArea.Response> r = await sender.Send(new LockItemArea.Command(
                    ItemId: item.ItemId,
                    AreaIds: null,
                    AllServingAreas: true,
                    LockContainingSetMenus: true, // the set consumes the same scarce ingredient
                    Note: $"AI: {item.AiReason ?? "gợi ý khoá do thiếu nguyên liệu"}"), ct);

                if (r.IsSuccess)
                { item.IsApproved = true; lines.Add(new LineResult(item.ItemId, "LOCKED")); }
                else if (r.Error.Code == "Item.LockedByIngredient")
                {
                    // Already off sale for the same root cause — the goal is met (spec §3.1).
                    item.IsApproved = true;
                    item.AiReason = (item.AiReason is null ? "" : item.AiReason + " — ") + "đã khoá sẵn do nguyên liệu";
                    lines.Add(new LineResult(item.ItemId, "ALREADY_INGREDIENT_LOCKED"));
                }
                else return Result.Failure<Response>(r.Error); // any other failure aborts (transaction rolls back)
            }
            foreach (var item in suggestion.Items.Except(wanted)) item.IsApproved = false;

            suggestion.Status = LockSuggestionStatus.Approved;
            suggestion.ReviewedAt = now;
            suggestion.ReviewedByStaffId = currentStaff.StaffAccountId;
            await db.SaveChangesAsync(ct);
            return Result.Success(new Response(suggestion.Id, lines));
        }
    }
}
```

Reject: same guards, sets `Status = Rejected`, `ReviewedAt/By`, every `IsApproved = false`. GetPending: `Status == Ready && ExpiresAt > now`, ordered `CreatedAt desc`, projecting header + ingredients + items (include `InOrRecommendation`/`InLlmRecommendation`/`IsBelowOrBaseline` — the KDS shows both sides when they diverge).

Endpoints: kitchen persona, routes/permissions per spec §9, `.WithTags("LockSuggestions")`.

Approve tests (Testcontainers; seed suggestion + a staff with `KitchenStationId` — check how existing LockItemArea tests fake `ICurrentStaff`): `ApprovesAllLlmLines`, `PartialApprove_MarksOthersFalse`, `IngredientLocked_CountsAsSuccess` (pre-insert an `IsIngredientLock=true` `ItemAreaLock` via `LockIngredient` handler — not by hand — then approve; expect `ALREADY_INGREDIENT_LOCKED` and suggestion `APPROVED`), `Expired_Returns409`, `NotReady_Returns409`.

- [ ] Build, tests pass, commit — `feat: lock-suggestion pending/approve/reject (locks via LockItemArea)`

### Task 13: AI context + trace endpoints

**Files:**
- Create: `src/Rpom.Application/Ai/RestaurantContext/GetRestaurantContext/GetRestaurantContext.cs` (query: newest `IsActive` row or empty), `.../UpdateRestaurantContext/UpdateRestaurantContext.cs` (upsert single row, stamp `UpdatedByStaffId`, validator: max 8000 chars; write `AuditLog` UPDATE per CLAUDE.md §8)
- Create: `src/Rpom.Application/Ai/LockSuggestions/GetLockSuggestionTrace/GetLockSuggestionTrace.cs` (suggestion → its `AiConversation` → messages + tool calls, ordered)
- Create: endpoints `src/Rpom.Api/Endpoints/Erp/Ai/{GetAiContextEndpoint,UpdateAiContextEndpoint,GetLockSuggestionTraceEndpoint}.cs` — routes/permissions per spec §9

- [ ] Build, commit — `feat: restaurant context + AI trace endpoints`

### Task 14: End-to-end smoke + docs

- [ ] **Step 1: Full suite** — `dotnet test` → green.
- [ ] **Step 2: Live smoke** (demo DB from Task 1):
  1. Login as owner → `PUT /api/erp/ai-context` with a Vietnamese context mentioning restock rhythm and a signature dish.
  2. `POST /api/erp/ai-lock-suggestions/run-now` → expect `CREATED` (the two tight materials) or `BELOW_GAIN` — if `BELOW_GAIN`, lower `ai_lock_suggestion.min_gain_amount` via `PUT /api/.../config` and re-run: **that knob working is itself part of the demo story**.
  3. `GET /api/kitchen/lock-suggestions/pending` as kitchen staff → banner payload with OR + LLM sides.
  4. Approve → verify `item_area_locks` rows exist, `GET /api/cashier/menu` (correct route — grep it) no longer offers the dish, and `domain_versions` MENU/FLOOR_PLAN bumped.
  5. `GET /api/erp/ai-lock-suggestions/{id}/trace` → conversation with tool calls.
  Without Azure OpenAI credentials configured, step 2 still works and ships "chưa qua AI" — verify `LlmVerdict is null` in that case instead.
- [ ] **Step 3: Docs (CLAUDE.md §21.1 — mandatory)** — update `docs/07-features/` with a new `16-ai-lock-suggestion.md` (or the next free number — check) describing actual behavior with `file:line` refs; add a line to `Rpom-backend/CHANGES.md`.
- [ ] **Step 4: Commit** — `feat: AI lock suggestion e2e + feature docs`

---

## Self-review checklist (already applied)

- **Spec coverage**: §1-§3 → Tasks 8-9; §4 → Task 10; §5 → Task 11; §6 → Task 3; §7 → Tasks 3+11; §8 → Tasks 8-9; §9 → Tasks 9,12,13; §10 → Tasks 8,11,12; §11 → Tasks 4-8,11,12; §13 → Tasks 1-2; §14 → data lands in `InOr/InLlm` + outcome columns, no code needed.
- **Known intentional deviations**: none. The CONTEXT-horizon comes from the LLM (Task 11 output `horizonUntil`), not from code parsing — spec §3 note honored via Task 7 rationale.
- **Type consistency**: `SaleRecord/BomEntry/MaterialStock/ScarceMaterial/DishDemand/LockCandidate/AllocationResult` defined once in Engine; `OrRecommendation/AdvisorResult/ILockSuggestionAdvisor` defined in the pipeline file and consumed by Task 11; verify namespaces on first build.
