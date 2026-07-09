# Discount Policy + Condition Admin — Design Spec (B)

> **Status:** ✅ Implemented — feature present in source code (verified 2026-07-03). Dated design record; source code is the current truth.

**Date:** 2026-06-07
**Status:** Approved (verbal) — implement directly, no separate plan.
**Scope:** Backend only. Admin CRUD to define discount policies + their conditions,
prerequisite for the cashier "apply discount policy" write flow. Evaluation/auto-apply
engine is downstream (cashier-write/system) and OUT of scope here — this only manages
the master data + flags.

Glossary §3.16; BR-09 (all discounts come from a policy, no ad-hoc cashier discount).
Pricing spec §4.1 (1-cấp resolution) consumes the resulting percent/amount downstream.

---

## 0. Model reality

- `DiscountPolicy`: Code unique (≤20), Name (≤150), Description? (≤500),
  DiscountType ∈ {TICKET_THRESHOLD, QUANTITY_ITEM} (DB check constraint), IsAutoApply,
  DaysOfWeek? (CSV "1".."7", ≤20; null = all days), IsActive. 1..N conditions.
- `DiscountPolicyCondition` (FK → policy, Cascade): field usage by parent DiscountType —
  - TICKET_THRESHOLD → `ThresholdAmount` set (>0); ItemId/QuantityThreshold null.
  - QUANTITY_ITEM → `ItemId` + `QuantityThreshold` set (>0); ThresholdAmount null.
  - `AreaId?` optional scope (FK Restrict). `ApplyType` ∈ {PERCENT, FIXED} (DB check),
    `DiscountValue` (PERCENT 0..100; FIXED VND ≥0), `DisplayOrder`.
- `Ticket.DiscountPolicyId` FK is **Restrict** → a policy referenced by any ticket cannot
  be hard-deleted.

Conditions are intrinsic children of a policy (a policy without conditions is meaningless)
→ managed **nested** in Create/Update (single editor form, replace-all on update), NOT a
separate endpoint. New error class `DiscountPolicyErrors`. Mutations bump
`VersionScopes.Pricing` (discount changes ticket money) + write `AuditLog`.

---

## 1. Endpoints (tag "DiscountPolicies")

| Method | Route | Perm | Use case |
|---|---|---|---|
| GET | `api/discount-policies?search=&isActive=&discountType=` | MasterDataView | ListDiscountPolicies → `IReadOnlyList<Response>` (incl. conditionCount) |
| GET | `api/discount-policies/{id:int}` | MasterDataView | GetDiscountPolicy → Response (incl. conditions[]) |
| POST | `api/discount-policies` | MasterDataManage | CreateDiscountPolicy (header + conditions) → Response (201) |
| PUT | `api/discount-policies/{id:int}` | MasterDataManage | UpdateDiscountPolicy (replace-all conditions) → Response |
| DELETE | `api/discount-policies/{id:int}` | MasterDataManage | DeleteDiscountPolicy → 204 (conditions cascade); 409 if referenced by a ticket |

## 2. Records

- `ConditionInput(decimal? ThresholdAmount, int? ItemId, decimal? QuantityThreshold,
  int? AreaId, string ApplyType, decimal DiscountValue, short DisplayOrder)`.
- Create/Update Command header: `Code, Name, Description?, DiscountType, IsAutoApply,
  DaysOfWeek?, IsActive, IReadOnlyList<ConditionInput> Conditions`.
- Detail `ConditionRef(int Id, decimal? ThresholdAmount, int? ItemId, string? ItemName,
  decimal? QuantityThreshold, int? AreaId, string? AreaName, string ApplyType,
  decimal DiscountValue, short DisplayOrder)`.
- List `Response(int Id, string Code, string Name, string? Description, string DiscountType,
  bool IsAutoApply, string? DaysOfWeek, bool IsActive, int ConditionCount, DateTime CreatedAt,
  DateTime UpdatedAt)`.

## 3. Validation

- Header: Code notempty ≤20; Name notempty ≤150; Description ≤200500? (≤500); DaysOfWeek ≤20;
  DiscountType ∈ {TICKET_THRESHOLD, QUANTITY_ITEM}; **Conditions ≥ 1**.
- Per condition (Validator): ApplyType ∈ {PERCENT, FIXED}; DiscountValue ≥0; PERCENT → ≤100;
  DisplayOrder ≥0.
- Discriminator (Validator, references parent DiscountType):
  - TICKET_THRESHOLD → ThresholdAmount >0, ItemId null, QuantityThreshold null.
  - QUANTITY_ITEM → ItemId not null, QuantityThreshold >0, ThresholdAmount null.
- **No duplicate trigger** (Validator, `DiscountConditionRules.HasDuplicateTriggers`):
  conditions must not repeat the same trigger key — TICKET_THRESHOLD key =
  (ThresholdAmount, AreaId); QUANTITY_ITEM key = (ItemId, QuantityThreshold, AreaId).
  Excludes ApplyType/DiscountValue/DisplayOrder so tiered rules and per-area scopes stay
  allowed. Two rows with the same trigger but different discount = ambiguous → 400.
- Existence (Handler): every condition ItemId exists → else `DiscountPolicyErrors.ItemNotFound`;
  every AreaId exists → else `DiscountPolicyErrors.AreaNotFound`.
- Code unique (check + DbUpdateException guard) → `DiscountPolicyErrors.CodeDuplicate`.
- Update/Get missing → `DiscountPolicyErrors.NotFound`.
- Delete referenced by a ticket → `DiscountPolicyErrors.InUse`.

## 4. Tests (Testcontainers)
- Create TICKET_THRESHOLD policy + conditions → Get returns them; conditionCount in list.
- Create QUANTITY_ITEM policy with item condition; unknown item → ItemNotFound.
- Discriminator mismatch (e.g. TICKET_THRESHOLD with ItemId) → 400 validation.
- Duplicate code → conflict. Update replaces conditions. Empty conditions → 400.
- Delete blocked when a ticket references the policy; allowed otherwise (conditions cascade).
- PRICING version bumped on mutation.

## 5. Out of scope
- Auto-apply / condition evaluation engine (cashier-write/system).
- Manager approval threshold (no config in domain).
- Tiered "highest matching wins" resolution (downstream pricing concern).
