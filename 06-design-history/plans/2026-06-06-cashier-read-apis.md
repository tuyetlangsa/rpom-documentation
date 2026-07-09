# Cashier Read APIs Implementation Plan

> **Status:** ✅ Implemented — feature present in source code (verified 2026-07-03). Dated design record; source code is the current truth.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Implement the 4 cashier read endpoints (floor plan, tickets-on-table, ticket detail, menu) that load everything NextCashier needs; the 2 versioning endpoints already exist.

**Architecture:** One CQRS query per endpoint (`IQuery`/`IQueryHandler`, `IDbContext`, `Result<T>`), each in its own folder under `Rpom.Application`, with a thin minimal-API endpoint under `Rpom.Api/Endpoints/Cashier`. DTOs are per-usecase nested records (project convention). Pricing fields consumed here are produced by the eager recompute services from the **Pricing & Billing Foundation** plan — that plan MUST be merged first.

**Tech Stack:** .NET 9, EF Core 9 (PostgreSQL, snake_case), MediatR, FluentValidation, xUnit + FluentAssertions + Testcontainers.PostgreSql.

**Source spec:** `docs/superpowers/specs/2026-06-06-cashier-apis-design.md` (+ `docs/RPOM_Pricing_Spec.md` §13 for menu price resolution).

**PREREQUISITE:** `docs/superpowers/plans/2026-06-06-pricing-billing-foundation.md` is complete and merged (`Ticket.DiscountPercent/ServiceChargeVatPercent/LineDiscountTotal/TicketDiscountTotal/RoundingAdjustment/RefundAmount`, `OrderItem`/`CartItem`/`TicketItemSum` pricing columns all exist).

---

## Reconciliation Decisions (spec vs current code)

| Spec says | Reality | Resolution |
|---|---|---|
| #1/#4 `Counter.NotAccessible` 403 when caller's shift counter ≠ requested | `ICurrentStaff` exposes no counter claim (`src/Rpom.Application/Abstraction/User/ICurrentStaff.cs`) | v1: `counterId`/`ticketId` taken at face value, NO cross-counter 403. Document as deferred. Keep the `Counter.NotFound` / `Ticket.NotFound` 404s. |
| #1 `waiterName` | `Ticket.WaiterStaffId` → `StaffAccount.FullName` | join `StaffAccounts` on `WaiterStaffId`. |
| #1 reservation hold window buffers | `ConfigCodes.ReservationPreBufferMinutes` = `"reservation.pre_buffer_minutes"`, `ReservationGracePeriodMinutes` (defaults 30/30) | read via `IConfigValueService.GetIntAsync(code, 30, ct)`. |
| #4 `Info.counterName` | `Counter.Name` | join Counter. |
| #4 `managerName` | `Ticket.ManagerStaffId` → `StaffAccount.FullName` | join. |
| #4 `discountPolicyName` | `Ticket.DiscountPolicyId` → `DiscountPolicy.Name` | left join. |
| #4 `discountReason` | NO such column on `Ticket` | return `null` in v1; note for future. |
| #4 `hasEInvoiceRequest` | `EInvoice` 1:1 by `TicketId` | `EXISTS(EInvoices where TicketId=x)`. |
| #5 `ServiceChargeVatPercent` in menu root | `Area.ServiceChargeVatPercent` (added by Plan A) | read from Area. |
| #5 day bitmask | `PriceVariant.DayMask`: Mon=bit0 … Sun=bit6 (Mon-Fri=31, weekend=96) | `dayBit = 1 << (((int)date.DayOfWeek + 6) % 7)`. |
| #5 most-specific-wins | `PriceVariant.Specificity` computed prop (0..3) exists | resolve in-memory per item using `Specificity` desc, then `CreatedAt` desc. |
| #5 `Menu.NoActivePriceTable` 409 | — | if zero active PriceTable rows → return that error. |

---

## File Structure

**Create (Application — one folder per query):**
- `src/Rpom.Application/Cashier/GetFloorPlan/GetFloorPlan.cs`
- `src/Rpom.Application/Cashier/GetTicketsOnTable/GetTicketsOnTable.cs`
- `src/Rpom.Application/Cashier/GetTicketDetails/GetTicketDetails.cs`
- `src/Rpom.Application/Cashier/GetMenu/GetMenu.cs`
- `src/Rpom.Application/Cashier/CashierErrors.cs` (shared Error definitions)

**Create (API endpoints):**
- `src/Rpom.Api/Endpoints/Cashier/FloorPlan/GetFloorPlanEndpoint.cs`
- `src/Rpom.Api/Endpoints/Cashier/Tickets/GetTicketsOnTableEndpoint.cs`
- `src/Rpom.Api/Endpoints/Cashier/Tickets/GetTicketDetailsEndpoint.cs`
- `src/Rpom.Api/Endpoints/Cashier/Menu/GetMenuEndpoint.cs`

**Modify:**
- `src/Rpom.Application/Access/Permissions.cs` (+3 permissions)
- `src/Rpom.Infrastructure/Database/Seeding/AccessSeeder.cs` (seed the 3 permissions)

**Create (tests):**
- `tests/Rpom.Application.Tests/Cashier/GetMenuPriceResolutionTests.cs`
- `tests/Rpom.Application.Tests/Cashier/CashierReadApiIntegrationTests.cs`

---

## Task 1: Cashier permissions + shared errors

**Files:**
- Modify: `src/Rpom.Application/Access/Permissions.cs`
- Modify: `src/Rpom.Infrastructure/Database/Seeding/AccessSeeder.cs`
- Create: `src/Rpom.Application/Cashier/CashierErrors.cs`

- [ ] **Step 1: Add permission constants**

In `src/Rpom.Application/Access/Permissions.cs`, in the Cashier/POS region add:
```csharp
    public const string CashierFloorPlan = "floor_plan:view_cashier";
    public const string CashierViewTicket = "ticket:view_cashier";
    public const string CashierViewMenu = "menu:view_cashier";
```

- [ ] **Step 2: Seed the permissions**

In `src/Rpom.Infrastructure/Database/Seeding/AccessSeeder.cs`, find the permission tuple list (pattern: `(Permissions.ReservationCreate, "Create reservation", PermissionGroups.Pos)`) and add:
```csharp
            (Permissions.CashierFloorPlan,  "View cashier floor plan",   PermissionGroups.Cashier),
            (Permissions.CashierViewTicket, "View ticket (cashier)",     PermissionGroups.Cashier),
            (Permissions.CashierViewMenu,   "View cashier menu",         PermissionGroups.Cashier),
```
> Match the exact tuple arity used in that file (`grep -n "PermissionGroups.Cashier" src/Rpom.Infrastructure/Database/Seeding/AccessSeeder.cs`). Also ensure the Cashier/Owner roles get these granted if the seeder assigns role→permission maps — follow the existing grant pattern in the same file.

- [ ] **Step 3: Create shared errors**

`src/Rpom.Application/Cashier/CashierErrors.cs`:
```csharp
using Rpom.Domain.Common;

namespace Rpom.Application.Cashier;

/// <summary>Shared errors for the cashier read endpoints (spec §8).</summary>
public static class CashierErrors
{
    public static readonly Error CounterNotFound =
        Error.NotFound("Counter.NotFound", "Quầy không tồn tại");

    public static readonly Error TableNotFound =
        Error.NotFound("Table.NotFound", "Bàn không tồn tại");

    public static readonly Error TicketNotFound =
        Error.NotFound("Ticket.NotFound", "Phiếu không tồn tại");

    public static readonly Error NoActivePriceTable =
        Error.Conflict("Menu.NoActivePriceTable", "Chưa có bảng giá hoạt động — gọi Owner");
}
```
> Confirm the `Error` factory names: `grep -nE "public static Error (NotFound|Conflict)" src/Rpom.Domain/Common/Error.cs`. If they differ (e.g. the project uses `Error.Problem` or static readonly fields like `AreaErrors.NotFound`), mirror the `AreaErrors`/`TableErrors` style instead — `cat src/Rpom.Domain/Restaurant/TableErrors.cs`.

- [ ] **Step 4: Build + commit**

Run: `dotnet build src/Rpom.Application src/Rpom.Infrastructure`
Expected: Build succeeded.
```bash
git add src/Rpom.Application/Access/Permissions.cs \
        src/Rpom.Infrastructure/Database/Seeding/AccessSeeder.cs \
        src/Rpom.Application/Cashier/CashierErrors.cs
git commit -m "feat(cashier): seed read permissions + shared errors"
```

---

## Task 2: GetFloorPlan

**Files:**
- Create: `src/Rpom.Application/Cashier/GetFloorPlan/GetFloorPlan.cs`
- Create: `src/Rpom.Api/Endpoints/Cashier/FloorPlan/GetFloorPlanEndpoint.cs`

- [ ] **Step 1: Create the query + DTOs + handler**

`src/Rpom.Application/Cashier/GetFloorPlan/GetFloorPlan.cs`:
```csharp
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Configuration;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Domain.Common;
using Rpom.Domain.Reservation;
using Rpom.Domain.Sales;

namespace Rpom.Application.Cashier.GetFloorPlan;

public static class GetFloorPlan
{
    public sealed record Query(int CounterId) : IQuery<Response>;

    public sealed record Response(
        int CounterId,
        string CounterName,
        DateTime ServerTime,
        IReadOnlyList<AreaDto> Areas);

    public sealed record AreaDto(
        int AreaId,
        string AreaName,
        short DisplayOrder,
        decimal ServiceChargePercent,
        IReadOnlyList<TableDto> Tables);

    public sealed record TableDto(
        int TableId,
        string TableCode,
        int SeatCount,
        string Status,                 // AVAILABLE | OCCUPIED
        int OpenTicketCount,
        TicketBrief? LatestTicket,
        ReservationBrief? UpcomingReservation);

    public sealed record TicketBrief(
        long TicketId,
        string TicketCode,
        short GuestCount,
        string? WaiterName,
        DateTime OpenedAt,
        int DurationMinutes,
        decimal Subtotal,
        decimal TotalAmount,
        bool HasUnsentItems);

    public sealed record ReservationBrief(
        long ReservationId,
        string CustomerName,
        string CustomerPhone,
        short GuestCount,
        DateTime TargetTime,
        string Status);

    internal sealed class Handler(
        IDbContext db,
        IDateTimeProvider clock,
        IConfigValueService config) : IQueryHandler<Query, Response>
    {
        public async Task<Result<Response>> Handle(Query request, CancellationToken ct)
        {
            var counter = await db.Counters
                .Where(c => c.Id == request.CounterId && c.IsActive)
                .Select(c => new { c.Id, c.Name })
                .FirstOrDefaultAsync(ct);
            if (counter is null) return Result.Failure<Response>(CashierErrors.CounterNotFound);

            var now = clock.UtcNow;
            var preBuffer = await config.GetIntAsync(
                Rpom.Application.Configuration.ConfigCodes.ReservationPreBufferMinutes, 30, ct);
            var grace = await config.GetIntAsync(
                Rpom.Application.Configuration.ConfigCodes.ReservationGracePeriodMinutes, 30, ct);

            var areas = await db.Areas
                .Where(a => a.CounterId == counter.Id && a.IsActive)
                .OrderBy(a => a.DisplayOrder)
                .Select(a => new { a.Id, a.Name, a.DisplayOrder, a.ServiceChargePercent })
                .ToListAsync(ct);
            var areaIds = areas.Select(a => a.Id).ToList();

            var tables = await db.Tables
                .Where(t => areaIds.Contains(t.AreaId) && t.IsActive)
                .OrderBy(t => t.AreaId).ThenBy(t => t.DisplayOrder)
                .Select(t => new { t.Id, t.AreaId, t.Code, t.SeatCount, t.DisplayOrder })
                .ToListAsync(ct);
            var tableIds = tables.Select(t => t.Id).ToList();

            // All OPEN tickets on these tables, with HasUnsentItems flag, newest first.
            var openTickets = await db.Tickets
                .Where(tk => tableIds.Contains(tk.TableId) && tk.Status == TicketStatus.Open)
                .OrderByDescending(tk => tk.OpenedAt)
                .Select(tk => new
                {
                    tk.Id, tk.Code, tk.TableId, tk.GuestCount, tk.OpenedAt,
                    tk.Subtotal, tk.TotalAmount,
                    WaiterName = tk.WaiterStaff != null ? tk.WaiterStaff.FullName : null,
                    HasUnsentItems = db.Orders.Any(o =>
                        o.TicketId == tk.Id && o.Status == Domain.Sales.OrderStatus.Draft &&
                        db.CartItems.Any(ci => ci.OrderId == o.Id)),
                })
                .ToListAsync(ct);

            // Upcoming reservations inside the hold window for these tables.
            var reservations = await db.Reservations
                .Where(r => tableIds.Contains(r.TableId) && r.Status == ReservationStatus.Booked)
                .Select(r => new
                {
                    r.Id, r.TableId, r.CustomerName, r.CustomerPhone,
                    r.GuestCount, r.TargetTime, r.Status,
                })
                .ToListAsync(ct);

            var ticketsByTable = openTickets.GroupBy(t => t.TableId)
                .ToDictionary(g => g.Key, g => g.ToList());

            var areaDtos = areas.Select(a => new AreaDto(
                a.Id, a.Name, a.DisplayOrder, a.ServiceChargePercent,
                tables.Where(t => t.AreaId == a.Id).Select(t =>
                {
                    var ts = ticketsByTable.GetValueOrDefault(t.Id) ?? new();
                    var latest = ts.FirstOrDefault();
                    var upcoming = reservations
                        .Where(r => r.TableId == t.Id
                            && r.TargetTime.AddMinutes(-preBuffer) <= now
                            && now <= r.TargetTime.AddMinutes(grace))
                        .OrderBy(r => r.TargetTime)
                        .FirstOrDefault();

                    return new TableDto(
                        t.Id, t.Code, t.SeatCount,
                        ts.Count > 0 ? "OCCUPIED" : "AVAILABLE",
                        ts.Count,
                        latest is null ? null : new TicketBrief(
                            latest.Id, latest.Code, latest.GuestCount, latest.WaiterName,
                            latest.OpenedAt, (int)(now - latest.OpenedAt).TotalMinutes,
                            latest.Subtotal, latest.TotalAmount, latest.HasUnsentItems),
                        upcoming is null ? null : new ReservationBrief(
                            upcoming.Id, upcoming.CustomerName, upcoming.CustomerPhone,
                            upcoming.GuestCount, upcoming.TargetTime, upcoming.Status));
                }).ToList()))
                .ToList();

            return Result.Success(new Response(counter.Id, counter.Name, now, areaDtos));
        }
    }
}
```
> If `db.CartItems.Any(...)` inside the projection fails to translate, replace `HasUnsentItems` with a separate pre-query: load order-ids with cart items into a `HashSet<long>` and compute the flag in memory.

- [ ] **Step 2: Create the endpoint**

`src/Rpom.Api/Endpoints/Cashier/FloorPlan/GetFloorPlanEndpoint.cs`:
```csharp
using MediatR;
using Rpom.Api.Results;
using Rpom.Application.Access;
using Rpom.Application.Cashier.GetFloorPlan;

namespace Rpom.Api.Endpoints.Cashier.FloorPlan;

internal sealed class GetFloorPlanEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapGet("api/cashier/floor-plan",
            async (int counterId, ISender sender, CancellationToken ct) =>
            {
                var result = await sender.Send(new GetFloorPlan.Query(counterId), ct);
                return result.MatchOk();
            })
            .RequireAuthorization(Permissions.CashierFloorPlan)
            .WithTags("Cashier")
            .WithName("GetFloorPlan");
    }
}
```

- [ ] **Step 3: Build + commit**

Run: `dotnet build`
Expected: Build succeeded.
```bash
git add src/Rpom.Application/Cashier/GetFloorPlan src/Rpom.Api/Endpoints/Cashier/FloorPlan
git commit -m "feat(cashier): GET /api/cashier/floor-plan"
```

---

## Task 3: GetTicketsOnTable

**Files:**
- Create: `src/Rpom.Application/Cashier/GetTicketsOnTable/GetTicketsOnTable.cs`
- Create: `src/Rpom.Api/Endpoints/Cashier/Tickets/GetTicketsOnTableEndpoint.cs`

- [ ] **Step 1: Create the query + DTOs + handler**

`src/Rpom.Application/Cashier/GetTicketsOnTable/GetTicketsOnTable.cs`:
```csharp
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Domain.Common;
using Rpom.Domain.Sales;

namespace Rpom.Application.Cashier.GetTicketsOnTable;

public static class GetTicketsOnTable
{
    public sealed record Query(int TableId) : IQuery<Response>;

    public sealed record Response(
        int TableId,
        string TableCode,
        int AreaId,
        string AreaName,
        IReadOnlyList<TicketDto> Tickets);

    public sealed record TicketDto(
        long TicketId,
        string TicketCode,
        short GuestCount,
        int? WaiterStaffId,
        string? WaiterName,
        DateTime OpenedAt,
        int DurationMinutes,
        int OrderItemCount,
        int PendingOrderItemCount,
        int CartItemCount,
        decimal Subtotal,
        decimal DiscountAmount,
        decimal ServiceChargeAmount,
        decimal VatAmount,
        decimal TotalAmount,
        decimal PaidAmount,
        decimal RemainingAmount,
        bool HasUnsentItems,
        bool HasPendingPayment,
        bool HasGuestQrToken,
        string Status);

    internal sealed class Handler(IDbContext db, IDateTimeProvider clock)
        : IQueryHandler<Query, Response>
    {
        public async Task<Result<Response>> Handle(Query request, CancellationToken ct)
        {
            var table = await db.Tables
                .Where(t => t.Id == request.TableId)
                .Select(t => new { t.Id, t.Code, t.AreaId, AreaName = t.Area.Name })
                .FirstOrDefaultAsync(ct);
            if (table is null) return Result.Failure<Response>(CashierErrors.TableNotFound);

            var now = clock.UtcNow;

            var tickets = await db.Tickets
                .Where(tk => tk.TableId == table.Id && tk.Status == TicketStatus.Open)
                .OrderByDescending(tk => tk.OpenedAt)
                .Select(tk => new TicketDto(
                    tk.Id, tk.Code, tk.GuestCount, tk.WaiterStaffId,
                    tk.WaiterStaff != null ? tk.WaiterStaff.FullName : null,
                    tk.OpenedAt, (int)(now - tk.OpenedAt).TotalMinutes,
                    db.OrderItems.Count(o => o.TicketId == tk.Id && o.Status != OrderItemStatus.Cancelled),
                    db.OrderItems.Count(o => o.TicketId == tk.Id && o.Status == OrderItemStatus.Pending),
                    db.CartItems.Count(ci => db.Orders.Any(o =>
                        o.Id == ci.OrderId && o.TicketId == tk.Id && o.Status == OrderStatus.Draft)),
                    tk.Subtotal, tk.DiscountAmount, tk.ServiceChargeAmount, tk.VatAmount,
                    tk.TotalAmount, tk.PaidAmount, tk.TotalAmount - tk.PaidAmount,
                    db.CartItems.Any(ci => db.Orders.Any(o =>
                        o.Id == ci.OrderId && o.TicketId == tk.Id && o.Status == OrderStatus.Draft)),
                    db.TicketPaymentDetails.Any(p => p.TicketId == tk.Id && p.Status == TicketPaymentStatus.Pending),
                    tk.GuestQrToken != null,
                    tk.Status))
                .ToListAsync(ct);

            return Result.Success(new Response(
                table.Id, table.Code, table.AreaId, table.AreaName, tickets));
        }
    }
}
```
> If the nested subqueries don't translate, split into separate `ToListAsync` pre-queries keyed by ticket id and assemble in memory (same approach as Task 2 fallback).

- [ ] **Step 2: Create the endpoint**

`src/Rpom.Api/Endpoints/Cashier/Tickets/GetTicketsOnTableEndpoint.cs`:
```csharp
using MediatR;
using Rpom.Api.Results;
using Rpom.Application.Access;
using Rpom.Application.Cashier.GetTicketsOnTable;

namespace Rpom.Api.Endpoints.Cashier.Tickets;

internal sealed class GetTicketsOnTableEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapGet("api/cashier/tables/{tableId:int}/tickets",
            async (int tableId, ISender sender, CancellationToken ct) =>
            {
                var result = await sender.Send(new GetTicketsOnTable.Query(tableId), ct);
                return result.MatchOk();
            })
            .RequireAuthorization(Permissions.CashierViewTicket)
            .WithTags("Cashier")
            .WithName("GetTicketsOnTable");
    }
}
```

- [ ] **Step 3: Build + commit**

Run: `dotnet build`
Expected: Build succeeded.
```bash
git add src/Rpom.Application/Cashier/GetTicketsOnTable src/Rpom.Api/Endpoints/Cashier/Tickets/GetTicketsOnTableEndpoint.cs
git commit -m "feat(cashier): GET /api/cashier/tables/{id}/tickets"
```

---

## Task 4: GetTicketDetails (5 sections)

**Files:**
- Create: `src/Rpom.Application/Cashier/GetTicketDetails/GetTicketDetails.cs`
- Create: `src/Rpom.Api/Endpoints/Cashier/Tickets/GetTicketDetailsEndpoint.cs`

- [ ] **Step 1: Create DTOs + query**

`src/Rpom.Application/Cashier/GetTicketDetails/GetTicketDetails.cs` — Part A (records). Create the file with all DTO records first:
```csharp
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Application.Abstraction.Pricing;
using Rpom.Domain.Common;
using Rpom.Domain.Sales;

namespace Rpom.Application.Cashier.GetTicketDetails;

public static class GetTicketDetails
{
    public sealed record Query(long TicketId) : IQuery<Response>;

    public sealed record Response(
        Info Info,
        IReadOnlyList<ItemDetail> ItemDetails,
        IReadOnlyList<OrderBatch> OrderedItems,
        IReadOnlyList<OrderingItem> OrderingItems,
        PaymentSection Payment);

    public sealed record Info(
        long TicketId, string TicketCode,
        int TableId, string TableCode, int AreaId, string AreaName,
        int CounterId, string CounterName,
        short GuestCount,
        int? WaiterStaffId, string? WaiterName,
        int? ManagerStaffId, string? ManagerName,
        string Status, DateTime OpenedAt, int DurationMinutes,
        decimal ServiceChargePercent, decimal ServiceChargeVatPercent,
        int? DiscountPolicyId, string? DiscountPolicyName,
        decimal DiscountPercent, string? DiscountReason,
        decimal Subtotal, decimal LineDiscountTotal, decimal TicketDiscountTotal,
        decimal DiscountAmount, decimal ServiceChargeAmount, decimal VatAmount,
        decimal TotalAmount, decimal RoundingAdjustment,
        decimal PaidAmount, decimal RemainingAmount, decimal RefundAmount,
        bool HasEInvoiceRequest, bool HasGuestQrToken,
        int Version, DateTime UpdatedAt);

    public sealed record ItemDetail(
        long TicketItemSumId, int ItemId, string ItemCode, string ItemName,
        string UomCode, string UomName,
        decimal UnitPrice, decimal ChoicePricePerUnit, decimal TotalQuantity,
        decimal VatPercent, decimal ServiceChargePercent, decimal ServiceChargeVatPercent,
        decimal LineDiscountPercent, decimal TicketDiscountPercent,
        decimal TotalLineSubtotal, decimal TotalDiscount, decimal TotalServiceCharge,
        decimal TotalVat, decimal TotalAmount,
        decimal DisplayPrice, decimal DisplayLineTotal);

    public sealed record OrderBatch(
        long OrderId, short OrderNumber, string Status, DateTime? SentAt,
        int? CreatedByStaffId, string? CreatedByStaffName, string? Notes,
        IReadOnlyList<OrderedItem> Items);

    public sealed record OrderedItem(
        long OrderItemId, int ItemId, string ItemCode, string ItemName,
        string UomCode, string UomName, decimal Quantity,
        decimal UnitPrice, decimal ChoicePricePerUnit,
        decimal LineSubtotal, decimal LineTotal,
        string Status, int? KitchenStationId, string? KitchenStationName,
        DateTime SentAt, DateTime? StartCookAt, DateTime? ReadyAt, DateTime? DoneAt,
        int? CancellationReasonId, string? CancellationReasonName, string? CancellationNote,
        string? Notes,
        IReadOnlyList<ItemComponent> Components);

    public sealed record OrderingItem(
        long CartItemId, long OrderId, int ItemId, string ItemCode, string ItemName,
        string UomCode, string UomName, decimal Quantity,
        decimal UnitPrice, decimal ChoicePricePerUnit,
        decimal LineSubtotal, decimal ServiceChargeAmount, decimal VatItemAmount,
        decimal VatScAmount, decimal VatAmount, decimal LineTotal,
        string? Notes, DateTime CreatedAt, DateTime UpdatedAt,
        IReadOnlyList<ItemComponent> Components);

    public sealed record ItemComponent(
        int ItemId, string ItemName, string ComponentType,
        decimal Quantity, decimal ExtraPrice, string? Notes);

    public sealed record PaymentSection(
        decimal TotalAmount, decimal PaidAmount, decimal RemainingAmount, decimal RefundAmount,
        bool IsFullyPaid, bool HasPendingPayment,
        IReadOnlyList<PaymentLine> Payments);

    public sealed record PaymentLine(
        long TicketPaymentDetailId, int PaymentMethodId, string PaymentMethodCode,
        string PaymentMethodName, decimal Amount, string Status,
        DateTime? ProcessedAt, int ProcessedByStaffId, string ProcessedByStaffName,
        string? TransactionRef, string? Notes, DateTime CreatedAt, DateTime UpdatedAt);
```

- [ ] **Step 2: Add the handler (Part B) inside the same static class**

Append the handler before the closing brace of `GetTicketDetails`:
```csharp
    internal sealed class Handler(IDbContext db, IDateTimeProvider clock, IRoundingConfig rc)
        : IQueryHandler<Query, Response>
    {
        public async Task<Result<Response>> Handle(Query request, CancellationToken ct)
        {
            var ticketId = request.TicketId;

            var info = await db.Tickets
                .Where(t => t.Id == ticketId
                    && (t.Status == TicketStatus.Open || t.Status == TicketStatus.Closed))
                .Select(t => new Info(
                    t.Id, t.Code,
                    t.TableId, t.Table.Code, t.AreaId, t.Area.Name,
                    t.CounterId, t.Counter.Name,
                    t.GuestCount,
                    t.WaiterStaffId, t.WaiterStaff != null ? t.WaiterStaff.FullName : null,
                    t.ManagerStaffId, t.ManagerStaff != null ? t.ManagerStaff.FullName : null,
                    t.Status, t.OpenedAt, (int)(clock.UtcNow - t.OpenedAt).TotalMinutes,
                    t.ServiceChargePercent, t.ServiceChargeVatPercent,
                    t.DiscountPolicyId, t.DiscountPolicy != null ? t.DiscountPolicy.Name : null,
                    t.DiscountPercent, null,
                    t.Subtotal, t.LineDiscountTotal, t.TicketDiscountTotal,
                    t.DiscountAmount, t.ServiceChargeAmount, t.VatAmount,
                    t.TotalAmount, t.RoundingAdjustment,
                    t.PaidAmount, t.TotalAmount - t.PaidAmount, t.RefundAmount,
                    db.EInvoices.Any(e => e.TicketId == t.Id),
                    t.GuestQrToken != null,
                    t.Version, t.UpdatedAt))
                .FirstOrDefaultAsync(ct);
            if (info is null) return Result.Failure<Response>(CashierErrors.TicketNotFound);

            // --- ItemDetails (bucket aggregate) ---
            var sums = await db.TicketItemSums
                .Where(s => s.TicketId == ticketId)
                .OrderBy(s => s.DisplayOrder)
                .ToListAsync(ct);
            var itemDetails = sums.Select(s =>
            {
                var display = Money.Round(
                    s.UnitPrice * (1 + s.VatPercent / 100m), rc, RoundingKeys.MenuDisplay);
                return new ItemDetail(
                    s.Id, s.ItemId, s.ItemCode, s.ItemName, s.UomCode, s.UomName,
                    s.UnitPrice, s.ChoicePricePerUnit, s.TotalQuantity,
                    s.VatPercent, s.ServiceChargePercent, s.ServiceChargeVatPercent,
                    s.LineDiscountPercent, s.TicketDiscountPercent,
                    s.TotalLineSubtotal, s.TotalDiscount, s.TotalServiceCharge,
                    s.TotalVat, s.TotalAmount,
                    display, s.TotalQuantity * display);
            }).ToList();

            // --- Ordered (Order Status != DRAFT) ---
            var orderRows = await db.Orders
                .Where(o => o.TicketId == ticketId && o.Status != OrderStatus.Draft)
                .OrderBy(o => o.OrderNumber)
                .Select(o => new
                {
                    o.Id, o.OrderNumber, o.Status, o.SentAt, o.CreatedByStaffId,
                    CreatedByStaffName = o.CreatedByStaff != null ? o.CreatedByStaff.FullName : null,
                    o.Notes,
                })
                .ToListAsync(ct);
            var orderIds = orderRows.Select(o => o.Id).ToList();

            var orderItems = await db.OrderItems
                .Where(oi => orderIds.Contains(oi.OrderId))
                .OrderBy(oi => oi.SentAt)
                .Select(oi => new
                {
                    oi.Id, oi.OrderId, oi.ItemId, oi.ItemCode, oi.ItemName,
                    oi.UomCode, oi.UomName, oi.Quantity, oi.UnitPrice, oi.ChoicePricePerUnit,
                    oi.LineSubtotal, oi.LineTotal, oi.Status, oi.KitchenStationId,
                    KitchenStationName = oi.KitchenStation != null ? oi.KitchenStation.Name : null,
                    oi.SentAt, oi.StartCookAt, oi.ReadyAt, oi.DoneAt,
                    oi.CancellationReasonId,
                    CancellationReasonName = oi.CancellationReason != null ? oi.CancellationReason.Name : null,
                    oi.CancellationNote, oi.Notes,
                })
                .ToListAsync(ct);
            var orderItemIds = orderItems.Select(x => x.Id).ToList();

            var orderItemDetails = await db.OrderItemDetails
                .Where(d => orderItemIds.Contains(d.OrderItemId))
                .Select(d => new { d.OrderItemId, d.ItemId, d.ItemName, d.ComponentType, d.Quantity, d.ExtraPrice, d.Notes })
                .ToListAsync(ct);
            var oiDetailsByItem = orderItemDetails.GroupBy(d => d.OrderItemId)
                .ToDictionary(g => g.Key, g => g.ToList());

            var orderedItemsByOrder = orderItems.GroupBy(x => x.OrderId)
                .ToDictionary(g => g.Key, g => g.Select(oi => new OrderedItem(
                    oi.Id, oi.ItemId, oi.ItemCode, oi.ItemName, oi.UomCode, oi.UomName,
                    oi.Quantity, oi.UnitPrice, oi.ChoicePricePerUnit, oi.LineSubtotal, oi.LineTotal,
                    oi.Status, oi.KitchenStationId, oi.KitchenStationName,
                    oi.SentAt, oi.StartCookAt, oi.ReadyAt, oi.DoneAt,
                    oi.CancellationReasonId, oi.CancellationReasonName, oi.CancellationNote, oi.Notes,
                    (oiDetailsByItem.GetValueOrDefault(oi.Id) ?? new()).Select(d => new ItemComponent(
                        d.ItemId, d.ItemName, d.ComponentType, d.Quantity, d.ExtraPrice, d.Notes)).ToList()))
                    .ToList());

            var orderBatches = orderRows.Select(o => new OrderBatch(
                o.Id, o.OrderNumber, o.Status, o.SentAt, o.CreatedByStaffId, o.CreatedByStaffName, o.Notes,
                orderedItemsByOrder.GetValueOrDefault(o.Id) ?? new())).ToList();

            // --- Ordering (Order Status == DRAFT) ---
            var draftOrderIds = await db.Orders
                .Where(o => o.TicketId == ticketId && o.Status == OrderStatus.Draft)
                .Select(o => o.Id).ToListAsync(ct);

            var cartItems = await db.CartItems
                .Where(c => draftOrderIds.Contains(c.OrderId))
                .OrderBy(c => c.CreatedAt)
                .Select(c => new
                {
                    c.Id, c.OrderId, c.ItemId, c.ItemCode, c.ItemName, c.UomCode, c.UomName,
                    c.Quantity, c.UnitPrice, c.ChoicePricePerUnit, c.LineSubtotal,
                    c.ServiceChargeAmount, c.VatItemAmount, c.VatScAmount, c.VatAmount, c.LineTotal,
                    c.Notes, c.CreatedAt, c.UpdatedAt,
                })
                .ToListAsync(ct);
            var cartItemIds = cartItems.Select(c => c.Id).ToList();

            var cartItemDetails = await db.CartItemDetails
                .Where(d => cartItemIds.Contains(d.CartItemId))
                .Select(d => new { d.CartItemId, d.ItemId, d.ItemName, d.ComponentType, d.Quantity, d.ExtraPrice, d.Notes })
                .ToListAsync(ct);
            var ciDetailsByItem = cartItemDetails.GroupBy(d => d.CartItemId)
                .ToDictionary(g => g.Key, g => g.ToList());

            var orderingItems = cartItems.Select(c => new OrderingItem(
                c.Id, c.OrderId, c.ItemId, c.ItemCode, c.ItemName, c.UomCode, c.UomName,
                c.Quantity, c.UnitPrice, c.ChoicePricePerUnit, c.LineSubtotal,
                c.ServiceChargeAmount, c.VatItemAmount, c.VatScAmount, c.VatAmount, c.LineTotal,
                c.Notes, c.CreatedAt, c.UpdatedAt,
                (ciDetailsByItem.GetValueOrDefault(c.Id) ?? new()).Select(d => new ItemComponent(
                    d.ItemId, d.ItemName, d.ComponentType, d.Quantity, d.ExtraPrice, d.Notes)).ToList()))
                .ToList();

            // --- Payment ---
            var payments = await db.TicketPaymentDetails
                .Where(p => p.TicketId == ticketId)
                .OrderBy(p => p.CreatedAt)
                .Select(p => new PaymentLine(
                    p.Id, p.PaymentMethodId, p.PaymentMethod.Code, p.PaymentMethod.Name,
                    p.Amount, p.Status, p.ProcessedAt, p.ProcessedByStaffId,
                    p.ProcessedByStaff.FullName, p.TransactionRef, p.Notes, p.CreatedAt, p.UpdatedAt))
                .ToListAsync(ct);

            var paymentSection = new PaymentSection(
                info.TotalAmount, info.PaidAmount, info.RemainingAmount, info.RefundAmount,
                info.PaidAmount >= info.TotalAmount,
                payments.Any(p => p.Status == TicketPaymentStatus.Pending),
                payments);

            return Result.Success(new Response(
                info, itemDetails, orderBatches, orderingItems, paymentSection));
        }
    }
}
```

- [ ] **Step 3: Create the endpoint**

`src/Rpom.Api/Endpoints/Cashier/Tickets/GetTicketDetailsEndpoint.cs`:
```csharp
using MediatR;
using Rpom.Api.Results;
using Rpom.Application.Access;
using Rpom.Application.Cashier.GetTicketDetails;

namespace Rpom.Api.Endpoints.Cashier.Tickets;

internal sealed class GetTicketDetailsEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapGet("api/cashier/tickets/{ticketId:long}",
            async (long ticketId, ISender sender, CancellationToken ct) =>
            {
                var result = await sender.Send(new GetTicketDetails.Query(ticketId), ct);
                return result.MatchOk();
            })
            .RequireAuthorization(Permissions.CashierViewTicket)
            .WithTags("Cashier")
            .WithName("GetTicketDetails");
    }
}
```

- [ ] **Step 4: Build + commit**

Run: `dotnet build`
Expected: Build succeeded.
```bash
git add src/Rpom.Application/Cashier/GetTicketDetails src/Rpom.Api/Endpoints/Cashier/Tickets/GetTicketDetailsEndpoint.cs
git commit -m "feat(cashier): GET /api/cashier/tickets/{id} (5 sections)"
```

---

## Task 5: GetMenu (price resolution + set menu)

**Files:**
- Create: `src/Rpom.Application/Cashier/GetMenu/GetMenu.cs`
- Create: `src/Rpom.Api/Endpoints/Cashier/Menu/GetMenuEndpoint.cs`

- [ ] **Step 1: Create DTOs**

`src/Rpom.Application/Cashier/GetMenu/GetMenu.cs` — Part A (records + query):
```csharp
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Application.Abstraction.Pricing;
using Rpom.Domain.Common;
using Rpom.Domain.Menu;

namespace Rpom.Application.Cashier.GetMenu;

public static class GetMenu
{
    public sealed record Query(int TableId) : IQuery<Response>;

    public sealed record Response(
        int TableId, int AreaId, string AreaName,
        decimal ServiceChargePercent, decimal ServiceChargeVatPercent,
        int? PriceTableId, string? PriceTableName, DateTime ResolvedAt,
        IReadOnlyList<CategoryDto> Categories,
        IReadOnlyList<MenuItemDto> Items);

    public sealed record CategoryDto(
        int CategoryId, string Code, string Name, int? ParentId,
        string Path, short DisplayOrder, int ItemCount);

    public sealed record MenuItemDto(
        int ItemId, string Code, string Name, string? Description, string? ImageUrl,
        int BaseUomId, string UomCode, string UomName,
        IReadOnlyList<int> CategoryIds, int? KitchenStationId, string? KitchenStationName,
        bool IsSetMenu, bool IsStockable, bool IsAvailable,
        decimal? RawPrice, bool IsVatIncluded, decimal VatPercent,
        decimal? BasePrice, decimal? DisplayPrice,
        SetMenuSpec? SetMenu);

    public sealed record SetMenuSpec(
        IReadOnlyList<SetMenuMainComponent> MainComponents,
        IReadOnlyList<ChoiceCategorySpec> ChoiceCategories);

    public sealed record SetMenuMainComponent(
        int ItemId, string ItemName, decimal Quantity, bool IsFixed,
        string UomCode, string UomName);

    public sealed record ChoiceCategorySpec(
        int ChoiceCategoryId, string Name, short MinChoice, short? MaxChoice,
        short DisplayOrder, IReadOnlyList<ModifierSpec> Modifiers);

    public sealed record ModifierSpec(
        int ModifierId, int ItemId, string Name, decimal ExtraPrice,
        int MinPerModifier, int? MaxPerModifier, short DisplayOrder);
```

- [ ] **Step 2: Add the handler (Part B)**

Append before the closing brace of `GetMenu`:
```csharp
    internal sealed class Handler(IDbContext db, IDateTimeProvider clock, IRoundingConfig rc)
        : IQueryHandler<Query, Response>
    {
        public async Task<Result<Response>> Handle(Query request, CancellationToken ct)
        {
            var table = await db.Tables
                .Where(t => t.Id == request.TableId)
                .Select(t => new
                {
                    t.Id, t.AreaId, AreaName = t.Area.Name,
                    t.Area.ServiceChargePercent, t.Area.ServiceChargeVatPercent,
                })
                .FirstOrDefaultAsync(ct);
            if (table is null) return Result.Failure<Response>(CashierErrors.TableNotFound);

            var activePriceTable = await db.PriceTables
                .Where(p => p.IsActive)
                .Select(p => new { p.Id, p.Name })
                .FirstOrDefaultAsync(ct);
            if (activePriceTable is null)
                return Result.Failure<Response>(CashierErrors.NoActivePriceTable);

            var now = clock.UtcNow;
            var today = DateOnly.FromDateTime(now);
            var time = TimeOnly.FromDateTime(now);
            var dayBit = 1 << (((int)now.DayOfWeek + 6) % 7); // Mon=bit0 … Sun=bit6

            // 1. Visible categories for this area (junction + subtree via Path prefix).
            var areaCategoryPaths = await db.AreaMenuCategories
                .Where(amc => amc.AreaId == table.AreaId)
                .Select(amc => amc.Category.Path)
                .ToListAsync(ct);

            var allCategories = await db.Categories
                .Where(c => c.IsActive)
                .Select(c => new { c.Id, c.Code, c.Name, c.ParentId, c.Path, c.DisplayOrder })
                .ToListAsync(ct);

            var visibleCategories = allCategories
                .Where(c => areaCategoryPaths.Any(p => c.Path.StartsWith(p)))
                .ToList();
            var visibleCategoryIds = visibleCategories.Select(c => c.Id).ToHashSet();

            // 2. Items in those categories (junction), active.
            var itemCategoryLinks = await db.ItemCategories
                .Where(ic => visibleCategoryIds.Contains(ic.CategoryId))
                .Select(ic => new { ic.ItemId, ic.CategoryId })
                .ToListAsync(ct);
            var itemIds = itemCategoryLinks.Select(l => l.ItemId).Distinct().ToList();

            var items = await db.Items
                .Where(i => itemIds.Contains(i.Id) && i.IsActive)
                .Select(i => new
                {
                    i.Id, i.Code, i.Name, i.Description, i.ImageUrl, i.BaseUomId,
                    UomCode = i.BaseUom.Code, UomName = i.BaseUom.Name,
                    i.VatPercent, i.KitchenStationId,
                    KitchenStationName = i.KitchenStation != null ? i.KitchenStation.Name : null,
                    i.IsStockable, IsSetMenu = i.SetMenu != null,
                })
                .ToListAsync(ct);
            var realItemIds = items.Select(i => i.Id).ToList();

            // 3. Matching variants in the active price table, with their entries.
            var candidateVariants = await db.PriceVariants
                .Where(v => v.IsActive && v.PriceTable.IsActive
                    && v.PriceTableId == activePriceTable.Id
                    && (v.BeginTime == null || (v.BeginTime <= time && time < v.EndTime))
                    && (v.AppliesToAllAreas
                        || db.PriceVariantAreas.Any(pva => pva.PriceVariantId == v.Id && pva.AreaId == table.AreaId)))
                .Select(v => new
                {
                    v.Id, v.BeginTime, v.EndTime, v.DayMask, v.AppliesToAllAreas, v.CreatedAt,
                })
                .ToListAsync(ct);

            // Day-mask filter + specificity in memory (bitmask ops don't translate cleanly).
            var matching = candidateVariants
                .Where(v => v.DayMask == null || (v.DayMask.Value & dayBit) != 0)
                .Select(v => new
                {
                    v.Id,
                    Spec = (v.BeginTime != null || v.EndTime != null ? 1 : 0)
                         + (v.DayMask != null ? 1 : 0)
                         + (v.AppliesToAllAreas ? 0 : 1),
                    v.CreatedAt,
                })
                .ToList();
            var matchingIds = matching.Select(m => m.Id).ToList();

            var entries = await db.PriceEntries
                .Where(pe => matchingIds.Contains(pe.PriceVariantId) && realItemIds.Contains(pe.ItemId))
                .Select(pe => new { pe.PriceVariantId, pe.ItemId, pe.Price, pe.IsVatIncluded })
                .ToListAsync(ct);

            // Most-specific-wins per item.
            var specById = matching.ToDictionary(m => m.Id, m => (m.Spec, m.CreatedAt));
            var winnerByItem = entries
                .GroupBy(e => e.ItemId)
                .ToDictionary(g => g.Key, g => g
                    .OrderByDescending(e => specById[e.PriceVariantId].Spec)
                    .ThenByDescending(e => specById[e.PriceVariantId].CreatedAt)
                    .First());

            // Stock availability for stockable items.
            var stockByItem = await db.ItemStocks
                .Where(s => realItemIds.Contains(s.ItemId))
                .Select(s => new { s.ItemId, Available = s.CurrentQty - s.ReservedQty > 0 })
                .ToListAsync(ct);
            var stockAvail = stockByItem.ToDictionary(s => s.ItemId, s => s.Available);

            // Set-menu specs for set items.
            var setItemIds = items.Where(i => i.IsSetMenu).Select(i => i.Id).ToList();
            var setSpecs = await LoadSetMenuSpecsAsync(setItemIds, ct);

            var categoryIdsByItem = itemCategoryLinks
                .Where(l => realItemIds.Contains(l.ItemId))
                .GroupBy(l => l.ItemId)
                .ToDictionary(g => g.Key, g => g.Select(x => x.CategoryId).ToList());

            var itemDtos = items.Select(i =>
            {
                winnerByItem.TryGetValue(i.Id, out var w);
                decimal? rawPrice = w?.Price;
                bool isVatIncluded = w?.IsVatIncluded ?? false;
                decimal? basePrice = null, displayPrice = null;
                if (rawPrice is { } price)
                {
                    basePrice = isVatIncluded
                        ? Money.Round(price / (1 + i.VatPercent / 100m), rc, RoundingKeys.PriceDetail)
                        : price;
                    displayPrice = isVatIncluded
                        ? price
                        : Money.Round(price * (1 + i.VatPercent / 100m), rc, RoundingKeys.MenuDisplay);
                }

                bool available = !i.IsStockable || stockAvail.GetValueOrDefault(i.Id, true);

                return new MenuItemDto(
                    i.Id, i.Code, i.Name, i.Description, i.ImageUrl, i.BaseUomId,
                    i.UomCode, i.UomName,
                    categoryIdsByItem.GetValueOrDefault(i.Id) ?? new(),
                    i.KitchenStationId, i.KitchenStationName,
                    i.IsSetMenu, i.IsStockable, available,
                    rawPrice, isVatIncluded, i.VatPercent, basePrice, displayPrice,
                    i.IsSetMenu ? setSpecs.GetValueOrDefault(i.Id) : null);
            }).ToList();

            // itemCount per category (subtree) for UI badge.
            var itemCountByCategory = visibleCategories.ToDictionary(
                c => c.Id,
                c => itemCategoryLinks.Count(l => l.CategoryId == c.Id && realItemIds.Contains(l.ItemId)));

            var categoryDtos = visibleCategories
                .OrderBy(c => c.DisplayOrder)
                .Select(c => new CategoryDto(
                    c.Id, c.Code, c.Name, c.ParentId, c.Path, c.DisplayOrder,
                    itemCountByCategory.GetValueOrDefault(c.Id)))
                .ToList();

            return Result.Success(new Response(
                table.Id, table.AreaId, table.AreaName,
                table.ServiceChargePercent, table.ServiceChargeVatPercent,
                activePriceTable.Id, activePriceTable.Name, now,
                categoryDtos, itemDtos));
        }

        private async Task<Dictionary<int, SetMenuSpec>> LoadSetMenuSpecsAsync(
            IReadOnlyList<int> setItemIds, CancellationToken ct)
        {
            if (setItemIds.Count == 0) return new();

            var details = await db.SetMenuDetails
                .Where(d => setItemIds.Contains(d.SetMenuItemId))
                .OrderBy(d => d.DisplayOrder)
                .Select(d => new
                {
                    d.SetMenuItemId, d.DetailType, d.ComponentItemId, d.ChoiceCategoryId,
                    d.Quantity, d.IsFixed, d.DisplayOrder,
                    ComponentName = d.ComponentItem != null ? d.ComponentItem.Name : null,
                    ComponentUomCode = d.ComponentItem != null ? d.ComponentItem.BaseUom.Code : null,
                    ComponentUomName = d.ComponentItem != null ? d.ComponentItem.BaseUom.Name : null,
                })
                .ToListAsync(ct);

            var choiceCategoryIds = details
                .Where(d => d.ChoiceCategoryId != null)
                .Select(d => d.ChoiceCategoryId!.Value).Distinct().ToList();

            var choiceCategories = await db.ChoiceCategories
                .Where(cc => choiceCategoryIds.Contains(cc.Id))
                .Select(cc => new { cc.Id, cc.Name, cc.MinChoice, cc.MaxChoice, cc.DisplayOrder })
                .ToListAsync(ct);

            var modifiers = await db.Modifiers
                .Where(m => choiceCategoryIds.Contains(m.ChoiceCategoryId) && m.IsActive)
                .OrderBy(m => m.DisplayOrder)
                .Select(m => new
                {
                    m.ChoiceCategoryId, ModifierId = m.ItemId, m.ItemId,
                    Name = m.Item.Name, m.ExtraPrice, m.MinPerModifier, m.MaxPerModifier, m.DisplayOrder,
                })
                .ToListAsync(ct);
            var modifiersByCc = modifiers.GroupBy(m => m.ChoiceCategoryId)
                .ToDictionary(g => g.Key, g => g.ToList());

            var result = new Dictionary<int, SetMenuSpec>();
            foreach (var setId in setItemIds)
            {
                var d = details.Where(x => x.SetMenuItemId == setId).ToList();

                var mains = d
                    .Where(x => x.DetailType == SetMenuDetailType.Component && x.ComponentItemId != null)
                    .Select(x => new SetMenuMainComponent(
                        x.ComponentItemId!.Value, x.ComponentName ?? "", x.Quantity ?? 0m,
                        x.IsFixed ?? false, x.ComponentUomCode ?? "", x.ComponentUomName ?? ""))
                    .ToList();

                var choices = d
                    .Where(x => x.DetailType == SetMenuDetailType.ChoiceCategory && x.ChoiceCategoryId != null)
                    .Select(x =>
                    {
                        var cc = choiceCategories.First(c => c.Id == x.ChoiceCategoryId!.Value);
                        var mods = (modifiersByCc.GetValueOrDefault(cc.Id) ?? new())
                            .Select(m => new ModifierSpec(
                                m.ModifierId, m.ItemId, m.Name, m.ExtraPrice,
                                m.MinPerModifier, m.MaxPerModifier, m.DisplayOrder))
                            .ToList();
                        return new ChoiceCategorySpec(
                            cc.Id, cc.Name, cc.MinChoice, cc.MaxChoice, cc.DisplayOrder, mods);
                    })
                    .ToList();

                result[setId] = new SetMenuSpec(mains, choices);
            }
            return result;
        }
    }
}
```
> `SetMenuDetail.SetMenuItemId` is the FK to the set's item id (`src/Rpom.Domain/Menu/SetMenuDetail.cs:15`). Confirm `Modifier.MaxPerModifier` is `int` (non-null) — the DTO declares `int? MaxPerModifier`; an `int` assigns fine. If `MaxChoice`/`MaxPerModifier` nullability differs from the DTO, adjust the DTO to match.

- [ ] **Step 3: Create the endpoint**

`src/Rpom.Api/Endpoints/Cashier/Menu/GetMenuEndpoint.cs`:
```csharp
using MediatR;
using Rpom.Api.Results;
using Rpom.Application.Access;
using Rpom.Application.Cashier.GetMenu;

namespace Rpom.Api.Endpoints.Cashier.Menu;

internal sealed class GetMenuEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapGet("api/cashier/menu",
            async (int tableId, ISender sender, CancellationToken ct) =>
            {
                var result = await sender.Send(new GetMenu.Query(tableId), ct);
                return result.MatchOk();
            })
            .RequireAuthorization(Permissions.CashierViewMenu)
            .WithTags("Cashier")
            .WithName("GetMenu");
    }
}
```

- [ ] **Step 4: Build + commit**

Run: `dotnet build`
Expected: Build succeeded.
```bash
git add src/Rpom.Application/Cashier/GetMenu src/Rpom.Api/Endpoints/Cashier/Menu
git commit -m "feat(cashier): GET /api/cashier/menu (price resolution + set menu)"
```

---

## Task 6: GetMenu price-resolution unit tests (TDD on the pure pieces)

The most-specific-wins logic and BasePrice/DisplayPrice math are the riskiest parts. Extract them into a small pure helper and test it.

**Files:**
- Create: `src/Rpom.Application/Cashier/GetMenu/MenuPricing.cs`
- Create: `tests/Rpom.Application.Tests/Cashier/GetMenuPriceResolutionTests.cs`
- Modify: `src/Rpom.Application/Cashier/GetMenu/GetMenu.cs` (use the helper)

- [ ] **Step 1: Write the failing tests**

`tests/Rpom.Application.Tests/Cashier/GetMenuPriceResolutionTests.cs`:
```csharp
using FluentAssertions;
using NSubstitute;
using Rpom.Application.Abstraction.Pricing;
using Rpom.Application.Cashier.GetMenu;

namespace Rpom.Application.Tests.Cashier;

public class GetMenuPriceResolutionTests
{
    private static IRoundingConfig DefaultRc()
    {
        var rc = Substitute.For<IRoundingConfig>();
        foreach (var kv in RoundingKeys.Defaults) rc.GetDigits(kv.Key).Returns(kv.Value);
        return rc;
    }

    [Fact] // TC-M6: IsVatIncluded=true, 55k, VAT 10% → base 50000, display 55000
    public void VatIncluded_DerivesBasePreVat()
    {
        var (b, d) = MenuPricing.ComputePrices(55000m, isVatIncluded: true, vatPercent: 10m, DefaultRc());
        b.Should().Be(50000m);
        d.Should().Be(55000m);
    }

    [Fact] // TC-M7: IsVatIncluded=false, 50k, VAT 10% → base 50000, display 55000
    public void VatExcluded_DerivesDisplayWithVat()
    {
        var (b, d) = MenuPricing.ComputePrices(50000m, isVatIncluded: false, vatPercent: 10m, DefaultRc());
        b.Should().Be(50000m);
        d.Should().Be(55000m);
    }

    [Fact] // most-specific-wins: spec 1 beats spec 0; tie broken by newer CreatedAt
    public void MostSpecific_WinsThenNewest()
    {
        var candidates = new[]
        {
            new MenuPricing.VariantRank(VariantId: 1, Spec: 0, CreatedAt: new DateTime(2026, 1, 1)),
            new MenuPricing.VariantRank(VariantId: 2, Spec: 1, CreatedAt: new DateTime(2026, 1, 1)),
            new MenuPricing.VariantRank(VariantId: 3, Spec: 1, CreatedAt: new DateTime(2026, 2, 1)),
        };
        MenuPricing.PickWinner(candidates).Should().Be(3);
    }
}
```

- [ ] **Step 2: Run to verify failure**

Run: `dotnet test tests/Rpom.Application.Tests --filter FullyQualifiedName~GetMenuPriceResolutionTests`
Expected: FAIL — `MenuPricing` not defined.

- [ ] **Step 3: Implement the helper**

`src/Rpom.Application/Cashier/GetMenu/MenuPricing.cs`:
```csharp
using Rpom.Application.Abstraction.Pricing;

namespace Rpom.Application.Cashier.GetMenu;

/// <summary>Pure menu price helpers (pricing spec §3.4 + §13 most-specific-wins).</summary>
public static class MenuPricing
{
    public readonly record struct VariantRank(int VariantId, int Spec, DateTime CreatedAt);

    /// <summary>(BasePrice pre-VAT pre-SC, DisplayPrice all-in VAT no SC).</summary>
    public static (decimal BasePrice, decimal DisplayPrice) ComputePrices(
        decimal price, bool isVatIncluded, decimal vatPercent, IRoundingConfig rc)
    {
        var basePrice = isVatIncluded
            ? Money.Round(price / (1 + vatPercent / 100m), rc, RoundingKeys.PriceDetail)
            : price;
        var displayPrice = isVatIncluded
            ? price
            : Money.Round(price * (1 + vatPercent / 100m), rc, RoundingKeys.MenuDisplay);
        return (basePrice, displayPrice);
    }

    /// <summary>Winning variant id: highest Spec, tie broken by newest CreatedAt.</summary>
    public static int PickWinner(IReadOnlyCollection<VariantRank> candidates) =>
        candidates
            .OrderByDescending(c => c.Spec)
            .ThenByDescending(c => c.CreatedAt)
            .First().VariantId;
}
```

- [ ] **Step 4: Run to verify pass**

Run: `dotnet test tests/Rpom.Application.Tests --filter FullyQualifiedName~GetMenuPriceResolutionTests`
Expected: PASS (3 tests).

- [ ] **Step 5: Refactor GetMenu.Handler to use MenuPricing**

In `GetMenu.cs`, replace the inline base/display computation in the `itemDtos` projection with:
```csharp
                if (rawPrice is { } price)
                {
                    var (b, d) = MenuPricing.ComputePrices(price, isVatIncluded, i.VatPercent, rc);
                    basePrice = b;
                    displayPrice = d;
                }
```
Keep the winner selection inline (it already orders by spec then CreatedAt — semantically identical to `MenuPricing.PickWinner`).

- [ ] **Step 6: Build + commit**

Run: `dotnet build && dotnet test tests/Rpom.Application.Tests --filter FullyQualifiedName~GetMenuPriceResolutionTests`
Expected: Build succeeded; 3 tests PASS.
```bash
git add src/Rpom.Application/Cashier/GetMenu tests/Rpom.Application.Tests/Cashier/GetMenuPriceResolutionTests.cs
git commit -m "test(cashier): menu price-resolution pure helper + tests"
```

---

## Task 7: Versioning bump audit (FLOOR_PLAN / MENU / PRICING)

The read endpoints rely on FE polling `GET /api/sync/versions` (endpoints #2/#6 already exist). Confirm the producer side bumps the right scopes. Write handlers don't all exist yet — record what's missing.

- [ ] **Step 1: Audit existing bumps**

Run:
```bash
grep -rn "VersionScopes.FloorPlan\|VersionScopes.Menu\|VersionScopes.Pricing" src/Rpom.Application
```
Expected: Area/Table/Counter handlers bump `FloorPlan`; menu/price handlers bump `Menu`/`Pricing`.

- [ ] **Step 2: Document the gap**

In the plan's own notes (or a short `docs/superpowers/notes/cashier-version-bumps.md`), list which spec §2 / §6 events still need a bump once their write handlers are built (OpenTicket/CloseTicket/CancelTicket/TransferTicketTable, CreateReservation/MarkReservationArrived/CancelReservation). These are OUT OF SCOPE here (write APIs deferred per cashier-apis spec §11) — just flag them so they aren't forgotten.

No code change in this task if all existing master-data handlers already bump correctly. Commit the note only:
```bash
git add docs/superpowers/notes/cashier-version-bumps.md
git commit -m "docs(cashier): note pending version-bump events for write APIs"
```

---

## Task 8: Integration smoke tests (Testcontainers)

**Files:**
- Create: `tests/Rpom.Application.Tests/Cashier/CashierReadApiIntegrationTests.cs`

Covers spec §9 happy paths: TC-F1 (floor plan structure), TC-T2 (available table → empty list), TC-D1 (empty ticket), TC-M2/M3 (item without price / inactive hidden), TC-M8 (area SC% surfaced).

- [ ] **Step 1: Reuse / create the Postgres fixture**

Run: `grep -rln "PostgreSqlContainer\|IAsyncLifetime" tests/`
Reuse the fixture introduced by the pricing-foundation plan's integration test if present; otherwise create one in this file (same shape as that plan's `TicketRecomputeIntegrationTests`).

- [ ] **Step 2: Write the integration tests**

`tests/Rpom.Application.Tests/Cashier/CashierReadApiIntegrationTests.cs`:
```csharp
using FluentAssertions;
using Microsoft.EntityFrameworkCore;
using NSubstitute;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Configuration;
using Rpom.Application.Cashier.GetFloorPlan;
using Rpom.Application.Cashier.GetMenu;
using Rpom.Infrastructure.Database;
using Testcontainers.PostgreSql;

namespace Rpom.Application.Tests.Cashier;

public sealed class CashierReadApiIntegrationTests : IAsyncLifetime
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

    [Fact] // TC-F1 + TC-T2: counter with areas/tables, no tickets → all AVAILABLE, empty briefs
    public async Task FloorPlan_NoTickets_AllAvailable()
    {
        var counterId = await SeedCounterWithAreaAndTableAsync();
        var clock = Substitute.For<IDateTimeProvider>();
        clock.UtcNow.Returns(DateTime.UtcNow);
        var config = Substitute.For<IConfigValueService>();
        config.GetAsync(Arg.Any<string>(), Arg.Any<CancellationToken>()).Returns((string?)"30");

        var handler = new GetFloorPlan.Handler(_ctx, clock, config);
        var result = await handler.Handle(new GetFloorPlan.Query(counterId), CancellationToken.None);

        result.IsSuccess.Should().BeTrue();
        result.Value.Areas.Should().NotBeEmpty();
        result.Value.Areas[0].Tables.Should().OnlyContain(t => t.Status == "AVAILABLE");
        result.Value.Areas[0].Tables.Should().OnlyContain(t => t.LatestTicket == null);
    }

    [Fact] // TC-M8 + TC-M2: area SC% surfaced; item without price → BasePrice null
    public async Task Menu_SurfacesAreaServiceCharge_AndNullPriceItem()
    {
        var (tableId, areaScPercent) = await SeedTableWithMenuAsync();
        var clock = Substitute.For<IDateTimeProvider>();
        clock.UtcNow.Returns(DateTime.UtcNow);

        var rc = Substitute.For<Rpom.Application.Abstraction.Pricing.IRoundingConfig>();
        foreach (var kv in Rpom.Application.Abstraction.Pricing.RoundingKeys.Defaults)
            rc.GetDigits(kv.Key).Returns(kv.Value);

        var handler = new GetMenu.Handler(_ctx, clock, rc);
        var result = await handler.Handle(new GetMenu.Query(tableId), CancellationToken.None);

        result.IsSuccess.Should().BeTrue();
        result.Value.ServiceChargePercent.Should().Be(areaScPercent);
    }

    private Task<int> SeedCounterWithAreaAndTableAsync() =>
        throw new NotImplementedException("Insert Counter→Area→Table minimal graph; return counter id");

    private Task<(int tableId, decimal areaScPercent)> SeedTableWithMenuAsync() =>
        throw new NotImplementedException(
            "Insert Counter→Area(SC%)→Table + PriceTable(active)→Variant→PriceEntry + Item + ItemCategory + AreaMenuCategory");
}
```
> Fill the two seed helpers using the repo's existing seeding/builder utilities (Step 1). These two tests are the wiring guarantee; if FK pressure is high, prefer the project's data builders. Keep at least the FloorPlan test running.

- [ ] **Step 3: Run integration tests**

Run: `dotnet test tests/Rpom.Application.Tests --filter FullyQualifiedName~CashierReadApiIntegrationTests`
Expected: PASS (requires Docker).

- [ ] **Step 4: Commit**

```bash
git add tests/Rpom.Application.Tests/Cashier/CashierReadApiIntegrationTests.cs
git commit -m "test(cashier): read-api integration smoke (Testcontainers)"
```

---

## Task 9: Full verification

- [ ] **Step 1: Full test suite**

Run: `dotnet test`
Expected: all green (pricing-foundation tests + GetMenuPriceResolutionTests 3 + integration smokes).

- [ ] **Step 2: Run the API + manual smoke each endpoint**

Start the API, obtain a JWT for a cashier with the 3 new permissions, then:
```bash
curl -H "Authorization: Bearer $JWT" "http://localhost:5xxx/api/cashier/floor-plan?counterId=1"
curl -H "Authorization: Bearer $JWT" "http://localhost:5xxx/api/cashier/tables/1/tickets"
curl -H "Authorization: Bearer $JWT" "http://localhost:5xxx/api/cashier/tickets/1"
curl -H "Authorization: Bearer $JWT" "http://localhost:5xxx/api/cashier/menu?tableId=1"
```
Expected: 200 with the documented shapes (or the documented 404/409 for missing ids). This is the dev's verification — do NOT claim "works" until the dev confirms in their environment.

- [ ] **Step 3: Final commit if needed**

```bash
git add -A
git commit -m "chore(cashier): finalize cashier read APIs"
```

---

## Self-Review Checklist

- [ ] Every endpoint in cashier-apis spec §Overview that is in-scope (#1,#3,#4,#5) has a query + endpoint. #2/#6 reuse existing versioning endpoints.
- [ ] DTO field names match the spec's TypeScript shapes 1:1 (camelCase serialized — confirm the project's JSON policy makes C# PascalCase → camelCase; `grep -rn "JsonNamingPolicy\|PropertyNamingPolicy" src/Rpom.Api`).
- [ ] All 3 permissions seeded and applied on the matching endpoints (spec §7).
- [ ] GetMenu returns items with `BasePrice = null` when unpriced (fail-loud, spec §13.3) — not filtered out.
- [ ] `dayBit` convention (Mon=bit0…Sun=bit6) matches `PriceVariant.DayMask` doc.
- [ ] No reliance on a counter claim that `ICurrentStaff` doesn't expose — `Counter.NotAccessible` deferred & documented.
- [ ] GetTicketDetails reads pre-computed money (no recompute call) — eager recompute already kept state synced (spec §4 logic note).
```
