"""Only a verified phone or email may be used to authenticate.

A phone/email saved later is accepted straight away, but it is contact
information until its own code confirms it. These tests also try to get
around that rule.
"""

from uuid import uuid4

import pytest
from httpx import AsyncClient
from sqlmodel import select
from sqlmodel.ext.asyncio.session import AsyncSession

from app.core.security import create_access_token, hash_password
from app.models.auth import VerificationCode, VerificationCodePurpose, VerificationCodeType
from app.models.user import User, UserCategory, UserStatus
from app.services import otp_delivery_service
from app.services.email import EmailSendResult
from app.services.otp_service import generate_and_store_otp
from app.services.sms import SMSSendResult

ME = "/api/v1/users/me"
AUTH = "/api/v1/auth"


def _phone() -> str:
    return f"+2557{uuid4().int % 100_000_000:08d}"


def _email() -> str:
    return f"u-{uuid4().hex[:10]}@example.com"


def _headers(user: User) -> dict[str, str]:
    token = create_access_token(
        subject=str(user.id), user_category=UserCategory.BUSINESS_STAFF.value
    )
    return {"Authorization": f"Bearer {token}"}


async def _user(db: AsyncSession, **fields) -> User:
    user = User(
        full_name="Test User",
        user_category=UserCategory.BUSINESS_STAFF,
        status=UserStatus.ACTIVE,
        **fields,
    )
    db.add(user)
    await db.commit()
    await db.refresh(user)
    return user


@pytest.fixture
def outbox(monkeypatch: pytest.MonkeyPatch) -> list[tuple[str, str]]:
    """Capture (destination, code) at the provider, below all app logic."""
    sent: list[tuple[str, str]] = []

    def _code(text: str) -> str:
        return text.split("code is: ")[1][:6]

    class Sms:
        async def send_sms(self, phone: str, message: str) -> SMSSendResult:
            sent.append((phone, _code(message)))
            return SMSSendResult(success=True, provider_message_id="x")

    class Email:
        async def send_email(self, *, to: str, text_body: str, **_: object) -> EmailSendResult:
            sent.append((to, _code(text_body)))
            return EmailSendResult(success=True, provider_message_id="x")

    monkeypatch.setattr(otp_delivery_service, "get_sms_provider", Sms)
    monkeypatch.setattr(otp_delivery_service, "get_email_provider", Email)
    return sent


@pytest.mark.parametrize("kind", ["email", "phone"])
async def test_added_identifier_signs_in_only_after_verification(
    client: AsyncClient, db_session: AsyncSession, outbox: list[tuple[str, str]], kind: str
) -> None:
    if kind == "email":
        user = await _user(db_session, phone=_phone(), is_phone_verified=True)
        value, login = _email(), f"{AUTH}/otp/email"
    else:
        user = await _user(db_session, email=_email(), is_email_verified=True)
        value, login = _phone(), f"{AUTH}/otp"
    headers = _headers(user)

    saved = await client.patch(ME, json={"full_name": "A", kind: value}, headers=headers)
    assert saved.status_code == 200
    assert saved.json()[kind] == value
    assert saved.json()[f"is_{kind}_verified"] is False

    # Not verified: no code is sent and nothing reveals why.
    assert (await client.post(f"{login}/request", json={kind: value})).status_code == 204
    assert outbox == []

    assert (await client.post(f"{ME}/{kind}/verify/request", headers=headers)).status_code == 204
    assert outbox[-1][0] == value
    done = await client.post(f"{ME}/{kind}/verify", json={"code": outbox[-1][1]}, headers=headers)
    assert done.status_code == 200
    assert done.json()[f"is_{kind}_verified"] is True

    # Verified: the same identifier now signs in to the same account.
    assert (await client.post(f"{login}/request", json={kind: value})).status_code == 204
    signed_in = await client.post(f"{login}/verify", json={kind: value, "code": outbox[-1][1]})
    assert signed_in.status_code == 200


async def test_sms_login_code_cannot_verify_an_email(
    client: AsyncClient, db_session: AsyncSession, outbox: list[tuple[str, str]]
) -> None:
    # Neither identifier is verified, so both may start a sign-in.
    user = await _user(db_session, phone=_phone(), email=_email())
    await client.post(f"{AUTH}/otp/request", json={"phone": user.phone})
    resp = await client.post(
        f"{AUTH}/otp/email/verify", json={"email": user.email, "code": outbox[-1][1]}
    )
    assert resp.status_code == 401
    await db_session.refresh(user)
    assert user.is_email_verified is False


async def test_code_for_one_email_cannot_verify_another(
    client: AsyncClient, db_session: AsyncSession, outbox: list[tuple[str, str]]
) -> None:
    user = await _user(db_session, phone=_phone(), is_phone_verified=True, email=_email())
    headers = _headers(user)
    await client.post(f"{ME}/email/verify/request", headers=headers)
    code = outbox[-1][1]

    await client.patch(ME, json={"full_name": "A", "email": _email()}, headers=headers)
    resp = await client.post(f"{ME}/email/verify", json={"code": code}, headers=headers)
    assert resp.status_code == 400


async def test_change_token_cannot_be_used_with_another_destinations_code(
    client: AsyncClient, db_session: AsyncSession, outbox: list[tuple[str, str]]
) -> None:
    user = await _user(
        db_session,
        phone=_phone(),
        is_phone_verified=True,
        password_hash=hash_password("Pass12345!"),
    )
    headers = _headers(user)

    async def start(email: str) -> str:
        resp = await client.post(
            f"{ME}/email/change/request",
            json={"new_email": email, "current_password": "Pass12345!"},
            headers=headers,
        )
        return resp.json()["change_token"]

    victim_token = await start(_email())
    await start(_email())
    resp = await client.post(
        f"{ME}/email/change/verify",
        json={"change_token": victim_token, "code": outbox[-1][1]},
        headers=headers,
    )
    assert resp.status_code == 400


async def test_unverified_claim_does_not_block_the_next_person(
    client: AsyncClient, db_session: AsyncSession
) -> None:
    email = _email()
    squatter = await _user(db_session, phone=_phone(), is_phone_verified=True, email=email)
    user = await _user(db_session, phone=_phone(), is_phone_verified=True)

    resp = await client.patch(ME, json={"full_name": "A", "email": email}, headers=_headers(user))
    assert resp.status_code == 200
    await db_session.refresh(squatter)
    assert squatter.email is None


async def test_password_login_needs_a_verified_phone(
    client: AsyncClient, db_session: AsyncSession
) -> None:
    user = await _user(db_session, phone=_phone(), password_hash=hash_password("Pass12345!"))
    body = {"phone": user.phone, "password": "Pass12345!"}

    assert (await client.post(f"{AUTH}/login/password", json=body)).status_code == 403
    wrong = await client.post(f"{AUTH}/login/password", json=body | {"password": "nope"})
    assert wrong.status_code == 401

    user.is_phone_verified = True
    db_session.add(user)
    await db_session.commit()
    assert (await client.post(f"{AUTH}/login/password", json=body)).status_code == 200


async def test_password_reset_ignores_an_unverified_phone(
    client: AsyncClient, db_session: AsyncSession, outbox: list[tuple[str, str]]
) -> None:
    user = await _user(db_session, email=_email(), is_email_verified=True, phone=_phone())
    resp = await client.post(f"{AUTH}/password/reset/request", json={"phone": user.phone})
    assert resp.status_code == 204
    assert outbox == []


async def test_login_verify_rejects_unverified_email_even_with_a_valid_code(
    client: AsyncClient, db_session: AsyncSession
) -> None:
    user = await _user(db_session, phone=_phone(), is_phone_verified=True, email=_email())
    user_id = user.id
    email = user.email
    await db_session.commit()
    code = await generate_and_store_otp(
        db_session,
        user_id=user_id,
        purpose=VerificationCodePurpose.LOGIN,
        delivery_type=VerificationCodeType.EMAIL,
    )
    resp = await client.post(f"{AUTH}/otp/email/verify", json={"email": email, "code": code})
    assert resp.status_code == 401


async def test_verify_request_needs_something_to_verify(
    client: AsyncClient, db_session: AsyncSession
) -> None:
    user = await _user(db_session, phone=_phone(), is_phone_verified=True)
    headers = _headers(user)
    assert (await client.post(f"{ME}/email/verify/request", headers=headers)).status_code == 400
    assert (await client.post(f"{ME}/phone/verify/request", headers=headers)).status_code == 409
    assert (await client.post(f"{ME}/email/verify/request")).status_code == 401
    codes = await db_session.exec(
        select(VerificationCode).where(VerificationCode.user_id == user.id)
    )
    assert codes.all() == []
