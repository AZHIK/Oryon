from __future__ import annotations

import asyncio
from uuid import uuid4

import httpx
import structlog

from app.core.config import get_settings
from app.services.sms.base import SMSSendResult

logger = structlog.get_logger(__name__)

# Identify ourselves instead of sending httpx's default "python-httpx/x.y".
_USER_AGENT = "OryonFoods-Identity/1.0"
# Waits between attempts; one more attempt than there are waits.
_RETRY_DELAYS_SECONDS = (0.5, 1.0, 2.0, 4.0)
# Cap on all attempts together. The app stops waiting after 30 seconds.
_TOTAL_TIMEOUT_SECONDS = 25.0


class RodSmsProvider:
    """Sends SMS through the RodSMS API v1.

    Auth is a Bearer API key with the ``sms:send`` permission. Every message
    this service sends is a one-time code, so ``sms_type`` is always ``otp``.
    ``202 Accepted`` means the message was queued, not that it reached the
    handset; RodSMS does not offer handset delivery reports yet.

    Dropped connections, 5xx and 429 are retried. Every attempt for a message
    carries the same ``Idempotency-Key``, so RodSMS never sends or charges
    twice even if an earlier attempt was accepted but its reply was lost.
    Docs: https://rodsms.com/docs
    """

    def __init__(self) -> None:
        settings = get_settings()
        self._api_key = settings.rodsms_api_key
        self._sender_id = settings.rodsms_sender_id
        self._api_url = settings.rodsms_api_url
        self._timeout = settings.rodsms_timeout_seconds

    async def send_sms(self, phone: str, message: str) -> SMSSendResult:
        if not self._api_key or not self._sender_id:
            logger.error("sms_rodsms_missing_credentials", phone=phone)
            return SMSSendResult(
                success=False,
                error="RodSMS API key or sender ID is not configured",
            )

        try:
            async with asyncio.timeout(_TOTAL_TIMEOUT_SECONDS):
                response = await self._post_with_retries(phone, message)
        except (httpx.HTTPError, TimeoutError) as exc:
            error = str(exc) or type(exc).__name__
            logger.error("sms_rodsms_request_failed", phone=phone, error=error)
            return SMSSendResult(success=False, error=error)

        if not response.is_success:
            detail = self._error_detail(response)
            logger.error(
                "sms_rodsms_http_error",
                phone=phone,
                status_code=response.status_code,
                error=detail,
            )
            return SMSSendResult(
                success=False,
                error=f"RodSMS HTTP {response.status_code}: {detail}",
            )

        try:
            body = response.json()
            accepted = body["success"] is True
            data = body["data"]
            # We send to one recipient, so any exclusion means it opted out.
            excluded = bool(data.get("excluded_recipients"))
            message_id = data["id"]
        except (AttributeError, KeyError, TypeError, ValueError) as exc:
            logger.error("sms_rodsms_unexpected_response", phone=phone, error=repr(exc))
            return SMSSendResult(success=False, error=f"Unexpected RodSMS response: {exc!r}")

        if excluded:
            logger.warning("sms_rodsms_recipient_excluded", phone=phone)
            return SMSSendResult(success=False, error="Recipient has opted out of SMS")
        if not accepted or not message_id:
            logger.error("sms_rodsms_not_accepted", phone=phone)
            return SMSSendResult(success=False, error="RodSMS did not accept the message")

        return SMSSendResult(success=True, provider_message_id=str(message_id))

    async def _post_with_retries(self, phone: str, message: str) -> httpx.Response:
        """POST the message, returning the last response or raising the last error."""
        payload = {
            "sender_id": self._sender_id,
            # Phones are stored as E.164; RodSMS wants no "+".
            "recipient": phone.removeprefix("+"),
            "message": message,
            "sms_type": "otp",
        }
        headers = {
            "Authorization": f"Bearer {self._api_key}",
            "Accept": "application/json",
            "User-Agent": _USER_AGENT,
            "Idempotency-Key": f"otp-{uuid4().hex}",
        }

        async with httpx.AsyncClient(timeout=self._timeout) as client:
            for attempt, delay in enumerate(_RETRY_DELAYS_SECONDS, start=1):
                try:
                    response = await client.post(self._api_url, json=payload, headers=headers)
                    if response.status_code != 429 and response.status_code < 500:
                        return response
                    reason = f"HTTP {response.status_code}"
                except httpx.TransportError as exc:
                    reason = str(exc) or type(exc).__name__
                logger.warning("sms_rodsms_retrying", phone=phone, attempt=attempt, reason=reason)
                await asyncio.sleep(delay)
            return await client.post(self._api_url, json=payload, headers=headers)

    @staticmethod
    def _error_detail(response: httpx.Response) -> str:
        """Pull ``error.code`` and ``error.message`` out of a failed response."""
        try:
            error = response.json()["error"]
            return f"{error['code']}: {error['message']}"
        except (KeyError, TypeError, ValueError):
            return response.text[:200] or "unknown error"
