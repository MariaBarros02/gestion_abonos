# Gestión de abonos

Aplicación web para la gestión de una iglesia, con un portal público y una base PWA. La primera entrega implementa la consulta institucional de **HU-RF-001 / RF-001 / RN-001** y prepara el esquema PostgreSQL para los módulos siguientes.

## Arranque local

Desde la raíz del repositorio en Linux o WSL, con Bash, Docker Engine, Docker Compose v2 y OpenSSL:

```bash
./scripts/init-dev-env.sh
docker compose up -d --build --wait
docker compose ps
```

Abre `http://localhost:3000/` desde el equipo que ejecuta Docker. El portal muestra estados vacíos en una instalación nueva. El esquema inicia sin datos institucionales. Para probar publicaciones, ejecuta la suite de integración, que carga datos ficticios en un proyecto desechable.

```bash
curl --fail --silent http://127.0.0.1:3000/api/health
curl --fail --silent http://127.0.0.1:3000/api/ready
curl --fail --silent http://127.0.0.1:3000/api/v1/public/eventos
```

- `/api/health` comprueba que FastAPI responde. `/api/ready` ejecuta una consulta autenticada en PostgreSQL.
- `/api/openapi.json` describe los contratos del API. El portal usa `GET /api/v1/public/iglesia`, `GET /api/v1/public/eventos` y `GET /api/v1/public/recaudos`.
- `docker compose logs db backend frontend` muestra los errores de arranque. Tras editar código, vuelve a ejecutar `docker compose up -d --build --wait`.
- `docker compose down` detiene el entorno y conserva el volumen de PostgreSQL. Los SQL de inicialización se ejecutan al crear el volumen. Los próximos cambios de esquema requieren migraciones sobre volúmenes existentes.
- Para cambiar de puerto, configura `ABONOS_PORT` en `.env`. En Linux, el build acepta `ABONOS_BUILD_CA_BUNDLE` para indicar un archivo de CA de confianza. El valor predeterminado es `/etc/ssl/certs/ca-certificates.crt`; en sistemas con otro directorio, indica la ruta local del bundle PEM. Los contenedores reciben la CA como secreto de compilación.
- `.env` contiene credenciales locales generadas para la instancia. Consérvalo junto con la configuración del volumen o rota las credenciales en PostgreSQL antes de reemplazarlas.

## Pruebas

Con Python 3 en el host, desde la raíz:

```bash
./scripts/smoke-test.sh
```

La prueba levanta otro proyecto Compose en un puerto efímero, comprueba la interfaz y el API, carga datos ficticios, verifica filtros y paginación, inspecciona los permisos SQL y simula la caída y recuperación de la base de datos. Al terminar elimina el proyecto y volumen de prueba.

En Chromium, abre el portal, comprueba el manifiesto y que el service worker esté activado en **Application**, y recarga la raíz con la red en modo **Offline**. Debe aparecer la pantalla «Sin conexión». El navegador solo almacena esa pantalla y su CSS. Para una instalación fuera de `localhost`, sirve el portal mediante HTTPS.

## Arquitectura y etapas

```mermaid
flowchart LR
    navegador[Navegador] -->|HTTP local| nginx[Nginx y Vue PWA]
    nginx -->|Red web /api| api[FastAPI]
    api -->|Red data interna| db[(PostgreSQL 17)]
```

FastAPI se organiza como monolito modular. La red `web` conecta Nginx y FastAPI. La red privada `data` conecta FastAPI y PostgreSQL. Solo se publica Nginx y, por defecto, en la interfaz de loopback. El proceso del API usa un rol SQL de lectura sobre tres vistas que exponen únicamente los campos públicos necesarios.

1. **Entregada:** infraestructura local, esquema inicial, portal de consulta y pruebas de integración.
2. **Identidad y publicación:** cuentas, sesiones, autorización pastoral, auditoría y configuración institucional. Esta etapa habilita **RF-002** y edición de contacto, horarios y marca.
3. **Integrantes y eventos:** consentimiento, menores, códigos, inscripción y reservas. Incorporar pruebas de elegibilidad, vigencia y concurrencia.
4. **Recaudos y abonos:** compromisos, precios, ajustes, importaciones, reportes y portal del integrante. Añadir pruebas de idempotencia, integridad financiera y privacidad.
5. **Operación:** despliegue HTTPS, respaldos y restauración, observabilidad, accesibilidad, localización ES/EN y pruebas de carga.

El orden deriva de las dependencias entre módulos. La línea base adjunta deja las historias por priorizar y los criterios funcionales pendientes de aceptación.

## Archivos

Rutas relativas a la raíz del repositorio.

| Área | Archivos |
| --- | --- |
| Configuración | `compose.yaml`, `.env.example`, `.gitignore` |
| PostgreSQL | `database/Dockerfile`, `database/10-app-role.sh`, `database/20-schema-v1.sql`, `database/30-public-portal.sql` |
| FastAPI | `backend/Dockerfile`, `backend/.dockerignore`, `backend/requirements.in`, `backend/requirements.txt`, `backend/app/main.py`, `backend/app/portal.py` |
| Vue y Nginx | `frontend/Dockerfile`, `frontend/.dockerignore`, `frontend/nginx.conf`, `frontend/index.html`, `frontend/vite.config.js`, `frontend/package.json`, `frontend/package-lock.json`, `frontend/src/App.vue`, `frontend/src/main.js`, `frontend/src/style.css` |
| PWA | `frontend/public/manifest.webmanifest`, `frontend/public/sw.js`, `frontend/public/offline.html`, `frontend/public/offline.css`, `frontend/public/icon-192.png`, `frontend/public/icon-512.png` |
| Aprovisionamiento y pruebas | `scripts/init-dev-env.sh`, `scripts/smoke-test.sh`, `tests/portal-fixtures.sql`, `tests/portal-http.py` |
| Documentación | `README.md`, `docs/revision-diseno.md` |

Consulta [la revisión de diseño](docs/revision-diseno.md) para ver los criterios aplicados al portal y los hallazgos del esquema.

Consulta también los [diagramas de diseño](docs/diagramas/README.md).
