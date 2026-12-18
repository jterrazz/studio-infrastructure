# The manifest chart

One manifest describes one unit. The helmfile deploys the Host and
Services from this repository. An application's CI deploys its own
`.infrastructure/manifest.yaml`. The catalog is a list of Records.

This page says what the chart **renders** from a manifest and why. What each key means is
[the manifest reference](../../../../docs/reference/manifest.md), read off
`values.schema.json`, which judges a manifest strictly (an unknown key fails the render);
`values.yaml` holds every default and `tests/` pins each behaviour.

| Kind        | Namespace                                         | Release               | Secrets folder                 |
| ----------- | ------------------------------------------------- | --------------------- | ------------------------------ |
| Host        | `host` | `host` | `/host` |
| Service     | `<capability>-<service>`, from the folder above it | `<service>`           | `/services/<capability>/<svc>` |
| Application | `<app>-<environment>`     | the namespace's name  | `/applications/<app>`          |

An Application's `environments.<name>` is one release each, its block merged into the base
(maps key by key, a list replaces).
The deployer hands the chart what a manifest cannot know, under `context`: the environment
and image digest (an Application), the capability and node (a Service), and the content of
every file the manifest names by path. A manifest never writes `context`.

## Runtime

A unit runs one of three things.

- **Workloads**: `runtime.<workload>`, each a Deployment, or a CronJob when it has a
  `schedule`. Several workloads are one release. Any Application workload without
  its own `image` takes the build's `context.image`. Pin an image for a
  different process, such as a database.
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
| Service ports | Only the declared ports are exposed. |

Maps merge by key, with the environment's value winning. An undeclared
environment fails the render. A misspelt workload key inside a declared
environment can add a second workload. Compare the rendered names.

## Storage

**Check every path against the data on disk before deploying.** A volume is a hostPath
PersistentVolume with `Retain` and a claim. The helmfile supplies
`context.nodeName` for node affinity. Application CI omits it.

```yaml
storage:
  postgres:
    size: 10Gi
    path: /srv/studio/volumes/services/workspace/kaneo/postgres # a Service: absolute, always written
```

- `path` is **required**; there is no silent default. A Service writes the absolute
  directory, `/srv/studio/volumes/services/<capability>/<service>/<volume>`, and
  `make check` compares it with the grammar of `files/names.yaml`. An Application writes a
  path relative to its own root, `/srv/studio/volumes/applications/<app>/<environment>`
  (`.` is `<root>/<volume>`), and cannot leave it; the ownership policy refuses anything
  else at admission.
- Two volumes of one unit may not share or nest a directory, and a unit's volume may
  not sit inside another unit's (read from the catalog). Both fail the render.
- Every volume is `hostPath.type: Directory`, a Service's and an Application's alike
  (3.0.0): it refuses a directory that does not exist, because on a node that holds data a
  missing directory is a wrong path, never a new volume. There is no switch in the chart.
  On a new node the operator can create the Services' directories before the releases
  (`ansible-playbook ... -e platform_create_volumes=true`, a task of `roles/platform_releases` that
  reads the catalog). An Application's directory is created on the node before its first
  deploy ([Add an application](../../../../docs/guides/add-an-application.md)).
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
- `tests/storage_test.yaml` pins the directory of every volume of every Service, by
  hand, and an Application's on the synthetic scenarios. A new volume adds a line there; a line there changes
  only with a migration of the data it names.

A workload mounts a volume with `mounts: { <volume>: <path> }`.

## Secrets

A workload lists the keys it reads (`secrets: [KEY]`, as env; `secretFiles: { <path>:
KEY }`, as files). By default the operator syncs the whole folder
into `<unit>-secrets`. The workload references the keys it uses. With
`runtime.chart.secretTemplates` the Secret holds the declared keys and
the rendered entries. The folder is derived, never written: see the table
above. `secretFiles: { <path>: <secret>/<key> }` mounts a Secret the deploy itself writes.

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
- **The grants.** `records` and `checked-units`, written in `src/kubernetes/policy/applications.yaml`
  and projected into `files/generated/grants.yaml` (read by both charts), are honoured for the
  Applications named there alone: studio-os and the prober.
  `records` gives the unit a ServiceAccount the cluster chart binds to `record-reader`, and
  opens port 6443 at any address (kube-router judges egress after DNAT, so the API server is
  the node's address). `checked-units` opens every app and platform namespace and Traefik's
  pod; each checked unit admits the prober on the ports its checks name and nothing else.
  Any other Application naming either fails its render.

### How `consumes` is resolved: the catalog

`files/generated/catalog.yaml` lists what every Service exposes: its namespace, pod labels, ports,
consumers, the capabilities it provides, its volumes' directories. `tools/generate/generate.sh`
generates it from the tree (`make generate`); `make check` refuses a copy that is behind.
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
  Service, a port `exposes` does not name joining it; never a pod, and without passing through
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
nested in Grafana, or `Host` for the `kind: Host` unit in `src/kubernetes/host/`.
A group that sets its own name or folder fails the render
([ADR-041](../../../../docs/decisions/041-grafana-folders-mirror-the-tree-and-are-derived.md)).
They are provisioned from the primary
release alone (`prod` for applications), so a staging release never doubles an alert, and
every environment still renders them, so a bad file fails staging first.

## Versions

The chart is published as `oci://registry.internal.jterrazz.com/charts/manifest` by
version (`tools/deliver/chart.sh publish`, the Publish job of the main pipeline), and a version is frozen from the commit that records
it in `../manifest.digests`: one line per version, the digest of the chart as `helm package`
writes it (`tools/deliver/chart.sh digest`: every packaged file's sha256, sorted by path, then
the sha256 of that list; the README, `tests/` and `ci/` are not packaged).
`tools/deliver/chart.sh` (`make check`, Check) fails a tree whose packaged
chart is not its version's line, and the publisher refuses a version whose digest is not
recorded or that the registry holds with other content. **Any change to a packaged file
bumps `version:` and appends a line; an application gets it by moving its pin.**

An application pins the pair, version and digest (studio-actions, `chart.lock`): its
CI pulls the version, digests the archive the same way and refuses it on any difference.
Nothing else is pinned, so a commit of this repository that changes no packaged file never
breaks an application's build.

## Fixtures and tests

What the fixtures under `ci/` reach, and what each suite proves, is
[Test](../../../../docs/guides/test.md#the-fixtures-are-the-validation-contract).
`helm unittest --strict .` runs ten suites grouped by promise. The identity
suite snapshots the catalog fields. Scenarios assert each Record’s identity
and runtime tests check the replica count independently.
`tools/checks/render-diff.sh` shows what a change does to what the cluster runs.

## HTTP service dashboard

An application may keep just its description in
`telemetry/dashboards/service.json` with `"template": "http-service"`.
The two fields select a reviewed dashboard. Workload names come from the
unit and the release namespace. A custom dashboard remains a full Grafana
document. Nothing in a dashboard runs as Helm template code.
