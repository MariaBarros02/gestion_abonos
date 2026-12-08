#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
project="abonos-smoke-$(openssl rand -hex 6)"
POSTGRES_ADMIN_PASSWORD="$(openssl rand -hex 32)"
POSTGRES_APP_PASSWORD="$(openssl rand -hex 32)"
export POSTGRES_ADMIN_PASSWORD POSTGRES_APP_PASSWORD
export ABONOS_BIND_ADDRESS=127.0.0.1 ABONOS_PORT=0 EMAIL_PROVIDER=disabled

compose() { docker compose -p "$project" "$@"; }
cleanup() {
  local status=$?
  if (( status != 0 )); then
    compose logs --tail 60 >&2 || true
  fi
  compose down --volumes --remove-orphans
  return "$status"
}
trap cleanup EXIT

compose up -d --build --wait
base_url="http://$(compose port frontend 8080)"
python3 tests/portal-http.py "$base_url" empty
compose exec -T backend python - < tests/integraciones.py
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

test_hash="$(compose exec -T backend python -c "from app.passwords import hash_password; print(hash_password('clave-unicamente-de-prueba'))")"
compose exec -T -u postgres db psql -X -v ON_ERROR_STOP=1 -v prueba_hash="$test_hash" -U postgres -d abonos < tests/admin-fixtures.sql
if [[ "${ABONOS_BROWSER_FIXTURES:-0}" == 1 ]]; then
  (cd tests/browser && BASE_URL="$base_url" npm exec --no -- playwright test tecnico.spec.js --workers=1)
fi
python3 tests/admin-http.py "$base_url" "$project"
compose exec -T -u postgres db psql -X -v ON_ERROR_STOP=1 -U postgres -d abonos <<'SQL'
INSERT INTO iglesia.codigo(evento_id, hash_codigo, inicio, fin, limite, creador_id)
SELECT CASE WHEN token = 'C' THEN (SELECT min(id) FROM iglesia.evento) END,
       encode(sha256(convert_to(repeat(token, 32), 'UTF8')), 'hex'), now() - interval '1 minute',
       now() + interval '1 hour', 1, (SELECT id FROM iglesia.usuario WHERE rol = 'pastoral')
FROM (VALUES ('A'), ('B'), ('C'), ('D')) AS tokens(token);
SQL
compose exec -T backend python - < tests/autorregistro.py
compose exec -T -u postgres db psql -X -v ON_ERROR_STOP=1 -U postgres -d abonos < tests/integridad-inscripciones.sql
compose exec -T -u postgres db psql -X -v ON_ERROR_STOP=1 -U postgres -d abonos < tests/fecha-recepcion.sql

compose stop db
python3 tests/portal-http.py "$base_url" unavailable
compose up -d --wait db
# A saved data volume can have an older administrator password than .env.
POSTGRES_ADMIN_PASSWORD="$(openssl rand -hex 32)" compose run --rm --no-deps migrate
python3 tests/portal-http.py "$base_url" populated
