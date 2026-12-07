from datetime import date
from io import BytesIO
from typing import Annotated, Literal

import psycopg
from fastapi import APIRouter, Depends, HTTPException, Path, Request, Response
from openpyxl import Workbook
from openpyxl.cell import WriteOnlyCell
from psycopg.rows import dict_row
from psycopg.types.json import Jsonb
from pydantic import AwareDatetime, BaseModel, Field, StringConstraints

from app.account_lifecycle import Email, Language
from app.auth import require_roles, require_same_origin
from app.portal import Limite, Offset, Pagina, paginate


router = APIRouter(prefix="/api/v1/admin/integrantes", tags=["Integrantes"])
Gender = Literal["F", "M", "NR"]
ActiveState = Literal["activo", "inactivo", "retirado", "archivado"]
RecordState = Literal["activo", "inactivo", "retirado", "archivado", "pendiente"]
Identifier = Annotated[int, Field(gt=0, le=2**63 - 1)]
MemberId = Annotated[int, Path(gt=0, le=2**63 - 1)]
ShortText = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=80)]
Reason = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=1000)]
Roles = ("pastoral", "operador")


class MemberFields(BaseModel):
    tipo_documento_id: Identifier
    documento: ShortText
    nombres: ShortText
    apellidos: ShortText
    nacimiento: date
    genero: Gender
    telefono: ShortText | None = None
    correo: Email | None = None
    ingreso: date | None = None
    ministerio_ids: list[Identifier] = Field(default_factory=list, max_length=100)


class NewMember(MemberFields):
    politica_id: Identifier
    medio: Literal["presencial", "digital"]


class Member(MemberFields):
    id: int
    tipo_documento: str
    edad: int
    estado: RecordState
    registrado: AwareDatetime
    ministerios: list[str]


class Catalog(BaseModel):
    tipo: Literal["documento", "ministerio"]
    id: int
    nombre: str
    activo: bool


class Filters(BaseModel):
    q: Annotated[str, StringConstraints(strip_whitespace=True, max_length=120)] | None = None
    edad_min: int | None = Field(default=None, ge=0, le=150)
    edad_max: int | None = Field(default=None, ge=0, le=150)
    mes: int | None = Field(default=None, ge=1, le=12)
    genero: Gender | None = None
    ministerio: Identifier | None = None
    estado: RecordState | None = None


class StateUpdate(BaseModel):
    estado: ActiveState
    motivo: Reason


class ConsentWithdrawal(BaseModel):
    motivo: Reason
    medio: Literal["presencial", "digital"]


@router.get("/catalogos", response_model=list[Catalog])
def get_catalogs(request: Request):
    session = require_roles(request, *Roles)
    with psycopg.connect(**request.app.state.database, row_factory=dict_row) as connection:
        return connection.execute("SELECT * FROM acceso.catalogos_integrantes(%s)", (session.huella,)).fetchall()


def find_members(request: Request, filters: Filters, limit: int | None, offset: int, *, export: bool = False):
    session = require_roles(request, "pastoral") if export else require_roles(request, *Roles)
    if filters.edad_min is not None and filters.edad_max is not None and filters.edad_min > filters.edad_max:
        raise HTTPException(422, detail="intervalo_edad_invalido")
    with psycopg.connect(**request.app.state.database, row_factory=dict_row) as connection:
        return connection.execute(
            "SELECT * FROM acceso.listar_integrantes(%s,%s,%s,%s,%s,%s)",
            (session.huella, Jsonb(filters.model_dump()), limit, offset, request.app.state.settings.timezone, export),
        ).fetchall()


@router.get("", response_model=Pagina[Member])
def get_members(request: Request, filters: Annotated[Filters, Depends()], limite: Limite = 20, offset: Offset = 0):
    return paginate(find_members(request, filters, limite + 1, offset), limite, offset)


COLUMNS = {
    "documento": ("Documento", "ID number"),
    "tipo_documento": ("Tipo de documento", "ID type"),
    "nombres": ("Nombres", "First names"),
    "apellidos": ("Apellidos", "Last names"),
    "nacimiento": ("Fecha de nacimiento", "Birth date"),
    "edad": ("Edad", "Age"),
    "genero": ("Género", "Gender"),
    "telefono": ("Teléfono", "Telephone"),
    "correo": ("Correo", "Email"),
    "ingreso": ("Fecha de ingreso", "Joining date"),
    "estado": ("Estado", "Status"),
    "ministerios": ("Ministerios", "Ministries"),
}


@router.get("/exportacion", response_class=Response)
def export_members(request: Request, filters: Annotated[Filters, Depends()], columnas: str = "", idioma: Language = "es"):
    # Role is checked again inside the database query.
    require_roles(request, "pastoral")
    columns = columnas.split(",") if columnas else list(COLUMNS)
    if len(set(columns)) != len(columns) or any(column not in COLUMNS for column in columns):
        raise HTTPException(422, detail="columnas_invalidas")
    rows = find_members(request, filters, None, 0, export=True)
    book = Workbook(write_only=True)
    sheet = book.create_sheet("Members" if idioma == "en" else "Integrantes")
    labels = 1 if idioma == "en" else 0
    sheet.append([COLUMNS[column][labels] for column in columns])
    for row in rows:
        output = []
        for key in columns:
            value = ", ".join(row[key]) if key == "ministerios" else row[key]
            cell = WriteOnlyCell(sheet, value=value)
            if isinstance(value, str):
                cell.data_type = "s"
            output.append(cell)
        sheet.append(output)
    target = BytesIO()
    book.save(target)
    return Response(target.getvalue(), media_type="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
                    headers={"Content-Disposition": 'attachment; filename="integrantes.xlsx"'})


def save_member(request: Request, data: MemberFields, member_id: int | None):
    require_same_origin(request)
    session = require_roles(request, *Roles)
    settings = request.app.state.settings
    with psycopg.connect(**request.app.state.database) as connection:
        result = connection.execute(
            "SELECT acceso.guardar_integrante(%s,%s,%s,%s,%s)",
            (session.huella, member_id, Jsonb(data.model_dump(mode="json")), settings.minor_age, settings.timezone),
        ).fetchone()[0]
        if result is None or result < 0:
            status, detail = {
                None: (403, "rol_no_permitido"), -1: (422, "fecha_invalida"), -2: (409, "validacion_menor_requerida"),
                -3: (404, "no_encontrado"), -4: (422, "catalogo_no_disponible"), -5: (409, "documento_duplicado"),
                -6: (409, "politica_actual_requerida"),
            }[result]
            raise HTTPException(status, detail=detail)
    return {"id": result}


@router.post("", status_code=201)
def add_member(data: NewMember, request: Request):
    return save_member(request, data, None)


@router.put("/{member_id}")
def edit_member(member_id: MemberId, data: MemberFields, request: Request):
    return save_member(request, data, member_id)


@router.patch("/{member_id}/estado", status_code=204)
def change_member_state(member_id: MemberId, data: StateUpdate, request: Request):
    require_same_origin(request)
    session = require_roles(request, *Roles)
    with psycopg.connect(**request.app.state.database) as connection:
        result = connection.execute(
            "SELECT acceso.estado_integrante(%s,%s,%s,%s)", (session.huella, member_id, data.estado, data.motivo),
        ).fetchone()[0]
        if result != "ok":
            raise HTTPException({"denegado": 403, "no_encontrado": 404}.get(result, 409), detail=result)


@router.post("/{member_id}/retirar-consentimiento", status_code=204)
def withdraw_consent(member_id: MemberId, data: ConsentWithdrawal, request: Request):
    require_same_origin(request)
    session = require_roles(request, "pastoral")
    with psycopg.connect(**request.app.state.database) as connection:
        result = connection.execute(
            "SELECT acceso.retirar_consentimiento(%s,%s,%s,%s)", (session.huella, member_id, data.medio, data.motivo),
        ).fetchone()[0]
        if result != "ok":
            raise HTTPException({"denegado": 403, "no_encontrado": 404}.get(result, 409), detail=result)
