# Operación por ambiente

## Correo y CAPTCHA

Inicializa `.env` con el script habitual y habilita el perfil de captura local desde la raíz del repositorio.

```bash
docker compose -f compose.yaml -f compose.mailpit.yaml up -d --build --wait
```

El portal usa el puerto `3000` y Mailpit se abre en `http://127.0.0.1:8025`. La pantalla **Usuarios** permite invitar a una persona ya registrada mediante su documento. En **Acceso administrativo** se encuentra la recuperación. Usa Mailpit solo en desarrollo o QA.

Para Brevo configura `APP_ENV`, `APP_BASE_URL` con el origen HTTPS, `EMAIL_PROVIDER=brevo`, `EMAIL_FROM` y `BREVO_API_KEY`. `EMAIL_FROM_NAME` y `EMAIL_REPLY_TO` son opcionales. El dominio y remitente se verifican con los registros DNS indicados por Brevo. En QA, `EMAIL_TEST_RECIPIENT` restringe la entrega a un único buzón autorizado. Los reintentos transitorios son limitados. Si la aplicación se detiene antes de enviar, la emisión de otro enlace invalida el anterior.

El adaptador Turnstile usa `CAPTCHA_ENABLED`, `CAPTCHA_SITE_KEY`, `CAPTCHA_SECRET_KEY` y `CAPTCHA_ALLOWED_HOSTS`. Los hosts se separan con comas. El backend verifica la acción `autorregistro`, `autoinscripcion` o `consulta_abonos` según el recorrido que lo invoque. El widget y los tres recorridos públicos están pendientes. Configura las credenciales reales de cada ambiente en su entorno seguro.

## DNS y HTTPS

La referencia es Hostinger KVM 2 en Estados Unidos, Ubuntu 24.04 y una instalación Docker Compose por iglesia. QA usa redes, secretos, volúmenes y puerto independientes. Confirma centro de datos y latencia antes de contratar. Configura SSH con clave pública autorizada.

1. Apunta el dominio y QA a sus destinos en Cloudflare. Conserva la interfaz publicada de Compose en loopback y PostgreSQL en la red interna.
2. Configura primero un sitio HTTP para `/.well-known/acme-challenge/` con raíz `/var/www/letsencrypt`. Emite el certificado con Certbot para el dominio adquirido.
3. Usa `ops/nginx/gestion-abonos.conf.example` cuando existan el certificado y la clave. Sustituye `iglesia.example`, comprueba con `nginx -t` y programa la renovación.
4. Habilita Cloudflare **Full (strict)**. Comprueba redirección HTTP, TLS al origen, renovación con `certbot renew --dry-run` y los atributos de cookies. Excluye del caché de Cloudflare las respuestas de API, autenticación, datos personales y finanzas.

## Respaldos y restauración

El trabajo de respaldo registra el resultado, el inicio y el fin en PostgreSQL cuando el servicio está disponible. La pestaña **Respaldos** de la cuenta técnica muestra esos resultados y permite registrar un ensayo de restauración ejecutado en el entorno aislado. Los registros del planificador siguen disponibles para diagnosticar fallos que coincidan con una caída de PostgreSQL.


El host autorizado necesita age, rclone, Bash, Docker Compose y Python 3.12+. Configura un bucket privado en Backblaze B2 US East, `BACKUP_REMOTE=remoto:bucket/prefijo` y `BACKUP_AGE_PUBLIC_KEY`. La credencial de respaldo escribe y lee para comprobar SHA-256 y tamaño. La recuperación usa una credencial de lectura separada. Para rotar, configura `BACKUP_RETENTION_RCLONE_CONFIG` con permisos compatibles con Object Lock. El respaldo conserva hasta 7 diarios y 4 semanales cuando esa rotación está configurada y permitida por el proveedor.

```bash
ops/backup/respaldo.sh daily
ops/backup/respaldo.sh weekly
python3 ops/backup/comprobar-recencia.py
```

El paquete cifrado contiene el dump, una copia del commit y un manifiesto SHA-256. `BACKUP_ASSETS_DIR` y `BACKUP_RUNTIME_CONFIG_DIR` agregan directorios explícitos de archivos y configuración local. Usa el archivo de configuración protegido del host. La identidad privada de age se custodia fuera del VPS, GitHub y Backblaze.

Las unidades de `ops/systemd/` usan `/opt/gestion-abonos`, el usuario `abonos` y `/etc/gestion-abonos/backup.env`. Los timers programan el respaldo diario a las 02:00, el semanal independiente los martes a las 03:00 y comprueban la antigüedad del respaldo verificado cada hora. El error emite una alerta en el diario del sistema. Enlaza esa alerta con el monitoreo del administrador técnico.

Haz la verificación mensual desde un host autorizado y aislado, con una copia descargada mediante la credencial de recuperación.

```bash
BACKUP_RECOVERY_IDENTITY=/ruta/protegida/identidad-age ops/backup/verificar-restauracion.sh respaldo.tar.age
```

El verificador comprueba archivos y sumas, restaura PostgreSQL sin red, registra conteos y duración y elimina los recursos temporales. El ensayo operativo mensual también valida archivos, versión de aplicación, saldos, RPO y RTO de 24 h y la reaplicación de restricciones y supresiones antes de habilitar el servicio recuperado.

## Pruebas y rendimiento

`./scripts/smoke-test.sh` ejecuta la suite de API y `./scripts/test-complemento.sh` agrega pruebas con Mailpit y solicitudes ficticias de menores. Para Playwright, usa `npm ci`, `npx playwright install chromium` y `npm test` en `tests/browser` con la aplicación iniciada. `BASE_URL` selecciona la instancia de prueba.

`k6 run tests/load/portal.js` ejecuta una comprobación corta. Con `PROFILE=portal` prueba únicamente el portal institucional hasta 100 usuarios durante 5 minutos de rampa, 30 sostenidos y 5 de descenso. La carga integral se ejecutará en QA dedicado o en una ventana sin usuarios reales. Abarca 100 públicos y 5 administrativos, con 30 % portal, 30 % consulta propia, 30 % autoinscripción y 10 % autorregistro en los recorridos públicos.

| Perfil | Descarga | Subida | RTT |
| --- | --- | --- | --- |
| Fijo | 50 Mbps | 10 Mbps | 50 ms |
| Móvil simulado | 10 Mbps | 2 Mbps | 150 ms |

Usa caché inicial vacía, pérdida de paquetes 0 % y emulación móvil documentada. La aceptación exige p95 ≤ 2 s, portal utilizable ≤ 3 s, errores técnicos < 1 % y cero inconsistencias de cupos, documentos únicos, códigos, lotes, precios o dinero. Prepara 800 integrantes, 5 administradores, 10 ministerios, 50 eventos, 100 recaudos, 5.000 inscripciones, 50.000 movimientos y 200.000 registros de auditoría. La disponibilidad objetivo es 99,5 %. GitHub Actions automatiza pruebas de integración y navegador. El despliegue al VPS requiere configurar los destinos reales.
