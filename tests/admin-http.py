"""Integración de autenticación, publicación y auditoría con datos ficticios."""

import json
import subprocess
import sys
from datetime import datetime, timedelta, timezone
from urllib.error import HTTPError
from zipfile import ZipFile
from io import BytesIO
from urllib.request import Request, urlopen


base_url, project = sys.argv[1:]
API = "/api/v1"
TEST_PASSWORD = "clave-unicamente-de-prueba"


def request(path, expected, *, method="GET", body=None, cookie=None, csrf=False):
    headers = {}
    if csrf:
        headers["X-Abonos-Request"] = "1"
    if cookie:
        headers["Cookie"] = cookie
    if body is not None:
        headers["Content-Type"] = "application/json"
    data = None if body is None else json.dumps(body).encode()
    try:
        response = urlopen(Request(base_url + API + path, data=data, headers=headers, method=method), timeout=10)
    except HTTPError as error:
        response = error
    with response:
        assert response.status == expected, (path, response.status, expected)
        assert response.headers["Cache-Control"] == "no-store", path
        body = response.read()
        return (json.loads(body) if body else None), response.headers


def login(role):
    _, headers = request(
        "/auth/login", 204, method="POST", csrf=True,
        body={"correo": f"{role}@example.test", "clave": TEST_PASSWORD},
    )
    cookie = headers["Set-Cookie"]
    assert "HttpOnly" in cookie and "SameSite=strict" in cookie
    return cookie.split(";", 1)[0]


request("/admin/auditoria", 401)
request("/auth/login", 403, method="POST", body={"correo": "pastoral@example.test", "clave": TEST_PASSWORD})
invalid, _ = request(
    "/auth/login", 401, method="POST", csrf=True,
    body={"correo": "ajeno@example.test", "clave": TEST_PASSWORD},
)
wrong, _ = request(
    "/auth/login", 401, method="POST", csrf=True,
    body={"correo": "pastoral@example.test", "clave": "incorrecta"},
)
assert invalid == wrong
raw_password = "prueba-valor-secreto" * 20
bad_request, _ = request(
    "/auth/login", 422, method="POST", csrf=True,
    body={"correo": "pastoral@example.test", "clave": raw_password},
)
assert raw_password not in json.dumps(bad_request)
for role in ("operador", "tecnico"):
    unauthorized = login(role)
    identity, _ = request("/auth/sesion", 200, cookie=unauthorized)
    assert identity["rol"] == role
    request("/admin/auditoria", 403, cookie=unauthorized)
    request("/admin/politicas-privacidad", 403, method="POST", cookie=unauthorized, csrf=True,
            body={"version": "denegada", "contenido": "Texto de prueba."})
    request("/admin/publicaciones/eventos", 403, cookie=unauthorized)
    request("/admin/publicaciones/eventos/1", 403, method="PATCH", cookie=unauthorized, csrf=True,
            body={"publico": True, "publicado": True})

pastoral = login("pastoral")
technical = login("tecnico")
operator = login("operador")
for area in ("instancia", "pastoral", "infraestructura", "respaldos"):
    request(f"/tecnico/{area}", 401)
    request(f"/tecnico/{area}", 403, cookie=pastoral)
    request(f"/tecnico/{area}", 403, cookie=operator)
    request(f"/tecnico/{area}", 200, cookie=technical)

settings, _ = request("/tecnico/instancia", 200, cookie=technical)
regional = {**settings, "locale": "en-CO"}
request("/tecnico/instancia", 403, method="PUT", cookie=technical, body=regional)
request("/tecnico/instancia", 200, method="PUT", cookie=technical, csrf=True, body=regional)
assert request("/public/iglesia", 200)[0]["locale"] == "en-CO"
assert request("/public/iglesia", 200)[0]["nombre"] == "Iglesia de pruebas"
request("/tecnico/instancia", 422, method="PUT", cookie=technical, csrf=True,
        body={**regional, "zona_horaria": "No/Existe"})
request("/tecnico/instancia", 409, method="PUT", cookie=technical, csrf=True,
        body={**regional, "moneda": "USD"})
request("/tecnico/instancia", 200, method="PUT", cookie=technical, csrf=True, body=settings)

for name in ("ministerios", "categorias", "medios-pago"):
    request(f"/admin/catalogos/{name}", 403, cookie=technical)
    request(f"/admin/catalogos/{name}", 201, method="POST", cookie=pastoral, csrf=True,
            body={"nombre": f"Prueba {name}", "activo": True})
documents = "/admin/catalogos/tipos-documento"
request(documents, 403, cookie=pastoral)
document, _ = request(documents, 201, method="POST", cookie=technical, csrf=True,
                      body={"nombre": "Otro documento", "activo": True})
request(documents, 409, method="POST", cookie=technical, csrf=True,
        body={"nombre": "OTRO DOCUMENTO", "activo": True})
request(f"{documents}/{document['id']}", 200, method="PUT", cookie=technical, csrf=True,
        body={"nombre": "Documento histórico", "activo": False})
changed, _ = request(documents, 200, cookie=technical)
assert {"id": document["id"], "nombre": "Documento histórico", "activo": False} in changed

drill = {"inicio": "2024-02-01T18:30:00Z", "fin": "2024-02-01T19:30:00Z", "resultado": "exito"}
request("/tecnico/respaldos/ensayos", 403, method="POST", cookie=operator, csrf=True, body=drill)
request("/tecnico/respaldos/ensayos", 422, method="POST", cookie=technical, csrf=True,
        body={**drill, "inicio": drill["fin"], "fin": drill["inicio"]})
restored, _ = request("/tecnico/respaldos/ensayos", 201, method="POST", cookie=technical, csrf=True, body=drill)
backups, _ = request("/tecnico/respaldos", 200, cookie=technical)
assert any(item["id"] == restored["id"] and item["tipo"] == "restauracion" for item in backups["items"])
target, _ = request("/tecnico/pastoral", 200, cookie=technical)
assert target["correo"] == "pastoral@example.test"
request("/tecnico/pastoral", 409, method="POST", cookie=technical, csrf=True,
        body={"id": target["id"] + 100, "accion": "desactivar", "motivo": "Prueba controlada"})

public_church, _ = request("/public/iglesia", 200)
editable = ("nombre", "direccion", "correo", "telefono", "horarios", "color_principal", "color_secundario")
previous = {key: public_church[key] for key in editable}
church = {**previous, "nombre": "Iglesia institucional ficticia", "horarios": ["Sábado, 9:00"],
          "color_principal": "#123A34", "color_secundario": "#267e68"}
request("/admin/institucion", 403, method="PUT", cookie=technical, csrf=True, body=church)
request("/admin/institucion", 403, method="PUT", cookie=operator, csrf=True, body=church)
request("/admin/institucion", 200, method="PUT", cookie=pastoral, csrf=True, body=church)
public_church, _ = request("/public/iglesia", 200)
assert all(public_church[key] == church[key] for key in editable)
assert public_church["moneda"] == settings["moneda"] and public_church["zona_horaria"] == settings["zona_horaria"]
assert "NO-PUBLICAR" not in json.dumps(public_church)
request("/admin/institucion/logo", 422, method="PUT", cookie=pastoral, csrf=True, body={"datos": "PHN2Zz4="})
pixel = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII="
request("/admin/institucion/logo", 204, method="PUT", cookie=pastoral, csrf=True, body={"datos": pixel})
assert request("/public/iglesia", 200)[0]["logo_url"] == "/api/v1/public/logo"
with urlopen(base_url + "/api/v1/public/logo", timeout=10) as response:
    assert response.headers.get_content_type() == "image/png"
    assert response.headers["X-Content-Type-Options"] == "nosniff"
    assert response.read().startswith(bytes.fromhex("89504e470d0a1a0a"))
request("/admin/institucion/logo", 204, method="PUT", cookie=pastoral, csrf=True, body={"datos": None})
assert request("/public/iglesia", 200)[0]["logo_url"] is None
request("/admin/institucion", 200, method="PUT", cookie=pastoral, csrf=True, body=previous)

accounts, _ = request("/admin/usuarios?q=prueba-operador", 200, cookie=pastoral)
account, = accounts["items"]
assert account["rol"] == "operador"
operator_path = f"/admin/usuarios/{account['id']}"
change = {"correo": account["correo"], "cargo": "+Ejemplo de prueba", "rol": account["rol"]}
request(operator_path, 403, method="PATCH", cookie=operator, csrf=True, body=change)
request(operator_path, 204, method="PATCH", cookie=pastoral, csrf=True, body=change)
pastoral_path = f"/admin/usuarios/{target['id']}"
request(pastoral_path, 409, method="PATCH", cookie=pastoral, csrf=True,
        body={"correo": target["correo"], "rol": "pastoral", "estado": "desactivado", "motivo": "Prueba"})
with urlopen(Request(base_url + "/api/v1/admin/usuarios/exportacion?q=prueba-operador",
                     headers={"Cookie": pastoral}), timeout=10) as response:
    assert response.headers.get_content_type() == "text/csv"
    assert "'+Ejemplo de prueba" in response.read().decode("utf-8-sig")
request("/admin/usuarios/exportacion", 403, cookie=operator)
request(operator_path, 204, method="PATCH", cookie=pastoral, csrf=True,
        body={**change, "estado": "suspendido", "motivo": "Prueba de revocación"})
request("/auth/sesion", 401, cookie=operator)
request(operator_path, 204, method="PATCH", cookie=pastoral, csrf=True,
        body={**change, "estado": "activo", "motivo": "Prueba de reactivación"})

publication, _ = request("/admin/publicaciones/eventos", 200, cookie=pastoral)
event, = [item for item in publication["items"] if item["nombre"] == "Evento sin publicar"]
path = f"/admin/publicaciones/eventos/{event['id']}"
request(path, 403, method="PATCH", cookie=pastoral, body={"publico": False, "publicado": False})
request(path, 409, method="PATCH", cookie=pastoral, csrf=True,
        body={"publico": False, "publicado": True})
request(path, 200, method="PATCH", cookie=pastoral, csrf=True,
        body={"publico": True, "publicado": True})

visible, _ = request("/public/eventos", 200)
assert sum(item["id"] == event["id"] for item in visible["items"]) == 1
audit, _ = request("/admin/auditoria", 200, cookie=pastoral)
entry, = [item for item in audit["items"] if item["accion"] == "cambiar_publicacion"]
assert entry["antes"]["publicado"] is False
assert entry["despues"] == {"publico": True, "publicado": True}
assert TEST_PASSWORD not in json.dumps(audit) and pastoral not in json.dumps(audit)
request(path, 200, method="PATCH", cookie=pastoral, csrf=True,
        body={"publico": True, "publicado": False})

assert request("/public/politica-privacidad", 200)[0] is None
for version in ("v1", "v2"):
    request("/admin/politicas-privacidad", 201, method="POST", cookie=pastoral, csrf=True,
            body={"version": version, "contenido": f"Política de prueba {version}."})
request("/admin/politicas-privacidad", 409, method="POST", cookie=pastoral, csrf=True,
        body={"version": "v1", "contenido": "Sobrescritura de prueba."})
policy, _ = request("/public/politica-privacidad", 200)
assert policy["version"] == "v2" and "autor_id" not in policy
history, _ = request("/admin/politicas-privacidad", 200, cookie=pastoral)
assert [(item["version"], item["contenido"]) for item in history["items"]] == [
    ("v2", "Política de prueba v2."), ("v1", "Política de prueba v1."),
]

operator = login("operador")
profile, _ = request("/admin/integrantes/catalogos", 200, cookie=operator)
document_type = next(item["id"] for item in profile if item["tipo"] == "documento" and item["activo"])
ministry = next(item["id"] for item in profile if item["tipo"] == "ministerio" and item["activo"])
member_data = {
    "tipo_documento_id": document_type, "documento": "0001122300", "nombres": "Miembro Ficticio",
    "apellidos": '=1+2', "nacimiento": "1985-02-01", "genero": "NR",
    "politica_id": history["items"][0]["id"], "medio": "presencial", "ministerio_ids": [ministry],
}
request("/admin/integrantes", 403, cookie=technical)
request("/admin/integrantes", 403, method="POST", cookie=technical, csrf=True, body=member_data)
added, _ = request("/admin/integrantes", 201, method="POST", cookie=operator, csrf=True, body=member_data)
request("/admin/integrantes", 409, method="POST", cookie=operator, csrf=True, body=member_data)
request("/admin/integrantes", 409, method="POST", cookie=operator, csrf=True,
        body={**member_data, "documento": "menor-ficticio", "nacimiento": "2020-01-01"})
matches, _ = request(f"/admin/integrantes?q=00011223&mes=2&edad_min=18&ministerio={ministry}", 200, cookie=operator)
record, = matches["items"]
assert record["id"] == added["id"] and record["documento"] == "0001122300"
assert record["registrado"] and record["edad"] > 18
request("/admin/integrantes?mes=13", 422, cookie=operator)
request("/admin/integrantes?edad_min=60&edad_max=20", 422, cookie=operator)
member_path = f"/admin/integrantes/{record['id']}"
request(member_path, 200, method="PUT", cookie=operator, csrf=True, body={**member_data, "telefono": "555 0100"})
request(member_path + "/estado", 204, method="PATCH", cookie=operator, csrf=True,
        body={"estado": "inactivo", "motivo": "Prueba"})
request(member_path + "/estado", 403, method="PATCH", cookie=operator, csrf=True,
        body={"estado": "activo", "motivo": "Prueba"})
request(member_path + "/estado", 204, method="PATCH", cookie=pastoral, csrf=True,
        body={"estado": "activo", "motivo": "Prueba"})
xlsx = "/admin/integrantes/exportacion?columnas=documento,apellidos&q=00011223"
request(xlsx, 403, cookie=operator)
with urlopen(Request(base_url + API + xlsx, headers={"Cookie": pastoral}), timeout=10) as response:
    assert response.headers.get_content_type().endswith("spreadsheetml.sheet")
    with ZipFile(BytesIO(response.read())) as workbook:
        sheet = workbook.read("xl/worksheets/sheet1.xml")
        assert b"0001122300" in sheet and b"=1+2" in sheet and b"<f>" not in sheet and b"consentimiento" not in sheet
request(member_path + "/retirar-consentimiento", 403, method="POST", cookie=operator, csrf=True,
        body={"medio": "presencial", "motivo": "Solicitud de prueba"})
request(member_path + "/retirar-consentimiento", 204, method="POST", cookie=pastoral, csrf=True,
        body={"medio": "presencial", "motivo": "Solicitud de prueba"})
request(member_path + "/estado", 404, method="PATCH", cookie=pastoral, csrf=True,
        body={"estado": "activo", "motivo": "Prueba"})
assert request("/admin/integrantes?q=00011223", 200, cookie=pastoral)[0]["items"] == []

now = datetime.now(timezone.utc)
dates = {"inicio": (now - timedelta(minutes=1)).isoformat(), "fin": (now + timedelta(days=1)).isoformat(), "limite": 2}
request("/admin/codigos", 403, cookie=technical)
request("/admin/codigos", 403, method="POST", csrf=True, cookie=operator, body=dates)
request("/admin/codigos", 422, method="POST", csrf=True, cookie=pastoral, body={**dates, "fin": dates["inicio"]})
register_code, _ = request("/admin/codigos", 201, method="POST", csrf=True, cookie=pastoral, body=dates)
event_code, _ = request("/admin/codigos", 201, method="POST", csrf=True, cookie=pastoral,
                        body={**dates, "evento_id": event["id"]})
assert register_code["codigo"] in register_code["enlace"] and event_code["enlace"] is None
listed, _ = request("/admin/codigos", 200, cookie=pastoral)
assert register_code["codigo"] not in json.dumps(listed) and event_code["codigo"] not in json.dumps(listed)
request(f"/admin/codigos/{register_code['id']}/revocacion", 204, method="PATCH", csrf=True, cookie=pastoral,
        body={"motivo": "Fin de la prueba"})
configuration, _ = request("/public/registro", 200)
assert not configuration["habilitado"] and configuration["sitio"] is None
request("/public/registro", 503, method="POST", csrf=True, body={
    **member_data, "acepta": True, "codigo": register_code["codigo"], "captcha": "token-ficticio",
})

request("/auth/logout", 403, method="POST", cookie=pastoral)
request("/auth/logout", 204, method="POST", cookie=pastoral, csrf=True)
request("/auth/sesion", 401, cookie=pastoral)

pastoral = login("pastoral")
subprocess.run(
    ["docker", "compose", "-p", project, "exec", "-T", "-u", "postgres", "db",
     "psql", "-X", "-v", "ON_ERROR_STOP=1", "-U", "postgres", "-d", "abonos", "-c",
     "UPDATE iglesia.usuario SET estado='suspendido' WHERE rol='pastoral'"],
    check=True, stdout=subprocess.DEVNULL,
)
request("/auth/sesion", 401, cookie=pastoral)
request("/tecnico/pastoral", 200, method="POST", cookie=technical, csrf=True,
        body={"id": target["id"], "accion": "desactivar", "motivo": "Prueba controlada"})
assert request("/tecnico/pastoral", 200, cookie=technical)[0]["estado"] == "desactivado"
print("Panel técnico, identidad, permisos, publicación, políticas, auditoría y revocación verificados.")
