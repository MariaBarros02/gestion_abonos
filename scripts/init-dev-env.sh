#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
if [[ -e .env || -L .env ]]; then
  echo "La configuración local .env ya existe."
  exit 0
fi

admin_password="$(openssl rand -hex 32)"
app_password="$(openssl rand -hex 32)"

umask 077
temporary_env="$(mktemp .env.XXXXXX)"
trap 'rm -f -- "$temporary_env"' EXIT
{
  printf 'POSTGRES_ADMIN_PASSWORD=%s\n' "$admin_password"
  printf 'POSTGRES_APP_PASSWORD=%s\n' "$app_password"
} > "$temporary_env"

# Publica el archivo completo y falla si otro proceso ya creó .env.
ln -T -- "$temporary_env" .env
echo "Credenciales locales guardadas en .env."
