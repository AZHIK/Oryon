"""Unit tests for the RodSMS provider.

Requests are intercepted with ``httpx.MockTransport``; responses follow the
examples published at https://rodsms.com/docs. No SMS is ever sent.
"""

import asyncio
import json
from collections.abc import Callable, Iterator
from typing import Any

import httpx
import pytest

from app.core.config import Settings, get_settings
from app.services.sms import SMSSendResult, get_sms_provider, rodsms_provider
from app.services.sms.rodsms_provider import RodSmsProvider

API_URL = "https://rodsms.com/api/v1/messages"


def _accepted(**overrides: Any) -> dict[str, Any]:
    data = {
        "id": "msg_42",
        "campaign_id": None,
        "submission_status": "queued",
        "delivery_status": "not_available",
        "estimated_segments": 1,
        "reserved_credits": 1,
        "excluded_recipients": [],
    }
    return {"success": True, "data": data | overrides, "request_id": "req_example"}


@pytest.fixture(autouse=True)
def _rodsms_env(monkeypatch: pytest.MonkeyPatch) -> Iterator[None]:
    monkeypatch.setenv("RODSMS_API_KEY", "rodsms_live_test")
    monkeypatch.setenv("RODSMS_SENDER_ID", "ORYON")
    monkeypatch.setenv("RODSMS_API_URL", API_URL)
    monkeypatch.setattr(rodsms_provider, "_RETRY_DELAYS_SECONDS", (0, 0, 0, 0))
    get_settings.cache_clear()
    yield
    get_settings.cache_clear()


def _install_transport(
    monkeypatch: pytest.MonkeyPatch,
    handler: Callable[[httpx.Request], httpx.Response],
) -> None:
    real_client = httpx.AsyncClient
    transport = httpx.MockTransport(handler)

    def client_factory(*args: Any, **kwargs: Any) -> httpx.AsyncClient:
        kwargs["transport"] = transport
        return real_client(*args, **kwargs)

    monkeypatch.setattr("app.services.sms.rodsms_provider.httpx.AsyncClient", client_factory)


async def _send() -> SMSSendResult:
    return await RodSmsProvider().send_sms(phone="+255712345678", message="Code: 123456")


async def test_get_sms_provider_selects_rodsms(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(get_settings(), "sms_provider", "rodsms")
    assert isinstance(get_sms_provider(), RodSmsProvider)


async def test_sends_documented_request(monkeypatch: pytest.MonkeyPatch) -> None:
    requests: list[httpx.Request] = []

    def handler(request: httpx.Request) -> httpx.Response:
        requests.append(request)
        return httpx.Response(202, json=_accepted())

    _install_transport(monkeypatch, handler)
    result = await _send()

    assert result == SMSSendResult(success=True, provider_message_id="msg_42")
    assert len(requests) == 1
    assert requests[0].method == "POST"
    assert str(requests[0].url) == API_URL
    assert requests[0].headers["authorization"] == "Bearer rodsms_live_test"
    assert requests[0].headers["user-agent"] == "OryonFoods-Identity/1.0"
    assert json.loads(requests[0].content) == {
        "sender_id": "ORYON",
        "recipient": "255712345678",
        "message": "Code: 123456",
        "sms_type": "otp",
    }


@pytest.mark.parametrize("missing", ["RODSMS_API_KEY", "RODSMS_SENDER_ID"])
async def test_missing_credentials_fail_without_calling_api(
    monkeypatch: pytest.MonkeyPatch, missing: str
) -> None:
    monkeypatch.setenv(missing, "")
    get_settings.cache_clear()

    def handler(_request: httpx.Request) -> httpx.Response:
        raise AssertionError("RodSMS must not be called")

    _install_transport(monkeypatch, handler)
    result = await _send()

    assert result.success is False
    assert "not configured" in (result.error or "")


async def test_http_error_includes_rodsms_code(monkeypatch: pytest.MonkeyPatch) -> None:
    error = {"code": "insufficient_credits", "message": "Not enough SMS credits"}
    _install_transport(
        monkeypatch,
        lambda _request: httpx.Response(402, json={"success": False, "error": error}),
    )
    result = await _send()

    assert result.success is False
    assert result.error == "RodSMS HTTP 402: insufficient_credits: Not enough SMS credits"


async def test_non_json_error_is_reported(monkeypatch: pytest.MonkeyPatch) -> None:
    _install_transport(monkeypatch, lambda _request: httpx.Response(502, text="Bad Gateway"))
    result = await _send()

    assert result.success is False
    assert result.error == "RodSMS HTTP 502: Bad Gateway"


async def test_opted_out_recipient_is_a_failure(monkeypatch: pytest.MonkeyPatch) -> None:
    body = _accepted(excluded_recipients=["255712345678"])
    _install_transport(monkeypatch, lambda _request: httpx.Response(202, json=body))
    result = await _send()

    assert result.success is False
    assert "opted out" in (result.error or "")


@pytest.mark.parametrize("body", [{}, [], {"success": True, "data": None}])
async def test_unexpected_response_is_reported(monkeypatch: pytest.MonkeyPatch, body: Any) -> None:
    _install_transport(monkeypatch, lambda _request: httpx.Response(202, json=body))
    result = await _send()

    assert result.success is False
    assert "Unexpected RodSMS response" in (result.error or "")


async def test_network_error_is_reported(monkeypatch: pytest.MonkeyPatch) -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        raise httpx.ConnectError("connection refused", request=request)

    _install_transport(monkeypatch, handler)
    result = await _send()

    assert result.success is False
    assert "connection refused" in (result.error or "")


async def test_dropped_connections_are_retried_with_same_idempotency_key(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    keys: list[str] = []

    def handler(request: httpx.Request) -> httpx.Response:
        keys.append(request.headers["idempotency-key"])
        if len(keys) == 1:
            raise httpx.RemoteProtocolError("Server disconnected", request=request)
        if len(keys) == 2:
            return httpx.Response(503, text="unavailable")
        return httpx.Response(202, json=_accepted())

    _install_transport(monkeypatch, handler)
    assert (await _send()).success is True
    assert len(keys) == 3
    assert len(set(keys)) == 1

    # A new code is a new message, so it must not reuse the previous key.
    assert (await _send()).success is True
    assert len(set(keys)) == 2


@pytest.mark.parametrize(("status", "calls"), [(401, 1), (402, 1), (429, 5), (500, 5)])
async def test_only_temporary_errors_are_retried(
    monkeypatch: pytest.MonkeyPatch, status: int, calls: int
) -> None:
    seen = 0

    def handler(_request: httpx.Request) -> httpx.Response:
        nonlocal seen
        seen += 1
        return httpx.Response(status, text="nope")

    _install_transport(monkeypatch, handler)
    assert (await _send()).success is False
    assert seen == calls


async def test_total_time_is_capped(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(rodsms_provider, "_TOTAL_TIMEOUT_SECONDS", 0.05)
    monkeypatch.setattr(rodsms_provider, "_RETRY_DELAYS_SECONDS", (30,))
    _install_transport(monkeypatch, lambda _request: httpx.Response(503))

    result = await asyncio.wait_for(_send(), timeout=5)
    assert result == SMSSendResult(success=False, error="TimeoutError")


async def test_production_requires_rodsms_credentials() -> None:
    with pytest.raises(ValueError) as exc_info:
        Settings(environment="prod", sms_provider="rodsms", rodsms_api_key="", rodsms_sender_id="")
    assert "RODSMS_API_KEY is required" in str(exc_info.value)
    assert "RODSMS_SENDER_ID is required" in str(exc_info.value)
