# KDS Cook-Suggestion (ATC) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Thêm dải "Gợi ý nấu tiếp" cho KDS — xếp hạng món PENDING của trạm bằng chỉ số ATC tính từ cook-time lịch sử, dạng advisory, không đụng board/sort cũ.

**Architecture:** Backend read-only: một pure scorer (ATC math) + một estimator (`p` = median lịch sử, cached) + một query `GetCookSuggestions` + endpoint. Frontend: một component strip tự fetch, bấm chip → mở card order. Additive hoàn toàn (zero-break).

**Tech Stack:** .NET 10 (ASP.NET Core, EF Core, MediatR, xUnit + FluentAssertions + NSubstitute + Testcontainers Postgres) cho BE; React 19 + TS + Vite + vitest cho FE.

**Spec nguồn:** `docs/06-design-history/specs/2026-07-20-kds-atc-cook-suggestion-spec.md`. Đọc Phần I để hiểu thuật toán, Phần II cho chi tiết field.

**Thứ tự bắt buộc:** Part A (Backend) xong + endpoint chạy được → mới làm Part B (Frontend, phụ thuộc endpoint).

---

## File Structure

**Backend (`Rpom-backend/`):**
- Create `src/Rpom.Application/Kitchen/CookSuggestions/CookSuggestionScorer.cs` — pure ATC math + records `CookCandidate`, `ScoredCandidate`.
- Create `src/Rpom.Application/Kitchen/CookSuggestions/CookTimeEstimation.cs` — pure median + fallback resolver.
- Create `src/Rpom.Application/Abstraction/Kitchen/ICookTimeEstimator.cs` — estimator interface.
- Create `src/Rpom.Application/Kitchen/CookSuggestions/GetCookSuggestions.cs` — query handler.
- Create `src/Rpom.Infrastructure/Kitchen/CookTimeEstimator.cs` — estimator impl (query + cache).
- Create `src/Rpom.Api/Endpoints/Kitchen/GetCookSuggestionsEndpoint.cs` — endpoint.
- Modify `src/Rpom.Application/Configuration/ConfigCodes.cs` — add 10 config codes.
- Modify `src/Rpom.Infrastructure/Database/Seeding/ConfigValueSeeder.cs` — seed 10 defaults.
- Modify `src/Rpom.Infrastructure/DependencyInjection.cs` — register estimator.
- Tests: `tests/Rpom.Application.Tests/Kitchen/{CookSuggestionScorerTests,CookTimeEstimationTests,GetCookSuggestionsTests}.cs`.

**Frontend (`Operations-Management-System-FE/`):**
- Create `src/pages/KitchenPage/cookSuggestion.ts` — pure reason→label helper.
- Create `src/pages/KitchenPage/cookSuggestion.test.ts` — vitest.
- Create `src/pages/KitchenPage/CookSuggestionStrip.tsx` — strip component.
- Modify `src/services/kitchenService.ts` — `getCookSuggestions()` + types.
- Modify `src/pages/KitchenPage/KdsBoard.tsx` — render strip + expand-by-orderId.

---

# PART A — BACKEND

## Task 1: ATC pure scorer

**Files:**
- Create: `src/Rpom.Application/Kitchen/CookSuggestions/CookSuggestionScorer.cs`
- Test: `tests/Rpom.Application.Tests/Kitchen/CookSuggestionScorerTests.cs`

- [ ] **Step 1: Write the failing test**

```csharp
using FluentAssertions;
using Rpom.Application.Kitchen.CookSuggestions;

namespace Rpom.Application.Tests.Kitchen;

public sealed class CookSuggestionScorerTests
{
    private static readonly DateTime Now = new(2026, 7, 20, 12, 30, 0, DateTimeKind.Utc);

    private static CookCandidate C(string name, int minutesAgo, double p, int prep,
        bool rushed = false, bool pinned = false) =>
        new(false, name.GetHashCode(), null, 1, 1, "T1", 1, "B1",
            1, name, 1m, Now.AddMinutes(-minutesAgo), prep, p, rushed, pinned, false);

    [Fact]
    public void Ranks_ByAtcIndex_MatchingWorkedExample()
    {
        // Spec Phần I §7: FIFO → ATC re-order = M3, M5, M2, M4, M1.
        var cands = new[]
        {
            C("M1", 10, 15, 30), C("M2", 8, 8, 12), C("M3", 6, 3, 10),
            C("M4", 4, 6, 15),  C("M5", 2, 2, 8),
        };

        var ranked = CookSuggestionScorer.Rank(cands, Now, k: 1.0, defaultPrepMinutes: 15, topN: 5);

        ranked.Select(r => r.Candidate.ItemName)
            .Should().ContainInOrder("M3", "M5", "M2", "M4", "M1");
    }

    [Fact]
    public void RushedFloatsToTop_OverHigherScore()
    {
        var quick = C("Quick", 1, 2, 20);                 // high score, lots of slack
        var rushed = C("Rushed", 1, 20, 60, rushed: true); // low score but rushed
        var ranked = CookSuggestionScorer.Rank(new[] { quick, rushed }, Now, 1.0, 15, 5);
        ranked[0].Candidate.ItemName.Should().Be("Rushed");
    }

    [Fact]
    public void RespectsTopN()
    {
        var cands = new[] { C("a", 1, 3, 10), C("b", 1, 4, 10), C("c", 1, 5, 10) };
        CookSuggestionScorer.Rank(cands, Now, 1.0, 15, topN: 2).Should().HaveCount(2);
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `dotnet test Rpom-backend --filter FullyQualifiedName~CookSuggestionScorerTests`
Expected: FAIL — compile error, `CookSuggestionScorer` / `CookCandidate` not defined.

- [ ] **Step 3: Write minimal implementation**

```csharp
namespace Rpom.Application.Kitchen.CookSuggestions;

/// <summary>Một món PENDING ứng viên để gợi ý (đã resolve p). Pure input cho scorer.</summary>
public sealed record CookCandidate(
    bool IsSetComponent, long Id, long? ParentOrderItemId, long OrderId,
    long TicketId, string TicketCode, int? TableId, string? TableCode,
    int ItemId, string ItemName, decimal Quantity,
    DateTime SentAt, int? PrepMinutes, double P,
    bool IsRushed, bool IsPinned, bool IsLate);

public sealed record ScoredCandidate(CookCandidate Candidate, double Score, double DueInMinutes, double Slack);

/// <summary>
///     ATC (Apparent Tardiness Cost) ranking — spec Phần I §4. Pure: no DB, no clock.
///     Index = (w/p)·exp(−max(slack,0)/(K·p̄)), w=1 v1 (rush/pin là ordering override, §17).
/// </summary>
public static class CookSuggestionScorer
{
    public static IReadOnlyList<ScoredCandidate> Rank(
        IReadOnlyList<CookCandidate> candidates, DateTime now, double k, int defaultPrepMinutes, int topN)
    {
        if (candidates.Count == 0) return [];

        double pBar = candidates.Average(c => c.P);
        if (pBar < 1.0) pBar = 1.0;
        if (k <= 0) k = 1.0;

        var scored = new List<ScoredCandidate>(candidates.Count);
        foreach (CookCandidate c in candidates)
        {
            double p = c.P < 1.0 ? 1.0 : c.P;
            int prep = c.PrepMinutes ?? defaultPrepMinutes;
            double dueInMin = (c.SentAt.AddMinutes(prep) - now).TotalMinutes;
            double slack = dueInMin - p;
            double urgency = Math.Exp(-Math.Max(slack, 0) / (k * pBar));
            double score = (1.0 / p) * urgency;
            scored.Add(new ScoredCandidate(c, score, dueInMin, slack));
        }

        return scored
            .OrderByDescending(s => s.Candidate.IsRushed)
            .ThenByDescending(s => s.Candidate.IsPinned)
            .ThenByDescending(s => s.Score)
            .ThenBy(s => s.Candidate.SentAt)
            .Take(topN)
            .ToList();
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `dotnet test Rpom-backend --filter FullyQualifiedName~CookSuggestionScorerTests`
Expected: PASS (3 tests).

- [ ] **Step 5: Commit**

```bash
git add src/Rpom.Application/Kitchen/CookSuggestions/CookSuggestionScorer.cs tests/Rpom.Application.Tests/Kitchen/CookSuggestionScorerTests.cs
git commit -m "feat(kds): add ATC cook-suggestion scorer"
```

---

## Task 2: Cook-time estimation resolver (median + fallback)

**Files:**
- Create: `src/Rpom.Application/Kitchen/CookSuggestions/CookTimeEstimation.cs`
- Test: `tests/Rpom.Application.Tests/Kitchen/CookTimeEstimationTests.cs`

- [ ] **Step 1: Write the failing test**

```csharp
using FluentAssertions;
using Rpom.Application.Kitchen.CookSuggestions;

namespace Rpom.Application.Tests.Kitchen;

public sealed class CookTimeEstimationTests
{
    [Fact]
    public void UsesMedian_WhenEnoughSamples() =>
        CookTimeEstimation.Resolve(new double[] { 2, 4, 6, 8, 10 }, prepMinutes: 99, defaultMinutes: 15, minSamples: 5)
            .Should().Be(6);

    [Fact]
    public void MedianOfEvenCount_AveragesMiddleTwo() =>
        CookTimeEstimation.Resolve(new double[] { 2, 4, 6, 8 }, 99, 15, minSamples: 4).Should().Be(5);

    [Fact]
    public void FallsBackToPrep_WhenTooFewSamples() =>
        CookTimeEstimation.Resolve(new double[] { 5 }, prepMinutes: 12, defaultMinutes: 15, minSamples: 5).Should().Be(12);

    [Fact]
    public void FallsBackToDefault_WhenNoPrep() =>
        CookTimeEstimation.Resolve(Array.Empty<double>(), prepMinutes: null, defaultMinutes: 15, minSamples: 5).Should().Be(15);

    [Fact]
    public void ClampsToAtLeastOne() =>
        CookTimeEstimation.Resolve(Array.Empty<double>(), prepMinutes: 0, defaultMinutes: 0, minSamples: 5).Should().Be(1);
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `dotnet test Rpom-backend --filter FullyQualifiedName~CookTimeEstimationTests`
Expected: FAIL — `CookTimeEstimation` not defined.

- [ ] **Step 3: Write minimal implementation**

```csharp
namespace Rpom.Application.Kitchen.CookSuggestions;

/// <summary>
///     Pure resolver cho p (cook-time, phút) — spec Phần II §12. Fallback chain:
///     median(samples) → prepMinutes → defaultMinutes, luôn clamp ≥ 1.
/// </summary>
public static class CookTimeEstimation
{
    public static double Resolve(IReadOnlyList<double> samples, int? prepMinutes, int defaultMinutes, int minSamples)
    {
        double p = samples.Count >= minSamples && samples.Count > 0
            ? Median(samples)
            : prepMinutes ?? defaultMinutes;
        return p < 1.0 ? 1.0 : p;
    }

    private static double Median(IReadOnlyList<double> values)
    {
        var sorted = values.OrderBy(v => v).ToList();
        int n = sorted.Count;
        int mid = n / 2;
        return n % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2.0;
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `dotnet test Rpom-backend --filter FullyQualifiedName~CookTimeEstimationTests`
Expected: PASS (5 tests).

- [ ] **Step 5: Commit**

```bash
git add src/Rpom.Application/Kitchen/CookSuggestions/CookTimeEstimation.cs tests/Rpom.Application.Tests/Kitchen/CookTimeEstimationTests.cs
git commit -m "feat(kds): add cook-time median/fallback resolver"
```

---

## Task 3: Config codes + seeder

**Files:**
- Modify: `src/Rpom.Application/Configuration/ConfigCodes.cs` (Kitchen section, after `KitchenLateThresholdMinutes`)
- Modify: `src/Rpom.Infrastructure/Database/Seeding/ConfigValueSeeder.cs` (Kitchen block in `defaults`)

- [ ] **Step 1: Add the constants** in `ConfigCodes.cs`, immediately after the line `public const string KitchenLateThresholdMinutes = "kitchen.late_threshold_minutes";`

```csharp
    // ---- Kitchen ATC cook-suggestion ----
    public const string KitchenAtcEnabled = "kitchen.atc.enabled";
    public const string KitchenAtcK = "kitchen.atc.k";
    public const string KitchenAtcTopN = "kitchen.atc.top_n";
    public const string KitchenAtcDefaultPrepMinutes = "kitchen.atc.default_prep_minutes";
    public const string KitchenAtcEstimatorMinSamples = "kitchen.atc.estimator.min_samples";
    public const string KitchenAtcEstimatorWindowDays = "kitchen.atc.estimator.window_days";
    public const string KitchenAtcEstimatorOutlierCapMinutes = "kitchen.atc.estimator.outlier_cap_minutes";
    public const string KitchenAtcEstimatorRefreshMinutes = "kitchen.atc.estimator.refresh_minutes";
    public const string KitchenAtcNearDueMinutes = "kitchen.atc.near_due_minutes";
    public const string KitchenAtcQuickMinutes = "kitchen.atc.quick_minutes";
```

- [ ] **Step 2: Add the seed defaults** in `ConfigValueSeeder.cs`, inside the `defaults` array, right after the `KitchenLateThresholdMinutes` tuple (before the `// ----- Customer display + QR -----` comment)

```csharp
            (ConfigCodes.KitchenAtcEnabled, "true", ConfigValueType.Bool, "Bật dải Gợi ý nấu tiếp (ATC) trên KDS"),
            (ConfigCodes.KitchenAtcK, "2.0", ConfigValueType.Number, "ATC lookahead K — nhỏ→thiên EDD, lớn→thiên SPT"),
            (ConfigCodes.KitchenAtcTopN, "5", ConfigValueType.Number, "Số món gợi ý tối đa"),
            (ConfigCodes.KitchenAtcDefaultPrepMinutes, "15", ConfigValueType.Number, "Fallback cuối cho cook-time p (phút)"),
            (ConfigCodes.KitchenAtcEstimatorMinSamples, "5", ConfigValueType.Number, "Số mẫu tối thiểu để dùng median cook-time"),
            (ConfigCodes.KitchenAtcEstimatorWindowDays, "30", ConfigValueType.Number, "Cửa sổ lịch sử tính cook-time (ngày)"),
            (ConfigCodes.KitchenAtcEstimatorOutlierCapMinutes, "240", ConfigValueType.Number, "Bỏ mẫu cook-time vượt ngưỡng (phút)"),
            (ConfigCodes.KitchenAtcEstimatorRefreshMinutes, "10", ConfigValueType.Number, "TTL cache estimator cook-time (phút)"),
            (ConfigCodes.KitchenAtcNearDueMinutes, "5", ConfigValueType.Number, "Ngưỡng slack (phút) gắn badge NEAR_DUE"),
            (ConfigCodes.KitchenAtcQuickMinutes, "4", ConfigValueType.Number, "Ngưỡng p (phút) gắn badge QUICK"),
```

- [ ] **Step 3: Build to verify compile**

Run: `dotnet build Rpom-backend`
Expected: Build succeeded (config values seed at runtime — no EF migration needed).

- [ ] **Step 4: Commit**

```bash
git add src/Rpom.Application/Configuration/ConfigCodes.cs src/Rpom.Infrastructure/Database/Seeding/ConfigValueSeeder.cs
git commit -m "feat(kds): add ATC cook-suggestion config codes + seeds"
```

---

## Task 4: Estimator interface

**Files:**
- Create: `src/Rpom.Application/Abstraction/Kitchen/ICookTimeEstimator.cs`

- [ ] **Step 1: Write the interface** (no test — pure declaration, exercised via Task 5/6)

```csharp
namespace Rpom.Application.Abstraction.Kitchen;

/// <summary>
///     Ước lượng cook-time p (phút) theo ItemId từ lịch sử ReadyAt−StartCookAt (median + fallback).
///     Spec Phần II §12. Batch để tránh N+1; cached bên impl.
/// </summary>
public interface ICookTimeEstimator
{
    Task<IReadOnlyDictionary<int, double>> GetMedianMinutesAsync(
        IReadOnlyCollection<int> itemIds, CancellationToken ct = default);
}
```

- [ ] **Step 2: Build to verify compile**

Run: `dotnet build Rpom-backend`
Expected: Build succeeded.

- [ ] **Step 3: Commit**

```bash
git add src/Rpom.Application/Abstraction/Kitchen/ICookTimeEstimator.cs
git commit -m "feat(kds): add ICookTimeEstimator abstraction"
```

---

## Task 5: Estimator implementation + DI registration

**Files:**
- Create: `src/Rpom.Infrastructure/Kitchen/CookTimeEstimator.cs`
- Modify: `src/Rpom.Infrastructure/DependencyInjection.cs:135` (after `services.AddScoped<IStockAvailabilityService, StockAvailabilityService>();`)
- Test: `tests/Rpom.Application.Tests/Kitchen/GetCookSuggestionsTests.cs` (estimator integration case added in Task 7; here just wire + compile)

- [ ] **Step 1: Write the implementation**

```csharp
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Caching.Memory;
using Rpom.Application.Abstraction.Configuration;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Kitchen;
using Rpom.Application.Configuration;
using Rpom.Application.Kitchen.CookSuggestions;

namespace Rpom.Infrastructure.Kitchen;

/// <summary>
///     Median cook-time (ReadyAt−StartCookAt) theo ItemId, gộp OrderItem + OrderItemDetail,
///     lọc outlier, cache toàn bộ sample map với TTL. Spec Phần II §12.
/// </summary>
internal sealed class CookTimeEstimator(
    IDbContext db, IMemoryCache cache, IConfigValueService config) : ICookTimeEstimator
{
    private const string CacheKey = "kitchen.cook_time_samples";

    public async Task<IReadOnlyDictionary<int, double>> GetMedianMinutesAsync(
        IReadOnlyCollection<int> itemIds, CancellationToken ct = default)
    {
        if (itemIds.Count == 0) return new Dictionary<int, double>();

        int minSamples = await config.GetIntAsync(ConfigCodes.KitchenAtcEstimatorMinSamples, 5, ct);
        int defaultPrep = await config.GetIntAsync(ConfigCodes.KitchenAtcDefaultPrepMinutes, 15, ct);
        int refreshMin = await config.GetIntAsync(ConfigCodes.KitchenAtcEstimatorRefreshMinutes, 10, ct);

        Dictionary<int, List<double>> samplesByItem =
            (await cache.GetOrCreateAsync(CacheKey, async entry =>
            {
                entry.AbsoluteExpirationRelativeToNow = TimeSpan.FromMinutes(refreshMin);
                return await BuildSamplesAsync(ct);
            }))!;

        Dictionary<int, int?> prepById = await db.Items
            .Where(i => itemIds.Contains(i.Id))
            .Select(i => new { i.Id, i.PrepMinutes })
            .ToDictionaryAsync(x => x.Id, x => x.PrepMinutes, ct);

        var result = new Dictionary<int, double>(itemIds.Count);
        foreach (int id in itemIds)
        {
            IReadOnlyList<double> samples = samplesByItem.TryGetValue(id, out List<double>? s)
                ? s : Array.Empty<double>();
            int? prep = prepById.TryGetValue(id, out int? pm) ? pm : null;
            result[id] = CookTimeEstimation.Resolve(samples, prep, defaultPrep, minSamples);
        }
        return result;
    }

    private async Task<Dictionary<int, List<double>>> BuildSamplesAsync(CancellationToken ct)
    {
        int windowDays = await config.GetIntAsync(ConfigCodes.KitchenAtcEstimatorWindowDays, 30, ct);
        int cap = await config.GetIntAsync(ConfigCodes.KitchenAtcEstimatorOutlierCapMinutes, 240, ct);
        DateTime since = DateTime.UtcNow.AddDays(-windowDays);
        var map = new Dictionary<int, List<double>>();

        var lineRaw = await db.OrderItems
            .Where(o => o.StartCookAt != null && o.ReadyAt != null && o.ReadyAt >= since)
            .Select(o => new { o.ItemId, Start = o.StartCookAt!.Value, Ready = o.ReadyAt!.Value })
            .ToListAsync(ct);
        foreach (var r in lineRaw) Add(map, r.ItemId, (r.Ready - r.Start).TotalMinutes, cap);

        var compRaw = await db.OrderItemDetails
            .Where(d => d.StartCookAt != null && d.ReadyAt != null && d.ReadyAt >= since)
            .Select(d => new { d.ItemId, Start = d.StartCookAt!.Value, Ready = d.ReadyAt!.Value })
            .ToListAsync(ct);
        foreach (var r in compRaw) Add(map, r.ItemId, (r.Ready - r.Start).TotalMinutes, cap);

        return map;

        static void Add(Dictionary<int, List<double>> m, int itemId, double minutes, int cap)
        {
            if (minutes <= 0 || minutes > cap) return;
            if (!m.TryGetValue(itemId, out List<double>? list)) { list = []; m[itemId] = list; }
            list.Add(minutes);
        }
    }
}
```

- [ ] **Step 2: Register in DI** — add after `src/Rpom.Infrastructure/DependencyInjection.cs:135`

```csharp
        services.AddScoped<ICookTimeEstimator, CookTimeEstimator>();
```

(Add `using Rpom.Application.Abstraction.Kitchen;` and `using Rpom.Infrastructure.Kitchen;` at top if not present. `AddMemoryCache()` is already registered at line 124.)

- [ ] **Step 3: Build to verify compile**

Run: `dotnet build Rpom-backend`
Expected: Build succeeded.

- [ ] **Step 4: Commit**

```bash
git add src/Rpom.Infrastructure/Kitchen/CookTimeEstimator.cs src/Rpom.Infrastructure/DependencyInjection.cs
git commit -m "feat(kds): implement cached CookTimeEstimator + register DI"
```

---

## Task 6: GetCookSuggestions query handler

**Files:**
- Create: `src/Rpom.Application/Kitchen/CookSuggestions/GetCookSuggestions.cs`

- [ ] **Step 1: Write the handler** (integration test comes in Task 7)

```csharp
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Configuration;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Kitchen;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Application.Abstraction.User;
using Rpom.Application.Configuration;
using Rpom.Domain.Common;
using Rpom.Domain.Operations;
using Rpom.Domain.Sales;

namespace Rpom.Application.Kitchen.CookSuggestions;

/// <summary>
///     Advisory "Gợi ý nấu tiếp" cho trạm hiện tại — Top-N món PENDING xếp hạng bằng ATC.
///     Read-only, additive (không đụng board/sort). Permission kds:view. Spec Phần II.
/// </summary>
public static class GetCookSuggestions
{
    public sealed record Query : IQuery<Response>;

    public sealed record Response(
        int KitchenStationId, string KitchenStationName, IReadOnlyList<Suggestion> Suggestions);

    public sealed record Suggestion(
        int Rank, bool IsSetComponent, long Id, long? ParentOrderItemId, long OrderId,
        long TicketId, string TicketCode, int? TableId, string? TableCode,
        int ItemId, string ItemName, decimal Quantity,
        DateTime SentAt, double EstCookMinutes, double DueInMinutes, double Score,
        bool IsRushed, bool IsLate, IReadOnlyList<string> Reasons);

    private sealed record Row(
        bool IsSetComponent, long Id, long? ParentOrderItemId, long OrderId,
        long TicketId, string TicketCode, int? TableId, string? TableCode,
        int ItemId, string ItemName, decimal Quantity, DateTime SentAt, int? PrepMinutes,
        bool IsRushed, bool IsLate);

    internal sealed class Handler(
        IDbContext db, ICurrentStaff currentStaff, ICookTimeEstimator estimator,
        IDateTimeProvider clock, IConfigValueService config) : IQueryHandler<Query, Response>
    {
        public async Task<Result<Response>> Handle(Query request, CancellationToken ct)
        {
            int? stationId = currentStaff.KitchenStationId;
            if (stationId is null) return Result.Failure<Response>(KitchenStationErrors.NotSelected);

            var station = await db.KitchenStations
                .Where(s => s.Id == stationId.Value && s.IsActive)
                .Select(s => new { s.Id, s.Name })
                .FirstOrDefaultAsync(ct);
            if (station is null) return Result.Failure<Response>(KitchenStationErrors.NotFound);

            bool enabled = await config.GetBoolAsync(ConfigCodes.KitchenAtcEnabled, true, ct);
            if (!enabled) return Result.Success(new Response(station.Id, station.Name, []));

            var lineRows = await db.OrderItems
                .Where(oi => oi.KitchenStationId == stationId.Value
                             && oi.Status == OrderItemStatus.Pending
                             && oi.OriginalOrderItemId == null
                             && (oi.Order.Status == OrderStatus.Sent || oi.Order.Status == OrderStatus.Processing)
                             && oi.Ticket.Status == TicketStatus.Open)
                .Select(oi => new Row(
                    false, oi.Id, null, oi.OrderId,
                    oi.TicketId, oi.Ticket.Code, oi.Ticket.TableId, oi.Ticket.Table.Code,
                    oi.ItemId, oi.ItemName, oi.Quantity, oi.SentAt, oi.Item.PrepMinutes,
                    oi.IsRushed, oi.IsLate))
                .ToListAsync(ct);

            var compRows = await db.OrderItemDetails
                .Where(d => d.KitchenStationId == stationId.Value
                            && d.Status == OrderItemStatus.Pending
                            && d.OrderItem.OriginalOrderItemId == null
                            && (d.OrderItem.Order.Status == OrderStatus.Sent
                                || d.OrderItem.Order.Status == OrderStatus.Processing)
                            && d.OrderItem.Ticket.Status == TicketStatus.Open)
                .Select(d => new Row(
                    true, (long)d.Id, d.OrderItemId, d.OrderItem.OrderId,
                    d.OrderItem.TicketId, d.OrderItem.Ticket.Code, d.OrderItem.Ticket.TableId, d.OrderItem.Ticket.Table.Code,
                    d.ItemId, d.ItemName, d.Quantity * d.OrderItem.Quantity, d.OrderItem.SentAt, d.Item.PrepMinutes,
                    d.OrderItem.IsRushed, d.IsLate))
                .ToListAsync(ct);

            var rows = lineRows.Concat(compRows).ToList();
            if (rows.Count == 0) return Result.Success(new Response(station.Id, station.Name, []));

            var pinnedOrderIds = (await db.KitchenOrderPins
                .Where(p => p.KitchenStationId == stationId.Value)
                .Select(p => p.OrderId)
                .ToListAsync(ct)).ToHashSet();

            IReadOnlyDictionary<int, double> pById = await estimator.GetMedianMinutesAsync(
                rows.Select(r => r.ItemId).Distinct().ToList(), ct);

            double k = (double)await config.GetDecimalAsync(ConfigCodes.KitchenAtcK, 2.0m, ct);
            int topN = await config.GetIntAsync(ConfigCodes.KitchenAtcTopN, 5, ct);
            int defaultPrep = await config.GetIntAsync(ConfigCodes.KitchenAtcDefaultPrepMinutes, 15, ct);
            int nearDue = await config.GetIntAsync(ConfigCodes.KitchenAtcNearDueMinutes, 5, ct);
            int quick = await config.GetIntAsync(ConfigCodes.KitchenAtcQuickMinutes, 4, ct);

            var candidates = rows.Select(r => new CookCandidate(
                r.IsSetComponent, r.Id, r.ParentOrderItemId, r.OrderId,
                r.TicketId, r.TicketCode, r.TableId, r.TableCode,
                r.ItemId, r.ItemName, r.Quantity, r.SentAt, r.PrepMinutes,
                pById.TryGetValue(r.ItemId, out double p) ? p : defaultPrep,
                r.IsRushed, pinnedOrderIds.Contains(r.OrderId), r.IsLate)).ToList();

            var ranked = CookSuggestionScorer.Rank(candidates, clock.UtcNow, k, defaultPrep, topN);

            var suggestions = ranked.Select((s, i) => new Suggestion(
                i + 1, s.Candidate.IsSetComponent, s.Candidate.Id, s.Candidate.ParentOrderItemId, s.Candidate.OrderId,
                s.Candidate.TicketId, s.Candidate.TicketCode, s.Candidate.TableId, s.Candidate.TableCode,
                s.Candidate.ItemId, s.Candidate.ItemName, s.Candidate.Quantity,
                s.Candidate.SentAt, s.Candidate.P, s.DueInMinutes, s.Score,
                s.Candidate.IsRushed, s.Candidate.IsLate,
                Reasons(s, nearDue, quick))).ToList();

            return Result.Success(new Response(station.Id, station.Name, suggestions));
        }

        private static IReadOnlyList<string> Reasons(ScoredCandidate s, int nearDue, int quick)
        {
            var r = new List<string>();
            if (s.Candidate.IsRushed) r.Add("RUSHED");
            if (s.Candidate.IsLate || s.DueInMinutes < 0) r.Add("LATE");
            else if (s.Slack <= nearDue) r.Add("NEAR_DUE");
            if (s.Candidate.P <= quick) r.Add("QUICK");
            return r;
        }
    }
}
```

- [ ] **Step 2: Build to verify compile**

Run: `dotnet build Rpom-backend`
Expected: Build succeeded.

- [ ] **Step 3: Commit**

```bash
git add src/Rpom.Application/Kitchen/CookSuggestions/GetCookSuggestions.cs
git commit -m "feat(kds): add GetCookSuggestions query handler"
```

---

## Task 7: Handler integration test

**Files:**
- Create: `tests/Rpom.Application.Tests/Kitchen/GetCookSuggestionsTests.cs` (reuses existing `LateTestSeed` fixture)

- [ ] **Step 1: Write the failing test**

```csharp
using FluentAssertions;
using NSubstitute;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Configuration;
using Rpom.Application.Abstraction.Kitchen;
using Rpom.Application.Abstraction.User;
using Rpom.Application.Kitchen.CookSuggestions;

namespace Rpom.Application.Tests.Kitchen;

public sealed class GetCookSuggestionsTests(LateTestSeed seed) : IClassFixture<LateTestSeed>
{
    private static readonly DateTime Now = new(2026, 7, 20, 12, 30, 0, DateTimeKind.Utc);

    private GetCookSuggestions.Handler Handler()
    {
        var staff = Substitute.For<ICurrentStaff>();
        staff.KitchenStationId.Returns(seed.StationId);

        var clock = Substitute.For<IDateTimeProvider>();
        clock.UtcNow.Returns(Now);

        var estimator = Substitute.For<ICookTimeEstimator>();
        estimator.GetMedianMinutesAsync(Arg.Any<IReadOnlyCollection<int>>(), Arg.Any<CancellationToken>())
            .Returns(ci => (IReadOnlyDictionary<int, double>)ci.Arg<IReadOnlyCollection<int>>()
                .ToDictionary(id => id, id => id == seed.ItemFastId ? 3.0 : 15.0));

        var config = Substitute.For<IConfigValueService>();
        config.GetAsync(Arg.Any<string>(), Arg.Any<CancellationToken>()).Returns(Task.FromResult<string?>(null));
        config.GetAsync("kitchen.atc.top_n", Arg.Any<CancellationToken>()).Returns(Task.FromResult<string?>("100"));
        config.GetAsync("kitchen.atc.k", Arg.Any<CancellationToken>()).Returns(Task.FromResult<string?>("1"));

        return new GetCookSuggestions.Handler(seed.Ctx, staff, estimator, clock, config);
    }

    [Fact]
    public async Task RanksQuickNearDue_AboveSlowSlack()
    {
        // FAST: PrepMinutes=5, sent 4' ago → due in 1', p=3 → high score.
        // SLOW: PrepMinutes=null→default, sent 1' ago → plenty of slack, p=15 → low score.
        long quickId = await seed.AddPendingLineAsync(seed.ItemFastId, Now, minutesAgo: 4);
        long slowId = await seed.AddPendingLineAsync(seed.ItemSlowId, Now, minutesAgo: 1);

        var res = await Handler().Handle(new GetCookSuggestions.Query(), CancellationToken.None);

        res.IsSuccess.Should().BeTrue();
        var ids = res.Value.Suggestions.Select(s => s.Id).ToList();
        ids.Should().Contain(quickId).And.Contain(slowId);
        ids.IndexOf(quickId).Should().BeLessThan(ids.IndexOf(slowId));
    }

    [Fact]
    public async Task DisabledFlag_ReturnsEmpty()
    {
        await seed.AddPendingLineAsync(seed.ItemFastId, Now, minutesAgo: 4);
        var staff = Substitute.For<ICurrentStaff>();
        staff.KitchenStationId.Returns(seed.StationId);
        var clock = Substitute.For<IDateTimeProvider>();
        clock.UtcNow.Returns(Now);
        var estimator = Substitute.For<ICookTimeEstimator>();
        estimator.GetMedianMinutesAsync(Arg.Any<IReadOnlyCollection<int>>(), Arg.Any<CancellationToken>())
            .Returns(new Dictionary<int, double>());
        var config = Substitute.For<IConfigValueService>();
        config.GetAsync(Arg.Any<string>(), Arg.Any<CancellationToken>()).Returns(Task.FromResult<string?>(null));
        config.GetAsync("kitchen.atc.enabled", Arg.Any<CancellationToken>()).Returns(Task.FromResult<string?>("false"));

        var res = await new GetCookSuggestions.Handler(seed.Ctx, staff, estimator, clock, config)
            .Handle(new GetCookSuggestions.Query(), CancellationToken.None);

        res.IsSuccess.Should().BeTrue();
        res.Value.Suggestions.Should().BeEmpty();
    }
}
```

- [ ] **Step 2: Run test to verify it fails, then passes**

Run: `dotnet test Rpom-backend --filter FullyQualifiedName~GetCookSuggestionsTests`
Expected: PASS (2 tests). (Requires Docker running for Testcontainers Postgres — start Docker Desktop first.)

- [ ] **Step 3: Commit**

```bash
git add tests/Rpom.Application.Tests/Kitchen/GetCookSuggestionsTests.cs
git commit -m "test(kds): integration tests for GetCookSuggestions"
```

---

## Task 8: Endpoint

**Files:**
- Create: `src/Rpom.Api/Endpoints/Kitchen/GetCookSuggestionsEndpoint.cs`

- [ ] **Step 1: Write the endpoint**

```csharp
using MediatR;
using Rpom.Api.Results;
using Rpom.Application.Access;
using Rpom.Application.Kitchen.CookSuggestions;

namespace Rpom.Api.Endpoints.Kitchen;

internal sealed class GetCookSuggestionsEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app) =>
        app.MapGet("api/kitchen/cook-suggestions",
                async (ISender sender) => (await sender.Send(new GetCookSuggestions.Query())).MatchOk())
            .RequireAuthorization(Permissions.KdsView)
            .WithTags("Kitchen")
            .WithName("GetCookSuggestions");
}
```

> Verify the `using` for `IEndpoint`, `MatchOk`, and `Permissions` match a sibling file (open `src/Rpom.Api/Endpoints/Kitchen/GetKitchenOrdersEndpoint.cs` and copy its exact namespace usings if the above differ).

- [ ] **Step 2: Build to verify compile**

Run: `dotnet build Rpom-backend`
Expected: Build succeeded.

- [ ] **Step 3: Manual smoke (optional, needs running API + Docker DB)**

Run: `dotnet run --project src/Rpom.Api` then, with a kitchen JWT (station selected):
`curl -s -H "Authorization: Bearer <token>" http://localhost:5080/api/kitchen/cook-suggestions | jq`
Expected: `{ "isSuccess": true, "data": { "suggestions": [ ... ] } }`.

- [ ] **Step 4: Commit**

```bash
git add src/Rpom.Api/Endpoints/Kitchen/GetCookSuggestionsEndpoint.cs
git commit -m "feat(kds): add GET /api/kitchen/cook-suggestions endpoint"
```

---

# PART B — FRONTEND (after Part A endpoint is live)

## Task 9: FE service + types + reason helper

**Files:**
- Modify: `src/services/kitchenService.ts` (add types + `getCookSuggestions`)
- Create: `src/pages/KitchenPage/cookSuggestion.ts`
- Test: `src/pages/KitchenPage/cookSuggestion.test.ts`

- [ ] **Step 1: Write the failing test**

```ts
import { describe, expect, it } from 'vitest'
import { reasonLabel } from './cookSuggestion'

describe('reasonLabel', () => {
  it('maps known reasons to Vietnamese labels', () => {
    expect(reasonLabel('LATE')).toBe('Trễ')
    expect(reasonLabel('NEAR_DUE')).toBe('Sắp tới hạn')
    expect(reasonLabel('QUICK')).toBe('Nấu nhanh')
    expect(reasonLabel('RUSHED')).toBe('Hối')
  })
  it('falls back to the raw code for unknown reasons', () => {
    expect(reasonLabel('WHATEVER')).toBe('WHATEVER')
  })
})
```

- [ ] **Step 2: Run test to verify it fails**

Run: `npm run test -- cookSuggestion` (in `Operations-Management-System-FE/`)
Expected: FAIL — cannot resolve `./cookSuggestion`.

- [ ] **Step 3: Write the helper**

```ts
// src/pages/KitchenPage/cookSuggestion.ts
const REASON_LABELS: Record<string, string> = {
  LATE: 'Trễ',
  NEAR_DUE: 'Sắp tới hạn',
  QUICK: 'Nấu nhanh',
  RUSHED: 'Hối',
}

export function reasonLabel(reason: string): string {
  return REASON_LABELS[reason] ?? reason
}
```

- [ ] **Step 4: Add the service + types** — append to `src/services/kitchenService.ts`

```ts
export interface CookSuggestionDto {
  rank: number
  isSetComponent: boolean
  id: number
  parentOrderItemId: number | null
  orderId: number
  ticketId: number
  ticketCode: string
  tableId: number | null
  tableCode: string | null
  itemId: number
  itemName: string
  quantity: number
  sentAt: string
  estCookMinutes: number
  dueInMinutes: number
  score: number
  isRushed: boolean
  isLate: boolean
  reasons: string[]
}

export interface CookSuggestionsResponse {
  kitchenStationId: number
  kitchenStationName: string
  suggestions: CookSuggestionDto[]
}

export function getCookSuggestions() {
  return api.get<CookSuggestionsResponse>('/api/kitchen/cook-suggestions')
}
```

> Match the existing call style in this file: if other reads use `apiClient`/`http` instead of `api`, copy that exact symbol and return type wrapper (`BaseResponse<T>`).

- [ ] **Step 5: Run test to verify it passes**

Run: `npm run test -- cookSuggestion`
Expected: PASS (2 tests). Also `npx tsc --noEmit` → no errors.

- [ ] **Step 6: Commit**

```bash
git add src/services/kitchenService.ts src/pages/KitchenPage/cookSuggestion.ts src/pages/KitchenPage/cookSuggestion.test.ts
git commit -m "feat(kds): add cook-suggestions service + reason helper"
```

---

## Task 10: CookSuggestionStrip component

**Files:**
- Create: `src/pages/KitchenPage/CookSuggestionStrip.tsx`

- [ ] **Step 1: Write the component**

```tsx
import { useCallback, useEffect, useState } from 'react'
import { getCookSuggestions, type CookSuggestionDto } from '@/services/kitchenService'
import { registerSyncReloader } from '@/services/syncVersionService'
import { reasonLabel } from './cookSuggestion'

function badgeClass(reason: string): string {
  if (reason === 'LATE') return 'bg-[#ba1a1a] text-white'
  if (reason === 'NEAR_DUE') return 'bg-[#f5a623] text-[#071e27]'
  if (reason === 'RUSHED') return 'bg-[#071e27] text-white'
  return 'bg-[#46b58a] text-white' // QUICK
}

export function CookSuggestionStrip({ onPick }: { onPick: (orderId: number) => void }) {
  const [items, setItems] = useState<CookSuggestionDto[]>([])

  const load = useCallback(async () => {
    const res = await getCookSuggestions()
    if (res.isSuccess && res.data) setItems(res.data.suggestions)
  }, [])

  useEffect(() => {
    void load()
    const unregister = registerSyncReloader('KITCHEN', load)
    return unregister
  }, [load])

  if (items.length === 0) return null

  return (
    <div className="shrink-0 flex gap-2 px-4 py-2 bg-[#eef4ff] border-b border-[#c6c5d4] overflow-x-auto">
      <span className="shrink-0 self-center text-[11px] font-extrabold text-[#142588]">Gợi ý nấu tiếp</span>
      {items.map((s) => (
        <button
          key={`${s.isSetComponent ? 'c' : 'o'}-${s.id}`}
          type="button"
          onClick={() => onPick(s.orderId)}
          title={`Ưu tiên #${s.rank} · ~${Math.round(s.estCookMinutes)}' nấu`}
          className="shrink-0 inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg bg-white border border-[#c6c5d4] hover:border-[#142588] transition-colors touch-manipulation"
        >
          <span className="text-[11px] font-black text-[#142588]">#{s.rank}</span>
          <span className="text-[12px] font-bold text-[#071e27]">{s.itemName}</span>
          {s.quantity > 1 ? <span className="text-[11px] text-[#767683]">×{s.quantity}</span> : null}
          {s.tableCode ? <span className="text-[10px] text-[#767683]">· Bàn {s.tableCode}</span> : null}
          {s.reasons.slice(0, 2).map((r) => (
            <span key={r} className={`text-[9px] font-bold px-1.5 py-px rounded-full ${badgeClass(r)}`}>
              {reasonLabel(r)}
            </span>
          ))}
        </button>
      ))}
    </div>
  )
}
```

> Verify `registerSyncReloader` import path/signature against an existing caller (e.g. `KitchenPage.tsx`). If its reloader returns an unregister function, the effect cleanup above is correct; if not, adapt.

- [ ] **Step 2: Type-check**

Run: `npx tsc --noEmit`
Expected: no errors.

- [ ] **Step 3: Commit**

```bash
git add src/pages/KitchenPage/CookSuggestionStrip.tsx
git commit -m "feat(kds): add CookSuggestionStrip component"
```

---

## Task 11: Wire strip into KdsBoard (expand-by-orderId)

**Files:**
- Modify: `src/pages/KitchenPage/KdsBoard.tsx` (import; an `expandOrder` handler; render strip above the filter tabs at line ~1147)

- [ ] **Step 1: Add the import** near the other `./` imports (around `KdsBoard.tsx:25`)

```tsx
import { CookSuggestionStrip } from './CookSuggestionStrip'
```

- [ ] **Step 2: Add the expand handler** — inside `KdsBoard`, after the `toggle` function (around `KdsBoard.tsx:1088`)

```tsx
  const expandOrder = useCallback((orderId: number) => {
    const flat = flatOrders.find((o) => o.order.orderId === orderId)
    if (!flat) return
    setExpandedKeys((prev) => new Set(prev).add(flat.key))
    if (newOrderIds.has(orderId)) onOrderSeen?.(orderId)
  }, [flatOrders, newOrderIds, onOrderSeen])
```

- [ ] **Step 3: Render the strip** — immediately inside the main column, before the filter-tabs `<div>` at `KdsBoard.tsx:1147` (`<div className="shrink-0 flex gap-1.5 px-4 py-2.5 ...">`)

```tsx
          <CookSuggestionStrip onPick={expandOrder} />
```

- [ ] **Step 4: Type-check + build**

Run: `npx tsc --noEmit && npm run build`
Expected: no errors, build succeeds.

- [ ] **Step 5: Manual verify (needs BE running + Docker DB)**

Run: `npm run dev`, open `/kitchen`, select a station, send some orders from cashier. Expected: strip "Gợi ý nấu tiếp" shows ranked chips; clicking a chip expands the matching order card; the board order itself is unchanged.

- [ ] **Step 6: Commit**

```bash
git add src/pages/KitchenPage/KdsBoard.tsx
git commit -m "feat(kds): wire cook-suggestion strip into KDS board"
```

---

## Task 12: Update feature docs

**Files:**
- Modify: `docs/07-features/08-kitchen-kds.md` (add a "Cook Suggestion (ATC)" section)
- Modify: `Rpom-backend/CHANGES.md` (changelog entry)

- [ ] **Step 1: Add a section to `08-kitchen-kds.md`** summarizing: endpoint `GET /api/kitchen/cook-suggestions` (`kds:view`), ATC scoring (link spec), `ICookTimeEstimator`, config keys `kitchen.atc.*`, FE `CookSuggestionStrip`, and that it is additive/advisory (board sort unchanged). Cite the new files.

- [ ] **Step 2: Add a `CHANGES.md` entry** (short title + 3-5 bullets, per repo rules).

- [ ] **Step 3: Commit**

```bash
git add docs/07-features/08-kitchen-kds.md Rpom-backend/CHANGES.md
git commit -m "docs(kds): document ATC cook-suggestion feature"
```

---

## Self-Review Notes (author)

- **Spec coverage:** scorer (§4) → T1; estimator/`p` (§12) → T2/T4/T5; config (§18) → T3; handler + filters + roll-up-free ranking (§11–17) → T6/T7; endpoint (§15) → T8; FE strip + click-to-expand + no-resort (§21) → T9–T11; DoD docs (§23) → T12. Anti-flicker (§19): FE polls only on KITCHEN bump (T10 uses `registerSyncReloader`), no 2s timer added — covered.
- **Deviation from spec:** spec proposed `IKitchenAtcOptions`; plan reads config inline via `IConfigValueService` to match the repo pattern (`MarkLateOrderItems.cs:34`). Interface is async batch (`GetMedianMinutesAsync`) rather than the spec's sync pair — cleaner given DB access. Update spec §12/§14 signatures if desired.
- **Type consistency:** `CookCandidate`/`ScoredCandidate` (T1) reused verbatim by handler (T6); `Suggestion` fields (T6) mirrored by `CookSuggestionDto` (T9). `getCookSuggestions` (T9) consumed by strip (T10) consumed by KdsBoard (T11).
- **Assumption to verify during execution:** exact `using`/symbol names for the FE HTTP wrapper (`api.get` vs `apiClient`) and `registerSyncReloader` return — steps flag these explicitly.
```
