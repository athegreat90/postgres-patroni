# shellcheck shell=bash
# Shared helpers for the tests. Source it after `set -Eeuo pipefail`, with IMAGE set.
# Everything it creates has a unique name and is removed on exit.

# Pinned by digest like the scanner images in security.yml. Bump by hand.
ETCD_IMAGE="gcr.io/etcd-development/etcd@sha256:47d217be8ec4ca943954b5f4bf8029ee9bc0ffb05fbe2a44d579a1f640e03ed4" # v3.7.4

random_hex() { od -An -N12 -tx1 /dev/urandom | tr -d ' \n'; }

ID="pgp-$(random_hex | head -c 8)"
NET="${ID}-net"
WORK="$(mktemp -d)"
SUPER_PW="$(random_hex)"
REPL_PW="$(random_hex)"
REWIND_PW="$(random_hex)"
NODES=()
VOLUMES=()

log() { printf '%s [test] %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$*" >&2; }
fail() { log "FAIL: $*"; exit 1; }

cleanup() {
  local rc=$? n
  for n in "${NODES[@]}"; do
    if [ "$rc" -ne 0 ]; then
      echo "=== logs: ${ID}-${n} ===" >&2
      docker logs "${ID}-${n}" 2>&1 | tail -n 60 >&2 || true
    fi
    docker rm -f -v "${ID}-${n}" >/dev/null 2>&1 || true
  done
  for n in "${VOLUMES[@]}"; do docker volume rm "$n" >/dev/null 2>&1 || true; done
  docker network rm "$NET" >/dev/null 2>&1 || true
  rm -rf "$WORK"
  exit "$rc"
}
trap cleanup EXIT

write_config() { # write_config NODE
  cat > "${WORK}/$1.yml" <<YAML
scope: test-cluster
name: $1
restapi:
  listen: 0.0.0.0:8008
  connect_address: $1:8008
etcd3:
  hosts: etcd:2379
bootstrap:
  dcs:
    ttl: 20
    loop_wait: 5
    retry_timeout: 5
    postgresql:
      use_pg_rewind: true
  initdb:
    - encoding: UTF8
    - data-checksums
postgresql:
  listen: 0.0.0.0:5432
  connect_address: $1:5432
  authentication:
    superuser: {username: postgres, password: "${SUPER_PW}"}
    replication: {username: test_replication, password: "${REPL_PW}"}
    rewind: {username: test_rewind, password: "${REWIND_PW}"}
  pg_hba:
    - local all all trust
    - host replication test_replication all scram-sha-256
    - host all all all scram-sha-256
YAML
  # Readable by uid 70 inside the container; holds only throwaway credentials.
  chmod 0644 "${WORK}/$1.yml"
}

start_etcd() {
  docker network create "$NET" >/dev/null
  NODES+=(etcd)
  docker run -d --name "${ID}-etcd" --network "$NET" --network-alias etcd "$ETCD_IMAGE" \
    etcd --listen-client-urls http://0.0.0.0:2379 --advertise-client-urls http://etcd:2379 >/dev/null
}

start_node() { # start_node NODE
  write_config "$1"
  NODES+=("$1")
  VOLUMES+=("${ID}-$1-data")
  docker volume create "${ID}-$1-data" >/dev/null
  docker run -d --name "${ID}-$1" --network "$NET" --network-alias "$1" \
    -v "${ID}-$1-data:/var/lib/postgresql" -v "${WORK}/$1.yml:/etc/patroni.yml:ro" \
    "$IMAGE" >/dev/null
}

sql() { # sql NODE STATEMENT
  docker exec "${ID}-$1" psql -X -U postgres -d postgres -v ON_ERROR_STOP=1 -qtAc "$2"
}

rest() { # rest NODE PATH -> succeeds when Patroni answers 200
  docker exec "${ID}-$1" wget -q -O /dev/null "http://127.0.0.1:8008/$2" >/dev/null 2>&1
}

wait_for() { # wait_for DESCRIPTION COMMAND...
  local what="$1"; shift
  for _ in $(seq 1 60); do
    "$@" && return 0
    sleep 2
  done
  fail "timed out waiting for ${what}"
}

is_healthy() { [ "$(docker inspect -f '{{.State.Health.Status}}' "${ID}-$1")" = "healthy" ]; }
is_streaming() { # is_streaming LEADER REPLICA
  [ "$(sql "$1" "SELECT state FROM pg_stat_replication WHERE application_name = '$2'" 2>/dev/null)" = "streaming" ]
}
row_count() { [ "$(sql "$1" 'SELECT count(*) FROM canary' 2>/dev/null)" = "$2" ]; }

start_pair() { # etcd, leader n1 with one canary row, streaming replica n2
  start_etcd
  start_node n1
  wait_for "n1 to be leader" rest n1 primary
  sql n1 'CREATE TABLE canary (id int PRIMARY KEY); INSERT INTO canary VALUES (1)'
  start_node n2
  wait_for "n2 to stream from n1" is_streaming n1 n2
  wait_for "n2 to receive the canary row" row_count n2 1
}
