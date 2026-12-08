#!/usr/bin/env bash
# SIGKILL the leader while it holds a row the replica never received: the replica
# must promote, and the old leader must rejoin as a replica through pg_rewind.
set -Eeuo pipefail

IMAGE="${1:?usage: resilience-test.sh IMAGE}"
# shellcheck source=test/lib.sh
. "$(dirname "$0")/lib.sh"

start_pair

log "1/3 cut n2 off, write a row only n1 has, kill n1"
docker network disconnect "$NET" "${ID}-n2"
sql n1 'INSERT INTO canary VALUES (999)'
docker kill "${ID}-n1" >/dev/null
docker network connect --alias n2 "$NET" "${ID}-n2"

log "2/3 n2 promotes"
wait_for "n2 to be promoted" rest n2 primary
row_count n2 1 || fail "n2 has the row it should never have received; no divergence to test"
sql n2 'INSERT INTO canary VALUES (2)'

log "3/3 old leader rejoins with pg_rewind"
docker start "${ID}-n1" >/dev/null
wait_for "n1 to stream from n2" is_streaming n2 n1
wait_for "n1 to converge" row_count n1 2
[ "$(sql n1 'SELECT count(*) FROM canary WHERE id = 999')" = "0" ] || fail "diverged row survived on n1"
logs="$(docker logs "${ID}-n1" 2>&1)"
grep -q 'running pg_rewind from .*host=n2' <<< "$logs" || fail "pg_rewind did not run on n1"
wait_for "n1 to be healthy" is_healthy n1

log "OK: replica promoted and old leader rejoined through pg_rewind"
