"""Till model — one row per selling device, holding its order-number letter.

Every device numbers its own orders, even offline, so two devices would both
produce ``ORD-0042``.  Each gets a letter that no other device in the business
has, which makes the numbers ``ORD-A-0042`` and ``ORD-B-0042``.
"""

from __future__ import annotations

from datetime import UTC, datetime
from uuid import UUID, uuid4

from sqlalchemy import DateTime, UniqueConstraint, func
from sqlalchemy.dialects.postgresql import UUID as PG_UUID  # noqa: N811
from sqlmodel import Field, SQLModel


class Till(SQLModel, table=True):
    """A selling device registered to one business."""

    __tablename__ = "tills"
    __table_args__ = (
        UniqueConstraint("business_id", "device_id", name="uq_tills_business_id_device_id"),
        UniqueConstraint("business_id", "letter", name="uq_tills_business_id_letter"),
    )

    id: UUID = Field(
        default_factory=uuid4,
        primary_key=True,
        nullable=False,
        sa_type=PG_UUID,
    )
    business_id: UUID = Field(nullable=False, index=True, sa_type=PG_UUID)
    device_id: UUID = Field(nullable=False, sa_type=PG_UUID)
    letter: str = Field(nullable=False, max_length=8)
    created_at: datetime = Field(
        default_factory=lambda: datetime.now(UTC),
        sa_type=DateTime(timezone=True),
        sa_column_kwargs={"server_default": func.now()},
        nullable=False,
    )
