#!/usr/bin/env bash
set -euo pipefail
umask 077

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.."
kind="${1:-}"
case "$kind" in daily|weekly) ;; *) echo "Uso: respaldo.sh daily|weekly" >&2; exit 2 ;; esac
: "${BACKUP_REMOTE:?Indica el remoto y bucket de rclone}"
: "${BACKUP_AGE_PUBLIC_KEY:?Indica el destinatario público de age}"

work="${BACKUP_WORK_DIR:-$PWD/.backup-work}"
mkdir -p -- "$work"
exec 9>"$work/respaldo.lock"
flock -n 9
stage="$(mktemp -d "$work/generacion.XXXXXX")"
started="$(date -u +%s)"
backup_type=diario
if [[ "$kind" == weekly ]]; then backup_type=semanal; fi
verified_hash=
verified_size=
record_result() {
  local code=$?
  local result=fallo
  if (( code == 0 )); then result=exito; fi
  if ! docker compose exec -T -u postgres db psql -X -q -v ON_ERROR_STOP=1 -U postgres -d abonos \
      -v inicio="$started" -v tipo="$backup_type" -v resultado="$result" \
      -v checksum="$verified_hash" -v bytes="$verified_size" <<'SQL'
INSERT INTO iglesia.respaldo(tipo, inicio, fin, resultado, checksum, bytes)
VALUES (:'tipo', to_timestamp(:'inicio'::bigint), clock_timestamp(), :'resultado',
        nullif(:'checksum', ''), nullif(:'bytes', '')::bigint);
SQL
  then
    echo "No se pudo registrar la ejecución del respaldo en PostgreSQL." >&2
    if (( code == 0 )); then code=1; fi
  fi
  rm -rf -- "$stage"
  exit "$code"
}
trap record_result EXIT
mkdir -- "$stage/payload"

docker compose exec -T -u postgres db pg_dump -Fc -U postgres -d abonos > "$stage/payload/postgresql.dump"
version="$(git rev-parse HEAD)"
if [[ "${APP_ENV:-development}" == production && -n "$(git status --porcelain)" ]]; then
  echo "Identifica y versiona la configuración desplegada antes de respaldar en producción." >&2
  exit 1
fi
git archive --format=tar.gz -o "$stage/payload/despliegue.tar.gz" "$version"
if [[ -n "${BACKUP_ASSETS_DIR:-}" ]]; then
  tar -czf "$stage/payload/archivos.tar.gz" -C "$BACKUP_ASSETS_DIR" .
fi
if [[ -n "${BACKUP_RUNTIME_CONFIG_DIR:-}" ]]; then
  tar -czf "$stage/payload/configuracion-local.tar.gz" -C "$BACKUP_RUNTIME_CONFIG_DIR" .
fi
date_utc="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
python3 - "$stage/payload" "$kind" "$version" "$date_utc" <<'PY'
import hashlib
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])
files = {}
for path in sorted(root.iterdir()):
    with path.open("rb") as stream:
        files[path.name] = {"bytes": path.stat().st_size, "sha256": hashlib.file_digest(stream, "sha256").hexdigest()}
manifest = dict(tipo=sys.argv[2], commit=sys.argv[3], fecha=sys.argv[4], archivos=files)
(root / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
PY

name="$(date -u +%Y%m%dT%H%M%SZ)-${stage##*.}.tar.age"
archive="$stage/$name"
tar -cf - -C "$stage/payload" . | age -r "$BACKUP_AGE_PUBLIC_KEY" -o "$archive"
destination="${BACKUP_REMOTE%/}/$kind/$name"
rclone copyto --immutable "$archive" "$destination"
local_hash="$(sha256sum "$archive" | cut -d ' ' -f 1)"
local_size="$(wc -c < "$archive")"
uploaded="$(rclone cat "$destination" | python3 -c '
import hashlib, sys
digest = hashlib.sha256()
size = 0
for chunk in iter(lambda: sys.stdin.buffer.read(1024 * 1024), b""):
    digest.update(chunk)
    size += len(chunk)
print(f"{digest.hexdigest()} {size}")
')"
if [[ "$uploaded" != "$local_hash $local_size" ]]; then
  echo "El respaldo remoto no coincide con el SHA-256 y tamaño locales." >&2
  exit 1
fi
printf '{"sha256":"%s","bytes":%s,"fecha":"%s"}\n' "$local_hash" "$local_size" "$date_utc" > "$stage/verified.json"
rclone copyto --immutable "$stage/verified.json" "$destination.verified.json"
verified_hash="$local_hash"
verified_size="$local_size"
printf 'Respaldo verificado tipo=%s bytes=%s sha256=%s duración_s=%s objeto=%s\n' \
  "$kind" "$local_size" "$local_hash" "$(( $(date -u +%s) - started ))" "$name"

if [[ -n "${BACKUP_RETENTION_RCLONE_CONFIG:-}" ]]; then
  keep="${BACKUP_DAILY_RETENTION:-7}"
  if [[ "$kind" == weekly ]]; then keep="${BACKUP_WEEKLY_RETENTION:-4}"; fi
  [[ "$keep" =~ ^[1-9][0-9]*$ ]]
  rclone --config "$BACKUP_RETENTION_RCLONE_CONFIG" lsf --files-only "${BACKUP_REMOTE%/}/$kind/" > "$stage/lista"
  # Rotate only archived files previously verified by this job.
  python3 - "$stage/lista" "$keep" > "$stage/antiguos" <<'PYTHON'
import re
import sys
from pathlib import Path

names = set(Path(sys.argv[1]).read_text().splitlines())
verified = sorted((
    name for name in names if re.fullmatch(r"[0-9]{8}T[0-9]{6}Z-[a-zA-Z0-9]{6}\.tar\.age", name)
    and name + ".verified.json" in names
), reverse=True)
for name in verified[int(sys.argv[2]):]:
    print(name)
PYTHON
  while IFS= read -r old; do
    if [[ "$old" != "$name" ]]; then
      rclone --config "$BACKUP_RETENTION_RCLONE_CONFIG" deletefile "${BACKUP_REMOTE%/}/$kind/$old"
      rclone --config "$BACKUP_RETENTION_RCLONE_CONFIG" deletefile "${BACKUP_REMOTE%/}/$kind/$old.verified.json"
    fi
  done < "$stage/antiguos"
fi
