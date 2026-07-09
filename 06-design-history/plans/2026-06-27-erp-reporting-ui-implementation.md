# ERP Reporting UI Implementation Plan

> **Status:** ✅ Implemented — feature present in source code (verified 2026-07-03). Dated design record; source code is the current truth.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build `WinReports` — a single window with 9 report tabs, shared filter panel, chart + table views, and PDF/Excel export.

**Architecture:** Desktop-shell AppWindow pattern. One main window component (`WinReports`) manages state (active tab, filters, data). 3 shared components (Toolbar, FilterBar, SummaryCards). 9 tab components (one per report type). API layer in `lib/api/reports.ts` with typed response types in `types/api/reports.ts`.

**Tech Stack:** Next.js 16 + React 19 + Tailwind CSS v4 + Syncfusion EJ2 React (Grid, Chart, Tab, DatePicker, DropDown, Button)

---

### Task 1: API types — `types/api/reports.ts`

**Files:**
- Create: `types/api/reports.ts`

- [ ] **Step 1: Define all report API response types**

```ts
// types/api/reports.ts

// ─── Shared ───
export interface ReportFilter {
  fromDate?: string;
  toDate?: string;
  counterId?: number;
  areaId?: number;
  shiftId?: number;
  categoryId?: number;
}

// ─── Revenue Report (Tab 1) ───
export interface RevenueResponse {
  totalRevenue: number; totalSubtotal: number; totalDiscount: number;
  totalServiceCharge: number; totalVat: number; totalRoundingAdjustment: number;
  averageBill: number; revenuePerGuest: number; revenuePerHour: number;
  billCount: number; totalGuests: number; totalItemsSold: number;
  averageItemsPerBill: number; averageGuestsPerBill: number;
  discountedBillCount: number; discountRate: number;
  averageDiscountPerDiscountedBill: number; totalDiscountPercent: number;
  cashAmount: number; qrAmount: number; cashRate: number; qrRate: number;
  totalPaidAmount: number; averagePaymentCountPerBill: number;
  paidVsRevenueDelta: number;
  averageServiceDurationMinutes: number; cancelledItemCount: number;
  cancellationRate: number; refundAmount: number;
  openTicketCount: number; cancelledTicketCount: number;
  prevPeriodRevenue: number; prevPeriodChangePct: number;
  sameDowLastWeekRevenue: number; sameDowChangePct: number;
  thirtyDayAvgRevenue: number; vsThirtyDayAvgPct: number;
  breakdown: BreakdownRow[];
}

export interface BreakdownRow {
  label: string; totalRevenue: number; totalSubtotal: number;
  totalDiscount: number; totalServiceCharge: number; totalVat: number;
  averageBill: number; billCount: number; totalGuests: number;
  cashAmount: number; qrAmount: number; totalPaidAmount: number;
  averageServiceDurationMinutes: number;
}

// ─── Detailed Revenue (Tab 2) ───
export interface DetailedRevenueResponse {
  bills: BillRow[]; summary: BillSummary;
  pageNumber: number; pageSize: number; totalCount: number;
}
export interface BillRow {
  rowNumber: number; ticketId: number; ticketCode: string;
  closedAt: string; tableCode: string; areaName: string; counterName: string;
  shiftName: string; waiterName: string | null; closedByName: string | null;
  guestCount: number; itemCount: number;
  subtotal: number; discountAmount: number; serviceChargeAmount: number;
  vatAmount: number; totalAmount: number; paidAmount: number;
  refundAmount: number; status: string; cancellationReason: string | null;
  durationMinutes: number; paymentMethods: string;
}
export interface BillSummary {
  totalBills: number; totalRevenue: number; totalDiscount: number;
  totalPaid: number; averageBill: number;
}

// ─── Item Sales Detail (Tab 3) ───
export interface ItemSalesDetailResponse {
  bills: BillWithItems[]; summary: ItemSalesSummary;
  pageNumber: number; pageSize: number; totalCount: number;
}
export interface BillWithItems {
  rowNumber: number; ticketId: number; ticketCode: string;
  closedAt: string; tableCode: string; areaName: string;
  waiterName: string | null; guestCount: number;
  subtotal: number; discountAmount: number; serviceChargeAmount: number;
  totalAmount: number; paidAmount: number; status: string;
  items: BillItemRow[];
}
export interface BillItemRow {
  rowNumber: number; itemCode: string; itemName: string;
  uomCode: string; quantity: number; unitPrice: number;
  choicePricePerUnit: number; vatPercent: number;
  lineSubtotal: number; discountAmount: number;
  totalAmount: number; modifiers: string | null;
}
export interface ItemSalesSummary {
  totalBills: number; totalItems: number; totalQuantity: number;
  totalRevenue: number; totalDiscount: number; totalPaid: number;
}

// ─── Categories (Tab 4) ───
export interface CategoryReportRow {
  categoryId: number; categoryName: string; parentCategoryName: string | null;
  totalQuantity: number; totalRevenue: number; totalDiscount: number;
}

// ─── Items (Tab 5) ───
export interface ItemReportRow {
  itemId: number; itemCode: string; itemName: string;
  uomCode: string; totalQuantity: number; totalRevenue: number;
  totalDiscount: number; billCount: number;
}

// ─── Top Sellers (Tab 6) ───
export interface TopSellerRow {
  rank: number; itemId: number; itemCode: string; itemName: string;
  totalQuantity: number; totalRevenue: number; percentageOfTotal: number;
}

// ─── Shift (Tab 7) ───
export interface ShiftReportRow {
  cashDrawerSessionId: number; counterId: number; counterName: string;
  shiftId: number; shiftName: string;
  openedByStaffName: string | null; closedByStaffName: string | null;
  openedAt: string; closedAt: string | null;
  openingCash: number; expectedClosingCash: number | null;
  actualClosingCash: number | null; variance: number | null;
  totalBills: number; totalRevenue: number;
  cashRevenue: number; qrRevenue: number;
}

// ─── Ingredient Consumption (Tab 8) ───
export interface IngredientConsumptionRow {
  ingredientItemId: number; ingredientCode: string; ingredientName: string;
  baseUomCode: string; totalConsumedQty: number;
  currentStock: number; percentUsed: number;
}

// ─── Stock Alert (Tab 9) ───
export interface StockAlertRow {
  itemId: number; itemCode: string; itemName: string;
  baseUomCode: string; baseUomName: string;
  currentQty: number; lowStockThreshold: number | null;
  status: string; lastMovementAt: string | null;
}
```

- [ ] **Step 2: Commit**

```bash
git add types/api/reports.ts
git commit -m "feat: add report API response types"
```

---

### Task 2: API client — `lib/api/reports.ts`

**Files:**
- Create: `lib/api/reports.ts`

- [ ] **Step 1: Create report API functions**

```ts
// lib/api/reports.ts
"use client";

import { http } from "@/lib/http/client";
import type {
  RevenueResponse, DetailedRevenueResponse, ItemSalesDetailResponse,
  CategoryReportRow, ItemReportRow, TopSellerRow,
  ShiftReportRow, IngredientConsumptionRow, StockAlertRow,
  ReportFilter,
} from "@/types/api/reports";

function qs(params: Record<string, unknown>): Record<string, unknown> {
  // strip undefined/null
  const out: Record<string, unknown> = {};
  for (const [k, v] of Object.entries(params)) {
    if (v !== undefined && v !== null && v !== "") out[k] = v;
  }
  return out;
}

export const reportsApi = {
  revenue: (filter: ReportFilter & { groupBy?: string }) =>
    http.get<RevenueResponse>("/api/reports/revenue", { params: qs(filter) }),

  revenueDetail: (filter: ReportFilter & { pageNumber?: number; pageSize?: number }) =>
    http.get<DetailedRevenueResponse>("/api/reports/revenue/detail", { params: qs(filter) }),

  itemSalesDetail: (filter: ReportFilter & { ticketId?: number; pageNumber?: number; pageSize?: number }) =>
    http.get<ItemSalesDetailResponse>("/api/reports/items/detail", { params: qs(filter) }),

  categories: (filter: ReportFilter) =>
    http.get<CategoryReportRow[]>("/api/reports/categories", { params: qs(filter) }),

  items: (filter: ReportFilter) =>
    http.get<ItemReportRow[]>("/api/reports/items", { params: qs(filter) }),

  topSellers: (filter: ReportFilter & { topN?: number; by?: string }) =>
    http.get<TopSellerRow[]>("/api/reports/top-sellers", { params: qs(filter) }),

  shift: (filter: ReportFilter) =>
    http.get<ShiftReportRow[]>("/api/reports/shift", { params: qs(filter) }),

  ingredientConsumption: (filter: ReportFilter & { itemId?: number }) =>
    http.get<IngredientConsumptionRow[]>("/api/reports/ingredient-consumption", { params: qs(filter) }),

  stockAlert: (params: { search?: string; lowStock?: boolean }) =>
    http.get<StockAlertRow[]>("/api/reports/stock-alert", { params: qs(params) }),

  exportReport: (reportType: string, format: "pdf" | "excel", filter: Record<string, unknown>) =>
    http.get<Blob>(`/api/reports/${reportType}/export`, {
      params: qs({ ...filter, format }),
      responseType: "blob",
    }),
};
```

- [ ] **Step 2: Commit**

```bash
git add lib/api/reports.ts
git commit -m "feat: add report API client functions"
```

---

### Task 3: ReportToolbar shared component

**Files:**
- Create: `components/reports/ReportToolbar.tsx`

- [ ] **Step 1: Create toolbar with PDF/Excel export buttons**

```tsx
// components/reports/ReportToolbar.tsx
"use client";

import { reportsApi } from "@/lib/api/reports";
import type { ReportFilter } from "@/types/api/reports";

interface Props {
  reportType: string;
  filters: Record<string, unknown>;
  disabled?: boolean;
}

export function ReportToolbar({ reportType, filters, disabled }: Props) {
  const handleExport = async (format: "pdf" | "excel") => {
    try {
      const blob = (await reportsApi.exportReport(reportType, format, filters)) as unknown as Blob;
      const url = URL.createObjectURL(blob);
      const a = document.createElement("a");
      a.href = url;
      a.download = `${reportType}_${new Date().toISOString().slice(0, 10)}.${format === "pdf" ? "pdf" : "xlsx"}`;
      a.click();
      URL.revokeObjectURL(url);
    } catch {
      // error handled by caller via toast
    }
  };

  return (
    <div className="flex items-center gap-2 px-3 py-1.5 border-b border-gray-200">
      <button
        disabled={disabled}
        onClick={() => handleExport("pdf")}
        className="px-3 py-1 text-sm bg-red-50 text-red-700 rounded hover:bg-red-100 disabled:opacity-40"
      >
        📥 PDF
      </button>
      <button
        disabled={disabled}
        onClick={() => handleExport("excel")}
        className="px-3 py-1 text-sm bg-green-50 text-green-700 rounded hover:bg-green-100 disabled:opacity-40"
      >
        📊 Excel
      </button>
    </div>
  );
}
```

- [ ] **Step 2: Commit**

```bash
git add components/reports/ReportToolbar.tsx
git commit -m "feat: add ReportToolbar with PDF/Excel export"
```

---

### Task 4: ReportFilterBar shared component

**Files:**
- Create: `components/reports/ReportFilterBar.tsx`

- [ ] **Step 1: Create filter bar with Syncfusion date pickers and dropdowns**

```tsx
// components/reports/ReportFilterBar.tsx
"use client";

import { DatePickerComponent } from "@syncfusion/ej2-react-calendars";
import { DropDownListComponent } from "@syncfusion/ej2-react-dropdowns";
import { useEffect, useState } from "react";

export interface ReportFilterValues {
  fromDate: Date;
  toDate: Date;
  counterId?: number;
  areaId?: number;
  shiftId?: number;
  categoryId?: number;
}

interface LookupItem { id: number; name: string }
interface Props {
  value: ReportFilterValues;
  onChange: (v: ReportFilterValues) => void;
  visibleFilters?: {
    counter?: boolean; area?: boolean; shift?: boolean; category?: boolean;
    groupBy?: boolean; topN?: boolean; search?: boolean; lowStock?: boolean;
  };
  // Lazy-loaded lookup data
  counters?: LookupItem[];
  areas?: LookupItem[];
  shifts?: LookupItem[];
  categories?: LookupItem[];
}

export function ReportFilterBar({
  value, onChange, visibleFilters = {}, counters, areas, shifts, categories,
}: Props) {
  const v = visibleFilters;
  const fmt = (d: Date) => d.toISOString().slice(0, 10);

  return (
    <div className="flex flex-wrap items-center gap-2 px-3 py-2 border-b border-gray-200 bg-gray-50 text-sm">
      <DatePickerComponent
        value={value.fromDate} format="dd/MM/yyyy"
        change={(args) => onChange({ ...value, fromDate: args.value! })}
        cssClass="w-32"
      />
      <span className="text-gray-400">→</span>
      <DatePickerComponent
        value={value.toDate} format="dd/MM/yyyy"
        change={(args) => onChange({ ...value, toDate: args.value! })}
        cssClass="w-32"
      />
      {v.counter !== false && (
        <DropDownListComponent
          dataSource={[{ id: undefined, name: "Tất cả quầy" }, ...(counters ?? [])]}
          fields={{ text: "name", value: "id" }} value={value.counterId}
          change={(args) => onChange({ ...value, counterId: args.value as number | undefined })}
          cssClass="w-36"
        />
      )}
      {v.area !== false && (
        <DropDownListComponent
          dataSource={[{ id: undefined, name: "Tất cả khu" }, ...(areas ?? [])]}
          fields={{ text: "name", value: "id" }} value={value.areaId}
          change={(args) => onChange({ ...value, areaId: args.value as number | undefined })}
          cssClass="w-36"
        />
      )}
      {v.shift !== false && (
        <DropDownListComponent
          dataSource={[{ id: undefined, name: "Tất cả ca" }, ...(shifts ?? [])]}
          fields={{ text: "name", value: "id" }} value={value.shiftId}
          change={(args) => onChange({ ...value, shiftId: args.value as number | undefined })}
          cssClass="w-36"
        />
      )}
      {v.category !== false && (
        <DropDownListComponent
          dataSource={[{ id: undefined, name: "Tất cả DM" }, ...(categories ?? [])]}
          fields={{ text: "name", value: "id" }} value={value.categoryId}
          change={(args) => onChange({ ...value, categoryId: args.value as number | undefined })}
          cssClass="w-36"
        />
      )}
    </div>
  );
}

export function defaultFilterValues(): ReportFilterValues {
  const now = new Date();
  return {
    fromDate: new Date(now.getFullYear(), now.getMonth(), now.getDate() - 30),
    toDate: now,
  };
}
```

- [ ] **Step 2: Commit**

```bash
git add components/reports/ReportFilterBar.tsx
git commit -m "feat: add ReportFilterBar shared component"
```

---

### Task 5: ReportSummaryCards shared component

**Files:**
- Create: `components/reports/ReportSummaryCards.tsx`

- [ ] **Step 1: Create metric card grid component**

```tsx
// components/reports/ReportSummaryCards.tsx
"use client";

export interface MetricCard {
  label: string;
  value: string;
  sub?: string;
  color?: "default" | "green" | "red" | "amber";
}

interface Props { cards: MetricCard[] }

const colorMap = {
  default: "bg-white border-gray-200",
  green: "bg-green-50 border-green-200 text-green-800",
  red: "bg-red-50 border-red-200 text-red-800",
  amber: "bg-amber-50 border-amber-200 text-amber-800",
};

export function ReportSummaryCards({ cards }: Props) {
  return (
    <div className="grid grid-cols-3 md:grid-cols-4 lg:grid-cols-6 gap-3 p-3">
      {cards.map((c, i) => (
        <div key={i} className={`rounded-lg border px-3 py-2 ${colorMap[c.color ?? "default"]}`}>
          <div className="text-xs text-gray-500">{c.label}</div>
          <div className="text-lg font-semibold">{c.value}</div>
          {c.sub && <div className="text-xs text-gray-400 mt-0.5">{c.sub}</div>}
        </div>
      ))}
    </div>
  );
}
```

- [ ] **Step 2: Commit**

```bash
git add components/reports/ReportSummaryCards.tsx
git commit -m "feat: add ReportSummaryCards shared component"
```

---

### Task 6: WinReports shell (window + tab bar + state)

**Files:**
- Create: `components/windows/WinReports.tsx`

- [ ] **Step 1: Create window shell with TabComponent**

```tsx
// components/windows/WinReports.tsx
"use client";

import { useMemo, useState } from "react";
import { TabComponent, TabItemDirective, TabItemsDirective } from "@syncfusion/ej2-react-navigations";
import { ensureSyncfusionLicense } from "@/lib/syncfusion-license";
import { WinToolbar } from "@/components/ui/WinToolbar";
import { StatusBar } from "@/components/ui/StatusBar";
import { LoadingBar, ErrorBar } from "@/components/ui/ResourceBars";
import { ReportToolbar } from "@/components/reports/ReportToolbar";
import { ReportFilterBar, defaultFilterValues, type ReportFilterValues } from "@/components/reports/ReportFilterBar";
import { RevenueTab } from "@/components/reports/RevenueTab";
import { DetailedRevenueTab } from "@/components/reports/DetailedRevenueTab";
import { ItemSalesDetailTab } from "@/components/reports/ItemSalesDetailTab";
import { CategoryTab } from "@/components/reports/CategoryTab";
import { ItemTab } from "@/components/reports/ItemTab";
import { TopSellerTab } from "@/components/reports/TopSellerTab";
import { ShiftTab } from "@/components/reports/ShiftTab";
import { IngredientTab } from "@/components/reports/IngredientTab";
import { StockAlertTab } from "@/components/reports/StockAlertTab";

ensureSyncfusionLicense();

const TAB_LABELS = [
  "Doanh thu", "DS phiếu", "Bán hàng", "Danh mục",
  "Món hàng", "Top bán chạy", "Ca làm việc", "Nguyên liệu", "Tồn kho",
];

// Tab index → reportType string for export
const TAB_REPORT_TYPES = [
  "revenue", "revenue-detail", "items-detail", "categories",
  "items", "top-sellers", "shift", "ingredient-consumption", "stock-alert",
];

export function WinReports() {
  const [activeTab, setActiveTab] = useState(0);
  const [filters, setFilters] = useState<ReportFilterValues>(defaultFilterValues());
  const [ticketId, setTicketId] = useState<number | undefined>();
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const filterParams = useMemo(() => ({
    fromDate: filters.fromDate.toISOString(),
    toDate: filters.toDate.toISOString(),
    counterId: filters.counterId,
    areaId: filters.areaId,
    shiftId: filters.shiftId,
    categoryId: filters.categoryId,
  }), [filters]);

  // TODO: fetch counter/area/shift/category lookup lists from existing APIs
  // (reuse from masterDataApi / shiftsApi etc.)

  return (
    <div className="flex flex-col h-full">
      <ReportToolbar
        reportType={TAB_REPORT_TYPES[activeTab]}
        filters={filterParams}
        disabled={loading}
      />
      <TabComponent
        selectedItem={activeTab}
        selecting={(args) => {
          if (args.isSwiped) args.cancel = true;
        }}
        selected={(args) => setActiveTab(args.selectedIndex)}
      >
        <TabItemsDirective>
          {TAB_LABELS.map((label) => (
            <TabItemDirective key={label} header={{ text: label }} />
          ))}
        </TabItemsDirective>
      </TabComponent>
      <ReportFilterBar
        value={filters} onChange={setFilters}
      />
      <div className="flex-1 overflow-auto">
        {error && <ErrorBar message={error} onDismiss={() => setError(null)} />}
        {loading && <LoadingBar />}
        {activeTab === 0 && <RevenueTab filters={filterParams} onLoading={setLoading} onError={setError} />}
        {activeTab === 1 && <DetailedRevenueTab filters={filterParams} onLoading={setLoading} onError={setError} onDrillDown={(tid) => { setTicketId(tid); setActiveTab(2); }} />}
        {activeTab === 2 && <ItemSalesDetailTab filters={filterParams} ticketId={ticketId} onLoading={setLoading} onError={setError} />}
        {activeTab === 3 && <CategoryTab filters={filterParams} onLoading={setLoading} onError={setError} />}
        {activeTab === 4 && <ItemTab filters={filterParams} onLoading={setLoading} onError={setError} />}
        {activeTab === 5 && <TopSellerTab filters={filterParams} onLoading={setLoading} onError={setError} />}
        {activeTab === 6 && <ShiftTab filters={filterParams} onLoading={setLoading} onError={setError} />}
        {activeTab === 7 && <IngredientTab filters={filterParams} onLoading={setLoading} onError={setError} />}
        {activeTab === 8 && <StockAlertTab onLoading={setLoading} onError={setError} />}
      </div>
      <StatusBar text="Sẵn sàng" />
    </div>
  );
}
```

- [ ] **Step 2: Commit**

```bash
git add components/windows/WinReports.tsx
git commit -m "feat: add WinReports shell with tab bar and filter"
```

---

### Task 7: RevenueTab (Tab 1)

**Files:**
- Create: `components/reports/RevenueTab.tsx`

- [ ] **Step 1: Create Revenue tab with summary cards, chart, and table**

```tsx
// components/reports/RevenueTab.tsx
"use client";

import { useEffect, useMemo } from "react";
import { ChartComponent, SeriesCollectionDirective, SeriesDirective, LineSeries, Category, Legend, Tooltip, DataLabel } from "@syncfusion/ej2-react-charts";
import { GridComponent, ColumnsDirective, ColumnDirective, Page, Sort, Inject } from "@syncfusion/ej2-react-grids";
import { reportsApi } from "@/lib/api/reports";
import { useResource } from "@/lib/http/useResource";
import { ReportSummaryCards, type MetricCard } from "@/components/reports/ReportSummaryCards";
import type { RevenueResponse } from "@/types/api/reports";

interface Props {
  filters: Record<string, unknown>;
  onLoading: (v: boolean) => void;
  onError: (e: string | null) => void;
}

function fmt(n: number): string {
  return n.toLocaleString("vi-VN");
}

export function RevenueTab({ filters, onLoading, onError }: Props) {
  const revenue = useResource(() => reportsApi.revenue(filters as any), { deps: [filters] });

  useEffect(() => { onLoading(revenue.loading); }, [revenue.loading, onLoading]);
  useEffect(() => { if (revenue.error) onError(revenue.error); }, [revenue.error, onError]);

  const data = revenue.data;

  const cards: MetricCard[] = useMemo(() => {
    if (!data) return [];
    return [
      { label: "Tổng doanh thu", value: `${fmt(data.totalRevenue)}đ` },
      { label: "Tổng hóa đơn", value: `${data.billCount}` },
      { label: "TB / bill", value: `${fmt(data.averageBill)}đ` },
      { label: "TB / khách", value: `${fmt(data.revenuePerGuest)}đ` },
      {
        label: "Tiền mặt / QR",
        value: `${data.cashRate.toFixed(0)}% / ${data.qrRate.toFixed(0)}%`,
        color: "default" as const,
      },
      {
        label: "Tỉ lệ giảm giá",
        value: `${data.discountRate.toFixed(1)}%`,
        color: data.discountRate > 15 ? "amber" : "default",
      },
    ];
  }, [data]);

  const comparisonText = data
    ? `📈 Hôm qua: ${data.prevPeriodChangePct >= 0 ? "+" : ""}${data.prevPeriodChangePct.toFixed(1)}% | Cùng thứ tuần trước: ${data.sameDowChangePct >= 0 ? "+" : ""}${data.sameDowChangePct.toFixed(1)}% | TB 30 ngày: ${data.vsThirtyDayAvgPct >= 0 ? "+" : ""}${data.vsThirtyDayAvgPct.toFixed(1)}%`
    : "";

  return (
    <div className="p-2">
      <ReportSummaryCards cards={cards} />
      {comparisonText && <div className="text-xs text-gray-500 px-3 py-1">{comparisonText}</div>}
      {data && (
        <>
          <div className="h-64 px-3">
            <ChartComponent primaryXAxis={{ valueType: "Category" }} title="Doanh thu theo ngày">
              <Inject services={[LineSeries, Category, Legend, Tooltip, DataLabel]} />
              <SeriesCollectionDirective>
                <SeriesDirective dataSource={data.breakdown} xName="label" yName="totalRevenue" type="Line" />
              </SeriesCollectionDirective>
            </ChartComponent>
          </div>
          <div className="px-3">
            <GridComponent dataSource={data.breakdown} allowPaging allowSorting>
              <ColumnsDirective>
                <ColumnDirective field="label" headerText="Nhóm" width="120" />
                <ColumnDirective field="billCount" headerText="Bills" width="70" />
                <ColumnDirective field="totalRevenue" headerText="Doanh thu" width="120" format="N0" />
                <ColumnDirective field="totalSubtotal" headerText="Tiền hàng" width="120" format="N0" />
                <ColumnDirective field="totalDiscount" headerText="Giảm giá" width="100" format="N0" />
                <ColumnDirective field="averageBill" headerText="TB Bill" width="100" format="N0" />
                <ColumnDirective field="cashAmount" headerText="Tiền mặt" width="100" format="N0" />
                <ColumnDirective field="qrAmount" headerText="QR" width="100" format="N0" />
              </ColumnsDirective>
              <Inject services={[Page, Sort]} />
            </GridComponent>
          </div>
        </>
      )}
    </div>
  );
}
```

- [ ] **Step 2: Commit**

```bash
git add components/reports/RevenueTab.tsx
git commit -m "feat: add RevenueTab with summary cards, chart, table"
```

---

### Task 8-14: Remaining Tab Components

**Files for each (same pattern as RevenueTab):**
- Create: `components/reports/DetailedRevenueTab.tsx` (Tab 2 — Syncfusion Grid with pagination, click → drill-down)
- Create: `components/reports/ItemSalesDetailTab.tsx` (Tab 3 — grouped accordion list, expand/collapse)
- Create: `components/reports/CategoryTab.tsx` (Tab 4 — Doughnut chart + table)
- Create: `components/reports/ItemTab.tsx` (Tab 5 — Grid with sort by revenue)
- Create: `components/reports/TopSellerTab.tsx` (Tab 6 — Bar chart + TopN/by controls + table)
- Create: `components/reports/ShiftTab.tsx` (Tab 7 — Grid with variance color formatting)
- Create: `components/reports/IngredientTab.tsx` (Tab 8 — Grid with % color formatting + empty state)
- Create: `components/reports/StockAlertTab.tsx` (Tab 9 — Grid with status badges + lowStock toggle)

Each follows the RevenueTab pattern: `useResource` → `useEffect` for loading/error → render. Key differences:

**DetailedRevenueTab** — uses `GridComponent` with `allowPaging` and server-side `pageNumber`/`pageSize`. `rowSelected` event triggers `onDrillDown(ticketId)`.

**ItemSalesDetailTab** — uses plain HTML accordion (`details`/`summary` elements or custom Tailwind) for bill grouping. Each bill header shows summary, expanded body shows nested item table.

**CategoryTab** — uses `AccumulationChart` (doughnut) from `@syncfusion/ej2-react-charts` instead of line chart.

**TopSellerTab** — adds `DropDownList` for topN (10/20/50) and `by` (revenue/qty) controls above the chart.

**ShiftTab** — `rowDataBound` callback colors rows where `variance < 0` (red) or `variance > 0` (green).

**IngredientTab** — `rowDataBound` colors rows where `percentUsed >= 80` (amber) or `>= 95` (red). Empty state message when no data.

**StockAlertTab** — `rowDataBound` colors rows by status. Toggle checkbox for `lowStock` filter.

- [ ] **Commit after each tab**

```bash
git add components/reports/<TabName>.tsx
git commit -m "feat: add <TabName> report tab"
```

---

### Task 15: Register in subsystems and DesktopShell

**Files:**
- Modify: `data/subsystems.ts`
- Modify: `components/desktop/DesktopShell.tsx` (if window-to-component mapping exists)

- [ ] **Step 1: Add reporting subsystem entry**

In `data/subsystems.ts`, add:
```ts
{ id: "reports", label: "Báo cáo", description: "Báo cáo doanh thu, món hàng, ca, tồn kho", group: "reports", showOnDesktop: true, win: "WinReports" },
```

Also add `"reports"` to `SubsystemGroup` type if needed, and update `groupIconKey` in `StartMenu.tsx`:
```ts
id === "reports" ? "reports" as const
```

- [ ] **Step 2: Map WinReports in DesktopShell**

In `DesktopShell.tsx` (or wherever window types are mapped to components), add:
```tsx
import { WinReports } from "@/components/windows/WinReports";
// in the component map:
case "WinReports": return <WinReports />;
```

- [ ] **Step 3: Commit**

```bash
git add data/subsystems.ts components/desktop/StartMenu.tsx components/desktop/DesktopShell.tsx
git commit -m "feat: register WinReports in desktop shell"
```

---

### Verification

- [ ] `npm run build` passes
- [ ] Open NextERP → StartMenu → "Báo cáo" → WinReports opens
- [ ] All 9 tabs render with seeded demo data
- [ ] Filter changes → data refreshes
- [ ] Tab 2 row click → Tab 3 opens with correct ticket items
- [ ] PDF export downloads `.pdf` file
- [ ] Excel export downloads `.xlsx` file
- [ ] Tab 8 empty state renders when no BOM data
- [ ] Tab 9 shows LOW/NEGATIVE items with correct colors
