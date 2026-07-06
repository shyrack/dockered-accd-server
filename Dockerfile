# syntax=docker/dockerfile:1

FROM alpine:3

ARG ACCD_VERSION=0.3.262
ARG ACCD_SHA256=948df7d4d38ca014cbc626dbf438eddf1724360b688965f77957999683bd17c6

RUN <<EOF
set -eux

# Install runtime dependencies (wget is provided by the base image)
apk add --no-cache \
    libbsd \
    libseccomp \
    netcat-openbsd \
    tini

# Download, verify and install the accd binary and its license
wget -q "https://github.com/renaudallard/assettocorsa_competizione_server/releases/download/${ACCD_VERSION}/accd-${ACCD_VERSION}-alpine-x86_64.tar.gz" \
    -O /tmp/accd.tar.gz
echo "${ACCD_SHA256}  /tmp/accd.tar.gz" | sha256sum -c
tar xz -C /tmp -f /tmp/accd.tar.gz
install -m 0755 "/tmp/accd-${ACCD_VERSION}-alpine-x86_64/bin/accd" /usr/local/bin/accd
mkdir -p /usr/local/share/doc/accd
install -m 0644 "/tmp/accd-${ACCD_VERSION}-alpine-x86_64/LICENSE" /usr/local/share/doc/accd/LICENSE
rm -rf /tmp/accd.tar.gz "/tmp/accd-${ACCD_VERSION}-alpine-x86_64"
EOF

# Default configuration templates, seeded into the config volume on first run
COPY cfg-default/ /opt/accd/cfg-default/

# Entrypoint: seed defaults into the mounted volume once, then reuse edits
COPY --chmod=0755 <<'EOF' /usr/local/bin/docker-entrypoint.sh
#!/bin/sh
set -eu

# On first run the mounted config volume is empty: seed it with the bundled
# defaults so an operator has editable files. On every later start the
# existing (edited) files are kept and read as-is.
if [ ! -f /app/cfg/configuration.json ]; then
    mkdir -p /app/cfg
    cp /opt/accd/cfg-default/*.json /app/cfg/
fi
mkdir -p /app/results

exec accd "$@"
EOF

ARG UID=1000
ARG GID=1000

RUN set -eux; \
    addgroup --gid "$GID" assetto-corsa-competizione; \
    adduser --uid "$UID" --ingroup assetto-corsa-competizione \
    --home /home/assetto-corsa-competizione \
    --shell /sbin/nologin \
    --disabled-password \
    assetto-corsa-competizione

RUN mkdir -p /app/cfg /app/results && chown -R assetto-corsa-competizione:assetto-corsa-competizione /app

WORKDIR /app

VOLUME /app

LABEL \
    org.opencontainers.image.title="Dockered ACCD Server" \
    org.opencontainers.image.description="Clean-room native Assetto Corsa Competizione dedicated server (accd)" \
    org.opencontainers.image.licenses="MIT"

STOPSIGNAL SIGTERM

EXPOSE 9232/tcp
EXPOSE 9231/udp
EXPOSE 8999/udp

HEALTHCHECK --interval=30s --timeout=10s --start-period=15s --retries=3 \
    CMD nc -z localhost 9232 || exit 1

USER assetto-corsa-competizione

ENTRYPOINT ["/sbin/tini", "-g", "--", "/usr/local/bin/docker-entrypoint.sh"]
