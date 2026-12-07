#!/usr/bin/env bash
set -euo pipefail
umask 077

archive="${1:?Indica el archivo cifrado .tar.age}"
: "${BACKUP_RECOVERY_IDENTITY:?Indica el archivo de identidad age del entorno de recuperación}"
stage="$(mktemp -d)"
suffix="$(basename "$stage" | tr -cd '[:alnum:]' | tr '[:upper:]' '[:lower:]')"
container="abonos-restauracion-$suffix"
volume="$container"
started="$(date -u +%s)"
cleanup() {
  docker rm -f "$container" >/dev/null 2>&1 || true
  docker volume rm "$volume" >/dev/null 2>&1 || true
  rm -rf -- "$stage"
}
trap cleanup EXIT

age --decrypt -i "$BACKUP_RECOVERY_IDENTITY" -o "$stage/payload.tar" "$archive"
python3 - "$stage" <<'PY'
import hashlib
import json
import sys
import tarfile
from pathlib import Path

stage = Path(sys.argv[1])
out = stage / "payload"
out.mkdir()
with tarfile.open(stage / "payload.tar") as archive:
    archive.extractall(out, filter="data")
manifest = json.loads((out / "manifest.json").read_text())
if set(manifest["archivos"]) != {p.name for p in out.iterdir() if p.name != "manifest.json"}:
    raise SystemExit("El contenido no corresponde al manifiesto.")
for name, expected in manifest["archivos"].items():
    path = out / name
    if path.parent != out or not path.is_file() or path.is_symlink():
        raise SystemExit("Entrada inválida en el manifiesto.")
    with path.open("rb") as stream:
        if expected["sha256"] != hashlib.file_digest(stream, "sha256").hexdigest() or expected["bytes"] != path.stat().st_size:
            raise SystemExit("Un archivo no coincide con el SHA-256 y tamaño declarados.")
print(f"Paquete validado commit={manifest['commit']} tipo={manifest['tipo']} fecha={manifest['fecha']}")
PY

POSTGRES_PASSWORD="$(openssl rand -hex 32)"
export POSTGRES_PASSWORD
docker volume create "$volume" >/dev/null
docker run -d --name "$container" --network none -e POSTGRES_PASSWORD \
  --mount "type=volume,src=$volume,dst=/var/lib/postgresql/data" postgres:17-bookworm >/dev/null
unset POSTGRES_PASSWORD
for ((attempt=0; attempt<60; attempt++)); do
  if docker exec -u postgres "$container" pg_isready -h 127.0.0.1 -U postgres >/dev/null; then break; fi
  sleep 1
done
docker exec -u postgres "$container" pg_isready -h 127.0.0.1 -U postgres >/dev/null
docker exec -u postgres "$container" createdb -U postgres recuperacion
docker exec -i -u postgres "$container" pg_restore --exit-on-error --no-owner --no-privileges \
  -U postgres -d recuperacion < "$stage/payload/postgresql.dump"
docker exec -i -u postgres "$container" psql -X -qAt -v ON_ERROR_STOP=1 -d recuperacion <<'SQL'
SELECT 'integrantes=' || count(*) FROM iglesia.integrante
UNION ALL SELECT 'usuarios=' || count(*) FROM iglesia.usuario
UNION ALL SELECT 'consentimientos=' || count(*) FROM iglesia.consentimiento
UNION ALL SELECT 'solicitudes_menor=' || count(*) FROM iglesia.validacion_menor
UNION ALL SELECT 'eventos=' || count(*) FROM iglesia.evento
UNION ALL SELECT 'inscripciones=' || count(*) FROM iglesia.inscripcion
UNION ALL SELECT 'reservas=' || count(*) FROM iglesia.politica_reserva
UNION ALL SELECT 'recaudos=' || count(*) FROM iglesia.recaudo
UNION ALL SELECT 'precios_historicos=' || count(*) FROM iglesia.etapa_version
UNION ALL SELECT 'movimientos=' || count(*) FROM iglesia.movimiento
UNION ALL SELECT 'saldos=' || count(*) FROM iglesia.saldo_participante
UNION ALL SELECT 'auditoria=' || count(*) FROM iglesia.auditoria;
SQL
printf 'Restauración aislada verificada duración_s=%s\n' "$(( $(date -u +%s) - started ))"
