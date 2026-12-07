from typing import Annotated, Literal

import psycopg
from fastapi import APIRouter, HTTPException, Path, Request
from psycopg.rows import dict_row
from pydantic import BaseModel, StringConstraints

from app.auth import require_roles, require_same_origin


router = APIRouter(prefix="/api/v1/admin/catalogos", tags=["Catálogos"])
TipoCatalogo = Literal["tipos-documento", "ministerios", "categorias", "medios-pago"]


class DatosCatalogo(BaseModel):
    nombre: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=100)]
    activo: bool


class ElementoCatalogo(DatosCatalogo):
    id: int


def catalog_role(tipo: TipoCatalogo):
    return "tecnico" if tipo == "tipos-documento" else "pastoral"


@router.get("/{tipo}", response_model=list[ElementoCatalogo])
def catalog(tipo: TipoCatalogo, request: Request):
    session = require_roles(request, catalog_role(tipo))
    with psycopg.connect(**request.app.state.database, row_factory=dict_row) as connection:
        return connection.execute("SELECT * FROM acceso.listar_catalogo(%s, %s)", (session.huella, tipo)).fetchall()


def save_item(tipo: TipoCatalogo, item_id: int | None, data: DatosCatalogo, request: Request):
    require_same_origin(request)
    session = require_roles(request, catalog_role(tipo))
    with psycopg.connect(**request.app.state.database) as connection:
        result = connection.execute(
            "SELECT acceso.guardar_catalogo(%s, %s, %s, %s, %s)",
            (session.huella, tipo, item_id, data.nombre, data.activo),
        ).fetchone()[0]
        if result is None:
            raise HTTPException(403, detail="rol_no_permitido")
        if result == -1:
            raise HTTPException(404, detail="elemento_inexistente")
        if result == -2:
            raise HTTPException(409, detail="nombre_duplicado")
    return ElementoCatalogo(id=result, **data.model_dump())


@router.post("/{tipo}", response_model=ElementoCatalogo, status_code=201)
def create_catalog_item(tipo: TipoCatalogo, data: DatosCatalogo, request: Request):
    return save_item(tipo, None, data, request)


@router.put("/{tipo}/{item_id}", response_model=ElementoCatalogo)
def update_catalog_item(tipo: TipoCatalogo, item_id: Annotated[int, Path(gt=0, le=2**63 - 1)], data: DatosCatalogo, request: Request):
    return save_item(tipo, item_id, data, request)
