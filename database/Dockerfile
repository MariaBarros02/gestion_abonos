FROM postgres:17-bookworm

COPY --chmod=755 10-app-role.sh /docker-entrypoint-initdb.d/
COPY --chmod=644 20-schema-v1.sql 30-public-portal.sql /docker-entrypoint-initdb.d/
