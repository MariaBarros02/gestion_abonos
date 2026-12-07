import hashlib
from typing import Annotated, Literal

import psycopg
from fastapi import APIRouter, HTTPException, Request
from psycopg.rows import dict_row
from psycopg.types.json import Jsonb
from pydantic import BaseModel, Field, SecretStr, StringConstraints

from app.auth import require_same_origin
from app.captcha import CaptchaAction, require_captcha
from app.members import Identifier, MemberFields, ShortText


router = APIRouter(prefix="/api/v1/public/registro", tags=["Autorregistro"])


class Representative(BaseModel):
    nombre: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=180)]
    tipo_documento_id: Identifier
    documento: ShortText
    relacion: Literal["padre", "madre", "tutor", "representante_legal"]
    telefono: ShortText
    declaracion: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=2000)]


class Registration(MemberFields):
    politica_id: Identifier
    acepta: Literal[True]
    codigo: SecretStr = Field(min_length=32, max_length=32)
    captcha: SecretStr = Field(min_length=1, max_length=2048)
    representante: Representative | None = None


@router.get("")
def instructions(request: Request):
    settings = request.app.state.settings
    with psycopg.connect(**request.app.state.database, row_factory=dict_row) as connection:
        catalog = connection.execute("SELECT * FROM portal.catalogos_registro ORDER BY tipo, nombre, id").fetchall()
        policy = connection.execute("SELECT id, version FROM portal.politica_registro").fetchone()
    return {
        "habilitado": bool(settings.captcha_enabled and policy),
        "sitio": settings.captcha_site_key if settings.captcha_enabled else None,
        "politica": policy, "catalogos": catalog, "edad_mayoria": settings.minor_age,
        "menores_habilitados": settings.environment != "production" or settings.minor_authorization_approved,
    }


@router.post("", status_code=201)
def register(data: Registration, request: Request):
    require_same_origin(request)
    settings = request.app.state.settings
    require_captcha(settings, data.captcha.get_secret_value(), CaptchaAction.AUTORREGISTRO)
    fingerprint = hashlib.sha256(data.codigo.get_secret_value().encode()).hexdigest()
    payload = data.model_dump(mode="json", exclude={"codigo", "captcha", "ingreso", "acepta"})
    if settings.environment == "production" and not settings.minor_authorization_approved:
        payload["representante"] = None
    with psycopg.connect(**request.app.state.database) as connection:
        result = connection.execute(
            "SELECT acceso.autorregistrar(%s,%s,%s,%s)", (fingerprint, Jsonb(payload), settings.minor_age, settings.timezone),
        ).fetchone()[0]
        if result not in ("activo", "pendiente"):
            raise HTTPException(409 if result in ("codigo_invalido", "politica_actual_requerida", "registro_no_disponible") else 422, detail=result)
    return {"estado": result}
