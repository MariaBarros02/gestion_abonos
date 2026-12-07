#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
project="abonos-complemento-$(openssl rand -hex 6)"
POSTGRES_ADMIN_PASSWORD="$(openssl rand -hex 32)"
POSTGRES_APP_PASSWORD="$(openssl rand -hex 32)"
export POSTGRES_ADMIN_PASSWORD POSTGRES_APP_PASSWORD
export APP_ENV=development APP_BASE_URL=http://localhost:3000 ABONOS_BIND_ADDRESS=127.0.0.1 ABONOS_PORT=0 MAILPIT_PORT=0

files=(-f compose.yaml -f compose.mailpit.yaml)
if [[ -n "${ABONOS_BUILD_CA_BUNDLE:-}" ]]; then
  files+=(-f compose.ca.yaml)
fi
compose() { docker compose -p "$project" "${files[@]}" "$@"; }

cleanup() {
  local status=$?
  if (( status != 0 )); then compose logs --tail 60 >&2 || true; fi
  compose down --volumes --remove-orphans
  return "$status"
}
trap cleanup EXIT

compose up -d --build --wait
test_hash="$(compose exec -T backend python -c "from app.passwords import hash_password; print(hash_password('clave-unicamente-de-prueba'))")"
compose exec -T -u postgres db psql -X -v ON_ERROR_STOP=1 -v prueba_hash="$test_hash" -U postgres -d abonos < tests/admin-fixtures.sql
compose exec -T -u postgres db psql -X -v ON_ERROR_STOP=1 -U postgres -d abonos <<'SQL'
INSERT INTO iglesia.persona(tipo_documento_id, documento, nombres, apellidos, nacimiento, genero)
SELECT id, 'prueba-invitado', 'Invitado', 'Ficticio', '1985-01-01', 'NR'
FROM iglesia.tipo_documento WHERE nombre = 'Documento de prueba';
SQL
export COMPOSE_FILE=compose.yaml:compose.mailpit.yaml
python3 tests/complemento-http.py "http://$(compose port frontend 8080)" "http://$(compose port mailpit 8025)" "$project"
