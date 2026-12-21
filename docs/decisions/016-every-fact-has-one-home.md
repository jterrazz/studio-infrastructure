# ADR-016: Every fact has one home, and the cluster is discovered, not listed

**Status:** Accepted
**Date:** 2026-10-24

## Context

A fact written twice drifts. This tree held many such pairs: a tool's version in
Ansible and in CI, the hostnames in DNS and in CoreDNS, a chart's version in
Ansible and in a preview script, a table of hostnames and expected statuses, a
list of repositories to redeploy.

`assert-sync.py` held them together, and grew as fast as the pairs did. A checker
for a pair is a second fact about the first two.

## Decision

Every fact has one home. Every other reader reads it there or derives it from the
cluster.

- **Versions are in `versions.yaml`**, read by the plays, CI and the scripts. The
  upgrade test derives its k3s image from the node's pin. The node's tailnet name
  comes from the tailnet inventory.
- **The live tests read what to check on the routes themselves.** The manifest
  chart stamps each route with
  `studio.jterrazz.com/smoke-{path,expect,method,location,probe}` annotations,
  from what the unit already declares (`charts/manifest/templates/routes.yaml`).
- **Those annotations are the check.** A wrong one passes while the service is
  down. A missing one falls back to the weakest claim, `GET / -> 200`, and the
  output says so.
- **The defaults are derived, and right without an edit.** A stripped `/api`
  becomes `/api/health`. A redirect's expected `Location` comes from the same
  replacement as its Middleware, so the two cannot disagree. An application that
  routes its own prefix opts out rather than be probed at a guessed URL.
- **A platform service overrides them only where a caller without access gets
  something else**: a login redirect, a 401. It never accepts 000 or a 5xx.
  Annotation values are strings: an unquoted 401 fails the apply.
- **The redeploy reads each repository off its Record.** It refuses to run when an
  instance is missing, unexpected, or differs from its delivery receipts.
- **What remains double is a named list**, each with its checker or the admission
  that it has none:
  [Pairs to keep equal](../reference/outside.md#pairs-to-keep-equal).

## Consequences

- A route added yesterday is probed today, with no edit here.
- Rebuilding the cluster leaves nothing to discover. The fleet is recorded before
  (`make -s redeploy-apps > file`) and replayed after
  (`make redeploy-apps FLEET=file APPLY=yes`).
- A new pair is a design flaw to remove, not a row to add to a checker.

## Revisions

Revised 2026-12-21, for how the redeploy reads the fleet and replays it.

Revised 2026-12-16: the tool pins now live in `versions.yaml`; the smoke annotations and the repository stamp are spelled as the chart writes them today, and the node's name comes from the tailnet inventory.

Revised 2026-10-27: the smoke annotations are `studio.jterrazz.com/smoke-*` and the
repository stamp `studio.jterrazz.com/repository` ([ADR-029](029-an-app-is-declared-strictly-reads-its-own-secrets-and-is-reached-by-consent.md)).

Revised 2026-12-15: the smoke annotations are stamped by `charts/manifest` (`templates/routes.yaml`), and an application pins the chart's version instead of pulling it unversioned ([ADR-033](033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)).

Written 2026-10-24 from the comments in the charts, `group_vars`,
`validate.yaml` and the `Makefile` that this record replaces (discovery
landed on 2026-08-30 in c64340d and 74a0144; `assert-sync.py` was deleted
on 2026-10-24 in 52aa825, -1,150 lines).
