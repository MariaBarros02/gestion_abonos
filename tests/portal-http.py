"""Comprobaciones de integración contra un proyecto Compose de pruebas."""

import json
import sys
from urllib.error import HTTPError
from urllib.request import Request, urlopen


base_url, stage = sys.argv[1:]


def request(path, expected=200, method="GET"):
    try:
        response = urlopen(Request(base_url + path, method=method), timeout=10)
    except HTTPError as error:
        response = error

    with response:
        body = response.read().decode()
        assert response.status == expected, (path, response.status, body)
        if path.startswith("/api/"):
            assert response.headers["Cache-Control"] == "no-store", path
            return json.loads(body)
        return body, response.headers


public = "/api/v1/public"
if stage == "empty":
    assert request("/api/health") == {"status": "ok"}
    assert request("/api/ready") == {"status": "ready"}
    html, headers = request("/")
    assert 'lang="es"' in html and "/assets/" in html
    assert "frame-ancestors 'none'" in headers["Content-Security-Policy"]
    manifest, headers = request("/manifest.webmanifest")
    assert headers.get_content_type() == "application/manifest+json"
    assert json.loads(manifest)["start_url"] == "/?lang=es"
    manifest_en, headers_en = request("/manifest-en.webmanifest")
    assert headers_en.get_content_type() == "application/manifest+json"
    assert json.loads(manifest_en)["start_url"] == "/?lang=en"
    assert "You’re offline" in request("/offline-en.html")[0]
    assert "Sin conexión" in request("/offline.html")[0]
    assert request(f"{public}/iglesia") is None
    assert request(f"{public}/eventos") == {"items": [], "siguiente_offset": None}
    assert request(f"{public}/recaudos") == {"items": [], "siguiente_offset": None}
elif stage == "populated":
    church = request(f"{public}/iglesia")
    assert church["nombre"] == "Iglesia de pruebas"
    assert church["moneda"] == "COP" and church["zona_horaria"] == "America/Bogota"
    assert church["horarios"] == ["Domingo, 9:00 a. m."]
    assert church["correo"] == "portal@example.test"
    assert "NO-PUBLICAR" not in json.dumps(church)
    events = request(f"{public}/eventos?limite=1")
    assert [event["nombre"] for event in events["items"]] == ["Jornada abierta"], events
    assert events["siguiente_offset"] == 1
    assert events["items"][0]["es_de_pago"] is True
    assert events["items"][0]["precio_publico"] == "12500.00"
    assert "meta" not in events["items"][0]
    more = request(f"{public}/eventos?limite=1&offset=1")
    assert [event["nombre"] for event in more["items"]] == ["Encuentro comunitario"], more
    assert more["siguiente_offset"] is None
    assert more["items"][0]["precio_publico"] is None
    campaigns = request(f"{public}/recaudos")
    assert [campaign["nombre"] for campaign in campaigns["items"]] == ["Campaña publicada"]
    assert set(campaigns["items"][0]) == {"id", "nombre", "descripcion"}
    assert "12345.67" not in json.dumps(campaigns)
    request(f"{public}/eventos?limite=0", 422)
    request(f"{public}/recaudos?offset=-1", 422)
    request(f"{public}/iglesia", 405, method="POST")
elif stage == "unavailable":
    assert request("/api/health") == {"status": "ok"}
    expected_error = {"detail": "Base de datos no disponible."}
    assert request("/api/ready", 503) == expected_error
    assert request(f"{public}/iglesia", 503) == expected_error
else:
    raise ValueError(stage)

print(f"HTTP verificado ({stage}).")
