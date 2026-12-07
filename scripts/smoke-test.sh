#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
project="abonos-smoke-$(openssl rand -hex 6)"
POSTGRES_ADMIN_PASSWORD="$(openssl rand -hex 32)"
POSTGRES_APP_PASSWORD="$(openssl rand -hex 32)"
export POSTGRES_ADMIN_PASSWORD POSTGRES_APP_PASSWORD
export ABONOS_BIND_ADDRESS=127.0.0.1 ABONOS_PORT=0

compose() { docker compose -p "$project" "$@"; }
trap 'compose down --volumes --remove-orphans' EXIT

compose up -d --build --wait
base_url="http://$(compose port frontend 8080)"
python3 tests/portal-http.py "$base_url" empty
compose exec -T -u postgres db psql -X -v ON_ERROR_STOP=1 -U postgres -d abonos < tests/portal-fixtures.sql
python3 tests/portal-http.py "$base_url" populated

compose exec -T -u postgres db psql -X -v ON_ERROR_STOP=1 -U postgres -d abonos <<'SQL'
DO $$
BEGIN
  IF NOT has_table_privilege('abonos_app', 'portal.eventos', 'SELECT') THEN
    RAISE EXCEPTION 'El rol del API no puede leer la vista pública';
  END IF;
  IF has_schema_privilege('abonos_app', 'iglesia', 'USAGE')
     OR has_table_privilege('abonos_app', 'iglesia.persona', 'SELECT')
     OR has_table_privilege('abonos_app', 'iglesia.movimiento', 'SELECT')
     OR has_table_privilege('abonos_app', 'portal.iglesia', 'UPDATE') THEN
    RAISE EXCEPTION 'El rol del API tiene privilegios fuera del portal público';
  END IF;
END $$;
SET ROLE abonos_app;
SELECT count(*) FROM portal.eventos;
SQL

compose stop db
python3 tests/portal-http.py "$base_url" unavailable
compose up -d --wait db
python3 tests/portal-http.py "$base_url" populated
