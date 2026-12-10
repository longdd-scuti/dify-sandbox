# Build current sandbox source on the locally verified Python/Node runtime.
# docker build -f docker/local-runtime.dockerfile -t local/dify-sandbox:main-py3.14.10-node24.22.3 .
ARG RUNTIME_IMAGE=local/dify-sandbox:0.2.15-py3.14.10-node24.22.3-slim-entrypoint
FROM golang:1.26.10-trixie AS builder
RUN apt-get update && apt-get install -y --no-install-recommends gcc pkg-config libseccomp-dev && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY cmd ./cmd
COPY internal ./internal
COPY tests ./tests
# Windows checkouts may contain CRLF shell scripts embedded by Go.
RUN find internal -name '*.sh' -exec sed -i 's/\r$//' {} + \
 && CGO_ENABLED=1 go build -buildmode=c-shared -ldflags="-s -w" -o internal/core/runner/python/python.so ./cmd/lib/python \
 && CGO_ENABLED=1 go build -buildmode=c-shared -ldflags="-s -w" -o internal/core/runner/nodejs/nodejs.so ./cmd/lib/nodejs \
 && go build -ldflags="-s -w" -o /out/main ./cmd/server \
 && go build -ldflags="-s -w" -o /out/env ./cmd/dependencies

FROM ${RUNTIME_IMAGE}
USER root
WORKDIR /
ARG SOURCE_REVISION=unknown
LABEL org.opencontainers.image.revision=$SOURCE_REVISION
COPY --from=builder /out/main /main
COPY --from=builder /out/env /env
COPY conf/config.yaml /conf/config.yaml
COPY dependencies/python-requirements.txt /dependencies/python-requirements.txt
RUN /opt/python/bin/python3 -m pip install --no-cache-dir \
    'httpx==0.27.2' 'requests==2.33.0' 'jinja2==3.1.6' PySocks 'httpx[socks]' 'msgpack==1.2.3'
# Discard the previous sandbox's extracted native libraries; current /main
# embeds newly built libraries and extracts them when the runners initialize.
RUN rm -rf /var/sandbox/sandbox-nodejs /var/sandbox/sandbox-python \
 && /opt/python/bin/python3 -c 'import sys; assert sys.version_info[:3] == (3, 14, 10), sys.version' \
 && /usr/local/bin/node -e 'if (process.version !== "v24.22.3") process.exit(1)' \
 && /env && rm /env
EXPOSE 8194
ENTRYPOINT ["/entrypoint.sh"]
