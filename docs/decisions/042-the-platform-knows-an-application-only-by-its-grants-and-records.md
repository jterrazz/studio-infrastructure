# ADR-042: The platform knows an application only by its grants and its Records

**Status:** Proposed
**Date:** 2026-12-15

## Context

`charts/manifest/ci/applications/` held hand copies of seven applications'
`.infrastructure/manifest.yaml`, rendered by the chart's tests, snapshotted,
pinned by the volume suite, checked against the host grants and fed to
`render-diff.sh --applications`. By 2026-12-15 four of the six that have a
repository of their own had drifted from it: the tree proved the chart against
manifests nobody deployed, and a change to an application's manifest needed a
second change here. The ownership policy also carried a repository's pairing
with an app (`{'studio-os': ['studio-console']}`) inside a CEL expression, a
grant no table showed, and several script and chart tests were keyed on real
applications for no reason but convenience.

Each application's own CI already renders its real manifest against the pinned
chart, on every pull request and before every build (studio-actions,
`scripts/manifest.sh`).

## Decision

- **The platform never copies an application's manifest.** The chart is
  proved on synthetic scenarios, `charts/manifest/ci/<scenario>-values.yaml`
  (Helm's `ci/` convention), named after the shape they reach, never after an
  application. A scenario reaches every branch the copies reached.
- **An application is validated by its own CI against the pinned chart**: the
  consumer side of the contract the chart's `values.schema.json` and templates
  state. studio-actions renders the manifest in every environment it declares
  and checks each host it routes against `applicationHosts`.
- **The platform names an application only in its own policy, each kind in one
  place**: `applicationHosts` and `repositoryApplications` in
  `charts/cluster/values.yaml`; `records` and `checked-units` in
  `charts/manifest/files/grants.yaml`; a Service's consent to a client in that
  Service's manifest; Grafana's contact point; the MCP gateway's admissions.
  A test names an application only where that policy is the thing under test.
- **Everything else is read from Records**, live, by the prober and the portal.

## Consequences

- A change to an application's manifest is one change, in its repository.
- A chart change cannot show its effect on a real application from this tree;
  the application's next pull request does, against the version it pins.
- A host an application adds without its grant fails that application's own
  check, before its image builds, instead of this repository's.
- Renaming an application (studio-console and studio-portal into studio-os)
  touches the grants alone, in the files above.
