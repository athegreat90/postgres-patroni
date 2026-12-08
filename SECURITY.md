# Security policy

## Reporting a vulnerability

Please report security problems privately through GitHub's
[private vulnerability reporting](https://github.com/athegreat90/postgres-patroni/security/advisories/new)
(Security tab, "Report a vulnerability") rather than a public issue. Include the image
tag, what you observed, and how to reproduce it.

## Supported versions

Images are built for the series listed in
[`.github/base-images.json`](.github/base-images.json) (currently `18`) and rebuilt when
the upstream base image changes. Only the latest build of each series is supported.

## What this image does and does not protect

- The container runs as the unprivileged `postgres` user. The base image is pinned by
  digest, and CI scans for fixable CRITICAL vulnerabilities, secrets and lint problems.
  Patroni and its Python dependencies are resolved at build time, not hash-pinned.
- **The Patroni REST API (8008) can restart, reinitialize and fail over the cluster.**
  By default it has no authentication. Set `restapi.authentication` and TLS, and never
  expose it beyond a trusted network.
- **etcd controls who is leader.** Anyone who can write to it can control the cluster.
  Enable etcd authentication and TLS.
- PostgreSQL (5432) traffic is not encrypted unless you configure `ssl`. Restrict
  `pg_hba` to the networks you use and prefer `scram-sha-256`.
- The config file contains database passwords. Keep it private and readable by uid 70 only.
