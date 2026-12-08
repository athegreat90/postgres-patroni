#!/usr/bin/env bash
# Checks the container is safe to start, then execs Patroni, which is the only
# PostgreSQL lifecycle manager here (the official docker-entrypoint.sh is not used).
set -Eeuo pipefail

log() { printf '%s [patroni-entrypoint] %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$*" >&2; }
fail() { log "ERROR: $*"; exit 1; }

# Anything other than starting the daemon (a shell, `postgres --version`,
# `patroni --validate-config ...`) runs untouched.
if [ "${1:-}" != "patroni" ] || [[ "${2:-}" == -* ]]; then
  exec "$@"
fi

data_mount=/var/lib/postgresql
config="${2:-/etc/patroni.yml}"

[ "$(id -u)" != "0" ] || fail "do not run as root; this image runs as the postgres user (uid 70)"

# The base image declares VOLUME ${data_mount}, so forgetting -v does not leave the
# path unmounted: Docker silently creates an anonymous volume (a 64-hex name) that is
# orphaned when the container is recreated. Treat that as a missing mount.
source_path="$(awk -v m="${data_mount}" '$5 == m { src = $4 } END { print src }' /proc/self/mountinfo)"
if [ -z "${source_path}" ] || [[ "${source_path}" =~ /volumes/[0-9a-f]{64}/_data$ ]]; then
  fail "data mount missing: mount a named volume or a host directory at ${data_mount}"
fi
[ -w "${data_mount}" ] \
  || fail "data mount ${data_mount} is not writable by uid $(id -u); chown the host directory to 70:70"

[ -f "${config}" ] && [ -r "${config}" ] \
  || fail "Patroni config ${config} is missing or not readable by uid $(id -u)"

# Symlinks and ".." are resolved first, so the data cannot leave the checked mount.
resolved="$(/opt/patroni/bin/python -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "${PGDATA}")"
[[ "${resolved}" == "${data_mount}"/* ]] \
  || fail "PGDATA ${PGDATA} (resolves to ${resolved}) is not inside the data mount ${data_mount}"

mkdir -p "$(dirname "${PGDATA}")" || fail "cannot create $(dirname "${PGDATA}")"

# The image owns these two locations; they override the config file so data always
# lands on the checked mount and the official PostgreSQL binaries are used.
export PATRONI_POSTGRESQL_DATA_DIR="${PGDATA}"
export PATRONI_POSTGRESQL_BIN_DIR=/usr/local/bin

exec "$@"
