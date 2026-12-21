# ADR-033: One manifest per unit, and whoever owns a format owns its file

**Status:** Accepted
**Date:** 2026-12-15

## Context

A platform service was spread over a `service.yaml` for `charts/platform`, one
values file per workload for `charts/app`, an upstream chart's `values.yaml`,
and dashboards in the repository root's `.infrastructure/`. An application
wrote `.infrastructure/application.yaml` for the same `app` chart in another
shape. The helmfile listed every release by hand. Three charts and a library
rendered overlapping objects; routes, Infisical paths and network peers were
written in four blocks (`ingress`, `uses`, `serves`, `network.exposeTo`); and
apps pulled the `app` chart unversioned, so a template change reached every
app at its next deploy whether it was ready or not.

Score, Backstage, Fly, Render and KubeVela all describe a workload in one file
whose sections reference each other. Files written in another tool's format
(a Grafana dashboard, a Helm chart's values, a Dockerfile) are a different
matter: that tool owns their schema.

## Decision

- **A unit is a folder with one `manifest.yaml`**, in our vocabulary, under one
  strict schema (`apiVersion: studio.jterrazz.com/v2`, an unknown key fails
  the render at every level). `kind: Service` is a third-party tool of this
  repository; `kind: Application` is the founder's code, in its own repository
  under `.infrastructure/` ([ADR-037](037-third-party-tools-are-services-and-the-founders-code-is-an-application.md));
  `kind: Host` is the one unit of what no service owns, which runs nothing.
  Its sections, always in this order: `identity`, `runtime`, `storage`,
  `connections`, `health`, `environments`.
- **Whoever owns a format owns its file.** Beside the manifest:
  - `telemetry/dashboards/<kind>.json` and `telemetry/alerts/<name>.yaml`:
    Grafana's formats, named for the capability that owns them;
  - `upstream/`: a third-party tool's own files (its chart's `values.yaml`, its
    config, its `Dockerfile`), mounted or passed as they are;
  - `README.md`: what the code cannot say (a service's only).
- **One chart renders a manifest**, `charts/manifest`, for both kinds.
  `charts/cluster` keeps the cluster's own objects. `charts/app`,
  `charts/platform` and `charts/common` are gone from the tree.
- **Derived, never written twice**: the namespace, the release, the Infisical
  folder, routes, certificates, public DNS, NetworkPolicies, smoke
  annotations, probes' defaults, dashboard identities, and the Record each
  unit publishes ([ADR-035](035-a-unit-declares-its-health-one-prober-runs-it-and-records-are-only-listed.md)).
  **A volume's directory is the exception**: `storage.<volume>.path` is always
  written, because a derived path is the one way a rename mounts an empty
  directory beside the data.
- **The helmfile derives the releases from the tree**: one per
  `services/<capability>/<service>/manifest.yaml`, two when `runtime.chart`
  names an upstream chart (`<service>-manifest`, then `<service>`).
- **The chart is published by version and never overwritten.** Any change to
  `charts/manifest` bumps its `version:`; an application pins one (2.0.0 was
  the first, 3.0.x carries today's names) and gets a change by moving its
  pin.

## Consequences

- A review of a unit is one diff, and one schema validates the references
  between sections (a check names a connection, which names a workload).
- What a Service exposes reaches an Application through the chart's generated
  catalog, so an application sees a provider's change only at the version it
  pins ([ADR-034](034-a-flow-exists-when-both-sides-consent.md)).
- Every application deploys through this chart, spwn-web included since
  2026-12-15; the `app` chart is gone from the registry too.
- studio-actions and every application repository say `telemetry/` and pin a
  published version of this chart.

## Revisions

Revised 2026-12-16: `Host` is a third kind, the `observability/` refusal and the frozen `app` chart for spwn-web are gone, and applications pin 3.0.x.

The owner accepted it on 2026-12-15 ("accept them all").
