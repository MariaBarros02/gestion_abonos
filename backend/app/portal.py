from typing import Annotated

import psycopg
from fastapi import APIRouter, Query, Request
from psycopg.rows import dict_row
from pydantic import AwareDatetime, BaseModel


router = APIRouter(prefix="/api/v1/public", tags=["Portal público"])


class Iglesia(BaseModel):
    nombre: str
    zona_horaria: str
    locale: str
    direccion: str | None
    correo: str | None
    telefono: str | None
    horarios: list[str]


class Publicacion(BaseModel):
    id: int
    nombre: str
    descripcion: str | None


class Evento(Publicacion):
    inicio: AwareDatetime
    fin: AwareDatetime
    es_de_pago: bool


class Pagina[T](BaseModel):
    items: list[T]
    siguiente_offset: int | None


Limite = Annotated[int, Query(ge=1, le=50)]
Offset = Annotated[int, Query(ge=0, le=10_000)]


@router.get("/iglesia", response_model=Iglesia | None)
def iglesia(request: Request):
    with psycopg.connect(**request.app.state.database, row_factory=dict_row) as connection:
        return connection.execute(
            "SELECT nombre, zona_horaria, locale, direccion, correo, telefono, horarios "
            "FROM portal.iglesia"
        ).fetchone()


@router.get("/eventos", response_model=Pagina[Evento])
def eventos(request: Request, limite: Limite = 20, offset: Offset = 0):
    with psycopg.connect(**request.app.state.database, row_factory=dict_row) as connection:
        rows = connection.execute(
            "SELECT id, nombre, descripcion, inicio, fin, es_de_pago "
            "FROM portal.eventos ORDER BY inicio, id LIMIT %s OFFSET %s",
            (limite + 1, offset),
        ).fetchall()
    return {
        "items": rows[:limite],
        "siguiente_offset": offset + limite if len(rows) > limite and offset + limite <= 10_000 else None,
    }


@router.get("/recaudos", response_model=Pagina[Publicacion])
def recaudos(request: Request, limite: Limite = 20, offset: Offset = 0):
    with psycopg.connect(**request.app.state.database, row_factory=dict_row) as connection:
        rows = connection.execute(
            "SELECT id, nombre, descripcion FROM portal.recaudos ORDER BY id DESC LIMIT %s OFFSET %s",
            (limite + 1, offset),
        ).fetchall()
    return {
        "items": rows[:limite],
        "siguiente_offset": offset + limite if len(rows) > limite and offset + limite <= 10_000 else None,
    }
