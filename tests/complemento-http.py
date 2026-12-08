"""Aprovisionamiento y P120–P125 con PostgreSQL y un buzón Mailpit aislado."""

import concurrent.futures
import hashlib
import json
import re
import runpy
import subprocess
import sys
import time
from datetime import datetime, timezone
from unittest.mock import patch
from urllib.error import HTTPError
from urllib.parse import parse_qs, urlsplit
from urllib.request import Request, urlopen


app, inbox, project = sys.argv[1:]
PASSWORD = "clave-unicamente-de-prueba"
NEW_PASSWORD = "otra-clave-unicamente-de-prueba"


def request(path, status, body=None, cookie=None, *, method=None):
    method = method or ("POST" if body is not None else "GET")
    headers = {"X-Abonos-Request": "1", "Content-Type": "application/json"}
    if cookie:
        headers["Cookie"] = cookie
    data = json.dumps(body).encode() if body is not None else None
    try:
        response = urlopen(Request(app + "/api/v1" + path, data=data, headers=headers, method=method), timeout=15)
    except HTTPError as error:
        response = error
    with response:
        assert response.status in (status if isinstance(status, tuple) else (status,)), (path, response.status, status)
        assert response.headers["Cache-Control"] == "no-store"
        raw = response.read()
        return (json.loads(raw) if raw else None), response.headers, response.status


def login(email, password=PASSWORD):
    _, headers, _ = request("/auth/login", 204, {"correo": email, "clave": password})
    return headers["Set-Cookie"].split(";", 1)[0]


def mail(mail_id=None):
    path = "/messages" if mail_id is None else f"/message/{mail_id}"
    with urlopen(inbox + "/api/v1" + path, timeout=5) as response:
        return json.load(response)


def expect_token(recipient, path, previous=None):
    for _ in range(40):
        for row in mail()["messages"]:
            if not any(address["Address"] == recipient for address in row["To"]):
                continue
            message = mail(row["ID"])
            for match in re.findall(r"https?://[^\s]+", message["Text"]):
                url = urlsplit(match)
                if url.path == path:
                    params = parse_qs(url.query)
                    token = params["token"][0]
                    if token != previous:
                        assert len(token) == 43 and message["HTML"]
                        return token, params["lang"][0], message["Text"]
        time.sleep(0.2)
    raise AssertionError("No se recibió el mensaje esperado.")


def sql(statement):
    process = subprocess.run(
        ["docker", "compose", "-p", project, "exec", "-T", "-u", "postgres", "db", "psql",
         "-X", "-qAt", "-v", "ON_ERROR_STOP=1", "-U", "postgres", "-d", "abonos"],
        input=statement, text=True, capture_output=True, check=True,
    )
    return process.stdout.strip()


with (
    patch.dict("os.environ", {"COMPOSE_PROJECT_NAME": project}),
    patch.object(sys, "argv", ["scripts/crear-cuenta-inicial.py"]),
    patch("builtins.input", side_effect=[
        "Técnico", "Ficticio", "Documento de prueba", "prueba-tecnico", "1985-01-01", "NR", "tecnico@example.test",
    ]),
    patch("getpass.getpass", return_value=PASSWORD),
):
    runpy.run_path("scripts/crear-cuenta-inicial.py", run_name="__main__")
assert sql("SELECT rol || ':' || estado FROM iglesia.usuario") == "tecnico:activo"
forbidden_cli = subprocess.run(
    [sys.executable, "scripts/crear-cuenta-inicial.py", "--rol", "pastoral"], capture_output=True,
)
assert forbidden_cli.returncode == 2

tecnico = login("tecnico@example.test")
assert request("/tecnico/pastoral", 200, cookie=tecnico)[0] is None
assert request("/tecnico/pastoral/invitaciones", 200, cookie=tecnico)[0]["items"] == []
document_types, _, _ = request("/admin/catalogos/tipos-documento", 200, cookie=tecnico)
doc_type = document_types[0]["id"]
profile = {"tipo_documento_id": doc_type, "nombres": "Pastoral", "apellidos": "Ficticio", "nacimiento": "1985-01-01", "genero": "NR"}
first_pastoral = {"documento": "prueba-pastoral", "correo": "pastoral@example.test", "persona": profile, "idioma": "es"}
create_pastoral = "/tecnico/pastoral/cuentas"
request(create_pastoral, 401, first_pastoral)
request(create_pastoral, 422, {**first_pastoral, "rol": "tecnico"}, tecnico)
request(create_pastoral, 422, {**first_pastoral, "persona": {**profile, "nacimiento": "2099-01-01"}}, tecnico)
admin, _, _ = request(create_pastoral, 201, first_pastoral, tecnico)
assert admin["estado"] == "pendiente"
assert sql("SELECT rol || ':' || estado FROM iglesia.usuario WHERE correo='pastoral@example.test'") == "pastoral:pendiente"
request("/auth/login", 401, {"correo": first_pastoral["correo"], "clave": PASSWORD})
assert request("/tecnico/pastoral/invitaciones", 200, cookie=tecnico)[0]["items"] == [
    {"id": admin["id"], "correo": first_pastoral["correo"]},
]
initial_pastoral_token, _, _ = expect_token(first_pastoral["correo"], "/activar-cuenta")
request(f"/tecnico/pastoral/{admin['id']}/invitacion", 202, {"idioma": "en"}, tecnico)
pastoral_token, language, _ = expect_token(first_pastoral["correo"], "/activar-cuenta", previous=initial_pastoral_token)
assert language == "en"
request("/auth/token/activar", 400, {"token": initial_pastoral_token, "clave": PASSWORD})
request("/auth/token/activar", 204, {"token": pastoral_token, "clave": PASSWORD})
pastoral = login(first_pastoral["correo"])
assert request("/auth/sesion", 200, cookie=pastoral)[0]["rol"] == "pastoral"
assert request("/tecnico/pastoral/invitaciones", 200, cookie=tecnico)[0]["items"] == []
request(create_pastoral, 409, {**first_pastoral, "documento": "revertir-persona"}, tecnico)
assert sql("SELECT count(*) FROM iglesia.persona WHERE documento='revertir-persona'") == "0"
request(create_pastoral, 409, {**first_pastoral, "correo": "otro@example.test"}, tecnico)
request(create_pastoral, 403, first_pastoral, pastoral)

sql("""
INSERT INTO iglesia.persona(tipo_documento_id, documento, nombres, apellidos, nacimiento, genero)
SELECT id, persona.documento, 'Usuario', 'Ficticio', '1985-01-01', 'NR'
FROM iglesia.tipo_documento
CROSS JOIN (VALUES ('prueba-invitado'), ('prueba-pastoral-existente')) AS persona(documento);
""")
existing = {"documento": "prueba-pastoral-existente", "correo": "pastoral-existente@example.test"}
second_pastoral, _, _ = request(create_pastoral, 201, existing, tecnico)
request(f"/admin/usuarios/{second_pastoral['id']}/invitacion", 409, {"idioma": "es"}, pastoral)
request(f"/admin/usuarios/{second_pastoral['id']}", 403, {"rol": "pastoral", "correo": "ajeno@example.test"},
        pastoral, method="PATCH")
assert expect_token(existing["correo"], "/activar-cuenta")
assert sql("SELECT count(*) FROM iglesia.persona WHERE documento='prueba-pastoral-existente'") == "1"
assert sql("SELECT count(*) FROM iglesia.auditoria WHERE rol='tecnico' AND accion='crear_cuenta'") == "2"
assert sql("SELECT count(*) FROM iglesia.auditoria WHERE rol='tecnico' AND accion='emitir_invitacion'") == "3"
assert sql("SELECT count(*) FROM iglesia.auditoria WHERE rol='sistema' AND origen='consola' AND accion='cuenta_inicial'") == "1"
assert sql("SELECT count(*) FROM iglesia.auditoria WHERE rol='pastoral' AND accion='activar_cuenta'") == "1"

test_email = "invitado@example.test"
data = {"documento": "prueba-invitado", "correo": test_email, "rol": "operador", "idioma": "en"}
request("/admin/usuarios", 403, data, tecnico)
request("/admin/usuarios", 403, {**data, "rol": "pastoral"}, pastoral)
request("/admin/usuarios", 403, {**data, "rol": "tecnico"}, pastoral)
pastoral_fingerprint = hashlib.sha256(pastoral.split("=", 1)[1].encode()).hexdigest()
assert sql(
    "SET ROLE abonos_app; "
    f"SELECT acceso.crear_cuenta('{pastoral_fingerprint}', 'prueba-invitado', 'escala@example.test', 'tecnico', NULL) IS NULL;"
) == "t"
account, _, _ = request("/admin/usuarios", 201, data, pastoral)
assert account["estado"] == "pendiente"
first, language, text = expect_token(test_email, "/activar-cuenta")
assert language == "en" and "48 hours" in text
assert sql(
    "SELECT round(extract(epoch FROM (vence - now())) / 3600) FROM iglesia.token_cuenta t "
    "JOIN iglesia.usuario u ON u.id=t.usuario_id WHERE finalidad='activar' AND u.correo='invitado@example.test'"
) == "48"
assert sql(f"SELECT count(*) FROM iglesia.token_cuenta WHERE hash_token='{first}'") == "0"
request(f"/admin/usuarios/{account['id']}/invitacion", 202, {"idioma": "es"}, pastoral)
invitation, language, paper = expect_token(test_email, "/activar-cuenta", previous=first)
assert language == "es" and "48 horas" in paper
request("/auth/token/activar", 400, {"token": first, "clave": NEW_PASSWORD})
body = {"token": invitation, "clave": NEW_PASSWORD}
with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
    futures = [pool.submit(request, "/auth/token/activar", (204, 400), body) for _ in range(2)]
assert sorted(item.result()[2] for item in futures) == [204, 400]
previous_login = login(test_email, NEW_PASSWORD)
operador = previous_login
request("/admin/usuarios", 403, data, operador)
request(create_pastoral, 403, first_pastoral, operador)
request(f"/tecnico/pastoral/{account['id']}/invitacion", 409, {"idioma": "es"}, tecnico)
request(f"/admin/usuarios/{account['id']}", 409, {"rol": "pastoral", "correo": test_email}, pastoral, method="PATCH")
assert sql("SELECT rol FROM iglesia.usuario WHERE correo='invitado@example.test'") == "operador"
unknown, _, _ = request("/auth/solicitar-recuperacion", 202, {"correo": "ausente@example.test"})
known, _, _ = request("/auth/solicitar-recuperacion", 202, {"correo": test_email, "idioma": "en"})
assert unknown == known
reset, _, text = expect_token(test_email, "/restablecer-contrasena")
assert "30 minutes" in text
sql("UPDATE iglesia.token_cuenta SET vence=now() - interval '1 second' WHERE finalidad='recuperar'")
request("/auth/token/recuperar", 400, {"token": reset, "clave": PASSWORD})
request("/auth/solicitar-recuperacion", 202, {"correo": test_email, "idioma": "en"})
next_reset, _, _ = expect_token(test_email, "/restablecer-contrasena", previous=reset)
request("/auth/token/recuperar", 204, {"token": next_reset, "clave": PASSWORD})
request("/auth/sesion", 401, cookie=previous_login)
session_after_reset = login(test_email)
request("/auth/cambiar-clave", 400, {"actual": "incorrecta", "nueva": NEW_PASSWORD}, session_after_reset)
request("/auth/cambiar-clave", 422, {"actual": PASSWORD, "nueva": PASSWORD}, session_after_reset)
request("/auth/cambiar-clave", 204, {"actual": PASSWORD, "nueva": NEW_PASSWORD}, session_after_reset)
request("/auth/sesion", 401, cookie=session_after_reset)
operador = login(test_email, NEW_PASSWORD)
assert all(not path.get("To") or all(a["Address"] != "ausente@example.test" for a in path["To"]) for path in mail()["messages"])

domain_types, _, _ = request("/admin/menores/tipos-documento", 200, cookie=operador)
assert len(domain_types) == 1
doc_type = domain_types[0]["id"]
request("/admin/menores/solicitudes", 403, cookie=tecnico)
request("/admin/politicas-privacidad", 201, {"version": "menores-v1", "contenido": "Política ficticia."}, pastoral)
policies, _, _ = request("/admin/menores/politicas", 200, cookie=operador)
now = datetime.now(timezone.utc)
minor = {
    "documento": "menor-prueba", "nombres": "Menor", "apellidos": "Ficticio", "nacimiento": f"{now.year - 12}-01-01",
    "tipo_documento_id": doc_type, "genero": "NR", "politica_id": policies[0]["id"], "autorizada": now.isoformat(),
    "medio": "presencial", "representante_nombre": "Representante Ficticio", "representante_tipo_id": doc_type,
    "representante_documento": "representante-prueba", "representante_relacion": "madre",
    "representante_telefono": "5550100", "declaracion": "Ejemplo sintético de autorización.",
}
request("/admin/menores/solicitudes", 422, {**minor, "nacimiento": "1900-01-01"}, operador)
intake, _, _ = request("/admin/menores/solicitudes", 201, minor, operador)
rejection = {
    "resultado": "rechazado", "tipo_evidencia": "sin_evidencia", "evidencia": "Revisión sintética.",
    "constancia_escucha": "No aplicó en esta cita.", "comprobada_representacion": False, "comprobada_autorizacion": False,
}
path = f"/admin/menores/solicitudes/{intake['id']}/validacion"
request(path, 422, rejection, operador)
request(path, 200, {**rejection, "motivo_rechazo": "Faltó el documento."}, operador)
pending, _, _ = request("/admin/menores/solicitudes", 200, cookie=operador)
assert pending["items"][0]["ultimo_resultado"] == "rechazado"
assert sql("SELECT estado FROM iglesia.integrante WHERE id=(SELECT id FROM iglesia.persona WHERE documento='menor-prueba')") == "pendiente"
sql("UPDATE iglesia.validacion_menor SET fecha=now() - interval '30 days'")
candidates, _, _ = request("/admin/menores/retencion", 200, cookie=pastoral)
assert candidates[0]["solicitud_id"] == intake["id"]
request("/admin/menores/retencion", 403, cookie=operador)
second, _, _ = request("/admin/menores/solicitudes", 201, {**minor, "declaracion": "Corrección ficticia."}, operador)
assert second["id"] != intake["id"]
assert sql("SELECT count(*) FROM iglesia.persona WHERE documento='menor-prueba'") == "1"
approval = {
    "resultado": "aprobado", "tipo_evidencia": "registro_civil", "evidencia": "Constancia sintética de revisión efectiva.",
    "constancia_escucha": "Constancia sintética de escucha.", "comprobada_representacion": True, "comprobada_autorizacion": True,
}
path = f"/admin/menores/solicitudes/{second['id']}/validacion"
request(path, 422, {**approval, "tipo_evidencia": "acreditacion_representacion"}, operador)
request(path, 200, approval, operador)
request(path, 409, approval, operador)
assert sql("SELECT estado FROM iglesia.integrante WHERE id=(SELECT id FROM iglesia.persona WHERE documento='menor-prueba')") == "activo"
assert sql("SELECT count(*) FROM iglesia.auditoria WHERE rol='pastoral' AND accion='crear_cuenta'") == "1"
print("Arranque limpio: Técnico por CLI, Pastoral y Operador por invitación, permisos y auditoría verificados.")
print("Mailpit: invitación, reenvío, TTL, consumo concurrente, recuperación y revocación verificados.")
print("Menores: permisos, consentimiento, rechazo, corrección, activación y vista de retención verificados.")

target, _, _ = request("/tecnico/pastoral", 200, cookie=tecnico)
action = {"id": target["id"], "accion": "recuperar", "motivo": "Recuperación ficticia", "idioma": "en"}
request("/tecnico/pastoral", 403, action, operador)
request("/tecnico/pastoral", 200, action, tecnico)
request("/auth/sesion", 401, cookie=pastoral)
recovery, language, _ = expect_token("pastoral@example.test", "/activar-cuenta")
assert language == "en"
request("/auth/token/activar", 204, {"token": recovery, "clave": NEW_PASSWORD})
pastoral = login("pastoral@example.test", NEW_PASSWORD)
request("/tecnico/instancia", 403, cookie=pastoral)
request("/admin/auditoria", 403, cookie=tecnico)
events, _, _ = request("/admin/auditoria", 200, cookie=pastoral)
assert any(event["accion"] == "recuperar_pastoral" for event in events["items"])
print("Recuperación del último Pastoral desde la cuenta técnica verificada con Mailpit.")
