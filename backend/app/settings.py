import os
from dataclasses import dataclass, field
from urllib.parse import urlsplit
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError


def flag(name: str, default: bool = False) -> bool:
    value = os.getenv(name, str(default)).strip().lower()
    if value not in {"true", "false"}:
        raise ValueError(f"{name} debe ser true o false.")
    return value == "true"


def positive_int(name: str, default: int) -> int:
    value = int(os.getenv(name, str(default)))
    if value <= 0:
        raise ValueError(f"{name} debe ser un entero positivo.")
    return value


@dataclass(frozen=True)
class Settings:
    environment: str
    base_url: str
    email_provider: str
    brevo_api_url: str
    brevo_api_key: str = field(repr=False)
    email_from: str
    email_from_name: str
    email_reply_to: str
    email_test_recipient: str
    invitation_hours: int
    recovery_minutes: int
    captcha_enabled: bool
    captcha_site_key: str
    captcha_secret_key: str = field(repr=False)
    captcha_verify_url: str
    captcha_hosts: frozenset[str]
    public_query_enabled: bool
    retention_approved: bool
    retention_purge_enabled: bool
    minor_authorization_approved: bool
    timezone: str
    minor_age: int
    minor_pending_days: int
    minor_rejected_days: int

    @classmethod
    def from_env(cls):
        environment = os.getenv("APP_ENV", "development").strip().lower()
        if environment not in {"development", "qa", "production"}:
            raise ValueError("APP_ENV debe ser development, qa o production.")
        base_url = os.getenv("APP_BASE_URL", "http://localhost:3000").rstrip("/")
        url = urlsplit(base_url)
        valid_local_http = environment == "development" and url.hostname in {"localhost", "127.0.0.1", "::1"}
        if (
            (url.scheme != "https" and not (url.scheme == "http" and valid_local_http))
            or not url.hostname or url.username is not None or url.password is not None
            or url.path or url.query or url.fragment
        ):
            raise ValueError("APP_BASE_URL debe ser un origen HTTPS válido (HTTP solo en desarrollo local).")

        provider = os.getenv("EMAIL_PROVIDER", "disabled").strip().lower()
        if provider not in {"disabled", "brevo", "mailpit"}:
            raise ValueError("EMAIL_PROVIDER debe ser disabled, brevo o mailpit.")
        if environment == "production" and provider == "mailpit":
            raise ValueError("Mailpit solo está permitido fuera de producción.")
        brevo_url = os.getenv("BREVO_API_URL", "https://api.brevo.com/v3").rstrip("/")
        if brevo_url != "https://api.brevo.com/v3":
            raise ValueError("BREVO_API_URL debe apuntar al endpoint HTTPS de Brevo.")
        brevo_key = os.getenv("BREVO_API_KEY", "")
        email_from = os.getenv("EMAIL_FROM", "")
        test_recipient = os.getenv("EMAIL_TEST_RECIPIENT", "").strip().lower()
        if provider == "brevo" and (not brevo_key or not email_from):
            raise ValueError("Brevo requiere BREVO_API_KEY y EMAIL_FROM.")
        if provider == "brevo" and environment != "production" and not test_recipient:
            raise ValueError("Configura EMAIL_TEST_RECIPIENT para usar Brevo en desarrollo o QA.")

        if os.getenv("CAPTCHA_PROVIDER", "cloudflare_turnstile") != "cloudflare_turnstile":
            raise ValueError("CAPTCHA_PROVIDER debe ser cloudflare_turnstile.")
        captcha_enabled = flag("CAPTCHA_ENABLED")
        captcha_site_key = os.getenv("CAPTCHA_SITE_KEY", "")
        captcha_secret = os.getenv("CAPTCHA_SECRET_KEY", "")
        captcha_url = os.getenv("CAPTCHA_VERIFY_URL", "https://challenges.cloudflare.com/turnstile/v0/siteverify")
        if captcha_url != "https://challenges.cloudflare.com/turnstile/v0/siteverify":
            raise ValueError("CAPTCHA_VERIFY_URL debe apuntar al endpoint HTTPS de Turnstile.")
        default_hosts = "localhost,127.0.0.1" if environment == "development" else (url.hostname or "")
        allowed_hosts = os.getenv("CAPTCHA_ALLOWED_HOSTS") or default_hosts
        hosts = frozenset(part.strip().lower() for part in allowed_hosts.split(",") if part.strip())
        if captcha_enabled and not (captcha_site_key and captcha_secret and hosts):
            raise ValueError("Turnstile requiere claves y dominios autorizados.")
        if captcha_enabled and environment == "production" and hosts.intersection({"localhost", "127.0.0.1", "::1"}):
            raise ValueError("Turnstile de producción requiere dominios propios de ese ambiente.")
        if captcha_enabled and environment == "production" and any(
            "00000000000000" in key for key in (captcha_site_key, captcha_secret)
        ):
            raise ValueError("Turnstile de producción requiere credenciales reales.")

        public_query = flag("PUBLIC_QUERY_ENABLED")
        if public_query and (not captcha_enabled or not flag("PUBLIC_QUERY_PRIVACY_APPROVED")):
            raise ValueError("La consulta financiera pública requiere CAPTCHA y aprobación de privacidad.")
        if flag("PUBLIC_MINOR_FINANCIAL_QUERY_ENABLED"):
            raise ValueError("La consulta financiera pública de menores permanece deshabilitada.")
        retention_approved = flag("DATA_RETENTION_POLICY_APPROVED")
        retention_purge = flag("DATA_RETENTION_PURGE_ENABLED")
        if retention_purge:
            raise ValueError("La depuración requiere el flujo de retención verificado antes de habilitarse.")
        invitation_hours = positive_int("INVITATION_TOKEN_TTL_HOURS", 48)
        recovery_minutes = positive_int("PASSWORD_RESET_TOKEN_TTL_MINUTES", 30)
        if invitation_hours > 168 or recovery_minutes > 10_080:
            raise ValueError("La vigencia de los tokens no puede superar siete días.")
        timezone = os.getenv("APP_TIMEZONE", "America/Bogota")
        try:
            ZoneInfo(timezone)
        except ZoneInfoNotFoundError:
            raise ValueError("APP_TIMEZONE debe ser una zona IANA válida.") from None
        return cls(
            environment, base_url, provider, brevo_url, brevo_key,
            email_from or "no-responder@iglesia.example",
            os.getenv("EMAIL_FROM_NAME", "").strip(),
            os.getenv("EMAIL_REPLY_TO", "").strip(), test_recipient,
            invitation_hours, recovery_minutes,
            captcha_enabled, captcha_site_key, captcha_secret, captcha_url, hosts,
            public_query, retention_approved, retention_purge,
            flag("MINOR_AUTHORIZATION_APPROVED"), timezone,
            positive_int("MINOR_AGE_LIMIT", 18),
            positive_int("MINOR_PENDING_RETENTION_DAYS", 30),
            positive_int("MINOR_REJECTED_RETENTION_DAYS", 30),
        )
