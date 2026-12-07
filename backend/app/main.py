import logging
import os
from contextlib import asynccontextmanager
from pathlib import Path

import psycopg
from fastapi import FastAPI, Request, status
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from pydantic import BaseModel

from app.account_lifecycle import router as accounts_router
from app.administration import router as admin_router
from app.auth import router as auth_router
from app.catalogs import router as catalogs_router
from app.codes import router as codes_router
from app.institution import router as institution_router
from app.members import router as members_router
from app.minors import router as minors_router
from app.portal import router as portal_router
from app.self_registration import router as registration_router
from app.settings import Settings
from app.technical import router as technical_router


logger = logging.getLogger(__name__)


class ServiceStatus(BaseModel):
    status: str


@asynccontextmanager
async def lifespan(app: FastAPI):
    app.state.settings = Settings.from_env()
    password = Path(os.environ["DB_PASSWORD_FILE"]).read_text().rstrip("\r\n")
    if not password:
        raise RuntimeError("El secreto de PostgreSQL está vacío.")
    app.state.database = {
        "host": os.environ["DB_HOST"],
        "port": int(os.environ["DB_PORT"]),
        "dbname": os.environ["DB_NAME"],
        "user": os.environ["DB_USER"],
        "password": password,
        "connect_timeout": 2,
        "options": "-c statement_timeout=1000",
    }
    yield


app = FastAPI(
    title="Gestión de abonos",
    version="0.1.0",
    lifespan=lifespan,
    docs_url=None,
    openapi_url="/api/openapi.json",
    redoc_url=None,
)

app.include_router(portal_router)
app.include_router(auth_router)
app.include_router(admin_router)
app.include_router(accounts_router)
app.include_router(minors_router)
app.include_router(catalogs_router)
app.include_router(technical_router)
app.include_router(institution_router)
app.include_router(members_router)
app.include_router(codes_router)
app.include_router(registration_router)


@app.middleware("http")
async def prevent_api_caching(request: Request, call_next):
    response = await call_next(request)
    response.headers["Cache-Control"] = "no-store"
    return response


@app.exception_handler(RequestValidationError)
async def validation_error(_request: Request, error: RequestValidationError):
    details = [
        {key: issue[key] for key in ("loc", "msg", "type")}
        for issue in error.errors()
    ]
    return JSONResponse(status_code=422, content={"detail": details})


@app.exception_handler(psycopg.Error)
async def database_error(_request: Request, error: psycopg.Error):
    logger.warning("Falló una consulta a PostgreSQL (%s).", type(error).__name__)
    return JSONResponse(
        status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
        content={"detail": "Base de datos no disponible."},
    )


@app.get("/api/health", response_model=ServiceStatus)
def health() -> ServiceStatus:
    return ServiceStatus(status="ok")


@app.get(
    "/api/ready",
    response_model=ServiceStatus,
    responses={503: {"description": "Base de datos no disponible"}},
)
def readiness(request: Request) -> ServiceStatus:
    with psycopg.connect(**request.app.state.database) as connection:
        connection.execute("SELECT 1").fetchone()
    return ServiceStatus(status="ready")
