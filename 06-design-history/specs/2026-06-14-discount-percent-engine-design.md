# RPOM Discount Engine — Percent-Based Model (F2-style)

> **Status:** ✅ Implemented — feature present in source code (verified 2026-07-03). Dated design record; source code is the current truth.

**Date:** 2026-06-14
**Status:** Proposed — needs team alignment (blocks/overlaps merge & split work)
**Author:** tuyetlangsa
**Supersedes for discount:** `CLAUDE.md §12` (exact-amount distribution) — see §11 below.

---

## 1. Context & Problem

Refund-line (damaged dish), Merge bill (E3), and Split bill (E4) all **add or remove
order-item lines** on an OPEN ticket. The current discount engine freezes a fixed
discount as **distributed per-line amounts** once at apply time:

- `ApplyDiscountPolicy.DistributeFixed` (`src/Rpom.Application/Cashier/ApplyDiscountPolicy/ApplyDiscountPolicy.cs:166-221`)
  splits a FIXED policy value across lines into `TicketDiscountAmount` / `LineDiscountAmount`
  and zeroes the percent fields, with the last line absorbing the rounding remainder so
  `Σ = exact policy value` (`CLAUDE.md §12`).
- `TicketRecomputeService` (`src/Rpom.Infrastructure/Pricing/TicketRecomputeService.cs`)
  detects a fixed line via `LineDiscountPercent == 0 && TicketDiscountPercent == 0 &&
  (amount > 0)` and feeds the frozen amounts back into `PricingCalculator.ComputeLine`
  as `ForcedLineDiscountAmount` / `ForcedTicketDiscountAmount`.

Because the amounts are frozen to the line set present at apply time, a later line-set
change (refund / merge / split) cannot self-adjust them. The `amount > 0` detection also
breaks for negative (refund) lines. Workarounds (scale-and-carry per line, or re-distribute
on every recompute) add per-flow complexity.

## 2. Decision

Adopt the **F2 percent-based model**: the discount is stored/derived as a **percent**, and
every line (positive or negative) computes its own share from that percent. This makes
refund / merge / split trivial — child rows inherit the parent's percent and self-scale.

This is an architectural change to the discount engine, **not** a refund-only change.
Refund / merge / split are downstream beneficiaries.

## 3. F2 Reference (what we cherry-pick)

From the F2 procs reviewed:

- **`sp_RES_ApplyDiscountTy`** — converts a FIXED ticket discount to a percent against the
  current subtotal and stores it on the ticket header:
  `RDTK_VALUE / (@RETK_MONEYSERVICES - @RETK_DISCOUNTDETAIL) * 100` →
  `UPDATE RESTICKET SET RETK_DISCOUNTPERCENT = @VALUE`. The policy (`REDT_AUTOID`) + its
  original fixed value is the source of truth; the percent is a derived cache, re-derived
  from the **current** subtotal on every (re)apply. It does **not** float.
- **`sp_RES_ReCalculate_RESORDERDETAIL`** — recomputes each line's discount from the percent
  (`REOD_DISCOUNTDETAIL = (CHOICEAMOUNT+PRICE)*QUANTITY*REOD_DISCOUNTPER*0.01`,
  `REOD_DISCOUNTTICKET = (TOTALCHOICEAMOUNT-DISCOUNTDETAIL)*RETK_DISCOUNTPERCENT*0.01`),
  computes discounts at full precision, and **rounds only the final line total once**
  (`fn_RES_Round(..., 'I_ROUNDMONEYTICKET')`).
- **`sp_API_TicketItem_Return`** — return = new row with **negative quantity** and
  `RTKI_PARENTID` → original row; the return row **inherits the parent's percent**
  (`UPDATE a SET a.RTKI_DISCOUNTPER = b.RTKI_DISCOUNTPER ... WHERE a.RTKI_PARENTID = b.RTKI_AUTOID`).

**Cherry-picked:** percent storage, fixed→% derivation against current subtotal, negative-row
+ parent pointer, inherit-parent-percent, round-late-once, single-level "bigger wins" discount.

> Honesty note: in the F2 procs reviewed, `sp_RES_ApplyDiscountTy` re-derives fixed→% only when
> **apply is (re-)invoked**; the recompute proc `sp_RES_ReCalculate_RESORDERDETAIL` recomputes
> money from already-stored percents and does NOT re-evaluate the policy. RPOM's decision to
> re-derive + re-check the attached policy on **every** recompute (§13.2) is our extension, not
> a direct copy. We don't have F2's caller code that decides when re-apply runs.
**Dropped (RPOM scope):** excise tax, multi-currency, set-menu return children,
print/cashed-state permission gates, time-window return restriction.

## 4. Model — source of truth & derivation

- **Source of truth:** `Ticket.DiscountPolicyId` (+ the policy definition). The percent is a
  **derived value** recomputed on every recompute, never the canonical store.
- **PERCENT policy:** percent used directly.
- **FIXED policy:** percent re-derived each recompute as `fixedValue / currentSubtotal`,
  evaluated against the **current** line set (so it tracks the bill, never drifts).
- **Per line:** `lineDiscount = lineGross × effectivePercent`, computed at full in-memory
  `decimal` precision; the canonical persisted field per line becomes the **percent**
  (`LineDiscountPercent` / `TicketDiscountPercent`); amounts are derived outputs.
- **Single-level rule (unchanged intent, `CLAUDE.md §12`):** keep the larger of line vs
  ticket discount, zero the other — now compared on percents.
- **Attached-policy only, NO re-selection (decided 2026-06-14).** Recompute re-evaluates the
  **single attached** `Ticket.DiscountPolicyId`: re-derive its percent, re-check its conditions
  against the current subtotal; if it no longer qualifies, **remove the discount** (percent → 0,
  `DiscountPolicyId` cleared). Recompute does **NOT** scan other policies or pick a new best
  match — e.g. policy A (≥500k→15%) attached, a refund dropping the bill to 400k removes A
  entirely; it does NOT auto-swap to a now-qualifying B (≥200k→10%). Re-selecting a policy is
  the job of SendOrder auto-apply (`TryAutoApplyDiscountAsync`) and manual `ApplyDiscountPolicy`
  only — not recompute. This matches F2 `sp_RES_ApplyDiscountTy`, which applies one passed-in
  policy and never re-selects.

## 5. Schema changes

- **Widen percent precision.** `decimal(5,2)` is insufficient: e.g. `100,000 / 210,000 =
  47.619047…%` truncates to `47.62%`, amplifying error into money. Widen the discount
  percent columns to **`decimal(9,6)`** (or store the policy + derive at runtime without
  persisting a lossy percent — see §6 note):
  - `Ticket.DiscountPercent` (`TicketConfiguration.cs:23`)
  - `OrderItem.LineDiscountPercent`, `OrderItem.TicketDiscountPercent`
    (`OrderItemConfiguration.cs:24,26`)
  - `CartItem.*` equivalents.
- **Amount columns stay** `decimal(18,2)` (derived outputs, rounded money).
- Migration: additive precision change (no data loss); reseed dev DB.

> Note: VAT% / ServiceCharge% stay `decimal(5,2)` — only **discount** percents need widening
> because they are derived from fixed amounts; tax/SC percents are authored directly.

## 6. Component changes

1. **`ApplyDiscountPolicy`** — drop `DistributeFixed` amount distribution. For FIXED, store
   the policy reference and let recompute derive the percent. `ApplyPercent` path largely
   unchanged.
2. **`TicketRecomputeService`** — becomes the single place that derives discount:
   - Load `Ticket.DiscountPolicyId`; for FIXED derive `percent = fixedValue /
     currentSubtotal`; re-check policy conditions (threshold / day-of-week / area) against
     the current ticket.
   - Drop the `isFixedAmount` / `ForcedXxxDiscountAmount` branch entirely.
   - Apply percent per line; round late (see §7).
3. **`PricingCalculator.ComputeLine`** — remove `ForcedLineDiscountAmount` /
   `ForcedTicketDiscountAmount` inputs; percent-only.

> Note (resolved §13.1): we **persist** the widened percent (`decimal(9,6)`). Recompute still
> derives the effective percent at full in-memory `decimal` precision, then writes it to the
> persisted `*DiscountPercent` fields and the rounded amounts. The in-memory-only variant is
> not taken.

## 7. Rounding strategy

Match F2: compute discount and tax at full precision, **round once at the final line/ticket
total** via existing `Money.Round(value, rc, key)` + `RoundingConfig`
(`RoundingKeys.LineTotal` / `TicketTotal`). Do **not** round the percent or intermediate
discount per step. Residual drift collapses to ≤ 1 rounding unit per line; the final-total
rounding absorbs it.

**Consequence:** the exact-amount guarantee of `CLAUDE.md §12` ("Σ distributed = exact
policy value") is dropped — a FIXED `100,000` may net `99,999`/`100,001` after rounding.

## 8. Refund / Merge / Split impact (the payoff)

- **Refund-line (damaged dish):** new `OrderItem`, `Quantity < 0`, `OriginalOrderItemId` →
  original; **inherits parent's discount percent**; recompute applies the percent to the
  negative quantity → the returned units carry away exactly their proportional discount
  share (Philosophy B). No special discount handling on the refund row.
- **Merge / Split:** lines moved between tickets carry their percent; each target ticket's
  recompute re-derives the ticket percent from its own policy + subtotal. No frozen amounts
  to redistribute.

## 9. Edge cases (inherited from F2)

- **Cap percent ≤ 100** (`RTKI_DISCOUNTPER > 100 → 100`).
- **Net-negative line cleanup:** when an item's net quantity across original + refund rows
  is ≤ 0, its discount percent must be zeroed (F2 `#wrongdiscount`).
- **VAT-included items + percent + negative qty:** verify `PricingCalculator` is sign-symmetric.
- **Promotion / price-0 lines** excluded from discount (F2 `RTKI_ISPROMOTION = 0 AND
  PRICE + CHOICE <> 0`).

## 10. Refund-line specifics (sub-feature, builds on the engine — finalized 2026-06-14)

**Mechanism — two steps mirroring normal ordering (add → send). A dedicated `AddRefundLine`
command creates a negative-qty DRAFT cart line; the existing `SendOrder` then materializes it
as a negative-qty `OrderItem`. The refund line references the original at BOTH stages via
`OriginalOrderItemId`, so the link never breaks.**

### Entry: `AddRefundLine`
- **Endpoint:** `POST /api/cashier/tickets/{ticketId}/order-items/{orderItemId}/refund-line`
  body `{ quantity, cancellationReasonId, cancellationNote? }` — `quantity` is a **positive
  magnitude**; the server stores it negative. Permission `order_item:refund_line`.
- Creates a `CartItem` in the DRAFT order with `Quantity = −quantity`, snapshotting `ItemCode/
  Name`, `Uom*`, `UnitPrice`, `ChoicePricePerUnit`, `VatPercent`, `ServiceChargePercent`,
  `ServiceChargeVatPercent` from the **original OrderItem** (not from master), and setting
  `OriginalOrderItemId` + `CancellationReasonId` + `CancellationNote`.
- **Guards:** ticket OPEN; table lock held; original OrderItem belongs to the ticket; original
  status ∈ {PROCESSING, READY, DONE} (PENDING uses Cancel) → else `OrderItem.NotRefundable`;
  original is a positive line (`Quantity > 0 && OriginalOrderItemId == null`) → else
  `OrderItem.CannotRefundRefund`; reason exists and active → else
  `Ticket.InvalidCancellationReason`; `quantity ≤ originalQty − alreadyRefunded` where
  `alreadyRefunded` = Σ|negative qty| of BOTH committed OrderItem refund rows AND existing DRAFT
  CartItem refund rows pointing at the same original → else `OrderItem.RefundQuantityExceeded`.

### Schema additions
- **`CartItem`**: add `OriginalOrderItemId long?`, `CancellationReasonId int?`,
  `CancellationNote string?` (carry origin + reason until SendOrder materializes the OrderItem).
  Migration. `OrderItem` already has these fields.

### Send: `SendOrder` change
- When materializing a CartItem with `OriginalOrderItemId != null`: copy `OriginalOrderItemId`,
  `CancellationReasonId`, `CancellationNote` onto the new OrderItem; set status **PENDING**
  (refund lines run the normal kitchen lifecycle — kitchen acknowledges the return via
  StartCook/MarkDone; the negative qty shows on KDS). Write **AuditLog `REFUND`** (EntityType
  `OrderItem`, EntityId = the **original** OrderItem id, summary qty + reason). Recompute + bump
  KITCHEN/FLOOR_PLAN happen via the existing SendOrder path.
- Auditing at **send** (not at AddRefundLine) because a DRAFT refund line can be removed via the
  existing `RemoveCartItem` before sending; the refund is "committed" only when sent.

### AddCartItem interaction
- The note-free merge (`MergeTarget` in `AddCartItem`) MUST exclude refund lines
  (`OriginalOrderItemId != null`); otherwise a later normal add of the same item with null notes
  would wrongly merge into the negative refund draft line.

### Pricing / discount
- Fully handled by the percent engine (§4, §9): negative line → negative money, net-negative
  cleanup, percent re-derived per item bucket. No refund-specific discount code.

### Errors (new in `OrderItemErrors`)
`NotRefundable`, `CannotRefundRefund`, `RefundQuantityExceeded` (+ reuse
`Ticket.InvalidCancellationReason`, `OrderItem.WrongTicket`).

## 11. Documentation updates required (before/with implementation, `CLAUDE.md §23`)

- **`CLAUDE.md §12`** — replace exact-amount FIXED distribution with the percent model;
  remove "Σ distributed = exact policy value"; state round-late + ≤1-unit drift.
- **`CLAUDE.md §5`** — discount percent columns now `decimal(9,6)` (if persisted).
- **`docs/superpowers/specs/2026-06-06-pricing-billing-spec.md`** — update discount section.

## 12. Testing

- Percent discount end-to-end (existing tests adjusted for ≤1-unit rounding).
- FIXED discount → derived percent → recompute totals.
- Threshold re-evaluation on subtotal change (refund drops below threshold).
- Refund partial / full → negative line inherits percent → totals correct.
- Cap %, net-negative cleanup, VAT-included + negative qty.
- Review/adjust `PricingIntegrationTests` discount assertions (e.g.
  `DiscountFixed_AutoApply → 972,000` may shift by rounding).

## 13. Decisions (resolved 2026-06-14)

1. **Persist widened percent — RESOLVED: widen to `decimal(9,6)` + migration** (not in-memory
   only). The §6 in-memory note is therefore not taken.
2. **Threshold re-check on every recompute — RESOLVED: YES.** Each recompute re-evaluates the
   policy conditions against the current subtotal (F2 `RDTK_MONEY <= subtotal`); a refund/split
   that drops the subtotal below the threshold removes the discount that pass.
3. **Sequencing with merge/split dev — RESOLVED: aligned.** Engine change lands first
   (coordinated), then refund/merge/split build on the new model.

## 14. Coordination

This change touches shared pricing infrastructure that the in-progress **Merge (E3)** and
**Split (E4)** work depends on. It must be agreed with that developer and sequenced before
any of the three exception flows are implemented on the new model.
