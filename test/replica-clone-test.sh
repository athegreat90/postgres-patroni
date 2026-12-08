#!/usr/bin/env bash
# An empty second node clones the leader, becomes a healthy replica and streams.
set -Eeuo pipefail

IMAGE="${1:?usage: replica-clone-test.sh IMAGE}"
# shellcheck source=test/lib.sh
. "$(dirname "$0")/lib.sh"

start_pair
sql n1 'INSERT INTO canary VALUES (2)'
wait_for "streamed row on n2" row_count n2 2
[ "$(sql n2 'SELECT pg_is_in_recovery()')" = "t" ] || fail "n2 is not a replica"
wait_for "n1 to be healthy" is_healthy n1
wait_for "n2 to be healthy" is_healthy n2

log "OK: empty replica cloned, streams, and is healthy like the leader"
