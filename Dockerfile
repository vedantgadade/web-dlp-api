# Build the matching BgUtils PO-token server from its official release.
FROM node:22-bookworm-slim AS pot-provider
RUN apt-get update && apt-get install -y --no-install-recommends git ca-certificates \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /opt
RUN git clone --depth 1 --branch 2.0.2 https://github.com/Brainicism/bgutil-ytdlp-pot-provider.git
WORKDIR /opt/bgutil-ytdlp-pot-provider/server
RUN npm ci --no-audit --no-fund \
    && npx tsc \
    && npm prune --omit=dev --no-audit --no-fund

FROM python:3.11-slim
RUN apt-get update && apt-get install -y --no-install-recommends \
    ffmpeg curl ca-certificates unzip \
    && rm -rf /var/lib/apt/lists/*

# Copy only the Node runtime and production provider files. The provider will
# listen on loopback only; it is never exposed as a public Render port.
COPY --from=pot-provider /usr/local/bin/node /usr/local/bin/node
COPY --from=pot-provider /opt/bgutil-ytdlp-pot-provider/server/node_modules /opt/bgutil-ytdlp-pot-provider/server/node_modules
COPY --from=pot-provider /opt/bgutil-ytdlp-pot-provider/server/build /opt/bgutil-ytdlp-pot-provider/server/build

RUN curl -fsSL https://deno.land/install.sh | sh
ENV PATH="/root/.deno/bin:$PATH"

WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY app ./app
COPY public ./public
RUN mkdir -p /app/app/downloads

ENV PYTHONUNBUFFERED=1
EXPOSE 8000
CMD ["sh","-c","set -eu; node /opt/bgutil-ytdlp-pot-provider/server/build/main.js --host 127.0.0.1 --port 4416 & provider_pid=$!; ready=0; for i in $(seq 1 30); do if curl -fsS http://127.0.0.1:4416/ping >/dev/null; then ready=1; break; fi; if ! kill -0 \"$provider_pid\" 2>/dev/null; then wait \"$provider_pid\"; exit 1; fi; sleep 1; done; if [ \"$ready\" -ne 1 ]; then echo 'PO-token provider did not become ready' >&2; kill \"$provider_pid\" 2>/dev/null || true; exit 1; fi; echo 'PO-token provider ready on localhost:4416'; exec uvicorn app.main:app --host 0.0.0.0 --port ${PORT:-8000}"]
