from decimal import Decimal
from typing import Annotated

import psycopg
from fastapi import APIRouter, HTTPException, Query, Request, Response
from psycopg.rows import dict_row
from pydantic import AwareDatetime, BaseModel


router = APIRouter(prefix="/api/v1/public", tags=["Portal público"])


class Iglesia(BaseModel):
    nombre: str
    zona_horaria: str
    locale: str
    moneda: str
    direccion: str | None
    correo: str | None
    telefono: str | None
    horarios: list[str]
    logo_url: str | None
    color_principal: str | None
    color_secundario: str | None


class Publicacion(BaseModel):
    id: int
    nombre: str
    descripcion: str | None


class Evento(Publicacion):
    inicio: AwareDatetime
    fin: AwareDatetime
    es_de_pago: bool
    precio_publico: Decimal | None


class Pagina[T](BaseModel):
    items: list[T]
    siguiente_offset: int | None


def paginate(rows: list, limit: int, offset: int):
    return {
        "items": rows[:limit],
        "siguiente_offset": offset + limit if len(rows) > limit and offset + limit <= 10_000 else None,
    }


Limite = Annotated[int, Query(ge=1, le=50)]
Offset = Annotated[int, Query(ge=0, le=10_000)]


@router.get("/iglesia", response_model=Iglesia | None)
def iglesia(request: Request):
    with psycopg.connect(**request.app.state.database, row_factory=dict_row) as connection:
        return connection.execute(
            "SELECT nombre, zona_horaria, locale, direccion, correo, telefono, horarios, moneda, logo_url, color_principal, color_secundario "
            "FROM portal.iglesia LEFT JOIN portal.marca ON true"
        ).fetchone()


@router.get("/logo", response_class=Response)
def logo(request: Request):
    with psycopg.connect(**request.app.state.database) as connection:
        image = connection.execute("SELECT contenido, mime FROM portal.logo").fetchone()
    if image is None:
        raise HTTPException(404)
    return Response(content=image[0], media_type=image[1], headers={"X-Content-Type-Options": "nosniff"})


@router.get("/eventos", response_model=Pagina[Evento])
def eventos(request: Request, limite: Limite = 20, offset: Offset = 0):
    with psycopg.connect(**request.app.state.database, row_factory=dict_row) as connection:
        rows = connection.execute(
            "SELECT id, nombre, descripcion, inicio, fin, es_de_pago, precio_publico "
            "FROM portal.eventos ORDER BY inicio, id LIMIT %s OFFSET %s",
            (limite + 1, offset),
        ).fetchall()
    return paginate(rows, limite, offset)


@router.get("/recaudos", response_model=Pagina[Publicacion])
def recaudos(request: Request, limite: Limite = 20, offset: Offset = 0):
    with psycopg.connect(**request.app.state.database, row_factory=dict_row) as connection:
        rows = connection.execute(
            "SELECT id, nombre, descripcion FROM portal.recaudos ORDER BY id DESC LIMIT %s OFFSET %s",
            (limite + 1, offset),
        ).fetchall()
    return paginate(rows, limite, offset)


class PoliticaPublica(BaseModel):
    version: str
    contenido: str
    publicada: AwareDatetime


@router.get("/politica-privacidad", response_model=PoliticaPublica | None)
def privacy_policy(request: Request):
    with psycopg.connect(**request.app.state.database, row_factory=dict_row) as connection:
        return connection.execute(
            "SELECT version, contenido, publicada FROM portal.politica_privacidad"
        ).fetchone()
