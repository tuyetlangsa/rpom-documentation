# Discount Percent Engine — Implementation Plan

> **Status:** ✅ Implemented — feature present in source code (verified 2026-07-03). Dated design record; source code is the current truth.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Move the RPOM discount engine from frozen per-line amounts to a percent-based model that re-derives the attached policy's discount on every recompute, so refund/merge/split lines self-scale.

**Architecture:** A new pure `DiscountResolver` evaluates the single attached `Ticket.DiscountPolicyId` against the current line set and returns the effective percents. `TicketRecomputeService` calls it each pass (re-derive + re-check + remove-if-failed). `PricingCalculator` becomes percent-only (no forced amounts). `ApplyDiscountPolicy` / `SendOrder` only *select & attach* a policy; recompute does the math. No re-selection happens inside recompute.

**Tech Stack:** ASP.NET Core 10, EF Core, Postgres, xUnit + FluentAssertions + Testcontainers.

**Spec:** `~/CapstoneProject/docs/superpowers/specs/2026-06-14-discount-percent-engine-design.md`

**Key decisions (locked):**
- Re-derive % on every recompute (§13.2 = YES), **attached policy only, no re-selection** (§4).
- Persist widened percent `decimal(9,6)` + migration (§13.1).
- FIXED → `% = fixedValue / currentSubtotal`; threshold re-checked each recompute; remove when no longer qualifies.
- Round late once (existing `Money.Round`). Drops exact-amount guarantee (`CLAUDE.md §12`).

**Coordination gate:** This is shared pricing infra under active merge/split work. Aligned (§14). Land this engine first.

---

## File Structure

- **Create** `src/Rpom.Application/Cashier/Pricing/DiscountResolver.cs` — pure resolver: given the attached policy + current line buckets, returns effective ticket/line percents (or "none"). No DB.
- **Modify** `src/Rpom.Application/Abstraction/Pricing/PricingCalculator.cs` — remove `ForcedLineDiscountAmount` / `ForcedTicketDiscountAmount`; percent-only `ComputeLine`.
- **Modify** `src/Rpom.Infrastructure/Pricing/TicketRecomputeService.cs` — load attached policy, call `DiscountResolver`, write percents (cap ≤100, zero net-negative), then compute.
- **Modify** `src/Rpom.Application/Cashier/ApplyDiscountPolicy/ApplyDiscountPolicy.cs` — drop `DistributeFixed`; just validate + set `DiscountPolicyId` (+ store the manual policy's percent intent), let recompute derive.
- **Modify** `src/Rpom.Application/Cashier/SendOrder/SendOrder.cs` — `TryAutoApplyDiscountAsync` only selects best policy and sets `DiscountPolicyId`; recompute derives amounts.
- **Modify** EF configs: `OrderItemConfiguration.cs`, `TicketConfiguration.cs`, `CartItemConfiguration.cs` — percent precision `decimal(5,2)` → `decimal(9,6)` for the three discount-percent columns.
- **Create** migration `WidenDiscountPercentPrecision`.
- **Modify** `tests/Rpom.Application.Tests/Cashier/PricingIntegrationTests.cs` — adjust discount assertions; add re-derive + remove-on-threshold tests.
- **Create** `tests/Rpom.Application.Tests/Pricing/DiscountResolverTests.cs` — unit tests for the pure resolver.
- **Modify** `CLAUDE.md` §12, §5 and `CHANGES.md`.

---

## Task 1: Widen discount-percent precision (schema)

**Files:**
- Modify: `src/Rpom.Infrastructure/Database/Configurations/Sales/OrderItemConfiguration.cs:24,26`
- Modify: `src/Rpom.Infrastructure/Database/Configurations/Sales/TicketConfiguration.cs:23`
- Modify: `src/Rpom.Infrastructure/Database/Configurations/Sales/CartItemConfiguration.cs` (LineDiscountPercent / TicketDiscountPercent if present)
- Create: migration `*_WidenDiscountPercentPrecision.cs`

- [ ] **Step 1: Change precision in EF configs.** In `OrderItemConfiguration.cs` change `LineDiscountPercent` and `TicketDiscountPercent` from `.HasPrecision(5, 2)` to `.HasPrecision(9, 6)`. In `TicketConfiguration.cs` change `DiscountPercent` to `.HasPrecision(9, 6)`. In `CartItemConfiguration.cs` change the two discount-percent columns likewise. Leave VAT% and ServiceCharge% at `(5,2)`.

- [ ] **Step 2: Add the migration.**

Run: `dotnet ef migrations add WidenDiscountPercentPrecision --project src/Rpom.Infrastructure --startup-project src/Rpom.Api`
Expected: a migration altering the discount-percent columns to `numeric(9,6)`.

- [ ] **Step 3: Review the generated migration.** Confirm `Up` alters only the discount-percent columns to `numeric(9,6)` and `Down` reverts to `numeric(5,2)`. No data loss (widening).

- [ ] **Step 4: Build.**

Run: `dotnet build`
Expected: 0 errors.

- [ ] **Step 5: Commit.**

```bash
git add src/Rpom.Infrastructure/Database/Configurations/Sales/ src/Rpom.Infrastructure/Database/Migrations/
git commit -m "feat(pricing): widen discount percent columns to decimal(9,6)" --author="tuyetlangsa <longheo242@gmail.com>"
```

---

## Task 2: `DiscountResolver` — pure resolver (TDD)

The resolver answers: given the attached policy and the current non-cancelled line buckets, what are the effective discount percents? It reuses `DiscountEvaluator` for condition matching, converts FIXED→% against current subtotal, and returns a typed result. No DB.

**Files:**
- Create: `src/Rpom.Application/Cashier/Pricing/DiscountResolver.cs`
- Test: `tests/Rpom.Application.Tests/Pricing/DiscountResolverTests.cs`

- [ ] **Step 1: Write failing tests.**

```csharp
using FluentAssertions;
using Rpom.Application.Cashier.Pricing;
using Rpom.Application.DiscountPolicies;
using Rpom.Domain.Operations;
using Xunit;

namespace Rpom.Application.Tests.Pricing;

public sealed class DiscountResolverTests
{
    private static DiscountResolver.PolicySpec TicketThresholdFixed(decimal threshold, decimal amount) =>
        new(DiscountType.TicketThreshold, DaysOfWeek: null,
            new[] { new DiscountEvaluator.ConditionSpec(threshold, null, null, null, DiscountApplyType.Fixed, amount) });

    private static DiscountResolver.PolicySpec TicketThresholdPercent(decimal threshold, decimal percent) =>
        new(DiscountType.TicketThreshold, DaysOfWeek: null,
            new[] { new DiscountEvaluator.ConditionSpec(threshold, null, null, null, DiscountApplyType.Percent, percent) });

    [Fact]
    public void FixedTicketDiscount_DerivesPercentFromCurrentSubtotal()
    {
        // 100k fixed on a 250k bill → 40%.
        var r = DiscountResolver.Resolve(
            TicketThresholdFixed(200_000m, 100_000m),
            today: 1, ticketSubtotal: 250_000m, ticketAreaId: 1, buckets: []);

        r.Applies.Should().BeTrue();
        r.TicketDiscountPercent.Should().BeApproximately(40m, 0.0001m);
        r.MatchedItemId.Should().BeNull();
    }

    [Fact]
    public void FixedTicketDiscount_TracksSubtotal_PercentShrinksAsBillGrows()
    {
        // Same 100k fixed but bill is now 500k → 20%.
        var r = DiscountResolver.Resolve(
            TicketThresholdFixed(200_000m, 100_000m),
            today: 1, ticketSubtotal: 500_000m, ticketAreaId: 1, buckets: []);

        r.TicketDiscountPercent.Should().BeApproximately(20m, 0.0001m);
    }

    [Fact]
    public void BelowThreshold_DoesNotApply()
    {
        // Bill 150k < 200k threshold → no discount.
        var r = DiscountResolver.Resolve(
            TicketThresholdFixed(200_000m, 100_000m),
            today: 1, ticketSubtotal: 150_000m, ticketAreaId: 1, buckets: []);

        r.Applies.Should().BeFalse();
    }

    [Fact]
    public void PercentTicketDiscount_UsedDirectly()
    {
        var r = DiscountResolver.Resolve(
            TicketThresholdPercent(200_000m, 10m),
            today: 1, ticketSubtotal: 300_000m, ticketAreaId: 1, buckets: []);

        r.TicketDiscountPercent.Should().Be(10m);
    }

    [Fact]
    public void PercentCappedAt100()
    {
        // Fixed 300k on a 200k bill would be 150% → capped to 100%.
        var r = DiscountResolver.Resolve(
            TicketThresholdFixed(100_000m, 300_000m),
            today: 1, ticketSubtotal: 200_000m, ticketAreaId: 1, buckets: []);

        r.TicketDiscountPercent.Should().Be(100m);
    }
}
```

- [ ] **Step 2: Run tests to verify they fail.**

Run: `dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj --filter "FullyQualifiedName~DiscountResolverTests"`
Expected: FAIL — `DiscountResolver` does not exist.

- [ ] **Step 3: Implement `DiscountResolver`.**

```csharp
using Rpom.Application.DiscountPolicies;
using Rpom.Domain.Operations;

namespace Rpom.Application.Cashier.Pricing;

/// <summary>
///     Pure (no DB) resolver for the single attached discount policy. Given the policy shape
///     and the current ticket/line state, returns the effective discount percents — deriving
///     FIXED amounts into a percent against the current subtotal, re-checking conditions, and
///     capping at 100%. Returns Applies=false when the policy no longer qualifies, so callers
///     remove the discount. Does NOT select among policies.
/// </summary>
public static class DiscountResolver
{
    /// <summary>The attached policy in the shape the resolver needs.</summary>
    public sealed record PolicySpec(
        string DiscountType,
        string? DaysOfWeek,
        IReadOnlyList<DiscountEvaluator.ConditionSpec> Conditions);

    /// <summary>
    ///     Effective discount. For TICKET_THRESHOLD the percent lands on the ticket
    ///     (TicketDiscountPercent); for QUANTITY_ITEM it lands per matched item
    ///     (LineDiscountPercent on lines whose ItemId == MatchedItemId).
    /// </summary>
    public sealed record Result(
        bool Applies, decimal TicketDiscountPercent, decimal LineDiscountPercent, int? MatchedItemId)
    {
        public static readonly Result None = new(false, 0m, 0m, null);
    }

    public static Result Resolve(
        PolicySpec policy,
        int today,
        decimal ticketSubtotal,
        int ticketAreaId,
        IReadOnlyList<DiscountEvaluator.ItemBucket> buckets)
    {
        DiscountEvaluator.Result? eval = DiscountEvaluator.Evaluate(
            policy.DiscountType, policy.DaysOfWeek, today,
            ticketSubtotal, ticketAreaId, buckets, policy.Conditions);

        if (eval is null)
        {
            return Result.None;
        }

        // Convert FIXED to a percent against the relevant base; PERCENT used directly.
        decimal percent;
        if (eval.ApplyType == DiscountApplyType.Percent)
        {
            percent = eval.DiscountValue;
        }
        else if (policy.DiscountType == DiscountType.TicketThreshold)
        {
            percent = ticketSubtotal == 0m ? 0m : eval.DiscountValue / ticketSubtotal * 100m;
        }
        else
        {
            // QUANTITY_ITEM fixed: base is the matched item's subtotal.
            decimal itemSubtotal = buckets
                .Where(b => b.ItemId == eval.MatchedItemId)
                .Sum(b => b.TotalLineSubtotal);
            percent = itemSubtotal == 0m ? 0m : eval.DiscountValue / itemSubtotal * 100m;
        }

        if (percent > 100m)
        {
            percent = 100m;
        }

        return policy.DiscountType == DiscountType.TicketThreshold
            ? new Result(true, percent, 0m, null)
            : new Result(true, 0m, percent, eval.MatchedItemId);
    }
}
```

- [ ] **Step 4: Run tests to verify they pass.**

Run: `dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj --filter "FullyQualifiedName~DiscountResolverTests"`
Expected: PASS (5 tests).

- [ ] **Step 5: Commit.**

```bash
git add src/Rpom.Application/Cashier/Pricing/DiscountResolver.cs tests/Rpom.Application.Tests/Pricing/DiscountResolverTests.cs
git commit -m "feat(pricing): add pure DiscountResolver (fixed->percent, re-check, cap)" --author="tuyetlangsa <longheo242@gmail.com>"
```

---

## Task 3: Make `PricingCalculator` percent-only

Remove the forced-amount branch so the calculator computes discount purely from percents. This is what lets negative-qty (refund) lines self-scale.

**Files:**
- Modify: `src/Rpom.Application/Abstraction/Pricing/PricingCalculator.cs:4-20,51-92`
- Test: existing `tests/Rpom.Application.Tests/Pricing/*` (PricingCalculator unit tests, if any) + integration.

- [ ] **Step 1: Update `LinePricingInput`** — delete `ForcedLineDiscountAmount` and `ForcedTicketDiscountAmount` parameters (lines 13-20), leaving the percent fields.

- [ ] **Step 2: Update `ComputeLine`** — replace the `hasForced` branch (lines 60-92) with the percent-only body:

```csharp
        // Step 2/3 — 1-cấp discount: bigger magnitude wins, loser zero. Percent-driven, so
        // negative-quantity (refund) lines self-scale and carry their proportional discount.
        decimal lineDiscRaw = lineSubtotal * i.LineDiscountPercent / 100m;
        decimal ticketDiscRaw = lineSubtotal * i.TicketDiscountPercent / 100m;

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
```

- [ ] **Step 3: Build — expect a compile error at the recompute caller.**

Run: `dotnet build`
Expected: FAIL in `TicketRecomputeService.cs` (still passes `ForcedLineDiscountAmount:` / `ForcedTicketDiscountAmount:`). This is fixed in Task 4. (If you prefer green-between-tasks, do Task 4 Step 3 now.)

- [ ] **Step 4: Commit (with Task 4) once recompute compiles.** Defer commit to end of Task 4.

---

## Task 4: Re-derive discount inside `TicketRecomputeService` (TDD)

Recompute loads the attached policy, calls `DiscountResolver`, writes effective percents onto the ticket/lines (zeroing them and clearing `DiscountPolicyId` when the policy no longer qualifies), zeroes discount on net-negative items, then computes percent-only.

**Files:**
- Modify: `src/Rpom.Infrastructure/Pricing/TicketRecomputeService.cs`
- Test: `tests/Rpom.Application.Tests/Cashier/PricingIntegrationTests.cs`

- [ ] **Step 1: Write failing integration tests.** Add to `PricingIntegrationTests`:

```csharp
    [Fact]
    public async Task FixedDiscount_ReDerivesPercent_KeepsAmountAsBillGrows()
    {
        await AcquireLock();
        var ticket = await OpenTicket();
        // GIAM100 = fixed 100k when bill >= 1,000,000 (seeded dp2).
        for (int i = 0; i < 20; i++) await AddItem(ticket, _phoId, 1);   // 20 * 50k = 1,000,000
        var send = await Send(ticket);
        // 1,000,000 - 100,000 = 900,000 + 8% VAT = 972,000 (within 1 rounding unit).
        send.Value.TotalAmount.Should().BeApproximately(972_000m, 1m);

        // Add 4 more pho → subtotal 1,200,000; fixed 100k re-derives, discount stays ~100k.
        for (int i = 0; i < 4; i++) await AddItem(ticket, _phoId, 1);
        await Send(ticket);
        var t = await _ctx.Tickets.AsNoTracking().FirstAsync(x => x.Id == ticket);
        t.DiscountAmount.Should().BeApproximately(100_000m, 1m);
    }

    [Fact]
    public async Task FixedDiscount_RemovedWhenSubtotalDropsBelowThreshold()
    {
        await AcquireLock();
        var ticket = await OpenTicket();
        for (int i = 0; i < 20; i++) await AddItem(ticket, _phoId, 1);   // 1,000,000
        await Send(ticket);

        // Cancel 1 pho → subtotal 950,000 < 1,000,000 threshold → discount removed.
        var item = await _ctx.OrderItems.FirstAsync(o => o.TicketId == ticket && o.Status == OrderItemStatus.Pending);
        await new CancelOrderItem.Handler(_ctx, Staff(), Clock(), Guard(), TicketRecompute(), Version())
            .Handle(new CancelOrderItem.Command(ticket, new List<long> { item.Id }), CancellationToken.None);

        var t = await _ctx.Tickets.AsNoTracking().FirstAsync(x => x.Id == ticket);
        t.DiscountAmount.Should().Be(0m);
        t.DiscountPolicyId.Should().BeNull();
    }
```

- [ ] **Step 2: Run tests to verify they fail.**

Run: `dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj --filter "FullyQualifiedName~FixedDiscount_ReDerives|FullyQualifiedName~FixedDiscount_Removed"`
Expected: FAIL (current engine freezes amounts; second test leaves discount applied).

- [ ] **Step 3: Rewrite the discount section of `RecomputeAsync`.** At the top of `RecomputeAsync`, after loading `ticket` and `orderItems`, insert policy re-derivation before the per-line loop. Replace lines 27-45 region:

```csharp
        DateTime now = clock.UtcNow;

        // ---- Re-derive the attached discount policy (attached-policy only, no re-selection) ----
        decimal ticketDiscountPercent = 0m;
        var lineDiscountPercentByItem = new Dictionary<int, decimal>();
        if (ticket.DiscountPolicyId is { } policyId)
        {
            var policy = await dbContext.DiscountPolicies
                .Where(p => p.Id == policyId && p.IsActive)
                .Include(p => p.Conditions)
                .FirstOrDefaultAsync(ct);

            if (policy is null)
            {
                ticket.DiscountPolicyId = null;   // policy deleted/deactivated
            }
            else
            {
                // Provisional subtotal from current non-cancelled, non-zero lines.
                decimal subtotalNow = orderItems.Sum(o =>
                    Money.Round(o.Quantity * (o.UnitPrice + o.ChoicePricePerUnit), rc, RoundingKeys.LineSubtotal));

                var buckets = orderItems
                    .GroupBy(o => o.ItemId)
                    .Select(g => new DiscountEvaluator.ItemBucket(
                        g.Key, g.Sum(o => o.Quantity),
                        g.Sum(o => Money.Round(o.Quantity * (o.UnitPrice + o.ChoicePricePerUnit), rc, RoundingKeys.LineSubtotal))))
                    .ToList();

                int today = ((int)clock.UtcNow.DayOfWeek + 6) % 7 + 1; // Mon=1..Sun=7

                var spec = new DiscountResolver.PolicySpec(
                    policy.DiscountType, policy.DaysOfWeek,
                    policy.Conditions.Select(c => new DiscountEvaluator.ConditionSpec(
                        c.ThresholdAmount, c.ItemId, c.QuantityThreshold,
                        c.AreaId, c.ApplyType, c.DiscountValue)).ToList());

                DiscountResolver.Result res = DiscountResolver.Resolve(
                    spec, today, subtotalNow, ticket.AreaId, buckets);

                if (!res.Applies)
                {
                    ticket.DiscountPolicyId = null;   // no longer qualifies → remove
                }
                else if (res.MatchedItemId is { } matchedId)
                {
                    lineDiscountPercentByItem[matchedId] = res.LineDiscountPercent;
                }
                else
                {
                    ticketDiscountPercent = res.TicketDiscountPercent;
                }
            }
        }

        ticket.DiscountPercent = ticketDiscountPercent;

        var lineResults = new List<LinePricingResult>(orderItems.Count);

        foreach (OrderItem o in orderItems)
        {
            // Net-negative item cleanup: if this item's net qty (incl. refund rows) <= 0, no discount.
            decimal netQty = orderItems.Where(x => x.ItemId == o.ItemId).Sum(x => x.Quantity);

            o.ServiceChargePercent = ticket.ServiceChargePercent;
            o.ServiceChargeVatPercent = ticket.ServiceChargeVatPercent;
            o.TicketDiscountPercent = netQty <= 0m ? 0m : ticketDiscountPercent;
            o.LineDiscountPercent = netQty <= 0m
                ? 0m
                : lineDiscountPercentByItem.GetValueOrDefault(o.ItemId, 0m);

            var input = new LinePricingInput(
                o.Quantity, o.UnitPrice, o.ChoicePricePerUnit,
                o.VatPercent, o.ServiceChargePercent, o.ServiceChargeVatPercent,
                o.LineDiscountPercent, o.TicketDiscountPercent);

            LinePricingResult r = PricingCalculator.ComputeLine(input, rc);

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
```

Add the needed usings at the top of the file: `using Rpom.Application.Cashier.Pricing;` and `using Rpom.Application.DiscountPolicies;`.

- [ ] **Step 4: Build.**

Run: `dotnet build`
Expected: 0 errors (Task 3's calculator change now matches the new caller).

- [ ] **Step 5: Run the new tests.**

Run: `dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj --filter "FullyQualifiedName~FixedDiscount_ReDerives|FullyQualifiedName~FixedDiscount_Removed"`
Expected: PASS.

- [ ] **Step 6: Commit Tasks 3+4 together.**

```bash
git add src/Rpom.Application/Abstraction/Pricing/PricingCalculator.cs src/Rpom.Infrastructure/Pricing/TicketRecomputeService.cs tests/Rpom.Application.Tests/Cashier/PricingIntegrationTests.cs
git commit -m "feat(pricing): re-derive attached discount policy on recompute (percent-only)" --author="tuyetlangsa <longheo242@gmail.com>"
```

---

## Task 5: Simplify `ApplyDiscountPolicy` (drop DistributeFixed)

Manual apply now only validates and attaches the policy; recompute derives the math.

**Files:**
- Modify: `src/Rpom.Application/Cashier/ApplyDiscountPolicy/ApplyDiscountPolicy.cs:110-223`
- Test: existing apply tests in `PricingIntegrationTests`.

- [ ] **Step 1: Replace the apply block.** Remove `ApplyPercent` and `DistributeFixed` helpers (lines 147-223) and the apply branch (lines 110-122). After validating `evalResult is not null`, set only:

```csharp
            var now = clock.UtcNow;
            currentTicket.DiscountPolicyId = policy.Id;
            // Percents are derived by TicketRecomputeService from the attached policy.

            await ticketRecompute.RecomputeAsync(ticket.Id, ct);
```

Keep the audit-log write, `SaveChangesAsync`, version bump, and response unchanged.

- [ ] **Step 2: Build.**

Run: `dotnet build`
Expected: 0 errors (note: `rc` / `IRoundingConfig` may now be unused in the handler — remove the unused ctor param if the compiler warns, and update its DI usage/tests).

- [ ] **Step 3: Run discount tests.**

Run: `dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj --filter "FullyQualifiedName~Discount"`
Expected: PASS (adjust any exact-amount assertion to `BeApproximately(..., 1m)` if it shifts by a rounding unit).

- [ ] **Step 4: Commit.**

```bash
git add src/Rpom.Application/Cashier/ApplyDiscountPolicy/ApplyDiscountPolicy.cs tests/Rpom.Application.Tests/
git commit -m "refactor(pricing): ApplyDiscountPolicy only attaches policy, recompute derives" --author="tuyetlangsa <longheo242@gmail.com>"
```

---

## Task 6: Simplify `SendOrder` auto-apply

Auto-apply selects the best auto policy and sets `DiscountPolicyId` only; recompute derives amounts. (Selection stays here — this is the one place re-selection is allowed.)

**Files:**
- Modify: `src/Rpom.Application/Cashier/SendOrder/SendOrder.cs:294-360`
- Test: `PricingIntegrationTests` auto-apply tests.

- [ ] **Step 1: Replace the apply tail of `TryAutoApplyDiscountAsync`.** After selecting `bestPolicy`/`bestEval`, set only the attachment and return true:

```csharp
            var ticketEntity = await db.Tickets.FirstAsync(t => t.Id == ticketId, ct);
            ticketEntity.DiscountPolicyId = bestPolicy.Id;
            // Percents derived by TicketRecomputeService; caller recomputes after this returns.
            return true;
```

Delete the percent-setting and fixed-distribution code that followed (the `ApplyPercent`-style block and any `DistributeFixed` call within SendOrder).

- [ ] **Step 2: Build.**

Run: `dotnet build`
Expected: 0 errors.

- [ ] **Step 3: Run the send/discount tests.**

Run: `dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj --filter "FullyQualifiedName~DiscountPercent_AutoApply|FullyQualifiedName~DiscountFixed_AutoApply"`
Expected: PASS (adjust exact-amount assertions to `BeApproximately(..., 1m)` as needed).

- [ ] **Step 4: Commit.**

```bash
git add src/Rpom.Application/Cashier/SendOrder/SendOrder.cs tests/Rpom.Application.Tests/
git commit -m "refactor(pricing): SendOrder auto-apply only attaches best policy" --author="tuyetlangsa <longheo242@gmail.com>"
```

---

## Task 7: Full suite + docs

**Files:**
- Modify: `CLAUDE.md` §12, §5
- Modify: `CHANGES.md`

- [ ] **Step 1: Run the full suite.**

Run: `dotnet test`
Expected: all green. Fix any remaining exact-amount discount assertion by switching to `BeApproximately(expected, 1m)` and re-running.

- [ ] **Step 2: Update `CLAUDE.md §12`** — replace the FIXED "distributed proportionally, last line absorbs rounding, Σ = exact policy value" bullet with: discount is percent-based; FIXED is re-derived as `fixedValue / currentSubtotal` on every recompute (attached policy only, no re-selection); rounded late once; net drift ≤ 1 unit. Update §5 to note discount-percent columns are `decimal(9,6)`.

- [ ] **Step 3: Update `CHANGES.md`** — add a section describing the percent discount engine (resolver, recompute re-derivation, precision widening, behavior change: discount removed when below threshold after refund/cancel).

- [ ] **Step 4: Commit.**

```bash
git add CLAUDE.md CHANGES.md
git commit -m "docs: percent-based discount engine (supersedes exact-amount in §12)" --author="tuyetlangsa <longheo242@gmail.com>"
```

---

## Self-Review notes

- **Spec coverage:** §4 model → Tasks 2,4. §5 schema → Task 1. §6 components → Tasks 3,4,5,6. §7 round-late → Task 3 (uses existing `Money.Round`). §9 cap≤100 → Task 2; net-negative cleanup → Task 4 Step 3. §11 docs → Task 7. §13.1 persist `decimal(9,6)` → Task 1. §13.2 re-check every recompute → Task 4.
- **Out of scope here (follow-up plans):** refund-line (SendOrder negative qty, spec §10) and merge/split build on this engine after it lands.
- **Type consistency:** `DiscountResolver.PolicySpec` / `Result` used identically in Tasks 2 and 4. `DiscountEvaluator.ConditionSpec` / `ItemBucket` reused unchanged.
- **Known limitation (documented §4):** recompute re-evaluates only the attached policy; it never auto-swaps to a different now-qualifying policy.
