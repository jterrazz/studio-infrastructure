# ADR-033: One manifest per unit, and whoever owns a format owns its file

**Status:** Accepted
**Date:** 2026-12-15

Supersedes [ADR-010](010-every-workload-renders-through-two-charts.md),
[ADR-025](025-dashboards-and-alerts-ship-as-files-in-dot-infrastructure.md) and
[ADR-029](029-an-app-is-declared-strictly-reads-its-own-secrets-and-is-reached-by-consent.md).

## Context

Describing what runs took too many files, in too many shapes.

- **A platform service was spread** over a `service.yaml`, one values file per
  workload, an upstream chart's `values.yaml`, and dashboards in the repository
  root's `.infrastructure/`.
- **An application had another shape** for the same `app` chart,
  `.infrastructure/application.yaml`.
- **The same facts were written in four blocks.** Routes, Infisical paths and
  network peers sat in `ingress`, `uses`, `serves` and `network.exposeTo`.
- **Three charts and a library rendered overlapping objects**, and the helmfile
  listed every release by hand.
- **Applications pulled the `app` chart unversioned.** A template change reached
  each of them at its next deploy, ready or not.

Score, Backstage, Fly, Render and KubeVela all describe a workload in one file
whose sections refer to each other. A file in another tool's format is a different
matter: a Grafana dashboard, a Helm chart's values, a Dockerfile. That tool owns
its schema.

## Decision

Everything that runs is a **unit**: one folder with one `manifest.yaml` in our
vocabulary. A file in someone else's format stays in that format, beside it.

- **One strict schema** (`apiVersion: studio.jterrazz.com/v2`). An unknown key
  fails the render, at every level. The sections always come in this order:
  `identity`, `runtime`, `storage`, `connections`, `health`, `environments`.
- **Three kinds.**
  - `Service`: a third-party tool, in this repository.
  - `Application`: the founder's code, in its own repository under
    `.infrastructure/`
    ([ADR-037](037-third-party-tools-are-services-and-the-founders-code-is-an-application.md)).
  - `Host`: the one unit of what no service owns. It runs nothing.
- **Whoever owns a format owns its file.** Beside the manifest:
  - `telemetry/dashboards/<kind>.json` and `telemetry/alerts/<name>.yaml` are
    Grafana's formats, in a folder named for the capability that reads them;
  - `upstream/` holds a third-party tool's own files, mounted or passed as they
    are;
  - `image/` holds a build context, when the tool ships no usable image
    ([ADR-037](037-third-party-tools-are-services-and-the-founders-code-is-an-application.md));
  - `README.md` says what the code cannot, for a service only.
- **One chart renders every manifest**, `charts/manifest`. `charts/cluster` keeps
  the cluster's own objects. `charts/app`, `charts/platform` and `charts/common`
  are gone.
- **What can be derived is never written twice**: the namespace, the release, the
  Infisical folder, routes, certificates, public DNS, network policies, smoke
  annotations, probe defaults, dashboard identities, and the Record each unit
  publishes
  ([ADR-035](035-a-unit-declares-its-health-one-prober-runs-it-and-records-are-only-listed.md)).
- **A volume's directory is the exception.** `storage.<volume>.path` is always
  written. A derived path is the one way a rename could mount an empty directory
  beside the data.
- **The helmfile derives the releases from the tree**: one per
  `services/<capability>/<service>/manifest.yaml`, or two when `runtime.chart`
  names an upstream chart (`<service>-manifest`, then `<service>`).
- **The chart is published by version and never overwritten.** Any change to
  `charts/manifest` raises its `version:`. An application pins one, and gets a
  change by moving its pin. 2.0.0 was the first.

## Consequences

- **A review of a unit is one diff.** One schema checks the references between
  sections: a check names a connection, which names a workload.
- **An application sees a service change late**, only at the chart version it pins,
  because what a service exposes travels in the chart's generated catalog
  ([ADR-034](034-a-flow-exists-when-both-sides-consent.md)).
- **Every application deploys through this chart**, spwn-web included since
  2026-12-15. The `app` chart is gone from the registry too.
- **studio-actions and every application repository** use the `telemetry/` folder
  and pin a published version of the chart.

## Revisions

Revised 2026-12-21, for the `image/` folder and the chart version.

Revised 2026-12-16: `Host` is a third kind, the `observability/` refusal and the frozen `app` chart for spwn-web are gone, and applications pin 3.0.x.

The owner accepted it on 2026-12-15 ("accept them all").
