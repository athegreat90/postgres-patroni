# syntax=docker/dockerfile:1.19

# CI passes BASE_IMAGE as <ref>@<digest> from .github/base-images.json. The default
# only makes a bare local `docker build .` work.
ARG BASE_IMAGE="docker.io/library/postgres:18-alpine"
FROM ${BASE_IMAGE}

ARG BASE_IMAGE
ARG BASE_IMAGE_REF="${BASE_IMAGE}"
ARG BASE_IMAGE_DIGEST=""
ARG BUILD_DATE=""
ARG VCS_REF=""

LABEL org.opencontainers.image.title="postgres-patroni" \
      org.opencontainers.image.description="PostgreSQL managed by Patroni, with pgBackRest" \
      org.opencontainers.image.base.name="${BASE_IMAGE_REF}" \
      org.opencontainers.image.base.digest="${BASE_IMAGE_DIGEST}" \
      org.opencontainers.image.created="${BUILD_DATE}" \
      org.opencontainers.image.revision="${VCS_REF}"

USER root

# The Alpine pgbackrest package depends on Alpine's own `postgresql`, which lands in
# /usr/bin. The server this image runs is the official one in /usr/local/bin; the
# final `postgres --version` check fails the build if that ever stops winning.
# bash is already in the base image; pip is removed once Patroni is installed.
# hadolint ignore=DL3013,DL3017,DL3018
RUN set -eux; \
    apk upgrade --no-cache; \
    apk add --no-cache "pgbackrest~2.60" python3 su-exec tini; \
    python3 -m venv /opt/patroni; \
    /opt/patroni/bin/pip install --no-cache-dir "patroni[etcd3,psycopg3]~=4.1.0"; \
    /opt/patroni/bin/pip uninstall -y pip; \
    rm -f /usr/local/bin/gosu

# The upstream image's Go `gosu` binary is deleted above (scanners flag its bundled Go
# standard library, and this image never needs it); rootfs/ supplies a su-exec wrapper
# with the same interface at the same path. The explicit delete matters: scanners
# still report a binary that is only overwritten, not removed.
COPY rootfs/ /

ENV PATH="/usr/local/sbin:/usr/local/bin:/opt/patroni/bin:/usr/sbin:/usr/bin:/sbin:/bin" \
    PGDATA="/var/lib/postgresql/${PG_MAJOR}/docker"

RUN set -eux; \
    chmod 0755 /usr/local/bin/patroni-entrypoint.sh /usr/local/bin/patroni-healthcheck.py \
               /usr/local/bin/gosu; \
    test "$(head -c 2 /usr/local/bin/gosu)" = '#!'; \
    test "$(command -v postgres)" = /usr/local/bin/postgres; \
    case "$(postgres --version)" in *" ${PG_MAJOR}."*) ;; *) exit 1 ;; esac; \
    patroni --version; \
    pgbackrest version

# 5432 SQL and streaming replication, 8008 Patroni REST API
EXPOSE 5432 8008

USER postgres

# Patroni shuts PostgreSQL down cleanly and releases the leader lock on SIGTERM (the
# base image's SIGINT is meant for a bare postmaster).
STOPSIGNAL SIGTERM

HEALTHCHECK --interval=10s --timeout=5s --start-period=60s --retries=6 \
    CMD ["/usr/local/bin/patroni-healthcheck.py"]

ENTRYPOINT ["/sbin/tini", "--", "/usr/local/bin/patroni-entrypoint.sh"]
CMD ["patroni", "/etc/patroni.yml"]
