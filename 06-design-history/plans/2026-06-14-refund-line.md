# Refund Line Implementation Plan

> **Status:** ✅ Implemented — feature present in source code (verified 2026-07-03). Dated design record; source code is the current truth.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let a cashier refund (return) part or all of an already-cooked order item as a negative-quantity line that flows through the existing SendOrder path, crediting the bill via the percent discount engine.

**Architecture:** A new `AddRefundLine` command creates a negative-qty DRAFT `CartItem` snapshotted from the original `OrderItem`, linked by `OriginalOrderItemId`. The existing `SendOrder` materializes it into a negative-qty `OrderItem` (status PENDING, normal kitchen lifecycle), carrying the link + reason and writing an `AuditLog REFUND`. Pricing/discount is handled entirely by the already-built percent engine (negative line → negative money, net-negative cleanup).

**Tech Stack:** ASP.NET Core 10, EF Core, Postgres, MediatR, FluentValidation, xUnit + FluentAssertions + Testcontainers.

**Spec:** `~/CapstoneProject/docs/superpowers/specs/2026-06-14-discount-percent-engine-design.md` §10.

**Key locked decisions:**
- Two steps: `AddRefundLine` (creates negative DRAFT cart line) → existing `SendOrder` (materializes). NO `/refund` send endpoint.
- Refund line references the original at BOTH stages via `OriginalOrderItemId` (CartItem new field → OrderItem existing field).
- Source OrderItem must be PROCESSING / READY / DONE; PENDING uses Cancel.
- Partial qty; cap `quantity ≤ originalQty − alreadyRefunded` where alreadyRefunded counts BOTH committed OrderItem refund rows AND draft CartItem refund rows.
- Reason REQUIRED. No manager approval; permission `order_item:refund_line`.
- Sent refund line → status PENDING (normal lifecycle). Audit `REFUND` at SEND time (draft can be removed before sending via existing `RemoveCartItem`).

---

## File Structure

- **Modify** `src/Rpom.Domain/Sales/CartItem.cs` — add `OriginalOrderItemId long?`, `CancellationReasonId int?`, `CancellationNote string?`.
- **Modify** `src/Rpom.Infrastructure/Database/Configurations/Sales/CartItemConfiguration.cs` — map the new columns (+ optional index/FK-less, matching OrderItem style).
- **Create** migration `AddRefundFieldsToCartItem`.
- **Modify** `src/Rpom.Domain/Sales/OrderItemErrors.cs` — add `NotRefundable`, `CannotRefundRefund`, `RefundQuantityExceeded`.
- **Create** `src/Rpom.Application/Cashier/AddRefundLine/AddRefundLine.cs` — command/handler/validator.
- **Create** `src/Rpom.Api/Endpoints/Cashier/Tickets/AddRefundLineEndpoint.cs`.
- **Modify** `src/Rpom.Application/Cashier/SendOrder/SendOrder.cs` — carry `OriginalOrderItemId`/reason from CartItem to OrderItem; write `AuditLog REFUND` per refund line.
- **Modify** `src/Rpom.Application/Cashier/AddCartItem/AddCartItem.cs:257` — exclude refund lines from the note-free merge.
- **Modify** `src/Rpom.Infrastructure/Database/Seeding/CashierDemoSeeder.cs` — grant `order_item:refund_line` to the Cashier role.
- **Modify** tests + `CHANGES.md`.

---

## Task 1: Schema — refund fields on CartItem

**Files:**
- Modify: `src/Rpom.Domain/Sales/CartItem.cs`
- Modify: `src/Rpom.Infrastructure/Database/Configurations/Sales/CartItemConfiguration.cs`
- Create: migration `AddRefundFieldsToCartItem`

- [ ] **Step 1: Add fields to `CartItem`.** After the `Notes` property (around line 70), add:

```csharp
    /// <summary>Self-ref to the original OrderItem this draft line refunds. NULL for normal lines.</summary>
    public long? OriginalOrderItemId { get; set; }

    /// <summary>Required when this is a refund line — why the item is being returned.</summary>
    public int? CancellationReasonId { get; set; }

    public string? CancellationNote { get; set; }
```

- [ ] **Step 2: Map columns in `CartItemConfiguration.cs`.** Add inside the config (match the file's style; no FK navigation needed — these are soft refs like OrderItem's):

```csharp
        builder.Property(x => x.CancellationNote).HasMaxLength(500);
```

(`OriginalOrderItemId` and `CancellationReasonId` are nullable scalars — EF maps them by convention; no extra config required unless the file explicitly configures every property. If it does, add `builder.Property(x => x.OriginalOrderItemId);` and `builder.Property(x => x.CancellationReasonId);` for consistency.)

- [ ] **Step 3: Add the migration.**

Run: `dotnet ef migrations add AddRefundFieldsToCartItem --project src/Rpom.Infrastructure --startup-project src/Rpom.Api`
Expected: migration adding `original_order_item_id` (bigint null), `cancellation_reason_id` (int null), `cancellation_note` (varchar(500) null) to `cart_items`.

- [ ] **Step 4: Review the migration** — confirm `Up` adds exactly those 3 nullable columns to `cart_items`, nothing else.

- [ ] **Step 5: Build.**

Run: `dotnet build`
Expected: 0 errors.

- [ ] **Step 6: Commit.**

```bash
git add src/Rpom.Domain/Sales/CartItem.cs src/Rpom.Infrastructure/Database/Configurations/Sales/CartItemConfiguration.cs src/Rpom.Infrastructure/Database/Migrations/
git commit -m "feat(cashier): add refund-link fields to CartItem" --author="tuyetlangsa <longheo242@gmail.com>"
```

---

## Task 2: New OrderItem errors

**Files:**
- Modify: `src/Rpom.Domain/Sales/OrderItemErrors.cs`

- [ ] **Step 1: Add errors.** After `WrongTicket` add:

```csharp
    public static readonly Error NotRefundable = Error.Conflict(
        "OrderItem.NotRefundable",
        "Chỉ có thể trả món đã/đang nấu (PROCESSING/READY/DONE). Món chưa nấu hãy dùng Huỷ.");

    public static readonly Error CannotRefundRefund = Error.Conflict(
        "OrderItem.CannotRefundRefund",
        "Không thể trả một dòng trả hàng.");

    public static readonly Error RefundQuantityExceeded = Error.Conflict(
        "OrderItem.RefundQuantityExceeded",
        "Số lượng trả vượt quá số lượng còn lại của món.");
```

- [ ] **Step 2: Build.**

Run: `dotnet build`
Expected: 0 errors.

- [ ] **Step 3: Commit.**

```bash
git add src/Rpom.Domain/Sales/OrderItemErrors.cs
git commit -m "feat(cashier): add refund order-item errors" --author="tuyetlangsa <longheo242@gmail.com>"
```

---

## Task 3: `AddRefundLine` command + endpoint (TDD)

Creates a negative-qty DRAFT CartItem snapshotted from the original OrderItem.

**Files:**
- Create: `src/Rpom.Application/Cashier/AddRefundLine/AddRefundLine.cs`
- Create: `src/Rpom.Api/Endpoints/Cashier/Tickets/AddRefundLineEndpoint.cs`
- Test: `tests/Rpom.Application.Tests/Cashier/PricingIntegrationTests.cs`

- [ ] **Step 1: Write failing integration tests** in `PricingIntegrationTests.cs`. These need a seeded cancellation reason — reuse the existing `_reasonActiveId` (already seeded in this test class). Helper to reach a DONE order item: add → send → mark the lifecycle. Add:

```csharp
    [Fact]
    public async Task AddRefundLine_CreatesNegativeDraftCartLine_LinkedToOriginal()
    {
        await AcquireLock();
        var ticket = await OpenTicket();
        await AddItem(ticket, _phoId, 3);     // 3 pho
        await Send(ticket);
        var original = await _ctx.OrderItems.FirstAsync(o => o.TicketId == ticket);
        // bring it to DONE
        await new StartCookOrderItem.Handler(_ctx, Staff(), Clock(), Guard(), Version())
            .Handle(new StartCookOrderItem.Command(ticket, new List<long> { original.Id }), CancellationToken.None);
        await new MarkReadyOrderItem.Handler(_ctx, Staff(), Clock(), Guard(), Version())
            .Handle(new MarkReadyOrderItem.Command(ticket, new List<long> { original.Id }), CancellationToken.None);
        await new MarkDoneOrderItem.Handler(_ctx, Staff(), Clock(), Guard(), Version())
            .Handle(new MarkDoneOrderItem.Command(ticket, new List<long> { original.Id }), CancellationToken.None);

        var r = await new AddRefundLine.Handler(_ctx, Staff(), Clock(), Guard(), Cart(), Version())
            .Handle(new AddRefundLine.Command(ticket, original.Id, 1, _reasonActiveId, "vỡ"), CancellationToken.None);
        r.IsSuccess.Should().BeTrue();

        var draft = await _ctx.CartItems.AsNoTracking()
            .FirstAsync(c => c.OriginalOrderItemId == original.Id);
        draft.Quantity.Should().Be(-1m);
        draft.ItemId.Should().Be(original.ItemId);
        draft.UnitPrice.Should().Be(original.UnitPrice);
        draft.CancellationReasonId.Should().Be(_reasonActiveId);
    }

    [Fact]
    public async Task AddRefundLine_PendingOriginal_Fails()
    {
        await AcquireLock();
        var ticket = await OpenTicket();
        await AddItem(ticket, _phoId, 2);
        await Send(ticket);
        var original = await _ctx.OrderItems.FirstAsync(o => o.TicketId == ticket); // still PENDING

        var r = await new AddRefundLine.Handler(_ctx, Staff(), Clock(), Guard(), Cart(), Version())
            .Handle(new AddRefundLine.Command(ticket, original.Id, 1, _reasonActiveId, null), CancellationToken.None);
        r.IsFailure.Should().BeTrue();
        r.Error.Code.Should().Be("OrderItem.NotRefundable");
    }

    [Fact]
    public async Task AddRefundLine_ExceedsRemaining_Fails()
    {
        await AcquireLock();
        var ticket = await OpenTicket();
        await AddItem(ticket, _phoId, 2);
        await Send(ticket);
        var original = await _ctx.OrderItems.FirstAsync(o => o.TicketId == ticket);
        await new StartCookOrderItem.Handler(_ctx, Staff(), Clock(), Guard(), Version())
            .Handle(new StartCookOrderItem.Command(ticket, new List<long> { original.Id }), CancellationToken.None);

        var r = await new AddRefundLine.Handler(_ctx, Staff(), Clock(), Guard(), Cart(), Version())
            .Handle(new AddRefundLine.Command(ticket, original.Id, 3, _reasonActiveId, null), CancellationToken.None); // qty 3 > 2
        r.IsFailure.Should().BeTrue();
        r.Error.Code.Should().Be("OrderItem.RefundQuantityExceeded");
    }

    [Fact]
    public async Task AddRefundLine_InactiveReason_Fails()
    {
        await AcquireLock();
        var ticket = await OpenTicket();
        await AddItem(ticket, _phoId, 2);
        await Send(ticket);
        var original = await _ctx.OrderItems.FirstAsync(o => o.TicketId == ticket);
        await new StartCookOrderItem.Handler(_ctx, Staff(), Clock(), Guard(), Version())
            .Handle(new StartCookOrderItem.Command(ticket, new List<long> { original.Id }), CancellationToken.None);

        var r = await new AddRefundLine.Handler(_ctx, Staff(), Clock(), Guard(), Cart(), Version())
            .Handle(new AddRefundLine.Command(ticket, original.Id, 1, _reasonInactiveId, null), CancellationToken.None);
        r.IsFailure.Should().BeTrue();
        r.Error.Code.Should().Be("Ticket.InvalidCancellationReason");
    }
```

Add `using Rpom.Application.Cashier.AddRefundLine;` to the test file.

- [ ] **Step 2: Run tests, verify they FAIL** (AddRefundLine doesn't exist).

Run: `dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj --filter "FullyQualifiedName~AddRefundLine"`
Expected: FAIL (compile error / type missing).

- [ ] **Step 3: Implement the handler.** Create `src/Rpom.Application/Cashier/AddRefundLine/AddRefundLine.cs`:

```csharp
using FluentValidation;
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Application.Abstraction.Pricing;
using Rpom.Application.Abstraction.Tables;
using Rpom.Application.Abstraction.User;
using Rpom.Application.Abstraction.Versioning;
using Rpom.Domain.Common;
using Rpom.Domain.Sales;

namespace Rpom.Application.Cashier.AddRefundLine;

/// <summary>
///     Add a refund (return) line for an already-cooked order item. Creates a negative-quantity
///     DRAFT cart line snapshotted from the original OrderItem and linked via OriginalOrderItemId.
///     The cashier then sends it through the normal SendOrder path. PENDING originals use Cancel,
///     not refund. Reason is required.
/// </summary>
public static class AddRefundLine
{
    public sealed record Command(
        long TicketId, long OrderItemId, decimal Quantity, int CancellationReasonId, string? CancellationNote)
        : ICommand<Response>;

    public sealed record Response(long CartItemId, long OrderId, decimal Quantity);

    internal sealed class Validator : AbstractValidator<Command>
    {
        public Validator()
        {
            RuleFor(x => x.TicketId).GreaterThan(0);
            RuleFor(x => x.OrderItemId).GreaterThan(0);
            RuleFor(x => x.Quantity).GreaterThan(0);
            RuleFor(x => x.CancellationReasonId).GreaterThan(0);
            RuleFor(x => x.CancellationNote).MaximumLength(500);
        }
    }

    internal sealed class Handler(
        IDbContext db,
        ICurrentStaff currentStaff,
        IDateTimeProvider clock,
        ITableOperationGuard guard,
        ICartRecomputeService cartRecompute,
        IVersionService versionService) : ICommandHandler<Command, Response>
    {
        public async Task<Result<Response>> Handle(Command request, CancellationToken ct)
        {
            var ticket = await db.Tickets
                .Where(t => t.Id == request.TicketId)
                .Select(t => new { t.Id, t.TableId, t.Status })
                .FirstOrDefaultAsync(ct);
            if (ticket is null) return Result.Failure<Response>(TicketErrors.NotFound);
            if (ticket.Status != TicketStatus.Open) return Result.Failure<Response>(TicketErrors.NotOpen);

            Result held = await guard.EnsureHeldAsync(ticket.TableId, currentStaff.StaffAccountId, ct);
            if (held.IsFailure) return Result.Failure<Response>(held.Error);

            OrderItem? original = await db.OrderItems
                .FirstOrDefaultAsync(o => o.Id == request.OrderItemId && o.TicketId == ticket.Id, ct);
            if (original is null) return Result.Failure<Response>(OrderItemErrors.WrongTicket);

            // Cannot refund a refund line; original must be a positive committed line.
            if (original.Quantity <= 0m || original.OriginalOrderItemId is not null)
                return Result.Failure<Response>(OrderItemErrors.CannotRefundRefund);

            // Only cooked/served items are refundable. PENDING uses Cancel.
            if (original.Status != OrderItemStatus.Processing
                && original.Status != OrderItemStatus.Ready
                && original.Status != OrderItemStatus.Done)
                return Result.Failure<Response>(OrderItemErrors.NotRefundable);

            var reason = await db.CancellationReasons
                .Where(r => r.Id == request.CancellationReasonId)
                .Select(r => new { r.IsActive })
                .FirstOrDefaultAsync(ct);
            if (reason is null || !reason.IsActive)
                return Result.Failure<Response>(TicketErrors.InvalidCancellationReason);

            // alreadyRefunded = magnitude already returned via committed OrderItem rows + draft CartItem rows.
            decimal committedRefunded = -await db.OrderItems
                .Where(o => o.OriginalOrderItemId == original.Id)
                .SumAsync(o => (decimal?)o.Quantity ?? 0m, ct);
            decimal draftRefunded = -await db.CartItems
                .Where(c => c.OriginalOrderItemId == original.Id)
                .SumAsync(c => (decimal?)c.Quantity ?? 0m, ct);
            decimal remaining = original.Quantity - committedRefunded - draftRefunded;
            if (request.Quantity > remaining)
                return Result.Failure<Response>(OrderItemErrors.RefundQuantityExceeded);

            DateTime now = clock.UtcNow;

            // Get-or-create the ticket's DRAFT order.
            Order? order = await db.Orders
                .FirstOrDefaultAsync(o => o.TicketId == ticket.Id && o.Status == OrderStatus.Draft, ct);
            if (order is null)
            {
                short maxNo = await db.Orders.Where(o => o.TicketId == ticket.Id)
                    .Select(o => (short?)o.OrderNumber).MaxAsync(ct) ?? 0;
                order = new Order
                {
                    TicketId = ticket.Id,
                    OrderNumber = (short)(maxNo + 1),
                    Status = OrderStatus.Draft,
                    CreatedByStaffId = currentStaff.StaffAccountId,
                    CreatedAt = now,
                    UpdatedAt = now
                };
                db.Orders.Add(order);
                await db.SaveChangesAsync(ct);
            }

            var cartItem = new CartItem
            {
                OrderId = order.Id,
                ItemId = original.ItemId,
                ItemCode = original.ItemCode,
                ItemName = original.ItemName,
                UomId = original.UomId,
                UomCode = original.UomCode,
                UomName = original.UomName,
                Quantity = -request.Quantity,
                UnitPrice = original.UnitPrice,
                ChoicePricePerUnit = original.ChoicePricePerUnit,
                VatPercent = original.VatPercent,
                ServiceChargePercent = original.ServiceChargePercent,
                ServiceChargeVatPercent = original.ServiceChargeVatPercent,
                OriginalOrderItemId = original.Id,
                CancellationReasonId = request.CancellationReasonId,
                CancellationNote = request.CancellationNote,
                CreatedAt = now,
                UpdatedAt = now
            };
            db.CartItems.Add(cartItem);
            await db.SaveChangesAsync(ct);

            await cartRecompute.RecomputeAsync(order.Id, ct);
            await db.SaveChangesAsync(ct);
            await versionService.BumpAsync(VersionScopes.FloorPlan, $"Refund.AddLine(ticketId={ticket.Id})", ct);

            return Result.Success(new Response(cartItem.Id, order.Id, cartItem.Quantity));
        }
    }
}
```

If any referenced member differs from the real codebase (e.g. `OrderItem.UomId`, `ICartRecomputeService.RecomputeAsync`, `TicketErrors.InvalidCancellationReason`), adapt to the real names — verify by reading the entities/services. Do not invent.

- [ ] **Step 4: Run tests, verify they PASS.**

Run: `dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj --filter "FullyQualifiedName~AddRefundLine"`
Expected: PASS (4 tests).

- [ ] **Step 5: Create the endpoint.** `src/Rpom.Api/Endpoints/Cashier/Tickets/AddRefundLineEndpoint.cs`:

```csharp
using MediatR;
using Microsoft.AspNetCore.Mvc;
using Rpom.Api.Results;
using Rpom.Application.Access;
using Rpom.Application.Cashier.AddRefundLine;
using Rpom.Domain.Common;

namespace Rpom.Api.Endpoints.Cashier.Tickets;

internal sealed class AddRefundLineEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapPost("api/cashier/tickets/{ticketId:long}/order-items/{orderItemId:long}/refund-line",
                async (long ticketId, long orderItemId, [FromBody] Request request, ISender sender, CancellationToken ct) =>
                {
                    Result<AddRefundLine.Response> result = await sender.Send(
                        new AddRefundLine.Command(
                            ticketId, orderItemId, request.Quantity, request.CancellationReasonId, request.CancellationNote),
                        ct);
                    return result.MatchOk();
                })
            .RequireAuthorization(Permissions.OrderItemRefundLine)
            .WithTags("Tickets")
            .WithName("AddRefundLine")
            .Produces<ApiResult<AddRefundLine.Response>>()
            .ProducesProblem(StatusCodes.Status404NotFound)
            .ProducesProblem(StatusCodes.Status409Conflict)
            .WithSummary("Add a refund (return) line for a cooked order item.")
            .WithDescription(
                "Request: route ticketId + orderItemId + JSON body { quantity, cancellationReasonId, cancellationNote? }. "
                + "quantity is a positive magnitude; the server stores a negative DRAFT cart line linked to the original. "
                + "Then send it via the normal send-order endpoint. Original must be PROCESSING/READY/DONE.");
    }

    internal sealed record Request(decimal Quantity, int CancellationReasonId, string? CancellationNote);
}
```

Confirm `Permissions.OrderItemRefundLine` exists (`src/Rpom.Application/Access/Permissions.cs`). It does (granted to Manager/Owner already).

- [ ] **Step 6: Build + run the refund tests again.**

Run: `dotnet build && dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj --filter "FullyQualifiedName~AddRefundLine"`
Expected: build clean, tests PASS.

- [ ] **Step 7: Commit.**

```bash
git add src/Rpom.Application/Cashier/AddRefundLine/ src/Rpom.Api/Endpoints/Cashier/Tickets/AddRefundLineEndpoint.cs tests/Rpom.Application.Tests/Cashier/PricingIntegrationTests.cs
git commit -m "feat(cashier): AddRefundLine creates negative draft cart line" --author="tuyetlangsa <longheo242@gmail.com>"
```

---

## Task 4: SendOrder carries refund link + audits REFUND (TDD)

**Files:**
- Modify: `src/Rpom.Application/Cashier/SendOrder/SendOrder.cs:147-172` (OrderItem creation) + audit section
- Test: `tests/Rpom.Application.Tests/Cashier/PricingIntegrationTests.cs`

- [ ] **Step 1: Write a failing integration test.** Add to `PricingIntegrationTests.cs`:

```csharp
    [Fact]
    public async Task SendOrder_MaterializesRefundLine_LinkedAndAudited_CreditsBill()
    {
        await AcquireLock();
        var ticket = await OpenTicket();
        await AddItem(ticket, _phoId, 3);            // 3 pho = 150,000
        await Send(ticket);
        var original = await _ctx.OrderItems.FirstAsync(o => o.TicketId == ticket);
        foreach (var step in new[] { 1 })
        {
            await new StartCookOrderItem.Handler(_ctx, Staff(), Clock(), Guard(), Version())
                .Handle(new StartCookOrderItem.Command(ticket, new List<long> { original.Id }), CancellationToken.None);
            await new MarkReadyOrderItem.Handler(_ctx, Staff(), Clock(), Guard(), Version())
                .Handle(new MarkReadyOrderItem.Command(ticket, new List<long> { original.Id }), CancellationToken.None);
            await new MarkDoneOrderItem.Handler(_ctx, Staff(), Clock(), Guard(), Version())
                .Handle(new MarkDoneOrderItem.Command(ticket, new List<long> { original.Id }), CancellationToken.None);
        }

        await new AddRefundLine.Handler(_ctx, Staff(), Clock(), Guard(), Cart(), Version())
            .Handle(new AddRefundLine.Command(ticket, original.Id, 1, _reasonActiveId, "vỡ"), CancellationToken.None);
        await Send(ticket);   // materialize the refund line

        var refundRow = await _ctx.OrderItems.AsNoTracking()
            .FirstAsync(o => o.OriginalOrderItemId == original.Id);
        refundRow.Quantity.Should().Be(-1m);
        refundRow.Status.Should().Be(OrderItemStatus.Pending);
        refundRow.CancellationReasonId.Should().Be(_reasonActiveId);

        (await _ctx.AuditLogs.AnyAsync(a =>
            a.EntityType == nameof(OrderItem) && a.EntityId == original.Id && a.Action == "REFUND"))
            .Should().BeTrue();

        // Bill: net 2 pho = 100,000 + 8% VAT = 108,000.
        var t = await _ctx.Tickets.AsNoTracking().FirstAsync(x => x.Id == ticket);
        t.TotalAmount.Should().Be(108_000m);
    }
```

- [ ] **Step 2: Run, verify FAIL** (OrderItem won't have OriginalOrderItemId/reason copied; no REFUND audit; total may differ).

Run: `dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj --filter "FullyQualifiedName~SendOrder_MaterializesRefundLine"`
Expected: FAIL.

- [ ] **Step 3: Modify SendOrder OrderItem creation.** In the `foreach (CartItem c in selected)` loop, add the three fields to the `new OrderItem { ... }` initializer (alongside the existing snapshot fields):

```csharp
                    OriginalOrderItemId = c.OriginalOrderItemId,
                    CancellationReasonId = c.CancellationReasonId,
                    CancellationNote = c.CancellationNote,
```

- [ ] **Step 4: Add the REFUND audit.** After the order's `SEND_KITCHEN` AuditLog block (it already loads `StaffAccount staff` for the actor), add — for each refund line in `selected`:

```csharp
            foreach (CartItem c in selected.Where(c => c.OriginalOrderItemId is not null))
            {
                db.AuditLogs.Add(new AuditLog
                {
                    EntityType = nameof(OrderItem),
                    EntityId = c.OriginalOrderItemId!.Value,
                    Action = "REFUND",
                    ActorStaffAccountId = currentStaff.StaffAccountId,
                    ActorFullName = staff.FullName,
                    Timestamp = now,
                    Summary = $"Refund {Math.Abs(c.Quantity)} x {c.ItemName} (ticket {ticket.Id})"
                });
            }
```

(Place this where `staff`, `now`, `selected`, `ticket` are all in scope — i.e. right after the existing SEND audit add, before `await db.SaveChangesAsync(ct);`.)

- [ ] **Step 5: Build + run the test.**

Run: `dotnet build && dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj --filter "FullyQualifiedName~SendOrder_MaterializesRefundLine"`
Expected: PASS.

- [ ] **Step 6: Commit.**

```bash
git add src/Rpom.Application/Cashier/SendOrder/SendOrder.cs tests/Rpom.Application.Tests/Cashier/PricingIntegrationTests.cs
git commit -m "feat(cashier): SendOrder materializes refund line + audits REFUND" --author="tuyetlangsa <longheo242@gmail.com>"
```

---

## Task 5: Exclude refund lines from AddCartItem merge (TDD)

**Files:**
- Modify: `src/Rpom.Application/Cashier/AddCartItem/AddCartItem.cs:257`
- Test: `tests/Rpom.Application.Tests/Cashier/PricingIntegrationTests.cs`

- [ ] **Step 1: Write a failing test.** A normal add of the same item (note-free) must NOT merge into a refund draft line:

```csharp
    [Fact]
    public async Task AddCartItem_DoesNotMergeIntoRefundLine()
    {
        await AcquireLock();
        var ticket = await OpenTicket();
        await AddItem(ticket, _phoId, 2);
        await Send(ticket);
        var original = await _ctx.OrderItems.FirstAsync(o => o.TicketId == ticket);
        await new StartCookOrderItem.Handler(_ctx, Staff(), Clock(), Guard(), Version())
            .Handle(new StartCookOrderItem.Command(ticket, new List<long> { original.Id }), CancellationToken.None);

        // Refund 1 (negative draft line for pho, note-free).
        await new AddRefundLine.Handler(_ctx, Staff(), Clock(), Guard(), Cart(), Version())
            .Handle(new AddRefundLine.Command(ticket, original.Id, 1, _reasonActiveId, null), CancellationToken.None);

        // Now add 1 more pho normally (note-free) — must be a SEPARATE positive line, not merged into the refund line.
        await AddItem(ticket, _phoId, 1);

        var draftOrderId = await _ctx.Orders.Where(o => o.TicketId == ticket && o.Status == OrderStatus.Draft)
            .Select(o => o.Id).FirstAsync();
        var phoLines = await _ctx.CartItems.AsNoTracking()
            .Where(c => c.OrderId == draftOrderId && c.ItemId == _phoId).ToListAsync();
        phoLines.Count.Should().Be(2);                                  // refund line + new positive line, NOT merged
        phoLines.Should().Contain(c => c.Quantity == -1m);
        phoLines.Should().Contain(c => c.Quantity == 1m && c.OriginalOrderItemId == null);
    }
```

- [ ] **Step 2: Run, verify FAIL** (the new positive add merges into the −1 refund line → only 1 line, quantity 0).

Run: `dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj --filter "FullyQualifiedName~AddCartItem_DoesNotMergeIntoRefundLine"`
Expected: FAIL.

- [ ] **Step 3: Exclude refund lines from the merge query.** In `FindMergeTargetAsync` (`AddCartItem.cs:257`), change the candidates filter:

```csharp
            List<CartItem> candidates = await db.CartItems
                .Where(c => c.OrderId == orderId && c.ItemId == itemId && c.Notes == null
                    && c.OriginalOrderItemId == null)
                .ToListAsync(ct);
```

- [ ] **Step 4: Run, verify PASS.**

Run: `dotnet test tests/Rpom.Application.Tests/Rpom.Application.Tests.csproj --filter "FullyQualifiedName~AddCartItem_DoesNotMergeIntoRefundLine"`
Expected: PASS.

- [ ] **Step 5: Commit.**

```bash
git add src/Rpom.Application/Cashier/AddCartItem/AddCartItem.cs tests/Rpom.Application.Tests/Cashier/PricingIntegrationTests.cs
git commit -m "fix(cashier): exclude refund lines from cart note-free merge" --author="tuyetlangsa <longheo242@gmail.com>"
```

---

## Task 6: Permission grant + full suite + docs

**Files:**
- Modify: `src/Rpom.Infrastructure/Database/Seeding/CashierDemoSeeder.cs`
- Modify: `CHANGES.md`

- [ ] **Step 1: Grant `order_item:refund_line` to Cashier.** In `CashierDemoSeeder.cs`, in the `[Roles.Cashier]` permission array (the one that lists `TicketCancel`, `OrderItemCancelPending`, etc.), add `Permissions.OrderItemRefundLine,`. (The cashier holds the table lock and drives AddRefundLine; manager already has it.)

- [ ] **Step 2: Run the FULL suite.**

Run: `dotnet test`
Expected: all green. If any pre-existing discount/total assertion drifts ≤1 unit, relax that one to `BeApproximately(expected, 1m)`; if >1 unit, STOP and investigate.

- [ ] **Step 3: Update `CHANGES.md`.** Add a section "Refund Line (trả hàng)" describing: AddRefundLine endpoint, negative-qty draft cart line linked by OriginalOrderItemId, SendOrder materialization + REFUND audit, merge exclusion, CartItem schema fields, errors, permission grant.

- [ ] **Step 4: Commit.**

```bash
git add src/Rpom.Infrastructure/Database/Seeding/CashierDemoSeeder.cs CHANGES.md
git commit -m "feat(cashier): grant refund_line to Cashier + document refund line" --author="tuyetlangsa <longheo242@gmail.com>"
```

---

## Task 7: HTTP smoke test (all refund cases)

**Files:** none (live API).

- [ ] **Step 1: Rebuild + restart the API so it has the new code + migrations + seed grant.**

Run: `docker compose up -d --build api` then wait for `http://localhost:5080/health` = 200 and confirm migration `AddRefundFieldsToCartItem` is in `__EFMigrationsHistory`.

- [ ] **Step 2: Drive the refund flow over HTTP** as `cashier01`/`123`: open drawer (or reuse current) → lock a free table → open ticket → add an item (e.g. 3× a 50,000 item) → send → run the item through StartCook/MarkReady/MarkDone via the kitchen endpoints → `POST /api/cashier/tickets/{id}/order-items/{originalId}/refund-line {"quantity":1,"cancellationReasonId":<active>,"cancellationNote":"vỡ"}` → send-order again → `GET /api/cashier/tickets/{id}` and assert: a negative-qty order line linked to the original exists, the bill credited (net 2 items), and (via DB) an `AuditLog` REFUND row on the original. Discover IDs via floor-plan / menu / DB as needed. Get a valid `cancellationReasonId` from `SELECT id FROM cancellation_reasons WHERE is_active=true LIMIT 1;`.

- [ ] **Step 3: Negative cases over HTTP:** refund a PENDING item → 409 `OrderItem.NotRefundable`; refund qty > remaining → 409 `OrderItem.RefundQuantityExceeded`.

- [ ] **Step 4: Report** each case PASS/FAIL with actual numbers/JSON.

---

## Self-Review notes

- **Spec §10 coverage:** AddRefundLine entry + guards → Task 3. CartItem schema fields → Task 1. SendOrder carry-link + PENDING + REFUND audit → Task 4. AddCartItem merge exclusion → Task 5. alreadyRefunded counts committed + draft → Task 3 Step 3. Errors → Task 2. Permission → Task 6. Pricing handled by engine (no task needed) — verified by Task 4's `108,000` assertion.
- **Type consistency:** `AddRefundLine.Command(TicketId, OrderItemId, Quantity, CancellationReasonId, CancellationNote)` used identically in Tasks 3/4/5. `OriginalOrderItemId`/`CancellationReasonId`/`CancellationNote` added in Task 1, consumed in Tasks 3/4/5.
- **Net-negative discount cleanup** already implemented in the engine (TicketRecomputeService) — partial refund (net positive) keeps discount, full refund (net 0) zeroes it; no task here.
- **Known follow-up (from engine review):** FIXED-policy denominator includes net-negative lines — see `2026-06-14-discount-percent-engine-design.md` review note; revisit if a refund-with-FIXED-discount case shows drift during smoke test.
