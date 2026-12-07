import io
import json
import os
import unittest
from dataclasses import replace
from unittest.mock import patch
from urllib.error import URLError
from urllib.parse import parse_qs

from fastapi import HTTPException

from app.captcha import CaptchaAction, require_captcha
from app.email_delivery import KeepProviderOrigin, send_account_message
from app.settings import Settings


class Response(io.BytesIO):
    status = 201


class TestIntegrations(unittest.TestCase):
    def setUp(self):
        with patch.dict(os.environ, {}, clear=True):
            self.settings = Settings.from_env()

    def test_defaults_and_production_gates(self):
        self.assertFalse(self.settings.public_query_enabled)
        self.assertFalse(self.settings.retention_purge_enabled)
        self.assertFalse(self.settings.minor_authorization_approved)
        self.assertEqual(self.settings.timezone, "America/Bogota")
        for flags in (
            {"PUBLIC_QUERY_ENABLED": "true"}, {"PUBLIC_MINOR_FINANCIAL_QUERY_ENABLED": "true"},
            {"DATA_RETENTION_PURGE_ENABLED": "true"},
            {"APP_ENV": "production", "EMAIL_PROVIDER": "mailpit", "APP_BASE_URL": "https://iglesia.example"},
        ):
            with patch.dict(os.environ, flags, clear=True), self.assertRaises(ValueError):
                Settings.from_env()

    def test_turnstile_calls_siteverify_and_checks_action_hostname(self):
        settings = replace(self.settings, captcha_enabled=True, captcha_secret_key="ficticia")
        ok = {"success": True, "hostname": "localhost", "action": "autorregistro"}
        with patch("app.captcha.build_opener") as opener:
            opener.return_value.open.return_value = Response(json.dumps(ok).encode())
            require_captcha(settings, "token-ficticio", CaptchaAction.AUTORREGISTRO)
            request = opener.return_value.open.call_args.args[0]
            self.assertEqual(request.full_url, settings.captcha_verify_url)
            self.assertEqual(parse_qs(request.data.decode()), {"secret": ["ficticia"], "response": ["token-ficticio"]})
        for result in ({**ok, "hostname": "otro.example"}, {**ok, "action": "consulta_abonos"}, {**ok, "success": False}):
            with patch("app.captcha.build_opener") as opener:
                opener.return_value.open.return_value = Response(json.dumps(result).encode())
                with self.assertRaises(HTTPException) as error:
                    require_captcha(settings, "token-ficticio", CaptchaAction.AUTORREGISTRO)
                self.assertEqual(error.exception.status_code, 400)
        with patch("app.captcha.build_opener") as opener:
            opener.return_value.open.side_effect = URLError("fallo simulado")
            with self.assertRaises(HTTPException) as error:
                require_captcha(settings, "token-ficticio", CaptchaAction.AUTORREGISTRO)
            self.assertEqual(error.exception.status_code, 503)

    def test_brevo_recipient_guard_and_rest_contract(self):
        settings = replace(
            self.settings, email_provider="brevo", email_test_recipient="qa@example.test",
            brevo_api_key="clave-ficticia", email_reply_to="soporte@example.test",
        )
        with patch("app.email_delivery.build_opener") as opener:
            self.assertFalse(send_account_message(settings, "ajeno@example.test", "activar", "es", "token-ficticio", None))
            opener.assert_not_called()
            opener.return_value.open.return_value = Response()
            self.assertTrue(send_account_message(settings, "qa@example.test", "recuperar", "en", "token-ficticio", "Iglesia"))
            request = opener.return_value.open.call_args.args[0]
            body = json.loads(request.data)
            self.assertEqual(request.full_url, "https://api.brevo.com/v3/smtp/email")
            self.assertEqual(request.get_header("Api-key"), "clave-ficticia")
            self.assertEqual(body["to"], [{"email": "qa@example.test"}])
            self.assertEqual(body["replyTo"], {"email": "soporte@example.test"})
            self.assertIn("30 minutes", body["textContent"])
            self.assertIn("/restablecer-contrasena?", body["htmlContent"])
        self.assertIsNone(KeepProviderOrigin().redirect_request(None, None, 302, "", {}, "https://otro.example"))

    @patch("app.email_delivery.time.sleep")
    @patch("app.email_delivery.build_opener")
    def test_brevo_transient_retry_is_limited(self, opener, wait):
        settings = replace(self.settings, email_provider="brevo", email_test_recipient="qa@example.test")
        opener.return_value.open.side_effect = URLError("simulado")
        self.assertFalse(send_account_message(settings, "qa@example.test", "activar", "es", "token-ficticio", None))
        self.assertEqual(opener.return_value.open.call_count, 3)
        self.assertEqual(wait.call_count, 2)


if __name__ == "__main__":
    unittest.main()
