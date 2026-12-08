# CLAUDE.md

Guidance for Claude Code when working in this repository.

## What this is

A container image: official `postgres:18-alpine` + Patroni 4.x + pgBackRest 2.60. There
is no application code, only a `Dockerfile`, a `rootfs/` overlay, tests and CI.
`README.md` is the user guide; this file covers internals. **The repository is public:**
never commit private addresses, host names, domains, real role names or secrets.

## Commands

```bash
docker build -t postgres-patroni:test .
for t in smoke replica-clone resilience outage-recover; do ./test/$t-test.sh postgres-patroni:test; done
shellcheck --severity=warning rootfs/usr/local/bin/*.sh rootfs/usr/local/bin/gosu test/*.sh
docker buildx imagetools inspect docker.io/library/postgres:18-alpine --format '{{ .Manifest.Digest }}'
```

## Image internals

- `ENTRYPOINT` is `tini -- patroni-entrypoint.sh`, `CMD` is `patroni /etc/patroni.yml`.
  tini is PID 1 so Patroni's exit status reaches Docker (Patroni's own PID-1 mode
  exits 0 even when the daemon fails) and orphaned processes are reaped.
- The entrypoint guards only apply when starting the daemon; any other command runs
  untouched. The data-mount guard reads `/proc/self/mountinfo` and rejects anonymous
  volumes, because the base image's `VOLUME` means the path is always mounted.
- `patroni-healthcheck.py` probes `GET /health`.
- `gosu`: the upstream Go binary is deleted in its own layer and replaced by a
  `su-exec` wrapper; the build fails if `gosu` is not a script. Keep that guard.
- `apk add pgbackrest` pulls Alpine's `postgresql` into `/usr/bin`. The build asserts
  `postgres` still resolves to `/usr/local/bin`.
- `pgbackrest~2.60` fails the build if Alpine moves to another minor: that is a
  deliberate prompt to review and bump it. `patroni[etcd3,psycopg3]~=4.1.0` accepts
  4.1.x only; moving to a new minor is a deliberate change.

## Tests

`test/lib.sh` holds the shared setup: runtime-generated credentials, unique names,
cleanup trap, and the digest-pinned etcd image (bump by hand).

## Base image pinning and CI

`.github/base-images.json` is the source of truth: `default_series` (gets `:latest`)
and one `{ref, digest, note}` per series. CI passes `BASE_IMAGE=<ref>@<digest>`.

- `build.yml`: series x arch matrix on native runners; build, check that
  `postgres --version` matches the series, run all four tests, push by digest with SBOM
  and provenance, merge the manifest, attest. Tags: `<series>`, `<version>`,
  `<version>-<timestamp>`, `latest` (default series), `sha-<sha>-<series>`. Pull
  requests build and test only.
  No layer cache crosses runs, so every build installs current packages; the push step
  reuses the builder's local cache from the tested build.
- `base-image-watch.yml`: daily; bumps moved digests, commits, and calls `build.yml`.
  It also calls it when the published `:<series>` image's `base.digest` label differs
  from the pin, which retries a failed build.
  New Patroni releases alone do not trigger a rebuild.
- `security.yml`: shellcheck, hadolint, actionlint, gitleaks, Trivy (fixable CRITICAL
  fails). Scanner images are pinned by digest and bumped by hand.
- `publish-public` is best-effort and needs `GHCR_ADMIN_TOKEN`.

The image name comes from `github.repository`, so the GitHub repository must be named
`postgres-patroni`.

Adding a major means a new series entry, plus the version expectations in
`test/smoke-test.sh` (version and data directory), and the README. Existing
data directories are not upgraded by this image.

## Conventions

Conventional Commits. Bash with `set -Eeuo pipefail` and `log()` to stderr. Actions are
pinned to full commit SHAs. Workflows set `permissions: {}` and grant per job. LF line
endings are enforced by `.gitattributes`.
