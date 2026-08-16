"""Independent Decimal oracle for the current RPOM pricing formulas."""

from __future__ import annotations

from dataclasses import dataclass
from decimal import Decimal, ROUND_HALF_UP
from typing import Mapping, Sequence


ZERO = Decimal("0")
HUNDRED = Decimal("100")

DEFAULT_ROUNDING: dict[str, int] = {
    "I_ROUNDPRICEDETAIL": 2,
    "I_ROUNDMENUDISPLAY": 0,
    "I_ROUNDLINESUBTOTAL": 2,
    "I_ROUNDLINEDISCOUNT": 2,
    "I_ROUNDLINESC": 2,
    "I_ROUNDLINEVATITEM": 0,
    "I_ROUNDLINEVATSC": 0,
    "I_ROUNDLINETOTAL": 0,
    "I_ROUNDTICKETSUBTOTAL": 2,
    "I_ROUNDTICKETDISCOUNT": 2,
    "I_ROUNDTICKETSC": 2,
    "I_ROUNDTICKETVAT": 0,
    "I_ROUNDTICKETTOTAL": 0,
    "I_ROUNDTICKETADJUST": 2,
}


@dataclass(frozen=True)
class PriceNormalization:
    base_price: Decimal
    display_price: Decimal


@dataclass(frozen=True)
class LineInputs:
    quantity: Decimal
    unit_price: Decimal
    choice_price_per_unit: Decimal
    line_discount_percent: Decimal
    ticket_discount_percent: Decimal
    service_charge_percent: Decimal
    vat_percent: Decimal
    service_charge_vat_percent: Decimal


@dataclass(frozen=True)
class LineResult:
    line_subtotal: Decimal
    line_discount_amount: Decimal
    ticket_discount_amount: Decimal
    service_charge_amount: Decimal
    vat_item_amount: Decimal
    vat_sc_amount: Decimal
    vat_amount: Decimal
    line_total: Decimal


@dataclass(frozen=True)
class RollupLine:
    quantity: Decimal
    status: str
    line_subtotal: Decimal
    line_discount_amount: Decimal
    ticket_discount_amount: Decimal
    service_charge_amount: Decimal
    vat_amount: Decimal
    line_total: Decimal


@dataclass(frozen=True)
class TicketResult:
    subtotal: Decimal
    discount_amount: Decimal
    service_charge_amount: Decimal
    vat_amount: Decimal
    total_amount: Decimal
    rounding_adjustment: Decimal


@dataclass(frozen=True)
class PaymentResult:
    paid_amount: Decimal
    refund_amount: Decimal
    change_amount: Decimal


def round_away(value: Decimal, digits: int) -> Decimal:
    """Match .NET MidpointRounding.AwayFromZero at the requested precision."""

    quantum = Decimal(1).scaleb(-digits)
    return value.quantize(quantum, rounding=ROUND_HALF_UP)


def normalize_menu_price(
    raw_price: Decimal,
    vat_percent: Decimal,
    is_vat_included: bool,
    price_digits: int,
    display_digits: int,
) -> PriceNormalization:
    rate = Decimal(1) + vat_percent / HUNDRED
    if is_vat_included:
        return PriceNormalization(
            base_price=round_away(raw_price / rate, price_digits),
            display_price=raw_price,
        )
    return PriceNormalization(
        base_price=raw_price,
        display_price=round_away(raw_price * rate, display_digits),
    )


def calculate_line(
    inputs: LineInputs, rounding: Mapping[str, int]
) -> LineResult:
    line_subtotal = round_away(
        inputs.quantity * (inputs.unit_price + inputs.choice_price_per_unit),
        rounding["I_ROUNDLINESUBTOTAL"],
    )

    line_discount_raw = (
        line_subtotal * inputs.line_discount_percent / HUNDRED
    )
    ticket_discount_raw = (
        line_subtotal * inputs.ticket_discount_percent / HUNDRED
    )
    if abs(line_discount_raw) >= abs(ticket_discount_raw):
        line_discount_amount = round_away(
            line_discount_raw, rounding["I_ROUNDLINEDISCOUNT"]
        )
        ticket_discount_amount = ZERO
    else:
        line_discount_amount = ZERO
        ticket_discount_amount = round_away(
            ticket_discount_raw, rounding["I_ROUNDLINEDISCOUNT"]
        )

    total_discount_amount = line_discount_amount + ticket_discount_amount
    service_charge_amount = round_away(
        line_subtotal * inputs.service_charge_percent / HUNDRED,
        rounding["I_ROUNDLINESC"],
    )
    vat_item_amount = round_away(
        (line_subtotal - total_discount_amount)
        * inputs.vat_percent
        / HUNDRED,
        rounding["I_ROUNDLINEVATITEM"],
    )
    vat_sc_amount = round_away(
        service_charge_amount
        * inputs.service_charge_vat_percent
        / HUNDRED,
        rounding["I_ROUNDLINEVATSC"],
    )
    vat_amount = vat_item_amount + vat_sc_amount
    line_total = round_away(
        line_subtotal
        - total_discount_amount
        + service_charge_amount
        + vat_amount,
        rounding["I_ROUNDLINETOTAL"],
    )

    return LineResult(
        line_subtotal=line_subtotal,
        line_discount_amount=line_discount_amount,
        ticket_discount_amount=ticket_discount_amount,
        service_charge_amount=service_charge_amount,
        vat_item_amount=vat_item_amount,
        vat_sc_amount=vat_sc_amount,
        vat_amount=vat_amount,
        line_total=line_total,
    )


def rollup_ticket(
    lines: Sequence[RollupLine], rounding: Mapping[str, int]
) -> TicketResult:
    eligible = [
        line
        for line in lines
        if line.status.upper() != "CANCELLED" and line.quantity != ZERO
    ]
    subtotal = round_away(
        sum((line.line_subtotal for line in eligible), ZERO),
        rounding["I_ROUNDTICKETSUBTOTAL"],
    )
    line_discount_total = round_away(
        sum((line.line_discount_amount for line in eligible), ZERO),
        rounding["I_ROUNDTICKETDISCOUNT"],
    )
    ticket_discount_total = round_away(
        sum((line.ticket_discount_amount for line in eligible), ZERO),
        rounding["I_ROUNDTICKETDISCOUNT"],
    )
    discount_amount = line_discount_total + ticket_discount_total
    service_charge_amount = round_away(
        sum((line.service_charge_amount for line in eligible), ZERO),
        rounding["I_ROUNDTICKETSC"],
    )
    vat_amount = round_away(
        sum((line.vat_amount for line in eligible), ZERO),
        rounding["I_ROUNDTICKETVAT"],
    )
    total_amount = round_away(
        sum((line.line_total for line in eligible), ZERO),
        rounding["I_ROUNDTICKETTOTAL"],
    )
    rounding_adjustment = round_away(
        total_amount
        - (
            subtotal
            - discount_amount
            + service_charge_amount
            + vat_amount
        ),
        rounding["I_ROUNDTICKETADJUST"],
    )
    return TicketResult(
        subtotal=subtotal,
        discount_amount=discount_amount,
        service_charge_amount=service_charge_amount,
        vat_amount=vat_amount,
        total_amount=total_amount,
        rounding_adjustment=rounding_adjustment,
    )


def calculate_payments(
    total_amount: Decimal, successful_payments: Sequence[Decimal]
) -> PaymentResult:
    paid_amount = sum(successful_payments, ZERO)
    refund_amount = max(ZERO, paid_amount - total_amount)
    change_amount = -sum(
        (amount for amount in successful_payments if amount < ZERO), ZERO
    )
    return PaymentResult(
        paid_amount=paid_amount,
        refund_amount=refund_amount,
        change_amount=change_amount,
    )
