# AI Assistant Vertical Spine 1.1 — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Prove the whole AI loop end-to-end — a Vietnamese question about revenue makes the Azure-OpenAI agent call `getSalesByPeriod`, then `presentReport`, and the NextERP chat panel renders a real line chart plus a grounded text answer.

**Architecture:** Generalize the proven Azure REST chat-completions + tool-calling pattern in `LockSuggestionAdvisor` into a reusable `AzureChatCompletionClient` + `AgentService`. The agent runs a bounded tool loop; data tools return chart-ready arrays keyed by `resultId`; `presentReport` carries only visualization specs that reference tool data by `dataRef`, which the backend resolves before returning. Non-streaming JSON response for 1.1 (SSE deferred to 1.3). FE renders the returned visualizations with the existing Syncfusion chart components.

**Tech Stack:** ASP.NET Core 10 · EF Core/Postgres · Azure OpenAI (Foundry) chat-completions REST · MediatR CQRS · Next.js 16 (NextERP) · Syncfusion charts · xUnit + Testcontainers.

**Scope of 1.1 (thin slice):** one data tool (`getSalesByPeriod`) + `presentReport` + non-streaming `POST /api/ai/chat` + minimal chat panel + line-chart renderer. Deferred: other tools (1.2), SSE streaming + full sidebar + more chart kinds (1.3).

**Reference (read before starting):**
- `Rpom.Infrastructure/Ai/LockSuggestionAdvisor.cs` — the verified Azure REST shape, tool loop, message persistence, REST DTO classes. Reuse its structure.
- `docs/superpowers/specs/2026-08-02-ai-assistant-azure-visualization-design.md` — this slice's parent design (Decision A Azure, Decision B visualization, contract §2.2).
- `docs/04-specs/AI_Operations_Assistant.md` §5 `getSalesByPeriod` tool contract.
- `Rpom.Application/Reports/RevenueReport/RevenueReport.cs` — the data source the tool wraps.
- Backend rules: `Rpom-backend/CLAUDE.md` (CQRS-per-usecase §2, endpoint §3, Result §4, permissions §6). FE rules: memories `feedback_frontend_conventions`, `feedback_reference_design`.

---

## File Structure

**Backend (Rpom-backend):**
- Create `src/Rpom.Application/Abstraction/Ai/AiVisualization.cs` — the visualization contract records (agent-output abstraction type, not a use-case Response).
- Create `src/Rpom.Application/Abstraction/Ai/IAgentService.cs` — `RunAsync` interface + `AgentTurnResult` record.
- Create `src/Rpom.Infrastructure/Ai/Chat/AzureChatCompletionClient.cs` — generalized Azure REST call (messages + tools → assistant message). REST DTOs moved here.
- Create `src/Rpom.Infrastructure/Ai/Chat/AssistantTools.cs` — tool JSON definitions (`getSalesByPeriod`, `presentReport`) + Vietnamese system prompt.
- Create `src/Rpom.Infrastructure/Ai/Chat/AgentService.cs` — the tool loop, tool dispatch (data tool via `ISender`→RevenueReport, `presentReport` dataRef resolution), conversation/message persistence.
- Create `src/Rpom.Application/Ai/Chat/SendChatMessage.cs` — CQRS command/handler wrapping `IAgentService`.
- Create `src/Rpom.Api/Endpoints/Erp/Ai/SendChatMessageEndpoint.cs` — `POST /api/ai/chat`.
- Modify `src/Rpom.Application/Access/Permissions.cs` — add `AiAsk = "ai:ask"`.
- Modify `src/Rpom.Infrastructure/DependencyInjection.cs` — register `IAgentService`, `AzureChatCompletionClient` (+ named HttpClient).
- Test `tests/Rpom.Application.Tests/Ai/AgentVisualizationTests.cs` — dataRef resolution + tool-result caching (no live LLM).

**Frontend (NextERP):**
- Create `types/api/ai.ts` — `ChatVisualization`, `SendChatResponse`.
- Create `lib/api/ai.ts` — `aiApi.chat(message, conversationId?)`.
- Create `components/ai/VisualizationRenderer.tsx` — renders `kind:"chart"` line via Syncfusion (1.1); table/kpi stubbed with a "chưa hỗ trợ" note.
- Create `components/ai/AiChatPanel.tsx` — minimal panel: message list + input + calls `aiApi.chat`.
- Modify `components/windows/*` — register a `WinAiAssistant` window hosting `AiChatPanel` (follow existing window registration pattern; sidebar/floating button deferred to 1.3).

---

## Task 1: Visualization contract (backend abstraction types)

**Files:**
- Create: `src/Rpom.Application/Abstraction/Ai/AiVisualization.cs`

- [ ] **Step 1: Write the contract records**

```csharp
namespace Rpom.Application.Abstraction.Ai;

/// <summary>
///     One visualization the AI asks the UI to render. Data always originates from a data
///     tool: the model supplies <see cref="DataRef"/> (a dotted path into a prior tool result),
///     and the backend injects the resolved rows into <see cref="Data"/> before returning.
///     Contract is shared by the agent (Infrastructure) and the FE renderer.
/// </summary>
public sealed record AiVisualization(
    string Kind,                                   // "chart" | "table" | "kpi"
    string Title,
    string? ChartType,                             // "line" | "bar" | "pie" | "area" (kind=chart)
    string? XField,                                // category axis field (kind=chart)
    IReadOnlyList<AiSeries>? Series,               // kind=chart
    IReadOnlyList<AiColumn>? Columns,              // kind=table
    IReadOnlyList<AiMetric>? Metrics,              // kind=kpi
    IReadOnlyList<Dictionary<string, object?>>? Data); // resolved rows (never emitted by the model)

public sealed record AiSeries(string Name, string Field);
public sealed record AiColumn(string Field, string Header, string? Format);
public sealed record AiMetric(string Label, string Value, string? Unit);
```

- [ ] **Step 2: Build to verify it compiles**

Run: `dotnet build src/Rpom.Application/Rpom.Application.csproj`
Expected: Build succeeded.

- [ ] **Step 3: Commit**

```bash
git add src/Rpom.Application/Abstraction/Ai/AiVisualization.cs
git commit -m "feat(ai): add visualization contract records"
```

---

## Task 2: Agent service interface + result type

**Files:**
- Create: `src/Rpom.Application/Abstraction/Ai/IAgentService.cs`

- [ ] **Step 1: Write the interface + result record**

```csharp
namespace Rpom.Application.Abstraction.Ai;

/// <summary>
///     Runs one assistant turn: takes the user's message (and optional existing conversation),
///     drives the Azure tool-calling loop, and returns the grounded narrative plus any
///     visualizations the model asked to render via presentReport.
/// </summary>
public interface IAgentService
{
    Task<AgentTurnResult> RunAsync(long? conversationId, string userMessage, CancellationToken ct);
}

public sealed record AgentTurnResult(
    long ConversationId,
    string Narrative,
    IReadOnlyList<AiVisualization> Visualizations);
```

- [ ] **Step 2: Build**

Run: `dotnet build src/Rpom.Application/Rpom.Application.csproj`
Expected: Build succeeded.

- [ ] **Step 3: Commit**

```bash
git add src/Rpom.Application/Abstraction/Ai/IAgentService.cs
git commit -m "feat(ai): add IAgentService abstraction"
```

---

## Task 3: Azure chat-completions client (generalized from LockSuggestionAdvisor)

**Files:**
- Create: `src/Rpom.Infrastructure/Ai/Chat/AzureChatCompletionClient.cs`

This lifts the verified REST shape out of `LockSuggestionAdvisor` into a reusable client. It sends `messages + tools`, returns the raw assistant message (content and/or tool_calls) so the agent loop can act on it.

- [ ] **Step 1: Write the client**

```csharp
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Serialization;
using Rpom.Application.Abstraction.Configuration;
using Rpom.Application.Configuration;

namespace Rpom.Infrastructure.Ai.Chat;

/// <summary>
///     Reusable Azure OpenAI (Foundry) Chat Completions caller. Same verified request shape as
///     LockSuggestionAdvisor: POST {endpoint}/openai/deployments/{deployment}/chat/completions
///     ?api-version=2025-01-01-preview, header api-key. Returns the assistant message so callers
///     can run their own tool loop.
/// </summary>
internal sealed class AzureChatCompletionClient(HttpClient http, IConfigValueService config)
{
    private const string ApiVersion = "2025-01-01-preview";
    private static readonly JsonSerializerOptions Json = new()
    {
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
    };

    /// <summary>Null when Azure is not configured (documented "chưa cấu hình AI" path).</summary>
    public async Task<ChatCompletion?> CompleteAsync(
        IReadOnlyList<ChatMessage> messages, IReadOnlyList<ChatTool>? tools, CancellationToken ct)
    {
        string? endpoint = await config.GetAsync(ConfigCodes.AzureOpenAiEndpoint, ct);
        string? apiKey = await config.GetAsync(ConfigCodes.AzureOpenAiApiKey, ct);
        string? deployment = await config.GetAsync(ConfigCodes.AzureOpenAiDeployment, ct);
        if (string.IsNullOrWhiteSpace(endpoint) || string.IsNullOrWhiteSpace(apiKey) || string.IsNullOrWhiteSpace(deployment))
            return null;

        string url = $"{endpoint.TrimEnd('/')}/openai/deployments/{Uri.EscapeDataString(deployment)}/chat/completions?api-version={ApiVersion}";
        var body = new ChatRequest { Messages = messages.ToList(), Tools = tools?.ToList(), ToolChoice = tools is { Count: > 0 } ? "auto" : null };

        using var req = new HttpRequestMessage(HttpMethod.Post, url) { Content = JsonContent.Create(body, options: Json) };
        req.Headers.TryAddWithoutValidation("api-key", apiKey);
        using HttpResponseMessage resp = await http.SendAsync(req, ct);
        resp.EnsureSuccessStatusCode();
        ChatResponse? parsed = await resp.Content.ReadFromJsonAsync<ChatResponse>(Json, ct);
        var choice = parsed?.Choices?.FirstOrDefault();
        return choice is null ? null : new ChatCompletion(choice.Message, choice.FinishReason, parsed!.Usage?.TotalTokens ?? 0);
    }

    // ── request/response DTOs (verified shape — mirrors LockSuggestionAdvisor) ──
    public sealed class ChatMessage
    {
        [JsonPropertyName("role")] public string Role { get; set; } = "";
        [JsonPropertyName("content")] public string? Content { get; set; }
        [JsonPropertyName("tool_calls")] public List<ChatToolCall>? ToolCalls { get; set; }
        [JsonPropertyName("tool_call_id")] public string? ToolCallId { get; set; }
    }
    public sealed class ChatToolCall
    {
        [JsonPropertyName("id")] public string Id { get; set; } = "";
        [JsonPropertyName("type")] public string Type { get; set; } = "function";
        [JsonPropertyName("function")] public ChatFunctionCall Function { get; set; } = new();
    }
    public sealed class ChatFunctionCall
    {
        [JsonPropertyName("name")] public string Name { get; set; } = "";
        [JsonPropertyName("arguments")] public string Arguments { get; set; } = "{}";
    }
    public sealed class ChatTool
    {
        [JsonPropertyName("type")] public string Type { get; set; } = "function";
        [JsonPropertyName("function")] public ChatFunctionDef Function { get; set; } = new();
    }
    public sealed class ChatFunctionDef
    {
        [JsonPropertyName("name")] public string Name { get; set; } = "";
        [JsonPropertyName("description")] public string Description { get; set; } = "";
        [JsonPropertyName("parameters")] public JsonElement Parameters { get; set; }
    }
    private sealed class ChatRequest
    {
        [JsonPropertyName("messages")] public List<ChatMessage> Messages { get; set; } = [];
        [JsonPropertyName("tools")] public List<ChatTool>? Tools { get; set; }
        [JsonPropertyName("tool_choice")] public string? ToolChoice { get; set; }
    }
    private sealed class ChatResponse
    {
        [JsonPropertyName("choices")] public List<Choice>? Choices { get; set; }
        [JsonPropertyName("usage")] public Usage? Usage { get; set; }
    }
    private sealed class Choice
    {
        [JsonPropertyName("message")] public ChatMessage Message { get; set; } = new();
        [JsonPropertyName("finish_reason")] public string? FinishReason { get; set; }
    }
    private sealed class Usage { [JsonPropertyName("total_tokens")] public int? TotalTokens { get; set; } }
}

internal sealed record ChatCompletion(
    AzureChatCompletionClient.ChatMessage Message, string? FinishReason, int TotalTokens);
```

- [ ] **Step 2: Build**

Run: `dotnet build src/Rpom.Infrastructure/Rpom.Infrastructure.csproj`
Expected: Build succeeded.

- [ ] **Step 3: Commit**

```bash
git add src/Rpom.Infrastructure/Ai/Chat/AzureChatCompletionClient.cs
git commit -m "feat(ai): reusable Azure chat-completions client"
```

---

## Task 4: Tool definitions + system prompt

**Files:**
- Create: `src/Rpom.Infrastructure/Ai/Chat/AssistantTools.cs`

- [ ] **Step 1: Write the tool defs + prompt**

```csharp
using System.Text.Json;

namespace Rpom.Infrastructure.Ai.Chat;

/// <summary>The 1.1 tool set: one data tool + the presentation tool. Descriptions teach the model
/// when to use each. Extended in sub-project 1.2.</summary>
internal static class AssistantTools
{
    public static readonly List<AzureChatCompletionClient.ChatTool> Defs =
    [
        Tool("getSalesByPeriod",
            "Doanh thu theo khoảng ngày: tổng doanh thu, số hóa đơn, trung bình/hóa đơn, và mảng doanh thu theo NGÀY (dùng để vẽ biểu đồ). Dùng cho câu hỏi về 'doanh thu' / 'bao nhiêu hóa đơn'. Ngày dạng ISO yyyy-MM-dd.",
            """{"type":"object","properties":{"fromDate":{"type":"string"},"toDate":{"type":"string"}},"required":["fromDate","toDate"]}"""),
        Tool("presentReport",
            "Yêu cầu giao diện HIỂN THỊ biểu đồ/bảng. KHÔNG lấy dữ liệu. Mỗi visualization trỏ tới dữ liệu của một tool đã gọi qua 'dataRef' (vd 'r1.daily'); KHÔNG tự chép số. Chuỗi thời gian → chartType 'line'.",
            """{"type":"object","properties":{"visualizations":{"type":"array","items":{"type":"object","properties":{"kind":{"type":"string"},"title":{"type":"string"},"chartType":{"type":"string"},"xField":{"type":"string"},"series":{"type":"array","items":{"type":"object","properties":{"name":{"type":"string"},"field":{"type":"string"}},"required":["name","field"]}},"dataRef":{"type":"string"}},"required":["kind","title"]}}},"required":["visualizations"]}"""),
    ];

    public const string SystemPrompt = """
        Bạn là Trợ lý Vận hành AI của một nhà hàng Việt Nam (nền tảng RPOM). Trả lời bằng tiếng Việt.
        QUY TẮC:
        1. Luôn lấy SỐ LIỆU từ công cụ (tool) — TUYỆT ĐỐI không tự bịa con số.
        2. Khi câu trả lời nên có biểu đồ, gọi 'presentReport' với visualization trỏ 'dataRef' tới
           dữ liệu tool đã trả (vd doanh thu theo ngày → 'r1.daily'). Không chép mảng số vào tham số.
        3. Chuỗi thời gian → 'line'. Sau khi gọi presentReport, viết một đoạn nhận định NGẮN GỌN.
        4. Ngoài phạm vi doanh thu (v1.1 chỉ có công cụ doanh thu) thì nói rõ chưa hỗ trợ.
        """;

    private static AzureChatCompletionClient.ChatTool Tool(string name, string desc, string parametersJson) => new()
    {
        Function = new AzureChatCompletionClient.ChatFunctionDef
        {
            Name = name,
            Description = desc,
            Parameters = JsonDocument.Parse(parametersJson).RootElement.Clone(),
        },
    };
}
```

- [ ] **Step 2: Build**

Run: `dotnet build src/Rpom.Infrastructure/Rpom.Infrastructure.csproj`
Expected: Build succeeded.

- [ ] **Step 3: Commit**

```bash
git add src/Rpom.Infrastructure/Ai/Chat/AssistantTools.cs
git commit -m "feat(ai): 1.1 tool defs + system prompt"
```

---

## Task 5: Agent service — tool loop, dataRef resolution, persistence

**Files:**
- Create: `src/Rpom.Infrastructure/Ai/Chat/AgentService.cs`
- Test: `tests/Rpom.Application.Tests/Ai/AgentVisualizationTests.cs`

The novel logic — resolving `dataRef` against cached tool results — is unit-tested without a live LLM (Step 1-4). The full loop (Step 5) is exercised by a documented manual smoke test since it needs a real Azure deployment.

- [ ] **Step 1: Write the failing test for dataRef resolution**

```csharp
using System.Text.Json;
using FluentAssertions;
using Rpom.Infrastructure.Ai.Chat;

namespace Rpom.Application.Tests.Ai;

public class AgentVisualizationTests
{
    [Fact]
    public void ResolveDataRef_InjectsRowsFromCachedToolResult()
    {
        // tool result r1 with a "daily" array
        var cache = new Dictionary<string, JsonElement>
        {
            ["r1"] = JsonDocument.Parse("""{"total":74,"daily":[{"day":"14","revenue":12},{"day":"15","revenue":9}]}""").RootElement,
        };
        var vizArgs = JsonDocument.Parse(
            """{"visualizations":[{"kind":"chart","title":"DT","chartType":"line","xField":"day","series":[{"name":"Doanh thu","field":"revenue"}],"dataRef":"r1.daily"}]}""").RootElement;

        var result = AgentService.BuildVisualizations(vizArgs, cache);

        result.Should().HaveCount(1);
        result[0].ChartType.Should().Be("line");
        result[0].Data.Should().HaveCount(2);
        result[0].Data![0]["revenue"]!.ToString().Should().Be("12");
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `dotnet test tests/Rpom.Application.Tests --filter "FullyQualifiedName~AgentVisualizationTests"`
Expected: FAIL — `AgentService.BuildVisualizations` does not exist.

- [ ] **Step 3: Write AgentService (loop + BuildVisualizations)**

```csharp
using System.Diagnostics;
using System.Text.Json;
using MediatR;
using Rpom.Application.Abstraction.Ai;
using Rpom.Application.Abstraction.Clock;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Reports;
using Rpom.Application.Reports.RevenueReport;
using Rpom.Domain.Ai;
using Msg = Rpom.Infrastructure.Ai.Chat.AzureChatCompletionClient.ChatMessage;

namespace Rpom.Infrastructure.Ai.Chat;

internal sealed class AgentService(
    AzureChatCompletionClient client, ISender sender, IDbContext db, IDateTimeProvider clock)
    : IAgentService
{
    private const int MaxRounds = 6;

    public async Task<AgentTurnResult> RunAsync(long? conversationId, string userMessage, CancellationToken ct)
    {
        DateTime now = clock.UtcNow;
        AiConversation convo = await LoadOrCreateConversationAsync(conversationId, now, ct);
        int seq = convo.MessageCount;

        var messages = new List<Msg>
        {
            new() { Role = "system", Content = AssistantTools.SystemPrompt },
            new() { Role = "user", Content = userMessage },
        };
        db.AiMessages.Add(NewMessage(convo, AiMessageRole.User, userMessage, ++seq, now));

        var toolResults = new Dictionary<string, JsonElement>(); // resultId → data
        var visualizations = new List<AiVisualization>();
        string narrative = "";
        int rid = 0;

        for (int round = 0; round < MaxRounds; round++)
        {
            ChatCompletion? completion = await client.CompleteAsync(messages, AssistantTools.Defs, ct);
            if (completion is null)
                return new AgentTurnResult(convo.Id, "AI chưa được cấu hình (Azure OpenAI).", visualizations);

            var calls = completion.Message.ToolCalls;
            if (completion.FinishReason == "tool_calls" && calls is { Count: > 0 })
            {
                messages.Add(new Msg { Role = "assistant", Content = completion.Message.Content, ToolCalls = calls });
                foreach (var call in calls)
                {
                    string output = await DispatchToolAsync(call.Function.Name, call.Function.Arguments,
                        toolResults, visualizations, ref rid, ct);
                    messages.Add(new Msg { Role = "tool", ToolCallId = call.Id, Content = output });
                }
                continue;
            }

            narrative = completion.Message.Content ?? "";
            break;
        }

        db.AiMessages.Add(NewMessage(convo, AiMessageRole.Assistant, narrative, ++seq, clock.UtcNow));
        convo.MessageCount = seq;
        convo.UpdatedAt = clock.UtcNow;
        await db.SaveChangesAsync(ct);

        return new AgentTurnResult(convo.Id, narrative, visualizations);
    }

    private async Task<string> DispatchToolAsync(
        string name, string argsJson, Dictionary<string, JsonElement> toolResults,
        List<AiVisualization> visualizations, ref int rid, CancellationToken ct)
    {
        JsonElement args = string.IsNullOrWhiteSpace(argsJson)
            ? default : JsonDocument.Parse(argsJson).RootElement;

        if (name == "getSalesByPeriod")
        {
            DateTime? from = ParseDate(args, "fromDate");
            DateTime? to = ParseDate(args, "toDate");
            var filter = new ReportFilter(from, to, null, null, null, null);
            var res = await sender.Send(new RevenueReport.Query(filter, "day"), ct);
            var payload = new
            {
                total = res.Value.TotalRevenue,
                bills = res.Value.BillCount,
                avgPerBill = res.Value.AverageBill,
                daily = res.Value.RevenueTrend.Select(p => new { day = p.Label, revenue = p.CurrentRevenue }),
            };
            string id = $"r{++rid}";
            var json = JsonSerializer.SerializeToElement(payload);
            toolResults[id] = json;
            // hand the model the data plus its resultId so it can dataRef it
            return JsonSerializer.Serialize(new { resultId = id, data = payload });
        }

        if (name == "presentReport")
        {
            visualizations.AddRange(BuildVisualizations(args, toolResults));
            return """{"ok":true}""";
        }

        return """{"error":"unknown tool"}""";
    }

    /// <summary>Resolve each visualization's dataRef against cached tool results and inject rows.</summary>
    public static IReadOnlyList<AiVisualization> BuildVisualizations(
        JsonElement args, IReadOnlyDictionary<string, JsonElement> toolResults)
    {
        var list = new List<AiVisualization>();
        if (args.ValueKind != JsonValueKind.Object || !args.TryGetProperty("visualizations", out var vizArr)
            || vizArr.ValueKind != JsonValueKind.Array) return list;

        foreach (var v in vizArr.EnumerateArray())
        {
            string kind = GetStr(v, "kind") ?? "chart";
            string title = GetStr(v, "title") ?? "";
            string? chartType = GetStr(v, "chartType");
            string? xField = GetStr(v, "xField");
            var series = v.TryGetProperty("series", out var s) && s.ValueKind == JsonValueKind.Array
                ? s.EnumerateArray().Select(e => new AiSeries(GetStr(e, "name") ?? "", GetStr(e, "field") ?? "")).ToList()
                : null;
            var data = ResolveDataRef(GetStr(v, "dataRef"), toolResults);
            list.Add(new AiVisualization(kind, title, chartType, xField, series, null, null, data));
        }
        return list;
    }

    private static IReadOnlyList<Dictionary<string, object?>>? ResolveDataRef(
        string? dataRef, IReadOnlyDictionary<string, JsonElement> toolResults)
    {
        if (string.IsNullOrWhiteSpace(dataRef)) return null;
        string[] parts = dataRef.Split('.', 2);
        if (!toolResults.TryGetValue(parts[0], out JsonElement root)) return null;
        JsonElement node = root;
        if (parts.Length == 2 && (node.ValueKind != JsonValueKind.Object || !node.TryGetProperty(parts[1], out node)))
            return null;
        if (node.ValueKind != JsonValueKind.Array) return null;
        return node.EnumerateArray().Select(row =>
            row.EnumerateObject().ToDictionary(
                p => p.Name,
                p => (object?)(p.Value.ValueKind == JsonValueKind.Number ? p.Value.GetDecimal() : p.Value.ToString())))
            .ToList();
    }

    private async Task<AiConversation> LoadOrCreateConversationAsync(long? id, DateTime now, CancellationToken ct)
    {
        if (id is long existing)
        {
            var convo = await db.AiConversations.FindAsync([existing], ct);
            if (convo is not null) return convo;
        }
        var created = new AiConversation
        {
            OwnerStaffId = null, Title = null, Status = AiConversationStatus.Active,
            StartedAt = now, CreatedAt = now, UpdatedAt = now, MessageCount = 0,
        };
        db.AiConversations.Add(created);
        return created;
    }

    private static AiMessage NewMessage(AiConversation convo, string role, string content, int seq, DateTime now) =>
        new() { Conversation = convo, Role = role, Content = content, SequenceNumber = seq, CreatedAt = now };

    private static DateTime? ParseDate(JsonElement args, string prop) =>
        args.ValueKind == JsonValueKind.Object && args.TryGetProperty(prop, out var el)
        && DateTime.TryParse(el.GetString(), out var d) ? DateTime.SpecifyKind(d, DateTimeKind.Utc) : null;

    private static string? GetStr(JsonElement e, string prop) =>
        e.ValueKind == JsonValueKind.Object && e.TryGetProperty(prop, out var v) && v.ValueKind == JsonValueKind.String
        ? v.GetString() : null;
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `dotnet test tests/Rpom.Application.Tests --filter "FullyQualifiedName~AgentVisualizationTests"`
Expected: PASS.

- [ ] **Step 5: Manual smoke test note (documented, not automated)**

The full LLM loop needs a real Azure deployment. After Task 7 wiring, seed config rows (`azure_openai_endpoint`/`_api_key`/`_deployment`), run the API, POST `/api/ai/chat` with `{"message":"doanh thu 7 ngày qua"}`, and confirm the response has a non-empty `narrative` and one `line` visualization with resolved `data`. Record the result in `docs/verify/`.

- [ ] **Step 6: Commit**

```bash
git add src/Rpom.Infrastructure/Ai/Chat/AgentService.cs tests/Rpom.Application.Tests/Ai/AgentVisualizationTests.cs
git commit -m "feat(ai): agent tool loop + dataRef resolution"
```

---

## Task 6: Chat command handler + endpoint

**Files:**
- Create: `src/Rpom.Application/Ai/Chat/SendChatMessage.cs`
- Create: `src/Rpom.Api/Endpoints/Erp/Ai/SendChatMessageEndpoint.cs`
- Modify: `src/Rpom.Application/Access/Permissions.cs`

- [ ] **Step 1: Add the permission constant**

In `Permissions.cs`, add alongside existing report permissions:

```csharp
public const string AiAsk = "ai:ask";
```

- [ ] **Step 2: Write the command handler**

```csharp
using Rpom.Application.Abstraction.Ai;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Domain.Common;

namespace Rpom.Application.Ai.Chat;

public static class SendChatMessage
{
    public sealed record Command(long? ConversationId, string Message) : ICommand<Response>;

    public sealed record Response(
        long ConversationId, string Narrative, IReadOnlyList<AiVisualization> Visualizations);

    internal sealed class Handler(IAgentService agent) : ICommandHandler<Command, Response>
    {
        public async Task<Result<Response>> Handle(Command c, CancellationToken ct)
        {
            AgentTurnResult r = await agent.RunAsync(c.ConversationId, c.Message, ct);
            return Result.Success(new Response(r.ConversationId, r.Narrative, r.Visualizations));
        }
    }
}
```

> Note: `ICommand<Response>` (not `IQuery`) because a turn persists conversation/messages. Confirm the exact marker-interface name against an existing command file (e.g. `Rpom.Application/Tickets/.../*.cs`) before writing — mirror what the codebase uses.

- [ ] **Step 3: Write the endpoint**

```csharp
using MediatR;
using Rpom.Api.Results;
using Rpom.Application.Access;
using Rpom.Application.Ai.Chat;

namespace Rpom.Api.Endpoints.Erp.Ai;

internal sealed class SendChatMessageEndpoint : IEndpoint
{
    public sealed record Request(long? ConversationId, string Message);

    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapPost("api/ai/chat",
                async (Request req, ISender sender, CancellationToken ct) =>
                {
                    var result = await sender.Send(new SendChatMessage.Command(req.ConversationId, req.Message), ct);
                    return result.MatchOk();
                })
            .RequireAuthorization(Permissions.AiAsk)
            .WithTags("Ai")
            .WithName("SendChatMessage");
    }
}
```

- [ ] **Step 4: Build**

Run: `dotnet build src/Rpom.Api/Rpom.Api.csproj`
Expected: Build succeeded.

- [ ] **Step 5: Commit**

```bash
git add src/Rpom.Application/Ai/Chat/SendChatMessage.cs src/Rpom.Api/Endpoints/Erp/Ai/SendChatMessageEndpoint.cs src/Rpom.Application/Access/Permissions.cs
git commit -m "feat(ai): POST /api/ai/chat endpoint + handler"
```

---

## Task 7: DI registration

**Files:**
- Modify: `src/Rpom.Infrastructure/DependencyInjection.cs`

- [ ] **Step 1: Register the client + agent (+ HttpClient)**

Locate where `LockSuggestionAdvisor` / other AI services are registered (search `LockSuggestionAdvisor`). Add near it:

```csharp
services.AddHttpClient<AzureChatCompletionClient>();
services.AddScoped<IAgentService, AgentService>();
```

`AzureChatCompletionClient` is typed-HttpClient-injected; `AgentService` takes it + `ISender` + `IDbContext` + `IDateTimeProvider` (all already registered).

- [ ] **Step 2: Build the whole solution**

Run: `dotnet build`
Expected: Build succeeded.

- [ ] **Step 3: Commit**

```bash
git add src/Rpom.Infrastructure/DependencyInjection.cs
git commit -m "feat(ai): DI registration for chat agent"
```

---

## Task 8: Frontend — types + API client

**Files:**
- Create: `NextERP/types/api/ai.ts`
- Create: `NextERP/lib/api/ai.ts`

- [ ] **Step 1: Write the types**

```ts
export interface ChatVisualization {
  kind: "chart" | "table" | "kpi";
  title: string;
  chartType?: "line" | "bar" | "pie" | "area";
  xField?: string;
  series?: { name: string; field: string }[];
  data?: Record<string, unknown>[];
}

export interface SendChatResponse {
  conversationId: number;
  narrative: string;
  visualizations: ChatVisualization[];
}
```

- [ ] **Step 2: Write the API client**

```ts
"use client";

import { http } from "@/lib/http/client";
import type { SendChatResponse } from "@/types/api/ai";

export const aiApi = {
  chat: (message: string, conversationId?: number) =>
    http.post<SendChatResponse>("/api/ai/chat", { message, conversationId }),
};
```

- [ ] **Step 3: Typecheck**

Run (in NextERP): `npx tsc --noEmit -p tsconfig.json`
Expected: 0 errors.

- [ ] **Step 4: Commit**

```bash
git add NextERP/types/api/ai.ts NextERP/lib/api/ai.ts
git commit -m "feat(ai): FE chat types + api client"
```

---

## Task 9: Frontend — visualization renderer (line chart)

**Files:**
- Create: `NextERP/components/ai/VisualizationRenderer.tsx`

- [ ] **Step 1: Write the renderer**

```tsx
"use client";

import {
  ChartComponent, SeriesCollectionDirective, SeriesDirective,
  Inject, LineSeries, Category, Legend, Tooltip,
} from "@syncfusion/ej2-react-charts";
import type { ChartVisualization } from "@/types/api/ai";

export function VisualizationRenderer({ viz }: { viz: ChartVisualization }) {
  if (viz.kind !== "chart" || viz.chartType !== "line" || !viz.data) {
    return <div className="text-xs text-gray-400">[{viz.kind}] chưa hỗ trợ ở bản này</div>;
  }
  return (
    <div className="h-64 my-2">
      <div className="text-sm font-medium mb-1">{viz.title}</div>
      <ChartComponent
        primaryXAxis={{ valueType: "Category" }}
        primaryYAxis={{ labelFormat: "N0" }}
        legendSettings={{ visible: true }}
        tooltip={{ enable: true }}
      >
        <Inject services={[LineSeries, Category, Legend, Tooltip]} />
        <SeriesCollectionDirective>
          {(viz.series ?? []).map((s) => (
            <SeriesDirective
              key={s.field}
              type="Line"
              dataSource={viz.data}
              xName={viz.xField}
              yName={s.field}
              name={s.name}
              marker={{ visible: true }}
            />
          ))}
        </SeriesCollectionDirective>
      </ChartComponent>
    </div>
  );
}
```

- [ ] **Step 2: Typecheck**

Run: `npx tsc --noEmit -p tsconfig.json`
Expected: 0 errors.

- [ ] **Step 3: Commit**

```bash
git add NextERP/components/ai/VisualizationRenderer.tsx
git commit -m "feat(ai): visualization renderer (line chart)"
```

---

## Task 10: Frontend — minimal chat panel

**Files:**
- Create: `NextERP/components/ai/AiChatPanel.tsx`

- [ ] **Step 1: Write the panel**

```tsx
"use client";

import { useState } from "react";
import { aiApi } from "@/lib/api/ai";
import type { ChatVisualization } from "@/types/api/ai";
import { VisualizationRenderer } from "@/components/ai/VisualizationRenderer";

interface Turn {
  role: "user" | "ai";
  text: string;
  visualizations?: ChatVisualization[];
}

export function AiChatPanel() {
  const [turns, setTurns] = useState<Turn[]>([]);
  const [input, setInput] = useState("");
  const [busy, setBusy] = useState(false);
  const [conversationId, setConversationId] = useState<number | undefined>();

  const send = async () => {
    const message = input.trim();
    if (!message || busy) return;
    setInput("");
    setTurns((t) => [...t, { role: "user", text: message }]);
    setBusy(true);
    const res = await aiApi.chat(message, conversationId);
    setBusy(false);
    if (res.isSuccess && res.data) {
      setConversationId(res.data.conversationId);
      setTurns((t) => [...t, { role: "ai", text: res.data!.narrative, visualizations: res.data!.visualizations }]);
    } else {
      setTurns((t) => [...t, { role: "ai", text: res.detail ?? "Lỗi khi gọi AI." }]);
    }
  };

  return (
    <div className="flex flex-col h-full">
      <div className="flex-1 overflow-auto p-3 space-y-3">
        {turns.map((turn, i) => (
          <div key={i} className={turn.role === "user" ? "text-right" : "text-left"}>
            <div className={`inline-block max-w-[90%] rounded-lg px-3 py-2 text-sm ${
              turn.role === "user" ? "bg-blue-600 text-white" : "bg-gray-100 text-gray-900"}`}>
              {turn.text}
            </div>
            {turn.visualizations?.map((v, j) => <VisualizationRenderer key={j} viz={v} />)}
          </div>
        ))}
        {busy && <div className="text-sm text-gray-400">AI đang trả lời…</div>}
      </div>
      <div className="flex items-center gap-2 border-t border-gray-200 p-2">
        <input
          value={input}
          onChange={(e) => setInput(e.target.value)}
          onKeyDown={(e) => e.key === "Enter" && send()}
          placeholder="Hỏi về doanh thu…"
          className="flex-1 border border-gray-300 rounded px-2 py-1.5 text-sm"
        />
        <button onClick={send} disabled={busy}
          className="px-3 py-1.5 text-sm bg-blue-600 text-white rounded disabled:opacity-40">Gửi</button>
      </div>
    </div>
  );
}
```

- [ ] **Step 2: Register a window `WinAiAssistant` hosting the panel**

Follow the existing window-registration pattern (mirror how `WinReports` is registered in the desktop/subsystem registry — search `WinReports` under `components/`). Add a `WinAiAssistant` entry that renders `<AiChatPanel />`. (Floating sidebar button on every screen is deferred to 1.3.)

- [ ] **Step 3: Production build**

Run: `npx next build`
Expected: Compiled successfully.

- [ ] **Step 4: Commit**

```bash
git add NextERP/components/ai/AiChatPanel.tsx NextERP/components/windows/
git commit -m "feat(ai): minimal chat panel + WinAiAssistant window"
```

---

## Task 11: Docs + verify

**Files:**
- Create: `docs/07-features/16-ai-operations-assistant.md` (new feature doc — describe the 1.1 slice + how it maps to the spec)
- Modify: `Rpom-backend/CHANGES.md` (short changelog entry)

- [ ] **Step 1: Write the feature doc** covering: endpoint `POST /api/ai/chat`, the agent loop, the `getSalesByPeriod`+`presentReport` tools, the visualization contract, and what is deferred to 1.2/1.3. Cite `file:line` for the key classes.

- [ ] **Step 2: Run the manual smoke test** from Task 5 Step 5 against a configured Azure deployment; record pass/fail in `docs/verify/`.

- [ ] **Step 3: Commit**

```bash
git add docs/07-features/16-ai-operations-assistant.md Rpom-backend/CHANGES.md docs/verify/
git commit -m "docs(ai): 1.1 spine feature doc + smoke verify"
```

---

## Self-Review

**Spec coverage (against the addendum design):**
- Decision A (Azure provider) → Tasks 3, 4, 7 (reuse verified REST shape, config codes). ✓
- Decision B (generative visualization, Cách 1) → Task 1 (contract), Task 4 (`presentReport` tool), Task 5 (dataRef resolution), Tasks 9-10 (FE render). ✓
- Sub-project #1 spine scope (Sales tool + chat + presentReport + FE) → Tasks 5-10; other tools + SSE + sidebar explicitly deferred to 1.2/1.3. ✓

**Placeholder scan:** No "TBD"/"handle edge cases" — every code step has full code. Two intentional human-verification points are explicit and justified: the marker-interface name check (Task 6 Step 2) and the window-registration pattern (Task 10 Step 2), because those depend on codebase conventions the implementer must mirror rather than guess.

**Type consistency:** `AiVisualization`/`AiSeries` (Task 1) used identically in `BuildVisualizations` (Task 5), `SendChatMessage.Response` (Task 6), and FE `ChatVisualization` (Task 8) — field names (`kind`, `chartType`, `xField`, `series{name,field}`, `data`) match across BE and FE. `AgentTurnResult` (Task 2) is what `AgentService.RunAsync` (Task 5) returns and the handler (Task 6) consumes. `AzureChatCompletionClient.ChatMessage`/`ChatTool` (Task 3) are what `AssistantTools` (Task 4) and `AgentService` (Task 5) reference.

**Open item to confirm during execution:** the exact `ICommand`/`ICommandHandler` marker interface names and `Result.Success` factory — mirror an existing command handler in the repo before writing Task 6 (the report handlers use `IQuery`/`Result.Success`; commands may differ slightly).
