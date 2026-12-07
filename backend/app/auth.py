import hashlib
import re
import secrets
from dataclasses import dataclass

import psycopg
from fastapi import APIRouter, HTTPException, Request, Response
from psycopg.rows import dict_row
from pydantic import BaseModel, Field, SecretStr

from app.passwords import verify_password


router = APIRouter(prefix="/api/v1/auth", tags=["Identidad"])
COOKIE_NAME = "abonos_sesion"
MAX_SESSION_AGE = 8 * 60 * 60
TOKEN = re.compile(r"[A-Za-z0-9_-]{43}")


class Login(BaseModel):
    correo: str = Field(min_length=1, max_length=254)
    clave: SecretStr = Field(min_length=1, max_length=128)


class Usuario(BaseModel):
    id: int
    rol: str
    nombre: str


@dataclass
class Sesion:
    usuario: Usuario
    huella: str


def require_same_origin(request: Request):
    # Browsers require a successful CORS preflight to send this cross-origin.
    if request.headers.get("X-Abonos-Request") != "1":
        raise HTTPException(403, detail="solicitud_no_permitida")


def cookie_hash(request: Request) -> str | None:
    token = request.cookies.get(COOKIE_NAME, "")
    return hashlib.sha256(token.encode()).hexdigest() if TOKEN.fullmatch(token) else None


def secure_cookie(request: Request) -> bool:
    local = request.url.hostname in {"localhost", "127.0.0.1", "::1"}
    return request.app.state.settings.environment != "development" or request.url.scheme == "https" or not local


def current_session(request: Request) -> Sesion:
    fingerprint = cookie_hash(request)
    if fingerprint:
        with psycopg.connect(**request.app.state.database, row_factory=dict_row) as connection:
            row = connection.execute("SELECT * FROM acceso.sesion_activa(%s)", (fingerprint,)).fetchone()
        if row:
            return Sesion(Usuario.model_validate(row), fingerprint)
    raise HTTPException(401, detail="sesion_requerida")


def require_roles(request: Request, *roles: str) -> Sesion:
    session = current_session(request)
    if session.usuario.rol not in roles:
        raise HTTPException(403, detail="rol_no_permitido")
    return session


@router.post("/login", status_code=204)
def login(data: Login, request: Request, response: Response):
    require_same_origin(request)
    with psycopg.connect(**request.app.state.database, row_factory=dict_row) as connection:
        credential = connection.execute(
            "SELECT * FROM acceso.credencial(%s)", (data.correo.strip(),)
        ).fetchone()
        encoded = credential["hash_clave"] if credential else None
        if not verify_password(data.clave.get_secret_value(), encoded):
            raise HTTPException(401, detail="credenciales_invalidas")

        token = secrets.token_urlsafe(32)
        fingerprint = hashlib.sha256(token.encode()).hexdigest()
        created = connection.execute(
            "SELECT acceso.abrir_sesion(%s, %s, %s) AS abierta",
            (credential["id"], encoded, fingerprint),
        ).fetchone()["abierta"]

        if not created:
            raise HTTPException(401, detail="credenciales_invalidas")
        previous = cookie_hash(request)
        if previous:
            connection.execute("SELECT acceso.cerrar_sesion(%s)", (previous,))

    response.set_cookie(
        COOKIE_NAME, token, max_age=MAX_SESSION_AGE,
        httponly=True, secure=secure_cookie(request), samesite="strict",
    )


@router.get("/sesion", response_model=Usuario)
def session(request: Request):
    return current_session(request).usuario


@router.post("/logout", status_code=204)
def logout(request: Request, response: Response):
    require_same_origin(request)
    fingerprint = cookie_hash(request)
    if fingerprint:
        with psycopg.connect(**request.app.state.database) as connection:
            connection.execute("SELECT acceso.cerrar_sesion(%s)", (fingerprint,))
    response.delete_cookie(COOKIE_NAME, httponly=True, secure=secure_cookie(request), samesite="strict")
