# Cloudinary Signed Upload via Backend — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace client-side unsigned Cloudinary upload with a secure server-side signed upload endpoint.

**Architecture:** Backend exposes `POST /api/erp/upload/media` (multipart) → validates file → signed upload to Cloudinary via `CloudinaryDotNet` SDK → returns `{ url, publicId }`. Frontend calls this endpoint instead of Cloudinary directly.

**Tech Stack:** CloudinaryDotNet (NuGet), ASP.NET Core minimal API, MediatR CQRS, NextERP axios client

---

## File Structure

### Backend (Rpom-backend)

| Action | File | Responsibility |
|---|---|---|
| Modify | `Directory.Packages.props` | Add CloudinaryDotNet version |
| Modify | `src/Rpom.Infrastructure/Rpom.Infrastructure.csproj` | Add PackageReference |
| Create | `src/Rpom.Infrastructure/Upload/CloudinarySettings.cs` | Config POCO (CloudName, ApiKey, ApiSecret) |
| Create | `src/Rpom.Infrastructure/Upload/CloudinaryMediaUploader.cs` | ICrypto impl using CloudinaryDotNet |
| Create | `src/Rpom.Application/Abstraction/Upload/IMediaUploader.cs` | Interface in Application layer |
| Create | `src/Rpom.Application/Upload/UploadMedia/UploadMedia.cs` | Command + Response + Validator + Handler |
| Create | `src/Rpom.Api/Endpoints/Erp/Upload/UploadMediaEndpoint.cs` | POST endpoint |
| Modify | `src/Rpom.Infrastructure/DependencyInjection.cs` | Register Cloudinary + IMediaUploader |
| Modify | `src/Rpom.Api/appsettings.json` | Add Cloudinary section (placeholder) |

### Frontend (NextERP)

| Action | File | Responsibility |
|---|---|---|
| Modify | `lib/upload/cloudinary.ts` | Refactor to call backend endpoint |
| Modify | `components/windows/WinItem.tsx` | Remove `isCloudinaryConfigured` guards |

---

## Task 1: Add CloudinaryDotNet NuGet package

**Files:**
- Modify: `Rpom-backend/Directory.Packages.props`
- Modify: `Rpom-backend/src/Rpom.Infrastructure/Rpom.Infrastructure.csproj`

- [ ] **Step 1: Add version to Directory.Packages.props**

Add inside the `<ItemGroup Label="Misc">` block:

```xml
<PackageVersion Include="CloudinaryDotNet" Version="1.27.5" />
```

- [ ] **Step 2: Add PackageReference to Infrastructure.csproj**

Add inside the existing `<ItemGroup>` that has other `<PackageReference>` entries:

```xml
<PackageReference Include="CloudinaryDotNet" />
```

- [ ] **Step 3: Verify restore**

Run: `dotnet restore Rpom-backend/src/Rpom.Infrastructure/Rpom.Infrastructure.csproj`
Expected: Restored successfully, no errors.

---

## Task 2: Create abstraction interface (Application layer)

**Files:**
- Create: `Rpom-backend/src/Rpom.Application/Abstraction/Upload/IMediaUploader.cs`

- [ ] **Step 1: Create IMediaUploader interface**

```csharp
namespace Rpom.Application.Abstraction.Upload;

public interface IMediaUploader
{
    /// <summary>
    ///     Upload a file to cloud storage and return the public URL + metadata.
    /// </summary>
    Task<MediaUploadResult> UploadAsync(
        Stream fileStream,
        string fileName,
        string contentType,
        CancellationToken ct = default);
}

public sealed record MediaUploadResult(
    string Url,
    string PublicId,
    int Width,
    int Height,
    long Bytes);
```

---

## Task 3: Create Cloudinary config + implementation (Infrastructure layer)

**Files:**
- Create: `Rpom-backend/src/Rpom.Infrastructure/Upload/CloudinarySettings.cs`
- Create: `Rpom-backend/src/Rpom.Infrastructure/Upload/CloudinaryMediaUploader.cs`

- [ ] **Step 1: Create CloudinarySettings POCO**

```csharp
namespace Rpom.Infrastructure.Upload;

public sealed class CloudinarySettings
{
    public const string SectionName = "Cloudinary";

    public string CloudName { get; set; } = string.Empty;
    public string ApiKey { get; set; } = string.Empty;
    public string ApiSecret { get; set; } = string.Empty;
}
```

- [ ] **Step 2: Create CloudinaryMediaUploader**

```csharp
using CloudinaryDotNet;
using CloudinaryDotNet.Actions;
using Microsoft.Extensions.Options;
using Rpom.Application.Abstraction.Upload;

namespace Rpom.Infrastructure.Upload;

internal sealed class CloudinaryMediaUploader : IMediaUploader
{
    private readonly Cloudinary _cloudinary;
    private readonly CloudinarySettings _settings;

    public CloudinaryMediaUploader(IOptions<CloudinarySettings> settings)
    {
        _settings = settings.Value;
        var account = new Account(_settings.CloudName, _settings.ApiKey, _settings.ApiSecret);
        _cloudinary = new Cloudinary(account);
        _cloudinary.Api.Secure = true;
    }

    public async Task<MediaUploadResult> UploadAsync(
        Stream fileStream,
        string fileName,
        string contentType,
        CancellationToken ct = default)
    {
        var isVideo = contentType.StartsWith("video/", StringComparison.OrdinalIgnoreCase);

        if (isVideo)
        {
            var uploadParams = new VideoUploadParams
            {
                File = new FileDescription(fileName, fileStream),
                Folder = "rpom/uploads",
                PublicId = Path.GetFileNameWithoutExtension(fileName) + "_" + Guid.NewGuid().ToString("N")[..8],
                Overwrite = false,
            };

            var result = await _cloudinary.UploadAsync(uploadParams, ct);

            if (result.Error is not null)
                throw new InvalidOperationException($"Cloudinary upload failed: {result.Error.Message}");

            return new MediaUploadResult(
                result.SecureUrl.ToString(),
                result.PublicId,
                (int)(result.Width),
                (int)(result.Height),
                result.Bytes);
        }
        else
        {
            var uploadParams = new ImageUploadParams
            {
                File = new FileDescription(fileName, fileStream),
                Folder = "rpom/uploads",
                PublicId = Path.GetFileNameWithoutExtension(fileName) + "_" + Guid.NewGuid().ToString("N")[..8],
                Overwrite = false,
            };

            var result = await _cloudinary.UploadAsync(uploadParams, ct);

            if (result.Error is not null)
                throw new InvalidOperationException($"Cloudinary upload failed: {result.Error.Message}");

            return new MediaUploadResult(
                result.SecureUrl.ToString(),
                result.PublicId,
                result.Width,
                result.Height,
                result.Bytes);
        }
    }
}
```

---

## Task 4: Create UploadMedia CQRS handler

**Files:**
- Create: `Rpom-backend/src/Rpom.Application/Upload/UploadMedia/UploadMedia.cs`

- [ ] **Step 1: Create Command + Response + Validator + Handler**

```csharp
using FluentValidation;
using Rpom.Application.Abstraction.Messaging;
using Rpom.Application.Abstraction.Upload;
using Rpom.Domain.Common;

namespace Rpom.Application.Upload.UploadMedia;

public static class UploadMedia
{
    public sealed record Command(
        Stream FileStream,
        string FileName,
        string ContentType) : ICommand<Response>;

    public sealed record Response(
        string Url,
        string PublicId,
        int Width,
        int Height,
        long Bytes);

    internal sealed class Validator : AbstractValidator<Command>
    {
        private static readonly HashSet<string> AllowedImageTypes = new(StringComparer.OrdinalIgnoreCase)
        {
            "image/jpeg", "image/png", "image/webp", "image/gif"
        };

        private static readonly HashSet<string> AllowedVideoTypes = new(StringComparer.OrdinalIgnoreCase)
        {
            "video/mp4", "video/webm"
        };

        public Validator()
        {
            RuleFor(c => c.FileName)
                .NotEmpty().WithMessage("Tên file không được trống.");

            RuleFor(c => c.ContentType)
                .NotEmpty()
                .Must(ct => AllowedImageTypes.Contains(ct) || AllowedVideoTypes.Contains(ct))
                .WithMessage("Chỉ cho phép ảnh (jpg, png, webp, gif) hoặc video (mp4, webm).");
        }
    }

    internal sealed class Handler(IMediaUploader uploader) : ICommandHandler<Command, Response>
    {
        public async Task<Result<Response>> Handle(Command command, CancellationToken ct)
        {
            var result = await uploader.UploadAsync(
                command.FileStream,
                command.FileName,
                command.ContentType,
                ct);

            return Result.Success(new Response(
                result.Url,
                result.PublicId,
                result.Width,
                result.Height,
                result.Bytes));
        }
    }
}
```


---

## Task 5: Create UploadMediaEndpoint

**Files:**
- Create: `Rpom-backend/src/Rpom.Api/Endpoints/Erp/Upload/UploadMediaEndpoint.cs`

- [ ] **Step 1: Create endpoint**

Follow the pattern from `UploadPrintTemplateEndpoint.cs` — `[FromForm]` + `IFormFile` + `DisableAntiforgery()`:

```csharp
using MediatR;
using Microsoft.AspNetCore.Mvc;
using Rpom.Api.Results;
using Rpom.Application.Access;
using Rpom.Application.Upload.UploadMedia;
using Rpom.Domain.Common;

namespace Rpom.Api.Endpoints.Erp.Upload;

internal sealed class UploadMediaEndpoint : IEndpoint
{
    public void MapEndpoint(IEndpointRouteBuilder app)
    {
        app.MapPost("api/erp/upload/media",
                async ([FromForm] IFormFile file, ISender sender, CancellationToken ct) =>
                {
                    if (file is null || file.Length == 0)
                        return Microsoft.AspNetCore.Http.Results.BadRequest(
                            ApiResult<object>.Failure("No file provided."));

                    // Validate size: 5MB for image, 20MB for video
                    var isVideo = file.ContentType.StartsWith("video/", StringComparison.OrdinalIgnoreCase);
                    var maxSize = isVideo ? 20L * 1024 * 1024 : 5L * 1024 * 1024;

                    if (file.Length > maxSize)
                        return Microsoft.AspNetCore.Http.Results.BadRequest(
                            ApiResult<object>.Failure(
                                isVideo ? "Video tối đa 20MB." : "Ảnh tối đa 5MB."));

                    using var ms = new MemoryStream();
                    await file.CopyToAsync(ms, ct);
                    ms.Position = 0;

                    Result<UploadMedia.Response> result = await sender.Send(
                        new UploadMedia.Command(ms, file.FileName, file.ContentType), ct);

                    return result.MatchOk();
                })
            .RequireAuthorization(Permissions.MasterDataManage)
            .DisableAntiforgery()
            .WithTags("Upload")
            .WithName("UploadMedia")
            .Produces<ApiResult<UploadMedia.Response>>(StatusCodes.Status200OK)
            .ProducesProblem(StatusCodes.Status400BadRequest)
            .WithSummary("Upload image or video to Cloudinary (signed, server-side).");
    }
}
```

---

## Task 6: Register Cloudinary in DI + add config

**Files:**
- Modify: `Rpom-backend/src/Rpom.Infrastructure/DependencyInjection.cs`
- Modify: `Rpom-backend/src/Rpom.Api/appsettings.json`

- [ ] **Step 1: Add Cloudinary section to appsettings.json**

Add after the `"SePay"` section:

```json
"Cloudinary": {
  "CloudName": "",
  "ApiKey": "",
  "ApiSecret": ""
}
```

- [ ] **Step 2: Register in DependencyInjection.cs**

In the `AddDatabase` method (or a new `AddCloudinary` private method chained in `AddInfrastructure`), add:

```csharp
// Cloudinary signed upload
services.Configure<Upload.CloudinarySettings>(
    configuration.GetSection(Upload.CloudinarySettings.SectionName));
services.AddScoped<Application.Abstraction.Upload.IMediaUploader, Upload.CloudinaryMediaUploader>();
```

Also add the using at the top:

```csharp
using Rpom.Infrastructure.Upload;
```

And chain `.AddCloudinary(configuration)` in `AddInfrastructure` if extracting to a private method, or inline the registrations in `AddDatabase`.

---

## Task 7: Refactor frontend `cloudinary.ts` to use backend

**Files:**
- Modify: `NextERP/lib/upload/cloudinary.ts`

- [ ] **Step 1: Replace file content**

Replace the entire file with:

```typescript
"use client";

export interface CloudinaryUploadResult {
  url: string;
  publicId: string;
  width: number;
  height: number;
  bytes: number;
}

const BASE_URL =
  process.env.NEXT_PUBLIC_RPOM_API_URL ?? "http://localhost:5080";

export async function uploadToCloudinary(file: File): Promise<CloudinaryUploadResult> {
  const form = new FormData();
  form.append("file", file);

  const token =
    typeof window !== "undefined"
      ? localStorage.getItem("rpom_access_token")
      : null;

  const res = await fetch(`${BASE_URL}/api/erp/upload/media`, {
    method: "POST",
    body: form,
    headers: token ? { Authorization: `Bearer ${token}` } : undefined,
  });

  if (!res.ok) {
    const text = await res.text().catch(() => "");
    throw new Error(`Upload thất bại (${res.status}): ${text || res.statusText}`);
  }

  const json = await res.json();
  // Backend returns { isSuccess: true, data: { url, publicId, ... } }
  const data = json.data ?? json;
  return {
    url: data.url,
    publicId: data.publicId,
    width: data.width,
    height: data.height,
    bytes: data.bytes,
  };
}
```

> **Note:** The token key `"rpom_access_token"` must match what `NextERP/lib/http/auth-storage.ts` uses. Check that file and use the same key/getter.

---

## Task 8: Remove `isCloudinaryConfigured` from WinItem.tsx

**Files:**
- Modify: `NextERP/components/windows/WinItem.tsx`

- [ ] **Step 1: Remove import of `isCloudinaryConfigured`**

Change line 34 from:
```typescript
import { uploadToCloudinary, isCloudinaryConfigured } from "@/lib/upload/cloudinary";
```
to:
```typescript
import { uploadToCloudinary } from "@/lib/upload/cloudinary";
```

- [ ] **Step 2: Remove disabled/guard logic in `renderImageTab`**

In the function `renderImageTab` (around line 193-273):

1. Remove `cursor: isCloudinaryConfigured() ? "pointer" : "not-allowed"` — change to `cursor: "pointer"`
2. Remove `opacity: isCloudinaryConfigured() ? 1 : 0.5` — change to `opacity: 1`
3. Remove `disabled={uploading || !isCloudinaryConfigured()}` — change to `disabled={uploading}`
4. Remove the entire `{!isCloudinaryConfigured() && (...)}` block (the "Cloudinary chưa cấu hình — chỉ paste URL được." warning, lines 268-272)

- [ ] **Step 3: Verify no other references to `isCloudinaryConfigured`**

Run: `grep -r "isCloudinaryConfigured" NextERP/`
Expected: No matches.

---

## Task 9: Verify end-to-end

- [ ] **Step 1: Build backend**

Run: `dotnet build Rpom-backend/src/Rpom.Api/Rpom.Api.csproj`
Expected: Build succeeded, 0 errors.

- [ ] **Step 2: Build frontend**

Run: `cd NextERP && npm run build`
Expected: Build succeeded, no TypeScript errors.

- [ ] **Step 3: Smoke test (manual)**

1. Set `Cloudinary:CloudName`, `Cloudinary:ApiKey`, `Cloudinary:ApiSecret` in `appsettings.Development.json` or User Secrets.
2. Start backend: `dotnet run --project Rpom-backend/src/Rpom.Api`
3. Start frontend: `cd NextERP && npm run dev`
4. Open NextERP → Item management → click "Chọn ảnh" → select an image file.
5. Verify: upload succeeds, image URL is set, image displays in the item form.

---

## Credential Config Reference

### Development (User Secrets — NEVER commit)

```bash
cd Rpom-backend/src/Rpom.Api
dotnet user-secrets set "Cloudinary:CloudName" "your-cloud-name"
dotnet user-secrets set "Cloudinary:ApiKey" "your-api-key"
dotnet user-secrets set "Cloudinary:ApiSecret" "your-api-secret"
```

### Production (Azure App Settings)

```
Cloudinary__CloudName = your-cloud-name
Cloudinary__ApiKey    = your-api-key
Cloudinary__ApiSecret = your-api-secret
```
