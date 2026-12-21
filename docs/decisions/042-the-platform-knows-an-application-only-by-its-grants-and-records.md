# ADR-042: The platform knows an application only by its grants and its Records

**Status:** Accepted
**Date:** 2026-12-16

## Context

This repository held hand copies of seven applications' manifests, in
`charts/manifest/ci/applications/`. The chart's tests rendered and snapshotted them,
the volume suite pinned them, and they were checked against the host grants and fed
to `render-diff.sh --applications`.

- **The copies went stale.** By 2026-12-15, four of the six that have a repository of
  their own had drifted from it. The chart was proved against manifests nobody
  deployed.
- **Every change was made twice**, once in the application and once here.
- **A grant was hidden.** The ownership policy paired a repository with an
  application (`{'studio-os': ['studio-console']}`) inside a CEL expression that no
  table showed.
- **Tests named real applications for convenience**, with no other reason.

Each application's CI already renders its real manifest against the pinned chart, on
every pull request and before every build (studio-actions, `scripts/manifest.sh`).

## Decision

The platform knows an application in two ways only: what it grants the application,
and the Record the application publishes. It never copies an application's manifest.

- **The chart is proved on invented scenarios**,
  `charts/manifest/ci/<scenario>-values.yaml` (Helm's `ci/` convention). Each is
  named after the shape it reaches, never after an application. Together they reach
  every branch the copies reached.
- **An application is validated by its own CI against the pinned chart.** That is
  the consumer side of the contract stated by the chart's schema and templates.
  studio-actions renders the manifest in every environment it declares, and checks
  each host it routes against the hosts this repository grants.
- **The platform names an application only in its own policy**, each kind in one
  place:

  | What | Where |
  | --- | --- |
  | its hosts, its grants (`records`, `checked-units`, `gateway-mcp`), a repository named apart from it | one entry of `src/kubernetes/policy/applications.yaml` |
  | a service's consent to a client | that service's manifest |
  | the relay that receives alerts | Grafana's contact point |
  | who may call which MCP tool | the MCP gateway's `upstream/policy.yaml` |

  The helmfile and `make generate` project the first into what each chart reads. A
  test names an application only where that policy is the thing under test.
- **Everything else is read live from Records**, by the prober and studio-os.

## Consequences

- **A change to an application's manifest is one change**, in its repository.
- **A chart change cannot show its effect on a real application from here.** The
  application's next pull request shows it, against the version it pins.
- **A host without its grant fails the application's own check**, before its image
  builds, instead of this repository's.
- **Renaming an application touches the grants alone**, as when studio-console and
  studio-portal became studio-os on 2026-12-16.

## Revisions

Revised 2026-12-21, to add the `gateway-mcp` grant.

Revised 2026-12-16: the three policy homes are one table, `src/kubernetes/policy/applications.yaml`, and the second Record reader is studio-os.
