"""Integración de autenticación, publicación y auditoría con datos ficticios."""

import json
import subprocess
import sys
from urllib.error import HTTPError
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
print("Identidad, permisos, publicación, políticas, auditoría y revocación verificados.")
