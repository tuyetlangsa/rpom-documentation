# RPOM — ERP Reporting UI Design Spec

> **Status:** ✅ Implemented — feature present in source code (verified 2026-07-03). Dated design record; source code is the current truth.

**Date:** 2026-06-27
**Status:** Approved
**Scope:** NextERP (Management Interface) — Reporting & Analytics screens
**Tech:** Next.js 16 + React 19 + Tailwind CSS v4 + Syncfusion EJ2 React

---

## 1. Architecture Decision

**Single window with tab bar** — `WinReports.tsx` houses 9 report tabs. One shared filter panel + toolbar. Each tab is a separate component.

**Rationale:**
- Consistent UX — user switches reports without closing/opening windows
- Shared filter state across tabs
- Matches desktop-shell pattern (AppWindow draggable)
- Fewer StartMenu entries

---

## 2. Component Tree

```
WinReports.tsx
├── ReportToolbar.tsx          — [📥 PDF] [📊 Excel] buttons
├── Syncfusion TabComponent    — 9 tabs
│   ├── RevenueTab.tsx         — Tab 1
│   ├── DetailedRevenueTab.tsx — Tab 2
│   ├── ItemSalesDetailTab.tsx — Tab 3
│   ├── CategoryTab.tsx        — Tab 4
│   ├── ItemTab.tsx            — Tab 5
│   ├── TopSellerTab.tsx       — Tab 6
│   ├── ShiftTab.tsx           — Tab 7
│   ├── IngredientTab.tsx      — Tab 8
│   └── StockAlertTab.tsx      — Tab 9
├── ReportFilterBar.tsx        — Shared filter inputs
└── StatusBar (existing)       — Row count, date range info
```

---

## 3. Shared Components

### 3.1 ReportToolbar

**Purpose:** PDF + Excel export buttons on the window toolbar.

**Props:** `reportType: string`, `currentFilters: ReportFilter`

**Behavior:**
- Click PDF → `GET /api/reports/{reportType}/export?format=pdf&<current filters>` → download `.pdf`
- Click Excel → same with `format=excel` → download `.xlsx`
- Disabled state when data is loading

### 3.2 ReportFilterBar

**Purpose:** Shared filter inputs, rendered differently per tab.

**Props:**
```ts
interface ReportFilterProps {
  fromDate: Date;
  toDate: Date;
  counterId?: number;
  areaId?: number;
  shiftId?: number;
  categoryId?: number;
  // Tab-specific extras
  groupBy?: string;     // Tab 1: day|hour|shift|counter|area
  topN?: number;        // Tab 6: 10|20|50
  sortBy?: string;      // Tab 6: revenue|qty
  lowStockOnly?: boolean; // Tab 9
  search?: string;      // Tab 2, 9
  onFilterChange: (filters) => void;
}
```

**Components used:**
- `DatePickerComponent` (Syncfusion) × 2 — From / To
- `DropDownListComponent` (Syncfusion) × 4-5 — Counter, Area, Shift, Category, GroupBy
- `TextBoxComponent` (Syncfusion) — Search
- `CheckBoxComponent` (Syncfusion) — Low stock toggle

**Visibility rules:**
| Filter | Tab 1 | Tab 2 | Tab 3 | Tab 4 | Tab 5 | Tab 6 | Tab 7 | Tab 8 | Tab 9 |
|---|---|---|---|---|---|---|---|---|---|
| From/To Date | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | — |
| Counter | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | — |
| Area | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | — | — | — |
| Shift | ✅ | ✅ | — | — | — | — | ✅ | — | — |
| Category | ✅ | — | ✅ | — | ✅ | — | — | — | — |
| GroupBy | ✅ | — | — | — | — | — | — | — | — |
| TopN | — | — | — | — | — | ✅ | — | — | — |
| Search | — | ✅ | — | — | — | — | — | — | ✅ |
| LowStock | — | — | — | — | — | — | — | — | ✅ |

### 3.3 ReportSummaryCards

**Purpose:** Highlight key metrics in colored cards at the top of a tab.

**Props:** `cards: { label: string; value: string; color?: string }[]`

**Rendering:** Tailwind CSS grid — `grid grid-cols-3 md:grid-cols-4 lg:grid-cols-6 gap-3`

---

## 4. Tab Specifications

### 4.1 Tab 1 — Revenue Report (Doanh thu tổng thể)

**API:** `GET /api/reports/revenue`

**Summary Cards (6):**
| Card | API Field | Format |
|---|---|---|
| Tổng doanh thu | `TotalRevenue` | `N0`đ |
| Tổng hóa đơn | `BillCount` | `N0` |
| Trung bình / bill | `AverageBill` | `N0`đ |
| Doanh thu / khách | `RevenuePerGuest` | `N0`đ |
| Tiền mặt / QR | `CashRate` + `QrRate` | `%` |
| Tỉ lệ giảm giá | `DiscountRate` | `%` |

**Comparison bar** (below cards):
```
📈 Hôm qua: +12% | Cùng thứ tuần trước: +8% | TB 30 ngày: +5%
```
Source: `PrevPeriodChangePct`, `SameDowChangePct`, `VsThirtyDayAvgPct`

**Chart:**
- Type: `LineSeries` (Syncfusion Chart)
- X axis: `Breakdown[].Label`
- Y axis: `Breakdown[].TotalRevenue`
- Toggle GroupBy → refetch API with different `groupBy` param

**Table:**
- Columns: `Label`, `BillCount`, `TotalRevenue`, `TotalSubtotal`, `TotalDiscount`, `AverageBill`, `CashAmount`, `QrAmount`
- Source: `Breakdown[]`

---

### 4.2 Tab 2 — Detailed Revenue (Doanh thu chi tiết)

**API:** `GET /api/reports/revenue/detail`

**Summary:** `TotalBills`, `TotalRevenue`, `AverageBill` from `Response.Summary`

**Grid (Syncfusion GridComponent):**
| Column | Field | Width |
|---|---|---|
| STT | `RowNumber` | 60px |
| Mã phiếu | `TicketCode` | 150px |
| Ngày | `ClosedAt` (dd/MM HH:mm) | 120px |
| Bàn | `TableCode` | 80px |
| NV phục vụ | `WaiterName` | 120px |
| Tiền hàng | `Subtotal` (N0đ) | 110px |
| Giảm giá | `DiscountAmount` (N0đ) | 100px |
| VAT | `VatAmount` (N0đ) | 100px |
| Tổng | `TotalAmount` (N0đ) | 120px |
| Thanh toán | `PaymentMethods` | 100px |

**Features:**
- Server-side pagination via `PageNumber` / `PageSize` params
- Click row → navigates to Tab 3 with `ticketId` filter
- Search input filters by ticket code or table code

---

### 4.3 Tab 3 — Item Sales Detail (Bán hàng chi tiết)

**API:** `GET /api/reports/items/detail`

**Summary:** `TotalBills`, `TotalItems`, `TotalQuantity`, `TotalRevenue` from `Response.Summary`

**Layout:** Grouped accordion list
- Each group = 1 bill (`BillWithItems`)
- Header: TicketCode, TableCode, AreaName, ClosedAt, WaiterName, Subtotal, DiscountAmount, TotalAmount
- Body: Nested table of items (`BillItemRow[]`)

**Item columns:** STT, ItemCode, ItemName, UomCode, Quantity, UnitPrice (N0đ), LineSubtotal (N0đ), DiscountAmount (N0đ), TotalAmount (N0đ)

**Features:**
- Expand/collapse all toggle
- Drill-down: when `ticketId` query param is set → show only that bill, single group expanded
- Pagination: per bill (not per item)

---

### 4.4 Tab 4 — Category Report (Doanh thu theo danh mục)

**API:** `GET /api/reports/categories`

**Chart:** Syncfusion `AccumulationChart` (Doughnut)
- Series: `CategoryName` → `TotalRevenue`
- Legend: right side

**Table:**
| Column | Field |
|---|---|
| Danh mục | `CategoryName` |
| SL bán | `TotalQuantity` (N0) |
| Doanh thu | `TotalRevenue` (N0đ) |
| Giảm giá | `TotalDiscount` (N0đ) |

---

### 4.5 Tab 5 — Item Report (Báo cáo món hàng)

**API:** `GET /api/reports/items`

**Grid:**
| Column | Field |
|---|---|
| Mã món | `ItemCode` |
| Tên món | `ItemName` |
| ĐVT | `UomCode` |
| SL bán | `TotalQuantity` |
| Doanh thu | `TotalRevenue` |
| Giảm giá | `TotalDiscount` |
| Số bill | `BillCount` |

**Default sort:** `TotalRevenue` DESC
**Filter extra:** `CategoryId` dropdown

---

### 4.6 Tab 6 — Top Seller Report (Top món bán chạy)

**API:** `GET /api/reports/top-sellers`

**Chart:** Syncfusion `BarSeries` (horizontal)
- Y axis: `ItemName`
- X axis: `TotalRevenue` or `TotalQuantity` (depending on `by` param)
- Data labels: rank + percentage

**Controls above chart:**
- `TopN` dropdown: 10 / 20 / 50
- `By` toggle: Doanh thu / Số lượng

**Table:** Same data — `Rank`, `ItemCode`, `ItemName`, `TotalQuantity`, `TotalRevenue`, `PercentageOfTotal`

---

### 4.7 Tab 7 — Shift Report (Ca làm việc + Chênh lệch)

**API:** `GET /api/reports/shift`

**Grid:**
| Column | Field |
|---|---|
| Quầy | `CounterName` |
| Ca | `ShiftName` |
| Mở ca | `OpenedAt` (HH:mm) |
| Đóng ca | `ClosedAt` (HH:mm) |
| NV mở | `OpenedByStaffName` |
| NV đóng | `ClosedByStaffName` |
| Tiền đầu ca | `OpeningCash` (N0đ) |
| Tiền cuối ca | `ActualClosingCash` (N0đ) |
| Chênh lệch | `Variance` (N0đ) |
| Số bills | `TotalBills` |
| Doanh thu ca | `TotalRevenue` (N0đ) |
| Tiền mặt | `CashRevenue` (N0đ) |
| QR | `QrRevenue` (N0đ) |

**Conditional formatting:**
- `Variance < 0` → row/cell highlighted red
- `Variance > 0` → highlighted green

---

### 4.8 Tab 8 — Ingredient Consumption (Tiêu thụ nguyên liệu)

**API:** `GET /api/reports/ingredient-consumption`

**Grid:**
| Column | Field |
|---|---|
| Mã NL | `IngredientCode` |
| Tên nguyên liệu | `IngredientName` |
| ĐVT | `BaseUomCode` |
| Đã tiêu thụ | `TotalConsumedQty` (N2) |
| Tồn kho hiện tại | `CurrentStock` (N2) |
| % đã dùng | `PercentUsed` (N1%) |

**Conditional formatting:**
- `PercentUsed >= 80` → row orange
- `PercentUsed >= 95` → row red

**Empty state:** If no BOM data → message "Chưa có dữ liệu định lượng (BOM). Vào Master Data > Công thức để thiết lập."

**Filter extra:** `ItemId` dropdown — chọn nguyên liệu cụ thể

---

### 4.9 Tab 9 — Stock Alert (Cảnh báo tồn kho)

**API:** `GET /api/reports/stock-alert`

**Grid:**
| Column | Field |
|---|---|
| Mã | `ItemCode` |
| Tên | `ItemName` |
| ĐVT | `BaseUomCode` |
| Tồn hiện | `CurrentQty` (N2) |
| Ngưỡng | `LowStockThreshold` (N2) |
| Trạng thái | `Status` (badge: OK/LOW/NEGATIVE) |

**Row styling:**
- `Status = NEGATIVE` → red background
- `Status = LOW` → orange background
- `Status = OK` → muted (greyed out)

**Controls:**
- `lowStock` toggle — mặc định ON (chỉ hiện LOW + NEGATIVE)
- `search` text input — filter by name/code

---

## 5. Data Flow

```
WinReports (state: filters, activeTab)
  │
  ├─ activeTab changes → call appropriate API
  │    GET /api/reports/{reportType}?{filters}
  │
  ├─ Response → render tab content (chart + table + summary)
  │
  ├─ Export click → GET /api/reports/{reportType}/export?format=pdf|excel&{filters}
  │    → browser download
  │
  └─ Drill-down (Tab 2 row click → Tab 3 with ticketId)
       → setActiveTab(3) + setFilters({...filters, ticketId})
```

---

## 6. State Management

```ts
interface ReportState {
  activeTab: number;                    // 1-9
  filters: {
    fromDate: string;                   // ISO date
    toDate: string;
    counterId?: number;
    areaId?: number;
    shiftId?: number;
    categoryId?: number;
    groupBy?: string;                   // Tab 1
    topN?: number;                      // Tab 6
    by?: 'revenue' | 'qty';             // Tab 6
    ticketId?: number;                  // Tab 3 drill-down
    search?: string;                    // Tab 2, 9
    lowStock?: boolean;                 // Tab 9
  };
  loading: boolean;
  data: Record<string, any>;           // Cached per tab
}
```

All state in `WinReports.tsx` via `useState` / `useReducer`. Passed down to each tab as props.

---

## 7. File Structure

```
components/
├── windows/
│   └── WinReports.tsx              — Window shell, state, tab bar, shared filter
├── reports/
│   ├── ReportToolbar.tsx           — PDF + Excel buttons
│   ├── ReportFilterBar.tsx         — Shared filter inputs
│   ├── ReportSummaryCards.tsx      — Metric card grid
│   ├── RevenueTab.tsx              — Tab 1
│   ├── DetailedRevenueTab.tsx      — Tab 2
│   ├── ItemSalesDetailTab.tsx      — Tab 3
│   ├── CategoryTab.tsx             — Tab 4
│   ├── ItemTab.tsx                 — Tab 5
│   ├── TopSellerTab.tsx            — Tab 6
│   ├── ShiftTab.tsx                — Tab 7
│   ├── IngredientTab.tsx           — Tab 8
│   └── StockAlertTab.tsx           — Tab 9
└── (existing files)
```

**New files:** 14
**Modified files:** StartMenu.tsx (add "Báo cáo" menu item)

---

## 8. Backend API Dependencies

All APIs ready on branch `feature/cashier-pricing`:

| # | Endpoint | Used by |
|---|---|---|
| 1 | `GET /api/reports/revenue` | Tab 1 |
| 2 | `GET /api/reports/revenue/detail` | Tab 2 |
| 3 | `GET /api/reports/items/detail` | Tab 3 |
| 4 | `GET /api/reports/categories` | Tab 4 |
| 5 | `GET /api/reports/items` | Tab 5 |
| 6 | `GET /api/reports/top-sellers` | Tab 6 |
| 7 | `GET /api/reports/shift` | Tab 7 |
| 8 | `GET /api/reports/ingredient-consumption` | Tab 8 |
| 9 | `GET /api/reports/stock-alert` | Tab 9 |
| 10 | `GET /api/reports/{type}/export?format=pdf\|excel` | Toolbar |

---

## 9. Verification

- [ ] Open StartMenu → "Báo cáo" → WinReports opens
- [ ] All 9 tabs render with seeded demo data
- [ ] Filter changes → data refreshes correctly
- [ ] Tab 2 click row → Tab 3 opens with correct ticket
- [ ] PDF export downloads valid `.pdf`
- [ ] Excel export downloads valid `.xlsx`
- [ ] Empty states render correctly (no data, no BOM)
- [ ] Responsive: sidebar collapses on narrow screens
