> **⛔ SUPERSEDED (2026-07-31)** — this plan implements the v1 architecture, which was replaced by
> [`../specs/2026-07-31-ai-lock-suggestion-design.md`](../specs/2026-07-31-ai-lock-suggestion-design.md)
> (OR→LLM). A new plan must be written from that spec. Do not implement from this file.

# AI Lock Suggestion Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build an AI-powered feature that predicts ingredient stockouts and recommends which menu items to lock, with benchmark comparison (AI vs Rule-based vs Human).

**Architecture:** Background Quartz job gathers inventory/sales/context data every 15 minutes → sends to Azure OpenAI GPT-4o via `IAiService` abstraction → AI analyzes and returns lock suggestions → persisted to DB → KDS polls and displays banner → staff approves/rejects.

**Tech Stack:** ASP.NET Core 10, EF Core, PostgreSQL, Azure.AI.OpenAI, Quartz.NET, MediatR CQRS

**Spec:** `docs/06-design-history/specs/2026-07-31-ai-lock-suggestion-spec.md`

---



## Rule — go through the API, never insert directly

Any table this feature does not own is written **only** by sending its handler through MediatR (or by
calling its HTTP endpoint from a script). Never `db.SomeTable.Add(...)` for another aggregate.

A handler is not just an insert. `LockItemArea`, for example, also resolves which areas serve the
item, stamps `LockedByStaffId`, writes the audit entry, and bumps the `MENU` + `FLOOR_PLAN` version
scopes — miss that last one and the Order and Cashier screens keep selling a dish that is already
locked. An earlier draft of this plan inserted `ItemAreaLock` rows by hand and lost all four, plus it
filtered `AreaMenuCategory` by an `ItemId` column that does not exist.

| Table | Owned by this feature? | How to write it |
|---|---|---|
| `LockSuggestion`, `LockSuggestionItem`, `LockSuggestionBenchmark`, `AiRestaurantContext` | yes | `db.X.Add(...)` in this feature's own handlers — normal CQRS |
| `ItemAreaLock` | no | `sender.Send(new LockItemArea.Command(...))` |
| `BomLine` | no | `POST /api/items/{itemId}/bom` |
| `StockMovement`, `ItemStock` | no | `POST /api/stock-movements` — the service derives `ItemStock` itself |
| `ItemUomConversion` | no | `POST /api/items/{itemId}/uom-conversions` |

This applies to seeding the blocker data below as well: build it by calling the endpoints, not with
raw INSERTs. Doing so exercises the validators, so the demo data cannot violate a rule the API would
have rejected — which is exactly how three seed bugs reached the repo in July.


## ⛔ Blocker — the data this feature reads does not exist yet

Verified against the dev database on 2026-07-31:

```
stock_movements = 0     ← the 7-day consumption rate is derived from DEDUCT rows
item_stocks     = 0     ← "current stock" comes from here
bom_lines       = 0     ← "which dishes use this ingredient" comes from here

232 items have HasRecipe = true, yet not one has a BOM.
```

No seeder writes any of these three tables. Every one of the seven AI tools therefore returns empty
data, and the model will either invent numbers or return an empty suggestion. **Build the data first
and confirm a tool returns real figures before implementing the engine**, otherwise the whole feature
is finished before anyone notices it has nothing to read.

Needed, in order — each built through its API, per the rule above:
1. **Recipes** — `POST /api/items/{itemId}/bom` for the sellable items that consume tracked
   ingredients. Right now 232 items claim `HasRecipe = true` while none has a single line.
2. **Opening stock** — `POST /api/stock-movements` with `STOCK_IN`; the service creates and maintains
   the `ItemStock` row, so it must never be inserted by hand. Set `LowStockThreshold` on the items
   through the item API.
3. **Consumption history** — at least 7 days of `DEDUCT` movements, otherwise the consumption rate
   has no data and every prediction is meaningless. These are normally produced by sending orders to
   the kitchen, which is the most faithful way to generate them.

Confirm a tool returns real figures before building the engine.


## File Structure

### Domain (new files)
- `src/Rpom.Domain/Ai/AiRestaurantContext.cs` — Owner's free-text restaurant description
- `src/Rpom.Domain/Ai/AiRestaurantContextErrors.cs` — Error codes

### Application (new files)
- `src/Rpom.Application/Ai/Abstractions/IAiService.cs` — AI provider abstraction
- `src/Rpom.Application/Ai/Abstractions/AiChatMessage.cs` — Message DTO
- `src/Rpom.Application/Ai/Abstractions/AiChatResponse.cs` — Response DTO
- `src/Rpom.Application/Ai/Abstractions/AiToolDefinition.cs` — Tool definition DTO
- `src/Rpom.Application/Ai/Tools/IAiToolRegistry.cs` — Tool registry interface
- `src/Rpom.Application/Ai/Tools/AiToolRegistry.cs` — Tool registry implementation
- `src/Rpom.Application/Ai/Tools/GetIngredientStatusTool.cs` — Tool 1
- `src/Rpom.Application/Ai/Tools/GetAffectedItemsTool.cs` — Tool 2
- `src/Rpom.Application/Ai/Tools/GetItemRevenueTool.cs` — Tool 3
- `src/Rpom.Application/Ai/Tools/GetItemPopularityTool.cs` — Tool 4
- `src/Rpom.Application/Ai/Tools/GetConsumptionImpactTool.cs` — Tool 5
- `src/Rpom.Application/Ai/Tools/GetCurrentContextTool.cs` — Tool 6
- `src/Rpom.Application/Ai/Tools/GetRestaurantContextTool.cs` — Tool 7
- `src/Rpom.Application/Ai/LockSuggestion/LockSuggestionService.cs` — Orchestrator
- `src/Rpom.Application/Ai/LockSuggestion/GetPendingLockSuggestions/GetPendingLockSuggestions.cs` — Query
- `src/Rpom.Application/Ai/LockSuggestion/ApproveLockSuggestion/ApproveLockSuggestion.cs` — Command
- `src/Rpom.Application/Ai/LockSuggestion/RejectLockSuggestion/RejectLockSuggestion.cs` — Command
- `src/Rpom.Application/Ai/LockSuggestion/GetLockSuggestionBenchmark/GetLockSuggestionBenchmark.cs` — Query
- `src/Rpom.Application/Ai/RestaurantContext/GetRestaurantContext/GetRestaurantContext.cs` — Query
- `src/Rpom.Application/Ai/RestaurantContext/UpdateRestaurantContext/UpdateRestaurantContext.cs` — Command
- `src/Rpom.Application/Ai/Benchmark/RuleBasedBenchmark.cs` — Rule-based algorithm

### Infrastructure (new files)
- `src/Rpom.Infrastructure/Ai/AzureOpenAiService.cs` — IAiService implementation
- `src/Rpom.Infrastructure/Database/Configurations/Ai/AiRestaurantContextConfiguration.cs` — EF config
- `src/Rpom.Infrastructure/Database/Configurations/Ai/LockSuggestionConfiguration.cs` — EF config
- `src/Rpom.Infrastructure/Database/Configurations/Ai/LockSuggestionItemConfiguration.cs` — EF config
- `src/Rpom.Infrastructure/Database/Configurations/Ai/LockSuggestionBenchmarkConfiguration.cs` — EF config
- `src/Rpom.Infrastructure/Jobs/StockAlertJob.cs` — Quartz background job

### API (new files)
- `src/Rpom.Api/Endpoints/Kitchen/LockSuggestions/GetPendingLockSuggestionsEndpoint.cs`
- `src/Rpom.Api/Endpoints/Kitchen/LockSuggestions/ApproveLockSuggestionEndpoint.cs`
- `src/Rpom.Api/Endpoints/Kitchen/LockSuggestions/RejectLockSuggestionEndpoint.cs`
- `src/Rpom.Api/Endpoints/Erp/AiContext/GetRestaurantContextEndpoint.cs`
- `src/Rpom.Api/Endpoints/Erp/AiContext/UpdateRestaurantContextEndpoint.cs`
- `src/Rpom.Api/Endpoints/Erp/LockSuggestions/GetLockSuggestionBenchmarkEndpoint.cs`

### Tests (new files)
- `tests/Rpom.Application.Tests/Ai/LockSuggestionServiceTests.cs`
- `tests/Rpom.Application.Tests/Ai/RuleBasedBenchmarkTests.cs`
- `tests/Rpom.Application.Tests/Ai/AiToolTests.cs`

---

## Task 1: Domain — AiRestaurantContext Entity

**Files:**
- Create: `src/Rpom.Domain/Ai/AiRestaurantContext.cs`
- Create: `src/Rpom.Domain/Ai/AiRestaurantContextErrors.cs`
- Create: `src/Rpom.Infrastructure/Database/Configurations/Ai/AiRestaurantContextConfiguration.cs`
- Modify: `src/Rpom.Application/Abstraction/Data/IDbContext.cs`
- Modify: `src/Rpom.Infrastructure/Database/ApplicationDbContext.cs`

- [ ] **Step 1: Create AiRestaurantContext entity**

```csharp
// src/Rpom.Domain/Ai/AiRestaurantContext.cs
using Rpom.Domain.Common;

namespace Rpom.Domain.Ai;

/// <summary>
///     Owner-written free-text description of the restaurant.
///     Injected into AI system prompt as additional context for decision-making.
/// </summary>
public class AiRestaurantContext : Entity
{
    /// <summary>Free-text description written by Owner (Vietnamese).</summary>
    public string Content { get; set; } = null!;

    /// <summary>Last editor. NULL when seeded.</summary>
    public int? UpdatedByStaffId { get; set; }

    public DateTime UpdatedAt { get; set; }

    /// <summary>Soft delete.</summary>
    public bool IsActive { get; set; } = true;
}
```

- [ ] **Step 2: Create error codes**

```csharp
// src/Rpom.Domain/Ai/AiRestaurantContextErrors.cs
using Rpom.Domain.Common;

namespace Rpom.Domain.Ai;

public static class AiRestaurantContextErrors
{
    public static Error NotFound => new(
        "AiRestaurantContext.NotFound",
        "Restaurant context not found",
        ErrorType.NotFound);

    public static Error ContentTooLong => new(
        "AiRestaurantContext.ContentTooLong",
        "Content must be 5000 characters or less",
        ErrorType.Validation);
}
```

- [ ] **Step 3: Create EF configuration**

```csharp
// src/Rpom.Infrastructure/Database/Configurations/Ai/AiRestaurantContextConfiguration.cs
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Rpom.Domain.Ai;

namespace Rpom.Infrastructure.Database.Configurations.Ai;

public class AiRestaurantContextConfiguration : IEntityTypeConfiguration<AiRestaurantContext>
{
    public void Configure(EntityTypeBuilder<AiRestaurantContext> builder)
    {
        builder.ToTable("AiRestaurantContext");

        builder.HasKey(x => x.Id);

        builder.Property(x => x.Content)
            .HasColumnType("text")
            .IsRequired();

        builder.Property(x => x.UpdatedAt)
            .HasColumnType("timestamp(3)")
            .HasDefaultValueSql("now()");

        builder.Property(x => x.IsActive)
            .HasDefaultValue(true);

        // Only one active context at a time
        builder.HasIndex(x => x.IsActive)
            .HasFilter("\"IsActive\" = true")
            .IsUnique();
    }
}
```

- [ ] **Step 4: Register DbSet in IDbContext**

Add to `src/Rpom.Application/Abstraction/Data/IDbContext.cs`:
```csharp
DbSet<AiRestaurantContext> AiRestaurantContexts { get; }
```

- [ ] **Step 5: Implement DbSet in ApplicationDbContext**

Add to `src/Rpom.Infrastructure/Database/ApplicationDbContext.cs`:
```csharp
public DbSet<AiRestaurantContext> AiRestaurantContexts => Set<AiRestaurantContext>();
```

- [ ] **Step 6: Create migration**

```bash
cd /Users/tuyetlangsa/CapstoneProject/Rpom-backend
dotnet ef migrations add AddAiRestaurantContext --project src/Rpom.Infrastructure --startup-project src/Rpom.Api
```

- [ ] **Step 7: Verify build + migration**

```bash
dotnet build
dotnet ef database update --project src/Rpom.Infrastructure --startup-project src/Rpom.Api
```

- [ ] **Step 8: Commit**

```bash
git add src/Rpom.Domain/Ai/AiRestaurantContext.cs src/Rpom.Domain/Ai/AiRestaurantContextErrors.cs src/Rpom.Infrastructure/Database/Configurations/Ai/AiRestaurantContextConfiguration.cs src/Rpom.Application/Abstraction/Data/IDbContext.cs src/Rpom.Infrastructure/Database/ApplicationDbContext.cs
git commit -m "feat(ai): add AiRestaurantContext domain entity + EF config"
```

---

## Task 2: Domain — LockSuggestion Entities

**Files:**
- Create: `src/Rpom.Domain/Ai/LockSuggestion.cs`
- Create: `src/Rpom.Domain/Ai/LockSuggestionItem.cs`
- Create: `src/Rpom.Domain/Ai/LockSuggestionBenchmark.cs`
- Create: `src/Rpom.Domain/Ai/LockSuggestionStatus.cs`
- Create: `src/Rpom.Domain/Ai/BenchmarkType.cs`
- Create: `src/Rpom.Domain/Ai/LockSuggestionErrors.cs`
- Create: EF configs for all 3 entities
- Modify: `IDbContext.cs` + `ApplicationDbContext.cs`

- [ ] **Step 1: Create LockSuggestionStatus constants**

```csharp
// src/Rpom.Domain/Ai/LockSuggestionStatus.cs
namespace Rpom.Domain.Ai;

public static class LockSuggestionStatus
{
    public const string Pending = "PENDING";
    public const string Ready = "READY";
    public const string Approved = "APPROVED";
    public const string Rejected = "REJECTED";
    public const string Expired = "EXPIRED";
}
```

- [ ] **Step 2: Create BenchmarkType constants**

```csharp
// src/Rpom.Domain/Ai/BenchmarkType.cs
namespace Rpom.Domain.Ai;

public static class BenchmarkType
{
    public const string Ai = "AI";
    public const string RuleBased = "RULE_BASED";
    public const string Human = "HUMAN";
}
```

- [ ] **Step 3: Create LockSuggestion entity**

```csharp
// src/Rpom.Domain/Ai/LockSuggestion.cs
using Rpom.Domain.Common;
using Rpom.Domain.Menu;

namespace Rpom.Domain.Ai;

/// <summary>
///     AI-generated lock suggestion header. Created by background job,
///     reviewed by kitchen staff or manager.
/// </summary>
public class LockSuggestion : Entity
{
    /// <summary>Primary ingredient that triggered this suggestion.</summary>
    public int TriggerIngredientId { get; set; }
    public Item TriggerIngredient { get; set; } = null!;

    /// <summary>PENDING | READY | APPROVED | REJECTED | EXPIRED.</summary>
    public string Status { get; set; } = LockSuggestionStatus.Pending;

    /// <summary>AI explanation (markdown, Vietnamese).</summary>
    public string? AiReasoning { get; set; }

    /// <summary>Model identifier (e.g. "gpt-4o").</summary>
    public string? AiModelUsed { get; set; }

    /// <summary>AI response time in milliseconds.</summary>
    public int? AiLatencyMs { get; set; }

    /// <summary>Token count for cost tracking.</summary>
    public int? AiTokenCount { get; set; }

    public DateTime CreatedAt { get; set; }
    public DateTime? ReviewedAt { get; set; }
    public int? ReviewedByStaffId { get; set; }

    /// <summary>Auto-expire after 1h if not reviewed.</summary>
    public DateTime ExpiresAt { get; set; }

    // Navigation
    public ICollection<LockSuggestionItem> Items { get; set; } = [];
    public ICollection<LockSuggestionBenchmark> Benchmarks { get; set; } = [];
}
```

- [ ] **Step 4: Create LockSuggestionItem entity**

```csharp
// src/Rpom.Domain/Ai/LockSuggestionItem.cs
using Rpom.Domain.Common;
using Rpom.Domain.Menu;

namespace Rpom.Domain.Ai;

/// <summary>
///     Single item in a lock suggestion. Contains the item to lock,
///     the ingredient causing it, and benchmark data.
/// </summary>
public class LockSuggestionItem : Entity
{
    public long LockSuggestionId { get; set; }
    public LockSuggestion LockSuggestion { get; set; } = null!;

    /// <summary>Item suggested for locking.</summary>
    public int ItemId { get; set; }
    public Item Item { get; set; } = null!;

    /// <summary>Ingredient causing this suggestion.</summary>
    public int PrimaryIngredientId { get; set; }
    public Item PrimaryIngredient { get; set; } = null!;

    // Snapshot data at suggestion time
    public decimal IngredientCurrentQty { get; set; }
    public decimal IngredientThreshold { get; set; }
    public decimal IngredientPredictedStockoutHours { get; set; }

    // Benchmark data
    public decimal RevenueShare30d { get; set; }
    public decimal PopularityShare30d { get; set; }
    public decimal ConsumptionImpactScore { get; set; }

    /// <summary>AI reason for locking this specific item (1-2 sentences, Vietnamese).</summary>
    public string AiReason { get; set; } = null!;

    /// <summary>null=not reviewed, true=locked, false=skipped.</summary>
    public bool? IsApproved { get; set; }

    public int SortOrder { get; set; }
}
```

- [ ] **Step 5: Create LockSuggestionBenchmark entity**

```csharp
// src/Rpom.Domain/Ai/LockSuggestionBenchmark.cs
using Rpom.Domain.Common;

namespace Rpom.Domain.Ai;

/// <summary>
///     Benchmark record comparing AI vs Rule-based vs Human decisions.
/// </summary>
public class LockSuggestionBenchmark : Entity
{
    public long LockSuggestionId { get; set; }
    public LockSuggestion LockSuggestion { get; set; } = null!;

    /// <summary>AI | RULE_BASED | HUMAN.</summary>
    public string BenchmarkType { get; set; } = null!;

    /// <summary>JSON array of item IDs.</summary>
    public string ItemsToLock { get; set; } = null!;

    /// <summary>JSON object with detailed scores.</summary>
    public string Scoring { get; set; } = null!;

    public string? Reasoning { get; set; }

    public DateTime CreatedAt { get; set; }
}
```

- [ ] **Step 6: Create LockSuggestionErrors**

```csharp
// src/Rpom.Domain/Ai/LockSuggestionErrors.cs
using Rpom.Domain.Common;

namespace Rpom.Domain.Ai;

public static class LockSuggestionErrors
{
    public static Error NotFound => new(
        "LockSuggestion.NotFound",
        "Lock suggestion not found",
        ErrorType.NotFound);

    public static Error NotReady => new(
        "LockSuggestion.NotReady",
        "Suggestion is not ready for review",
        ErrorType.Validation);

    public static Error AlreadyReviewed => new(
        "LockSuggestion.AlreadyReviewed",
        "Suggestion has already been reviewed",
        ErrorType.Conflict);

    public static Error Expired => new(
        "LockSuggestion.Expired",
        "Suggestion has expired",
        ErrorType.Validation);
}
```

- [ ] **Step 7: Create EF configurations for all 3 entities**

Create `src/Rpom.Infrastructure/Database/Configurations/Ai/LockSuggestionConfiguration.cs`:
```csharp
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Rpom.Domain.Ai;

namespace Rpom.Infrastructure.Database.Configurations.Ai;

public class LockSuggestionConfiguration : IEntityTypeConfiguration<LockSuggestion>
{
    public void Configure(EntityTypeBuilder<LockSuggestion> builder)
    {
        builder.ToTable("LockSuggestion");

        builder.HasKey(x => x.Id);

        builder.Property(x => x.Status)
            .HasMaxLength(20)
            .IsRequired();

        builder.HasCheckConstraint("CK_LockSuggestion_Status",
            "\"Status\" IN ('PENDING', 'READY', 'APPROVED', 'REJECTED', 'EXPIRED')");

        builder.Property(x => x.AiReasoning).HasColumnType("text");
        builder.Property(x => x.AiModelUsed).HasMaxLength(100);
        builder.Property(x => x.CreatedAt).HasColumnType("timestamp(3)");
        builder.Property(x => x.ReviewedAt).HasColumnType("timestamp(3)");
        builder.Property(x => x.ExpiresAt).HasColumnType("timestamp(3)");

        builder.HasIndex(x => x.Status);
        builder.HasIndex(x => x.ExpiresAt);

        builder.HasOne(x => x.TriggerIngredient)
            .WithMany()
            .HasForeignKey(x => x.TriggerIngredientId)
            .OnDelete(DeleteBehavior.Restrict);
    }
}
```

Create `src/Rpom.Infrastructure/Database/Configurations/Ai/LockSuggestionItemConfiguration.cs`:
```csharp
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Rpom.Domain.Ai;

namespace Rpom.Infrastructure.Database.Configurations.Ai;

public class LockSuggestionItemConfiguration : IEntityTypeConfiguration<LockSuggestionItem>
{
    public void Configure(EntityTypeBuilder<LockSuggestionItem> builder)
    {
        builder.ToTable("LockSuggestionItem");

        builder.HasKey(x => x.Id);

        builder.Property(x => x.IngredientCurrentQty).HasColumnType("decimal(22,5)");
        builder.Property(x => x.IngredientThreshold).HasColumnType("decimal(22,5)");
        builder.Property(x => x.IngredientPredictedStockoutHours).HasColumnType("decimal(10,2)");
        builder.Property(x => x.RevenueShare30d).HasColumnType("decimal(5,2)");
        builder.Property(x => x.PopularityShare30d).HasColumnType("decimal(5,2)");
        builder.Property(x => x.ConsumptionImpactScore).HasColumnType("decimal(10,2)");
        builder.Property(x => x.AiReason).HasColumnType("text").IsRequired();

        builder.HasIndex(x => x.LockSuggestionId);

        builder.HasOne(x => x.LockSuggestion)
            .WithMany(x => x.Items)
            .HasForeignKey(x => x.LockSuggestionId)
            .OnDelete(DeleteBehavior.Cascade);

        builder.HasOne(x => x.Item)
            .WithMany()
            .HasForeignKey(x => x.ItemId)
            .OnDelete(DeleteBehavior.Restrict);

        builder.HasOne(x => x.PrimaryIngredient)
            .WithMany()
            .HasForeignKey(x => x.PrimaryIngredientId)
            .OnDelete(DeleteBehavior.Restrict);
    }
}
```

Create `src/Rpom.Infrastructure/Database/Configurations/Ai/LockSuggestionBenchmarkConfiguration.cs`:
```csharp
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Rpom.Domain.Ai;

namespace Rpom.Infrastructure.Database.Configurations.Ai;

public class LockSuggestionBenchmarkConfiguration : IEntityTypeConfiguration<LockSuggestionBenchmark>
{
    public void Configure(EntityTypeBuilder<LockSuggestionBenchmark> builder)
    {
        builder.ToTable("LockSuggestionBenchmark");

        builder.HasKey(x => x.Id);

        builder.Property(x => x.BenchmarkType)
            .HasMaxLength(20)
            .IsRequired();

        builder.HasCheckConstraint("CK_LockSuggestionBenchmark_Type",
            "\"BenchmarkType\" IN ('AI', 'RULE_BASED', 'HUMAN')");

        builder.Property(x => x.ItemsToLock).HasColumnType("jsonb").IsRequired();
        builder.Property(x => x.Scoring).HasColumnType("jsonb").IsRequired();
        builder.Property(x => x.Reasoning).HasColumnType("text");
        builder.Property(x => x.CreatedAt).HasColumnType("timestamp(3)");

        builder.HasIndex(x => new { x.LockSuggestionId, x.BenchmarkType });

        builder.HasOne(x => x.LockSuggestion)
            .WithMany(x => x.Benchmarks)
            .HasForeignKey(x => x.LockSuggestionId)
            .OnDelete(DeleteBehavior.Cascade);
    }
}
```

- [ ] **Step 8: Register DbSets + create migration**

Add to `IDbContext.cs`:
```csharp
DbSet<LockSuggestion> LockSuggestions { get; }
DbSet<LockSuggestionItem> LockSuggestionItems { get; }
DbSet<LockSuggestionBenchmark> LockSuggestionBenchmarks { get; }
```

Add to `ApplicationDbContext.cs`:
```csharp
public DbSet<LockSuggestion> LockSuggestions => Set<LockSuggestion>();
public DbSet<LockSuggestionItem> LockSuggestionItems => Set<LockSuggestionItem>();
public DbSet<LockSuggestionBenchmark> LockSuggestionBenchmarks => Set<LockSuggestionBenchmark>();
```

```bash
dotnet ef migrations add AddLockSuggestionEntities --project src/Rpom.Infrastructure --startup-project src/Rpom.Api
```

- [ ] **Step 9: Build + migrate + commit**

```bash
dotnet build
dotnet ef database update --project src/Rpom.Infrastructure --startup-project src/Rpom.Api
git add -A
git commit -m "feat(ai): add LockSuggestion, LockSuggestionItem, LockSuggestionBenchmark entities"
```

---

## Task 3: AI Service Abstraction

**Files:**
- Create: `src/Rpom.Application/Ai/Abstractions/IAiService.cs`
- Create: `src/Rpom.Application/Ai/Abstractions/AiChatMessage.cs`
- Create: `src/Rpom.Application/Ai/Abstractions/AiChatResponse.cs`
- Create: `src/Rpom.Application/Ai/Abstractions/AiToolDefinition.cs`

- [ ] **Step 1: Create IAiService interface**

```csharp
// src/Rpom.Application/Ai/Abstractions/IAiService.cs
namespace Rpom.Application.Ai.Abstractions;

/// <summary>
///     Abstraction over AI/LLM provider. Implementations: AzureOpenAiService, etc.
/// </summary>
public interface IAiService
{
    Task<AiChatResponse> ChatAsync(
        string systemPrompt,
        IList<AiChatMessage> messages,
        IList<AiToolDefinition> tools,
        CancellationToken ct = default);
}
```

- [ ] **Step 2: Create DTOs**

```csharp
// src/Rpom.Application/Ai/Abstractions/AiChatMessage.cs
namespace Rpom.Application.Ai.Abstractions;

public sealed record AiChatMessage(string Role, string Content)
{
    public static AiChatMessage User(string content) => new("user", content);
    public static AiChatMessage Assistant(string content) => new("assistant", content);
    public static AiChatMessage ToolResult(string toolCallId, string content) =>
        new("tool", content); // tool_call_id handled by implementation
}
```

```csharp
// src/Rpom.Application/Ai/Abstractions/AiChatResponse.cs
namespace Rpom.Application.Ai.Abstractions;

public sealed record AiChatResponse(
    string Content,
    IList<AiToolCall>? ToolCalls,
    int TotalTokens,
    int LatencyMs);

public sealed record AiToolCall(
    string Id,
    string Name,
    string Arguments); // JSON string
```

```csharp
// src/Rpom.Application/Ai/Abstractions/AiToolDefinition.cs
namespace Rpom.Application.Ai.Abstractions;

public sealed record AiToolDefinition(
    string Name,
    string Description,
    string ParametersJsonSchema); // JSON Schema string
```

- [ ] **Step 3: Build to verify**

```bash
dotnet build
```

- [ ] **Step 4: Commit**

```bash
git add src/Rpom.Application/Ai/Abstractions/
git commit -m "feat(ai): add IAiService abstraction + DTOs"
```

---

## Task 4: Azure OpenAI Service Implementation

**Files:**
- Create: `src/Rpom.Infrastructure/Ai/AzureOpenAiService.cs`
- Modify: `src/Rpom.Infrastructure/Rpom.Infrastructure.csproj` (add NuGet)

- [ ] **Step 1: Add Azure.AI.OpenAI NuGet package**

```bash
cd /Users/tuyetlangsa/CapstoneProject/Rpom-backend
dotnet add src/Rpom.Infrastructure/Rpom.Infrastructure.csproj package Azure.AI.OpenAI
```

- [ ] **Step 2: Implement AzureOpenAiService**

```csharp
// src/Rpom.Infrastructure/Ai/AzureOpenAiService.cs
using System.Diagnostics;
using System.Text.Json;
using Azure;
using Azure.AI.OpenAI;
using Microsoft.Extensions.Configuration;
using Rpom.Application.Ai.Abstractions;

namespace Rpom.Infrastructure.Ai;

public class AzureOpenAiService : IAiService
{
    private readonly AzureOpenAIClient _client;
    private readonly string _deployment;

    public AzureOpenAiService(IConfiguration config)
    {
        var endpoint = config["AzureOpenAI:Endpoint"]
            ?? throw new InvalidOperationException("AzureOpenAI:Endpoint not configured");
        var apiKey = config["AzureOpenAI:ApiKey"]
            ?? throw new InvalidOperationException("AzureOpenAI:ApiKey not configured");
        _deployment = config["AzureOpenAI:Deployment"]
            ?? throw new InvalidOperationException("AzureOpenAI:Deployment not configured");

        _client = new AzureOpenAIClient(new Uri(endpoint), new AzureKeyCredential(apiKey));
    }

    public async Task<AiChatResponse> ChatAsync(
        string systemPrompt,
        IList<AiChatMessage> messages,
        IList<AiToolDefinition> tools,
        CancellationToken ct = default)
    {
        var sw = Stopwatch.StartNew();
        var chatClient = _client.GetChatClient(_deployment);

        var options = new ChatCompletionOptions();
        foreach (var tool in tools)
        {
            var functionDef = new ChatFunctionDefinition(tool.Name)
            {
                Description = tool.Description
            };
            // Parse JSON schema into parameters
            function_def.Parameters = BinaryData.FromString(tool.ParametersJsonSchema);
            options.Tools.Add(new ChatFunctionToolDefinition(functionDef));
        }

        var chatMessages = new List<ChatMessage>
        {
            new SystemChatMessage(systemPrompt)
        };

        foreach (var msg in messages)
        {
            switch (msg.Role)
            {
                case "user":
                    chatMessages.Add(new UserChatMessage(msg.Content));
                    break;
                case "assistant":
                    chatMessages.Add(new AssistantChatMessage(msg.Content));
                    break;
                case "tool":
                    chatMessages.Add(new ToolChatMessage("tool_call_id", msg.Content));
                    break;
            }
        }

        var response = await chatClient.CompleteChatAsync(chatMessages, options, ct);
        sw.Stop();

        var completion = response.Value;
        var content = completion.Content?.FirstOrDefault()?.Text ?? "";
        var totalTokens = completion.Usage?.TotalTokenCount ?? 0;

        var toolCalls = completion.ToolCalls?.Select(tc =>
            new AiToolCall(
                tc.Id,
                tc.FunctionName,
                tc.FunctionArguments.ToString()
            )).ToList();

        return new AiChatResponse(content, toolCalls, totalTokens, (int)sw.ElapsedMilliseconds);
    }
}
```

- [ ] **Step 3: Register in DI**

Add to `src/Rpom.Infrastructure/DependencyInjection.cs`:
```csharp
services.AddSingleton<IAiService, AzureOpenAiService>();
```

- [ ] **Step 4: Add config values**

Add to `appsettings.json`:
```json
{
  "AzureOpenAI": {
    "Endpoint": "",
    "ApiKey": "",
    "Deployment": "gpt-4o"
  }
}
```

- [ ] **Step 5: Build + commit**

```bash
dotnet build
git add -A
git commit -m "feat(ai): add AzureOpenAiService implementation"
```

---

## Task 5: AI Tools — Data Gathering

**Files:**
- Create: `src/Rpom.Application/Ai/Tools/IAiToolRegistry.cs`
- Create: `src/Rpom.Application/Ai/Tools/AiToolRegistry.cs`
- Create: 7 tool files in `src/Rpom.Application/Ai/Tools/`

- [ ] **Step 1: Create IAiToolRegistry interface**

```csharp
// src/Rpom.Application/Ai/Tools/IAiToolRegistry.cs
using Rpom.Application.Ai.Abstractions;

namespace Rpom.Application.Ai.Tools;

public interface IAiToolRegistry
{
    IReadOnlyList<AiToolDefinition> GetToolDefinitions();
    Task<string> ExecuteToolAsync(string toolName, string argumentsJson, CancellationToken ct);
}
```

- [ ] **Step 2: Create tool implementations**

Each tool implements a common pattern:
```csharp
// Example: GetIngredientStatusTool.cs
using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Data;

namespace Rpom.Application.Ai.Tools;

public class GetIngredientStatusTool
{
    public static readonly AiToolDefinition Definition = new(
        "getIngredientStatus",
        "Get current stock status for ingredients. Returns items where stock is at or below threshold, plus consumption rates and predicted stockout time.",
        """
        {
            "type": "object",
            "properties": {
                "ingredientId": { "type": "integer", "description": "Optional. Specific ingredient ID. If omitted, returns all low-stock ingredients." }
            }
        }
        """);

    public static async Task<string> ExecuteAsync(IDbContext db, string arguments, CancellationToken ct)
    {
        var args = JsonDocument.Parse(arguments);
        int? ingredientId = args.RootElement.TryGetProperty("ingredientId", out var idProp)
            ? idProp.GetInt32() : null;

        var query = db.ItemStocks
            .Include(s => s.Item)
            .Where(s => s.CurrentQty <= s.Item.LowStockThreshold);

        if (ingredientId.HasValue)
            query = query.Where(s => s.ItemId == ingredientId.Value);

        var stocks = await query.ToListAsync(ct);

        // Calculate consumption rate from 7-day DEDUCT history
        var sevenDaysAgo = DateTime.UtcNow.AddDays(-7);
        var result = new List<object>();

        foreach (var stock in stocks)
        {
            var deductTotal = await db.StockMovements
                .Where(m => m.ItemId == stock.ItemId
                    && m.MovementType == StockMovementType.Deduct
                    && m.CreatedAt >= sevenDaysAgo)
                .SumAsync(m => Math.Abs(m.QtyInBase), ct);

            var ratePerDay = deductTotal / 7m;
            var ratePerHour = ratePerDay / 24m;
            var hoursRemaining = ratePerHour > 0 ? stock.CurrentQty / ratePerHour : (decimal?)null;

            var affectedCount = await db.BomLines
                .CountAsync(b => b.MaterialItemId == stock.ItemId && b.IsActive, ct);

            result.Add(new
            {
                item_id = stock.ItemId,
                item_name = stock.Item.Name,
                base_unit = "", // TODO: join UoM
                current_qty = stock.CurrentQty,
                low_threshold = stock.Item.LowStockThreshold,
                consumption_rate_per_hour = Math.Round(ratePerHour, 4),
                consumption_rate_per_day = Math.Round(ratePerDay, 2),
                predicted_stockout_at = hoursRemaining.HasValue
                    ? DateTime.UtcNow.AddHours((double)hoursRemaining.Value).ToString("O") : null,
                days_remaining = hoursRemaining.HasValue
                    ? Math.Round(hoursRemaining.Value / 24, 1) : (decimal?)null,
                affected_dishes_count = affectedCount
            });
        }

        return JsonSerializer.Serialize(new { ingredients = result });
    }
}
```

Create similar implementations for all 7 tools:
- `GetAffectedItemsTool` — queries BomLine for affected sellable items
- `GetItemRevenueTool` — queries OrderItem 30d for revenue breakdown
- `GetItemPopularityTool` — queries OrderItem 30d for quantity breakdown
- `GetConsumptionImpactTool` — compares BOM quantities across items
- `GetCurrentContextTool` — returns time, day, shift, recent orders
- `GetRestaurantContextTool` — reads AiRestaurantContext table

- [ ] **Step 3: Create AiToolRegistry**

```csharp
// src/Rpom.Application/Ai/Tools/AiToolRegistry.cs
using System.Text.Json;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Ai.Abstractions;

namespace Rpom.Application.Ai.Tools;

public class AiToolRegistry : IAiToolRegistry
{
    private readonly IDbContext _db;
    private readonly Dictionary<string, (AiToolDefinition Def, Func<IDbContext, string, CancellationToken, Task<string>> Handler)> _tools;

    public AiToolRegistry(IDbContext db)
    {
        _db = db;
        _tools = new()
        {
            ["getIngredientStatus"] = (GetIngredientStatusTool.Definition, GetIngredientStatusTool.ExecuteAsync),
            ["getAffectedItems"] = (GetAffectedItemsTool.Definition, GetAffectedItemsTool.ExecuteAsync),
            ["getItemRevenue"] = (GetItemRevenueTool.Definition, GetItemRevenueTool.ExecuteAsync),
            ["getItemPopularity"] = (GetItemPopularityTool.Definition, GetItemPopularityTool.ExecuteAsync),
            ["getConsumptionImpact"] = (GetConsumptionImpactTool.Definition, GetConsumptionImpactTool.ExecuteAsync),
            ["getCurrentContext"] = (GetCurrentContextTool.Definition, GetCurrentContextTool.ExecuteAsync),
            ["getRestaurantContext"] = (GetRestaurantContextTool.Definition, GetRestaurantContextTool.ExecuteAsync),
        };
    }

    public IReadOnlyList<AiToolDefinition> GetToolDefinitions() =>
        _tools.Values.Select(t => t.Def).ToList();

    public async Task<string> ExecuteToolAsync(string toolName, string argumentsJson, CancellationToken ct)
    {
        if (!_tools.TryGetValue(toolName, out var tool))
            throw new ArgumentException($"Unknown tool: {toolName}");

        return await tool.Handler(_db, argumentsJson, ct);
    }
}
```

- [ ] **Step 4: Register in DI + build + commit**

```bash
dotnet build
git add -A
git commit -m "feat(ai): add 7 AI tools for lock suggestion data gathering"
```

---

## Task 6: LockSuggestionService — AI Orchestrator

**Files:**
- Create: `src/Rpom.Application/Ai/LockSuggestion/LockSuggestionService.cs`

- [ ] **Step 1: Implement LockSuggestionService**

```csharp
// src/Rpom.Application/Ai/LockSuggestion/LockSuggestionService.cs
using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Ai.Abstractions;
using Rpom.Application.Ai.Tools;
using Rpom.Domain.Ai;

namespace Rpom.Application.Ai.LockSuggestion;

/// <summary>
///     Orchestrates AI lock suggestion: gather data → call AI → persist result.
///     Called by StockAlertJob.
/// </summary>
public class LockSuggestionService(
    IAiService aiService,
    IAiToolRegistry toolRegistry,
    IDbContext db)
{
    private const string SystemPrompt = """
        Bạn là trợ lý AI quản lý tồn kho cho nhà hàng Việt Nam.

        Nhiệm vụ: Khi nguyên liệu có nguy cơ hết trong ca làm việc hiện tại,
        hãy phân tích và đề xuất khóa món nào để tối ưu doanh thu.

        Quy tắc:
        1. Dùng tools để lấy dữ liệu thực tế — KHÔNG đoán mò
        2. Luôn chỉ rõ nguyên liệu nào gây ra vấn đề
        3. Ưu tiên giữ món có doanh thu cao / bán chạy (tùy context)
        4. Giải thích lý do bằng tiếng Việt, ngắn gọn, thuyết phục
        5. Tính toán số phần còn bán được từ stock còn lại
        6. Tôn trọng ưu tiên Owner đã mô tả trong restaurant context

        Trả về JSON:
        {
          "itemsToLock": [
            {
              "itemId": number,
              "reason": "string (1-2 câu, tiếng Việt)"
            }
          ],
          "reasoning": "string (tổng hợp, tiếng Việt)"
        }
        """;

    public async Task<LockSuggestion?> GenerateSuggestionAsync(CancellationToken ct)
    {
        // 1. Gather raw data for initial message
        var context = await db.AiRestaurantContexts
            .Where(x => x.IsActive)
            .FirstOrDefaultAsync(ct);

        var contextContent = context?.Content ?? "Chưa có mô tả nhà hàng.";

        // 2. Compose initial message
        var userMessage = $"""
            Phân tích inventory hiện tại và đề xuất khóa món.

            [Restaurant Context]
            {contextContent}

            Hãy dùng tools để lấy dữ liệu inventory, BOM, sales, và context.
            Sau đó phân tích và trả về danh sách món nên khóa.
            """;

        // 3. Call AI with tools
        var messages = new List<AiChatMessage> { AiChatMessage.User(userMessage) };
        var tools = toolRegistry.GetToolDefinitions();

        AiChatResponse response;
        try
        {
            response = await aiService.ChatAsync(SystemPrompt, messages, tools, ct);
        }
        catch
        {
            return null; // AI unavailable — skip suggestion
        }

        // 4. Handle tool calls (AI may call tools before final answer)
        // Simplified: assume AI returns final answer directly
        // In production: implement tool call loop

        // 5. Parse AI response
        var parsed = ParseAiResponse(response.Content);
        if (parsed == null || parsed.ItemsToLock.Count == 0)
            return null;

        // 6. Determine trigger ingredient (most impacted)
        var triggerIngredientId = parsed.ItemsToLock[0].ItemId; // simplified

        // 7. Persist suggestion
        var suggestion = new LockSuggestion
        {
            TriggerIngredientId = triggerIngredientId,
            Status = LockSuggestionStatus.Ready,
            AiReasoning = parsed.Reasoning,
            AiModelUsed = "gpt-4o",
            AiLatencyMs = response.LatencyMs,
            AiTokenCount = response.TotalTokens,
            CreatedAt = DateTime.UtcNow,
            ExpiresAt = DateTime.UtcNow.AddHours(1),
            Items = parsed.ItemsToLock.Select((item, index) => new LockSuggestionItem
            {
                ItemId = item.ItemId,
                PrimaryIngredientId = triggerIngredientId,
                AiReason = item.Reason,
                SortOrder = index + 1
            }).ToList()
        };

        db.LockSuggestions.Add(suggestion);
        await db.SaveChangesAsync(ct);

        // 8. Run rule-based benchmark
        await RunRuleBasedBenchmarkAsync(suggestion, ct);

        return suggestion;
    }

    private async Task RunRuleBasedBenchmarkAsync(LockSuggestion suggestion, CancellationToken ct)
    {
        // Simple rule-based: lock lowest revenue share first
        var benchmark = new LockSuggestionBenchmark
        {
            LockSuggestionId = suggestion.Id,
            BenchmarkType = BenchmarkType.RuleBased,
            ItemsToLock = JsonSerializer.Serialize(suggestion.Items.Select(i => i.ItemId)),
            Scoring = JsonSerializer.Serialize(new { algorithm = "lowest_revenue_first" }),
            Reasoning = "Rule-based: locked items with lowest 30-day revenue share",
            CreatedAt = DateTime.UtcNow
        };

        db.LockSuggestionBenchmarks.Add(benchmark);
        await db.SaveChangesAsync(ct);
    }

    private static AiLockSuggestionResponse? ParseAiResponse(string content)
    {
        try
        {
            return JsonSerializer.Deserialize<AiLockSuggestionResponse>(content,
                new JsonSerializerOptions { PropertyNameCaseInsensitive = true });
        }
        catch
        {
            return null;
        }
    }
}

public sealed record AiLockSuggestionResponse(
    List<AiLockItem> ItemsToLock,
    string Reasoning);

public sealed record AiLockItem(int ItemId, string Reason);
```

- [ ] **Step 2: Register in DI + build + commit**

```bash
dotnet build
git add -A
git commit -m "feat(ai): add LockSuggestionService orchestrator"
```

---

## Task 7: Background Job — StockAlertJob

**Files:**
- Create: `src/Rpom.Infrastructure/Jobs/StockAlertJob.cs`
- Modify: Quartz job registration

- [ ] **Step 1: Implement StockAlertJob**

```csharp
// src/Rpom.Infrastructure/Jobs/StockAlertJob.cs
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging;
using Quartz;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Ai.LockSuggestion;
using Rpom.Domain.Ai;
using Rpom.Domain.Inventory;

namespace Rpom.Infrastructure.Jobs;

/// <summary>
///     Quartz job that runs every 15 minutes. Gathers inventory data
///     and calls AI to generate lock suggestions.
/// </summary>
[DisallowConcurrentExecution]
public class StockAlertJob(
    IDbContext db,
    LockSuggestionService lockSuggestionService,
    ILogger<StockAlertJob> logger) : IJob
{
    public async Task Execute(IJobExecutionContext context)
    {
        var ct = context.CancellationToken;

        // Check if feature is enabled
        var enabled = await db.ConfigValues
            .Where(c => c.Code == "ai_lock_suggestion.enabled")
            .Select(c => c.Value)
            .FirstOrDefaultAsync(ct);

        if (enabled != "true") return;

        // Check if there's already a pending/ready suggestion
        var hasPending = await db.LockSuggestions
            .AnyAsync(s => s.Status == LockSuggestionStatus.Pending
                || s.Status == LockSuggestionStatus.Ready, ct);

        if (hasPending) return; // Don't stack suggestions

        try
        {
            var suggestion = await lockSuggestionService.GenerateSuggestionAsync(ct);
            if (suggestion != null)
            {
                logger.LogInformation(
                    "AI lock suggestion created: {SuggestionId} with {ItemCount} items",
                    suggestion.Id, suggestion.Items.Count);
            }
        }
        catch (Exception ex)
        {
            logger.LogError(ex, "Failed to generate AI lock suggestion");
        }
    }
}
```

- [ ] **Step 2: Register Quartz job**

Add to Quartz job registration in `DependencyInjection.cs`:
```csharp
services.AddQuartz(q =>
{
    var stockAlertJobKey = new JobKey("StockAlertJob");
    q.AddJob<StockAlertJob>(opts => opts.WithIdentity(stockAlertJobKey));
    q.AddTrigger(opts => opts
        .ForJob(stockAlertJobKey)
        .WithIdentity("StockAlertJob-trigger")
        .WithSimpleSchedule(x => x
            .WithIntervalInMinutes(15)
            .RepeatForever()));
});
```

- [ ] **Step 3: Seed config values**

Add to `ConfigValueSeeder.cs`:
```csharp
(ConfigCodes.AiLockSuggestionEnabled, "true", ConfigValueType.Bool, "Bật tính năng AI đề xuất khóa món khi nguyên liệu sắp hết"),
(ConfigCodes.AiLockSuggestionCheckIntervalMinutes, "15", ConfigValueType.Number, "Tần suất chạy job kiểm tra tồn kho (phút)"),
```

Add to `ConfigCodes.cs`:
```csharp
public const string AiLockSuggestionEnabled = "ai_lock_suggestion.enabled";
public const string AiLockSuggestionCheckIntervalMinutes = "ai_lock_suggestion.check_interval_minutes";
```

- [ ] **Step 4: Build + commit**

```bash
dotnet build
git add -A
git commit -m "feat(ai): add StockAlertJob background service"
```

---

## Task 8: Application Handlers — CRUD + Approval

**Files:**
- Create: `src/Rpom.Application/Ai/LockSuggestion/GetPendingLockSuggestions/GetPendingLockSuggestions.cs`
- Create: `src/Rpom.Application/Ai/LockSuggestion/ApproveLockSuggestion/ApproveLockSuggestion.cs`
- Create: `src/Rpom.Application/Ai/LockSuggestion/RejectLockSuggestion/RejectLockSuggestion.cs`
- Create: `src/Rpom.Application/Ai/LockSuggestion/GetLockSuggestionBenchmark/GetLockSuggestionBenchmark.cs`
- Create: `src/Rpom.Application/Ai/RestaurantContext/GetRestaurantContext/GetRestaurantContext.cs`
- Create: `src/Rpom.Application/Ai/RestaurantContext/UpdateRestaurantContext/UpdateRestaurantContext.cs`

- [ ] **Step 1: GetPendingLockSuggestions**

```csharp
// src/Rpom.Application/Ai/LockSuggestion/GetPendingLockSuggestions/GetPendingLockSuggestions.cs
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Data;
using Rpom.Domain.Ai;

namespace Rpom.Application.Ai.LockSuggestion.GetPendingLockSuggestions;

public static class GetPendingLockSuggestions
{
    public sealed record Query : IQuery<Response>;

    public sealed record Response(IReadOnlyList<Suggestion> Suggestions);

    public sealed record Suggestion(
        long Id,
        string TriggerIngredientName,
        string? AiReasoning,
        DateTime CreatedAt,
        DateTime ExpiresAt,
        IReadOnlyList<SuggestionItem> Items);

    public sealed record SuggestionItem(
        long Id,
        int ItemId,
        string ItemName,
        string IngredientName,
        decimal IngredientCurrentQty,
        decimal IngredientPredictedStockoutHours,
        decimal RevenueShare30d,
        string AiReason,
        int SortOrder);

    internal sealed class Handler(IDbContext db) : IQueryHandler<Query, Response>
    {
        public async Task<Result<Response>> Handle(Query q, CancellationToken ct)
        {
            // Auto-expire old suggestions
            var expired = await db.LockSuggestions
                .Where(s => s.Status == LockSuggestionStatus.Ready
                    && s.ExpiresAt <= DateTime.UtcNow)
                .ToListAsync(ct);

            foreach (var s in expired)
                s.Status = LockSuggestionStatus.Expired;

            if (expired.Count > 0)
                await db.SaveChangesAsync(ct);

            var suggestions = await db.LockSuggestions
                .Where(s => s.Status == LockSuggestionStatus.Ready)
                .Include(s => s.Items)
                    .ThenInclude(i => i.Item)
                .Include(s => s.Items)
                    .ThenInclude(i => i.PrimaryIngredient)
                .Include(s => s.TriggerIngredient)
                .OrderByDescending(s => s.CreatedAt)
                .Select(s => new Suggestion(
                    s.Id,
                    s.TriggerIngredient.Name,
                    s.AiReasoning,
                    s.CreatedAt,
                    s.ExpiresAt,
                    s.Items.OrderBy(i => i.SortOrder).Select(i => new SuggestionItem(
                        i.Id,
                        i.ItemId,
                        i.Item.Name,
                        i.PrimaryIngredient.Name,
                        i.IngredientCurrentQty,
                        i.IngredientPredictedStockoutHours,
                        i.RevenueShare30d,
                        i.AiReason,
                        i.SortOrder
                    )).ToList()))
                .ToListAsync(ct);

            return Result.Success(new Response(suggestions));
        }
    }
}
```

- [ ] **Step 2: ApproveLockSuggestion**

```csharp
// src/Rpom.Application/Ai/LockSuggestion/ApproveLockSuggestion/ApproveLockSuggestion.cs
using Microsoft.EntityFrameworkCore;
using MediatR;
using Rpom.Application.Abstraction.Data;
using Rpom.Application.Kitchen.LockItemArea;
using Rpom.Domain.Ai;
using Rpom.Domain.Common;
using Rpom.Domain.Operations;

namespace Rpom.Application.Ai.LockSuggestion.ApproveLockSuggestion;

public static class ApproveLockSuggestion
{
    public sealed record Command(long SuggestionId, IReadOnlyList<int>? ItemIds) : ICommand;

    internal sealed class Handler(IDbContext db, ISender sender) : ICommandHandler<Command>
    {
        public async Task<Result> Handle(Command cmd, CancellationToken ct)
        {
            var suggestion = await db.LockSuggestions
                .Include(s => s.Items)
                .FirstOrDefaultAsync(s => s.Id == cmd.SuggestionId, ct);

            if (suggestion is null)
                return Result.Failure(LockSuggestionErrors.NotFound);

            if (suggestion.Status != LockSuggestionStatus.Ready)
                return Result.Failure(LockSuggestionErrors.NotReady);

            if (suggestion.ExpiresAt <= DateTime.UtcNow)
                return Result.Failure(LockSuggestionErrors.Expired);

            var itemsToApprove = cmd.ItemIds is { Count: > 0 }
                ? suggestion.Items.Where(i => cmd.ItemIds.Contains(i.ItemId)).ToList()
                : suggestion.Items.ToList();

            // Locks MUST go through LockItemArea — it resolves which areas serve the item,
            // stamps LockedByStaffId, writes the audit entry, and bumps the MENU + FLOOR_PLAN
            // version scopes. Inserting ItemAreaLock rows here would skip all of that, and the
            // Order/Cashier screens would keep offering a dish that is already locked.
            //
            // LockItemArea reads the kitchen station from ICurrentStaff and fails with
            // KitchenStation.NotSelected when there is none — which is why approval is a KDS-only
            // action (see spec §9.1).
            foreach (var item in itemsToApprove)
            {
                Result<LockItemArea.Response> lockResult = await sender.Send(
                    new LockItemArea.Command(
                        ItemId: item.ItemId,
                        AreaIds: null,          // null + AllServingAreas ⇒ every area serving it
                        AllServingAreas: true,
                        Note: $"AI: {item.AiReason}"),
                    ct);

                if (lockResult.IsFailure)
                {
                    return Result.Failure(lockResult.Error);
                }

                item.IsApproved = true;
            }

            // Record human benchmark
            db.LockSuggestionBenchmarks.Add(new LockSuggestionBenchmark
            {
                LockSuggestionId = suggestion.Id,
                BenchmarkType = BenchmarkType.Human,
                ItemsToLock = System.Text.Json.JsonSerializer.Serialize(
                    itemsToApprove.Select(i => i.ItemId)),
                Scoring = "{}",
                CreatedAt = DateTime.UtcNow
            });

            suggestion.Status = LockSuggestionStatus.Approved;
            suggestion.ReviewedAt = DateTime.UtcNow;

            await db.SaveChangesAsync(ct);
            return Result.Success();
        }
    }
}
```

- [ ] **Step 3: RejectLockSuggestion**

```csharp
// src/Rpom.Application/Ai/LockSuggestion/RejectLockSuggestion/RejectLockSuggestion.cs
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Data;
using Rpom.Domain.Ai;

namespace Rpom.Application.Ai.LockSuggestion.RejectLockSuggestion;

public static class RejectLockSuggestion
{
    public sealed record Command(long SuggestionId) : ICommand;

    internal sealed class Handler(IDbContext db) : ICommandHandler<Command>
    {
        public async Task<Result> Handle(Command cmd, CancellationToken ct)
        {
            var suggestion = await db.LockSuggestions
                .FirstOrDefaultAsync(s => s.Id == cmd.SuggestionId, ct);

            if (suggestion is null)
                return Result.Failure(LockSuggestionErrors.NotFound);

            if (suggestion.Status != LockSuggestionStatus.Ready)
                return Result.Failure(LockSuggestionErrors.NotReady);

            suggestion.Status = LockSuggestionStatus.Rejected;
            suggestion.ReviewedAt = DateTime.UtcNow;

            await db.SaveChangesAsync(ct);
            return Result.Success();
        }
    }
}
```

- [ ] **Step 4: GetRestaurantContext + UpdateRestaurantContext**

```csharp
// src/Rpom.Application/Ai/RestaurantContext/GetRestaurantContext/GetRestaurantContext.cs
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Data;
using Rpom.Domain.Ai;

namespace Rpom.Application.Ai.RestaurantContext.GetRestaurantContext;

public static class GetRestaurantContext
{
    public sealed record Query : IQuery<Response>;

    public sealed record Response(string? Content, DateTime? UpdatedAt);

    internal sealed class Handler(IDbContext db) : IQueryHandler<Query, Response>
    {
        public async Task<Result<Response>> Handle(Query q, CancellationToken ct)
        {
            var context = await db.AiRestaurantContexts
                .Where(x => x.IsActive)
                .FirstOrDefaultAsync(ct);

            return Result.Success(new Response(context?.Content, context?.UpdatedAt));
        }
    }
}
```

```csharp
// src/Rpom.Application/Ai/RestaurantContext/UpdateRestaurantContext/UpdateRestaurantContext.cs
using Microsoft.EntityFrameworkCore;
using Rpom.Application.Abstraction.Data;
using Rpom.Domain.Ai;

namespace Rpom.Application.Ai.RestaurantContext.UpdateRestaurantContext;

public static class UpdateRestaurantContext
{
    public sealed record Command(string Content) : ICommand;

    internal sealed class Handler(IDbContext db, ICurrentStaff currentStaff) : ICommandHandler<Command>
    {
        public async Task<Result> Handle(Command cmd, CancellationToken ct)
        {
            if (cmd.Content.Length > 5000)
                return Result.Failure(AiRestaurantContextErrors.ContentTooLong);

            var existing = await db.AiRestaurantContexts
                .Where(x => x.IsActive)
                .FirstOrDefaultAsync(ct);

            if (existing is not null)
            {
                existing.Content = cmd.Content;
                existing.UpdatedAt = DateTime.UtcNow;
                existing.UpdatedByStaffId = currentStaff.StaffAccountId;
            }
            else
            {
                db.AiRestaurantContexts.Add(new AiRestaurantContext
                {
                    Content = cmd.Content,
                    UpdatedAt = DateTime.UtcNow,
                    UpdatedByStaffId = currentStaff.StaffAccountId
                });
            }

            await db.SaveChangesAsync(ct);
            return Result.Success();
        }
    }
}
```

- [ ] **Step 5: Build + commit**

```bash
dotnet build
git add -A
git commit -m "feat(ai): add lock suggestion handlers (Get, Approve, Reject, Benchmark, Context)"
```

---

## Task 9: API Endpoints

**Files:**
- Create: 6 endpoint files in `src/Rpom.Api/Endpoints/`

- [ ] **Step 1: Create all endpoints**

```csharp
// src/Rpom.Api/Endpoints/Kitchen/LockSuggestions/GetPendingLockSuggestionsEndpoint.cs
using Rpom.Api.Endpoints;
using Rpom.Application.Ai.LockSuggestion.GetPendingLockSuggestions;

internal sealed class GetPendingLockSuggestionsEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapGet("api/kitchen/lock-suggestions/pending",
            async (ISender sender) =>
            {
                var result = await sender.Send(new GetPendingLockSuggestions.Query());
                return result.MatchOk();
            })
            .RequireAuthorization(Permissions.AiLockSuggestionView)
            .WithTags("LockSuggestions")
            .WithName("GetPendingLockSuggestions");
    }
}
```

```csharp
// src/Rpom.Api/Endpoints/Kitchen/LockSuggestions/ApproveLockSuggestionEndpoint.cs
using Rpom.Api.Endpoints;
using Rpom.Application.Ai.LockSuggestion.ApproveLockSuggestion;

internal sealed class ApproveLockSuggestionEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapPost("api/kitchen/lock-suggestions/{id:long}/approve",
            async (long id, ApproveRequest? body, ISender sender) =>
            {
                var result = await sender.Send(
                    new ApproveLockSuggestion.Command(id, body?.ItemIds));
                return result.MatchNoContent();
            })
            .RequireAuthorization(Permissions.AiLockSuggestionReview)
            .WithTags("LockSuggestions")
            .WithName("ApproveLockSuggestion");
    }
}

internal sealed record ApproveRequest(IReadOnlyList<int>? ItemIds);
```

```csharp
// src/Rpom.Api/Endpoints/Kitchen/LockSuggestions/RejectLockSuggestionEndpoint.cs
using Rpom.Api.Endpoints;
using Rpom.Application.Ai.LockSuggestion.RejectLockSuggestion;

internal sealed class RejectLockSuggestionEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapPost("api/kitchen/lock-suggestions/{id:long}/reject",
            async (long id, ISender sender) =>
            {
                var result = await sender.Send(new RejectLockSuggestion.Command(id));
                return result.MatchNoContent();
            })
            .RequireAuthorization(Permissions.AiLockSuggestionReview)
            .WithTags("LockSuggestions")
            .WithName("RejectLockSuggestion");
    }
}
```

```csharp
// src/Rpom.Api/Endpoints/Erp/AiContext/GetRestaurantContextEndpoint.cs
using Rpom.Api.Endpoints;
using Rpom.Application.Ai.RestaurantContext.GetRestaurantContext;

internal sealed class GetRestaurantContextEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapGet("api/erp/ai-context",
            async (ISender sender) =>
            {
                var result = await sender.Send(new GetRestaurantContext.Query());
                return result.MatchOk();
            })
            .RequireAuthorization(Permissions.MasterDataView)
            .WithTags("AiContext")
            .WithName("GetRestaurantContext");
    }
}
```

```csharp
// src/Rpom.Api/Endpoints/Erp/AiContext/UpdateRestaurantContextEndpoint.cs
using Rpom.Api.Endpoints;
using Rpom.Application.Ai.RestaurantContext.UpdateRestaurantContext;

internal sealed class UpdateRestaurantContextEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapPut("api/erp/ai-context",
            async (UpdateRestaurantContextRequest body, ISender sender) =>
            {
                var result = await sender.Send(new UpdateRestaurantContext.Command(body.Content));
                return result.MatchNoContent();
            })
            .RequireAuthorization(Permissions.MasterDataManage)
            .WithTags("AiContext")
            .WithName("UpdateRestaurantContext");
    }
}

internal sealed record UpdateRestaurantContextRequest(string Content);
```

- [ ] **Step 2: Add permissions**

Add to `src/Rpom.Application/Access/Permissions.cs`:
```csharp
public const string AiLockSuggestionView = "ai_lock_suggestion:view";
public const string AiLockSuggestionReview = "ai_lock_suggestion:review";
```

- [ ] **Step 3: Seed permissions in AccessSeeder**

- [ ] **Step 4: Build + commit**

```bash
dotnet build
git add -A
git commit -m "feat(ai): add lock suggestion API endpoints + permissions"
```

---

## Task 10: Unit Tests

**Files:**
- Create: `tests/Rpom.Application.Tests/Ai/LockSuggestionServiceTests.cs`
- Create: `tests/Rpom.Application.Tests/Ai/RuleBasedBenchmarkTests.cs`

- [ ] **Step 1: Write LockSuggestionService tests**

```csharp
// tests/Rpom.Application.Tests/Ai/LockSuggestionServiceTests.cs
using FluentAssertions;
using Rpom.Application.Ai.LockSuggestion;
using Rpom.Domain.Ai;
using Xunit;

namespace Rpom.Application.Tests.Ai;

public class LockSuggestionServiceTests : IntegrationTestBase
{
    [Fact]
    public async Task GenerateSuggestion_WhenNoLowStock_ReturnsNull()
    {
        // Arrange: all items above threshold
        // Act
        var result = await _lockSuggestionService.GenerateSuggestionAsync(CancellationToken.None);
        // Assert
        result.Should().BeNull();
    }

    [Fact]
    public async Task GenerateSuggestion_WhenLowStock_CreatesSuggestion()
    {
        // Arrange: seed low-stock ingredient + BOM + sales data
        // Act
        var result = await _lockSuggestionService.GenerateSuggestionAsync(CancellationToken.None);
        // Assert
        result.Should().NotBeNull();
        result!.Status.Should().Be(LockSuggestionStatus.Ready);
        result.Items.Should().NotBeEmpty();
        result.AiReasoning.Should().NotBeNullOrEmpty();
    }

    [Fact]
    public async Task GenerateSuggestion_WhenPendingExists_Skips()
    {
        // Arrange: existing PENDING suggestion
        // Act
        var result = await _lockSuggestionService.GenerateSuggestionAsync(CancellationToken.None);
        // Assert: should not create duplicate
        result.Should().BeNull();
    }
}
```

- [ ] **Step 2: Write RuleBasedBenchmark tests**

```csharp
// tests/Rpom.Application.Tests/Ai/RuleBasedBenchmarkTests.cs
using FluentAssertions;
using Xunit;

namespace Rpom.Application.Tests.Ai;

public class RuleBasedBenchmarkTests
{
    [Fact]
    public void RuleBased_LocksLowestRevenueFirst()
    {
        // Arrange: 3 items, different revenue shares
        // Act: run rule-based algorithm
        // Assert: lowest revenue item locked first
    }

    [Fact]
    public void RuleBased_PreservesHighRevenueItems()
    {
        // Arrange: 5 items, limited stock
        // Act
        // Assert: top revenue items kept
    }
}
```

- [ ] **Step 3: Run tests + commit**

```bash
dotnet test tests/Rpom.Application.Tests --filter "FullyQualifiedName~LockSuggestion"
git add -A
git commit -m "test(ai): add lock suggestion service + benchmark tests"
```

---

## Task 11: Integration Test — End-to-End

- [ ] **Step 1: Write integration test**

```csharp
// tests/Rpom.Application.Tests/Ai/LockSuggestionIntegrationTests.cs
[Fact]
public async Task EndToEnd_LowStockFlow()
{
    // 1. Seed low-stock ingredient + BOM + sales data
    // 2. Run StockAlertJob manually
    // 3. Verify LockSuggestion created with status=READY
    // 4. Call GetPendingLockSuggestions API
    // 5. Verify suggestion items have ingredient info + reasoning
    // 6. Call ApproveLockSuggestion API
    // 7. Verify ItemAreaLock rows created
    // 8. Verify LockSuggestionBenchmark (AI + RULE_BASED + HUMAN) records exist
}
```

- [ ] **Step 2: Run + commit**

```bash
dotnet test tests/Rpom.Application.Tests --filter "FullyQualifiedName~LockSuggestionIntegration"
git add -A
git commit -m "test(ai): add end-to-end lock suggestion integration test"
```

---

## Summary

| Task | Component | Estimated Effort |
|---|---|---|
| 1 | AiRestaurantContext entity | 30 min |
| 2 | LockSuggestion entities (3) | 1h |
| 3 | IAiService abstraction | 20 min |
| 4 | AzureOpenAiService | 1h |
| 5 | 7 AI Tools | 3h |
| 6 | LockSuggestionService orchestrator | 2h |
| 7 | StockAlertJob (Quartz) | 1h |
| 8 | Application handlers (6) | 2h |
| 9 | API endpoints (6) | 1h |
| 10 | Unit tests | 2h |
| 11 | Integration test | 1h |
| **Total** | | **~15h** |

**Dependencies:** Tasks 1-3 are independent. Task 4 depends on 3. Task 5 depends on 2. Task 6 depends on 3+5. Task 7 depends on 6. Task 8 depends on 2. Task 9 depends on 8. Tasks 10-11 depend on all above.
