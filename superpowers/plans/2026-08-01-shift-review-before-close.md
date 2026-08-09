# Shift Review Before Close — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a financial review screen between cash counting and close confirmation when ending a cashier shift.

**Architecture:** New backend endpoint `GET /api/cash-drawers/{id}/summary` returns financial data for an open cash drawer session. Frontend adds a 3-step flow: count cash → review summary → confirm close.

**Tech Stack:** ASP.NET Core + MediatR + EF Core (backend), React + React Router + TypeScript (frontend)

---

## File Structure

### Backend (Rpom-backend)

| File | Action | Purpose |
|---|---|---|
| `src/Rpom.Application/Access/Permissions.cs` | Modify | Add `CashDrawerViewSummary` const |
| `src/Rpom.Application/Access/RolePermissionDefaults.cs` | Modify | Grant new permission to Cashier + Manager roles |
| `src/Rpom.Infrastructure/Database/Seeding/Essential/AccessSeeder.cs` | Modify | Seed new permission row |
| `src/Rpom.Application/CashDrawers/GetCashDrawerSummary/GetCashDrawerSummary.cs` | Create | Handler + Response + Query |
| `src/Rpom.Api/Endpoints/Cashier/CashDrawers/GetCashDrawerSummaryEndpoint.cs` | Create | Endpoint mapping |

### Frontend (Operations-Management-System-FE)

| File | Action | Purpose |
|---|---|---|
| `src/services/cashDrawerService.ts` | Modify | Add `DrawerSummaryResponse` + `getDrawerSummary()` |
| `src/constants/permissions.ts` | Modify | Add `CASH_DRAWER_VIEW_SUMMARY` const |
| `src/components/ClockInPanel/ShiftReviewPanel.tsx` | Create | Review screen component |
| `src/components/ClockInPanel/ClockInPanel.tsx` | Modify | Change "Ra ca" button → "Xem tổng kết", navigate to review |
| `src/pages/ClockInPage/ClockInPage.tsx` | Modify | Handle `mode=review` → render ShiftReviewPanel |
| `src/config/router.tsx` | No change | Route already uses `mode` query param pattern |

---

## Task 1: Backend — Add Permission

**Files:**
- Modify: `src/Rpom.Application/Access/Permissions.cs:55`
- Modify: `src/Rpom.Application/Access/RolePermissionDefaults.cs`
- Modify: `src/Rpom.Infrastructure/Database/Seeding/Essential/AccessSeeder.cs:130`

- [ ] **Step 1: Add permission constant**

In `Permissions.cs`, add after `CashDrawerClose` (line ~57):

```csharp
public const string CashDrawerViewSummary = "cash_drawer:view_summary";
```

- [ ] **Step 2: Grant to roles**

In `RolePermissionDefaults.cs`, add `Permissions.CashDrawerViewSummary` to both `[Roles.Manager]` and `[Roles.Cashier]` arrays (after `CashDrawerClose`).

- [ ] **Step 3: Seed permission**

In `AccessSeeder.cs`, add to the permissions tuple list (after the `CashDrawerClose` row, around line 130):

```csharp
(Permissions.CashDrawerViewSummary, "View cash drawer session summary", PermissionGroups.Cashier),
```

- [ ] **Step 4: Verify build**

```bash
cd Rpom-backend && dotnet build src/Rpom.Api
```

Expected: Build succeeds.

- [ ] **Step 5: Commit**

```bash
git add src/Rpom.Application/Access/Permissions.cs src/Rpom.Application/Access/RolePermissionDefaults.cs src/Rpom.Infrastructure/Database/Seeding/Essential/AccessSeeder.cs
git commit -m "feat: add cash_drawer:view_summary permission"
```

---

## Task 2: Backend — GetCashDrawerSummary Handler

**Files:**
- Create: `src/Rpom.Application/CashDrawers/GetCashDrawerSummary/GetCashDrawerSummary.cs`

**Pattern reference:** Follow `GetCurrentCashDrawer.cs` for query pattern, `ShiftReport.cs` for financial aggregation.

- [ ] **Step 1: Create handler file**

Create `src/Rpom.Application/CashDrawers/GetCashDrawerSummary/GetCashDrawerSummary.cs`:

```csharp
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Domain.Common;
using Rpom.Domain.Documents;
using Rpom.Domain.Sales;
using Rpom.Domain.Sales.CashDrawer;

namespace Rpom.Application.CashDrawers.GetCashDrawerSummary;

/// <summary>
///     Lấy tổng quan tài chính cho một CashDrawerSession (cả OPEN và CLOSED).
///     Dùng cho màn hình review trước khi ra ca.
/// </summary>
public static class GetCashDrawerSummary
{
    public sealed record Query(long CashDrawerSessionId) : IQuery<Response>;

    public sealed record Response(
        long CashDrawerSessionId,
        int CounterId,
        string CounterName,
        int ShiftId,
        string ShiftName,
        string OpenedByStaffName,
        DateTime OpenedAt,
        decimal OpeningCash,
        int TotalBills,
        decimal TotalRevenue,
        decimal CashRevenue,
        decimal QrRevenue,
        decimal TotalReceive,
        decimal TotalPayment,
        decimal ExpectedClosingCash);

    internal sealed class Handler(IDbContext db) : IQueryHandler<Query, Response>
    {
        public async Task<Result<Response>> Handle(Query request, CancellationToken ct)
        {
            var session = await db.CashDrawerSessions
                .Include(x => x.Counter)
                .Include(x => x.Shift)
                .Include(x => x.OpenedByStaff)
                .FirstOrDefaultAsync(x => x.Id == request.CashDrawerSessionId, ct);

            if (session is null)
                return Result.Failure<Response>(CashDrawerErrors.NotFound);

            DateTime now = DateTime.UtcNow;

            // Đếm bill đã đóng trong khoảng thời gian session
            var tickets = await db.TicketInvoices
                .Where(t => t.CounterId == session.CounterId
                    && t.ClosedAt >= session.OpenedAt
                    && t.ClosedAt <= now)
                .ToListAsync(ct);

            var ticketIds = tickets.Select(t => t.TicketId).ToList();

            // Chi tiết thanh toán thành công
            var payments = ticketIds.Count > 0
                ? await db.TicketPaymentDetails
                    .Where(p => ticketIds.Contains(p.TicketId) && p.Status == TicketPaymentStatus.Success)
                    .Join(db.PaymentMethods, p => p.PaymentMethodId, m => m.Id,
                        (p, m) => new { m.Code, p.Amount })
                    .ToListAsync(ct)
                : [];

            // Phiếu thu
            decimal totalReceive = await db.Receives
                .Where(r => r.CashDrawerSessionId == session.Id
                    && r.Document.Status == DocumentStatus.Active)
                .SumAsync(r => (decimal?)r.Amount, ct) ?? 0m;

            // Phiếu chi
            decimal totalPayment = await db.Payments
                .Where(p => p.CashDrawerSessionId == session.Id
                    && p.Document.Status == DocumentStatus.Active)
                .SumAsync(p => (decimal?)p.Amount, ct) ?? 0m;

            decimal cashRevenue = payments
                .Where(p => p.Code == PaymentMethodCodes.Cash)
                .Sum(p => p.Amount);
            decimal qrRevenue = payments
                .Where(p => p.Code == PaymentMethodCodes.Qr)
                .Sum(p => p.Amount);
            decimal totalRevenue = tickets.Sum(t => t.TotalAmount);

            decimal expectedClosingCash = session.OpeningCash + cashRevenue + totalReceive - totalPayment;

            return Result.Success(new Response(
                session.Id,
                session.CounterId,
                session.Counter.Name,
                session.ShiftId,
                session.Shift.Name,
                session.OpenedByStaff.FullName,
                session.OpenedAt,
                session.OpeningCash,
                tickets.Count,
                totalRevenue,
                cashRevenue,
                qrRevenue,
                totalReceive,
                totalPayment,
                expectedClosingCash));
        }
    }
}
```

- [ ] **Step 2: Verify build**

```bash
cd Rpom-backend && dotnet build src/Rpom.Api
```

Expected: Build succeeds. If `CashDrawerErrors.NotFound` doesn't exist, check `src/Rpom.Domain/Sales/CashDrawer/CashDrawerErrors.cs` for the correct error constant name.

- [ ] **Step 3: Commit**

```bash
git add src/Rpom.Application/CashDrawers/GetCashDrawerSummary/
git commit -m "feat: add GetCashDrawerSummary handler"
```

---

## Task 3: Backend — GetCashDrawerSummary Endpoint

**Files:**
- Create: `src/Rpom.Api/Endpoints/Cashier/CashDrawers/GetCashDrawerSummaryEndpoint.cs`

**Pattern reference:** Follow `GetCurrentCashDrawerEndpoint.cs`.

- [ ] **Step 1: Create endpoint file**

Create `src/Rpom.Api/Endpoints/Cashier/CashDrawers/GetCashDrawerSummaryEndpoint.cs`:

```csharp
using MediatR;
using Rpom.Api.Results;
using Rpom.Application.Access;
using Rpom.Application.CashDrawers.GetCashDrawerSummary;
using Rpom.Domain.Common;

namespace Rpom.Api.Endpoints.Cashier.CashDrawers;

internal sealed class GetCashDrawerSummaryEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapGet("api/cash-drawers/{id:long}/summary",
                async (long id, ISender sender, CancellationToken ct) =>
                {
                    Result<GetCashDrawerSummary.Response> result =
                        await sender.Send(new GetCashDrawerSummary.Query(id), ct);
                    return result.MatchOk();
                })
            .RequireAuthorization(Permissions.CashDrawerViewSummary)
            .WithTags("CashDrawers")
            .WithName("GetCashDrawerSummary")
            .Produces<ApiResult<GetCashDrawerSummary.Response>>()
            .ProducesProblem(StatusCodes.Status404NotFound)
            .WithSummary("Get financial summary for a cash drawer session.")
            .WithDescription("""
    Request: route id (long). Response: 200 OK — JSON GetCashDrawerSummary.Response
    with bills, revenue breakdown, cash flow, and expected closing cash.
""");
    }
}
```

- [ ] **Step 2: Verify build**

```bash
cd Rpom-backend && dotnet build src/Rpom.Api
```

Expected: Build succeeds.

- [ ] **Step 3: Commit**

```bash
git add src/Rpom.Api/Endpoints/Cashier/CashDrawers/GetCashDrawerSummaryEndpoint.cs
git commit -m "feat: add GetCashDrawerSummary endpoint"
```

---

## Task 4: Frontend — API Function + Permission Constant

**Files:**
- Modify: `src/services/cashDrawerService.ts`
- Modify: `src/constants/permissions.ts`

- [ ] **Step 1: Add DrawerSummaryResponse type and API function**

At the end of `cashDrawerService.ts`, add:

```typescript
export interface DrawerSummaryResponse {
  cashDrawerSessionId: number
  counterId: number
  counterName: string
  shiftId: number
  shiftName: string
  openedByStaffName: string
  openedAt: string
  openingCash: number
  totalBills: number
  totalRevenue: number
  cashRevenue: number
  qrRevenue: number
  totalReceive: number
  totalPayment: number
  expectedClosingCash: number
}

export function getDrawerSummary(drawerId: number): Promise<BaseResponse<DrawerSummaryResponse>> {
  return api.get<DrawerSummaryResponse>(`/api/cash-drawers/${drawerId}/summary`)
}
```

- [ ] **Step 2: Add permission constant**

In `src/constants/permissions.ts`, add after `CASH_DRAWER_CLOSE`:

```typescript
CASH_DRAWER_VIEW_SUMMARY: 'cash_drawer:view_summary',
```

- [ ] **Step 3: Verify TypeScript compiles**

```bash
cd Operations-Management-System-FE && npx tsc --noEmit
```

Expected: No errors.

- [ ] **Step 4: Commit**

```bash
git add src/services/cashDrawerService.ts src/constants/permissions.ts
git commit -m "feat: add getDrawerSummary API + permission constant"
```

---

## Task 5: Frontend — ShiftReviewPanel Component

**Files:**
- Create: `src/components/ClockInPanel/ShiftReviewPanel.tsx`

- [ ] **Step 1: Create ShiftReviewPanel component**

Create `src/components/ClockInPanel/ShiftReviewPanel.tsx`:

```tsx
import { useEffect, useState } from 'react'
import { useLocation, useNavigate } from 'react-router-dom'
import { ROUTES } from '@/constants/routes'
import { STORAGE_KEYS } from '@/constants/storage'
import * as cashDrawerService from '@/services/cashDrawerService'
import type { CashCountInput, DrawerSummaryResponse, GetCurrentDrawerResponse } from '@/services/cashDrawerService'
import { notify } from '@/services/notify'
import { useAuth } from '@/hooks/useAuth'
import { cn } from '@/utils/cn'
import { formatCurrency } from '@/utils/format'
import { getStaffWorkRoute } from '@/utils/staffWorkRoute'

/** Route state passed from ClockInPanel when navigating to review. */
export interface ReviewRouteState {
  closingCashCounts: CashCountInput[]
  actualTotal: number
}

function SummaryRow({ label, value, bold, color }: {
  label: string
  value: string
  bold?: boolean
  color?: string
}) {
  return (
    <div className="flex items-center justify-between py-2 text-sm">
      <span className={cn('text-[#454652]', bold && 'font-extrabold')}>{label}</span>
      <span className={cn('tabular-nums font-semibold', color ?? 'text-[#071e27]', bold && 'font-extrabold')}>
        {value}
      </span>
    </div>
  )
}

export function ShiftReviewPanel() {
  const navigate = useNavigate()
  const location = useLocation()
  const { user, isLoading, logout } = useAuth()
  const workRoute = getStaffWorkRoute()

  const state = location.state as ReviewRouteState | null
  const closingCashCounts = state?.closingCashCounts ?? []
  const actualTotal = state?.actualTotal ?? 0

  const counterIdRaw = localStorage.getItem(STORAGE_KEYS.SELECTED_COUNTER)
  const counterName = localStorage.getItem('oms_counter_name') || 'Quầy'

  const [drawer, setDrawer] = useState<GetCurrentDrawerResponse | null>(null)
  const [summary, setSummary] = useState<DrawerSummaryResponse | null>(null)
  const [loading, setLoading] = useState(true)
  const [submitting, setSubmitting] = useState(false)

  // Load current drawer + summary
  useEffect(() => {
    if (!counterIdRaw) return
    const counterId = parseInt(counterIdRaw, 10)
    let active = true

    async function load() {
      try {
        const drawerRes = await cashDrawerService.getCurrentDrawer(counterId)
        if (!active) return
        if (!drawerRes.isSuccess || !drawerRes.data) {
          notify.error('Không tìm thấy ca đang mở.')
          navigate(ROUTES.CLOCK_IN + '?mode=close', { replace: true })
          return
        }
        setDrawer(drawerRes.data)

        const summaryRes = await cashDrawerService.getDrawerSummary(drawerRes.data.id)
        if (!active) return
        if (summaryRes.isSuccess && summaryRes.data) {
          setSummary(summaryRes.data)
        } else {
          notify.apiError(summaryRes)
        }
      } catch {
        if (active) notify.error('Không thể kết nối tới máy chủ')
      } finally {
        if (active) setLoading(false)
      }
    }

    void load()
    return () => { active = false }
  }, [counterIdRaw, navigate])

  // Redirect if no state (user navigated directly without counting cash)
  useEffect(() => {
    if (!loading && closingCashCounts.length === 0) {
      navigate(ROUTES.CLOCK_IN + '?mode=close', { replace: true })
    }
  }, [loading, closingCashCounts.length, navigate])

  async function handleConfirmClose() {
    if (!drawer) return
    setSubmitting(true)
    try {
      const res = await cashDrawerService.closeDrawer(drawer.id, {
        closingCashCounts,
      })
      if (res.isSuccess) {
        notify.success('Ra ca thành công')
        navigate(ROUTES.MODULE_SELECTION, { replace: true })
      } else {
        notify.apiError(res)
      }
    } catch {
      notify.error('Không thể kết nối tới máy chủ')
    } finally {
      setSubmitting(false)
    }
  }

  function handleLogout() {
    navigate(ROUTES.MODULE_SELECTION, { replace: true })
    logout()
  }

  if (loading || !summary || !drawer) {
    return (
      <div className="flex min-h-0 flex-1 items-center justify-center text-sm font-semibold text-[#767683]">
        Đang tải tổng kết…
      </div>
    )
  }

  const variance = actualTotal - summary.expectedClosingCash
  const hasVariance = variance !== 0

  return (
    <div className="flex min-h-0 flex-1 flex-col bg-[#f3faff]">
      {/* Header */}
      <header className="flex shrink-0 items-center justify-between px-4 py-2.5 text-white bg-[#ba1a1a]">
        <div className="flex items-center gap-3 min-w-0">
          <h1 className="m-0 truncate text-sm font-extrabold md:text-base">
            Tổng kết ra ca — {counterName}
          </h1>
          <span className="hidden sm:inline text-xs text-white/75">
            {summary.shiftName} · Mở lúc {new Date(summary.openedAt).toLocaleTimeString('vi-VN', { hour: '2-digit', minute: '2-digit' })}
          </span>
        </div>
        <div className="flex items-center gap-2 shrink-0">
          <button
            type="button"
            onClick={handleLogout}
            disabled={isLoading}
            className="flex shrink-0 items-center gap-2 rounded-lg border border-white/30 bg-white/10 px-3 py-1.5 text-xs font-semibold text-white transition hover:bg-white/20 disabled:opacity-60"
          >
            {isLoading ? '…' : 'Đăng xuất'}
          </button>
        </div>
      </header>

      {/* Body */}
      <div className="flex min-h-0 flex-1 items-center justify-center p-4">
        <div className="w-full max-w-lg rounded-2xl border border-[#c6c5d4] bg-white shadow-sm overflow-hidden">

          {/* Session info */}
          <div className="px-5 py-4 border-b border-[#c6c5d4] bg-[#f3faff]">
            <p className="m-0 text-sm font-semibold text-[#071e27]">
              NV mở: {summary.openedByStaffName}
            </p>
            <p className="m-0 text-xs text-[#767683] mt-0.5">
              Quầy: {summary.counterName} · Ca: {summary.shiftName}
            </p>
          </div>

          {/* Tổng quan */}
          <div className="px-5 py-4 border-b border-[#c6c5d4]">
            <h3 className="m-0 mb-2 text-xs font-extrabold uppercase tracking-wide text-[#454652]">
              📊 Tổng quan
            </h3>
            <SummaryRow label="Số bill" value={String(summary.totalBills)} />
            <SummaryRow label="Tổng doanh thu" value={formatCurrency(summary.totalRevenue)} bold />
          </div>

          {/* Chi tiết dòng tiền */}
          <div className="px-5 py-4 border-b border-[#c6c5d4]">
            <h3 className="m-0 mb-2 text-xs font-extrabold uppercase tracking-wide text-[#454652]">
              💰 Chi tiết dòng tiền
            </h3>
            <SummaryRow label="Doanh thu tiền mặt" value={formatCurrency(summary.cashRevenue)} />
            <SummaryRow label="Doanh thu QR" value={formatCurrency(summary.qrRevenue)} />
            <SummaryRow label="Phiếu thu" value={formatCurrency(summary.totalReceive)} />
            <SummaryRow label="Phiếu chi" value={formatCurrency(summary.totalPayment)} />
          </div>

          {/* Đối chiếu két */}
          <div className="px-5 py-4">
            <h3 className="m-0 mb-2 text-xs font-extrabold uppercase tracking-wide text-[#454652]">
              🔍 Đối chiếu két
            </h3>
            <SummaryRow label="Tiền đầu ca" value={formatCurrency(summary.openingCash)} />
            <SummaryRow label="Kỳ vọng cuối ca" value={formatCurrency(summary.expectedClosingCash)} />
            <SummaryRow label="Thực tế đếm" value={formatCurrency(actualTotal)} bold />
            <div className={cn(
              'flex items-center justify-between py-2 text-sm rounded-lg px-3 mt-1',
              hasVariance ? 'bg-[#fff0f0]' : 'bg-[#f0fff4]',
            )}>
              <span className="font-extrabold text-[#454652]">Chênh lệch</span>
              <span className={cn(
                'tabular-nums font-extrabold text-base',
                hasVariance ? 'text-[#ba1a1a]' : 'text-[#15803d]',
              )}>
                {hasVariance && variance > 0 ? '+' : ''}{formatCurrency(variance)}
              </span>
            </div>
          </div>

          {/* Actions */}
          <div className="flex items-center justify-between px-5 py-4 border-t border-[#c6c5d4] bg-[#f3faff]">
            <button
              type="button"
              onClick={() => navigate(ROUTES.CLOCK_IN + '?mode=close')}
              disabled={submitting}
              className="rounded-lg border border-[#c6c5d4] bg-white px-4 py-2 text-sm font-semibold text-[#454652] transition hover:bg-[#f3faff] disabled:opacity-60"
            >
              ← Quay lại sửa
            </button>
            <button
              type="button"
              onClick={handleConfirmClose}
              disabled={submitting}
              className="flex items-center gap-2 rounded-xl border border-[#9e1515] bg-[#ba1a1a] px-5 py-3 text-white shadow-md transition hover:bg-[#9e1515] disabled:opacity-60"
            >
              <span className="text-sm font-extrabold">
                {submitting ? 'Đang lưu…' : 'Xác nhận ra ca →'}
              </span>
            </button>
          </div>

        </div>
      </div>
    </div>
  )
}
```

- [ ] **Step 2: Verify TypeScript compiles**

```bash
cd Operations-Management-System-FE && npx tsc --noEmit
```

Expected: No errors (may have warnings about unused imports if `getStaffWorkRoute` is not used).

- [ ] **Step 3: Commit**

```bash
git add src/components/ClockInPanel/ShiftReviewPanel.tsx
git commit -m "feat: add ShiftReviewPanel component"
```

---

## Task 6: Frontend — Wire ClockInPanel + ClockInPage

**Files:**
- Modify: `src/components/ClockInPanel/ClockInPanel.tsx`
- Modify: `src/pages/ClockInPage/ClockInPage.tsx`
- Modify: `src/components/ClockInPanel/index.ts` (if exists, export ShiftReviewPanel)

- [ ] **Step 1: Modify ClockInPanel — change close button behavior**

In `ClockInPanel.tsx`, find the `handleCloseDrawer` function and the close button `onClick`. Change the flow:

1. Replace the close button's `onClick={handleCloseDrawer}` with a new handler that navigates to review instead of closing directly.

Add this function inside the `ClockInPanel` component (before the `return`):

```typescript
function handleNavigateToReview() {
  if (!canShiftClose) return
  if (!currentDrawer) return

  let counts: cashDrawerService.CashCountInput[]
  if (isShiftOnlyModule) {
    // Shift-only modules skip review, close directly
    handleCloseDrawer()
    return
  } else {
    counts = denoms
      .filter((d) => (quantities[d.id] || 0) > 0)
      .map((d) => ({ denominationId: d.id, quantity: quantities[d.id] || 0 }))
    if (counts.length === 0) {
      notify.error('Vui lòng nhập ít nhất một mệnh giá tiền đếm cuối ca.')
      return
    }
  }

  const actualTotal = denoms.reduce((s, d) => s + d.faceValue * (quantities[d.id] || 0), 0)

  navigate(ROUTES.CLOCK_IN + '?mode=review', {
    state: { closingCashCounts: counts, actualTotal },
  })
}
```

2. In the close button JSX (both the shift-only and cashier versions), change `onClick={handleCloseDrawer}` to `onClick={handleNavigateToReview}` and change button text from `'Ra ca'` to `'Xem tổng kết'`.

There are **3 close buttons** in the file:
- Shift-only module close button (around line ~460)
- Cashier close button in keypad section (around line ~680)
- The `canCloseDrawer` guard references

For each close button, change:
```tsx
// OLD:
onClick={handleCloseDrawer}
<span ...>{isSubmitting ? 'Đang lưu…' : 'Ra ca'}</span>

// NEW:
onClick={handleNavigateToReview}
<span ...>{isSubmitting ? 'Đang lưu…' : 'Xem tổng kết'}</span>
```

Note: The shift-only module button should keep `onClick={handleCloseDrawer}` since they skip review.

- [ ] **Step 2: Modify ClockInPage to handle mode=review**

In `ClockInPage.tsx`, update to:

```tsx
import { useSearchParams } from 'react-router-dom'
import { ClockInPanel } from '@/components/ClockInPanel'
import { ShiftReviewPanel } from '@/components/ClockInPanel/ShiftReviewPanel'

export function ClockInPage() {
  const [searchParams] = useSearchParams()
  const mode = searchParams.get('mode')

  if (mode === 'review') {
    return (
      <main className="flex min-h-0 flex-1 flex-col">
        <ShiftReviewPanel />
      </main>
    )
  }

  return (
    <main className="flex min-h-0 flex-1 flex-col">
      <ClockInPanel />
    </main>
  )
}
```

- [ ] **Step 3: Verify TypeScript compiles**

```bash
cd Operations-Management-System-FE && npx tsc --noEmit
```

Expected: No errors.

- [ ] **Step 4: Commit**

```bash
git add src/components/ClockInPanel/ClockInPanel.tsx src/pages/ClockInPage/ClockInPage.tsx
git commit -m "feat: wire shift review flow into ClockInPanel + ClockInPage"
```

---

## Task 7: Smoke Test

- [ ] **Step 1: Start backend**

```bash
cd Rpom-backend && dotnet run --project src/Rpom.Api
```

- [ ] **Step 2: Start frontend**

```bash
cd Operations-Management-System-FE && npm run dev
```

- [ ] **Step 3: Test the flow**

1. Login as Cashier
2. Open a cash drawer (vào ca)
3. Create a test bill, pay it
4. Navigate to `/vao-ca?mode=close`
5. Enter closing cash counts
6. Click "Xem tổng kết" → should see review screen with:
   - Total bills count
   - Revenue breakdown (cash/QR)
   - Expected closing cash
   - Variance (if any)
7. Click "Quay lại sửa" → should go back to cash counting
8. Click "Xem tổng kết" again → click "Xác nhận ra ca" → should close and navigate to module selection

- [ ] **Step 4: Verify error handling**

1. Try accessing `/vao-ca?mode=review` directly without state → should redirect to `/vao-ca?mode=close`
2. If backend returns error → should show toast error
