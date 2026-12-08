#!/usr/bin/env bash
# Full outage: etcd and every PostgreSQL node SIGKILLed at once, then restarted. The
# cluster must return by itself with its data and exactly one leader.
set -Eeuo pipefail

IMAGE="${1:?usage: outage-recover-test.sh IMAGE}"
# shellcheck source=test/lib.sh
. "$(dirname "$0")/lib.sh"

start_pair
sql n1 'INSERT INTO canary VALUES (2)'
wait_for "streamed row on n2" row_count n2 2

log "1/2 SIGKILL everything"
docker kill "${ID}-n1" "${ID}-n2" "${ID}-etcd" >/dev/null

log "2/2 restart and check recovery"
docker start "${ID}-etcd" "${ID}-n1" "${ID}-n2" >/dev/null
one_leader_streaming() {
  if rest n1 primary; then is_streaming n1 n2; else rest n2 primary && is_streaming n2 n1; fi
}
wait_for "a leader with a streaming replica" one_leader_streaming
leaders=0
for n in n1 n2; do
  if rest "$n" primary; then leaders=$((leaders + 1)); fi
  wait_for "intact data on $n" row_count "$n" 2
  wait_for "$n to be healthy" is_healthy "$n"
done
[ "$leaders" = "1" ] || fail "expected exactly one leader, found $leaders"

log "OK: cluster returned with its data and exactly one leader"
