FROM postgres:17-bookworm

COPY --chmod=755 10-app-role.sh /docker-entrypoint-initdb.d/
COPY --chmod=755 migrate.sh /usr/local/bin/abonos-migrate
COPY --chmod=755 sync-app-password.sh /usr/local/bin/abonos-sync-app-password
COPY --chmod=644 migrations/*.sql /opt/abonos/migrations/
# Existing Windows checkouts may still contain CRLF line endings.
RUN sed -i 's/\r$//' /docker-entrypoint-initdb.d/10-app-role.sh \
        /usr/local/bin/abonos-migrate /usr/local/bin/abonos-sync-app-password \
    && chmod 755 /opt/abonos /opt/abonos/migrations
COPY --chmod=644 20-schema-v1.sql 30-public-portal.sql /docker-entrypoint-initdb.d/
