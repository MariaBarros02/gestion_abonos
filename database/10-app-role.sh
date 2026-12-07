#!/usr/bin/env bash
set -euo pipefail

ABONOS_APP_PASSWORD="$(< /run/secrets/postgres_app_password)"
if [[ -z "$ABONOS_APP_PASSWORD" ]]; then
  echo "El secreto postgres_app_password está vacío." >&2
  exit 1
fi
export ABONOS_APP_PASSWORD

psql --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" \
  --no-psqlrc --set ON_ERROR_STOP=1 --set db_name="$POSTGRES_DB" <<'SQL'
\getenv app_password ABONOS_APP_PASSWORD
BEGIN;
CREATE ROLE abonos_app LOGIN PASSWORD :'app_password';
REVOKE CONNECT, TEMP ON DATABASE :"db_name" FROM PUBLIC;
GRANT CONNECT ON DATABASE :"db_name" TO abonos_app;
REVOKE ALL ON SCHEMA public FROM PUBLIC;
COMMIT;
SQL
