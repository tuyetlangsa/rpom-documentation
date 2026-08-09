# Restaurant Knowledge RAG — Design Spec

**Date:** 2026-08-04
**Status:** Approved design (brainstorm 2026-08-04)
**Feature code:** AI_RAG_RESTAURANT
**Part of:** AI Operations Assistant (sub-project #3, restaurant slice; system-docs RAG deferred)

Adds a retrieval-augmented knowledge base the AI assistant consults for **operational / process
questions** ("quy trình mở ca?", "xử lý khiếu nại khách thế nào?"). The knowledge is authored by
the restaurant itself through an ERP screen; nothing is bundled from repo docs (system-docs RAG is
explicitly deferred — see §7).

---

## 1. Scope

**IN:**
- A **Restaurant Knowledge** store the restaurant edits in NextERP (CRUD articles: title + content).
- **Auto-embed on save**: saving an article re-chunks + re-embeds it into `RagDocumentChunk` (Postgres/pgvector).
- **Azure OpenAI embeddings** (option B — reuse the existing Azure endpoint+key, new deployment for an embedding model).
- **`explainConcept` tool** added to the agent so the AI retrieves relevant knowledge and answers grounded, with a source reference.
- Restaurant-knowledge management window in NextERP + endpoints + permission.

**OUT (deferred / out of scope here):**
- System-docs RAG (indexing repo docs into the image) — deferred; decided later (file-in-image vs seed-DB).
- The other three `RagSourceType` values (GLOSSARY/BUSINESS_RULE/PROCESS_PLAYBOOK/AI_SPEC) — not populated by this slice; `explainConcept` filters to `RESTAURANT_KNOWLEDGE` only for now (but is written so adding system sources later is a filter change, not a rewrite).

---

## 2. Data model

Two layers, both in Postgres:

**2.1 Editable source — new entity `RestaurantKnowledge`** (what the restaurant sees/edits)
```
RestaurantKnowledge
  Id           long PK
  Title        string (e.g. "Quy trình mở ca sáng")
  Content      text   (full article, free text / simple markdown)
  IsActive     bool   (soft delete / disable without losing content)
  CreatedAt / UpdatedAt
```
This is the CRUD record shown in the management screen and edited whole. Reason for a separate table
(vs storing only chunks): the restaurant edits a whole article; chunks are a derived search artifact
and would look shredded if edited directly.

**2.2 Search artifact — reuse existing `RagDocumentChunk`** (what the AI searches)
- On save, the article's `Content` is split into chunks; each chunk row:
  - `SourceType = "RESTAURANT_KNOWLEDGE"` (new constant in `RagSourceType`)
  - `SourceRef = "<article Title>"` (so the AI can cite "Theo quy trình: <title>")
  - `ChunkText`, `ChunkOrder`, `Embedding vector(1536)`, `EmbeddingModel`, `IndexedAt`, `IsActive`
- To link chunks back to their article for re-embed/delete, `SourceRef` alone is fragile (title can
  change). Add `SourceId long?` to `RagDocumentChunk` (nullable — existing/other source types leave it
  null) = the owning `RestaurantKnowledge.Id`. Re-embed = delete chunks WHERE `SourceId = articleId`,
  then insert fresh.

**Migration:** new table `RestaurantKnowledge`; add nullable `SourceId` column to `RagDocumentChunk`.

---

## 3. Embedding (Azure, option B)

- New config code `azure_openai.embedding_deployment` (reuses existing `azure_openai.endpoint` + `azure_openai.api_key`). The restaurant/dev creates an **embedding deployment** (e.g. `text-embedding-3-small`) on the existing Azure resource and seeds this code (extend `scripts/azure-openai.local.sh`).
- New `AzureEmbeddingClient` (mirrors `AzureChatCompletionClient`'s hand-rolled REST shape):
  `POST {endpoint}/openai/deployments/{embeddingDeployment}/embeddings?api-version=2025-01-01-preview`, header `api-key`, body `{ "input": "<text>" }` → returns `data[0].embedding` (float[] → `Pgvector.Vector`).
- **Graceful degradation** (same pattern as chat): if the embedding deployment isn't configured, embedding is skipped — articles still save (as plain text, `Embedding = null`, not searchable yet) and `explainConcept` returns "chưa cấu hình tri thức". No crash.
- Embedding model name recorded in `EmbeddingModel` for future re-index-on-model-change.

---

## 4. Chunking

- Split `Content` by blank-line paragraphs; greedily pack paragraphs into chunks up to ~500 tokens
  (approx by chars, e.g. ~2000 chars) so each chunk is a coherent unit. Short articles → 1 chunk.
- Deterministic `ChunkOrder` = 0,1,2… in document order.
- Re-chunk fully on every save (delete + re-insert by `SourceId`) — simplest correct behaviour; article
  sizes are small.

---

## 5. Retrieval — `explainConcept` tool

Added to `AssistantTools.Defs` + a branch in `AgentService.DispatchToolAsync`:
```
explainConcept(query: string)   // required
```
- Description (Vietnamese) teaches the model: use for conceptual / process / "quy trình" / "cách xử lý"
  / "quy định" questions — NOT for numeric data (those stay on the data tools).
- Handler: embed `query` via `AzureEmbeddingClient` → pgvector cosine search:
  ```sql
  SELECT ... FROM rag_document_chunks
  WHERE is_active AND source_type = 'RESTAURANT_KNOWLEDGE' AND embedding IS NOT NULL
  ORDER BY embedding <=> :queryVec
  LIMIT 4
  ```
  (via EF + `Pgvector.EntityFrameworkCore` `.L2Distance`/`.CosineDistance`; HNSW cosine index exists).
- Apply a similarity threshold (cosine distance ≤ ~0.55 ⇔ similarity ≥ ~0.45; tune during eval). Below
  threshold → return empty so the model says it doesn't have that info instead of forcing a weak match.
- Returns to the model: array of `{ sourceRef, chunkText }`. The system prompt already instructs the
  model to ground answers and can cite `sourceRef`.

`explainConcept` participates in the normal multi-tool loop — the model can combine it with data tools
(e.g. "tồn bò sắp hết, theo quy trình xử lý sao?" → getStockLevel + explainConcept).

---

## 6. ERP screen + endpoints + permission

**Endpoints** (`Endpoints/Erp/Ai/` or `Endpoints/Erp/Knowledge/`), CQRS per use case:
- `GET  /api/ai/knowledge` — list (id, title, isActive, updatedAt)
- `GET  /api/ai/knowledge/{id}` — full article
- `POST /api/ai/knowledge` — create (→ save + embed)
- `PUT  /api/ai/knowledge/{id}` — update (→ re-chunk + re-embed)
- `DELETE /api/ai/knowledge/{id}` — delete (article + its chunks)

Each create/update/delete runs the embedding side-effect in the same handler (transaction). Re-embed is
delete-chunks-by-SourceId + insert.

**Permission:** new `Permissions.AiKnowledgeManage = "ai:knowledge_manage"` (Owner/Manager). `explainConcept`
stays under the chat's `ai:ask`.

**NextERP window `WinAiKnowledge`** (master-data style, follow existing window pattern):
- List of articles (title + updated time + active toggle) + "Thêm quy trình".
- Editor: Title input + Content textarea + Save/Delete. Saving calls the API; a small note tells the
  user "Nội dung sẽ được AI dùng để trả lời câu hỏi nghiệp vụ."
- Register in `subsystems.ts` (`showOnDesktop:true`, group "reports" or "system"), `WIN_REGISTRY`, and
  seed page `nexterp.ai_knowledge` in `AccessSeeder` + `Pages.cs` (so it appears for Owner — same path
  we just used for `nexterp.ai`).

---

## 7. Deferred: system-docs RAG

Indexing repo/system docs is postponed. Open decision when revisited: bundle curated markdown into the
backend image (`Rpom.Api/RagContent/`) vs seed content into DB via a seeder — because the repo `docs/`
folder is OUTSIDE the Docker build context and would not deploy. Not needed for this slice.

---

## 8. Build order (sub-projects of #3a)

| # | Slice | Scope |
|---|---|---|
| 3a-1 | Embedding + retrieval core | `AzureEmbeddingClient` + config code · `RagSourceType.RestaurantKnowledge` + `SourceId` migration · `explainConcept` tool (Defs + dispatch + pgvector query) |
| 3a-2 | Knowledge store + CRUD | `RestaurantKnowledge` entity + migration · chunk+embed-on-save service · 5 endpoints + permission |
| 3a-3 | ERP window | `WinAiKnowledge` + registration + page seed |

3a-1 makes the AI able to retrieve (testable by seeding a chunk directly); 3a-2 lets content be authored;
3a-3 gives the restaurant the screen. Each ends buildable + testable.

---

## 9. Risks / notes
- **Embedding deployment dependency:** nothing is searchable until an Azure embedding deployment exists
  and its config is seeded. Everything degrades gracefully until then (articles save; explainConcept
  says not-configured). Flag to the user: create the deployment on Azure portal.
- **Cost:** embeddings are cheap (~$0.02/1M tokens); re-embed on every save is fine at restaurant scale.
- **pgvector EF query:** confirm `Pgvector.EntityFrameworkCore` is referenced (the column + HNSW index
  already exist, so it almost certainly is) — verify during 3a-1.
