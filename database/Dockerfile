FROM postgres:17-bookworm

COPY --chmod=755 10-app-role.sh /docker-entrypoint-initdb.d/
# Existing Windows checkouts may still contain CRLF line endings.
RUN sed -i 's/\r$//' /docker-entrypoint-initdb.d/10-app-role.sh
COPY --chmod=644 20-schema-v1.sql 30-public-portal.sql /docker-entrypoint-initdb.d/
COPY --chmod=644 migrations/*.sql /opt/abonos/migrations/
