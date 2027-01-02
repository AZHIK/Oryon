"""Gives each selling device its own order-number letter."""

from __future__ import annotations

from uuid import UUID

from sqlalchemy import func
from sqlmodel import select
from sqlmodel.ext.asyncio.session import AsyncSession

from app.models.tills import Till


def till_letter(index: int) -> str:
    """0 -> A, 25 -> Z, 26 -> AA, as spreadsheet columns are named."""
    letters = ""
    index += 1
    while index > 0:
        index, rest = divmod(index - 1, 26)
        letters = chr(ord("A") + rest) + letters
    return letters


async def register_till(session: AsyncSession, business_id: UUID, device_id: UUID) -> Till:
    """Return the device's till, creating it with the next letter if new.

    Letters are never reused, so a number printed by a retired device can never
    be printed again by another one.
    """
    # Held until commit: two new devices must not both take the next letter.
    await session.exec(select(func.pg_advisory_xact_lock(func.hashtext(f"till:{business_id}"))))

    till = (
        await session.exec(
            select(Till).where(Till.business_id == business_id, Till.device_id == device_id)
        )
    ).first()
    if till is None:
        count = (
            await session.exec(
                select(func.count()).select_from(Till).where(Till.business_id == business_id)
            )
        ).one()
        till = Till(business_id=business_id, device_id=device_id, letter=till_letter(count))
        session.add(till)
    await session.commit()
    await session.refresh(till)
    return till
