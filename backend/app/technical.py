import hashlib
import secrets
from datetime import datetime, timezone
from typing import Annotated, Literal
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

import psycopg
from fastapi import APIRouter, BackgroundTasks, HTTPException, Request
from psycopg.rows import dict_row
from pydantic import AwareDatetime, BaseModel, Field, StringConstraints

from app.account_lifecycle import Language, check_recipient, send_invitation
from app.auth import require_roles, require_same_origin
from app.portal import Limite, Offset, Pagina, paginate


router = APIRouter(prefix="/api/v1/tecnico", tags=["Administración técnica"])


class Instancia(BaseModel):
    pais: Annotated[str, StringConstraints(strip_whitespace=True, to_upper=True, pattern=r"^[A-Z]{2}$")]
    moneda: Annotated[str, StringConstraints(strip_whitespace=True, to_upper=True, pattern=r"^[A-Z]{3}$")]
    zona_horaria: str = Field(min_length=1, max_length=80)
    locale: Annotated[str, StringConstraints(pattern=r"^(es|en)(-[A-Z]{2})?$")]


class Pastoral(BaseModel):
    id: int
    correo: str
    estado: str


class AccionPastoral(BaseModel):
    id: int = Field(gt=0, le=2**63 - 1)
    accion: Literal["recuperar", "desactivar"]
    motivo: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=1000)]
    idioma: Language = "es"


class Copia(BaseModel):
    id: int
    tipo: Literal["diario", "semanal", "restauracion"]
    inicio: AwareDatetime
    fin: AwareDatetime | None
    resultado: str
    bytes: int | None


class Ensayo(BaseModel):
    inicio: AwareDatetime
    fin: AwareDatetime
    resultado: Literal["exito", "fallo"]


@router.get("/instancia", response_model=Instancia | None)
def configuration(request: Request):
    session = require_roles(request, "tecnico")
    with psycopg.connect(**request.app.state.database, row_factory=dict_row) as connection:
        return connection.execute("SELECT * FROM acceso.configuracion_tecnica(%s)", (session.huella,)).fetchone()


@router.put("/instancia", response_model=Instancia)
def save_configuration(data: Instancia, request: Request):
    require_same_origin(request)
    session = require_roles(request, "tecnico")
    try:
        ZoneInfo(data.zona_horaria)
    except (ZoneInfoNotFoundError, ValueError):
        raise HTTPException(422, detail="zona_invalida") from None
    with psycopg.connect(**request.app.state.database) as connection:
        result = connection.execute(
            "SELECT acceso.guardar_instancia(%s, %s, %s, %s, %s)",
            (session.huella, data.pais, data.moneda, data.zona_horaria, data.locale),
        ).fetchone()[0]
        if result != "ok":
            raise HTTPException(
                {"denegado": 403, "configuracion_invalida": 422, "moneda_en_uso": 409, "zona_en_uso": 409}[result],
                detail=result,
            )
    return data


@router.get("/pastoral", response_model=Pastoral | None)
def last_pastoral(request: Request):
    session = require_roles(request, "tecnico")
    with psycopg.connect(**request.app.state.database, row_factory=dict_row) as connection:
        return connection.execute("SELECT * FROM acceso.pastoral_recuperable(%s)", (session.huella,)).fetchone()


@router.post("/pastoral")
def recover_pastoral(data: AccionPastoral, request: Request, tasks: BackgroundTasks):
    require_same_origin(request)
    session = require_roles(request, "tecnico")
    settings = request.app.state.settings
    token = secrets.token_urlsafe(32) if data.accion == "recuperar" else None
    fingerprint = hashlib.sha256(token.encode()).hexdigest() if token else None
    with psycopg.connect(**request.app.state.database, row_factory=dict_row) as connection:
        target = connection.execute(
            "SELECT * FROM acceso.pastoral_recuperable(%s)", (session.huella,),
        ).fetchone()
        if not target or target["id"] != data.id:
            raise HTTPException(409, detail="pastoral_no_recuperable")
        if token:
            check_recipient(settings, target["correo"])
        result = connection.execute(
            "SELECT acceso.accion_pastoral_tecnica(%s, %s, %s, %s, %s, %s, %s) AS resultado",
            (session.huella, data.id, data.accion, data.motivo, fingerprint, settings.invitation_hours * 3600, target["correo"]),
        ).fetchone()["resultado"]
        if result != "ok":
            raise HTTPException(403 if result == "denegado" else 409, detail=result)
    if token:
        tasks.add_task(send_invitation, settings, data.idioma, (token, target["correo"], None))
    return {"estado": "pendiente" if token else "desactivado"}


@router.get("/infraestructura")
def infrastructure(request: Request):
    require_roles(request, "tecnico")
    settings = request.app.state.settings
    return {
        "ambiente": settings.environment,
        "https_configurado": settings.base_url.startswith("https://"),
        "correo_configurado": settings.email_provider != "disabled",
        "captcha_configurado": settings.captcha_enabled,
        "api": "ok",
        "postgresql": "ok",
    }


@router.get("/respaldos", response_model=Pagina[Copia])
def list_backups(request: Request, limite: Limite = 20, offset: Offset = 0):
    session = require_roles(request, "tecnico")
    with psycopg.connect(**request.app.state.database, row_factory=dict_row) as connection:
        rows = connection.execute(
            "SELECT * FROM acceso.listar_respaldos(%s, %s, %s)", (session.huella, limite + 1, offset),
        ).fetchall()
    return paginate(rows, limite, offset)


@router.post("/respaldos/ensayos", status_code=201)
def record_restore(data: Ensayo, request: Request):
    require_same_origin(request)
    session = require_roles(request, "tecnico")
    if data.inicio > data.fin or data.fin > datetime.now(timezone.utc):
        raise HTTPException(422, detail="fechas_invalidas")
    with psycopg.connect(**request.app.state.database) as connection:
        result = connection.execute(
            "SELECT acceso.registrar_ensayo(%s, %s, %s, %s)",
            (session.huella, data.inicio, data.fin, data.resultado),
        ).fetchone()[0]
        if result is None:
            raise HTTPException(403, detail="rol_no_permitido")
        if result == -1:
            raise HTTPException(422, detail="fechas_invalidas")
    return {"id": result}
