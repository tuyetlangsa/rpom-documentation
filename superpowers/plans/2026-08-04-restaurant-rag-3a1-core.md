# Restaurant RAG 3a-1 — Embedding + Retrieval Core — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:subagent-driven-development. Steps use `- [ ]`.

**Goal:** Give the AI agent a working `explainConcept` tool that embeds the user's question via Azure OpenAI embeddings and retrieves the most relevant restaurant-knowledge chunks from Postgres/pgvector — testable by seeding a chunk directly (authoring UI comes in 3a-2/3a-3).

**Architecture:** New `AzureEmbeddingClient` mirrors the proven `AzureChatCompletionClient` REST shape (reuse endpoint+key, new deployment config). `explainConcept` added to the agent tool set: embed query → pgvector cosine search filtered to `RESTAURANT_KNOWLEDGE` → return `{sourceRef, chunkText}` to the model. Graceful degradation when embeddings unconfigured. Adds a `SourceId` column to `RagDocumentChunk` for later article linkage.

**Tech Stack:** ASP.NET Core 10 · EF Core + Pgvector.EntityFrameworkCore (already referenced) · Azure OpenAI embeddings REST · MediatR · xUnit + Testcontainers (pgvector image already used in report tests).

**Reference (read first):**
- `src/Rpom.Infrastructure/Ai/Chat/AzureChatCompletionClient.cs` — REST shape, config reads, JSON opts. Mirror it.
- `src/Rpom.Infrastructure/Ai/Chat/AgentService.cs` — `DispatchToolAsync` (returns `(string Output,int NextRid)`), tool branches, `GetStr` helper.
- `src/Rpom.Infrastructure/Ai/Chat/AssistantTools.cs` — `Defs` list + `Tool(name,desc,json)` helper + `BuildSystemPrompt`.
- `src/Rpom.Domain/Ai/RagDocumentChunk.cs` (`Pgvector.Vector? Embedding`, `SourceType`, `SourceRef`, `ChunkText`, `IsActive`) + `src/Rpom.Domain/Ai/RagSourceType.cs`.
- `src/Rpom.Infrastructure/Database/Configurations/Ai/RagDocumentChunkConfiguration.cs` (HNSW cosine index on Embedding).
- `src/Rpom.Application/Configuration/ConfigCodes.cs:105-108` + `src/Rpom.Infrastructure/Database/Seeding/Essential/ConfigValueSeeder.cs:127-130` (azure rows, empty, ConfigGroup.AiLockSuggestion).
- `scripts/azure-openai.local.sh` (the `for pair in ...` loop that UPDATEs config rows).

---

## File Structure
- Modify `src/Rpom.Domain/Ai/RagSourceType.cs` — add `RestaurantKnowledge = "RESTAURANT_KNOWLEDGE"`.
- Modify `src/Rpom.Domain/Ai/RagDocumentChunk.cs` — add `public long? SourceId { get; set; }`.
- Modify `src/Rpom.Infrastructure/Database/Configurations/Ai/RagDocumentChunkConfiguration.cs` — map/index SourceId (optional index).
- Migration: add `SourceId` column (nullable).
- Modify `src/Rpom.Application/Configuration/ConfigCodes.cs` — add `AzureOpenAiEmbeddingDeployment = "azure_openai.embedding_deployment"`.
- Modify `src/Rpom.Infrastructure/Database/Seeding/Essential/ConfigValueSeeder.cs` — seed the new code (empty default "text-embedding-3-small").
- Modify `scripts/azure-openai.local.sh` — also load the embedding deployment value.
- Create `src/Rpom.Application/Abstraction/Ai/IEmbeddingService.cs` — `Task<float[]?> EmbedAsync(string text, CancellationToken ct)` (null when unconfigured).
- Create `src/Rpom.Infrastructure/Ai/Chat/AzureEmbeddingClient.cs` — implements `IEmbeddingService`.
- Modify `src/Rpom.Infrastructure/Ai/Chat/AssistantTools.cs` — add `explainConcept` def + a system-prompt line.
- Modify `src/Rpom.Infrastructure/Ai/Chat/AgentService.cs` — inject `IEmbeddingService`; add `explainConcept` dispatch branch (pgvector query).
- Modify `src/Rpom.Infrastructure/DependencyInjection.cs` — register `IEmbeddingService`→`AzureEmbeddingClient` (typed HttpClient).
- Test `tests/Rpom.Application.Tests/Ai/ExplainConceptRetrievalTests.cs` — seed a chunk with a known vector, query, assert retrieval + source-type filter (no live LLM/embedding — inject a fake `IEmbeddingService`).

---

## Task 1: Domain — source type + SourceId column

**Files:** `src/Rpom.Domain/Ai/RagSourceType.cs`, `src/Rpom.Domain/Ai/RagDocumentChunk.cs`, `src/Rpom.Infrastructure/Database/Configurations/Ai/RagDocumentChunkConfiguration.cs`

- [ ] **Step 1: Add source type constant**

In `RagSourceType.cs`, add after `AiSpec`:
```csharp
    public const string RestaurantKnowledge = "RESTAURANT_KNOWLEDGE";
```

- [ ] **Step 2: Add SourceId to the entity**

In `RagDocumentChunk.cs`, add near `SourceRef`:
```csharp
    /// <summary>FK-by-convention to the owning source record (e.g. RestaurantKnowledge.Id) so chunks
    /// can be re-embedded/deleted as a set. NULL for sources without a DB record (system docs).</summary>
    public long? SourceId { get; set; }
```

- [ ] **Step 3: Map + index SourceId**

In `RagDocumentChunkConfiguration.cs`, inside `Configure`, add:
```csharp
        builder.HasIndex(x => x.SourceId);
```
(SourceId is a plain nullable long — no extra `Property` config needed; EF maps it by default.)

- [ ] **Step 4: Build**

Run: `dotnet build src/Rpom.Infrastructure/Rpom.Infrastructure.csproj`
Expected: Build succeeded.

- [ ] **Step 5: Add migration**

Run: `dotnet ef migrations add AddRagChunkSourceId --project src/Rpom.Infrastructure --startup-project src/Rpom.Api`
Then open the generated migration and confirm it only does `AddColumn<long>(name: "source_id", ... nullable: true)` + a `CreateIndex`. No other schema change.

- [ ] **Step 6: Commit**
```bash
git add src/Rpom.Domain/Ai/RagSourceType.cs src/Rpom.Domain/Ai/RagDocumentChunk.cs src/Rpom.Infrastructure/Database/Configurations/Ai/RagDocumentChunkConfiguration.cs src/Rpom.Infrastructure/Database/Migrations/
git commit -m "feat(ai): RAG restaurant-knowledge source type + chunk SourceId"
```

---

## Task 2: Config — embedding deployment code + seed + script

**Files:** `src/Rpom.Application/Configuration/ConfigCodes.cs`, `src/Rpom.Infrastructure/Database/Seeding/Essential/ConfigValueSeeder.cs`, `scripts/azure-openai.local.sh`

- [ ] **Step 1: Add config code**

In `ConfigCodes.cs`, after `AzureOpenAiDeployment`:
```csharp
    public const string AzureOpenAiEmbeddingDeployment = "azure_openai.embedding_deployment";
```

- [ ] **Step 2: Seed an (empty-ish) row**

In `ConfigValueSeeder.cs`, after the `AzureOpenAiDeployment` seed tuple (line ~130), add to the same collection:
```csharp
            ,(ConfigCodes.AzureOpenAiEmbeddingDeployment, "text-embedding-3-small", ConfigValueType.Text, "Tên deployment embedding trên Azure OpenAI/Foundry — dùng cho RAG", ConfigGroup.AiLockSuggestion)
```
(Match the existing tuple style; ensure the comma placement keeps the collection valid — if the previous line ended without a trailing comma, add the comma before this new tuple as shown.)

- [ ] **Step 3: Extend the load script**

In `scripts/azure-openai.local.sh`, in the `for pair in ...` loop under `load)`, add a variable `AZ_EMBED_DEPLOYMENT` near the other `AZ_*` vars (top of file, with a sensible default like `text-embedding-3-small`) and append to the pair list:
```
"azure_openai.embedding_deployment|$AZ_EMBED_DEPLOYMENT"
```
Keep masking logic unchanged (embedding deployment is not secret). Preserve the file's existing structure; only add the one var + one pair entry.

- [ ] **Step 4: Build**

Run: `dotnet build src/Rpom.Api/Rpom.Api.csproj`
Expected: Build succeeded.

- [ ] **Step 5: Commit**
```bash
git add src/Rpom.Application/Configuration/ConfigCodes.cs src/Rpom.Infrastructure/Database/Seeding/Essential/ConfigValueSeeder.cs scripts/azure-openai.local.sh
git commit -m "feat(ai): azure embedding deployment config + seed + load script"
```

---

## Task 3: Embedding abstraction + Azure client

**Files:** `src/Rpom.Application/Abstraction/Ai/IEmbeddingService.cs`, `src/Rpom.Infrastructure/Ai/Chat/AzureEmbeddingClient.cs`

- [ ] **Step 1: Interface**
```csharp
namespace Rpom.Application.Abstraction.Ai;

/// <summary>Turns text into an embedding vector via the configured provider.
/// Returns null when embeddings are not configured (graceful degradation — same as chat).</summary>
public interface IEmbeddingService
{
    Task<float[]?> EmbedAsync(string text, CancellationToken ct);
}
```

- [ ] **Step 2: Azure client (mirror AzureChatCompletionClient)**
```csharp
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Serialization;
using Rpom.Application.Abstraction.Ai;
using Rpom.Application.Abstraction.Configuration;
using Rpom.Application.Configuration;

namespace Rpom.Infrastructure.Ai.Chat;

internal sealed class AzureEmbeddingClient(HttpClient http, IConfigValueService config) : IEmbeddingService
{
    private const string ApiVersion = "2025-01-01-preview";
    private static readonly JsonSerializerOptions Json = new()
    {
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
    };

    public async Task<float[]?> EmbedAsync(string text, CancellationToken ct)
    {
        string? endpoint = await config.GetAsync(ConfigCodes.AzureOpenAiEndpoint, ct);
        string? apiKey = await config.GetAsync(ConfigCodes.AzureOpenAiApiKey, ct);
        string? deployment = await config.GetAsync(ConfigCodes.AzureOpenAiEmbeddingDeployment, ct);
        if (string.IsNullOrWhiteSpace(endpoint) || string.IsNullOrWhiteSpace(apiKey) || string.IsNullOrWhiteSpace(deployment))
            return null;

        string url = $"{endpoint.TrimEnd('/')}/openai/deployments/{Uri.EscapeDataString(deployment)}/embeddings?api-version={ApiVersion}";
        using var req = new HttpRequestMessage(HttpMethod.Post, url)
        {
            Content = JsonContent.Create(new EmbedRequest { Input = text }, options: Json),
        };
        req.Headers.TryAddWithoutValidation("api-key", apiKey);
        using HttpResponseMessage resp = await http.SendAsync(req, ct);
        resp.EnsureSuccessStatusCode();
        EmbedResponse? body = await resp.Content.ReadFromJsonAsync<EmbedResponse>(Json, ct);
        return body?.Data?.FirstOrDefault()?.Embedding;
    }

    private sealed class EmbedRequest
    {
        [JsonPropertyName("input")] public string Input { get; set; } = "";
    }
    private sealed class EmbedResponse
    {
        [JsonPropertyName("data")] public List<EmbedItem>? Data { get; set; }
    }
    private sealed class EmbedItem
    {
        [JsonPropertyName("embedding")] public float[]? Embedding { get; set; }
    }
}
```

- [ ] **Step 3: Build**

Run: `dotnet build src/Rpom.Infrastructure/Rpom.Infrastructure.csproj`
Expected: Build succeeded.

- [ ] **Step 4: Commit**
```bash
git add src/Rpom.Application/Abstraction/Ai/IEmbeddingService.cs src/Rpom.Infrastructure/Ai/Chat/AzureEmbeddingClient.cs
git commit -m "feat(ai): Azure embedding client + IEmbeddingService"
```

---

## Task 4: explainConcept tool — def + system prompt + dispatch (pgvector query)

**Files:** `src/Rpom.Infrastructure/Ai/Chat/AssistantTools.cs`, `src/Rpom.Infrastructure/Ai/Chat/AgentService.cs`, test `tests/Rpom.Application.Tests/Ai/ExplainConceptRetrievalTests.cs`

- [ ] **Step 1: Tool def**

In `AssistantTools.cs` `Defs`, add before `presentReport`:
```csharp
        Tool("explainConcept",
            "Tra cứu TRI THỨC/QUY TRÌNH nghiệp vụ của nhà hàng (không phải số liệu). Dùng cho câu hỏi về 'quy trình', 'cách xử lý', 'quy định', 'hướng dẫn' — ví dụ 'quy trình mở ca', 'xử lý khiếu nại khách'. Trả về các đoạn tài liệu liên quan kèm nguồn để trả lời có căn cứ.",
            """{"type":"object","properties":{"query":{"type":"string"}},"required":["query"]}"""),
```

- [ ] **Step 2: System prompt line**

In `BuildSystemPrompt`, extend rule #2's tool list with:
`; câu hỏi về quy trình/nghiệp vụ/quy định → explainConcept`
And add a rule: "Với câu hỏi khái niệm/quy trình, gọi explainConcept và trả lời DỰA TRÊN đoạn trả về; nếu không có đoạn nào phù hợp, nói rõ chưa có thông tin trong tri thức nhà hàng (đừng bịa). Nêu nguồn (sourceRef) khi có."

- [ ] **Step 3: Write the failing retrieval test**

```csharp
using System.Text.Json;
using FluentAssertions;
using Microsoft.EntityFrameworkCore;
using Pgvector;
using Rpom.Domain.Ai;
// NOTE: this test drives AgentService's explainConcept path through a fake embedding service.
// It requires a pgvector Postgres (Testcontainers) — mirror ReportIntegrationTests' container setup.

namespace Rpom.Application.Tests.Ai;

public class ExplainConceptRetrievalTests
{
    // Uses the same Testcontainers pgvector fixture pattern as ReportIntegrationTests.
    // Seeds two RagDocumentChunk rows (one RESTAURANT_KNOWLEDGE, one other SourceType),
    // then calls the retrieval helper and asserts only the restaurant-knowledge one comes back.
}
```
Because wiring the full `AgentService` (needs Azure chat client) into a unit test is heavy, extract the retrieval query into a **static testable method** on `AgentService`:
```csharp
public static async Task<IReadOnlyList<(string SourceRef, string ChunkText)>> RetrieveKnowledgeAsync(
    IDbContext db, float[] queryVector, int topK, CancellationToken ct)
```
The test seeds chunks + calls `RetrieveKnowledgeAsync` with a query vector close to the restaurant chunk's vector and asserts the restaurant chunk is returned and the other-source chunk is excluded. Write the test to seed via a Testcontainers pgvector context exactly like `ReportIntegrationTests` (copy its `InitializeAsync`/`DisposeAsync` container bootstrap). Assert:
```
result.Should().ContainSingle(r => r.SourceRef == "Quy trình mở ca");
result.Should().NotContain(r => r.SourceRef == "Glossary X");
```

- [ ] **Step 4: Run test — verify it fails** (method not implemented yet)

Run: `dotnet test tests/Rpom.Application.Tests --filter "FullyQualifiedName~ExplainConceptRetrievalTests"`
Expected: FAIL (RetrieveKnowledgeAsync missing).

- [ ] **Step 5: Implement retrieval + dispatch in AgentService**

Add `IEmbeddingService embedding` to the `AgentService` primary constructor params. Add the static retrieval helper (pgvector cosine via Pgvector.EntityFrameworkCore `CosineDistance`):
```csharp
    public static async Task<IReadOnlyList<(string SourceRef, string ChunkText)>> RetrieveKnowledgeAsync(
        IDbContext db, float[] queryVector, int topK, CancellationToken ct)
    {
        var vec = new Pgvector.Vector(queryVector);
        var rows = await db.RagDocumentChunks
            .Where(c => c.IsActive
                && c.SourceType == RagSourceType.RestaurantKnowledge
                && c.Embedding != null)
            .OrderBy(c => c.Embedding!.CosineDistance(vec))
            .Take(topK)
            .Select(c => new { c.SourceRef, c.ChunkText })
            .ToListAsync(ct);
        return rows.Select(r => (r.SourceRef, r.ChunkText)).ToList();
    }
```
(`CosineDistance` is an extension from `Pgvector.EntityFrameworkCore`; add `using Pgvector.EntityFrameworkCore;`. If the method name differs in the referenced 0.3.0 package, use the actual extension — grep the package or docs; the HNSW index uses `vector_cosine_ops` so cosine distance is correct.)

Add the dispatch branch in `DispatchToolAsync` before `presentReport`:
```csharp
        if (name == "explainConcept")
        {
            string query = GetStr(args, "query") ?? "";
            float[]? qv = string.IsNullOrWhiteSpace(query) ? null : await embedding.EmbedAsync(query, ct);
            if (qv is null)
                return ("""{"matches":[],"note":"Tri thức nhà hàng chưa được cấu hình hoặc câu hỏi rỗng."}""", rid);
            var matches = await RetrieveKnowledgeAsync(db, qv, 4, ct);
            var payload = new { matches = matches.Select(m => new { source = m.SourceRef, content = m.ChunkText }) };
            return (JsonSerializer.Serialize(payload), rid);
        }
```
(No `resultId` needed — explainConcept feeds text back to the model, not a visualization dataRef. `rid` passes through unchanged.)

- [ ] **Step 6: Run test — verify it passes**

Run: `dotnet test tests/Rpom.Application.Tests --filter "FullyQualifiedName~ExplainConceptRetrievalTests"`
Expected: PASS.

- [ ] **Step 7: Run existing AI tests (no regression)**

Run: `dotnet test tests/Rpom.Application.Tests --filter "FullyQualifiedName~AgentVisualizationTests"`
Expected: PASS.

- [ ] **Step 8: Commit**
```bash
git add src/Rpom.Infrastructure/Ai/Chat/AssistantTools.cs src/Rpom.Infrastructure/Ai/Chat/AgentService.cs tests/Rpom.Application.Tests/Ai/ExplainConceptRetrievalTests.cs
git commit -m "feat(ai): explainConcept tool — embed query + pgvector retrieval"
```

---

## Task 5: DI registration

**Files:** `src/Rpom.Infrastructure/DependencyInjection.cs`

- [ ] **Step 1: Register embedding client**

Near the `AzureChatCompletionClient` / `IAgentService` registrations, add:
```csharp
services.AddHttpClient<Rpom.Application.Abstraction.Ai.IEmbeddingService, Ai.Chat.AzureEmbeddingClient>();
```
(Typed HttpClient binds the interface to the implementation. Confirm `AgentService`'s new `IEmbeddingService` param resolves — it's registered here.)

- [ ] **Step 2: Build whole solution**

Run: `dotnet build`
Expected: Build succeeded.

- [ ] **Step 3: Commit**
```bash
git add src/Rpom.Infrastructure/DependencyInjection.cs
git commit -m "feat(ai): register embedding service in DI"
```

---

## Self-Review

**Spec coverage (§3, §5, §8 3a-1):** AzureEmbeddingClient + config (Tasks 2,3) ✓; RestaurantKnowledge source type + SourceId (Task 1) ✓; explainConcept tool + pgvector retrieval + graceful degradation (Task 4) ✓; DI (Task 5) ✓. Authoring store/CRUD/window are 3a-2/3a-3, not here. ✓

**Placeholder scan:** all code steps have concrete code. The one flagged uncertainty (exact `CosineDistance` extension name in Pgvector.EntityFrameworkCore 0.3.0) is called out with a fallback instruction (grep the package), not left vague.

**Type consistency:** `IEmbeddingService.EmbedAsync → float[]?` used by both AzureEmbeddingClient (Task 3) and AgentService dispatch (Task 4). `RetrieveKnowledgeAsync(IDbContext, float[], int, ct)` signature identical in test (Task 4.3), implementation (4.5). `RagSourceType.RestaurantKnowledge` (Task 1) used in the query filter (Task 4). Config code `AzureOpenAiEmbeddingDeployment` (Task 2) read in AzureEmbeddingClient (Task 3).

**Runtime dependency:** searchable only after an Azure embedding deployment exists + `scripts/azure-openai.local.sh` re-run to seed the value. Degrades gracefully otherwise (Task 4 returns the not-configured note). Unit test uses a fake vector, so it does not need a live deployment.
