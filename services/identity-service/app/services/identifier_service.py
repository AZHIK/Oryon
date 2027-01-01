"""Rules for which phone numbers and emails may identify an account.

A user can save a phone or email without proving they control it. Until it is
verified it is contact information only: it must not sign anyone in, and it
must not cause someone else's invite to land on this account.
"""

from sqlmodel import select
from sqlmodel.ext.asyncio.session import AsyncSession

from app.models.user import User


def phone_can_authenticate(user: User) -> bool:
    """Whether a code sent to ``user.phone`` may sign this account in.

    An unverified phone is allowed only while the email is unverified too:
    that is a new signup or an invite, where the first code *is* the
    verification. Once the account has a verified identifier, others must be
    verified from inside the account first.
    """
    return user.phone is not None and (user.is_phone_verified or not user.is_email_verified)


def email_can_authenticate(user: User) -> bool:
    """Email counterpart of :func:`phone_can_authenticate`."""
    return user.email is not None and (user.is_email_verified or not user.is_phone_verified)


async def claim_email(db: AsyncSession, *, user: User, email: str) -> bool:
    """Make ``email`` free for ``user``; return False if someone owns it.

    An address another account saved but never verified is released, so nobody
    can lock out the real owner just by typing their address.
    """
    result = await db.exec(select(User).where(User.email == email, User.id != user.id))
    other = result.one_or_none()
    if other is None:
        return True
    if email_can_authenticate(other):
        return False
    other.email = None
    db.add(other)
    await db.flush()
    return True


async def claim_phone(db: AsyncSession, *, user: User, phone: str) -> bool:
    """Phone counterpart of :func:`claim_email`."""
    result = await db.exec(select(User).where(User.phone == phone, User.id != user.id))
    other = result.one_or_none()
    if other is None:
        return True
    if phone_can_authenticate(other):
        return False
    other.phone = None
    db.add(other)
    await db.flush()
    return True
