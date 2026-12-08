# image

Branch: `feat/initial-image` (from `main`).

## Objective
Publishable image `ghcr.io/athegreat90/postgres-patroni`: `postgres:18-alpine` plus
Patroni and pgBackRest, with CI that builds, tests and publishes multi-arch images.

## Scope and constraints
Only this repository. Public repository: no private addresses, names or secrets. No
GitHub repository creation, push or image publishing without the owner's go-ahead.

## Tasks
- [x] T1 image and cluster tests (smoke, replica clone, failover, full outage): 62e7d35.
- [x] T2 CI: build, base-image watch, security, Dependabot: 7645cc4.
- [x] T3 README, SECURITY, CLAUDE: the commit that adds this file.
- [x] T5 review follow-ups: PGDATA guard 3fb3e63 (RED then GREEN in the smoke test), no
  cross-run layer cache c7affde, checked-out revision ac3ab22, rebuild retry 81e0dea.
- [ ] T4 create the GitHub repository, push, open the PR, confirm CI (owner-gated).

## Acceptance and evidence (local, amd64 only)
- `docker build` succeeds: PostgreSQL 18.7, Patroni 4.1.5, pgBackRest 2.60.1.
- All four test scripts pass.
- shellcheck, hadolint (info-level DL3066 only), actionlint: pass.
- Trivy fixable CRITICAL: none. gitleaks over the full history: no leaks.
- Not verified: arm64 build and tests, and any GitHub Actions run.
- Test-first: not applied; the image and its tests were written together, so there is no
  recorded failing run for the behavior (one test assertion was corrected after a failure).

## Next step
T4.
