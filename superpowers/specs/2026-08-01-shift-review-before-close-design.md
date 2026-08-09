# Shift Review Before Close — Design Spec

**Date**: 2026-08-01
**Status**: Draft
**Scope**: Frontend (Operations-Management-System-FE) + Backend (Rpom-backend)

---

## Problem

When closing a cash drawer shift (`/vao-ca?mode=close`), the cashier enters closing cash counts and immediately calls `POST /api/cash-drawers/{id}/close`. There is no intermediate review step — the cashier cannot see the full financial picture of the shift before confirming closure. This makes handover error-prone: no visibility into bills processed, revenue breakdown, or variance until after the fact.

## Goal

Add a **review screen** between cash counting and close confirmation, showing a full financial summary of the shift session. Flow becomes:

```
Nhập tiền cuối ca → Xem tổng kết (review) → Xác nhận ra ca
                          ↑
                    Quay lại sửa (nếu sai)
```

## Approach

**New API endpoint** `GET /api/cash-drawers/{id}/summary` — dedicated summary endpoint for a cash drawer session (works for both OPEN and CLOSED sessions). Reuses query logic from `ShiftReport.Handler` and `CloseCashDrawer.Handler`.

### Why a new endpoint (not extending existing)?

- `GetCurrentCashDrawer` returns session metadata only — adding financials would break SRP and make the response type conditional.
- `CloseCashDrawer` is a command, not a query — adding dry-run semantics would confuse the API contract.
- A dedicated summary endpoint is reusable for both pre-close review and post-close recap.

---

## Backend Design

### New Endpoint

**Route**: `GET /api/cash-drawers/{id:long}/summary`
**Permission**: `cash_drawer:view_summary` (new) — granted to Cashier and Owner/Manager roles by default.
**Handler**: `GetCashDrawerSummary` in `Rpom.Application/CashDrawers/GetCashDrawerSummary/`

### Response

```csharp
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
    decimal ExpectedClosingCash
);
```

### Query Logic

Source data from the open `CashDrawerSession` by `id`:

| Field | Source |
|---|---|
| `OpeningCash` | `CashDrawerSession.OpeningCash` |
| `TotalBills` | `COUNT(TicketInvoices WHERE CounterId match AND ClosedAt ∈ [OpenedAt, now])` |
| `TotalRevenue` | `SUM(TicketInvoices.TotalAmount)` in same range |
| `CashRevenue` | `SUM(TicketPaymentDetails.Amount) WHERE PaymentMethod.Code='CASH' AND Status='Success' AND CounterId match AND UpdatedAt ∈ [OpenedAt, now]` |
| `QrRevenue` | Same as CashRevenue but `PaymentMethod.Code='QR'` |
| `TotalReceive` | `SUM(Receives.Amount) WHERE CashDrawerSessionId match AND Document.Status='Active'` |
| `TotalPayment` | `SUM(Payments.Amount) WHERE CashDrawerSessionId match AND Document.Status='Active'` |
| `ExpectedClosingCash` | `OpeningCash + CashRevenue + TotalReceive - TotalPayment` |

This is the same computation as `CloseCashDrawer.Handler` (lines 119-136) and `ShiftReport.Handler` (lines 58-95), adapted to work on an OPEN session.

### Files to Create

| File | Purpose |
|---|---|
| `src/Rpom.Application/CashDrawers/GetCashDrawerSummary/GetCashDrawerSummary.cs` | Handler + Response + Validator |
| `src/Rpom.Api/Endpoints/Cashier/CashDrawers/GetCashDrawerSummaryEndpoint.cs` | Endpoint mapping |

### Files to Modify

| File | Change |
|---|---|
| `src/Rpom.Application/Access/Permissions.cs` | Add `CashDrawerViewSummary = "cash_drawer:view_summary"` |
| `src/Rpom.Infrastructure/Database/Seeding/Essential/AccessSeeder.cs` | Seed the new permission + grant to Cashier, Owner roles |

---

## Frontend Design

### Flow Change

**Current** (1 step):
```
ClockInPanel (close mode) → bấm "Ra ca" → closeDrawer API → navigate away
```

**New** (3 steps):
```
Step 1: ClockInPanel (close mode) → bấm "Xem tổng kết"
         ↓ (pass closingCashCounts + actualTotal via route state)
Step 2: ShiftReviewPanel → hiển thị financial summary
         ↓ bấm "Xác nhận ra ca"
Step 3: closeDrawer API → navigate away
         ↓ bấm "Quay lại sửa"
Step 1: quay lại nhập tiền
```

### New Component: `ShiftReviewPanel`

**Location**: `src/components/ClockInPanel/ShiftReviewPanel.tsx`

**Layout** (single column, card-based — matches existing ClockInPanel visual style):

```
┌─────────────────────────────────────────────┐
│  Header: "Tổng kết ra ca — Quầy X"         │
│  Ca: MORN (06:00–14:00) · Mở lúc 06:15    │
│  NV mở: Nguyễn Văn A                       │
├─────────────────────────────────────────────┤
│  📊 Tổng quan                               │
│  Số bill: 12        Tổng doanh thu: 4,500k  │
├─────────────────────────────────────────────┤
│  💰 Chi tiết dòng tiền                      │
│  Doanh thu tiền mặt:     3,200,000          │
│  Doanh thu QR:           1,300,000          │
│  Phiếu thu:                500,000          │
│  Phiếu chi:               -200,000          │
├─────────────────────────────────────────────┤
│  🔍 Đối chiếu két                          │
│  Tiền đầu ca:           1,000,000           │
│  Kỳ vọng cuối ca:       4,500,000           │
│  Thực tế đếm:           4,480,000           │
│  Chênh lệch:              -20,000 🔴        │ ← đỏ nếu |variance| > 0
├─────────────────────────────────────────────┤
│  [← Quay lại sửa]     [Xác nhận ra ca →]    │
└─────────────────────────────────────────────┘
```

### New API Function

**File**: `src/services/cashDrawerService.ts`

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

### Route

Use query param on existing route: `/vao-ca?mode=review`

In `router.tsx`, the `CLOCK_IN` route already handles `mode=close` via `useSearchParams`. Adding `mode=review` follows the same pattern.

**State passing between steps**:
- Step 1 → Step 2: Pass `{ closingCashCounts: CashCountInput[], actualTotal: number }` via `navigate()` route state (React Router `useLocation().state`).
- Step 2 → Step 3: ReviewPanel reads drawerId from current drawer, calls `closeDrawer(drawerId, { closingCashCounts })` using the counts carried from Step 1.
- Step 2 → Step 1 ("Quay lại"): `navigate(-1)` or `navigate(ROUTES.CLOCK_IN + '?mode=close')`. The cash counts are lost (user re-enters) — this is acceptable since they're going back to fix.

### Files to Modify

| File | Change |
|---|---|
| `src/services/cashDrawerService.ts` | Add `getDrawerSummary()` + `DrawerSummaryResponse` |
| `src/components/ClockInPanel/ClockInPanel.tsx` | Change "Ra ca" button to "Xem tổng kết", navigate to `?mode=review` with state |
| `src/components/ClockInPanel/ShiftReviewPanel.tsx` | NEW — review screen component |
| `src/config/router.tsx` | Handle `mode=review` in CLOCK_IN route |

---

## Error Handling

| Scenario | Behavior |
|---|---|
| API summary fails | Show error toast, stay on cash counting screen |
| Close API fails after review | Show error toast on review screen, keep "Xác nhận" button enabled for retry |
| Session already closed when confirming | Backend returns `CashDrawerErrors.NotOpen` → show error, navigate to module selection |
| Pending QR payment exists | Backend returns `CashDrawerErrors.HasPendingPayment` → show warning on review screen |

---

## Backwards Compatibility

- Existing close flow still works — the new review step is an additive UI layer.
- `CloseCashDrawer` API unchanged — same request/response contract.
- `GetCurrentCashDrawer` unchanged.
- New permission `cash_drawer:view_summary` is additive — existing permissions unaffected.
- Kitchen/shift-only modules skip the review step (they don't count cash) — close directly as before.
