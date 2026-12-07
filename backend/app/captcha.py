import json
from enum import StrEnum
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode
from urllib.request import Request, build_opener

from fastapi import HTTPException

from app.email_delivery import KeepProviderOrigin
from app.settings import Settings


class CaptchaAction(StrEnum):
    AUTORREGISTRO = "autorregistro"
    AUTOINSCRIPCION = "autoinscripcion"
    CONSULTA_ABONOS = "consulta_abonos"


def require_captcha(settings: Settings, token: str, action: CaptchaAction) -> None:
    if not settings.captcha_enabled:
        raise HTTPException(503, detail="captcha_no_disponible")
    if not token or len(token) > 2048:
        raise HTTPException(400, detail="captcha_invalido")
    request = Request(
        settings.captcha_verify_url,
        method="POST",
        headers={"Content-Type": "application/x-www-form-urlencoded"},
        data=urlencode({"secret": settings.captcha_secret_key, "response": token}).encode(),
    )
    try:
        with build_opener(KeepProviderOrigin()).open(request, timeout=4) as response:
            result = json.loads(response.read(16_384))
    except (HTTPError, URLError, OSError, ValueError):
        raise HTTPException(503, detail="captcha_no_disponible") from None
    if not isinstance(result, dict) or not isinstance(result.get("success"), bool):
        raise HTTPException(503, detail="captcha_no_disponible")
    errors = result.get("error-codes") or []
    if not isinstance(errors, list) or any(not isinstance(code, str) for code in errors):
        raise HTTPException(503, detail="captcha_no_disponible")
    if {"internal-error", "invalid-input-secret", "missing-input-secret"}.intersection(errors):
        raise HTTPException(503, detail="captcha_no_disponible")
    hostname = result.get("hostname")
    if result["success"] is not True or not isinstance(hostname, str) or hostname.lower() not in settings.captcha_hosts or result.get("action") != action:
        raise HTTPException(400, detail="captcha_invalido")
