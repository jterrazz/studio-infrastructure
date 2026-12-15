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
    path: /var/lib/k8s-data/plan/postgres # a Service: absolute, always written
```

- `path` is **required**; there is no derived default. A Service writes the absolute
  directory of the node, under `/var/lib/`. An Application writes a path relative to its
  own directory `/var/lib/k8s-data/<instance>` (`.` is the directory itself) and cannot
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
  refuses any change to a volume's source). The volumes the pre-restructure releases
  created are `DirectoryOrCreate`: a Service's PersistentVolume object is deleted and
  created again at its cutover (`Retain` and a hostPath: the directory and what it holds
  are untouched), never patched and never re-annotated to a new release.
- `backup: none` says the nightly export leaves the volume out (a cache, a queue, a
  registry, what its owner already exports). The chart writes it on the PersistentVolume
  (`studio.jterrazz.com/backup: none`), which is what the export on the node reads; a
  volume that says nothing is exported.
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
- `consumes` names `internet`, `apiserver`, `anywhere`, `records`, `checked-units`, a unit,
  a capability (`telemetry`, `intelligence`), or `{ application: <name> }`: the egress half,
  and the env a capability injects. A consumer the provider does not admit fails the render
  instead of timing out at runtime.
- `scrape: /path` on an entry asks VictoriaMetrics to read it: its `to` names
  `victoria-metrics`, and the workload's pods carry the `prometheus.io/*` annotations
  VictoriaMetrics discovers. One scraped entry per workload; an upstream chart's pods are
  annotated by its own values.
- An entry with a `host` is a Traefik route: `path`, `stripPrefix`, `redirectTo`,
  `preservePath` shape it, `except: [/prefix]` leaves path prefixes out of it (what listens
  there is then reached in the cluster alone), `smoke` states what its probe expects
  (derived when absent). A `*.zone` host issues that zone's wildcard certificate instead.
- An Application's host must be granted to it in `charts/cluster/values.yaml`
  (`applicationHosts`): the ownership policy refuses a route for any other host.
- An Application consumes units, capabilities and `internet`. An address, `apiserver` and
  `anywhere` are a Service's alone, and fail an Application's render.
- **`records` and `checked-units` are grants**, held in `files/grants.yaml` (read by both
  charts), each to named `scope: shared` Applications: the portal and the prober. `records`
  gives the unit a ServiceAccount the cluster chart binds to `list` Records (nothing else)
  and opens the API server's port, 6443, at any address (kube-router judges egress after
  DNAT, so the API server is the node's address). `checked-units` opens every app and
  platform namespace and Traefik's pod; each checked unit admits the prober on the ports it
  checks and nothing else. Any other Application naming either fails its render.
- `kind: mcp` states an MCP endpoint: it is in the Record's `exposes`, and checked.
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

Two things, with two readers.

**`health.probes.<workload>`** is the kubelet's: `ready` (readiness), `alive` (startup and
liveness; `ready` serves all three when `alive` is absent), or an `exec` argv for a
workload with no HTTP listener. Readiness may depend on what the workload needs; **`alive`
must not**: a liveness probe that fails on a dependency restarts a healthy process and hides
the outage behind a crash loop.

**`health.checks`** is the prober's: what must be true for the unit to be called healthy,
judged from outside the pod. One vocabulary, the same for a Service and an Application:

| Key        | On a check                                                                              |
| ---------- | --------------------------------------------------------------------------------------- |
| `name`     | unique in the unit; it becomes a series                                                 |
| `level`    | `service` (the unit is down without it; the default) or `detail` (it explains why)      |
| `severity` | `critical` or `warning` (the default)                                                   |
| `for`      | how long it must fail before it counts (`5m` by default; `0m` for a fact that is never a blip) |

and exactly one of:

| Check    | Keys                                                                                                |
| -------- | --------------------------------------------------------------------------------------------------- |
| `http`   | a target, `path`, `method`, `expect`, `contentType`, `match`, `maxAge`                              |
| `tcp`    | a target                                                                                            |
| `mcp`    | `connection` (a `kind: mcp` entry), `minTools`                                                      |
| `metric` | `query`, then `below` or `above`, and `absent: ok \| fail` (what no series means; `fail` by default) |

- **A target** is `connection: <name of an exposes entry>`, or `workload: <name>` (with
  `port` when it is not the workload's own) for a listener `exposes` does not name: that
  port joins the workload's Service. Never both. A check dials a Service of the unit's own
  namespace, never a pod and never through Traefik, so an ingress outage reddens Traefik and
  not every unit behind it. An upstream chart's or k3s' listener is checked through a
  `connection`.
- **A check is read-only by construction**: `method` is `GET` (the default) or `HEAD`, in the
  schema and in the Record's CRD. A route whose smoke contract is a `POST` gets no derived
  check; what proves it is the smoke contract, from outside.
- `path` is the workload's own path, past any prefix its route strips.
- `expect` is the statuses that pass, as `smoke.expect` writes them: `"200"`, `"200,307"`.
- `match` is `<path in the JSON body>: <value>`, every pair required. A path is dotted, and
  a bracketed number indexes a list: `data[0].object: model` (the schema refuses `data.0`).
- `maxAge` is `<path>: <duration>`: the timestamp there is no older than that.
- `minTools` is the fewest tools `tools/list` may answer.

A route with no `http` check of its own gets one from its smoke contract, and a `kind: mcp`
entry with no `mcp` check gets one. A fact is a check or an alert rule, never both: a rule
that already names its culprit (a certificate, a scrape target, a crash loop) stays a rule.
**The chart writes the Record; the prober is another unit and is not built here.** Every
checked port admits the Applications `files/grants.yaml` grants `checked-units`, and the
prober ships the one generic alert rule over its own metric. Every unit of the tree declares the checks that hold on the cluster today;
`MIGRATION-NOTES.md` (Health) lists the ones that wait on code elsewhere.

## Records

What the estate's readers discover instead of holding a list: **one `Record`
(`studio.jterrazz.com/v1`, `charts/cluster`, `crds/record.yaml`) per unit**, named after the
unit, in the unit's own namespace. Its identity is (namespace, unit). The cluster's policy
`record-identity` binds every field that says who it is to that namespace, whoever writes
it: `spec.namespace` is the namespace, an app namespace's Record is that app in that
environment, a `platform-<capability>` Record is a Service of that capability, and every
check dials a Service of that namespace. No namespace can shadow or green-wash another's
unit. The portal reads all of it, the prober `spec.checks`; both `list` Records, the one
cross-namespace read an Application is granted (`records`, above).

| Field         | Holds                                                                                             |
| ------------- | ------------------------------------------------------------------------------------------------- |
| `namespace`   | the namespace, as the chart writes it                                                             |
| `kind`        | `Service` or `Application`                                                                        |
| `capability`  | a Service's capability; `application` for an Application                                          |
| `environment` | an Application's environment, or `shared`; `prod` for a Service                                   |
| `title`, `description`, `owner`, `repository`, `links` | identity                                                 |
| `workloads`   | `name`, `image`, `kind` (Deployment or CronJob)                                                   |
| `chart`       | an upstream chart's `name` and `version`                                                          |
| `volumes`     | the volume names                                                                                  |
| `exposes`     | each entry: `name`, `kind`, `to`, `address`, `internal`, `host`, `url`, `redirectTo`, `certificate`, `scrape` |
| `consumes`    | the names consumed                                                                                |
| `dashboards`  | `uid`, `title` of each dashboard the primary release provisions (none on a staging Record)        |
| `checks`      | each check resolved                                                                               |

A resolved check carries `name`, `type`, `level`, `severity`, `for`, then what the prober
dials: `internal` (`http://<service>.<namespace>.svc.cluster.local:<port><path>`) with `host`
(the Host header to send) and `url` (the public address) when it is routed, or `address`
(`<service>.<namespace>.svc.cluster.local:<port>`) for tcp; `connection` when it checks an
`exposes` entry; and what it judges: `method`, `expect`, `contentType`, `match`, `maxAge`,
`minTools`, `query`, `below`, `above`, `absent`. A Record with no check is a unit that is
unchecked, and says so.

## Telemetry

A unit ships Grafana's own formats beside its manifest: `telemetry/dashboards/<kind>.json`
and `telemetry/alerts/<name>.yaml`. The deployer passes their content; the chart
derives each dashboard's uid, title and folder. They are provisioned from the primary
release alone (`prod`, or a shared unit), so a staging release never doubles an alert, and
every environment still renders them, so a bad file fails staging first.

## Versions

The chart is published as `oci://registry.internal.jterrazz.com/charts/manifest` by
version (`src/ansible/roles/publish`), and a published version is never written twice: the
registry grants no overwrite under `charts/**`, and the publisher fails a deploy whose
chart differs from the one published at its version. **Any change to the chart bumps
`version:`, and an application gets it by moving its pin.** An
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
| `ci/applications/*.yaml`       | the five applications, and the prober and the portal (the two grants), as their repositories will hold them |

`helm unittest --strict .` runs the suites; `tests/snapshot_test.yaml` and
`tests/applications_test.yaml` pin full renders, re-recorded with `-u` and read in review.
`src/scripts/render-diff.sh` shows what a change does to what the cluster runs.
