# 13 — Reports & Analytics

> **Source-code verified 2026-07-05.** Every claim traces to a specific file:line.

## 1. Overview

- **Purpose**: Provide restaurant Owner/Manager with operational visibility via 9 report types covering revenue, sales performance, shift reconciliation, ingredient usage, and stock alerts. All reports are server-computed (no FE aggregation) and exportable to PDF/Excel.
- **Actors**: Owner, Manager (permission-gated per report group)
- **Key Entities**: TicketInvoice, TicketInvoiceLine, TicketPaymentDetail, OrderItem, ItemStock, BomLine, CashDrawerSession

> **Why `TicketInvoice` — not `Ticket` — is the report data source**: Tickets are mutable while OPEN — discount changes, item cancels, payment adjustments all rewrite money fields. Reports must be **deterministic and immutable**. `TicketInvoice` is an append-only snapshot created atomically when a ticket transitions `OPEN -> CLOSED` inside the `CloseTicket` handler. Once written, it is never updated or deleted, guaranteeing that a report run today and rerun next week produce identical numbers for the same closed period. File: `Rpom.Domain/Sales/TicketInvoice.cs:6-9`.

### Architecture diagram

```
WinReports (NextERP/Syncfusion EJ2)
  | 9 tabs, ReportFilterBar, ReportToolbar (PDF/Excel)
  |
  v HTTP GET
Report Endpoints (Rpom.Api/Endpoints/Erp/Reports)
  | Minimal API, convention-discovered
  | RequireAuthorization(Permissions.Report*)
  |
  v MediatR
CQRS Handlers (Rpom.Application/Reports)
  | per-use-case Query -> Handler -> Response
  | read from IDbContext.TicketInvoices (immutable snapshot)
  |
  v EF Core
PostgreSQL (Rpom-backend)
```

### UI layout

- **File**: `NextERP/components/windows/WinReports.tsx` (lines 1-141)
- 9-tab Syncfusion `TabComponent`, each tab corresponds to one report type (lines 30-51)
- Shared `ReportFilterBar` at top: DatePicker (From/To) + DropDown filters (Counter, Area, Shift, Category) — file `NextERP/components/reports/ReportFilterBar.tsx:47-98`
- `ReportToolbar` with PDF/Excel export buttons — file `NextERP/components/reports/ReportToolbar.tsx:27-43`
- Drill-down: Detailed Revenue Tab (index 1) row click navigates to Item Sales Detail Tab (index 2) with pre-set `ticketId` — `WinReports.tsx:105-108`

### Permission catalog

| Permission Code | Const | Reports Gated | File:line |
|---|---|---|---|
| `report:revenue` | `Permissions.ReportRevenue` | Revenue, Detailed Revenue | `Permissions.cs:88` |
| `report:shift` | `Permissions.ReportShift` | Shift Report | `Permissions.cs:89` |
| `report:item_consumption` | `Permissions.ReportItemConsumption` | Item, Category, Top Seller, Item Sales Detail, Ingredient Consumption, Stock Alert | `Permissions.cs:90` |
| `report:export_excel` | `Permissions.ReportExportExcel` | Export (PDF/Excel) endpoint | `Permissions.cs:91` |

---

## 2. Shared ReportFilter

- **File**: `Rpom.Application/Reports/ReportFilter.cs`
- Scope: shared **input** parameter record for all report queries. Sharing is explicitly permitted per CLAUDE.md section 2:
  > "Only input params — not a response DTO, so sharing is fine."

```csharp
public sealed record ReportFilter(
    DateTime? FromDate,
    DateTime? ToDate,
    int? CounterId,
    int? AreaId,
    int? ShiftId,
    int? CategoryId);
```

**Date-range semantics**: both bounds are **dates, not instants** — the API contract is `yyyy-MM-dd`, so `toDate=2026-08-15` means the whole of 15 August. Handlers never read `FromDate` / `ToDate` directly; they call the two resolvers on the record (`ReportFilter.cs:17-38`), which are the single place date boundaries are decided:

| Resolver | Returns |
|---|---|
| `ResolveFrom(utcNow, defaultDaysBack = 30)` | Inclusive lower bound — `00:00:00` UTC of `FromDate` |
| `ResolveTo(utcNow)` | Inclusive upper bound — last tick of `ToDate`'s day |

Both stamp `DateTimeKind.Utc`, because Npgsql rejects an `Unspecified` DateTime when writing a `timestamptz` parameter — a bare `?toDate=2026-08-15` used to return HTTP 500 for that reason.

`ResolveTo` exists because taking a supplied `ToDate` at face value made it `00:00:00` — the moment the day *begins* — which dropped that whole day. A single-day range returned nothing at all, and a multi-day range silently lost its last day. The bug reached every caller that passes a bare date, including the seven AI assistant tools in `AgentService.cs` (`getSalesByPeriod`, `getTopSellers`, `compareSalesPeriods`, `analyzeItemPerformance`, `getIngredientConsumption`, `getCashVariance`).

**Default date range**: only Shift Report differs — `ResolveFrom(now, defaultDaysBack: 7)`, a shorter window because shifts are high-volume. Every other handler uses the 30-day default.

### 2.1 Filter dropdown data (lookups)

`WinReports.tsx` populates the Quầy / Khu / Ca / Danh mục dropdowns by fetching four lookup endpoints on mount (`useResource` + `lookupsApi`). Without these props `ReportFilterBar` shows only the "Tất cả X" placeholder.

| Dropdown | FE call | Endpoint | Auth |
|---|---|---|---|
| Quầy (counter) | `lookupsApi.getCounters()` | `GET /api/lookups/counters` | AllowAnonymous |
| Khu (area) | `lookupsApi.getAreas()` | `GET /api/lookups/areas` | authenticated |
| Ca (shift) | `lookupsApi.getShifts()` | `GET /api/lookups/shifts` | authenticated |
| Danh mục (category) | `lookupsApi.getCategories()` | `GET /api/lookups/categories` | authenticated |

`GetAreas` / `GetCategories` are lightweight lookup handlers (`Rpom.Application/Lookups/GetAreas`, `.../GetCategories`) returning only `{ Id, Name, ... }` for active rows, ordered by `DisplayOrder`. They require **only authentication** (not `MasterDataView`) so every role permitted to view reports can use the filters — deliberately separate from the master-data `GET /api/areas` and `GET /api/categories` (which need `MasterDataView`).

**Default behavior with nulls**: a null filter parameter means "all" — no WHERE clause applied.

---

## 3. Report Definitions

### 3.1 Revenue Report

- **Endpoint**: `GET /api/reports/revenue?fromDate=&toDate=&counterId=&areaId=&shiftId=&groupBy=`
- **File**: `Rpom.Api/Endpoints/Erp/Reports/RevenueReportEndpoint.cs` (lines 1-28)
- **Permission**: `Permissions.ReportRevenue` (`Permissions.cs:88`)
- **Handler**: `Rpom.Application/Reports/RevenueReport/RevenueReport.cs` (lines 1-226)
- **FE API**: `reportsApi.revenue()` in `NextERP/lib/api/reports.ts:21-22`
- **FE Tab**: `NextERP/components/reports/RevenueTab.tsx` (uses Syncfusion ChartComponent + GridComponent)

#### Query
```csharp
public sealed record Query(ReportFilter Filter, string? GroupBy = "day") : IQuery<Response>;
```

**GroupBy values** (`BuildBreakdown` method lines 184-203):
| Value | Breakdown group | Label format |
|---|---|---|
| `"day"` (default) | `i.ClosedAt.Date` | `"yyyy-MM-dd"` |
| `"hour"` | `i.ClosedAt.Hour` | `"HH:00"` |
| `"counter"` | `i.CounterId` | `"Counter #N"` |
| `"area"` | `i.AreaId` | `"Area #N"` |
| `"shift"` | `i.ShiftId` | `"Shift #N"` |

#### Query logic (lines 50-181)

1. **Filter invoices**: `db.TicketInvoices.Where(ClosedAt in [from, to])` + optional CounterId/AreaId/ShiftId, via the reusable `FilteredInvoices(from, to)` local function
2. **Payments**: resolved from `db.TicketPaymentDetails` (status=SUCCESS), with `PaymentMethod.Code` projected via an explicit `Join` to `db.PaymentMethods` — **no lazy-loading, no `Include`** (lazy proxies are off, so reading `p.PaymentMethod.Code` on a cold DbContext would NRE)
3. **Items sold**: sum of `TicketInvoiceLine.Quantity` for matching invoices
4. **Cancelled items**: queried from `db.OrderItems` with `Status == OrderItemStatus.Cancelled` in date range — used only for `CancelledItemCount` (row count) and `CancellationRate` (cancelled **quantity** ÷ (sold + cancelled quantity)). **Not** used for refund amount.
5. **Refund amount**: `Σ TicketInvoice.RefundAmount` over the filtered invoices — the real refund recorded on the immutable bill. Cancelling a PENDING item removes it from the bill via recompute (CLAUDE.md §24); it does not refund money, so cancelled-item `LineTotal` is **not** a refund source.
6. **Open tickets**: count of `Tickets.Where(Status == Open)` (not date-filtered — real-time)
7. **Cancelled tickets**: count of `Tickets.Where(Status == Cancelled && CancelledAt in range)`
8. **Comparison metrics** — all three run through `FilteredInvoices(...)` so they honour the same counter/area/shift filter as the base period (never a filtered period vs an unfiltered baseline):
   - `prevPeriodRevenue`: **equal-length** period immediately before FromDate (full span `to − from`, not half)
   - `sameDowLastWeekRevenue`: same window shifted 7 days earlier
   - `thirtyDayAvgRevenue`: average daily revenue over last 30 days, scaled by current bill count

#### Response
```csharp
// 6 metric groups + Breakdown
public sealed record Response(
    // A. Revenue
    decimal TotalRevenue, decimal TotalSubtotal, decimal TotalDiscount,
    decimal TotalServiceCharge, decimal TotalVat, decimal TotalRoundingAdjustment,
    decimal AverageBill, decimal RevenuePerGuest, decimal RevenuePerHour,
    // B. Volume
    int BillCount, int TotalGuests, decimal TotalItemsSold,
    decimal AverageItemsPerBill, decimal AverageGuestsPerBill,
    // C. Discount
    int DiscountedBillCount, decimal DiscountRate,
    decimal AverageDiscountPerDiscountedBill, decimal TotalDiscountPercent,
    // D. Payment
    decimal CashAmount, decimal QrAmount, decimal CashRate, decimal QrRate,
    decimal TotalPaidAmount, decimal AveragePaymentCountPerBill,
    decimal PaidVsRevenueDelta,
    // E. Operational
    double AverageServiceDurationMinutes, int CancelledItemCount,
    decimal CancellationRate, decimal RefundAmount,
    int OpenTicketCount, int CancelledTicketCount,
    // F. Comparison
    decimal PrevPeriodRevenue, decimal PrevPeriodChangePct,
    decimal SameDowLastWeekRevenue, decimal SameDowChangePct,
    decimal ThirtyDayAvgRevenue, decimal VsThirtyDayAvgPct,
    // Breakdown
    IReadOnlyList<BreakdownRow> Breakdown);
```

**FE mapping**: `NextERP/types/api/reports.ts` lines 14-40 — `RevenueResponse` + `BreakdownRow` numeric fields map 1:1.
**FE summary cards**: `NextERP/components/reports/ReportSummaryCards.tsx` renders a responsive grid of `MetricCard` components.

---

### 3.2 Detailed Revenue Report

- **Endpoint**: `GET /api/reports/revenue/detail?fromDate=&toDate=&counterId=&areaId=&shiftId=&pageNumber=&pageSize=`
- **File**: `Rpom.Api/Endpoints/Erp/Reports/DetailedRevenueReportEndpoint.cs` (lines 1-29)
- **Permission**: `Permissions.ReportRevenue`
- **Handler**: `Rpom.Application/Reports/DetailedRevenueReport/DetailedRevenueReport.cs` (lines 1-92)
- **FE API**: `reportsApi.revenueDetail()` in `reports.ts:24-25`
- **FE Tab**: `NextERP/components/reports/DetailedRevenueTab.tsx`

#### Query
```csharp
public sealed record Query(ReportFilter Filter, int PageNumber = 1, int PageSize = 50) : IQuery<Response>;
```

#### Query logic (lines 34-91)
1. Filter `TicketInvoices` by date range + optional CounterId/AreaId/ShiftId
2. `.Include(i => i.Lines)` to eager-load line items
3. Paginated: `OrderByDescending(ClosedAt).Skip().Take()`
4. For each invoice batch, query `TicketPaymentDetails` in a single round-trip grouped by `TicketId`
5. Build each `BillRow` with payment methods as `"CASH"` or `"CASH + QR"` (concatenated distinct codes)

#### Response
```csharp
public sealed record Response(
    IReadOnlyList<BillRow> Bills, SummaryRow Summary,
    int PageNumber, int PageSize, int TotalCount);

public sealed record BillRow(
    int RowNumber, long TicketId, string TicketCode,
    DateTime ClosedAt, string TableCode, string AreaName, string CounterName,
    string ShiftName, string? WaiterName, string? ClosedByName,
    short GuestCount, int ItemCount,
    decimal Subtotal, decimal DiscountAmount, decimal ServiceChargeAmount,
    decimal VatAmount, decimal TotalAmount, decimal PaidAmount,
    decimal RefundAmount, string Status, string? CancellationReason,
    double DurationMinutes, string PaymentMethods);

public sealed record SummaryRow(
    int TotalBills, decimal TotalRevenue, decimal TotalDiscount,
    decimal TotalPaid, decimal AverageBill);
```

**Summary is over the whole filtered set, not the current page** — revenue/discount/paid totals are aggregated in SQL (`query.GroupBy(_ => 1).Select(...)`) **before** `Skip/Take`, so paging never changes the summary numbers.

**Header names**: `TicketInvoice` snapshots only `CounterId`/`AreaId`/`ShiftId`, so `AreaName`/`CounterName`/`ShiftName` are resolved with per-page lookup dictionaries against `Counters`/`Areas`/`Shifts` (previously returned empty strings). `PaymentMethods` is the distinct `PaymentMethod.Code` set, projected via `Join` (no `Include`). `Status` is always `"CLOSED"` (invoices exist only for closed tickets).

**Drill-down**: Row click in DetailedRevenueTab navigates to Tab Index 2 (Item Sales Detail) with `ticketId` set — `WinReports.tsx:105-108`.

---

### 3.3 Item Report

- **Endpoint**: `GET /api/reports/items?fromDate=&toDate=&categoryId=&counterId=&areaId=`
- **File**: `Rpom.Api/Endpoints/Erp/Reports/ItemReportEndpoint.cs` (lines 1-27)
- **Permission**: `Permissions.ReportItemConsumption`
- **Handler**: `Rpom.Application/Reports/ItemReport/ItemReport.cs` (lines 1-55)
- **FE API**: `reportsApi.items()` in `reports.ts:33-34`
- **FE Tab**: `NextERP/components/reports/ItemTab.tsx`

#### Query
```csharp
public sealed record Query(ReportFilter Filter) : IQuery<IReadOnlyList<Response>>;
```

#### Query logic (lines 20-53)
1. `JOIN TicketInvoiceLines WITH TicketInvoices` on `TicketInvoiceId` -> filter by `ClosedAt` range + CounterId/AreaId
2. Group by `(ItemId, ItemCode, ItemName, UomCode)`
3. Aggregate: `Sum(Quantity)`, `Sum(TotalAmount)`, `Sum(TotalDiscount)`, `Distinct(TicketInvoiceId).Count()`
4. Order by `TotalRevenue` descending

#### Response
```csharp
public sealed record Response(
    int ItemId, string ItemCode, string ItemName,
    string UomCode, decimal TotalQuantity,
    decimal TotalRevenue, decimal TotalDiscount,
    int BillCount);
```

**Note**: Line-level discount (`l.TotalDiscount`) is the sum of both `LineDiscountAmount + TicketDiscountAmount` per line (1-cap discount model always zeroes one of them).

---

### 3.4 Category Report

- **Endpoint**: `GET /api/reports/categories?fromDate=&toDate=&counterId=&areaId=`
- **File**: `Rpom.Api/Endpoints/Erp/Reports/CategoryReportEndpoint.cs` (lines 1-27)
- **Permission**: `Permissions.ReportItemConsumption`
- **Handler**: `Rpom.Application/Reports/CategoryReport/CategoryReport.cs` (lines 1-67)
- **FE API**: `reportsApi.categories()` in `reports.ts:30-31`
- **FE Tab**: `NextERP/components/reports/CategoryTab.tsx`

#### Query
```csharp
public sealed record Query(ReportFilter Filter) : IQuery<IReadOnlyList<Response>>;
```

#### Query logic (lines 19-66)
1. Load `TicketInvoiceLines` filtered by date range + CounterId/AreaId, `.Include(l => l.TicketInvoice)`
2. Collect distinct `ItemId`s -> query `ItemCategories` with `.Include(ic => ic.Category).ThenInclude(c => c.Parent)` for item-to-category mapping (the `ThenInclude` is required — `ParentCategoryName` reads `Category.Parent.Name`, which is null without it)
3. Each item may belong to multiple categories; the handler takes the **first** `Category` from the lookup (deterministic via `GroupBy().First()`)
4. Group lines by category -> aggregate quantity, revenue, discount
5. Order by `TotalRevenue` descending

#### Response
```csharp
public sealed record Response(
    int CategoryId, string CategoryName,
    string? ParentCategoryName,
    decimal TotalQuantity, decimal TotalRevenue, decimal TotalDiscount);
```

**Limitation**: Items without a category mapping fall under `CategoryId = 0` / `"Uncategorized"` (which has no parent). Classified categories now return `ParentCategoryName` correctly.

---

### 3.5 Top Seller Report

- **Endpoint**: `GET /api/reports/top-sellers?fromDate=&toDate=&counterId=&areaId=&topN=&by=`
- **File**: `Rpom.Api/Endpoints/Erp/Reports/TopSellerReportEndpoint.cs` (lines 1-28)
- **Permission**: `Permissions.ReportItemConsumption`
- **Handler**: `Rpom.Application/Reports/TopSellerReport/TopSellerReport.cs` (lines 1-58)
- **FE API**: `reportsApi.topSellers()` in `reports.ts:36-37`
- **FE Tab**: `NextERP/components/reports/TopSellerTab.tsx` — Syncfusion BarChart + Grid, configurable topN (10/20/50) and sort-by (revenue/quantity) via DropDown

#### Query
```csharp
public sealed record Query(ReportFilter Filter, int TopN = 10,
    string By = "revenue") : IQuery<IReadOnlyList<Response>>;
```

#### Query logic (lines 19-57)
1. Group `TicketInvoiceLines` by `(ItemId, ItemCode, ItemName)` in date range
2. Compute `grandTotal` as sum of all items' revenue
3. Sort descending by `TotalQty` (when `By` is `"quantity"` or the legacy `"qty"` — the FE sends `"quantity"`) or `TotalRev` (default)
4. Take `TopN`, assign rank, compute `PercentageOfTotal = itemRevenue / grandTotal * 100`

#### Response
```csharp
public sealed record Response(
    int Rank, int ItemId, string ItemCode, string ItemName,
    decimal TotalQuantity, decimal TotalRevenue,
    decimal PercentageOfTotal);
```

**EF limitation**: The GroupBy + Sum is executed server-side, then the ranked list is materialized in memory (lines 45-53). The `Take(TopN)` is applied client-side on the sorted in-memory list, not via SQL `LIMIT`. Acceptable for capstone scope (<10k items).

---

### 3.6 Item Sales Detail

- **Endpoint**: `GET /api/reports/items/detail?fromDate=&toDate=&counterId=&areaId=&ticketId=&pageNumber=&pageSize=` (no `categoryId` — bills are shown whole, so an item-level category filter would still list every line of a matched bill; the param was dropped rather than left declared-but-ignored)
- **File**: `Rpom.Api/Endpoints/Erp/Reports/ItemSalesDetailEndpoint.cs` (lines 1-31)
- **Permission**: `Permissions.ReportItemConsumption`
- **Handler**: `Rpom.Application/Reports/ItemSalesDetail/ItemSalesDetail.cs` (lines 1-93)
- **FE API**: `reportsApi.itemSalesDetail()` in `reports.ts:27-28`
- **FE Tab**: `NextERP/components/reports/ItemSalesDetailTab.tsx`

**Drill-down target**: Navigated from Detailed Revenue Report with pre-set `ticketId`.

#### Query
```csharp
public sealed record Query(ReportFilter Filter, long? TicketId = null,
    int PageNumber = 1, int PageSize = 20) : IQuery<Response>;
```

When `TicketId` is set, filter overrides date range — only that specific ticket is fetched (lines 48-49).

#### Query logic (lines 39-91)
1. `.Include(i => i.Lines)` on `TicketInvoices`
2. When `TicketId` is null: apply date range + CounterId/AreaId filters, paginated
3. Lines sorted by `DisplayOrder`
4. Build `BillItemRow` per line (Item, Uom, pricing, discount, modifier placeholder)

#### Response
```csharp
public sealed record Response(
    IReadOnlyList<BillWithItems> Bills, SummaryRow Summary,
    int PageNumber, int PageSize, int TotalCount);

public sealed record BillWithItems(
    int RowNumber, long TicketId, string TicketCode,
    DateTime ClosedAt, string TableCode, string AreaName,
    string? WaiterName, short GuestCount,
    decimal Subtotal, decimal DiscountAmount,
    decimal ServiceChargeAmount, decimal TotalAmount,
    decimal PaidAmount, string Status,
    IReadOnlyList<BillItemRow> Items);

public sealed record BillItemRow(
    int RowNumber, string ItemCode, string ItemName,
    string UomCode, decimal Quantity, decimal UnitPrice,
    decimal ChoicePricePerUnit, decimal VatPercent,
    decimal LineSubtotal, decimal DiscountAmount,
    decimal TotalAmount, string? Modifiers);

public sealed record SummaryRow(
    int TotalBills, int TotalItems, decimal TotalQuantity,
    decimal TotalRevenue, decimal TotalDiscount, decimal TotalPaid);
```

**Summary is over the whole filtered set, not the current page** — invoice totals and line totals (`TotalItems`, `TotalQuantity`) are aggregated in SQL before `Skip/Take`.

**Note**: `Modifiers` field is `null` in current implementation (line 80) — modifier details are a v2 feature.

---

### 3.7 Shift Report

- **Endpoint**: `GET /api/reports/shift?fromDate=&toDate=&counterId=&shiftId=`
- **File**: `Rpom.Api/Endpoints/Erp/Reports/ShiftReportEndpoint.cs` (lines 1-27)
- **Permission**: `Permissions.ReportShift` (`Permissions.cs:89`)
- **Handler**: `Rpom.Application/Reports/ShiftReport/ShiftReport.cs` (lines 1-83)
- **FE API**: `reportsApi.shift()` in `reports.ts:39-40`
- **FE Tab**: `NextERP/components/reports/ShiftTab.tsx`

#### Query
```csharp
public sealed record Query(ReportFilter Filter) : IQuery<IReadOnlyList<Response>>;
```

#### Query logic (lines 32-80)
1. Query `CashDrawerSessions` with `Status = CLOSED` and `ClosedAt` in date range
2. `.Include(d => d.Counter)` + `.Include(d => d.Shift)` for names
3. For each session, query `TicketInvoices` where `CounterId = session.CounterId` AND `ClosedAt BETWEEN session.OpenedAt AND session.ClosedAt`
4. Resolve payments for those tickets, split by `PaymentMethod.Code` ("CASH" vs "QR")
5. Use the shared `CashDrawerFinancialCalculator` to recompute expected cash from those closed-ticket
   CASH payments plus active session receives minus active session payments. The report does not trust
   the stored `ExpectedClosingCash` or `Variance`, so legacy sessions are displayed with the current formula.

**Default date range**: last 7 days (not 30 like other reports) — line 37: `db.Date.AddDays(-7)`.

#### Response
```csharp
public sealed record Response(
    long CashDrawerSessionId,
    int CounterId, string CounterName,
    int ShiftId, string ShiftName,
    string? OpenedByStaffName,
    string? ClosedByStaffName,
    DateTime OpenedAt,
    DateTime? ClosedAt,
    decimal OpeningCash,
    decimal? ExpectedClosingCash,
    decimal? ActualClosingCash,
    decimal? Variance,
    int TotalBills,
    decimal TotalRevenue,
    decimal CashRevenue,
    decimal QrRevenue);
```

**Key concept**: `ExpectedClosingCash = OpeningCash + CASH from invoices closed within the session + ActiveReceives - ActivePayments`; QR and payments on tickets that remain OPEN are excluded. `Variance = ActualClosingCash - recomputed ExpectedClosingCash`. `CloseCashDrawer`, `GetCashDrawerSummary`, and `ShiftReport` all call the same calculator, preventing the pre-close summary and saved close result from using different recognition rules. Positive variance = more counted cash than expected.

---

### 3.8 Ingredient Consumption

- **Endpoint**: `GET /api/reports/ingredient-consumption?fromDate=&toDate=&counterId=&itemId=`
- **File**: `Rpom.Api/Endpoints/Erp/Reports/IngredientConsumptionEndpoint.cs` (lines 1-27)
- **Permission**: `Permissions.ReportItemConsumption`
- **Handler**: `Rpom.Application/Reports/IngredientConsumption/IngredientConsumption.cs` (lines 1-93)
- **FE API**: `reportsApi.ingredientConsumption()` in `reports.ts:42-43`
- **FE Tab**: `NextERP/components/reports/IngredientTab.tsx`

#### Query
```csharp
public sealed record Query(ReportFilter Filter, int? ItemId = null) : IQuery<IReadOnlyList<Response>>;
```

#### Query logic (lines 19-91)
1. **Sold items in period**: group `TicketInvoiceLines` by `ItemId`, sum `Quantity` (lines 32-35)
2. **BOM lookup**: for each sold item, query `BomLines` — ingredient quantity per 1 unit of sellable item (lines 40-44)
3. **Stock lookup**: for each ingredient in BOM, query `ItemStocks` current quantity (lines 47-53)
4. **Compute**: `TotalConsumedQty = Σ( soldQty × BomLine.Quantity )` per ingredient (lines 56-67)
5. **PercentUsed**: `consumed / (currentStock + consumed) * 100` (line 87)
6. Optionally filter to a single ingredient via `ItemId` (lines 77-78)
7. Order by `TotalConsumedQty` descending

#### Response
```csharp
public sealed record Response(
    int IngredientItemId, string IngredientCode, string IngredientName,
    string BaseUomCode, decimal TotalConsumedQty,
    decimal CurrentStock, decimal PercentUsed);
```

**Data source (updated)**: reads **actual** consumption from the `StockMovement` ledger — sums `−QtyInBase` of `MovementType = DEDUCT` rows within `[from, to]`, grouped by `ItemId`. `QtyInBase` is already converted to the material's base UoM and covers both recipe-material deductions and direct-stockable-item deductions. `PercentUsed = consumed / (currentStock + consumed) × 100`. Replaces the old theoretical `sold quantity × BOM quantity` estimate (which ignored UoM conversion, missed direct-stockable items, and used close-time instead of cook-time). Stock is restaurant-wide, so **no `counterId` filter** (the endpoint no longer accepts it).

---

### 3.9 Stock Alert Report

- **Endpoint**: `GET /api/reports/stock-alert?search=&lowStock=`
- **File**: `Rpom.Api/Endpoints/Erp/Reports/StockAlertReportEndpoint.cs` (lines 1-24)
- **Permission**: `Permissions.ReportItemConsumption`
- **Handler**: `Rpom.Application/Reports/StockAlertReport/StockAlertReport.cs` (lines 1-63)
- **FE API**: `reportsApi.stockAlert()` in `reports.ts:45-46`
- **FE Tab**: `NextERP/components/reports/StockAlertTab.tsx`

#### Query
```csharp
public sealed record Query(string? Search, bool? LowStock) : IQuery<IReadOnlyList<Response>>;
```

**Note**: `StockAlertReport` does NOT use `ReportFilter` — it has no date range or Counter/Area/Shift filters. It's a real-time inventory snapshot.

#### Query logic (lines 20-62)
1. Query all `Items.Where(IsStockable && IsActive)` (lines 22-23)
2. Optional `Search` filter on `Code` or `Name` (case-insensitive `Contains`) (lines 24-28)
3. Load `ItemStocks` for matching items into dictionary (lines 38-42)
4. For each item, compute status:
   - `NEGATIVE` if `CurrentQty <= 0` — **always**, even when no threshold is configured (out-of-stock is an alert regardless; fixed — previously null-threshold items wrongly stayed `OK`)
   - `LOW` if a threshold is set AND `CurrentQty <= LowStockThreshold`
   - `OK` otherwise
5. If `LowStock == true`, filter to only `LOW` or `NEGATIVE` rows (lines 57-58)

#### Response
```csharp
public sealed record Response(
    int ItemId, string ItemCode, string ItemName,
    string BaseUomCode, string BaseUomName,
    decimal CurrentQty, decimal? LowStockThreshold,
    string Status, DateTime? LastMovementAt);
```

**Status triage** (FE can color-code by status):
- `OK` — stock is healthy
- `LOW` — at or below threshold; needs replenishment
- `NEGATIVE` — below zero; inventory error or unrecorded usage

---

## 4. Report Export

### 4.1 Interface

- **File**: `Rpom.Application/Abstraction/Export/IReportExportService.cs` (lines 1-16)

```csharp
public interface IReportExportService
{
    byte[] GeneratePdf<T>(string title, IReadOnlyList<string> headers,
        IReadOnlyList<T> rows, Func<T, IReadOnlyList<object>> cellSelector);

    byte[] GenerateExcel<T>(string title, IReadOnlyList<string> headers,
        IReadOnlyList<T> rows, Func<T, IReadOnlyList<object>> cellSelector);
}
```

### 4.2 Implementation: Syncfusion

- **File**: `Rpom.Infrastructure/Export/SyncfusionReportExportService.cs` (lines 1-100)
- **Packages**: `Syncfusion.Pdf.Net.Core` + `Syncfusion.XlsIO.Net.Core` — `Infrastructure.csproj:43-44`
- **Registered as**: `services.AddScoped<IReportExportService, SyncfusionReportExportService>()` — `Rpom.Infrastructure/DependencyInjection.cs:170`

**PDF generation** (lines 11-42):
- Creates `PdfDocument`, renders title (Helvetica 16pt) + timestamp (9pt) + data table
- Uses `PdfGrid` with `DataTable` as data source
- Bold headers, Helvetica font throughout
- Returns `byte[]`

**Excel generation** (lines 44-85):
- Creates `ExcelEngine` -> `Workbook` -> single `Worksheet`
- Title row (merged, bold, 14pt) at row 1
- Header row (bold) at row 3
- Data rows starting row 4
- DateTime values formatted as `"yyyy-MM-dd HH:mm"`
- Last column width auto-fit via `UsedRange.AutofitColumns()`
- Returns `byte[]`

### 4.3 Export Endpoint

- **File**: `Rpom.Api/Endpoints/Erp/Reports/ExportReportEndpoint.cs` (lines 1-131)
- **Route**: `GET /api/reports/{reportType}/export?format=pdf|excel`
- **Permission**: `Permissions.ReportExportExcel` (`Permissions.cs:91`)

**Flow**:
1. Parse `reportType` string -> call appropriate handler via `ISender.Send()` (lines 59-71)
2. Pass raw handler result to `ExportData()` which uses reflection to extract rows and headers (lines 74-130)
3. `ExtractRows()` looks for collection properties named `Items`, `Bills`, `Breakdown`, `Shifts`, `Categories` — or falls back to treating the data itself as `IEnumerable` (lines 92-111)
4. `ExtractHeaders()` gets property names from first row's type via reflection (lines 113-120)
5. Delegate to `IReportExportService.GeneratePdf` or `GenerateExcel`
6. Return `File(byte[], contentType, filename)` — download triggers in FE

**Report type mapping**:
| URL reportType | Handler | File:line |
|---|---|---|
| `revenue` | `RevenueReport.Query(filter, groupBy)` | `ExportReportEndpoint.cs:61` |
| `revenue-detail` | `DetailedRevenueReport.Query(filter, 1, 10000)` | `ExportReportEndpoint.cs:62` |
| `items-detail` | `ItemSalesDetail.Query(filter, ticketId, 1, 10000)` | `ExportReportEndpoint.cs:63` |
| `shift` | `ShiftReport.Query(filter)` | `ExportReportEndpoint.cs:64` |
| `categories` | `CategoryReport.Query(filter)` | `ExportReportEndpoint.cs:65` |
| `items` | `ItemReport.Query(filter)` | `ExportReportEndpoint.cs:66` |
| `top-sellers` | `TopSellerReport.Query(filter, topN, by)` | `ExportReportEndpoint.cs:67` |
| `ingredient-consumption` | `IngredientConsumption.Query(filter)` | `ExportReportEndpoint.cs:68` |
| `stock-alert` | `StockAlertReport.Query(search, lowStock)` | `ExportReportEndpoint.cs:69` |

**Note**: The export endpoint uses reflection-based row extraction rather than per-report type-specific converters. This means all public properties of the response DTO become columns — no column filtering or renaming. Acceptable for capstone scope; a production system would want per-report column definitions.

---

## 5. Entity Reference

| Report | Primary Table(s) | Joins/Related Tables |
|---|---|---|
| Revenue | **TicketInvoice** | TicketPaymentDetail, TicketInvoiceLine, OrderItem (cancelled), Ticket (open/cancelled counts) |
| Detailed Revenue | **TicketInvoice** | TicketInvoiceLine, TicketPaymentDetail |
| Item Report | **TicketInvoiceLine** + **TicketInvoice** | none |
| Category Report | **TicketInvoiceLine** | TicketInvoice, ItemCategory, Category |
| Top Seller | **TicketInvoiceLine** inside TicketInvoice | none |
| Item Sales Detail | **TicketInvoice** | TicketInvoiceLine |
| Shift Report | **CashDrawerSession** | Counter, Shift, TicketInvoice, TicketPaymentDetail |
| Ingredient Consumption | **TicketInvoiceLine** | BomLine, ItemStock, Item |
| Stock Alert | **Item** | ItemStock |

### Key domain entities

**TicketInvoice** — `Rpom.Domain/Sales/TicketInvoice.cs` (lines 1-52)
- Immutable snapshot created at ticket close
- Fields: `TicketId`, `TicketCode`, `CounterId`, `AreaId`, `ShiftId`, `TableId`, `GuestCount`, `WaiterName`, `ClosedByName`
- Money: `Subtotal`, `DiscountAmount`, `ServiceChargeAmount`, `VatAmount`, `TotalAmount`, `RoundingAdjustment`, `PaidAmount`, `RefundAmount`
- Timestamps: `OpenedAt`, `ClosedAt`
- Navigation: `Lines` (`ICollection<TicketInvoiceLine>`)

**TicketInvoiceLine** — `Rpom.Domain/Sales/TicketInvoiceLine.cs` (lines 1-37)
- Immutable line item within invoice
- Fields: `ItemId`, `ItemCode`, `ItemName`, `UomCode`, `Quantity`, `UnitPrice`, `ChoicePricePerUnit`, `LineSubtotal`, `TotalDiscount`, `TotalAmount`, `DisplayOrder`, pricing snapshots

**TicketPaymentDetail** — `Rpom.Domain/Sales/TicketPaymentDetail.cs` (lines 1-55)
- Single payment event: `TicketId`, `PaymentMethodId`, `Amount`, `Status` (PENDING/SUCCESS/CANCELLED/DELETED)
- Reports filter by `Status == TicketPaymentStatus.Success`
- `PaymentMethod.Code` is either "CASH" or "QR" (2 payment methods)

**OrderItem** — `Rpom.Domain/Sales/OrderItem.cs` (lines 1-122)
- Used by Revenue Report only for cancellation stats — `CancelledItemCount` (count of `Status == OrderItemStatus.Cancelled` rows) and `CancellationRate` (cancelled `Quantity` ÷ (sold + cancelled `Quantity`))
- **Not** a refund source. Refund amount = `Σ TicketInvoice.RefundAmount` (see §3.1). `PaymentMethod.Code` is read via an explicit `Join`, never lazy-loaded (lazy proxies are off)

**ItemStock** — `Rpom.Domain/Inventory/ItemStock.cs` (lines 1-31)
- 1:0..1 with Item (only for `IsStockable=true` items)
- `CurrentQty`, `ReservedQty`, `LastMovementAt`

**BomLine** — `Rpom.Domain/Inventory/BomLine.cs` (lines 1-35)
- Recipe: `SellableItemId` + `MaterialItemId` + `Quantity` (ingredient per unit)
- `IsActive` flag

**CashDrawerSession** — `Rpom.Domain/Sales/CashDrawer/CashDrawerSession.cs` (lines 1-75)
- `CounterId`, `ShiftId`, `OpeningCash`, `ExpectedClosingCash`, `ActualClosingCash`, `Variance`
- Status lifecycle: OPEN -> CLOSED

---

## 6. Design Decisions

### 6.1 Why reports read from TicketInvoice, not Ticket

| Property | Ticket | TicketInvoice |
|---|---|---|
| Mutability | Mutable while OPEN, money fields recomputed on each change | Immutable snapshot, written once at close |
| Available for all tickets | Yes (including OPEN) | Only CLOSED tickets generate an invoice |
| Time-consistent | No — a discount change today changes historical ticket | Yes — bill at close time is frozen forever |
| Report stable across reruns | No — running same report twice may differ | Yes — deterministic |

**Decision**: All revenue/sales reports read `TicketInvoice` exclusively. A ticket must be CLOSED to appear in financial reports. This is documented in `TicketInvoice.cs:6-9`:
> "IMMUTABLE snapshot of the final bill at ticket close time. Created ONCE when ticket transitions OPEN -> CLOSED within CloseTicket handler. Never updated or deleted after creation — source of truth for all reports."

### 6.2 Why server-side computation (not FE aggregation)

| Factor | Server-side | FE aggregation |
|---|---|---|
| Data volume | All rows in date range | Would need to transfer all invoice data to browser |
| Consistency | Single query, single transaction snapshot | N requests, potential read-skew |
| Export | Server generates PDF/Excel natively | FE would need client-side PDF lib |
| Computation cost | DB/App server (scalable) | Browser tab (limited) |

**Decision**: All aggregation and grouping runs in the C# handler (`Rpom.Application/Reports`), not in SQL and not in the browser. EF Core translates to PostgreSQL queries; the `ToListAsync()` materialization boundary is clearly visible. The handler computes metrics, comparison periods, and breakdowns in-memory from the filtered and loaded data.

### 6.3 Why Syncfusion (not a free library)

| Factor | Syncfusion (Pdf.Net.Core + XlsIO.Net.Core) | Free alternative (e.g. ClosedXML, QuestPDF) |
|---|---|---|
| License | Commercial (Community License available for individuals/small businesses) | Open source |
| Feature set | Full PDF + Excel generation, grid table, styling | Excel: ClosedXML (excellent). PDF: QuestPDF (good, Apache 2.0) |
| Consistency | Same vendor for PDF and Excel — API symmetry | Different libraries for PDF vs Excel |
| Current usage | Syncfusion already used in FE (EJ2 React components: Tab, Grid, Chart, DatePicker, DropDown) | Would introduce new dependency |
| Reason | **Reuse**: FE already uses Syncfusion EJ2 widgets (`@syncfusion/ej2-react-*`). Adding Syncfusion for BE export keeps the vendor consistent across the stack. License cost is sunk. | Minimal savings |

**Decision**: Use Syncfusion for BE export because the FE already depends on it. Adding a second vendor (e.g. ClosedXML) for Excel generation would increase dependency surface without benefit. See `Rpom.Infrastructure/DependencyInjection.cs:170` for registration and `Infrastructure.csproj:43-44` for package references.

### 6.4 Why reflection-based export (not per-report converters)

The `ExportData` method in `ExportReportEndpoint.cs:74-130` uses `BindingFlags.Public | BindingFlags.Instance` reflection to extract property names as column headers and property values as cells. This avoids writing 9 separate converters, at the cost of:
- No column reordering or renaming
- No formatting customization per report
- All public properties become columns

This is acceptable for capstone scope; a production v2 would implement per-report column mappings.

### 6.5 Why StockAlert has no date range

`StockAlertReport` queries real-time inventory snapshots (`ItemStock.CurrentQty`) rather than historical data. It is used for immediate operational alerts ("what needs restocking now"), not period-over-period analysis. Hence no `ReportFilter` and no date range — `StockAlertReport.cs:10-11`.

### 6.6 Ingredient Consumption reads the StockMovement ledger

Ingredient Consumption reports **actual** consumption from the `StockMovement` ledger (`MovementType = DEDUCT` rows), not a BOM-based projection. `StockMovementService` writes these DEDUCT rows at cook time with `QtyInBase` already converted to the material's base UoM, so summing `−QtyInBase` over the period gives real usage — including direct-stockable items sold without a recipe, which the old BOM projection missed. The earlier theoretical approach (`sold quantity × recipe quantity`) is retired.

---

## 7. Seeding

- **File**: `Rpom.Infrastructure/Database/Seeding/ReportDemoSeeder.cs` (lines 1-422)
- **Scope**: 2 counters, 4 areas (VIP/Thuong per counter), 8 items, 2 shifts, 7 days of ticket data
- **Daily volume**: 4-8 bills per counter per day, each with 1-5 items
- **Fixed random seed**: `Random(42)` ensures reproducible demo data
- **Payment distribution**: 60% CASH, 30% mixed CASH+QR (for bills > 300k), 10% QR-only
- **Discount probability**: 15% chance per bill, ~10% discount amount
- **Idempotent**: checks `TicketInvoices.Any()` before seeding, skips if data exists

---

## 8. FE Tab Summary

| Index | Label (Vietnamese) | Tab Component | FE API Method | reportType string |
|---|---|---|---|---|
| 0 | Doanh thu | `RevenueTab.tsx` | `reportsApi.revenue()` | `revenue` |
| 1 | DS phiếu | `DetailedRevenueTab.tsx` | `reportsApi.revenueDetail()` | `revenue-detail` |
| 2 | Bán hàng | `ItemSalesDetailTab.tsx` | `reportsApi.itemSalesDetail()` | `items-detail` |
| 3 | Danh mục | `CategoryTab.tsx` | `reportsApi.categories()` | `categories` |
| 4 | Món hàng | `ItemTab.tsx` | `reportsApi.items()` | `items` |
| 5 | Top bán chạy | `TopSellerTab.tsx` | `reportsApi.topSellers()` | `top-sellers` |
| 6 | Ca làm việc | `ShiftTab.tsx` | `reportsApi.shift()` | `shift` |
| 7 | Nguyên liệu | `IngredientTab.tsx` | `reportsApi.ingredientConsumption()` | `ingredient-consumption` |
| 8 | Tồn kho | `StockAlertTab.tsx` | `reportsApi.stockAlert()` | `stock-alert` |

Source: `WinReports.tsx:30-51`, `reports.ts:20-47`.

---

## 9. BE Endpoint Summary

| Method | Route | Permission | Handler File |
|---|---|---|---|
| GET | `/api/reports/revenue` | `report:revenue` | `RevenueReportEndpoint.cs` |
| GET | `/api/reports/revenue/detail` | `report:revenue` | `DetailedRevenueReportEndpoint.cs` |
| GET | `/api/reports/items` | `report:item_consumption` | `ItemReportEndpoint.cs` |
| GET | `/api/reports/categories` | `report:item_consumption` | `CategoryReportEndpoint.cs` |
| GET | `/api/reports/top-sellers` | `report:item_consumption` | `TopSellerReportEndpoint.cs` |
| GET | `/api/reports/items/detail` | `report:item_consumption` | `ItemSalesDetailEndpoint.cs` |
| GET | `/api/reports/shift` | `report:shift` | `ShiftReportEndpoint.cs` |
| GET | `/api/reports/ingredient-consumption` | `report:item_consumption` | `IngredientConsumptionEndpoint.cs` |
| GET | `/api/reports/stock-alert` | `report:item_consumption` | `StockAlertReportEndpoint.cs` |
| GET | `/api/reports/{reportType}/export` | `report:export_excel` | `ExportReportEndpoint.cs` |

All endpoints use `RequireAuthorization(Permissions.<Code>)`, `.WithTags("Reports")`, and return `ApiResult<T>` via `result.MatchOk()`.
