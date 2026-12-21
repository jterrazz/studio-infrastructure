# ADR-010: Every workload renders through two charts that share one library

**Status:** Superseded by [ADR-033](033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)
**Date:** 2026-08-30

## Context

Applications deploy from their own repositories, and the platform from this one.
Both need the same objects (Deployments, routes, certificates, volumes, secrets,
network policies) and the same words for access and network peers.

Manifests written by hand beside charts had drifted. OpenPanel's six workloads
and the registry were raw YAML, sharing a ConfigMap, a Secret created by an
Ansible task and one policy file for the whole namespace.

## Decision

Two charts render every workload, and a third holds what they share.

- **`app` renders any workload.** It is published to the registry, and each
  application's CI pulls it without a version.
- **`platform` renders what surrounds a service**: storage, certificates, routes,
  secrets and policy, in the `<name>-platform` releases.
- **`common` is a library both include**, never installed. It is an exact-version
  `file://` dependency, so a mismatch fails `helm dependency update` before
  anything renders. The app chart's package bundles it.

### The app chart

- **It runs any workload, not only a Node service**: `command` and `args`, exec
  probes, `servicePort`, `Recreate` without storage (one migration at a time per
  database), and no pull secret or `Always` policy for third-party images.
- **`storage.claimName` uses a claim another release owns** and renders no volume,
  so the wrong `helm uninstall` cannot delete a bound claim.
- **`network.isolated` closes a store without a password**: nothing reaches it,
  and it dials nothing.
- **Unit tests pin each of these branches**, since no application reaches them.
- **`values.yaml` owns every default.** Probes time out after 5 seconds, since 1
  is too tight for a Node application working in its own process.
  `startupFailureThreshold` is 30, on a 10-second period: 300 seconds to boot.
- **`NODE_OPTIONS` is 75% of the memory request**, from 512Mi upward. Below that,
  a 96MB cap on a 128Mi Next.js service starved its boot and crash-looped
  spwn.sh. An application's own value wins. The parser reads `Mi` and `Gi` only
  and otherwise leaves the value alone, since a misread unit would set a limit
  1,000 times wrong.
- **When an environment overrides `ingress`, lists replace and maps merge.**
  Staging never inherits half of prod's public hosts. Each entry must say
  `public`. Each host has one certificate.
- **A cron job runs the application's own container**, with its environment,
  secrets and mounts, but never its Service labels, or Traefik would send live
  requests to a job.
- **Only prod ships dashboards and alerts.** Dashboards would collide in their
  folder, and rule uids are global: a staging copy would overwrite prod's rule.
- **A misspelled environment renders an empty release**, and upgrading to it
  deletes everything the previous one owned. A test pins this behaviour, so that
  turning it into a failure (chart 3.0) is a deliberate, coordinated change.
- **A template change raises `version:` in the same commit.** The platform deploy
  is the only publisher. It skips a version already published, because two sets of
  templates must never share one tag. A forgotten bump therefore publishes
  nothing, silently.
- **Publication waits for the registry's certificate**, which a new registry gets
  a minute or two late.

### Tests are the contract

Default values render nothing, so each chart's `ci/test-values.yaml` is what CI
validates, and it must reach as much as possible. The app fixture's `staging`
environment takes the shape of a database, the other side of every switch.

Snapshots pin the whole output byte for byte. They catch what no targeted test
looks at: a dropped label, a data directory that moves, `Retain` turned into
`Delete`. Read a failing snapshot before regenerating it with
`helm unittest -u`; reviewers read that diff. The app snapshot must name every
template, or a new one renders unwatched.

### OpenPanel, the case that widened it

Each OpenPanel workload is a release of the app chart. It loads the shared
environment from `_common.yaml` first and syncs its own copy of the Infisical
folder. `openpanel-platform` owns the storage and both certificates, because
openpanel-api and openpanel-dashboard answer on one hostname. The private host
sends `/api/*` to the API and the rest to the dashboard. The public
`analytics.jterrazz.com` carries `/api/track` alone, so the dashboard,
administration and export stay off the internet.

Until 2.2.1 the dashboard's server could only fetch its own public URL, which a
pod cannot reach. Three workarounds carried it: the host in
`private_hostnames_via_traefik`; an egress rule to Traefik on 8443, the container
port, since a policy is judged after address translation; and
`access: cluster-internal` routes. Since 2.3.0, `API_URL_SSR` sends those calls to
the API's Service. The workarounds went on 2026-09-19, once `/onboarding` rendered
with no `[tRPC SSR Error]`. If an image ever drops that variable, all three come
back together, never one at a time, with `platform-analytics` admitted by
`allow-traefik-ingress`.

How to run it, adding a user included, is in the
[OpenPanel README](../../src/kubernetes/services/analytics/openpanel/README.md).

## Consequences

- No workload is a raw manifest. The one left is configuration: cert-manager's
  ClusterIssuers.
- Changing a `pathSuffix`, a volume's name or a `<name>-platform` release moves or
  orphans live data. The paths are byte-identical to the former manifests' on
  purpose.
- A change to the app chart reaches production at the next, unrelated deploy of an
  application. That is why the snapshots exist.
- OpenPanel's images run as `node` (uid 1000), the user they ship. The API's
  enrichment egress cannot be narrowed until someone lists what it dials.

## Revisions

Revised 2026-10-27: the `platform-service` chart is named `platform` (5.0.0), one word beside
`app`, `cluster` and `common`.

Revised 2026-10-25: cloudflared became an app-chart release; no workload is a
raw manifest; the op-* images run as non-root; no init container chowns a volume.

Written 2026-10-24 from the comments in `src/kubernetes/charts/`,
`src/kubernetes/services/openpanel/` and `roles/platform/tasks/publish-app-chart.yml`
that this record replaces (the platform rename, 076bc79; app chart
2.11, which absorbed OpenPanel and the registry; OpenPanel's in-cluster SSR
on 2026-09-19).
