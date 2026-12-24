# syntax=docker/dockerfile:1
# Independent build: no pre-existing local image or DHI credentials required.
FROM golang:1.26.10-trixie@sha256:fd9a91f0ece5664556f4851d06dce5e5b505a71166dffd385a03ba9d200b6983 AS builder
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends gcc pkg-config libseccomp-dev ca-certificates curl xz-utils \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download && go mod verify
COPY cmd ./cmd
COPY internal ./internal
RUN find internal -name '*.sh' -exec sed -i 's/\r$//' {} + \
 && CGO_ENABLED=1 go build -trimpath -buildmode=c-shared -ldflags="-s -w" -o internal/core/runner/python/python.so ./cmd/lib/python \
 && CGO_ENABLED=1 go build -trimpath -buildmode=c-shared -ldflags="-s -w" -o internal/core/runner/nodejs/nodejs.so ./cmd/lib/nodejs \
 && go build -trimpath -ldflags="-s -w" -o /out/main ./cmd/server \
 && go build -trimpath -ldflags="-s -w" -o /out/env ./cmd/dependencies
ARG TARGETARCH
# Checksums from https://nodejs.org/dist/v24.24.0/SHASUMS256.txt.
RUN case "$TARGETARCH" in \
      amd64) node_arch=x64; node_sha=e18f625c59096773a08eabc889e41a9b44a265478ca3ad36441b66f8216dde17 ;; \
      arm64) node_arch=arm64; node_sha=1d72b6c0f94bed300f455af7a57c373b1b899cf6768c51176b336a200db5de31 ;; \
      *) echo "Unsupported architecture: $TARGETARCH"; exit 1 ;; \
    esac \
 && curl --fail --show-error --location --retry 3 "https://nodejs.org/dist/v24.24.0/node-v24.24.0-linux-${node_arch}.tar.xz" -o /tmp/node.tar.xz \
 && printf '%s  /tmp/node.tar.xz\n' "$node_sha" | sha256sum -c - \
 && mkdir /out/node \
 && tar -xJf /tmp/node.tar.xz -C /out/node --strip-components=1

FROM python:3.14.10-slim-trixie@sha256:f57c4c23b985d95deea5bc5249e2f9c8a512b4cc9d5d3fd31900cbd2f5f0a604
ENV DEBIAN_FRONTEND=noninteractive \
    PYTHON_PATH=/usr/local/bin/python3 \
    NODEJS_PATH=/usr/local/bin/node \
    DEBUG=false
WORKDIR /
ARG SOURCE_REVISION=unknown
LABEL org.opencontainers.image.title="Dify Sandbox clean runtime" \
      org.opencontainers.image.revision=$SOURCE_REVISION \
      org.opencontainers.image.source="https://github.com/langgenius/dify-sandbox"
RUN apt-get update \
 && apt-get install -y --no-install-recommends bash ca-certificates libseccomp2 libstdc++6 passwd \
 && rm -rf /var/lib/apt/lists/*
COPY docker/clean-python-requirements.txt /opt/build/requirements.txt
RUN python3 -m pip install --no-cache-dir --only-binary=:all: -r /opt/build/requirements.txt \
 && python3 -m pip check
COPY --from=builder /out/main /main
COPY --from=builder /out/env /env
COPY --from=builder /out/node/bin/node /usr/local/bin/node
COPY conf/config.yaml /conf/config.yaml
COPY dependencies/python-requirements.txt /dependencies/python-requirements.txt
COPY docker/clean-entrypoint.sh /entrypoint.sh
RUN sed -i 's/\r$//' /entrypoint.sh && chmod 755 /entrypoint.sh \
 && python3 -c 'import sys; assert sys.version_info[:3] == (3, 14, 10), sys.version' \
 && node -e 'if (process.version !== "v24.24.0") process.exit(1)' \
 && /env && rm /env
# The supervisor requires root for chroot/setuid; individual code runs drop UID.
USER root
EXPOSE 8194
ENTRYPOINT ["/entrypoint.sh"]
