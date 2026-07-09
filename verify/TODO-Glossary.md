# TODO: Glossary.md Fix Items

**Source:** `docs/02-domain/Glossary.md` (v7, reconciled 2026-07-04)
**Generated:** 2026-07-04 (from verification against `Rpom.Domain/*.cs`)
**Priority:** High = field missing changes meaning; Medium = significant omission; Low = cosmetic/audit field

---

## HIGH PRIORITY

### H1. Add missing entities to Glossary

The following domain entities exist in `Rpom.Domain/*.cs` but are completely absent from the Glossary:

| Entity | File | Suggested Location |
|---|---|---|
| `IngredientLock` | `Operations/IngredientLock.cs` | After §3.26 ItemAreaLock (related concept) |
| `KitchenOrderPin` | `Operations/KitchenOrderPin.cs` | After §3.34 StaffNotification or new §3.xx |

### H2. Add `ORDER_RETURN_COMPONENT` to StockMovementReferenceType table

In §3.25 Stock Movement table, add the 4th reference type `ORDER_RETURN_COMPONENT` to the table rows. This value exists in code (`Inventory/StockMovementReferenceType.cs` line 11) — used for SET_MENU refund component tracking.

---

## MEDIUM PRIORITY

### M1. Expand SetMenuDetail documentation (§3.7.3-3.7.4)

Current §3.7.4 only describes COMPONENT-type fields. The full entity structure should be documented:

**Missing fields to add:**
- `Id` (PK, int)
- `SetMenuItemId` (FK to SetMenu, int)
- `DetailType` (already mentioned in §3.7.3 as COMPONENT | CHOICE_CATEGORY)
- `ChoiceCategoryId` (int?, nullable — set when DetailType=CHOICE_CATEGORY)
- `DisplayOrder` (short)
- `CreatedAt` / `UpdatedAt`

**Nullable clarifications:**
- `ComponentItemId` is `int?` (nullable) — null when DetailType=CHOICE_CATEGORY
- `Quantity` is `decimal?` (nullable) — null when DetailType=CHOICE_CATEGORY

### M2. Expand ItemUomConversion table (§3.22)

Add 3 missing fields to the table:

| Field | Type | Notes |
|---|---|---|
| `IsActive` | bool | Enable/disable conversion |
| `CreatedAt` | datetime2(3) | |
| `UpdatedAt` | datetime2(3) | |

---

## LOW PRIORITY

### L1. Add audit fields to PriceEntry and PriceVariantArea (§3.11)

Add to PriceEntry description:
- `Id` (PK)
- `PriceVariantId` (explicit in parenthetical, not just paragraph)
- `CreatedAt` / `UpdatedAt`

Add to PriceVariantArea description:
- `CreatedAt`

### L2. Add `CreatedAt` to ItemCategory (§3.7.1)

ItemCategory junction table has `CreatedAt` in code but not in Glossary.

### L3. Add `CreatedAt`/`UpdatedAt` to BomLine table (§3.23)

BomLine has `CreatedAt` and `UpdatedAt` fields in code but not in Glossary.

### L4. Add `DisplayOrder` to DiscountPolicyCondition (§3.17)

The condition entity has `DisplayOrder` (short) field in code.

### L5. Add `IsIngredientLock` to ItemAreaLock (§3.26)

`ItemAreaLock.IsIngredientLock` (bool) exists in code — distinguishes manual lock (F5) from ingredient cascade lock.

### L6. Add `CreatedAt` to ReservationTable (§4.11)

Junction table has `CreatedAt` field in code.

### L7. Add `Notes` to Ticket field list (§4.1 Key fields)

`Ticket.Notes` (string?, nullable) exists in code at `Ticket.cs` line 115.

---

## CODE BUG FOUND (not Glossary issue)

### C1. Stale XML comment in Order.cs

**File:** `src/Rpom.Domain/Sales/Order.cs` line 19
**Current:** `/// <summary>DRAFT | SENT | CANCELLED (see <see cref="OrderStatus" />).</summary>`
**Should be:** `/// <summary>DRAFT | SENT | PROCESSING | DONE | DELETED (see <see cref="OrderStatus" />).</summary>`

Fix the comment to match `OrderStatus.cs` which has the correct values.

---

## Summary Statistics

| Severity | Count | Action |
|---|---|---|
| High (missing entities + enum values) | 3 | Add 2 new entity sections + 1 enum value |
| Medium (significant field omissions) | 2 | Expand SetMenuDetail + ItemUomConversion |
| Low (audit fields, minor omissions) | 7 | Add CreatedAt/UpdatedAt/Id for 6 entities + 1 field |
| Code bug (not Glossary) | 1 | Fix comment in Order.cs |

**Total Glossary fixes needed:** 12 items across ~10 sections
**Total code bugs found:** 1 (stale comment in Order.cs)
