FROM node:24-bookworm-slim AS build

WORKDIR /app
COPY package.json package-lock.json ./
RUN --mount=type=secret,id=build_ca_bundle \
    if [ -s /run/secrets/build_ca_bundle ]; then \
      export NODE_EXTRA_CA_CERTS=/run/secrets/build_ca_bundle; \
    fi && npm ci --no-audit --no-fund
COPY . .
RUN npm run build && chmod -R a+rX dist

FROM nginx:stable-alpine

COPY --chmod=644 nginx.conf /etc/nginx/nginx.conf
COPY --from=build /app/dist/ /usr/share/nginx/html/
USER 101:101
EXPOSE 8080
ENTRYPOINT ["nginx"]
CMD ["-g", "daemon off;"]
