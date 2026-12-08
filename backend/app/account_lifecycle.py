import csv
import hashlib
import io
import logging
import secrets
from datetime import date
from typing import Annotated, Literal

import psycopg
from fastapi import APIRouter, BackgroundTasks, HTTPException, Path, Query, Request, Response
from psycopg.rows import dict_row
from psycopg.types.json import Jsonb
from pydantic import BaseModel, ConfigDict, Field, SecretStr, StringConstraints

from app.administration import require_pastoral
from app.auth import COOKIE_NAME, TOKEN, Sesion, current_session, require_roles, require_same_origin, secure_cookie
from app.email_delivery import send_account_message
from app.passwords import hash_password, verify_password
from app.portal import Limite, Offset, Pagina, paginate


logger = logging.getLogger(__name__)
router = APIRouter(prefix="/api/v1", tags=["Cuentas"])
Email = Annotated[str, StringConstraints(strip_whitespace=True, pattern=r"^[^@\s<>]+@[^@\s<>]+$", max_length=254)]
Language = Literal["es", "en"]
Purpose = Literal["activar", "recuperar"]


class AccountRequest(BaseModel):
    correo: Email
    idioma: Language = "es"


class AccountInvite(AccountRequest):
    documento: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=80)]
    cargo: Annotated[str, StringConstraints(strip_whitespace=True, max_length=120)] | None = None


class NewAccount(AccountInvite):
    rol: Literal["pastoral", "operador", "tecnico"] = "operador"


class PastoralPerson(BaseModel):
    tipo_documento_id: int = Field(gt=0, le=2**63 - 1)
    nombres: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=80)]
    apellidos: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=80)]
    nacimiento: date
    genero: Literal["F", "M", "NR"]


class NewPastoral(AccountInvite):
    model_config = ConfigDict(extra="forbid")

    persona: PastoralPerson | None = None


class PendingInvitation(BaseModel):
    id: int
    correo: str


class Invitation(BaseModel):
    idioma: Language = "es"


class SetPassword(BaseModel):
    token: SecretStr = Field(min_length=43, max_length=43)
    clave: SecretStr = Field(min_length=12, max_length=128)


class ChangePassword(BaseModel):
    actual: SecretStr = Field(min_length=1, max_length=128)
    nueva: SecretStr = Field(min_length=12, max_length=128)


class AccountUpdate(AccountRequest):
    rol: Literal["pastoral", "operador", "tecnico"]
    cargo: Annotated[str, StringConstraints(strip_whitespace=True, max_length=120)] | None = None
    estado: Literal["activo", "suspendido", "desactivado"] | None = None
    motivo: Annotated[str, StringConstraints(strip_whitespace=True, max_length=1000)] | None = None


class Account(BaseModel):
    id: int
    nombre: str
    correo: str
    rol: str
    estado: str
    cargo: str | None


def issue(connection, settings, purpose: Purpose, *, session=None, account_id=None, email=None):
    token = secrets.token_urlsafe(32)
    fingerprint = hashlib.sha256(token.encode()).hexdigest()
    ttl = settings.invitation_hours * 3600 if purpose == "activar" else settings.recovery_minutes * 60
    row = connection.execute(
        "SELECT correo, institucion FROM acceso.emitir_token_cuenta(%s, %s, %s, %s, %s, %s)",
        (session, account_id, email, purpose, fingerprint, ttl),
    ).fetchone()
    return (token, row["correo"], row["institucion"]) if row else None


def send_invitation(settings, language, delivery):
    token, recipient, institution = delivery
    send_account_message(settings, recipient, "activar", language, token, institution)


def send_recovery(settings, database, email: str, language: Language):
    if settings.email_provider == "disabled":
        return
    if settings.email_provider == "brevo" and settings.environment != "production" and email != settings.email_test_recipient:
        return
    try:
        with psycopg.connect(**database, row_factory=dict_row) as connection:
            delivery = issue(connection, settings, "recuperar", email=email)
        if delivery:
            token, recipient, institution = delivery
            send_account_message(settings, recipient, "recuperar", language, token, institution)
    except (psycopg.Error, ValueError) as error:
        logger.warning("Falló el procesamiento de recuperación (%s).", type(error).__name__)


def check_recipient(settings, recipient: str):
    if settings.email_provider == "disabled":
        raise HTTPException(503, detail="correo_no_configurado")
    if settings.email_provider == "brevo" and settings.environment != "production" and recipient.lower() != settings.email_test_recipient:
        raise HTTPException(422, detail="destinatario_no_permitido")


@router.post("/auth/solicitar-recuperacion", status_code=202)
def request_recovery(data: AccountRequest, request: Request, tasks: BackgroundTasks):
    require_same_origin(request)
    tasks.add_task(send_recovery, request.app.state.settings, request.app.state.database, data.correo.lower(), data.idioma)
    return {"estado": "solicitud_recibida"}


@router.post("/auth/token/{purpose}", status_code=204)
def consume_token(purpose: Purpose, data: SetPassword, request: Request):
    require_same_origin(request)
    token = data.token.get_secret_value()
    if not TOKEN.fullmatch(token):
        raise HTTPException(400, detail="enlace_invalido")
    fingerprint = hashlib.sha256(token.encode()).hexdigest()
    with psycopg.connect(**request.app.state.database) as connection:
        valid = connection.execute("SELECT acceso.token_cuenta_vigente(%s, %s)", (fingerprint, purpose)).fetchone()[0]
        if not valid:
            raise HTTPException(400, detail="enlace_invalido")
        encoded = hash_password(data.clave.get_secret_value())
        if not connection.execute(
            "SELECT acceso.consumir_token_cuenta(%s, %s, %s)", (fingerprint, purpose, encoded),
        ).fetchone()[0]:
            raise HTTPException(400, detail="enlace_invalido")


@router.post("/auth/cambiar-clave", status_code=204)
def change_password(data: ChangePassword, request: Request, response: Response):
    require_same_origin(request)
    session = current_session(request)
    with psycopg.connect(**request.app.state.database) as connection:
        encoded = connection.execute("SELECT acceso.credencial_sesion(%s)", (session.huella,)).fetchone()[0]
        current = data.actual.get_secret_value()
        if not verify_password(current, encoded):
            raise HTTPException(400, detail="credenciales_invalidas")
        new = data.nueva.get_secret_value()
        if new == current:
            raise HTTPException(422, detail="clave_sin_cambios")
        if not connection.execute(
            "SELECT acceso.cambiar_clave(%s, %s, %s)", (session.huella, encoded, hash_password(new)),
        ).fetchone()[0]:
            raise HTTPException(401, detail="sesion_requerida")
    response.delete_cookie(COOKIE_NAME, httponly=True, secure=secure_cookie(request), samesite="strict")


AccountSearch = Annotated[str, Query(max_length=120, description="Nombre, documento, correo o cargo")]


def find_accounts(request: Request, query: str, limit: int, offset: int):
    session = require_pastoral(request)
    with psycopg.connect(**request.app.state.database, row_factory=dict_row) as connection:
        return connection.execute(
            "SELECT * FROM acceso.buscar_cuentas(%s, %s, %s, %s)",
            (session.huella, query.strip(), limit, offset),
        ).fetchall()


@router.get("/admin/usuarios", response_model=Pagina[Account])
def list_accounts(request: Request, limite: Limite = 20, offset: Offset = 0, q: AccountSearch = ""):
    return paginate(find_accounts(request, q, limite + 1, offset), limite, offset)


@router.get("/admin/usuarios/exportacion", response_class=Response)
def export_accounts(request: Request, q: AccountSearch = "", idioma: Language = "es"):
    exported = io.StringIO(newline="")
    writer = csv.writer(exported)
    columns = ("nombre", "correo", "rol", "cargo", "estado")
    writer.writerow(("Name", "Email", "Role", "Position", "Status") if idioma == "en"
                    else ("Nombre", "Correo", "Rol", "Cargo", "Estado"))
    for row in find_accounts(request, q, None, 0):
        values = (str(row[key] or "") for key in columns)
        writer.writerow("'" + value if value.lstrip().startswith(("=", "+", "-", "@")) else value for value in values)
    return Response(exported.getvalue().encode("utf-8-sig"), media_type="text/csv",
                    headers={"Content-Disposition": 'attachment; filename="usuarios.csv"'})


@router.patch("/admin/usuarios/{account_id}", status_code=204)
def update_account(account_id: Annotated[int, Path(gt=0, le=2**63 - 1)], data: AccountUpdate, request: Request):
    require_same_origin(request)
    session = require_pastoral(request)
    with psycopg.connect(**request.app.state.database) as connection:
        result = connection.execute(
            "SELECT acceso.modificar_cuenta(%s, %s, %s, %s, %s, %s, %s)",
            (session.huella, account_id, data.correo.lower(), data.cargo or None, data.rol, data.estado, data.motivo),
        ).fetchone()[0]
        if result != "ok":
            raise HTTPException({"denegado": 403, "cuenta_inexistente": 404}.get(result, 409), detail=result)


def create_invited_account(
    data: AccountInvite, request: Request, tasks: BackgroundTasks, session: Sesion, statement: str, parameters: tuple
):
    settings = request.app.state.settings
    check_recipient(settings, data.correo.lower())
    with psycopg.connect(**request.app.state.database, row_factory=dict_row) as connection:
        account_id = connection.execute(statement, (session.huella, *parameters)).fetchone()["id"]
        if account_id is None or account_id < 0:
            status, detail = {
                None: (403, "rol_no_permitido"),
                -1: (404, "persona_no_encontrada"),
                -2: (409, "cuenta_existente"),
                -3: (422, "fecha_nacimiento_invalida"),
                -4: (422, "tipo_documento_inactivo"),
                -5: (409, "persona_ya_registrada"),
                -6: (409, "cuenta_no_disponible"),
            }[account_id]
            raise HTTPException(status, detail=detail)
        delivery = issue(connection, settings, "activar", session=session.huella, account_id=account_id)
        if delivery is None:
            raise HTTPException(409, detail="cuenta_no_disponible")
    tasks.add_task(send_invitation, settings, data.idioma, delivery)
    return {"id": account_id, "estado": "pendiente"}


@router.post("/admin/usuarios", status_code=201)
def create_account(data: NewAccount, request: Request, tasks: BackgroundTasks):
    require_same_origin(request)
    session = require_pastoral(request)
    if data.rol != "operador":
        raise HTTPException(403, detail="rol_no_permitido")
    return create_invited_account(
        data, request, tasks, session, "SELECT acceso.crear_cuenta(%s, %s, %s, %s, %s) AS id",
        (data.documento, data.correo.lower(), data.rol, data.cargo),
    )


@router.post("/tecnico/pastoral/cuentas", status_code=201)
def create_pastoral(data: NewPastoral, request: Request, tasks: BackgroundTasks):
    require_same_origin(request)
    session = require_roles(request, "tecnico")
    person = Jsonb(data.persona.model_dump(mode="json")) if data.persona else None
    return create_invited_account(
        data, request, tasks, session, "SELECT acceso.crear_pastoral(%s, %s, %s, %s, %s, %s) AS id",
        (data.documento, data.correo.lower(), data.cargo, person, request.app.state.settings.timezone),
    )


@router.get("/tecnico/pastoral/invitaciones", response_model=Pagina[PendingInvitation])
def pastoral_invitations(request: Request, limite: Limite = 20, offset: Offset = 0):
    session = require_roles(request, "tecnico")
    with psycopg.connect(**request.app.state.database, row_factory=dict_row) as connection:
        rows = connection.execute(
            "SELECT * FROM acceso.invitaciones_pastorales(%s, %s, %s)", (session.huella, limite + 1, offset),
        ).fetchall()
    return paginate(rows, limite, offset)


def send_existing_invitation(
    account_id: int, data: Invitation, request: Request, tasks: BackgroundTasks, session: Sesion
):
    settings = request.app.state.settings
    if settings.email_provider == "disabled":
        raise HTTPException(503, detail="correo_no_configurado")
    with psycopg.connect(**request.app.state.database, row_factory=dict_row) as connection:
        delivery = issue(connection, settings, "activar", session=session.huella, account_id=account_id)
        if delivery is None:
            raise HTTPException(409, detail="cuenta_no_disponible")
        check_recipient(settings, delivery[1])
    tasks.add_task(send_invitation, settings, data.idioma, delivery)
    return {"estado": "solicitud_recibida"}


AccountID = Annotated[int, Path(gt=0, le=2**63 - 1)]


@router.post("/admin/usuarios/{account_id}/invitacion", status_code=202)
def resend_invitation(account_id: AccountID, data: Invitation, request: Request, tasks: BackgroundTasks):
    require_same_origin(request)
    session = require_pastoral(request)
    return send_existing_invitation(account_id, data, request, tasks, session)


@router.post("/tecnico/pastoral/{account_id}/invitacion", status_code=202)
def resend_pastoral_invitation(account_id: AccountID, data: Invitation, request: Request, tasks: BackgroundTasks):
    require_same_origin(request)
    session = require_roles(request, "tecnico")
    return send_existing_invitation(account_id, data, request, tasks, session)
