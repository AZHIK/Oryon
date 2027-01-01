from app.core.config import get_settings
from app.services.sms.base import SMSProvider, SMSSendResult
from app.services.sms.console_provider import ConsoleProvider
from app.services.sms.rodsms_provider import RodSmsProvider


def get_sms_provider() -> SMSProvider:
    settings = get_settings()
    if settings.sms_provider == "rodsms":
        return RodSmsProvider()
    return ConsoleProvider()


__all__ = ["SMSProvider", "SMSSendResult", "get_sms_provider"]
