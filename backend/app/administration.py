from typing import Annotated, Literal
from uuid import UUID

import psycopg
from fastapi import APIRouter, HTTPException, Path, Request
from psycopg.rows import dict_row
from pydantic import AwareDatetime, BaseModel, JsonValue, StringConstraints

from app.auth import current_session, require_same_origin
from app.portal import Limite, Offset, Pagina, PoliticaPublica, paginate


router = APIRouter(prefix="/api/v1/admin", tags=["Administración"])
TipoPublicacion = Literal["eventos", "recaudos"]


class Visibilidad(BaseModel):
    publico: bool
    publicado: bool


class PublicacionAdministrada(Visibilidad):
    id: int
    nombre: str
    estado: str


class EntradaAuditoria(BaseModel):
    id: int
    actor_id: int | None
    rol: str
    fecha: AwareDatetime
    modulo: str
    accion: str
    entidad: str
    entidad_id: str | None
    antes: JsonValue
    despues: JsonValue
    motivo: str | None
    origen: str
    resultado: str
    correlacion: UUID


def require_pastoral(request: Request):
    session = current_session(request)
    if session.usuario.rol != "pastoral":
        raise HTTPException(403, detail="rol_no_permitido")
    return session


@router.get("/publicaciones/{tipo}", response_model=Pagina[PublicacionAdministrada])
def publications(tipo: TipoPublicacion, request: Request, limite: Limite = 20, offset: Offset = 0):
    session = require_pastoral(request)
    with psycopg.connect(**request.app.state.database, row_factory=dict_row) as connection:
        rows = connection.execute(
            "SELECT * FROM acceso.listar_publicaciones(%s, %s, %s, %s)",
            (session.huella, tipo, limite + 1, offset),
        ).fetchall()
    return paginate(rows, limite, offset)


@router.patch("/publicaciones/{tipo}/{publicacion_id}", response_model=Visibilidad)
def change_publication(
    tipo: TipoPublicacion, publicacion_id: Annotated[int, Path(gt=0, le=2**63 - 1)],
    changes: Visibilidad, request: Request,
):
    require_same_origin(request)
    session = require_pastoral(request)
    with psycopg.connect(**request.app.state.database) as connection:
        result = connection.execute(
            "SELECT acceso.cambiar_publicacion(%s, %s, %s, %s, %s)",
            (session.huella, tipo, publicacion_id, changes.publico, changes.publicado),
        ).fetchone()[0]
        if result != "ok":
            status_code = {"inexistente": 404, "no_publicable": 409, "denegado": 403}[result]
            raise HTTPException(status_code, detail=result)
    return changes


@router.get("/auditoria", response_model=Pagina[EntradaAuditoria])
def audit(request: Request, limite: Limite = 20, offset: Offset = 0):
    session = require_pastoral(request)
    with psycopg.connect(**request.app.state.database, row_factory=dict_row) as connection:
        rows = connection.execute(
            "SELECT * FROM acceso.consultar_auditoria(%s, %s, %s)",
            (session.huella, limite + 1, offset),
        ).fetchall()
    return paginate(rows, limite, offset)


class NuevaPolitica(BaseModel):
    version: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=80)]
    contenido: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=50_000)]


class PoliticaAdministrada(PoliticaPublica):
    id: int
    autor_id: int


@router.get("/politicas-privacidad", response_model=Pagina[PoliticaAdministrada])
def list_privacy_policies(request: Request, limite: Limite = 10, offset: Offset = 0):
    session = require_pastoral(request)
    with psycopg.connect(**request.app.state.database, row_factory=dict_row) as connection:
        rows = connection.execute(
            "SELECT * FROM acceso.listar_politicas(%s, %s, %s)",
            (session.huella, limite + 1, offset),
        ).fetchall()
    return paginate(rows, limite, offset)


@router.post("/politicas-privacidad", status_code=201)
def publish_privacy_policy(data: NuevaPolitica, request: Request):
    require_same_origin(request)
    session = require_pastoral(request)
    with psycopg.connect(**request.app.state.database) as connection:
        result = connection.execute(
            "SELECT acceso.publicar_politica(%s, %s, %s)",
            (session.huella, data.version, data.contenido),
        ).fetchone()[0]
        if result != "ok":
            raise HTTPException(409 if result == "version_existente" else 403, detail=result)
    return {"version": data.version}
