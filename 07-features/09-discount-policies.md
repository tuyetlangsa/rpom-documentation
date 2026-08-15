# Discount Policies

> **Feature ID:** F-09
> **Status:** Implemented
> **Last updated:** 2026-08-15
> **Source-code verified:** 2026-08-15

---

## 1. Overview

Discount Policies define automated or manual discount rules that apply to restaurant tickets. All discounts in RPOM originate from a policy -- there is no ad-hoc cashier discount at the line level (BR-09). The system supports two discount types (ticket-threshold and quantity-item), each with tiered conditions, optional day-of-week and area scoping, and both percent and fixed-amount discount values.

**Key architectural decisions:**

- **1-cap discount, no stacking** -- when both a line-level and a ticket-level discount apply to the same item, only the larger magnitude wins; the smaller is zeroed out. This prevents double-discounting.
- **FIXED-amount discounts are converted to percent** by `DiscountResolver` against the current subtotal before `PricingCalculator.ComputeLine` processes them -- the calculator works purely in percent space.
- **Discount evaluation is separated from discount resolution**: `DiscountEvaluator` finds the best-matching condition row; `DiscountResolver` wraps it, converts FIXED to percent, and produces the final percents for `PricingCalculator`.
- **Re-derive on every recompute**: `TicketRecomputeService` re-evaluates the attached policy's conditions on every recompute pass. If the ticket no longer qualifies (e.g., subtotal dropped below threshold after a cancel/refund), the discount is automatically removed (`DiscountPolicyId = null`). No re-selection of a different policy happens inside recompute -- only the attached policy is re-checked.
- **Auto-apply vs manual**: Policies with `IsAutoApply = true` are evaluated automatically during `SendOrder`; the best matching policy is selected and attached. Manual policies require the cashier to explicitly call `ApplyDiscountPolicy`.
- **Manual apply locks; remove unlocks**: when the cashier applies a policy by hand, `Ticket.IsDiscountManual` is set to `true` and `SendOrder` auto-apply is skipped for that ticket (the chosen policy is protected). Removing a discount sets the flag back to `false`, so a later `SendOrder` may auto-apply a qualifying policy again. Auto-apply never sets the flag. The cashier may manually apply any active policy, including `IsAutoApply = true` ones. See `docs/superpowers/specs/2026-07-05-discount-manual-override-design.md`.

---

## 2. Domain Model

### 2.1 DiscountType (`src/Rpom.Domain/Operations/DiscountType.cs`)

Two discriminator values that determine which condition fields are used:

| Constant | Value | Behavior |
|---|---|---|
| `TicketThreshold` | `TICKET_THRESHOLD` | Triggered by total ticket subtotal. Discount is applied at the ticket header level as `TicketDiscountPercent`. |
| `QuantityItem` | `QUANTITY_ITEM` | Triggered by quantity of a specific item. Discount is applied per-item as `LineDiscountPercent` on lines matching the item. |

### 2.2 DiscountApplyType (`src/Rpom.Domain/Operations/DiscountApplyType.cs`)

| Constant | Value | Meaning |
|---|---|---|
| `Percent` | `PERCENT` | `DiscountValue` is a 0-100 percentage |
| `Fixed` | `FIXED` | `DiscountValue` is a VND amount. Converted to percent by `DiscountResolver` before use. |

### 2.3 DiscountPolicy (`src/Rpom.Domain/Operations/DiscountPolicy.cs`)

The root aggregate. Properties:

| Field | Type | Constraints | Notes |
|---|---|---|---|
| `Id` | int | PK | |
| `Code` | string | Required, max 20, unique | Business identifier |
| `Name` | string | Required, max 150 | Display name |
| `Description` | string? | Max 500 | Optional notes |
| `DiscountType` | string | Required, max 30, check constraint `IN ('TICKET_THRESHOLD', 'QUANTITY_ITEM')` | Discriminator |
| `IsAutoApply` | bool | Default false | True = system auto-applies on SendOrder |
| `DaysOfWeek` | string? | Max 20 | CSV "1".."7" (1=Mon..7=Sun). Null = all days. |
| `IsActive` | bool | Default true | Soft toggle |
| `CreatedAt` | DateTime | Default `now()` | |
| `UpdatedAt` | DateTime | Default `now()` | |
| `Conditions` | `ICollection<DiscountPolicyCondition>` | 1..N | Cascade delete |

### 2.4 DiscountPolicyCondition (`src/Rpom.Domain/Operations/DiscountPolicyCondition.cs`)

Sub-detail entity with **nullable fields whose usage depends on the parent `DiscountType`**:

| Field | Type | Constraints | TICKET_THRESHOLD | QUANTITY_ITEM |
|---|---|---|---|---|
| `Id` | int | PK | | |
| `DiscountPolicyId` | int | FK, Cascade delete | | |
| `ThresholdAmount` | decimal(18,2)? | | **Set (>0)**: ticket subtotal must be >= this | **Null** |
| `ItemId` | int? | FK Restrict → Item | **Null** | **Set**: which item triggers the discount |
| `QuantityThreshold` | decimal(18,3)? | | **Null** | **Set (>0)**: must buy >= this many of ItemId |
| `AreaId` | int? | FK Restrict → Area | Optional scope | Optional scope |
| `ApplyType` | string | Required, max 10, check `IN ('PERCENT', 'FIXED')` | | |
| `DiscountValue` | decimal(18,2) | PERCENT: 0..100; FIXED: >=0 | | |
| `DisplayOrder` | short | Default 0 | | |
| `CreatedAt` | DateTime | | | |
| `UpdatedAt` | DateTime | | | |

Navigation properties: `DiscountPolicy`, `Item`, `Area`.

**EF Configuration** (`src/Rpom.Infrastructure/Database/Configurations/Operations/DiscountPolicyConfiguration.cs` and `DiscountPolicyConditionConfiguration.cs`):
- Unique index on `DiscountPolicy.Code` (line 27 of configuration)
- Cascade delete on `DiscountPolicyId` FK (line 32 of condition configuration)
- Restrict delete on `ItemId` and `AreaId` FKs (lines 37, 42)

### 2.5 Error Classes

**DiscountPolicyErrors** (`src/Rpom.Domain/Operations/DiscountPolicyErrors.cs`) -- admin CRUD errors:

| Error Code | Message | When |
|---|---|---|
| `DiscountPolicy.NotFound` | Khong tim thay Chinh sach giam gia. | Get/Update/Delete on unknown ID |
| `DiscountPolicy.CodeDuplicate` | Ma Chinh sach giam gia da ton tai. | Duplicate code on Create/Update |
| `DiscountPolicy.InUse` | Khong xoa duoc vi Chinh sach giam gia dang duoc Hoa don su dung. Hay ngung kich hoat thay vi xoa. | Delete when a Ticket references the policy |
| `DiscountPolicy.ItemNotFound` | Mot hoac nhieu Mat hang trong dieu kien khong ton tai. | Condition references non-existent Item |
| `DiscountPolicy.AreaNotFound` | Mot hoac nhieu Khu vuc trong dieu kien khong ton tai. | Condition references non-existent Area |

**DiscountErrors** (`src/Rpom.Domain/Sales/DiscountErrors.cs`) -- cashier application errors:

| Error Code | Message | When |
|---|---|---|
| `Discount.PolicyNotFound` | Discount policy not found or inactive. | ApplyDiscountPolicy with invalid/inactive policy |
| `Discount.NotApplicable` | No policy condition matches the current ticket. | ApplyDiscountPolicy when conditions don't match |
| `Discount.DaysOfWeekMismatch` | Policy is not active on today's day of week. | ApplyDiscountPolicy on wrong day |
| `Discount.AlreadyApplied` | Another discount policy is already applied. Remove it first. | ApplyDiscountPolicy when `DiscountPolicyId` is already set |

---

## 3. Validation Rules

### 3.1 Header Validation (FluentValidation)

Applied in `CreateDiscountPolicy.Validator` and `UpdateDiscountPolicy.Validator`:

| Rule | File:Line | Implementation |
|---|---|---|
| Code required, max 20 | `CreateDiscountPolicy.cs:42` | `RuleFor(x => x.Code).NotEmpty().MaximumLength(20)` |
| Name required, max 150 | `CreateDiscountPolicy.cs:43` | `RuleFor(x => x.Name).NotEmpty().MaximumLength(150)` |
| Description max 500 | `CreateDiscountPolicy.cs:44` | `RuleFor(x => x.Description).MaximumLength(500)` |
| DaysOfWeek max 20 | `CreateDiscountPolicy.cs:45` | `RuleFor(x => x.DaysOfWeek).MaximumLength(20)` |
| DiscountType must be valid | `CreateDiscountPolicy.cs:46-48` | `Must(t => t == "TICKET_THRESHOLD" \|\| t == "QUANTITY_ITEM")` |
| At least one condition | `CreateDiscountPolicy.cs:49` | `RuleFor(x => x.Conditions).NotEmpty()` |

### 3.2 Per-Condition Validation

| Rule | File:Line | Implementation |
|---|---|---|
| ApplyType must be PERCENT or FIXED | `CreateDiscountPolicy.cs:53-55` | Per-condition child rule |
| DiscountValue >= 0 | `CreateDiscountPolicy.cs:56` | |
| PERCENT discount <= 100 | `CreateDiscountPolicy.cs:57-59` | `.When(x => x.ApplyType == "PERCENT")` |
| DisplayOrder >= 0 | `CreateDiscountPolicy.cs:60` | |

### 3.3 Discriminator Validation

`DiscountConditionRules.DiscriminatorValid` (`src/Rpom.Application/DiscountPolicies/DiscountConditionRules.cs:50-58`) ensures condition fields match the policy `DiscountType`:

```
TICKET_THRESHOLD: thresholdAmount > 0  AND  itemId IS NULL  AND  quantityThreshold IS NULL
QUANTITY_ITEM:    itemId IS NOT NULL   AND  quantityThreshold > 0  AND  thresholdAmount IS NULL
```

Applied via `RuleForEach` `.Must((cmd, cond) => DiscountConditionRules.DiscriminatorValid(...))` at `CreateDiscountPolicy.cs:63-66`.

### 3.4 Duplicate Trigger Detection

`DiscountConditionRules.HasDuplicateTriggers` (`src/Rpom.Application/DiscountPolicies/DiscountConditionRules.cs:68-78`) prevents ambiguous conditions. The trigger key excludes `ApplyType`, `DiscountValue`, and `DisplayOrder`, so tiered rules (different thresholds/quantities) and per-area scopes are still allowed:

- **TICKET_THRESHOLD key**: `(ThresholdAmount, AreaId)`
- **QUANTITY_ITEM key**: `(ItemId, QuantityThreshold, AreaId)`

Two conditions with the same trigger but different discount values are ambiguous and rejected (400).

This is validated at `CreateDiscountPolicy.cs:68-73` using `.Must((cmd, conds) => !HasDuplicateTriggers(...))`.

### 3.5 Referential Integrity

`DiscountConditionRules.ValidateReferencesAsync` (`src/Rpom.Application/DiscountPolicies/DiscountConditionRules.cs:19-44`) checks that every referenced `ItemId` and `AreaId` exists in the database. Returns `DiscountPolicyErrors.ItemNotFound` or `DiscountPolicyErrors.AreaNotFound` on failure. Called at `CreateDiscountPolicy.cs:93-98`.

### 3.6 Code Uniqueness

Checked in two layers:
1. Explicit query (`CreateDiscountPolicy.cs:86-91`): `AnyAsync(p => p.Code.ToLower() == codeLower)`
2. `DbUpdateException` catch (`CreateDiscountPolicy.cs:137-141`): Fallback guard for concurrent race conditions. Both return `DiscountPolicyErrors.CodeDuplicate`.

---

## 4. Admin CRUD (ERP)

### 4.1 Endpoints

All tagged `"DiscountPolicies"`:

| Method | Route | Permission | Handler | Response |
|---|---|---|---|---|
| GET | `api/discount-policies?search=&isActive=&discountType=` | `MasterDataView` | `ListDiscountPolicies.Query` | 200 + array |
| GET | `api/discount-policies/{id:int}` | `MasterDataView` | `GetDiscountPolicy.Query` | 200 + detail object |
| POST | `api/discount-policies` | `MasterDataManage` | `CreateDiscountPolicy.Command` | 201 + Location header |
| PUT | `api/discount-policies/{id:int}` | `MasterDataManage` | `UpdateDiscountPolicy.Command` | 200 |
| DELETE | `api/discount-policies/{id:int}` | `MasterDataManage` | `DeleteDiscountPolicy.Command` | 204 (409 if referenced) |

**Endpoint files:**
- List: `src/Rpom.Api/Endpoints/Erp/DiscountPolicies/ListDiscountPoliciesEndpoint.cs`
- Get: `src/Rpom.Api/Endpoints/Erp/DiscountPolicies/GetDiscountPolicyEndpoint.cs`
- Create: `src/Rpom.Api/Endpoints/Erp/DiscountPolicies/CreateDiscountPolicyEndpoint.cs`
- Update: `src/Rpom.Api/Endpoints/Erp/DiscountPolicies/UpdateDiscountPolicyEndpoint.cs`
- Delete: `src/Rpom.Api/Endpoints/Erp/DiscountPolicies/DeleteDiscountPolicyEndpoint.cs`

### 4.7 Cashier Discount Endpoints

In addition to the admin CRUD endpoints above, three Cashier-facing endpoints are gated by the `ticket:apply_discount` permission (`Permissions.TicketApplyDiscount` = `"ticket:apply_discount"`, declared at `src/Rpom.Application/Access/Permissions.cs:81`). The permission is seeded in `AccessSeeder` and granted to the **Manager** and **Cashier** default roles. Order Staff does **not** hold this permission.

| Method | Route | Permission | Handler | Response |
|---|---|---|---|---|
| POST | `api/cashier/tickets/{id}/discount-policy` | `ticket:apply_discount` | `ApplyDiscountPolicy.Command` | 200 + amounts |
| DELETE | `api/cashier/tickets/{id}/discount` | `ticket:apply_discount` | `RemoveDiscount.Command` | 200 + amounts |
| GET | `api/cashier/tickets/discount-policies` | `ticket:apply_discount` | `ListDiscountPoliciesForCashier.Query` | 200 + array |

**Endpoint files:**
- Apply: `src/Rpom.Api/Endpoints/Cashier/Tickets/ApplyDiscountPolicyEndpoint.cs`
- Remove: `src/Rpom.Api/Endpoints/Cashier/Tickets/RemoveDiscountEndpoint.cs`
- List for Cashier: `src/Rpom.Api/Endpoints/Cashier/Tickets/ListDiscountPoliciesForCashierEndpoint.cs`

> **Note (commit `eb41c2b`, 2026-08-15)**: `ticket:viewdiscount_policy` (`Permissions.TicketDiscountPolicy`) was added to `Permissions.All` via reflection but its row was missing from `AccessSeeder`. This caused `BootstrapStaffSeeder` to throw on every clean-database startup. The fix added the missing seed row. The constant itself is currently unused by any endpoint -- `ticket:apply_discount` is the permission that actually gates the discount endpoints.

### 4.2 List (`ListDiscountPolicies`)

File: `src/Rpom.Application/DiscountPolicies/ListDiscountPolicies/ListDiscountPolicies.cs`

Supports optional filters:
- `Search` -- searches `Code` and `Name` (case-insensitive contains)
- `IsActive` -- filters by active/inactive
- `DiscountType` -- filters by type

Returns `IReadOnlyList<Response>` with `ConditionCount` (count of child conditions). Ordered by `Code` ascending.

### 4.3 Get (`GetDiscountPolicy`)

File: `src/Rpom.Application/DiscountPolicies/GetDiscountPolicy/GetDiscountPolicy.cs`

Returns full policy with conditions. Each condition includes `ItemName` and `AreaName` via EF navigation properties. Conditions are ordered by `DisplayOrder`. Returns `DiscountPolicyErrors.NotFound` if the ID does not exist.

### 4.4 Create (`CreateDiscountPolicy`)

File: `src/Rpom.Application/DiscountPolicies/CreateDiscountPolicy/CreateDiscountPolicy.cs`

Creates a policy with all conditions in a single unit of work. Flow:
1. Validate header + conditions (FluentValidation pipeline)
2. Check code uniqueness
3. Validate referential integrity for ItemId/AreaId
4. Build `DiscountPolicy` + `DiscountPolicyCondition` entities
5. Save (catch `DbUpdateException` for concurrent duplicate code)
6. Write AuditLog (`Action = "CREATE"`)
7. Bump `VersionScopes.Pricing`

Returns `Response(int Id, string Code, string Name, int ConditionCount)`.

### 4.5 Update (`UpdateDiscountPolicy`)

File: `src/Rpom.Application/DiscountPolicies/UpdateDiscountPolicy/UpdateDiscountPolicy.cs

Performs a **replace-all** of conditions: existing conditions are removed via `RemoveRange`, and new `DiscountPolicyCondition` entities are added. This is intentional -- the ERP editor treats conditions as an inline list, not a separate sub-resource. Flow:
1. Validate header + conditions
2. Find policy (or `NotFound`)
3. Check code uniqueness (excluding own ID)
4. Validate referential integrity
5. Load existing conditions, remove all
6. Add new conditions
7. Write AuditLog (`Action = "UPDATE"`)
8. Save + bump `VersionScopes.Pricing`

### 4.6 Delete (`DeleteDiscountPolicy`)

File: `src/Rpom.Application/DiscountPolicies/DeleteDiscountPolicy/DeleteDiscountPolicy.cs`

Hard-deletes the policy with cascade on conditions. Refuses with `DiscountPolicyErrors.InUse` (409) if any `Ticket` still references the policy via `DiscountPolicyId` (FK Restrict). The recommended practice is to deactivate rather than delete when the policy is in use. Flow:
1. Find policy
2. Check `Tickets.AnyAsync(t => t.DiscountPolicyId == request.Id)`
3. Remove policy (conditions cascade)
4. Write AuditLog (`Action = "DELETE"`)
5. Save + bump `VersionScopes.Pricing`

---

## 5. Discount Evaluation Engine

### 5.1 DiscountEvaluator (`src/Rpom.Application/DiscountPolicies/DiscountEvaluator.cs`)

A **pure, stateless** evaluator with no DB dependencies. Given ticket state and a policy's conditions, it finds the best-matching condition (highest `DiscountValue`), or returns `null` if nothing matches.

**Signature:**
```csharp
public static Result? Evaluate(
    string discountType,        // TICKET_THRESHOLD or QUANTITY_ITEM
    string? daysOfWeek,          // CSV "1..7" or null
    int today,                   // 1=Mon..7=Sun
    decimal ticketSubtotal,      // Current Ticket.Subtotal
    int ticketAreaId,            // Current Ticket.AreaId
    IReadOnlyList<ItemBucket> items,  // Non-cancelled OrderItem buckets
    IReadOnlyList<ConditionSpec> conditions) // Policy condition rows
```

**Evaluation sequence** (lines 44-89):
1. **Day-of-week gate**: If `DaysOfWeek` is set and does not contain `today`, return null immediately.
2. **Condition iteration**: For each condition, check:
   - Optional `AreaId` scope -- skip if set and does not match `ticketAreaId`.
   - **TICKET_THRESHOLD**: `ticketSubtotal >= ThresholdAmount`
   - **QUANTITY_ITEM**: Sum of `TotalQuantity` across buckets matching `ItemId` >= `QuantityThreshold`
3. **Best match selection**: Among matching conditions, pick the one with the highest `DiscountValue` (lines 81-84). This implements tiered discounting -- e.g., 5% at 500k threshold, 10% at 1M threshold; if both match, the 10% wins.
4. Returns `Result(ApplyType, DiscountValue, MatchedItemId)` or `null`.

**Input types:**
- `ItemBucket`: `(ItemId, TotalQuantity, TotalLineSubtotal)` -- aggregated from non-cancelled OrderItems grouped by ItemId
- `ConditionSpec`: `(ThresholdAmount?, ItemId?, QuantityThreshold?, AreaId?, ApplyType, DiscountValue)` -- a condition row shaped for the evaluator

**Key property**: The evaluator only determines **which condition wins and what raw discount value** it carries. It does NOT resolve PERCENT vs FIXED, does NOT convert amounts, and does NOT compute percents. That is the responsibility of `DiscountResolver`.

### 5.2 DiscountResolver (`src/Rpom.Application/Cashier/Pricing/DiscountResolver.cs`)

A **pure, stateless** resolver that wraps `DiscountEvaluator` and produces the effective discount percents for `PricingCalculator`. It is called from `TicketRecomputeService` during every recompute pass.

**Signature:**
```csharp
public static Result Resolve(
    PolicySpec policy,         // The attached policy shape
    int today,                 // Day of week
    decimal ticketSubtotal,    // Current subtotal
    int ticketAreaId,          // Area
    IReadOnlyList<ItemBucket> buckets) // Non-cancelled line buckets
```

**Resolution sequence** (lines 33-67):
1. Call `DiscountEvaluator.Evaluate(...)` with the policy's conditions.
2. If no match, return `Result.None` (`Applies = false`).
3. **FIXED to percent conversion** (lines 42-57):
   - If `ApplyType == PERCENT`: use `DiscountValue` directly.
   - If `ApplyType == FIXED` and `DiscountType == TICKET_THRESHOLD`: `percent = DiscountValue / ticketSubtotal * 100`
   - If `ApplyType == FIXED` and `DiscountType == QUANTITY_ITEM`: `percent = DiscountValue / itemSubtotal * 100` where `itemSubtotal` is the sum of `TotalLineSubtotal` for the matched ItemId.
4. **Cap at 100%** (lines 59-61): If the derived percent exceeds 100, clamp to 100.
5. **Route to ticket or line** (lines 64-67):
   - `TICKET_THRESHOLD`: percent goes to `TicketDiscountPercent`. `MatchedItemId = null`.
   - `QUANTITY_ITEM`: percent goes to `LineDiscountPercent`. `MatchedItemId` is set.

**Result type:**
```csharp
sealed record Result(bool Applies, decimal TicketDiscountPercent, decimal LineDiscountPercent, int? MatchedItemId)
{
    public static readonly Result None = new(false, 0m, 0m, null);
}
```

### 5.3 Why DiscountEvaluator and DiscountResolver are separate

| Reason | Detail |
|---|---|
| **Single responsibility** | `DiscountEvaluator` only decides *which condition matches* (pure condition matching). `DiscountResolver` adds the *business logic* of converting FIXED-to-percent and routing the result to ticket vs line. |
| **Reusability** | `DiscountEvaluator` is used by three callers: `DiscountResolver` (in recompute), `ApplyDiscountPolicy` (manual pre-check), and `SendOrder.TryAutoApplyDiscountAsync` (policy selection). All three need condition matching but only recompute needs FIXED-to-percent. |
| **Testability** | `DiscountEvaluator` is tested with pure unit tests in `DiscountEvaluatorTests.cs`. `DiscountResolver` is tested independently in `DiscountResolverTests.cs`. If they were merged, tests would need to cover both matching and conversion logic together. |

---

## 6. Pricing Calculator Integration

### 6.1 PricingCalculator.ComputeLine (`src/Rpom.Application/Abstraction/Pricing/PricingCalculator.cs`)

The `PricingCalculator` is the **stateless pricing math engine**. Its `ComputeLine` method receives discount as percents only (not raw amounts). The 1-cap discount comparison happens here.

**Step-by-step computation** (lines 43-89):
1. **LineSubtotal** = `Quantity * (UnitPrice + ChoicePricePerUnit)`, rounded.
2. **Raw discount amounts** = `LineSubtotal * LineDiscountPercent / 100` and `LineSubtotal * TicketDiscountPercent / 100`.
3. **1-cap comparison** (lines 51-64): Compare `Math.Abs(lineDiscRaw)` vs `Math.Abs(ticketDiscRaw)`. The larger magnitude wins, the loser is zeroed.
4. **Total discount** = winning amount (line or ticket).
5. **Service charge** = `LineSubtotal * ServiceChargePercent / 100` (applied on gross LineSubtotal, before discount -- per pricing spec).
6. **VAT of items** = `(LineSubtotal - TotalDiscount) * VatPercent / 100` (VAT is applied after discount -- per pricing spec).
7. **VAT of service charge** = `ServiceCharge * ServiceChargeVatPercent / 100`.
8. **LineTotal** = `LineSubtotal - TotalDiscount + ServiceCharge + Vat`, rounded.

### 6.2 HeaderPricingResult.ComputeHeader (`PricingCalculator.cs:92-109`)

Rolls up all `LinePricingResult` values into the ticket header:
- `Subtotal` = sum of all `LineSubtotal`
- `LineDiscountTotal` = sum of all winning line discounts
- `TicketDiscountTotal` = sum of all winning ticket discounts
- `DiscountAmount` = `LineDiscountTotal + TicketDiscountTotal`
- `ServiceChargeAmount` = sum of SC
- `VatAmount` = sum of VAT
- `TotalAmount` = sum of `LineTotal`
- `RoundingAdjustment` = `TotalAmount - (Subtotal - DiscountAmount + ServiceCharge + Vat)` -- captures rounding residuals

### 6.3 Why 1-cap Discount (No Stacking)

**Decision**: When both a `LineDiscountPercent` (from `QUANTITY_ITEM`) and a `TicketDiscountPercent` (from `TICKET_THRESHOLD`) apply to the same order item, only the larger magnitude discount is applied. The smaller is zeroed.

**Rationale**:
1. **Simplicity**: Stacking multiple discounts on the same line creates complex interactions (which discount order, proportional stacking, compounding vs additive). 1-cap avoids this entirely.
2. **Predictability**: The discount amount is always the single largest applicable discount, never a combination. Cashiers and customers can predict the discount without understanding stacking rules.
3. **Aligns with common restaurant practice**: Most POS systems apply the best single discount, not stacked discounts (F2 reference model, section 4 of pricing spec).
4. **Technical simplification**: The comparison is a simple `Math.Abs()` check in `ComputeLine`, adding zero branching complexity to the hot recompute path.

**Why not stack**: Stacking would require `lineDiscPercent + ticketDiscPercent` or some compounding logic. This would:
- Blow through the intended discount budget (10% line + 15% ticket = 25% effective).
- Require a stacking policy to govern ordering (which discount applies first changes the base).
- Conflict with F2 reference pricing model which uses 1-cap.

---

## 7. Ticket Recompute Re-Derivation

### 7.1 TicketRecomputeService (`src/Rpom.Infrastructure/Pricing/TicketRecomputeService.cs`)

Every recompute pass re-evaluates the attached discount policy. This is the **attached-policy only, no re-selection** rule (per pricing spec section 4).

**Re-derivation sequence** (lines 28-79):
1. If `ticket.DiscountPolicyId` is null, skip discount derivation entirely (all percents = 0).
2. If set, load the policy (must be active) with its conditions.
3. If the policy is null (deleted) or inactive, **clear** `DiscountPolicyId = null` and fall through to zero percents.
4. Compute provisional subtotal from current non-cancelled, non-zero `OrderItems`.
5. Build `ItemBucket` list from non-cancelled OrderItems.
6. Build `DiscountResolver.PolicySpec` from the loaded policy.
7. Call `DiscountResolver.Resolve(spec, today, subtotalNow, areaId, buckets)`.
8. If `!res.Applies`, **clear** `DiscountPolicyId = null` (no longer qualifies).
9. If `QUANTITY_ITEM` matched: store `LineDiscountPercent` per ItemId in a dictionary.
10. If `TICKET_THRESHOLD` matched: store `TicketDiscountPercent`.

**Per-line processing** (lines 84-116):
1. Net-negative item cleanup: if an item's net quantity across all rows (including refunds) is <=0, its discount percents are zeroed (lines 88-95).
2. `ServiceChargePercent` and `ServiceChargeVatPercent` are re-snapshot from the ticket header.
3. `LinePricingInput` is built with the percents.
4. `PricingCalculator.ComputeLine` is called.
5. All computed money fields are written back to the `OrderItem`.
6. `TicketItemSum` buckets are rebuilt (delete + insert, lines 132-189).

### 7.2 Why Re-Derive on Every Recompute

**Decision**: The discount percent is not frozen when the policy is attached. It is re-derived from the policy's conditions on every recompute.

**Rationale**:
1. **Self-correcting**: If a refund/cancel drops the subtotal below the threshold, the discount is automatically removed. No separate "check discount eligibility" step is needed.
2. **FIXED amount elasticity**: A FIXED 50,000d discount on a 500,000d bill computes as 10%. If the bill grows to 1,000,000d (additional items ordered), the same FIXED 50,000d re-derives as 5% -- the exact VND amount stays the same as intended, even as the bill changes.
3. **Consistency**: All money fields on a ticket are always consistent with the current state. There is no frozen snapshot that can drift.

**Caveat**: Recompute does NOT re-select a different policy. If policy A (10%) was attached but policy B (15%) would now be a better match, recompute still honors policy A. Re-selection only happens during `SendOrder` auto-apply or manual `ApplyDiscountPolicy`.

### 7.3 Why FIXED Amount is Converted to Percent

**Decision**: `DiscountResolver` converts FIXED-amount discounts to a percent before they reach `PricingCalculator`. The calculator never sees raw FIXED amounts.

**Rationale**:
1. **Unified pricing engine**: `PricingCalculator.ComputeLine` works entirely in percent space. Converting FIXED to percent at the resolver level means the calculator has one code path regardless of the original apply type.
2. **Self-scaling with bill changes**: When the bill grows (more items added), the percent derived from the same FIXED amount automatically shrinks (`fixedAmount / largerSubtotal * 100` = smaller percent), producing the same exact VND discount. When the bill shrinks (cancels/refunds), the percent grows to maintain the exact amount.
3. **Simplifies the 1-cap comparison**: Both `LineDiscountPercent` and `TicketDiscountPercent` are always percents, so the magnitude comparison in `ComputeLine` is straightforward.
4. **Precision safety**: The derived percent uses `decimal(9,6)` precision (widened from `decimal(5,2)` via migration `20260614113813_WidenDiscountPercentPrecision`), ensuring that even small FIXED amounts against large bills don't lose precision.

---

## 8. Discount Application Flows

### 8.1 Manual Apply (`ApplyDiscountPolicy`)

**Endpoint**: `POST api/cashier/tickets/{ticketId}/discount-policy`
**File**: `src/Rpom.Application/Cashier/ApplyDiscountPolicy/ApplyDiscountPolicy.cs`
**Endpoint file**: `src/Rpom.Api/Endpoints/Cashier/Tickets/ApplyDiscountPolicyEndpoint.cs`

**Flow** (handler, lines 38-136):
1. Validate ticket exists and is `OPEN`.
2. Acquire table lock via `ITableOperationGuard.EnsureHeldAsync` (prevents concurrent cashiers modifying the same ticket).
3. Check `DiscountPolicyId` is null -- if already set, return `DiscountErrors.AlreadyApplied`.
4. Load the requested policy (must be active).
5. Check `DaysOfWeek` gate.
6. Build `ItemBucket` list from non-cancelled `OrderItems`.
7. Call `DiscountEvaluator.Evaluate(...)` to pre-check eligibility. If no match, return `DiscountErrors.NotApplicable`.
8. **Attach the policy**: Set `currentTicket.DiscountPolicyId = policy.Id` **and `currentTicket.IsDiscountManual = true`** (locks the ticket against future auto-apply).
9. Call `ticketRecompute.RecomputeAsync(ticketId, ct)` -- this re-derives the discount percent from the attached policy and recomputes all money fields.
10. Write AuditLog (`Action = "APPLY_DISCOUNT"`).
11. Save, bump `VersionScopes.Pricing`.
12. Return `Response(TicketId, DiscountAmount, TotalAmount)`.

**Request body**: `{ discountPolicyId: int }`.

### 8.2 Auto-Apply on SendOrder (`TryAutoApplyDiscountAsync`)

**Trigger**: Automatic, inside `SendOrder.Handler` after order items are created and the ticket is recomputed once.

**File**: `src/Rpom.Application/Cashier/SendOrder/SendOrder.cs`, method `TryAutoApplyDiscountAsync` (lines 296-367).

**Flow**:
0. **Manual-lock guard**: load the ticket's `IsDiscountManual`. If `true`, return `false` immediately -- the cashier has taken manual control of this ticket's discount and auto-apply must not override it.
1. Load all policies where `IsAutoApply = true AND IsActive = true`.
2. Build `ItemBucket` list from the ticket's non-cancelled OrderItems.
3. For each auto-apply policy, call `DiscountEvaluator.Evaluate(...)`.
4. Select the best match: highest `DiscountValue` among all matching policies (line 338: `r.DiscountValue > bestEval.DiscountValue`).
5. If no match, return `false`.
6. Attach: set `ticketEntity.DiscountPolicyId = bestPolicy.Id`.
7. Write AuditLog (`Action = "APPLY_DISCOUNT"`, summary includes "Auto discount").
8. Return `true` -- **caller** (`SendOrder.Handler`) runs a second `recompute` + `SaveChangesAsync` + version bump (lines 274-283 of SendOrder.cs).

**Key difference from manual apply**: Auto-apply **selects among policies** (all auto policies are evaluated, the best wins). Manual apply uses the policy specified by the cashier.

**Only SendOrder can auto-apply**: The auto-apply logic lives exclusively in `SendOrder`. Other mutations (add item, cancel item) do NOT trigger auto-apply -- they only re-derive the already-attached policy.

**Auto-apply never sets `IsDiscountManual`**: an auto-attached discount leaves the flag `false`, so between sends (with no cashier intervention) auto-apply is free to re-evaluate and switch to a better-matching auto policy as the bill grows.

### 8.3 Remove Discount (`RemoveDiscount`)

**Endpoint**: `DELETE api/cashier/tickets/{ticketId}/discount`
**File**: `src/Rpom.Application/Cashier/RemoveDiscount/RemoveDiscount.cs`
**Endpoint file**: `src/Rpom.Api/Endpoints/Cashier/Tickets/RemoveDiscountEndpoint.cs`

**Flow** (handler, lines 34-104):
1. Validate ticket exists and is `OPEN`.
2. Acquire table lock.
3. **Idempotent**: If `DiscountPolicyId` is null and `DiscountPercent` is 0, return current total without changes.
4. Clear `DiscountPercent = 0`, `DiscountPolicyId = null`, **set `IsDiscountManual = false`** (removal only clears + unlocks the ticket; a later `SendOrder` may auto-apply a qualifying policy again).
5. Clear per-line discount fields (`LineDiscountPercent`, `LineDiscountAmount`, `TicketDiscountPercent`, `TicketDiscountAmount`) on all non-cancelled OrderItems.
6. Call `ticketRecompute.RecomputeAsync(ticketId, ct)` this recomputes with zero discount.
7. Write AuditLog (`Action = "REMOVE_DISCOUNT"`).
8. Save + bump `VersionScopes.Pricing`.
9. Return `Response(TicketId, TotalAmount)`.

---

## 9. Frontend Implementation (NextERP)

### 9.1 Discount Policy Admin Window (`WinDiscountPolicy.tsx`)

**File**: `NextERP/components/windows/WinDiscountPolicy.tsx`

A full CRUD window component for managing discount policies in the ERP system. Structure:

**List panel** (left side, 380px):
- Syncfusion EJ2 Grid with sortable/filterable columns: Code, Name, Type label, Auto-apply checkbox, Condition count, Active checkbox
- Filter bar: Search (code/name), Type filter (ALL / TICKET_THRESHOLD / QUANTITY_ITEM), Active filter (ALL / ACTIVE / INACTIVE)
- Auto-selects first policy on initial load

**Detail panel** (right side):
- **Header section** (top): Code, Name, Discount Type selector, Apply mode (auto/manual), Description, Days of week (chip row with Mon..Sun checkboxes), Active toggle
- **Conditions section** (bottom, scrollable table):
  - TICKET_THRESHOLD mode: Threshold amount column
  - QUANTITY_ITEM mode: Item picker button + Quantity column
  - Common columns: Area selector, Apply type (PERCENT/FIXED), Discount value, Display order
  - Row selection checkboxes with multi-delete
  - "Add row" button

**Key state types**:
- `HeaderDraft` -- editable policy header (code, name, description, discountType, isAutoApply, selectedDays[], isActive)
- `ConditionDraft` -- editable condition row with transient `_key` for React rendering (thresholdAmount, itemId, itemName, quantityThreshold, areaId, areaName, applyType, discountValue, displayOrder)

**Key interactions**:
- `handleDiscountTypeChange`: Changing the discount type resets conditions with a confirmation dialog
- `buildUpsert`: Maps UI drafts to API DTO, stripping null fields per discount type
- `validatePolicy`: Client-side validation mirroring backend rules (code/name required, discriminator field rules, percent 0..100, etc.)
- `handleSave`: Calls create or update API, refreshes list, loads the saved detail
- `handleDelete`: Confirms with user, calls delete API, resets form

**Item picker**: Uses `ItemPickerDialog` filtered to "Hang Ban" (sellable items) category.

### 9.2 API Client (`discount.ts`)

**File**: `NextERP/lib/api/discount.ts`
**Types file**: `NextERP/types/api/discount.ts`

Standardized CRUD API client:
- `list(q)` -- `GET /api/discount-policies`
- `get(id)` -- `GET /api/discount-policies/{id}`
- `create(body)` -- `POST /api/discount-policies`
- `update(id, body)` -- `PUT /api/discount-policies/{id}`
- `remove(id)` -- `DELETE /api/discount-policies/{id}`

### 9.3 OMS FE Service (`discountPolicyService.ts`)

**File**: `Operations-Management-System-FE/src/services/discountPolicyService.ts`

Read-only service used by the operations management FE (list and get only). Mirrors the same types as NextERP.

### 9.4 OMS Cashier Discount UI (`CashPaymentScreen.tsx`)

**File**: `Operations-Management-System-FE/src/components/CashPaymentScreen/CashPaymentScreen.tsx`

The cashier applies/removes/switches the ticket discount here via `handleSelectPolicy(policyId)`:

- `policyId == null` while a discount is applied -> `cashierTicketService.removeDiscount(ticketId)`.
- `policyId === selectedPolicyId` -> no-op.
- Switching to a **different** policy while one is already attached -> **remove first, then apply** (2-step). The backend rejects `applyDiscountPolicy` while a discount is attached (`Discount.AlreadyApplied`), so the handler calls `removeDiscount` and only proceeds to `applyDiscountPolicy` on success.

The policy list is **not** filtered by apply mode -- it shows every active policy (both `IsAutoApply = true` and manual), so the cashier can (re-)apply any policy by hand, including an auto policy that was just removed. An explicit **"Gỡ"** button on the applied-policy banner removes the current discount (works for auto- and manually-applied policies alike).

Manual **apply** sets `Ticket.IsDiscountManual = true` (auto-apply then skips this ticket); **remove** sets it back to `false` (auto-apply is free to re-attach on the next send).

### 9.5 QR Payment Screen Discount Picker (`QrPaymentScreen.tsx`)

**File**: `Operations-Management-System-FE/src/components/QrPaymentScreen/QrPaymentScreen.tsx`
**FE commit**: `8a3a3de` (2026-08-08)

The QR payment screen now includes the same discount picker (`PaymentVoucherSection`) that the cash screen uses. The cashier can apply, remove, or switch discount policies before generating the QR code.

**Behavior:**
- The discount picker is rendered via `PaymentQrSummarySidebar` in the **amount phase only** (before a QR code is created). Once a QR is pending, the sidebar switches to a read-only variant with no voucher slot -- changing the discount while a QR exists would leave the customer scanning a stale total.
- Policy list is **not filtered** by apply mode (shows all active policies, including `IsAutoApply = true`), matching the cash screen behavior.
- `handleSelectPolicy` uses the same **2-step Remove → Apply** pattern as `CashPaymentScreen` when switching policies.
- Apply/remove calls `cashierTicketService.applyDiscountPolicy` / `removeDiscount`, then triggers `onRefresh` to re-fetch ticket totals.
- The `PaymentVoucherSection` component gates UI interactivity on `ticket:apply_discount` via `useCan()(PERMISSIONS.TICKET_APPLY_DISCOUNT)` -- if the user lacks the permission, the picker renders but is locked (no 403 on click).

**Key source locations:**
- Voucher slot wiring: `QrPaymentScreen.tsx:765-774` (amount phase sidebar)
- Policy load: `QrPaymentScreen.tsx:186-201` (`discountPolicyService.listDiscountPolicies`)
- Apply/remove handler: `QrPaymentScreen.tsx:214-251` (`handleSelectPolicy`)
- Sidebar with voucher prop: `PaymentSummarySidebar.tsx:285-287` (comment: "Only meaningful before the QR exists")

---

## 10. Tests

### 10.1 DiscountEvaluatorTests (`tests/Rpom.Application.Tests/Operations/DiscountEvaluatorTests.cs`)

Pure unit tests (no DB) covering:
- `TicketThreshold_SubtotalAbove_Matches` -- ticket subtotal >= threshold matches
- `TicketThreshold_SubtotalBelow_NoMatch` -- below threshold = null
- `TicketThreshold_PicksHighestValue` -- among multiple matching conditions, highest DiscountValue wins
- `TicketThreshold_AreaScope_MatchOnlyWhenCorrect` -- AreaId scope filtering
- `QuantityItem_EnoughQty_Matches` -- sufficient item quantity matches
- `QuantityItem_NotEnoughQty_NoMatch` -- insufficient quantity = null
- `QuantityItem_PicksHighestValue` -- tiered quantity thresholds
- `DaysOfWeek_Matches_Proceeds` -- day-of-week check passes on correct day
- `DaysOfWeek_NoMatch_ReturnsNull` -- day-of-week blocks on wrong day
- `DaysOfWeek_Null_AllDaysAllowed` -- null = all days allowed
- `FixedAmount_ReturnsApplyTypeFixed` -- FIXED apply type preserved in result

### 10.2 DiscountResolverTests (`tests/Rpom.Application.Tests/Pricing/DiscountResolverTests.cs`)

Pure unit tests (no DB) covering:
- `FixedTicketDiscount_DerivesPercentFromCurrentSubtotal` -- 100k fixed on 250k bill = 40%
- `FixedTicketDiscount_TracksSubtotal_PercentShrinksAsBillGrows` -- 100k fixed on 500k bill = 20%
- `BelowThreshold_DoesNotApply` -- 150k bill, 200k threshold = no discount
- `PercentTicketDiscount_UsedDirectly` -- 10% PERCENT passes through directly
- `PercentCappedAt100` -- 300k fixed on 200k bill = 100% (capped)

### 10.3 DiscountPolicyTests (`tests/Rpom.Application.Tests/Operations/DiscountPolicyTests.cs`)

Integration tests (Testcontainers Postgres) covering admin CRUD:
- `CreateTicketThreshold_ThenGetAndList` -- full create-read-list cycle
- `CreateQuantityItem_UnknownItem_Fails` -- referential integrity
- `DuplicateCode_Conflicts` -- unique code enforcement
- `Update_ReplacesConditions` -- replace-all behavior
- `Delete_WhenReferencedByTicket_Blocked` -- FK protection (409)
- `Delete_WhenUnreferenced_Succeeds` -- successful delete with cascade
- `CreateQuantityItem_HappyPath_Succeeds` -- QUANTITY_ITEM with real item + area
- `Create_UnknownArea_Fails` -- area validation
- `Get_UnknownId_NotFound` -- not found
- `Update_UnknownId_NotFound` -- not found
- `Update_DuplicateCode_Conflicts` -- rename conflict
- `List_FiltersByIsActiveAndType` -- list filtering

### 10.4 DiscountPolicyValidatorTests (`tests/Rpom.Application.Tests/Operations/DiscountPolicyValidatorTests.cs`)

Pure unit tests for FluentValidation rules:
- `ValidTicketThreshold_Passes` / `ValidQuantityItem_Passes`
- `EmptyConditions_Fails`
- `Discriminator_TicketWithItemFields_Fails` / `Discriminator_QuantityWithThreshold_Fails`
- `PercentOver100_Fails` / `FixedOver100_Passes` (FIXED has no upper % cap)
- `NegativeDiscountValue_Fails`
- `InvalidApplyType_Fails` / `InvalidDiscountType_Fails`
- `DuplicateTicketTrigger_Fails` / `SameThresholdDifferentArea_Passes`
- `DuplicateQuantityTrigger_Fails` / `SameItemDifferentQuantity_Passes` (tiered allowed)

### 10.5 DiscountIntegrationTests (`tests/Rpom.Application.Tests/Cashier/DiscountIntegrationTests.cs`)

End-to-end integration tests (Testcontainers Postgres) covering cashier discount flows:
- `Apply_TicketThreshold_Percent_SetsDiscount` -- full flow: open ticket, add items, send order, apply percent policy, verify amounts
- `Apply_PolicyNotActive_NotFound` -- inactive policy rejected
- `Apply_AlreadyApplied_Conflict` -- second apply rejected
- `Apply_ThenRemove_ClearsDiscount` -- full apply-remove cycle, verify all fields cleared
- `Remove_NoDiscount_Idempotent` -- idempotent remove on clean ticket
- `Apply_FixedAmount_DistributesExactly` -- fixed 5,000d policy: verify discount amount is exactly 5,000d and the sum of per-item `TicketDiscountAmount` equals the policy value
- `Apply_SetsIsDiscountManual` -- manual apply sets the lock flag
- `SendOrder_AutoApplies_WhenNoManualIntervention` -- auto policy attaches on send, flag stays false
- `Remove_UnlocksTicket_SoAutoReappliesOnNextSend` -- remove clears the flag; next send re-attaches the qualifying auto policy
- `SendOrder_AfterManualApply_DoesNotOverrideWithAuto` -- manual policy survives a later send (not swapped for a better auto policy)

---

## 11. Error Handling Summary

| Scenario | Error | HTTP | Source |
|---|---|---|---|
| Get/Update/Delete unknown ID | `DiscountPolicy.NotFound` | 404 | Handler |
| Duplicate code on create/update | `DiscountPolicy.CodeDuplicate` | 409 | Handler + DbUpdateException |
| Delete when ticket references | `DiscountPolicy.InUse` | 409 | Handler (FK check) |
| Condition ItemId not found | `DiscountPolicy.ItemNotFound` | 404 | Handler (pre-check) |
| Condition AreaId not found | `DiscountPolicy.AreaNotFound` | 404 | Handler (pre-check) |
| Apply: policy not found/inactive | `Discount.PolicyNotFound` | 404 | Handler |
| Apply: conditions don't match | `Discount.NotApplicable` | 409 | Handler (evaluator) |
| Apply: wrong day of week | `Discount.DaysOfWeekMismatch` | 409 | Handler (evaluator) |
| Apply: already applied | `Discount.AlreadyApplied` | 409 | Handler |
| Cancel item on closed ticket | `Ticket.NotOpen` | 400 | Guard |
| Ticket not found | `Ticket.NotFound` | 404 | Handler |
| Validation failures | FluentValidation errors | 400 | Pipeline |

---

## 12. Design Decisions Summary

| Decision | Choice | Rationale | Source |
|---|---|---|---|
| Discount stacking | 1-cap (largest wins) | Simplicity, predictability, F2 reference | `PricingCalculator.cs:51-64` |
| FIXED amount handling | Convert to percent | Unified percent-only pricing engine, self-scaling | `DiscountResolver.cs:42-57` |
| Evaluator vs Resolver | Separate classes | Single responsibility, reusability, testability | See section 5.3 |
| Recompute behavior | Re-derive attached policy only | Consistency, no unexpected policy swaps | `TicketRecomputeService.cs:28-79` |
| Auto-apply timing | Only in SendOrder | Natural trigger point (items are committed, subtotal is final) | `SendOrder.cs:296-367` |
| Manual vs auto override | Lock only on manual apply; remove unlocks (`IsDiscountManual` flag) | A hand-picked policy must not be clobbered by auto-apply, but an empty slot (after remove) should auto-fill again | `SendOrder.cs` guard; `2026-07-05-discount-manual-override-design.md` |
| Switching discount policy | 2-step Remove → Apply (keep `AlreadyApplied` guard) | Simplest; FE orchestrates. 1-step replace deferred | `ApplyDiscountPolicy.cs`, `CashPaymentScreen.tsx` |
| Cashier policy list | Show all active policies (auto + manual) | Cashier must be able to (re-)apply any policy by hand, incl. an auto one just removed | `CashPaymentScreen.tsx` (`listDiscountPolicies`) |
| Condition management | Replace-all on update | Simplifies the editor -- no sub-resource CRUD | `UpdateDiscountPolicy.cs:121-141` |
| Delete behavior | Hard delete with FK guard | Deactivate is the safe practice for in-use policies | `DeleteDiscountPolicy.cs:45-48` |
| Ad-hoc cashier discount | Not supported (BR-09) | All discounts come from a policy | `DiscountPolicy.cs:8` |
| QR screen discount picker | Show only in amount phase | Discount changes are locked once a QR is pending (bound to an amount) | `QrPaymentScreen.tsx:765-781`, `8a3a3de` |
