# TODO — Pricing.md Verification Action Items

> Generated 2026-07-04 from `/Users/tuyetlangsa/CapstoneProject/docs/04-specs/Pricing.md` verification.
> Priority: `CRITICAL` (must fix), `WARNING` (should fix), `INFO` (consider).

---

## CRITICAL

### 1. Remove Discount endpoint mismatch

**Problem**: Spec §12.3 documents endpoint as `POST /api/cashier/tickets/{ticketId}/remove-discount` but the actual implementation is `DELETE /api/cashier/tickets/{ticketId}/discount`.

**Files**: 
- Spec: `docs/04-specs/Pricing.md` line 455
- Code: `Rpom.Api/Endpoints/Cashier/Tickets/RemoveDiscountEndpoint.cs` line 12

**Action**:
- [ ] Quyết định: sửa spec theo code (DELETE .../discount), hoặc sửa code theo spec (POST .../remove-discount).
- [ ] Nếu sửa spec: update §12.3 và bảng §15.1.
- [ ] Nếu sửa code: đổi route + method trong `RemoveDiscountEndpoint.cs`.

**Impact**: FE team gọi sai endpoint.

---

## WARNING

### 2. OverlapChecker.AreaOverlap guard khi cả 2 area list rỗng

**Problem**: Trong `OverlapChecker.cs:76-79`, nếu cả 2 variant đều `!AppliesToAllAreas` nhưng `AreaIds.Count == 0`, `AreaOverlap` trả về `false` — về mặt logic nên trả về `true` (cả 2 "no specific area" = overlapping). Tuy nhiên, validator save-time (§7.4) ngăn `AppliesToAllAreas=false + AreaIds rỗng` nên tình huống này không thể xảy ra.

**File**: `Rpom.Application/PriceVariants/Shared/OverlapChecker.cs` lines 70-89

**Action**:
- [ ] Có thể bỏ qua (no-op, không gây bug).
- [ ] Hoặc thêm guard `if (a.AreaIds.Count == 0 && b.AreaIds.Count == 0) return true;` để code defensive.

### 3. Midnight-crossing workaround không khả thi

**Problem**: Spec §4 gợi ý tạo variant `22:00-24:00` + `00:00-02:00`, nhưng `TimeOnly` trong .NET không hỗ trợ 24:00 (max 23:59:59.9999999). Workaround thực tế: variant 1 `22:00-23:59.9999999` + variant 2 `00:00-02:00`.

**File**: `docs/04-specs/Pricing.md` line 150

**Action**:
- [ ] Update spec: thay "22:00-24:00" bằng "22:00-23:59" hoặc nói rõ "dùng 23:59:59.999 làm end cho variant đầu".

### 4. PriceEntry Unique constraint chưa verify

**Problem**: Spec §2.4 claim UNIQUE `(PriceVariantId, ItemId)`, nhưng entity `PriceEntry.cs` không có data annotation hay fluent API config trong file được verify.

**Action**:
- [ ] Kiểm tra EF config (`Rpom.Infrastructure/Database/Configurations/PriceEntryConfiguration.cs` hoặc equivalent) confirm unique index tồn tại.

---

## INFO

### 5. Spec không đề cập DeletePriceVariant handler

**Problem**: Spec §15.1 liệt kê 5 handlers cho PriceVariant nhưng DeletePriceVariant chỉ có trong code, spec không mô tả behavior (cascade delete entries?).

**Action**:
- [ ] (Optional) Add handler description cho DeletePriceVariant vào spec §15.1 nếu cần documentation đầy đủ.

### 6. Spec không đề cập DeletePriceTable check HasVariants

**Problem**: `DeletePriceTable.cs` refuse nếu còn variant (`PriceTableErrors.HasVariants`). Behavior này hợp lý nhưng không doc trong spec.

**Action**:
- [ ] (Optional) Add ghi chú delete behavior vào spec.

### 7. PriceEntry.UpdatedAt có trong entity nhưng không trong spec table

**Problem**: Spec §2.4 table không liệt kê `UpdatedAt` cột cho PriceEntry, nhưng entity có.

**Action**:
- [ ] (Optional) Thêm `UpdatedAt` vào spec table §2.4 cho đồng bộ.

---

## Summary

| Priority | Count | Status |
|---|---|---|
| CRITICAL | 1 | Cần fix endpoint path mismatch |
| WARNING | 3 | Minor: edge case guard, doc precision, missing config check |
| INFO | 3 | Optional documentation gaps |
