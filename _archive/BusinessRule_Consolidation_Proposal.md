# Business Rule Consolidation Proposal (v2)

Goal: keep validation, but **merge fragmented per-field validations into one rule per entity**,
and **reconsider/reframe the awkward technical lines**. Only the Configuration block (old BR-01→101)
changes substantially; the operational block (old BR-102→251) is kept and just renumbered.

Result: Config **101 → 77 rules**; total **251 → 227 rules**.

---

## A. MERGES (fragmented validation → one rule per entity)

| Merged old BRs | New single rule |
|---|---|
| 02+03+04 (login refused: not exist / inactive / locked) | Login is refused unless the account exists, is active, and is not locked; an inactive or locked account is told to contact the restaurant owner. |
| 08+09 (counter name unique + required/length) | A counter's name is required, at most 200 characters, and unique regardless of case. |
| 12+13+14 (shift code unique + required/length + name) | A shift has a code (required, unique regardless of case, at most 20 characters) and a display name (required, at most 50 characters). |
| 20+21+23 (username unique + immutable + full name) | A staff account has a unique username (regardless of case) that cannot be changed after creation, and a full name of at most 200 characters. |
| 25+26 (per-account perms + catalogue validity) | Permissions are kept per staff account and not inherited from the role; changing an account's role does not change its permissions, and an account can be granted only permissions and screens that the system defines. |
| 28+30 (table code unique in area + belongs to area) | Each table belongs to an existing area and has a code that is unique within that area. |
| 38+39 (area menu = assigned + active/parent) | An area's menu is exactly the active categories assigned to it, and assigning a parent category includes the categories beneath it. |
| 41+42 (not own parent + not under descendant) | A category cannot be its own parent or be placed under one of its own subcategories. |
| 45+46 (one conversion per unit + factor>0) | Each unit of an item has at most one conversion, and the factor to the base unit must be greater than zero. |
| 48+50 (item code unique + can change) | An item has a unique code, which may be changed later without affecting past bills. |
| 55+58 (set menu not self + defined by assigned) | A set menu is defined by exactly the components and choice categories assigned to it, and it cannot contain itself as a component. |
| 56+57 (component exists + choice cat active) | Every component of a set menu must be an existing item, and every attached choice category must be active. |
| 59+60 (material stockable + no own recipe) | A material used in a recipe must be a stock-tracked item and must not itself have a recipe. |
| 62+63 (material ≠ sold item + once) | A material cannot be the sold item itself and can appear only once in a recipe. |
| 69+70 (modifier distinct + extra price ≥0) | Each modifier in a choice category must be a different item, and its extra price must be zero or greater. |
| 94+95 (policy type + ≥1 condition) | A discount policy is either bill-level, triggered by a bill total, or quantity-based, triggered by a quantity of one item, and must have at least one condition. |

## B. DROPS (awkward / technical / redundant — flagged for your veto)

| Old BR | Text | Why drop |
|---|---|---|
| 01 | "The system looks up a staff account by its username…" | Pure mechanic of how login works; carries no rule. |
| 31 | "Each rounding key keeps 0–4 decimal digits…" | Redundant with the monetary-rounding rule (old 196) which already states amounts round to a configured number of decimals. |
| 54 | "The image link of an item must not be longer than 500 characters." | Pure UI field-length; not a business rule. **← veto if you want it kept.** |
| 74 | "The quantity of a stock movement is converted into the base unit…" | Storage mechanic; old 72 already says movements are recorded in the base unit. |
| 92 | "Each item for which a price is entered must exist." | Trivial existence check; the priced-item constraint is already covered. |

## C. REFRAMES (keep the rule, drop the technical phrasing)

| Old BR | Before | After |
|---|---|---|
| 34 | "…does not break history, because the cart/orders/bills keep a snapshot…" | Changing a unit's code does not affect past carts, orders or bills. |
| 52 | Long "used by a cart, order, bill total, price entry, recipe line as sold item or material, set menu as set or component, choice category as modifier" | An item cannot be deleted while it is in use (in a cart, order, bill, price entry, recipe, set menu, or as a modifier); it should be turned off instead. |
| 68 | Dense min/max-per-modifier wording | When a choice category limits the number of choices, each modifier's per-choice limits must stay within that limit, and the minimums across modifiers cannot exceed it. |
| 90 | "Every price entry carries a flag that says whether the price already includes VAT." | A price can be entered as either VAT-inclusive or VAT-exclusive. |

## D. KEPT AS-IS (genuine rules, no change)
05, 06, 07, 10, 11, 15, 16, 17, 18, 19, 22, 24, 27, 29, 32, 33, 35, 36, 37, 40, 43, 44, 47, 49, 51, 53, 61, 64, 65, 66, 67, 71, 73, 75, 76, 77, 78, 79, 80, 81, 82, 83, 84, 85, 86, 87, 88, 89, 91, 93, 96, 97, 98, 99, 100, 101 — plus the entire operational block (old 102–251) unchanged, just renumbered.

---

## E. Proposed final Configuration block (new BR-01 → BR-77)

1. Login is refused unless the account exists, is active, and is not locked; an inactive or locked account is told to contact the restaurant owner.
2. The password is verified against a secure hashed form; passwords are never stored or compared as plain text.
3. A wrong username and a wrong password return the same generic message, so valid usernames are not revealed.
4. Every successful login is recorded in the audit log.
5. A counter's name is required, at most 200 characters, and unique regardless of case.
6. A counter cannot be deleted while any area still belongs to it; those areas must be moved or deleted first.
7. The counter is the top level of the floor structure: Counter, then Area, then Table.
8. A shift has a code (required, unique regardless of case, at most 20 characters) and a display name (required, at most 50 characters).
9. A shift whose end time is earlier than its begin time is an overnight shift that ends on the following day.
10. A shift cannot be deleted while it is referenced by any ticket or cash drawer session; it should be marked not active instead.
11. A system role cannot be deleted; it can only be turned off by marking it not active.
12. A role is a label that groups staff for display, filtering and reports; it does not itself hold permissions, which are kept per staff account.
13. Each role has a default set of screen access and permissions, applied when an account of that role is created and adjustable afterwards.
14. A staff account has a unique username (regardless of case) that cannot be changed after creation, and a full name of at most 200 characters.
15. A password must be at least 6 characters and is stored in a secure hashed form.
16. A new account is always created active and not locked.
17. Permissions are kept per staff account and are not inherited from the role; changing an account's role does not change its permissions, and an account can be granted only permissions and screens that the system defines.
18. Resetting an account's password is recorded in the audit log.
19. Each table belongs to an existing area and has a code that is unique within that area.
20. A table that is currently being served cannot be deleted.
21. A unit of measurement has a code that is required and unique regardless of case.
22. A unit of measurement cannot be deleted while it is used by any item, conversion, recipe, cart, order or bill; the unit on those must be changed first.
23. Changing a unit's code does not affect past carts, orders or bills.
24. An area belongs to an existing counter.
25. An area cannot be deleted while any table still belongs to it; those tables must be moved or deleted first.
26. When a ticket is opened in an area it copies the area's service-charge percentage at that moment; later changes to the percentage do not affect already-open tickets.
27. An area's menu is exactly the active categories assigned to it, and assigning a parent category includes the categories beneath it.
28. A category has a unique code.
29. A category cannot be its own parent or be placed under one of its own subcategories.
30. A category cannot be deleted while any item still belongs to it or it still has subcategories; those must be moved or deleted first.
31. A printer is either a kitchen printer assigned to a kitchen station or a cashier printer assigned to a counter, never both.
32. Each unit of an item has at most one conversion, and the factor to the base unit must be greater than zero.
33. The unit of an existing conversion cannot be changed; only its factor to the base unit and its active flag can be edited.
34. An item has a unique code, which may be changed later without affecting past bills.
35. An item must belong to at least one category and have exactly one main category.
36. An item does not carry its own price; prices are set in the price tables and price variants.
37. An item cannot be deleted while it is in use in a cart, order, bill, price entry, recipe, set menu, or as a modifier; it should be turned off instead.
38. An item marked as stock-managed is tracked in stock, with stock movements and a stock balance.
39. A set menu is defined by exactly the components and choice categories assigned to it, and it cannot contain itself as a component.
40. Every component of a set menu must be an existing item, and every attached choice category must be active.
41. A material used in a recipe must be a stock-tracked item and must not itself have a recipe.
42. The unit of a recipe line must be the material's base unit or one of its registered conversions.
43. A material cannot be the sold item itself and can appear only once in a recipe.
44. When a recipe line is edited, only its quantity and active flag can change; the material and unit cannot.
45. A choice category has a unique name.
46. A choice category's maximum number of choices is optional; when set it must not be smaller than the minimum.
47. A choice category cannot be deleted while it is used by a set menu; it must be removed from the set menu first.
48. When a choice category limits the number of choices, each modifier's per-choice limits must stay within that limit, and the minimums across modifiers cannot exceed it.
49. Each modifier in a choice category must be a different item, and its extra price must be zero or greater.
50. The stock ledger is append-only: a recorded movement is never changed or removed.
51. Stock-in and adjust-in are recorded as positive amounts and adjust-out as a negative amount in the base unit, so the balance goes down.
52. Only stock-tracked items can have stock movements; a movement for a non-stockable item is refused.
53. An automatic stock movement, such as a deduction from cooking, references the order line that caused it; a manual movement has no such reference.
54. The stock dashboard lists only items that are both stock-tracked and active.
55. An item is flagged low on the stock dashboard when its balance is at or below its low-stock threshold; an item with no threshold is never flagged.
56. A price variant has a code that is unique within its price table.
57. A time-based variant requires both a begin and end time, with the begin earlier than the end.
58. A day-based variant must have at least one day of the week selected.
59. A variant either applies to all areas or names at least one specific area, but not both.
60. A variant with no time window, no chosen days and all areas is a catch-all variant, and a price table may have only one catch-all variant.
61. Two variants with the same specificity cannot overlap on the same times, days and areas within one price table.
62. A variant cannot be deleted while it still has item prices; those must be removed first.
63. A price table has a unique code.
64. A price table's date range must have its begin date on or before its end date.
65. A price table cannot be deleted while it still has variants; those must be deleted first.
66. Turning off every price table is allowed, but then the menu has no prices.
67. An item may appear only once in the price list of a given variant.
68. A price can be entered as either VAT-inclusive or VAT-exclusive.
69. Entering a price of zero or below removes the item's price for that variant rather than storing a zero price.
70. A discount policy has a unique code.
71. A discount policy is either bill-level, triggered by a bill total, or quantity-based, triggered by a quantity of one item, and must have at least one condition.
72. A percentage discount condition must be between 0 and 100.
73. A condition can be limited to a single area or apply to all areas.
74. Two conditions in a policy must not share the same trigger; for a bill-level policy this is the same bill total and area, and for a quantity-based policy the same item, quantity and area.
75. A discount policy cannot be deleted while any ticket uses it; it should be turned off instead.
76. A policy can be applied automatically when its conditions are met and auto-apply is on, or chosen by hand by the cashier.
77. A policy's days of the week choose when it applies; leaving them empty means it applies every day.

Operational block (old BR-102 → 251) becomes new **BR-78 → BR-227**, text unchanged.
