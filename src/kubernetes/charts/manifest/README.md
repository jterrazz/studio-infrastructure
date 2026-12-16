# The manifest chart

One chart renders one `manifest.yaml`: a **Service** of this repository
(`services/<capability>/<service>/manifest.yaml`, deployed by the helmfile) or an
**Application** of its own repository (`.infrastructure/manifest.yaml`, deployed by its CI).
Both are a _unit_: one release, one identity, one set of rules.

This page says what the chart **renders** from a manifest and why. What each key means is
[the manifest reference](../../../../docs/reference/manifest.md), read off
`values.schema.json`, which judges a manifest strictly (an unknown key fails the render);
`values.yaml` holds every default and `tests/` pins each behaviour.

| Kind        | Namespace                                         | Release               | Secrets folder                 |
| ----------- | ------------------------------------------------- | --------------------- | ------------------------------ |
| Service     | `services-<capability>`, from the folder above it | `<service>`           | `/services/<capability>/<svc>` |
| Application | `<app>-<environment>`, or `<app>` when shared     | the namespace's name  | `/applications/<app>`          |

An Application's `environments.<name>` is one release each, its block merged into the base
(maps key by key, a list replaces); `scope: shared` makes one release for every environment.
The deployer hands the chart what a manifest cannot know, under `context`: the environment
and image digest (an Application), the capability and node (a Service), and the content of
every file the manifest names by path. A manifest never writes `context`.

## Runtime

A unit runs one of three things.

- **Workloads**: `runtime.<workload>`, each a Deployment, or a CronJob when it has a
  `schedule`. Several workloads are one release. A workload named like the unit takes an
  Application's built image (`context.image`); any other names its own `image`.
- **`runtime.chart`**: an upstream Helm chart (`repository`, `name`, `version`, `values`).
  The helmfile installs it as release `<service>` and this chart as `<service>-manifest`
  beside it: the volumes, Secret, routes, policy and records the upstream chart does not
  know. `selector` names its pods when they do not carry `app.kubernetes.io/instance`.
- **`runtime.bundled`**: something k3s runs (Traefik). Nothing is installed; the unit
  declares its connections and the file Ansible applies (`config`).

What a workload gets without asking:

| Behaviour        | Rule                                                                                    |
| ---------------- | --------------------------------------------------------------------------------------- |
| Memory limit     | twice the request, unless `resources.memoryLimit` is set; no CPU limit                  |
| `NODE_OPTIONS`   | `--max-old-space-size` at 75% of the request from 512Mi up, unless the env declares it  |
| `PORT`           | the workload's `port`                                                                   |
| Telemetry names  | `OTEL_SERVICE_NAME` and resource attributes, for an Application                         |
| Strategy         | `Recreate` when it mounts a volume (one writer), `RollingUpdate` otherwise              |
| Security context | uid and gid 1000, non-root, no privilege escalation, every capability dropped, the runtime's seccomp profile; `runAsRoot` and `securityContext` are the two declared exceptions, and the render refuses privilege or an added capability but `NET_BIND_SERVICE`. The root filesystem stays writable |
| Pull secret      | `registry-credentials`, synced only when an image comes from the in-house registry      |
| `migrate`        | an argv run as an init container of the same image, before the workload                 |
| `files`          | `<path in the pod>: <file in the unit's folder>`, mounted from a ConfigMap, one file each |
| `hostAliases`    | `<address>: [names]`, written to the pod's `/etc/hosts`: for a server that answers only to a name it resolves itself (OpenKnowledge), never a way to reach another unit |
| Port 80          | **temporary**: an Application's Service also answers on 80, on the workload's port, as the published `app` chart served it; a Service's does not |

Env merges by key (an environment's value wins) and an environment that names a workload
the base does not declare fails the render: a typo never starts a second workload.

## Storage

**This is the only section where a mistake loses data.** A volume is a hostPath
PersistentVolume, `Retain`, pinned to the node, and its claim.

```yaml
storage:
  postgres:
    size: 10Gi
    path: /srv/studio/volumes/services/workspace/plan/postgres # a Service: absolute, always written
```

- `path` is **required**; there is no derived default. A Service writes the absolute
  directory of the node, under `/var/lib/`. An Application writes a path relative to its
  own directory `/srv/studio/volumes/<instance>` (`.` is the directory itself) and cannot
  leave it; the ownership policy refuses anything else at admission.
- Two volumes of one unit may not share or nest a directory, and a Service's volume may
  not sit inside another unit's (read from the catalog). Both fail the render.
- A Service's volume is `hostPath.type: Directory`, always: it refuses a directory that
  does not exist, because on a node that holds data a missing directory is a wrong path,
  never a new volume. There is no switch in the chart. A node's very first deploy creates
  the directories before the releases (`ansible-playbook ... -e platform_create_volumes=true`,
  a task of `roles/releases` that reads the catalog); nothing needs them where no pod is
  waited for (the upgrade test). An Application's volume is `DirectoryOrCreate`, since its
  first deploy has no directory and its repository cannot create one.
- **`hostPath.type` cannot be changed on a PersistentVolume that exists** (the API server
  refuses any change to a volume's source). To change it, the
  PersistentVolume object is deleted and created again (`Retain` and a hostPath: the
  directory and what it holds are untouched), never patched and never re-annotated to a
  new release.
- `backup: none` says the nightly export leaves the volume out (a cache, a queue, a
  registry, what its owner already exports). The chart writes it on the PersistentVolume
  (`studio.jterrazz.com/backup: none`), which is what the export on the node reads; a
  volume that says nothing is exported.
- The PersistentVolume names its claim (`claimRef`), so no other claim can bind it.
- `tests/storage_paths_test.yaml` pins the directory of every volume of every Service, by
  hand, and an Application's on the synthetic scenarios. A new volume adds a line there; a line there changes
  only with a migration of the data it names.

A workload mounts a volume with `mounts: { <volume>: <path> }`.

## Secrets

A workload lists the keys it reads (`secrets: [KEY]`, as env; `secretFiles: { <path>:
KEY }`, as files). The chart syncs exactly those keys from the unit's Infisical folder
into one Secret, `<unit>-secrets`. The folder is derived, never written: see the table
above. `secretFiles: { <path>: <secret>/<key> }` mounts a Secret the deploy itself writes.

`context.secretsPathOverrides` and `files/secrets-path-overrides.yaml` are what is left of
the table that pointed a derived folder elsewhere while the secrets moved: both are `{}`,
nothing hands the chart a table any more, and their removal waits for the next version
([TODO.md](../../../../TODO.md)).

## Connections

Why a flow needs both sides is [Connections](../../../../docs/concepts/connections.md). From
`connections` the chart renders:

- **The NetworkPolicy halves.** Each `exposes` entry's `to` becomes the ingress half on the
  provider's pods, with each peer's namespace and pod labels; each `consumes` item the
  egress half on the consumer's. A consumer the provider does not admit, read from the
  catalog, fails the render instead of timing out at runtime. An Application's namespace
  also gets `default-deny` and `allow-dns`; a platform namespace's baseline is the
  `cluster` chart's.
- **The routes.** An entry with a `host` is an IngressRoute on `tunnel` (`to: [internet]`,
  with external-dns' annotations) or `websecure` (`to: [tailnet]`), its Middlewares, and its
  `studio.jterrazz.com/smoke-*` annotations, derived when `smoke` is absent. `except`
  becomes a negated `PathPrefix`. A `*.zone` host renders that zone's wildcard Certificate
  instead of a route.
- **The injected env.** A consumed capability adds its `capability.env` to every consuming
  workload, beneath the workload's own value of the same name.
- **The scrape annotations.** `scrape: /path` on an entry whose `to` names
  `victoria-metrics` writes `prometheus.io/*` on the workload's pods; one scraped entry per
  workload. An upstream chart's pods are annotated by its own values.
- **The clients.** `clients` renders one ServiceAccount per name, labelled
  `studio.jterrazz.com/client`, with no pod and no binding: the identity of a caller from
  outside the cluster, whose token the unit judges itself (the MCP gateway, ADR-038). A
  Service's alone.
- **The grants.** `records` and `checked-units`, held in `files/generated/grants.yaml` (read by both
  charts), are honoured for the Applications named there alone: the portal and the prober.
  `records` gives the unit a ServiceAccount the cluster chart binds to `record-reader`, and
  opens port 6443 at any address (kube-router judges egress after DNAT, so the API server is
  the node's address). `checked-units` opens every app and platform namespace and Traefik's
  pod; each checked unit admits the prober on the ports its checks name and nothing else.
  Any other Application naming either fails its render.

### How `consumes` is resolved: the catalog

`files/generated/catalog.yaml` lists what every Service exposes: its namespace, pod labels, ports,
consumers, the capabilities it provides, its volumes' directories. `src/scripts/catalog.sh`
generates it from the tree (`make catalog`); `make check` refuses a copy that is behind.
It is a file in the chart, not a `lookup` against the cluster, so `helm template`, the unit
tests and an application's own CI see what a deploy sees. The price: a change to what a
Service exposes reaches an Application when the chart version it pins contains it.

## Health

Why probes and checks are two things, and the role of each reader, is
[Health](../../../../docs/concepts/health.md); every key is the reference's. The chart:

- renders `health.probes` as the kubelet's probes: `ready` as readiness, `alive` as startup
  and liveness (`ready` serves all three when `alive` is absent), `exec` as a command probe;
- resolves every check into the unit's Record, with what the prober dials: a target that is
  a `connection` dials that entry's Service, a `workload` (and `port`) dials that workload's
  Service, a port `exposes` does not name joining it; never a pod, and never through
  Traefik, so an ingress outage reddens Traefik and not every unit behind it;
- adds a check per route from its smoke contract when the unit has no `http` check on that
  entry, and one per `kind: mcp` entry with no `mcp` check unless its `smoke` is `false` (a
  server that answers no one without a credential, which the prober never holds); a route whose smoke contract is a
  `POST` gets none, since a check is read-only (`GET` or `HEAD`, in the schema and in the CRD);
- admits the Applications granted `checked-units` on each checked port.

A fact is a check or an alert rule, never both: a rule that already names its culprit (a
certificate, a scrape target, a crash loop) stays a rule. **The chart writes the Record;
the prober is another unit and is not built here**, and ships the one generic alert rule
over its own metric. [TODO.md](../../../../TODO.md) lists the checks that wait on code
elsewhere.

## Records

One `Record` per release, named after the unit, in its namespace (`templates/records.yaml`):
what it is, exposes, consumes and checks, resolved. Its fields, who may read it and what the
API server guarantees are [Records](../../../../docs/reference/records.md).

## Telemetry

A unit ships Grafana's own formats beside its manifest: `telemetry/dashboards/<kind>.json`
and `telemetry/alerts/<name>.yaml`. The deployer passes their content; the chart
derives each dashboard's uid, title (`<Kind>`) and folder, and every rule group's name
(its file's: `runtime.yaml` is `runtime`, one group per file) and folder; no name under the
folder repeats the unit, and a rule titled with the unit's name fails (2.3.0). The
folder mirrors the tree: `Services/<capability>/<service>` or `Applications/<app>`,
nested in Grafana, or `Host` for the host level (`context.level: host`, set by the helmfile
for `src/kubernetes/host/` alone, 2.3.0); a group that writes another fails the render
([ADR-041](../../../../docs/decisions/041-grafana-folders-mirror-the-tree-and-are-derived.md)).
They are provisioned from the primary
release alone (`prod`, or a shared unit), so a staging release never doubles an alert, and
every environment still renders them, so a bad file fails staging first.

## Versions

The chart is published as `oci://registry.internal.jterrazz.com/charts/manifest` by
version (`src/ansible/roles/publish`), and a version is frozen from the commit that records
it in `../manifest.digests`: one line per version, the digest of the chart as `helm package`
writes it (`src/scripts/chart-digest.sh`: every packaged file's sha256, sorted by path, then
the sha256 of that list; the README, `tests/` and `ci/` are not packaged).
`src/scripts/tests/chart-pin.test.sh` (`make check`, Check) fails a tree whose packaged
chart is not its version's line, and the publisher refuses a version whose digest is not
recorded or that the registry holds with other content. **Any change to a packaged file
bumps `version:` and appends a line; an application gets it by moving its pin.**

An application pins the pair, version and digest (studio-actions, `scripts/chart.sh`): its
CI pulls the version, digests the archive the same way and refuses it on any difference.
Nothing else is pinned, so a commit of this repository that changes no packaged file never
breaks an application's build. `charts/app`, the chart applications deployed through
before, stays in the registry as last published.

## Fixtures and tests

What the fixtures under `ci/` reach, and what each suite proves, is
[Test](../../../../docs/guides/test.md#the-fixtures-are-the-validation-contract).
`helm unittest --strict .` runs the suites; `tests/snapshot_test.yaml` and
`tests/scenarios_test.yaml` pin full renders, re-recorded with `-u` and read in review.
`src/scripts/render-diff.sh` shows what a change does to what the cluster runs.
