"""add sales.order_number and tills

Revision ID: c4d5e6f7a8b9
Revises: b3c4d5e6f7a8

"""
from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op
from sqlalchemy.dialects import postgresql

revision: str = "c4d5e6f7a8b9"
down_revision: Union[str, None] = "b3c4d5e6f7a8"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    # Nullable without a default: instant, and older sales have no number.
    op.add_column("sales", sa.Column("order_number", sa.String(length=32), nullable=True))
    op.create_table(
        "tills",
        sa.Column("id", postgresql.UUID(as_uuid=True), nullable=False),
        sa.Column("business_id", postgresql.UUID(as_uuid=True), nullable=False),
        sa.Column("device_id", postgresql.UUID(as_uuid=True), nullable=False),
        sa.Column("letter", sa.String(length=8), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("business_id", "device_id", name="uq_tills_business_id_device_id"),
        sa.UniqueConstraint("business_id", "letter", name="uq_tills_business_id_letter"),
    )
    op.create_index("ix_tills_business_id", "tills", ["business_id"])


def downgrade() -> None:
    op.drop_index("ix_tills_business_id", table_name="tills")
    op.drop_table("tills")
    op.drop_column("sales", "order_number")
