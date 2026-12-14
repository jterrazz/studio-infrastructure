# The manifest chart

One chart renders one `manifest.yaml`: a **Service** of this repository
(`services/<capability>/<service>/manifest.yaml`, deployed by the helmfile) or an
**Application** of its own repository (`.infrastructure/manifest.yaml`, deployed by its CI).
Both are a _unit_: one release, one identity, one set of rules.

`values.yaml` holds every default, `values.schema.json` judges a manifest strictly (an
unknown key fails the render), and `tests/` pins each behaviour. This page says what the
sections mean; the schema is the reference for every key.

## The file

```yaml
apiVersion: studio.jterrazz.com/v2
kind: Service # or Application

identity: # who the unit is: name, title, description, owner, links
runtime: # what runs: one key per workload, or `chart`, or `bundled`
storage: # what it keeps: one key per volume
connections: # who reaches it (`exposes`) and what it reaches (`consumes`)
health: # how it is judged: probes and checks
environments: # an Application's: what differs per environment
```

| Kind        | Namespace                                         | Release               | Secrets folder                 |
| ----------- | ------------------------------------------------- | --------------------- | ------------------------------ |
| Service     | `platform-<capability>`, from the folder above it | `<service>`           | `/services/<capability>/<svc>` |
| Application | `<app>-<environment>`, or `<app>` when shared     | the namespace's name  | `/applications/<app>`          |

An Application declares `environments.<name>` (one word, lowercase) and each key is one
release; `scope: shared` makes it one release for every environment, deployed on `deploy:
push` or `deploy: release`. An environment's block holds any of `runtime`, `storage`,
`connections`, `health`: maps merge key by key into the base, a list replaces it.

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
| Security context | non-root uid 1000, read-only root, no capabilities; `runAsRoot` and `securityContext` are the two declared exceptions |
| Pull secret      | `registry-credentials`, synced only when an image comes from the in-house registry      |
| `migrate`        | an argv run as an init container of the same image, before the workload                 |
| `files`          | `<path in the pod>: <file in the unit's folder>`, mounted from a ConfigMap, one file each |

Env merges by key (an environment's value wins) and an environment that names a workload
the base does not declare fails the render: a typo never starts a second workload.

## Storage

**This is the only section where a mistake loses data.** A volume is a hostPath
PersistentVolume, `Retain`, pinned to the node, and its claim.

```yaml
storage:
  postgres:
    size: 10Gi
    path: /var/lib/k8s-data/plan/postgres # a Service: absolute, always written
```

- `path` is **required**; there is no derived default. A Service writes the absolute
  directory of the node, under `/var/lib/`. An Application writes a path relative to its
  own directory `/var/lib/k8s-data/<instance>` (`.` is the directory itself) and cannot
  leave it; the ownership policy refuses anything else at admission.
- Two volumes of one unit may not share or nest a directory, and a Service's volume may
  not sit inside another unit's (read from the catalog). Both fail the render.
- A Service's volume refuses a directory that does not exist (`hostPath.type:
  Directory`): on a node that holds data, a missing directory is a wrong path, never a
  new volume. `context.createVolumes` (the deploy's `platform_create_volumes`) turns it
  into `DirectoryOrCreate` for a node's first deploy and for the upgrade test. An
  Application's directory is created, since its first deploy has none.
- The PersistentVolume names its claim (`claimRef`), so no other claim can bind it.
- `tests/storage_paths_test.yaml` pins the directory of every volume of every Service and
  of the five applications, by hand. A new volume adds a line there; a line there changes
  only with a migration of the data it names.

A workload mounts a volume with `mounts: { <volume>: <path> }`.

## Secrets

A workload lists the keys it reads (`secrets: [KEY]`, as env; `secretFiles: { <path>:
KEY }`, as files). The chart syncs exactly those keys from the unit's Infisical folder
into one Secret, `<unit>-secrets`. The folder is derived, never written: see the table
above. `secretFiles: { <path>: <secret>/<key> }` mounts a Secret the deploy itself writes.

`files/secrets-path-overrides.yaml` is the one **temporary** table from a derived folder
to the folder the secrets are in today. The chart, the ownership policy and Ansible read
the same file; it ends as `{}`.

## Connections

`exposes` lists what the unit offers, `consumes` what it uses. **A flow exists only when
both sides declare it.**

```yaml
connections:
  exposes:
    - name: web # a route: host, optional path
      kind: http
      host: plan.internal.jterrazz.com
      to: [tailnet]
    - name: postgres # no host: reachable in the cluster by whom `to` names
      kind: tcp
      port: 5432
      to: [openpanel]
  consumes: [telemetry, internet]
```

- `to` names who may reach the entry: `internet` (the tunnel entrypoint, a public DNS
  record), `tailnet` (the websecure entrypoint), `applications` (every app namespace), a
  unit, or a capability's consumers. It renders the ingress half of the NetworkPolicy,
  with the peer's namespace and pod labels.
- `consumes` names `internet`, `apiserver`, `anywhere`, a unit, a capability
  (`telemetry`, `intelligence`), or `{ application: <name> }`: the egress half, and the env a capability injects. A
  consumer the provider does not admit fails the render instead of timing out at runtime.
- An entry with a `host` is a Traefik route: `path`, `stripPrefix`, `redirectTo`,
  `preservePath` shape it, `smoke` states what its probe expects (derived when absent).
  A `*.zone` host issues that zone's wildcard certificate instead.
- `kind: mcp` registers the entry for the MCP gateway.
- Every namespace is default-deny. Workloads of one unit reach each other; nothing else
  does unless declared.

### How `consumes` is resolved: the catalog

`files/catalog.yaml` lists what every Service exposes: its namespace, pod labels, ports,
consumers, the capabilities it provides, its volumes' directories. `src/scripts/catalog.sh`
generates it from the tree (`make catalog`); `make check` refuses a copy that is behind.
It is a file in the chart, not a `lookup` against the cluster, so `helm template`, the unit
tests and an application's own CI see what a deploy sees. The price: a change to what a
Service exposes reaches an Application when the chart version it pins contains it.

## Health

`health.probes.<workload>` gives the kubelet its paths (`ready`, `alive`), or an `exec`
argv for a workload with no HTTP listener. `health.checks` is what the prober asserts, each `{ name, level, severity, for }`
with one of:

| Check    | Keys                                                                                                  |
| -------- | ----------------------------------------------------------------------------------------------------- |
| `http`   | `connection` (or `workload` + `port`), `path`, `method`, `expect`, `contentType`, `match`, `maxAge`   |
| `tcp`    | `connection` (or `workload` + `port`)                                                                 |
| `mcp`    | `connection`, `minTools`                                                                              |
| `metric` | `query`, `below` or `above`, `absent: ok \| fail`                                                     |

A route with no `http` check of its own gets one from its smoke contract, and a `kind: mcp`
entry with no `mcp` check gets one. **The chart writes the record; the prober is another
unit and is not built here.** `context.prober.enabled` admits it in the NetworkPolicy and
renders the generic alert once it exists.

## Records

What the estate's readers discover instead of holding a list. Each is a ConfigMap labelled
`studio.jterrazz.com/record=<kind>` and `studio.jterrazz.com/unit=<unit>`, one key, YAML.

| Record    | Key            | Reader          | Holds                                                                                                  |
| --------- | -------------- | --------------- | ------------------------------------------------------------------------------------------------------ |
| `catalog` | `unit.yaml`    | the portal      | identity, kind, environment, namespace, repository, workloads and images, volumes, `exposes`, `consumes` |
| `checks`  | `checks.yaml`  | the prober      | `unit`, `namespace`, `capability`, `environment`, and each check resolved                              |
| `mcp`     | `servers.yaml` | the MCP gateway | each `kind: mcp` entry: `name`, `internal`, `host`, `url`, `to`                                        |

A resolved check carries `type`, and what the prober dials: `internal` (through the
Service) with `host` (the Host header to send, always) and `url` (the public address), or
`address` for tcp, or `pods: { selector, port }` for a listener no Service fronts.

## Observability

A unit ships Grafana's own formats beside its manifest: `observability/dashboards/<kind>.json`
and `observability/alerts/<name>.yaml`. The deployer passes their content; the chart
derives each dashboard's uid, title and folder. They are provisioned from the primary
release alone (`prod`, or a shared unit), so a staging release never doubles an alert, and
every environment still renders them, so a bad file fails staging first.

## Versions

The chart is published as `oci://registry.internal.jterrazz.com/charts/manifest` by
version (`src/ansible/roles/publish`), and a published version is never written twice. An
application's CI pulls the version its repository pins. `charts/app`, the chart
applications deployed through before, stays in the registry as last published.

## Fixtures and tests

| File                           | Branch                                                          |
| ------------------------------ | --------------------------------------------------------------- |
| `ci/test-values.yaml`          | an Application, every key, in `prod` and `staging`              |
| `ci/application-shared.yaml`   | a shared Application                                            |
| `ci/service-workloads.yaml`    | a Service of several workloads and volumes                      |
| `ci/service-chart.yaml`        | a Service beside an upstream chart                              |
| `ci/service-bundled.yaml`      | a Service k3s bundles                                           |
| `ci/applications/*.yaml`       | the five applications, as their repositories will hold them     |

`helm unittest --strict .` runs the suites; `tests/snapshot_test.yaml` and
`tests/applications_test.yaml` pin full renders, re-recorded with `-u` and read in review.
`src/scripts/render-diff.sh` shows what a change does to what the cluster runs.
