import hashlib
import secrets
from typing import Annotated

import psycopg
from fastapi import APIRouter, HTTPException, Path, Request
from psycopg.rows import dict_row
from pydantic import AwareDatetime, BaseModel, Field, StringConstraints

from app.auth import require_roles, require_same_origin
from app.portal import Limite, Offset, Pagina, paginate


router = APIRouter(prefix="/api/v1/admin/codigos", tags=["Códigos"])


class CodeEvent(BaseModel):
    id: int
    nombre: str


class NewCode(BaseModel):
    evento_id: int | None = Field(default=None, gt=0, le=2**63 - 1)
    inicio: AwareDatetime
    fin: AwareDatetime
    limite: int | None = Field(default=None, gt=0, le=2**31 - 1)


class Code(NewCode):
    id: int
    evento: str | None
    usos: int
    revocado: AwareDatetime | None


class Revocation(BaseModel):
    motivo: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=1000)]


@router.get("", response_model=Pagina[Code])
def get_codes(request: Request, limite: Limite = 20, offset: Offset = 0):
    session = require_roles(request, "pastoral")
    with psycopg.connect(**request.app.state.database, row_factory=dict_row) as connection:
        rows = connection.execute(
            "SELECT * FROM acceso.listar_codigos(%s,%s,%s)", (session.huella, limite + 1, offset),
        ).fetchall()
    return paginate(rows, limite, offset)


@router.get("/eventos", response_model=list[CodeEvent])
def get_events(request: Request):
    session = require_roles(request, "pastoral")
    with psycopg.connect(**request.app.state.database, row_factory=dict_row) as connection:
        return connection.execute("SELECT * FROM acceso.eventos_para_codigos(%s)", (session.huella,)).fetchall()


@router.post("", status_code=201)
def add_code(data: NewCode, request: Request):
    require_same_origin(request)
    session = require_roles(request, "pastoral")
    token = secrets.token_urlsafe(24)
    fingerprint = hashlib.sha256(token.encode()).hexdigest()
    with psycopg.connect(**request.app.state.database) as connection:
        code_id = connection.execute(
            "SELECT acceso.crear_codigo(%s,%s,%s,%s,%s,%s)",
            (session.huella, data.evento_id, fingerprint, data.inicio, data.fin, data.limite),
        ).fetchone()[0]
        if code_id is None:
            raise HTTPException(403, detail="rol_no_permitido")
        if code_id == -1:
            raise HTTPException(422, detail="fechas_invalidas")
        if code_id == -2:
            raise HTTPException(404, detail="evento_no_disponible")
    base_url = request.app.state.settings.base_url
    link = f"{base_url}/?view=registro#codigo={token}" if data.evento_id is None else None
    return {"id": code_id, "codigo": token, "enlace": link}


@router.patch("/{code_id}/revocacion", status_code=204)
def revoke_code(code_id: Annotated[int, Path(gt=0, le=2**63 - 1)], data: Revocation, request: Request):
    require_same_origin(request)
    session = require_roles(request, "pastoral")
    with psycopg.connect(**request.app.state.database) as connection:
        result = connection.execute(
            "SELECT acceso.revocar_codigo(%s,%s,%s)", (session.huella, code_id, data.motivo),
        ).fetchone()[0]
        if result != "ok":
            raise HTTPException(403 if result == "denegado" else 404, detail=result)
