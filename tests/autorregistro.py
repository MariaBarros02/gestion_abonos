"""Contrato HTTP de autorregistro con Siteverify simulado y PostgreSQL real."""

import asyncio
from concurrent.futures import ThreadPoolExecutor
from dataclasses import replace
from types import SimpleNamespace
from unittest.mock import patch

from fastapi import HTTPException, Request

from app.main import app, lifespan
from app.self_registration import Registration, register


async def verify():
    async with lifespan(app):
        app.state.settings = replace(app.state.settings, captcha_enabled=True)
        payload = {
            "tipo_documento_id": 1, "documento": "000999-sintetico", "nombres": "Registro", "apellidos": "Ficticio",
            "nacimiento": "1980-01-01", "genero": "NR", "politica_id": 2, "acepta": True, "captcha": "ficticio",
        }
        request = Request({"type": "http", "method": "POST", "headers": [(b"x-abonos-request", b"1")], "app": app})
        code = "A" * 32
        minor_code = "B" * 32
        event_code = "C" * 32

        def send(expected, **changes):
            try:
                result = register(Registration.model_validate({**payload, "codigo": code, **changes}), request)
            except HTTPException as error:
                result = error.detail
            assert result == expected, result

        from app import captcha
        import json

        siteverify = SimpleNamespace(
            read=lambda _: json.dumps({"success": True, "hostname": "localhost", "action": "autorregistro"}).encode(),
        )
        with patch.object(captcha, "build_opener") as opener:
            opener.return_value.open.return_value.__enter__.return_value = siteverify
            send("codigo_invalido", codigo=event_code)
            send("fecha_invalida", nacimiento="2099-01-01")
            send({"estado": "activo"})
            send("codigo_invalido", documento="otro-no-registrado")
            send("registro_no_disponible", codigo=minor_code)
            juvenile = {"codigo": minor_code, "nacimiento": "2021-01-01"}
            send("representante_requerido", **juvenile)
            send({"estado": "pendiente"}, **juvenile, documento="menor-registro-ficticio", representante={
                "tipo_documento_id": 1, "nombre": "Representante ficticio", "documento": "ficticio-representante",
                "relacion": "madre", "telefono": "5550100", "declaracion": "Declaración de prueba.",
            })

            parallel_code = "D" * 32
            def signup(number):
                try:
                    return register(Registration.model_validate({
                        **payload, "codigo": parallel_code, "documento": f"registro-concurrente-{number}",
                    }), request)["estado"]
                except HTTPException as error:
                    return error.detail

            with ThreadPoolExecutor(max_workers=2) as pool:
                assert sorted(pool.map(signup, [1, 2])) == ["activo", "codigo_invalido"]
    print("Autorregistro: CAPTCHA simulado, menores, duplicados, vínculo de código y último uso concurrente verificados.")


asyncio.run(verify())
