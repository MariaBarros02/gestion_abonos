import html
import json
import logging
import smtplib
import time
from email.message import EmailMessage
from email.utils import formataddr
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode
from urllib.request import HTTPRedirectHandler, Request, build_opener

from app.settings import Settings


logger = logging.getLogger(__name__)

COPY = {
    "es": {
        "activar": ("Activa tu cuenta", "Crea la contraseña de tu cuenta administrativa.", "Activar cuenta"),
        "recuperar": ("Restablece tu contraseña", "Usa este enlace para configurar una contraseña nueva.", "Restablecer contraseña"),
        "ignore": "Si no esperabas este correo, puedes ignorarlo.",
        "validity": "El enlace vence en {duration}.",
        "hours": "{count} horas",
        "minutes": "{count} minutos",
        "sender": "Portal de la iglesia",
    },
    "en": {
        "activar": ("Activate your account", "Create a password for your staff account.", "Activate account"),
        "recuperar": ("Reset your password", "Use this link to set a new password.", "Reset password"),
        "ignore": "If you weren't expecting this email, you can ignore it.",
        "validity": "The link expires in {duration}.",
        "hours": "{count} hours",
        "minutes": "{count} minutes",
        "sender": "Church portal",
    },
}
PATHS = {"activar": "activar-cuenta", "recuperar": "restablecer-contrasena"}


class KeepProviderOrigin(HTTPRedirectHandler):
    def redirect_request(self, request, response, code, message, headers, new_url):
        # Do not forward a credential header to redirects.
        return None


def send_account_message(
    settings: Settings, recipient: str, purpose: str, language: str, token: str, institution: str | None,
) -> bool:
    if settings.email_provider == "disabled":
        return False
    if settings.email_provider == "brevo" and settings.environment != "production" and recipient.lower() != settings.email_test_recipient:
        logger.warning("Correo transaccional omitido por la lista de destinatarios del ambiente.")
        return False

    copy = COPY[language]
    subject, introduction, button = copy[purpose]
    duration = (
        copy["hours"].format(count=settings.invitation_hours)
        if purpose == "activar" else copy["minutes"].format(count=settings.recovery_minutes)
    )
    url = f"{settings.base_url}/{PATHS[purpose]}?{urlencode({'token': token, 'lang': language})}"
    validity = copy["validity"].format(duration=duration)
    text = f"{introduction}\n\n{button}: {url}\n\n{validity}\n{copy['ignore']}\n"
    body = (
        f'<p>{html.escape(introduction)}</p><p><a href="{html.escape(url)}">'
        f"{html.escape(button)}</a></p><p>{html.escape(validity)}</p><p>{html.escape(copy['ignore'])}</p>"
    )
    sender_name = settings.email_from_name or institution or copy["sender"]

    for attempt in range(3):
        try:
            if settings.email_provider == "mailpit":
                message = EmailMessage()
                message["Subject"] = subject
                message["From"] = formataddr((sender_name, settings.email_from))
                message["To"] = recipient
                if settings.email_reply_to:
                    message["Reply-To"] = settings.email_reply_to
                message.set_content(text)
                message.add_alternative(body, subtype="html")
                with smtplib.SMTP("mailpit", 1025, timeout=4) as smtp:
                    smtp.send_message(message)
            else:
                payload = {
                    "sender": {"email": settings.email_from, "name": sender_name},
                    "to": [{"email": recipient}], "subject": subject, "textContent": text, "htmlContent": body,
                }
                if settings.email_reply_to:
                    payload["replyTo"] = {"email": settings.email_reply_to}
                request = Request(
                    settings.brevo_api_url + "/smtp/email",
                    method="POST",
                    headers={"api-key": settings.brevo_api_key, "Content-Type": "application/json"},
                    data=json.dumps(payload, ensure_ascii=False).encode("utf-8"),
                )
                with build_opener(KeepProviderOrigin()).open(request, timeout=4) as response:
                    if response.status != 201:
                        logger.warning("Brevo respondió con un estado de envío inesperado.")
                        return False
            return True
        except HTTPError as error:
            with error:
                transient = error.code == 429 or error.code >= 500
                wait = error.headers.get("Retry-After", "")
                try:
                    delay = int(wait)
                except ValueError:
                    delay = 2**attempt
                if not transient or delay > 15:
                    break
        except smtplib.SMTPResponseException as error:
            if not 400 <= error.smtp_code < 500:
                break
            delay = 2**attempt
        except (URLError, OSError, smtplib.SMTPException):
            delay = 2**attempt
        if attempt < 2:
            time.sleep(max(0, delay))
    logger.warning("Falló el envío de correo transaccional (%s).", settings.email_provider)
    return False
