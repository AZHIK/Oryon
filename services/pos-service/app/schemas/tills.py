"""Till registration schemas."""

from __future__ import annotations

from uuid import UUID

from pydantic import BaseModel


class TillRegister(BaseModel):
    """``device_id`` is a UUID the device makes once and then keeps."""

    device_id: UUID


class TillRead(BaseModel):
    device_id: UUID
    letter: str
