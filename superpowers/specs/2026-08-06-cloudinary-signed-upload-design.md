# Cloudinary Signed Upload via Backend — Design Spec

**Date:** 2026-08-06
**Status:** Draft

---

## 1. Context

Currently, NextERP frontend uploads images to Cloudinary via **unsigned upload preset** (client-side direct call). This has security issues: anyone who discovers the cloud name + preset can abuse the Cloudinary account.

The goal is to move upload to a **signed server-side flow**: client sends file to backend, backend validates and forwards to Cloudinary with API key + secret.

### Entities that need image upload
- **Item** (`ImageUrl`, varchar 500) — dish/menu photo
- **CustomerDisplay** (`IdleMediaUrl`, varchar 500) — idle screen media when no QR is showing. Frontend supports both `<img>` and `<video>` tags.

---

## 2. Architecture

```
Frontend (NextERP)                    Backend (Rpom.Api)                 Cloudinary
        |                                     |                              |
        |  POST /api/erp/upload/media         |                              |
        |  Content-Type: multipart/form-data  |                              |
        |  Body: file (IFormFile)             |                              |
        | ---------------------------------> |                              |
        |                                     |  Signed upload               |
        |                                     |  (api_key + api_secret)      |
        |                                     | ---------------------------> |
        |                                     |                              |
        |                                     |  { secure_url, public_id }   |
        |                                     | <--------------------------- |
        |                                     |                              |
        |  { url, publicId }                  |                              |
        | <---------------------------------- |                              |
        |                                     |                              |
        |  Save URL to Item.ImageUrl or       |                              |
        |  CustomerDisplay.IdleMediaUrl       |                              |
```

### Key decisions
- **Generic endpoint**: single `/api/erp/upload/media` for all upload use cases (Item image, CustomerDisplay idle media). Entity-specific save happens in the existing update endpoints — upload is decoupled from entity mutation.
- **Server-side signed upload**: backend holds `Cloudinary:ApiKey` + `Cloudinary:ApiSecret`. Client never sees credentials.
- **No migration needed**: `ImageUrl` and `IdleMediaUrl` columns already exist.
- **Cloudinary SDK**: `CloudinaryDotNet` NuGet package for signed upload.

---

## 3. Backend Design

### 3.1 Endpoint

```
POST /api/erp/upload/media
Content-Type: multipart/form-data
Authorization: Bearer <jwt>
```

**Request**: `IFormFile file` (form field name: `file`)

**Response (200)**:
```json
{
  "url": "https://res.cloudinary.com/.../image/upload/v1234/abc.jpg",
  "publicId": "rpom/uploads/abc123",
  "width": 800,
  "height": 600,
  "bytes": 123456
}
```

**Error responses**:
- 400: Invalid file type, file too large, no file provided
- 401: Unauthorized
- 500: Cloudinary upload failed

### 3.2 File validation

| Category | Max size | Allowed MIME types |
|---|---|---|
| Image | 5 MB | image/jpeg, image/png, image/webp, image/gif |
| Video | 20 MB | video/mp4, video/webm |

Validation happens BEFORE forwarding to Cloudinary (fail fast, save bandwidth).

### 3.3 Cloudinary config

`appsettings.json` / environment variables:

```json
{
  "Cloudinary": {
    "CloudName": "dxxxxx",
    "ApiKey": "123456789",
    "ApiSecret": "your-api-secret"
  }
}
```

Production: set via Azure App Settings (User Secrets for dev).

### 3.4 CQRS structure

Following Rpom backend conventions:

```
src/Rpom.Application/
  Upload/
    UploadMedia/
      UploadMedia.cs          ← Command + Response + Handler + Validator

src/Rpom.Api/
  Endpoints/
    Erp/
      Upload/
        UploadMediaEndpoint.cs  ← POST /api/erp/upload/media
```

**Command**: `UploadMedia.Command(Stream FileStream, string FileName, string ContentType)`
**Response**: `UploadMedia.Response(string Url, string PublicId, int Width, int Height, long Bytes)`
**Validator**: check file extension + content type + size

### 3.5 Permission

Use existing `Permissions.MasterDataEdit` (or create `upload:media` if more granular control needed). Any staff who can edit Item or CustomerDisplay config should be able to upload.

### 3.6 Cloudinary folder structure

Upload to folder `rpom/uploads/` with auto-generated public ID. Keeps Cloudinary organized.

### 3.7 Dependency registration

```csharp
// Infrastructure/DI
services.AddSingleton<ICloudinary>(sp =>
{
    var config = sp.GetRequiredService<IOptions<CloudinarySettings>>().Value;
    var account = new Account(config.CloudName, config.ApiKey, config.ApiSecret);
    return new Cloudinary(account);
});
```

---

## 4. Frontend Design (NextERP)

### 4.1 `lib/upload/cloudinary.ts` → refactor

Replace direct Cloudinary API call with backend endpoint:

```typescript
// Before (unsigned, direct to Cloudinary)
const res = await fetch(`https://api.cloudinary.com/v1_1/${cloudName}/image/upload`, { ... });

// After (signed, via backend)
const form = new FormData();
form.append("file", file);
const res = await fetch("/api/erp/upload/media", { method: "POST", body: form });
```

Return type stays the same: `{ url, publicId, width, height, bytes }`.

### 4.2 `WinItem.tsx` — no changes needed

`handleFileUpload` already calls `uploadToCloudinary(file)` and sets `draft.imageUrl = result.url`. The refactor is transparent — only the transport changes.

### 4.3 `isCloudinaryConfigured()` — remove

No longer needed. Upload always goes through backend; if backend is down, the upload fails with a clear error. Remove the disabled state / "Cloudinary chưa cấu hình" warning.

### 4.4 `.env.local` changes

```
# Remove:
NEXT_PUBLIC_CLOUDINARY_CLOUD_NAME
NEXT_PUBLIC_CLOUDINARY_UPLOAD_PRESET
```

No frontend env vars needed for Cloudinary anymore — everything goes through backend.

---

## 5. Scope & Non-goals

### In scope
- Generic upload endpoint (`POST /api/erp/upload/media`)
- File validation (type, size)
- Signed Cloudinary upload from backend
- Frontend refactor to use backend endpoint
- Remove unsigned upload preset approach

### Non-goals (not in this phase)
- Image transformation / resize on upload (Cloudinary transformations can be added later)
- Upload history / audit log (existing entity update endpoints already log via AuditLog)
- Multiple file upload (single file per request — sufficient for Item image and idle media)
- Cloudinary delete API (orphan cleanup — future enhancement)

---

## 6. Risks

| Risk | Mitigation |
|---|---|
| Cloudinary API down | Upload fails gracefully; user can paste URL manually as before |
| Large video upload timeout | Set reasonable request timeout (60s); frontend shows progress |
| API secret leaked in appsettings committed to git | Use User Secrets for dev, Azure App Settings for prod. Add to .gitignore |
