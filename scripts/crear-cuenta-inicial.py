"""Crea la primera cuenta de un rol desde la consola del administrador de Docker."""

import argparse
import base64
import json
import re
import subprocess
import sys
import warnings
from datetime import date
from getpass import GetPassWarning, getpass
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
from app.passwords import hash_password


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rol", choices=("pastoral", "tecnico"), default="pastoral")
    role = parser.parse_args().rol
    role_name = "pastoral" if role == "pastoral" else "técnica"
    print(f"Primera cuenta {role_name}")
    data = {
        "rol": role,
        "nombres": input("Nombres: ").strip(),
        "apellidos": input("Apellidos: ").strip(),
        "tipo": input("Tipo de documento: ").strip(),
        "documento": input("Número de documento: ").strip(),
        "nacimiento": date.fromisoformat(input("Fecha de nacimiento (YYYY-MM-DD): ")).isoformat(),
        "genero": input("Género (F/M/NR): ").strip().upper(),
        "correo": input("Correo: ").strip().lower(),
    }
    if not all(data.values()) or data["genero"] not in {"F", "M", "NR"}:
        raise SystemExit("Completa los datos de la cuenta.")
    if len(data["correo"]) > 254 or not re.fullmatch(r"[^@\s]+@[^@\s]+", data["correo"]):
        raise SystemExit("Correo inválido.")
    try:
        with warnings.catch_warnings():
            warnings.simplefilter("error", GetPassWarning)
            password = getpass("Contraseña (12 a 128 caracteres): ")
            if not 12 <= len(password) <= 128 or password != getpass("Confirma la contraseña: "):
                raise SystemExit("La contraseña no cumple la longitud o no coincide.")
    except GetPassWarning:
        raise SystemExit("Ejecuta el script en una terminal interactiva que pueda ocultar la contraseña.") from None
    data["hash"] = hash_password(password)
    # Base64 keeps user input and backslashes out of the SQL grammar.
    payload = base64.b64encode(json.dumps(data).encode()).decode()
    command = ["docker", "compose", "exec", "-T", "-u", "postgres", "db",
               "psql", "-X", "-q", "-v", "ON_ERROR_STOP=1", "-U", "postgres", "-d", "abonos"]
    subprocess.run(command, cwd=Path(__file__).resolve().parents[1], check=True, text=True, input=f"""
BEGIN;
\\set VERBOSITY terse
CREATE TEMP TABLE aprovisionamiento (valor text) ON COMMIT DROP;
COPY aprovisionamiento (valor) FROM STDIN;
{payload}
\\.
LOCK TABLE iglesia.usuario IN SHARE ROW EXCLUSIVE MODE;
DO $bootstrap$
DECLARE
    datos jsonb := convert_from(decode((SELECT valor FROM aprovisionamiento), 'base64'), 'UTF8')::jsonb;
    tipo bigint;
    persona bigint;
    cuenta bigint;
BEGIN
    IF EXISTS (SELECT 1 FROM iglesia.usuario WHERE rol = datos->>'rol') THEN
        RAISE EXCEPTION 'El rol % ya tiene una cuenta en la instancia', datos->>'rol';
    END IF;
    INSERT INTO iglesia.tipo_documento (nombre) VALUES (datos->>'tipo') ON CONFLICT (nombre) DO NOTHING;
    SELECT id INTO tipo FROM iglesia.tipo_documento WHERE nombre = datos->>'tipo' AND activo;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'El tipo de documento está inactivo';
    END IF;
    INSERT INTO iglesia.persona (tipo_documento_id, documento, nombres, apellidos, nacimiento, genero)
    VALUES (tipo, datos->>'documento', datos->>'nombres', datos->>'apellidos',
            (datos->>'nacimiento')::date, datos->>'genero')
    ON CONFLICT (documento) DO NOTHING;
    SELECT id INTO persona FROM iglesia.persona WHERE documento = datos->>'documento' AND tipo_documento_id = tipo;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'El documento está registrado con otro tipo';
    END IF;
    IF EXISTS (SELECT 1 FROM iglesia.usuario WHERE persona_id = persona OR lower(correo) = datos->>'correo') THEN
        RAISE EXCEPTION 'La persona o el correo ya tiene una cuenta';
    END IF;
    INSERT INTO iglesia.usuario (persona_id, correo, hash_clave, rol, estado)
    VALUES (persona, datos->>'correo', datos->>'hash', datos->>'rol', 'activo') RETURNING id INTO cuenta;
    INSERT INTO iglesia.auditoria (rol, modulo, accion, entidad, entidad_id, despues, origen, resultado, correlacion)
    VALUES ('sistema', 'usuarios', 'cuenta_inicial', 'usuario', cuenta::text,
            jsonb_build_object('rol', datos->>'rol'), 'consola', 'exito', gen_random_uuid());
END
$bootstrap$;
COMMIT;
""", encoding="utf-8")
    print(f"Cuenta {role_name} creada.")


if __name__ == "__main__":
    main()
