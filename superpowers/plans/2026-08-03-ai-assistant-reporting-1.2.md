# AI Assistant Reporting 1.2 — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax.

**Goal:** Extend the working AI chat spine (1.1) so the assistant answers the full range of revenue questions — top sellers, period comparison, per-item analysis — and renders bar / pie / table / kpi visualizations (not just line), through a floating chat dock available on every NextERP screen.

**Architecture:** Same non-streaming JSON loop as 1.1 (NO SSE — streaming is explicitly out of scope, permanently). Add three data tools that wrap existing report handlers (`TopSellerReport`, `ItemReport`) or compose an existing one (`compareSalesPeriods` = two `RevenueReport` calls). Extend the `presentReport` schema + `BuildVisualizations` + FE renderer to cover bar/pie/area/table/kpi. Replace the 1.1 desktop window with a global floating button + slide-out panel mounted once in `DesktopShell`.

**Tech Stack:** ASP.NET Core 10 · MediatR · Azure OpenAI chat-completions (existing `AzureChatCompletionClient`) · Next.js 16 / React 19 · Syncfusion charts + grid · xUnit.

**Builds on 1.1 (all committed on `Long`):** `AiVisualization` contract, `AzureChatCompletionClient`, `AssistantTools`, `AgentService` (tool loop + `BuildVisualizations` + `ResolveDataRef`), `POST /api/ai/chat`, FE `aiApi`, `VisualizationRenderer` (line only), `AiChatPanel`, `WinAiAssistant`.

**Explicitly OUT (do not build):** SSE streaming, source-citation ("Nguồn: …"), tool clusters other than revenue (stock/schedule/staff — sub-project #2), RAG (#3), proactive triggers (#4).

**Reference before starting:**
- `Rpom.Infrastructure/Ai/Chat/AgentService.cs` — existing `DispatchToolAsync` (returns `(string Output, int NextRid)`), `BuildVisualizations`, `ResolveDataRef`. Extend, don't rewrite.
- `Rpom.Infrastructure/Ai/Chat/AssistantTools.cs` — existing `Defs` + `SystemPrompt` + `Tool()` helper.
- `Rpom.Application/Reports/TopSellerReport/TopSellerReport.cs` — `Query(ReportFilter Filter, int TopN=10, string By="revenue")` → `IReadOnlyList<Response(int Rank,int ItemId,string ItemCode,string ItemName,decimal TotalQuantity,decimal TotalRevenue,decimal PercentageOfTotal)>`.
- `Rpom.Application/Reports/ItemReport/ItemReport.cs` — `Query(ReportFilter Filter)` → `IReadOnlyList<Response(int ItemId,string ItemCode,string ItemName,string UomCode,decimal TotalQuantity,decimal TotalRevenue,decimal TotalDiscount,int BillCount)>`.
- `Rpom.Application/Reports/RevenueReport/RevenueReport.cs` — `Query(ReportFilter, string? GroupBy="day")` → `Response` with `TotalRevenue`, `BillCount`, `AverageBill`, `RevenueTrend`.
- `NextERP/components/ai/VisualizationRenderer.tsx`, `AiChatPanel.tsx`, `components/desktop/DesktopShell.tsx` (root `<div className="desktop">`, mounts `<StartMenu>`/`<Taskbar>` as siblings — add the dock there).

---

## File Structure

**Backend:**
- Modify `src/Rpom.Infrastructure/Ai/Chat/AssistantTools.cs` — add 3 tool defs; extend `presentReport` schema (kinds table/kpi, chartTypes bar/pie/area, `columns`, `metrics`); expand system prompt guidance.
- Modify `src/Rpom.Infrastructure/Ai/Chat/AgentService.cs` — dispatch the 3 new tools; extend `BuildVisualizations` to parse `columns`/`metrics`/`inlineData`.
- Modify `tests/Rpom.Application.Tests/Ai/AgentVisualizationTests.cs` — add tests for table + kpi building.

**Frontend:**
- Modify `NextERP/types/api/ai.ts` — extend `ChatVisualization` (columns, metrics).
- Modify `NextERP/components/ai/VisualizationRenderer.tsx` — bar/pie/area chart + table + kpi.
- Create `NextERP/components/ai/AiAssistantDock.tsx` — floating button + slide-out panel hosting `AiChatPanel`; suggested-questions empty state.
- Modify `NextERP/components/ai/AiChatPanel.tsx` — accept optional `suggestions` prop; render them in empty state.
- Modify `NextERP/components/desktop/DesktopShell.tsx` — mount `<AiAssistantDock />` once (global).
- Modify `NextERP/data/subsystems.ts` — set the `ai` subsystem `showOnDesktop: false` (dock replaces the desktop icon/window). Keep `WinAiAssistant` file + registry entry (harmless; the dock reuses `AiChatPanel`).

---

## Task 1: Extend presentReport schema + tool defs + system prompt

**Files:** Modify `src/Rpom.Infrastructure/Ai/Chat/AssistantTools.cs`

- [ ] **Step 1: Add the three data-tool defs** into the `Defs` collection (after the existing `getSalesByPeriod` entry, before `presentReport`):

```csharp
        Tool("getTopSellers",
            "Xếp hạng món bán chạy trong khoảng ngày theo doanh thu hoặc số lượng. Trả về rank, tên món, số lượng, doanh thu, % tổng. Dùng cho 'món bán chạy' / 'top món'. by = 'revenue' (mặc định) hoặc 'quantity'. Ngày ISO yyyy-MM-dd.",
            """{"type":"object","properties":{"fromDate":{"type":"string"},"toDate":{"type":"string"},"topN":{"type":"integer"},"by":{"type":"string"}},"required":["fromDate","toDate"]}"""),
        Tool("compareSalesPeriods",
            "So sánh doanh thu giữa HAI khoảng ngày. Trả về tổng doanh thu, số hóa đơn, TB/hóa đơn của mỗi kỳ và chênh lệch %. Dùng cho 'tuần này so tuần trước' / 'so sánh 2 kỳ'. Ngày ISO yyyy-MM-dd.",
            """{"type":"object","properties":{"fromA":{"type":"string"},"toA":{"type":"string"},"fromB":{"type":"string"},"toB":{"type":"string"}},"required":["fromA","toA","fromB","toB"]}"""),
        Tool("analyzeItemPerformance",
            "Hiệu suất bán theo TỪNG món trong khoảng ngày: số lượng, doanh thu, giảm giá, số hóa đơn. Dùng cho 'món nào chậm' / 'phân tích món' / 'doanh thu từng món'. Ngày ISO yyyy-MM-dd.",
            """{"type":"object","properties":{"fromDate":{"type":"string"},"toDate":{"type":"string"}},"required":["fromDate","toDate"]}"""),
```

- [ ] **Step 2: Replace the `presentReport` tool def** with an extended schema covering all kinds/chartTypes/columns/metrics:

```csharp
        Tool("presentReport",
            "Yêu cầu giao diện HIỂN THỊ dữ liệu. KHÔNG lấy dữ liệu. Mỗi visualization trỏ tới dữ liệu một tool đã gọi qua 'dataRef' (vd 'r1.daily', 'r2' cho mảng gốc); KHÔNG tự chép số. Chọn kind+chartType hợp ngữ cảnh: chuỗi thời gian→chart line; xếp hạng→chart bar; tỉ trọng→chart pie; danh sách chi tiết→table (kèm columns); vài con số tổng→kpi (kèm metrics, dùng inlineData). series/columns tham chiếu tên field trong data.",
            """{"type":"object","properties":{"visualizations":{"type":"array","items":{"type":"object","properties":{"kind":{"type":"string","enum":["chart","table","kpi"]},"title":{"type":"string"},"chartType":{"type":"string","enum":["line","bar","pie","area"]},"xField":{"type":"string"},"series":{"type":"array","items":{"type":"object","properties":{"name":{"type":"string"},"field":{"type":"string"}},"required":["name","field"]}},"columns":{"type":"array","items":{"type":"object","properties":{"field":{"type":"string"},"header":{"type":"string"},"format":{"type":"string"}},"required":["field","header"]}},"metrics":{"type":"array","items":{"type":"object","properties":{"label":{"type":"string"},"value":{"type":"string"},"unit":{"type":"string"}},"required":["label","value"]}},"dataRef":{"type":"string"},"inlineData":{"type":"array","items":{"type":"object"}}},"required":["kind","title"]}}},"required":["visualizations"]}"""),
```

- [ ] **Step 3: Replace `SystemPrompt`** with expanded guidance:

```csharp
    public const string SystemPrompt = """
        Bạn là Trợ lý Vận hành AI của một nhà hàng Việt Nam (nền tảng RPOM). Trả lời bằng tiếng Việt.
        QUY TẮC:
        1. Luôn lấy SỐ LIỆU từ công cụ (tool) — TUYỆT ĐỐI không tự bịa con số.
        2. Chọn đúng công cụ theo câu hỏi: doanh thu tổng/theo ngày → getSalesByPeriod; món bán chạy → getTopSellers; so sánh 2 kỳ → compareSalesPeriods; hiệu suất từng món → analyzeItemPerformance.
        3. Khi nên trực quan hoá, gọi 'presentReport' với visualization trỏ 'dataRef' tới dữ liệu tool đã trả. KHÔNG chép mảng số vào tham số.
           - Chuỗi thời gian → kind 'chart', chartType 'line'.
           - Xếp hạng (top món) → kind 'chart', chartType 'bar'.
           - Tỉ trọng theo nhóm → kind 'chart', chartType 'pie'.
           - Bảng chi tiết nhiều cột → kind 'table' kèm 'columns'.
           - Vài chỉ số tổng (vd so sánh 2 kỳ) → kind 'kpi' kèm 'metrics' + 'inlineData'.
        4. Sau khi gọi presentReport, viết một đoạn nhận định NGẮN GỌN bằng tiếng Việt.
        5. Ngoài phạm vi doanh thu/bán hàng (v1.2 chỉ có công cụ doanh thu) thì nói rõ chưa hỗ trợ.
        """;
```

- [ ] **Step 4: Build**

Run: `dotnet build src/Rpom.Infrastructure/Rpom.Infrastructure.csproj`
Expected: Build succeeded, 0 errors.

- [ ] **Step 5: Commit**

```bash
git add src/Rpom.Infrastructure/Ai/Chat/AssistantTools.cs
git commit -m "feat(ai): 1.2 revenue tools + extended presentReport schema"
```

---

## Task 2: Dispatch the 3 new tools + extend BuildVisualizations

**Files:** Modify `src/Rpom.Infrastructure/Ai/Chat/AgentService.cs`, `tests/Rpom.Application.Tests/Ai/AgentVisualizationTests.cs`

- [ ] **Step 1: Add failing tests** for table + kpi visualization building. Append to `AgentVisualizationTests.cs`:

```csharp
    [Fact]
    public void BuildVisualizations_Table_ParsesColumnsAndData()
    {
        var cache = new Dictionary<string, JsonElement>
        {
            ["r2"] = JsonDocument.Parse("""[{"itemName":"Phở","qty":10,"revenue":500000},{"itemName":"Cơm","qty":5,"revenue":250000}]""").RootElement,
        };
        var args = JsonDocument.Parse(
            """{"visualizations":[{"kind":"table","title":"Top món","columns":[{"field":"itemName","header":"Món"},{"field":"qty","header":"SL"},{"field":"revenue","header":"Doanh thu","format":"money"}],"dataRef":"r2"}]}""").RootElement;

        var result = AgentService.BuildVisualizations(args, cache);

        result.Should().HaveCount(1);
        result[0].Kind.Should().Be("table");
        result[0].Columns.Should().HaveCount(3);
        result[0].Columns![2].Format.Should().Be("money");
        result[0].Data.Should().HaveCount(2);
    }

    [Fact]
    public void BuildVisualizations_Kpi_ParsesMetricsFromInlineData()
    {
        var args = JsonDocument.Parse(
            """{"visualizations":[{"kind":"kpi","title":"So sánh","metrics":[{"label":"Kỳ này","value":"12.000.000","unit":"đ"},{"label":"Thay đổi","value":"+8%"}]}]}""").RootElement;

        var result = AgentService.BuildVisualizations(args, new Dictionary<string, JsonElement>());

        result.Should().HaveCount(1);
        result[0].Kind.Should().Be("kpi");
        result[0].Metrics.Should().HaveCount(2);
        result[0].Metrics![0].Label.Should().Be("Kỳ này");
        result[0].Metrics![1].Value.Should().Be("+8%");
    }
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `dotnet test tests/Rpom.Application.Tests --filter "FullyQualifiedName~AgentVisualizationTests"`
Expected: the two new tests FAIL (Columns/Metrics always null in current `BuildVisualizations`).

- [ ] **Step 3: Extend `BuildVisualizations`** in `AgentService.cs`. Replace the body of the `foreach (var v in vizArr.EnumerateArray())` loop so it also parses `columns`, `metrics`, and `inlineData` (falling back to `inlineData` when `dataRef` yields nothing):

```csharp
        foreach (var v in vizArr.EnumerateArray())
        {
            string kind = GetStr(v, "kind") ?? "chart";
            string title = GetStr(v, "title") ?? "";
            string? chartType = GetStr(v, "chartType");
            string? xField = GetStr(v, "xField");

            var series = v.TryGetProperty("series", out var s) && s.ValueKind == JsonValueKind.Array
                ? s.EnumerateArray().Select(e => new AiSeries(GetStr(e, "name") ?? "", GetStr(e, "field") ?? "")).ToList()
                : null;

            var columns = v.TryGetProperty("columns", out var c) && c.ValueKind == JsonValueKind.Array
                ? c.EnumerateArray().Select(e => new AiColumn(GetStr(e, "field") ?? "", GetStr(e, "header") ?? "", GetStr(e, "format"))).ToList()
                : null;

            var metrics = v.TryGetProperty("metrics", out var m) && m.ValueKind == JsonValueKind.Array
                ? m.EnumerateArray().Select(e => new AiMetric(GetStr(e, "label") ?? "", GetStr(e, "value") ?? "", GetStr(e, "unit"))).ToList()
                : null;

            var data = ResolveDataRef(GetStr(v, "dataRef"), toolResults)
                ?? (v.TryGetProperty("inlineData", out var inl) && inl.ValueKind == JsonValueKind.Array ? RowsFrom(inl) : null);

            list.Add(new AiVisualization(kind, title, chartType, xField,
                series is null ? null : (IReadOnlyList<AiSeries>)series,
                columns is null ? null : (IReadOnlyList<AiColumn>)columns,
                metrics is null ? null : (IReadOnlyList<AiMetric>)metrics,
                data));
        }
```

Then add a small helper next to `ResolveDataRef` (reuses the same row-mapping shape):

```csharp
    private static IReadOnlyList<Dictionary<string, object?>> RowsFrom(JsonElement arr) =>
        arr.EnumerateArray().Select(row =>
            row.EnumerateObject().ToDictionary(
                p => p.Name,
                p => (object?)(p.Value.ValueKind == JsonValueKind.Number ? p.Value.GetDecimal() : p.Value.ToString())))
            .ToList();
```

(If `ResolveDataRef`'s existing inline row-mapping lambda is identical, refactor it to call `RowsFrom` too — DRY — but only if trivially safe.)

- [ ] **Step 4: Add the 3 tool dispatch branches** in `DispatchToolAsync`, after the existing `getSalesByPeriod` branch and before the `presentReport` branch. Each mirrors the `getSalesByPeriod` pattern (call handler via `sender`, cache result under `r{++rid}`, return `{resultId, data}`):

```csharp
        if (name == "getTopSellers")
        {
            DateTime? from = ParseDate(args, "fromDate");
            DateTime? to = ParseDate(args, "toDate");
            int topN = GetInt(args, "topN", 10);
            string by = GetStr(args, "by") ?? "revenue";
            var res = await sender.Send(new TopSellerReport.Query(new ReportFilter(from, to, null, null, null, null), topN, by), ct);
            var payload = new { items = res.Value.Select(x => new { rank = x.Rank, itemName = x.ItemName, quantity = x.TotalQuantity, revenue = x.TotalRevenue, pct = x.PercentageOfTotal }) };
            string id = $"r{++rid}";
            toolResults[id] = JsonSerializer.SerializeToElement(payload);
            return (JsonSerializer.Serialize(new { resultId = id, data = payload }), rid);
        }

        if (name == "analyzeItemPerformance")
        {
            DateTime? from = ParseDate(args, "fromDate");
            DateTime? to = ParseDate(args, "toDate");
            var res = await sender.Send(new ItemReport.Query(new ReportFilter(from, to, null, null, null, null)), ct);
            var payload = new { items = res.Value.Select(x => new { itemName = x.ItemName, uom = x.UomCode, quantity = x.TotalQuantity, revenue = x.TotalRevenue, discount = x.TotalDiscount, bills = x.BillCount }) };
            string id = $"r{++rid}";
            toolResults[id] = JsonSerializer.SerializeToElement(payload);
            return (JsonSerializer.Serialize(new { resultId = id, data = payload }), rid);
        }

        if (name == "compareSalesPeriods")
        {
            var a = await sender.Send(new RevenueReport.Query(new ReportFilter(ParseDate(args, "fromA"), ParseDate(args, "toA"), null, null, null, null), "day"), ct);
            var b = await sender.Send(new RevenueReport.Query(new ReportFilter(ParseDate(args, "fromB"), ParseDate(args, "toB"), null, null, null, null), "day"), ct);
            decimal ra = a.Value.TotalRevenue, rb = b.Value.TotalRevenue;
            decimal changePct = rb > 0 ? (ra - rb) / rb * 100 : 0;
            var payload = new
            {
                periodA = new { revenue = ra, bills = a.Value.BillCount, avgPerBill = a.Value.AverageBill },
                periodB = new { revenue = rb, bills = b.Value.BillCount, avgPerBill = b.Value.AverageBill },
                changePct,
            };
            string id = $"r{++rid}";
            toolResults[id] = JsonSerializer.SerializeToElement(payload);
            return (JsonSerializer.Serialize(new { resultId = id, data = payload }), rid);
        }
```

Add the needed usings at the top of the file if missing:
```csharp
using Rpom.Application.Reports.TopSellerReport;
using Rpom.Application.Reports.ItemReport;
```
And add a `GetInt` helper next to `GetStr`:
```csharp
    private static int GetInt(JsonElement args, string prop, int fallback) =>
        args.ValueKind == JsonValueKind.Object && args.TryGetProperty(prop, out var el) && el.TryGetInt32(out int v)
            ? v : fallback;
```

- [ ] **Step 5: Run tests to verify they pass**

Run: `dotnet test tests/Rpom.Application.Tests --filter "FullyQualifiedName~AgentVisualizationTests"`
Expected: all tests PASS (3 total).

- [ ] **Step 6: Build the API**

Run: `dotnet build src/Rpom.Api/Rpom.Api.csproj`
Expected: Build succeeded, 0 errors.

- [ ] **Step 7: Commit**

```bash
git add src/Rpom.Infrastructure/Ai/Chat/AgentService.cs tests/Rpom.Application.Tests/Ai/AgentVisualizationTests.cs
git commit -m "feat(ai): dispatch top-sellers/compare/item tools + table+kpi building"
```

---

## Task 3: Extend FE visualization type + renderer (bar/pie/area/table/kpi)

**Files:** Modify `NextERP/types/api/ai.ts`, `NextERP/components/ai/VisualizationRenderer.tsx`

- [ ] **Step 1: Extend `ChatVisualization`** in `types/api/ai.ts`:

```ts
export interface ChatVisualization {
  kind: "chart" | "table" | "kpi";
  title: string;
  chartType?: "line" | "bar" | "pie" | "area";
  xField?: string;
  series?: { name: string; field: string }[];
  columns?: { field: string; header: string; format?: "money" | "number" | "percent" | "date" }[];
  metrics?: { label: string; value: string; unit?: string }[];
  data?: Record<string, unknown>[];
}
```

- [ ] **Step 2: Rewrite `VisualizationRenderer.tsx`** to handle every kind:

```tsx
"use client";

import {
  ChartComponent, SeriesCollectionDirective, SeriesDirective,
  Inject, LineSeries, ColumnSeries, AreaSeries, Category, Legend, Tooltip,
  AccumulationChartComponent, AccumulationSeriesCollectionDirective,
  AccumulationSeriesDirective, PieSeries, AccumulationLegend, AccumulationTooltip,
} from "@syncfusion/ej2-react-charts";
import type { ChatVisualization } from "@/types/api/ai";

const CARTESIAN: Record<string, "Line" | "Column" | "Area"> = {
  line: "Line", bar: "Column", area: "Area",
};

export function VisualizationRenderer({ viz }: { viz: ChatVisualization }) {
  if (viz.kind === "kpi" && viz.metrics) {
    return (
      <div className="my-2">
        <div className="text-sm font-medium mb-1">{viz.title}</div>
        <div className="grid grid-cols-2 md:grid-cols-3 gap-2">
          {viz.metrics.map((m, i) => (
            <div key={i} className="rounded-lg border border-gray-200 px-3 py-2">
              <div className="text-xs text-gray-500">{m.label}</div>
              <div className="text-base font-semibold">{m.value}{m.unit ? ` ${m.unit}` : ""}</div>
            </div>
          ))}
        </div>
      </div>
    );
  }

  if (viz.kind === "table" && viz.columns && viz.data) {
    return (
      <div className="my-2 overflow-x-auto">
        <div className="text-sm font-medium mb-1">{viz.title}</div>
        <table className="w-full text-sm border-collapse border border-gray-300">
          <thead>
            <tr className="bg-gray-100 text-gray-600">
              {viz.columns.map((c) => (
                <th key={c.field} className="border border-gray-300 px-3 py-1.5 text-left">{c.header}</th>
              ))}
            </tr>
          </thead>
          <tbody>
            {viz.data.map((row, i) => (
              <tr key={i} className="hover:bg-gray-50">
                {viz.columns!.map((c) => (
                  <td key={c.field} className="border border-gray-300 px-3 py-1.5">
                    {formatCell(row[c.field], c.format)}
                  </td>
                ))}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    );
  }

  if (viz.kind === "chart" && viz.chartType === "pie" && viz.data && viz.series?.[0]) {
    const value = viz.series[0].field;
    return (
      <div className="h-64 my-2">
        <div className="text-sm font-medium mb-1">{viz.title}</div>
        <AccumulationChartComponent legendSettings={{ visible: true }} tooltip={{ enable: true }}>
          <Inject services={[PieSeries, AccumulationLegend, AccumulationTooltip]} />
          <AccumulationSeriesCollectionDirective>
            <AccumulationSeriesDirective
              dataSource={viz.data as object[]}
              xName={viz.xField}
              yName={value}
              type="Pie"
            />
          </AccumulationSeriesCollectionDirective>
        </AccumulationChartComponent>
      </div>
    );
  }

  if (viz.kind === "chart" && viz.chartType && CARTESIAN[viz.chartType] && viz.data) {
    const t = CARTESIAN[viz.chartType];
    return (
      <div className="h-64 my-2">
        <div className="text-sm font-medium mb-1">{viz.title}</div>
        <ChartComponent
          primaryXAxis={{ valueType: "Category" }}
          primaryYAxis={{ labelFormat: "N0" }}
          legendSettings={{ visible: true }}
          tooltip={{ enable: true }}
        >
          <Inject services={[LineSeries, ColumnSeries, AreaSeries, Category, Legend, Tooltip]} />
          <SeriesCollectionDirective>
            {(viz.series ?? []).map((s) => (
              <SeriesDirective
                key={s.field}
                type={t}
                dataSource={viz.data as object[]}
                xName={viz.xField}
                yName={s.field}
                name={s.name}
                marker={{ visible: t === "Line" }}
              />
            ))}
          </SeriesCollectionDirective>
        </ChartComponent>
      </div>
    );
  }

  return <div className="text-xs text-gray-400">[{viz.kind}] không hiển thị được</div>;
}

function formatCell(value: unknown, format?: string): string {
  if (value === null || value === undefined) return "";
  if (typeof value === "number") {
    if (format === "money") return value.toLocaleString("vi-VN") + "đ";
    if (format === "percent") return value.toFixed(1) + "%";
    if (format === "number") return value.toLocaleString("vi-VN");
    return value.toLocaleString("vi-VN");
  }
  return String(value);
}
```

If any Syncfusion export name (`ColumnSeries`, `AreaSeries`, `AccumulationChartComponent`, etc.) does not exist in the installed `@syncfusion/ej2-react-charts`, confirm the correct name by checking `NextERP/components/reports/TopSellerTab.tsx` (uses `BarSeries` for horizontal bars) and `CategoryTab.tsx` (uses `AccumulationChartComponent`/`PieSeries`). Match the actually-exported names; report any substitution (e.g. if vertical bars need `ColumnSeries` vs `BarSeries`).

- [ ] **Step 3: Typecheck**

Run (in NextERP): `npx tsc --noEmit -p tsconfig.json 2>&1 | grep -c "error TS"`
Expected: 0

- [ ] **Step 4: Commit**

```bash
git add types/api/ai.ts components/ai/VisualizationRenderer.tsx
git commit -m "feat(ai): renderer supports bar/pie/area/table/kpi"
```

---

## Task 4: Floating AI dock (global) + suggestions

**Files:** Modify `NextERP/components/ai/AiChatPanel.tsx`, create `NextERP/components/ai/AiAssistantDock.tsx`, modify `NextERP/components/desktop/DesktopShell.tsx`, modify `NextERP/data/subsystems.ts`

- [ ] **Step 1: Add a `suggestions` prop + empty-state to `AiChatPanel`.** At the top of the component signature, change it to accept props:

```tsx
export function AiChatPanel({ suggestions = [] }: { suggestions?: string[] }) {
```

Then inside the message-list `<div className="flex-1 overflow-auto p-3 space-y-3">`, render the suggestions when there are no turns yet. Insert this as the FIRST child of that div (before the `{turns.map(...)}`):

```tsx
        {turns.length === 0 && suggestions.length > 0 && (
          <div className="space-y-2">
            <div className="text-xs text-gray-400">Gợi ý câu hỏi:</div>
            {suggestions.map((q) => (
              <button
                key={q}
                onClick={() => { setInput(q); }}
                className="block w-full text-left text-sm border border-gray-200 rounded px-3 py-1.5 hover:bg-gray-50"
              >
                {q}
              </button>
            ))}
          </div>
        )}
```

(`setInput(q)` fills the box so the user reviews before sending — no auto-send.)

- [ ] **Step 2: Create `AiAssistantDock.tsx`** — the global floating button + slide-out panel:

```tsx
"use client";

import { useState } from "react";
import { AiChatPanel } from "@/components/ai/AiChatPanel";

const SUGGESTIONS = [
  "Doanh thu 7 ngày qua thế nào?",
  "Top 5 món bán chạy tháng này",
  "So sánh doanh thu tuần này với tuần trước",
  "Phân tích doanh thu từng món tháng này",
];

export function AiAssistantDock() {
  const [open, setOpen] = useState(false);

  return (
    <>
      <button
        onClick={() => setOpen((v) => !v)}
        className="fixed bottom-5 right-5 z-[9998] h-12 w-12 rounded-full bg-blue-600 text-white text-xl shadow-lg hover:bg-blue-700"
        title="Trợ lý AI"
        aria-label="Trợ lý AI"
      >
        {"\u{1F916}"}
      </button>

      {open && (
        <div className="fixed bottom-20 right-5 z-[9999] flex h-[70vh] w-[400px] max-w-[92vw] flex-col rounded-xl border border-gray-200 bg-white shadow-2xl">
          <div className="flex items-center justify-between border-b border-gray-200 px-3 py-2">
            <span className="text-sm font-semibold">Trợ lý AI — Doanh thu</span>
            <button onClick={() => setOpen(false)} className="text-gray-400 hover:text-gray-600" aria-label="Đóng">✕</button>
          </div>
          <div className="flex-1 min-h-0">
            <AiChatPanel suggestions={SUGGESTIONS} />
          </div>
        </div>
      )}
    </>
  );
}
```

- [ ] **Step 3: Mount the dock globally** in `DesktopShell.tsx`. Add the import near the other component imports:

```tsx
import { AiAssistantDock } from "@/components/ai/AiAssistantDock";
```

Then render `<AiAssistantDock />` as a sibling just before the closing `</div>` of the root `<div className="desktop">` (i.e. right after `<Taskbar ... />`).

- [ ] **Step 4: Hide the redundant desktop icon.** In `data/subsystems.ts`, change the `ai` entry's `showOnDesktop: true` to `showOnDesktop: false` (the floating dock replaces it). Leave `win: "WinAiAssistant"` as-is.

- [ ] **Step 5: Typecheck + production build**

Run: `npx tsc --noEmit -p tsconfig.json 2>&1 | grep -c "error TS"` → 0
Run: `npx next build` → "Compiled successfully"

- [ ] **Step 6: Commit**

```bash
git add components/ai/AiChatPanel.tsx components/ai/AiAssistantDock.tsx components/desktop/DesktopShell.tsx data/subsystems.ts
git commit -m "feat(ai): global floating chat dock + suggested questions"
```

---

## Task 5: Docs + smoke test

**Files:** Modify `docs/07-features/16-ai-operations-assistant.md`, `Rpom-backend/CHANGES.md`

- [ ] **Step 1: Update the feature doc** — add a "1.2" section: the 3 new tools (with which handler each wraps), the extended chart/table/kpi rendering, the floating dock entry point (replaces the 1.1 window). Cite real `file:line`. Note the docs repo is on `master` — if committing there is blocked by branch, leave the edit uncommitted and report it (mirror how 1.1 handled it).

- [ ] **Step 2: Append a CHANGES.md entry** (Rpom-backend, branch `Long`) summarizing 1.2 in a few bullets.

- [ ] **Step 3: Manual smoke test** (needs Azure config already seeded via `scripts/azure-openai.local.sh` + rebuilt `rpom-api` container). Log in as `owner01`/`123`, POST `/api/ai/chat` for each: "top 5 món bán chạy tháng này" (expect a `bar` viz), "so sánh doanh thu tuần này với tuần trước" (expect `kpi`), "phân tích doanh thu từng món" (expect `table`). Confirm each returns a narrative + the expected visualization kind with resolved data. Record results in `docs/verify/`.

- [ ] **Step 4: Commit** (CHANGES.md on `Long`; verify note wherever appropriate).

```bash
git add CHANGES.md && git commit -m "docs(ai): changelog for AI assistant 1.2"
```

---

## Self-Review

**Scope coverage (against the 1.2 decisions):**
- 3 revenue tools (top-sellers, compare, item analysis) → Task 1 (defs) + Task 2 (dispatch). ✓
- bar/pie/table/kpi visualizations → Task 1 (schema), Task 2 (`BuildVisualizations` columns/metrics), Task 3 (renderer). ✓
- floating sidebar on every screen + suggestions → Task 4. ✓
- NO streaming, NO source citation → nothing in plan adds them. ✓

**Placeholder scan:** every code step has full code; the only judgment points are explicit (Syncfusion export-name confirmation in Task 3 Step 2, which cites the exact reference files to check).

**Type consistency:** `AiColumn(Field, Header, Format)` / `AiMetric(Label, Value, Unit)` (1.1 contract, already exist) are what Task 2 constructs and Task 3's FE `columns`/`metrics` mirror (field names `field/header/format`, `label/value/unit`). `BuildVisualizations` signature unchanged (`JsonElement args, IReadOnlyDictionary<string, JsonElement> toolResults`) — tests call it the same way as the 1.1 test. `DispatchToolAsync` keeps its `(string Output, int NextRid)` return + `rid` by-value threading from 1.1.

**Cross-check with 1.1 reality:** `AiVisualization` already has `Columns` and `Metrics` slots (defined in 1.1 Task 1 but unused until now) — Task 2 fills them; no contract change needed. Confirmed against `AiVisualization.cs`.
