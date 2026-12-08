#!/usr/bin/env bash
# One etcd + one Patroni node: healthy leader, expected versions, the data-mount
# guards, and a clean PostgreSQL shutdown on `docker stop`.
set -Eeuo pipefail

IMAGE="${1:?usage: smoke-test.sh IMAGE}"
# shellcheck source=test/lib.sh
. "$(dirname "$0")/lib.sh"

log "1/4 startup is refused without a usable data mount"
out="$(timeout 60 docker run --rm "$IMAGE" 2>&1)" && fail "started without a data mount"
grep -q 'data mount missing' <<< "$out" || fail "unclear error without a data mount: $out"
VOLUMES+=("${ID}-ro")
docker volume create "${ID}-ro" >/dev/null
out="$(timeout 60 docker run --rm -v "${ID}-ro:/var/lib/postgresql:ro" "$IMAGE" 2>&1)" \
  && fail "started with a read-only data mount"
grep -q 'not writable' <<< "$out" || fail "unclear error with a read-only data mount: $out"

log "2/4 single node becomes a healthy leader"
start_etcd
start_node n1
wait_for "n1 to be leader" rest n1 primary
wait_for "n1 to be healthy" is_healthy n1

log "3/4 versions, user and data directory"
server="$(sql n1 'SHOW server_version')"
patroni="$(docker exec "${ID}-n1" patroni --version)"
backrest="$(docker exec "${ID}-n1" pgbackrest version)"
case "$server" in 18.*) ;; *) fail "unexpected PostgreSQL version '$server'" ;; esac
case "$patroni" in "patroni 4."*) ;; *) fail "unexpected Patroni version '$patroni'" ;; esac
case "$backrest" in "pgBackRest 2.60."*) ;; *) fail "unexpected pgBackRest version '$backrest'" ;; esac
[ "$(sql n1 'SHOW data_directory')" = "/var/lib/postgresql/18/docker" ] || fail "unexpected data directory"
[ "$(docker exec "${ID}-n1" id -u)" = "70" ] || fail "not running as uid 70"

log "4/4 docker stop shuts PostgreSQL down cleanly"
docker stop -t 60 "${ID}-n1" >/dev/null
code="$(docker inspect -f '{{.State.ExitCode}}' "${ID}-n1")"
[ "$code" = "0" ] || fail "exit code $code after docker stop"
state="$(docker run --rm -v "${ID}-n1-data:/var/lib/postgresql" "$IMAGE" \
  pg_controldata /var/lib/postgresql/18/docker | grep '^Database cluster state')"
grep -q 'shut down$' <<< "$state" || fail "unclean shutdown: $state"

log "OK: PostgreSQL ${server}, ${patroni}, ${backrest}"
