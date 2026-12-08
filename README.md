# postgres-patroni

The official [`postgres:18-alpine`](https://hub.docker.com/_/postgres) image plus
[Patroni](https://patroni.readthedocs.io/) 4.x and [pgBackRest](https://pgbackrest.org/)
2.60, for running a highly available PostgreSQL cluster. Published for `linux/amd64`
and `linux/arm64`.

Patroni is the **only** PostgreSQL lifecycle manager here. The official image's
`docker-entrypoint.sh` is not used, so `POSTGRES_*` variables and
`/docker-entrypoint-initdb.d/` do **nothing**; configure bootstrap in the Patroni file.

## Image

```
ghcr.io/athegreat90/postgres-patroni
```

| Tag | Meaning |
|-----|---------|
| `latest` | Latest build of the default series (18). A future major would move it. |
| `18` | Latest build of that major (moves) |
| `18.x` | Latest build of that exact PostgreSQL version (moves with base-image rebuilds) |
| `18.x-YYYYMMDD-HHmmss` | Timestamped build that is never moved: **use this in production** |
| `sha-<git-sha>-18` | Build of a specific commit |

Do not point a database at a moving tag with an auto-updater. A PostgreSQL major
upgrade is never automatic: an 18 data directory cannot be started by another major.

## Run

You need a reachable etcd (v3 API) and one config file per node.

```yaml
# patroni.yml for node1 (replace every <...> value)
scope: my-cluster
name: node1
restapi:
  listen: 0.0.0.0:8008
  connect_address: node1:8008
etcd3:
  hosts: etcd:2379
bootstrap:
  dcs:
    postgresql:
      use_pg_rewind: true
  initdb:
    - encoding: UTF8
    - data-checksums
postgresql:
  listen: 0.0.0.0:5432
  connect_address: node1:5432
  authentication:
    superuser: {username: postgres, password: "<superuser-password>"}
    replication: {username: replication_user, password: "<replication-password>"}
    rewind: {username: rewind_user, password: "<rewind-password>"}
  pg_hba:
    - local all all trust
    - host replication replication_user <cluster-cidr> scram-sha-256
    - host all all <client-cidr> scram-sha-256
```

```bash
docker run -d --name node1 --hostname node1 \
  --restart unless-stopped --stop-timeout 60 \
  -v node1-data:/var/lib/postgresql \
  -v "$PWD/patroni.yml:/etc/patroni.yml:ro" \
  ghcr.io/athegreat90/postgres-patroni:18
```

Start the other nodes the same way with their own `name`, `connect_address` values and
volume. An empty node clones the leader by itself.

## Contract

| Item | Value |
|------|-------|
| User | `postgres` (uid/gid 70) |
| Data mount | `/var/lib/postgresql`, **required** |
| Data directory | `/var/lib/postgresql/18/docker` (overrides `postgresql.data_dir`) |
| Binaries | `/usr/local/bin` (overrides `postgresql.bin_dir`) |
| Config | `/etc/patroni.yml`, readable by uid 70 |
| Ports | `5432` PostgreSQL, `8008` Patroni REST API |
| Stop signal | `SIGTERM` |
| Watchdog | not supported |

The container refuses to start, with a `[patroni-entrypoint] ERROR` line, when:

- the data mount is missing (including the anonymous volume Docker creates when you
  forget `-v`);
- the data mount is not writable (for a host directory: `chown 70:70` it);
- `PGDATA` does not resolve (symlinks and `..` included) to a path inside the data mount;
- the config file is missing or unreadable.

**Config file permissions.** It holds passwords: keep it out of version control and
make it readable by uid 70 only (`chown 70 patroni.yml && chmod 400 patroni.yml`).

**Shutdown.** Give it time (`--stop-timeout 60` or `stop_grace_period: 60s`) so
PostgreSQL stops cleanly and the leader lock is released. While the cluster is
**paused**, Patroni leaves PostgreSQL running on exit, so stopping the container then
kills it uncleanly.

## Health check

Healthy when `GET /health` on the Patroni REST API answers 200, which means PostgreSQL
is running, as leader **or** replica. It does not check replication lag. Route traffic
with `/primary` and `/replica` instead. The probe reads `restapi` (and `ctl` client
certificates) from `/etc/patroni.yml`.

## pgBackRest

The `pgbackrest` binary is installed; nothing is configured. Mount your own
`/etc/pgbackrest/pgbackrest.conf` and set `archive_command`,
`create_replica_methods` or scheduling in your deployment.

The Alpine `pgbackrest` package depends on Alpine's `postgresql` package, so the image
also carries those binaries under `/usr/bin`. They are not used: `/usr/local/bin`
comes first in `PATH` and Patroni is pinned to it.

## Build and test

```bash
docker build -t postgres-patroni:test .
./test/smoke-test.sh postgres-patroni:test          # leader, versions, guards, clean stop
./test/replica-clone-test.sh postgres-patroni:test  # empty replica clones and streams
./test/resilience-test.sh postgres-patroni:test     # failover and pg_rewind
./test/outage-recover-test.sh postgres-patroni:test # everything killed, then restarted
```

The tests need only Docker; they create uniquely named resources and remove them.
See [`CLAUDE.md`](CLAUDE.md) for internals and the release pipeline, and
[`SECURITY.md`](SECURITY.md) before exposing any port.
