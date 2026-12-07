FROM python:3.12-slim-bookworm

WORKDIR /app
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
COPY requirements.txt ./
RUN --mount=type=secret,id=build_ca_bundle \
    if [ -s /run/secrets/build_ca_bundle ]; then \
      export PIP_CERT=/run/secrets/build_ca_bundle; \
    fi && \
    python -m pip install --disable-pip-version-check --no-cache-dir --require-hashes -r requirements.txt

COPY app ./app
RUN chmod -R a+rX /app/app
USER 10001:10001
EXPOSE 8000
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
