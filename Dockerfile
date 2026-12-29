FROM node:24-bookworm-slim AS webui-builder

WORKDIR /app
COPY webui/package.json webui/package-lock.json ./webui/
WORKDIR /app/webui
RUN npm ci
COPY webui/ ./
COPY packages/client-events/ /app/packages/client-events/
COPY packages/client-core/ /app/packages/client-core/
COPY daisy/command/locales/ /app/daisy/command/locales/
COPY daisy/channels/ /app/daisy/channels/
RUN mkdir -p /app/daisy/web && npm run build

FROM ghcr.io/astral-sh/uv:python3.12-bookworm-slim

RUN apt-get update && \
    apt-get install -y --no-install-recommends ca-certificates curl git bubblewrap openssh-client libmagic1 && \
    rm -rf /var/lib/apt/lists/*

WORKDIR /app

ENV VIRTUAL_ENV=/app/.venv
ENV PATH="/app/.venv/bin:$PATH"
RUN uv venv --seed "$VIRTUAL_ENV"

ARG DAISY_EXTRAS=
COPY pyproject.toml ./
RUN set -- && \
    for extra in $(printf '%s' "$DAISY_EXTRAS" | tr ',' ' '); do \
        set -- "$@" --extra "$extra"; \
    done && \
    uv pip install --python "$VIRTUAL_ENV/bin/python" --no-cache -r pyproject.toml "$@"

COPY README.md LICENSE THIRD_PARTY_NOTICES.md hatch_build.py ./
COPY docs/ docs/
COPY daisy/ daisy/
COPY scripts/install_channel_dependencies.py scripts/
COPY --from=webui-builder /app/daisy/web/dist/ daisy/web/dist/
RUN DAISY_SKIP_WEBUI_BUILD=1 uv pip install --python "$VIRTUAL_ENV/bin/python" --no-cache --no-deps .

ARG DAISY_CHANNELS=whatsapp
RUN for channel in $(printf '%s' "$DAISY_CHANNELS" | tr ',' ' '); do \
        python -m scripts.install_channel_dependencies "$channel"; \
    done

# Render's persistent disk hides any template baked into the data directory.
COPY deploy/render-config.json ./

RUN useradd -m -u 1000 -s /bin/bash daisy && \
    mkdir -p /home/daisy/.daisy && \
    chown -R daisy:daisy /home/daisy /app/.venv

COPY deploy/entrypoint.sh /usr/local/bin/entrypoint.sh
RUN sed -i 's/\r$//' /usr/local/bin/entrypoint.sh && chmod +x /usr/local/bin/entrypoint.sh

# Render mounts the disk as root. The entrypoint needs to fix ownership before dropping privileges.
USER root
ENV HOME=/home/daisy
ENV PYTHONUNBUFFERED=1 PYTHONFAULTHANDLER=1

EXPOSE 18790 8765

ENTRYPOINT ["entrypoint.sh"]
CMD ["status"]
