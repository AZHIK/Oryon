"""Till registration — POST /businesses/{bid}/tills."""

from __future__ import annotations

from uuid import UUID

from fastapi import APIRouter, Depends
from sqlmodel.ext.asyncio.session import AsyncSession

from app.core.permission_codes import PermissionCode
from app.db.session import get_db
from app.deps.auth import require_business_permission
from app.schemas.tills import TillRead, TillRegister
from app.services.till_service import register_till

router = APIRouter(tags=["tills"])


@router.post("/businesses/{business_id}/tills", response_model=TillRead)
async def post_till(
    business_id: UUID,
    payload: TillRegister,
    session: AsyncSession = Depends(get_db),
    _active_business: str = Depends(require_business_permission(PermissionCode.POS_WRITE)),
) -> TillRead:
    """Register a selling device and return its letter.

    Safe to repeat: the same device always gets the same letter.
    """
    till = await register_till(session, business_id, payload.device_id)
    return TillRead(device_id=till.device_id, letter=till.letter)
