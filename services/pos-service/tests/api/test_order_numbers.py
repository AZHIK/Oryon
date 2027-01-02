"""Order numbers on sales, and the letter that keeps devices apart."""

from __future__ import annotations

import asyncio
from datetime import UTC, datetime
from uuid import UUID, uuid4

from httpx import AsyncClient

from app.services.till_service import till_letter
from tests.test_token_verification import _build_token


def _auth(business_id: UUID, *permissions: str) -> dict[str, str]:
    token = _build_token(
        extra_claims={
            "permissions": list(permissions) or ["pos.write", "pos.view", "pos.refund"],
            "active_business_id": str(business_id),
        },
    )
    return {"Authorization": f"Bearer {token}"}


async def _letter(client: AsyncClient, business_id: UUID, device_id: UUID) -> str:
    resp = await client.post(
        f"/api/v1/businesses/{business_id}/tills",
        json={"device_id": str(device_id)},
        headers=_auth(business_id),
    )
    assert resp.status_code == 200, resp.text
    return resp.json()["letter"]


def _sale(**extra: object) -> dict:
    return {
        "client_sale_id": str(uuid4()),
        "status": "completed",
        "store_id": str(uuid4()),
        "line_items": [{"item_id": str(uuid4()), "quantity": "1", "unit_price": "10.00"}],
        "payment_method": "cash",
        "occurred_at": datetime.now(UTC).isoformat(),
        **extra,
    }


async def test_order_number_is_returned_everywhere(client: AsyncClient) -> None:
    business_id = uuid4()
    base = f"/api/v1/businesses/{business_id}/sales"
    headers = _auth(business_id)
    numbered, plain = _sale(order_number="ORD-A-0042"), _sale()

    resp = await client.post(f"{base}/sync", json={"sales": [numbered, plain]}, headers=headers)
    assert [r["status"] for r in resp.json()["results"]] == ["created", "created"]

    items = (await client.get(base, headers=headers)).json()["items"]
    by_client = {i["client_sale_id"]: i for i in items}
    assert by_client[numbered["client_sale_id"]]["order_number"] == "ORD-A-0042"
    # An app from before this change sends no number and must keep working.
    assert by_client[plain["client_sale_id"]]["order_number"] is None

    sale_id = by_client[numbered["client_sale_id"]]["id"]
    detail = (await client.get(f"{base}/{sale_id}", headers=headers)).json()
    assert detail["order_number"] == "ORD-A-0042"
    refunded = await client.post(
        f"{base}/{sale_id}/void-or-refund",
        json={"client_action_id": str(uuid4()), "new_status": "refunded", "reason": "x"},
        headers=headers,
    )
    assert refunded.json()["order_number"] == "ORD-A-0042"


async def test_each_device_keeps_its_own_letter(client: AsyncClient) -> None:
    business_id, other_business = uuid4(), uuid4()
    first, second = uuid4(), uuid4()

    assert await _letter(client, business_id, first) == "A"
    assert await _letter(client, business_id, second) == "B"
    assert await _letter(client, business_id, first) == "A"
    assert await _letter(client, other_business, second) == "A"


async def test_devices_registering_together_get_different_letters(client: AsyncClient) -> None:
    business_id = uuid4()
    letters = await asyncio.gather(*(_letter(client, business_id, uuid4()) for _ in range(6)))
    assert sorted(letters) == list("ABCDEF")


async def test_registering_needs_permission_to_sell(client: AsyncClient) -> None:
    business_id = uuid4()
    resp = await client.post(
        f"/api/v1/businesses/{business_id}/tills",
        json={"device_id": str(uuid4())},
        headers=_auth(business_id, "pos.view"),
    )
    assert resp.status_code == 403


def test_letters_continue_after_z() -> None:
    assert [till_letter(i) for i in (0, 25, 26, 51, 52, 701, 702)] == [
        "A", "Z", "AA", "AZ", "BA", "ZZ", "AAA",
    ]
