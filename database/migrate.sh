#!/bin/sh
set -eu

set -- /opt/abonos/migrations/*.sql
if [ ! -r "$1" ]; then
    echo 'No se encontraron migraciones SQL legibles en /opt/abonos/migrations.' >&2
    exit 1
fi

for migration in "$@"; do
    printf 'Aplicando %s\n' "${migration##*/}"
    psql --no-psqlrc --no-password --set ON_ERROR_STOP=1 \
        --host=/var/run/postgresql --username=postgres --dbname=abonos --file="$migration"
done
