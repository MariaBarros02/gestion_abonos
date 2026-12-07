#!/usr/bin/env bash
set -euo pipefail

if [[ -t 0 ]]; then
    echo 'Ejecuta con docker compose exec -T -u postgres db abonos-sync-app-password.' >&2
    exit 1
fi

password="$(< /run/secrets/postgres_app_password)"
password="${password%$'\r'}"
if [[ -z "$password" || "$password" == *$'\r'* || "$password" == *$'\n'* ]]; then
    echo 'POSTGRES_APP_PASSWORD debe contener una contraseña de una sola línea.' >&2
    exit 1
fi

# psql encrypts the password before submitting ALTER ROLE to PostgreSQL.
printf '%s\n%s\n' "$password" "$password" | psql \
    --no-psqlrc --no-password --quiet --set ON_ERROR_STOP=1 \
    --host=/var/run/postgresql --username=postgres --dbname=abonos \
    --command='\password abonos_app'
echo 'La contraseña de abonos_app coincide con la configuración de Compose.'
