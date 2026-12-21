# ADR-022: The platform contract is a TypeScript suite on @jterrazz/test, run from two vantages

**Status:** Accepted
**Date:** 2026-10-24

## Context

`tools/smoke.sh` used to check what the deployed platform promises: 419 lines of
bash around a Python program, plus `tools/trigger-app-deploys.sh` for the fleet.
From one runner on the tailnet, it probed what each route's
`smoke.jterrazz.com/*` annotations say, and the certificates' expiry.

It never asked what must **not** work. An audit on 2026-10-24 found the holes it
could not see: a private host reachable from outside, an open NodePort, a
cluster-wide read of Secrets granted to the wrong identity. A machine on the
tailnet reaches everything, so it cannot tell what the internet reaches. The
script also logged in as root over SSH, with the deploy key, to read four
annotations.

Every other repository of the studio writes its tests on `@jterrazz/test`. Its
18.3 can question an API that is already deployed
(`specification.api({ url })`). It compares one whole exchange, never follows a
redirect, returns `unreachable: <reason>` as a result rather than an exception, and
includes the certificate.

## Decision

The platform's contract is a TypeScript suite under `specs/`, on
`@jterrazz/test`. It reads the live objects, never a list, and each claim is
checked from the place that can prove it.

- **Routes, certificates and the boundary** (`specs/specs/api/`). Each route
  answers as its annotations say. Each host presents a trusted certificate that
  covers it with more than 21 days left. From the internet, a private host never
  answers, and a public host refuses a request that names a private one.
- **What the API server holds** (`specs/specs/policy/`, `specs/specs/health/`):
  who may read Secrets, against an allow list; what the github-actions group
  reaches; Traefik's Service; who owns each namespace; the pods each network policy
  selects; the health of every workload, endpoint, certificate, synced secret and
  volume.
- **The ownership policy, on k3d** (`specs/specs/admission/`). Its cases pretend to
  be applications, which needs an administrator, so they run in the upgrade test
  and never on the live cluster.
- **The node, over the deploy's SSH connection** (`specs/specs/node/`), after every
  platform deploy: sshd's effective config, the firewall, automatic upgrades,
  Secret encryption and the Pod Security default.
- **Two vantages.** `watch.yaml` runs one job on the tailnet and one that never
  joins it. The second checks the public routes and the refusals. The internet
  cannot reach the API server, so that job reads the list of routes the first one
  saved.
- **CI reads the cluster as itself.** The tailnet job authenticates with its
  GitHub identity, as `connect-cluster` does, and reads as
  `github:jterrazz/studio-infrastructure`, bound to the read-only
  `platform-reader` role
  (`src/kubernetes/charts/cluster/templates/rbac/platform-reader.yaml`). These two
  test jobs hold no SSH key. A third, `drift`, uses the deploy key to compare the
  node and the platform with the tree.

### Why the suite is a project of its own

`specs/` is a private `cli` on Node, the kind `@jterrazz/typescript` gives to the
TypeScript suite of a product written in another language. The repository's root
stays `content`. A `package.json` there would make the whole repository a code
project, whose formatter rewrites every values file and page, and the toolchain
has no kind for a content repository with a suite.

It also held `make redeploy-apps` until 2026-10-25, when that became
`tools/deliver/redeploy-apps.py`.

## Consequences

- A hole of the kind the audit found now fails a scheduled run instead of waiting
  for the next audit. Each failure names the host and the reason:
  `unreachable: dns`, a status outside the contract, a margin in days.
- The workflows gain a Node toolchain and two runs of `npm ci`. The suite's
  lockfile pins its dependencies.
- The live Pod Security default is proved on the node, with its administrator
  `kubectl`. `platform-reader` may not create a pod, even in a dry run.
- The content check does not reach `specs/`, which has its own
  (`make check-specs`, in `check.yaml`). A content root able to hold a suite would
  merge the two again.

## Revisions

Revised 2026-12-21, for the folders `policy` and `node`, and Watch's third job.

Revised 2026-12-21: the certificate margin is 21 days, as the suite checks.

Revised 2026-10-25: `specs/specs/health` joined the suite, and the
`private_hostnames` inventory left with the list.

Revised 2026-10-27: the annotations it reads are `studio.jterrazz.com/smoke-*` ([ADR-029](029-an-app-is-declared-strictly-reads-its-own-secrets-and-is-reached-by-consent.md)).

Revised 2026-12-17. A human or agent now updates npm dependencies and the lockfile together.
