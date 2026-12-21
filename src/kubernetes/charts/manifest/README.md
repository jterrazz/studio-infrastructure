# The manifest

One `manifest.yaml` says what a unit is. This chart turns it into everything the unit needs in the cluster: its
workloads, volumes, secrets, routes, network rules, checks and dashboards. Every unit goes through it, which is why they
all behave the same way.

This is the contract between the platform and whoever writes a manifest: what each key means, and what it produces.

- **The schema is strict** (`values.schema.json`). An unknown key fails the render, so a typing mistake never becomes an
  ignored setting.
- **The chart is published.** An application's CI renders exactly what the platform's own deploy renders.
- **To list every key** with its constraints and default, run `make -s generate VIEW=manifest`.

## The file

```yaml
apiVersion: studio.jterrazz.com/v2   # required, this exact value
kind: Service                        # required: Host | Service | Application
identity: {}                         # required: who the unit is
runtime: {}                          # what runs
storage: {}                          # what it keeps
connections: {}                      # who reaches it, what it reaches
health: {}                           # how it is judged
environments: {}                     # an Application's: what differs per environment
```

The `kind` decides what the other sections may hold:

| Rule | `Host` | `Service` | `Application` |
| --- | --- | --- | --- |
| `identity.name` | `host` | its folder's name | its repository's name, or one the policy pairs with it |
| `runtime` | empty: it runs nothing | workloads, `chart` or `bundled` | workloads only |
| `storage` | empty | `path` absolute, under `/srv/` or `/var/lib/` | `path` relative to its own directory |
| `environments` | none | none | at least one |
| `consumes` an address, `apiserver`, `anywhere` | not applicable | allowed | refused |

Three keys are in the schema but never in a manifest:

- `context` is what the deployer hands the chart beside the manifest:
  `environment`, `image` (by digest) and `repository` for an Application,
  `capability` and `nodeName` for a Service, the content of the unit's `files`,
  its `telemetry` files (`dashboards`, `alerts`), and for a test a `catalog`
  or `emit`. The helmfile writes it here; an application's CI writes it with
  the collector the chart ships, `deployer/context.sh`.
- `defaults` is the chart's own, in its `values.yaml`: what every workload
  starts from.
- `global` is Helm's.

## Who runs it

The helmfile of this repository deploys the Host and the Services. An
application's own CI deploys its `.infrastructure/manifest.yaml`, with the
version of the chart it pins.

A Service and the Host are released under their own name, an Application under its
namespace's ([names](../../README.md#one-name-finds-everything)).

**Environments.** Each `environments.<name>` of an Application is one release. Its
block is merged over the base: maps merge key by key, a list replaces. An
undeclared environment fails the render. A misspelt workload name does not: it
adds a second workload, so compare the rendered names.

**The context.** The deployer passes what a manifest cannot know, under `context`:
the environment and the image digest for an Application, the capability and the
node for a Service, and the content of every file the manifest names. A manifest
never writes `context`.

## identity

| Key | Holds |
| --- | --- |
| `name` | required. The one name: release, image, volume prefix, secrets folder leaf. Kebab-case |
| `title` | what people call it, shown by Studio OS and Grafana |
| `description` | one sentence |
| `owner` | who answers for it; `studio` by default |
| `links` | a list of `{ name, url }`, each `url` starting with `http://` or `https://` |

## runtime

A unit runs one of three things:

- **Workloads** (`runtime.<workload>`). Each is a Deployment, or a CronJob if it
  has a `schedule`; all are in one release. In an Application, a workload without
  an `image` runs the one its CI just built. Pin an image only for another
  program, such as a database.
- **An upstream chart** (`runtime.chart`). The helmfile installs it as release
  `<service>`. This chart is installed beside it as `<service>-manifest` and adds
  what the vendor does not know: volumes, Secret, routes, network rules, Record.
  Set `selector` if the vendor's pods lack `app.kubernetes.io/instance`.
- **Something k3s already runs** (`runtime.bundled`), which is Traefik. Nothing is
  installed. The unit declares its connections and the `config` file that Ansible
  applies.

### The keys

One key per workload (a kebab-case name, its Deployment's), or `chart`, or
`bundled`.

| Workload key | Holds |
| --- | --- |
| `image` | required for a Service. An Application workload with no image takes `context.image` |
| `port` | the container port, and the Service's. Absent: no Service and no default probe |
| `replicas` | an integer, 0 or more |
| `command`, `args` | argv lists |
| `migrate` | the startup task's argv, run without a shell as the pod's init container ([ADR-030](../../../../docs/decisions/030-an-image-runs-the-app-and-the-chart-runs-its-startup-task.md)) |
| `schedule` | a cron expression: the workload is a CronJob, with no Service and no probe |
| `strategy` | `Recreate` or `RollingUpdate`. Unset, it is derived: `Recreate` when a volume is mounted |
| `resources` | `cpu`, `memory`, `memoryLimit`. The limit is twice the request unless written; there is no CPU limit |
| `env` | `KEY: value`, a string, a number or a boolean |
| `secrets` | keys of the unit's own Infisical folder, as env ([Secrets](../../../../docs/concepts/security.md#secrets)) |
| `secretFiles` | container path to a key of the unit's folder, or to `<secret>/<key>` of a Secret the deploy writes |
| `mounts` | a volume of `storage` to a container path |
| `files` | container path to a file of the unit's folder, mounted read-only |
| `hostAliases` | address to names, written to the pod's `/etc/hosts`. For a server that answers only to a name it resolves itself, never a way to reach another unit |
| `securityContext` | the container's, beside the chart's. Privileged mode, privilege escalation and added capabilities other than `NET_BIND_SERVICE` are refused; an Application also keeps its read-only root |
| `runAsRoot` | `true` drops the chart's uid 1000. Written with its reason |

A tool shipped as a Helm chart is declared under `chart`; the helmfile
installs it as the release `<service>` and this chart beside it as
`<service>-manifest`.

| `chart` key | Holds |
| --- | --- |
| `repository` | required. The Helm repository, `https://` or `oci://` |
| `name`, `version` | required. The chart and its pin |
| `values` | the values file, under `upstream/` |
| `selector` | the upstream pods' labels, when they lack `app.kubernetes.io/instance=<unit>` |
| `crds` | `true`: it installs resource definitions other units render, so it is applied first |
| `secrets` | keys synced into `<unit>-secrets`, which the upstream values read by name |
| `secretTemplates` | key of `<unit>-secrets` to a file the Infisical operator renders |

Something k3s runs itself (Traefik) is declared under `bundled`.

| `bundled` key | Holds |
| --- | --- |
| `namespace` | required. Where k3s runs it |
| `selector` | required. Its pods' labels |
| `config` | the HelmChartConfig file that Ansible applies |

### What a workload gets without asking

| Behaviour | Rule |
| --- | --- |
| Memory limit | twice the request, unless `resources.memoryLimit` is set. No CPU limit |
| `NODE_OPTIONS` | `--max-old-space-size` at 75% of the request, from 512Mi up, unless the environment sets it |
| `PORT` | the workload's `port` |
| Telemetry names | `OTEL_SERVICE_NAME` and the environment attribute, for an Application |
| Rollout | `Recreate` if it mounts a volume, so that one writer runs at a time; `RollingUpdate` otherwise |
| Pull secret | `registry-credentials`, only for an image of the studio's registry |
| Ports | only the declared ones are exposed |

### What a workload may not do

Each container runs as user and group 1000, never as root, with no privilege
escalation, no Linux capability and the runtime's seccomp profile. `runAsRoot`
and `securityContext` declare the exceptions. Two limits hold whatever they say:

- The render refuses `privileged`, `allowPrivilegeEscalation` and any added
  capability but `NET_BIND_SERVICE`.
- An Application's root filesystem is read-only, and it cannot opt out. A
  Service's is writable unless its `securityContext` says otherwise.

## storage

One key per volume (kebab-case). Verify the path against the data on
disk. `Directory` refuses a missing directory but accepts an empty one.

| Key | Holds |
| --- | --- |
| `size` | required. `<n>Mi`, `<n>Gi` or `<n>Ti` |
| `path` | required. The directory of the node the data is in. A Service writes it in full; an Application writes a path under its own directory, and `.` means a directory named after the volume |
| `backup` | `none` excludes the volume from nightly export. Staging is skipped even without it |

A volume is a directory of the node, mounted through a PersistentVolume that is
kept when the release is deleted (`Retain`). A workload mounts it with
`mounts: { <volume>: <path> }`.

```yaml
storage:
  postgres:
    size: 10Gi
    path: /srv/studio/volumes/services/workspace/kaneo/postgres # a Service: absolute, always written
```

**Compare every path with the data on disk before a deploy.** A wrong one would
start a database empty, beside its data. Several rules guard against that:

- **`path` is required**, and never derived.
  - A Service writes the absolute directory,
    `/srv/studio/volumes/services/<capability>/<service>/<volume>`. `make check`
    compares it with the grammar of `files/names.yaml`.
  - An Application writes a path relative to its own root,
    `/srv/studio/volumes/applications/<app>/<environment>`; `.` means
    `<root>/<volume>`. It cannot leave that root: admission refuses it too.
- **No two volumes share or nest a directory**, in one unit or across units. The
  render fails.
- **The directory must already exist** (`hostPath.type: Directory`). On a node
  that holds data, a missing directory means a wrong path, not a new volume.
- **A claim is reserved** on the PersistentVolume (`claimRef`), so no other claim
  can take it.
- **`tests/storage_test.yaml` lists every Service's directory by hand.** A new
  volume adds a line. An existing line changes only with a migration of its data.

**To create the directories on a new node**, run the platform playbook with
`-e platform_create_volumes=true`: it creates the Services' from the catalog. An
Application's is created before its first deploy
([Add an application](../../../../docs/guides/add-an-application.md)).

**To change `hostPath.type`** on a volume that exists, delete the
PersistentVolume object and create it again. The API server refuses to edit it.
The directory and its content are not touched. Never move the object to another
release by editing its annotations.

**To leave a volume out of the nightly export**, write `backup: none`: a cache, a
queue, or data its owner already exports. The chart copies it to the
PersistentVolume, where the export reads it. A volume that says nothing is
exported.

The helmfile also passes `context.nodeName`, which ties the volume to its node. An
application's CI omits it.

## Secrets

A manifest names keys, never values and never a folder: the folder derives from
the unit's identity, as in the table above.

- `secrets: [KEY]` gives the key as an environment variable.
- `secretFiles: { <path>: KEY }` gives it as a file.
- `secretFiles: { <path>: <secret>/<key> }` mounts a Secret that the deploy itself
  writes.

A Service copies only the keys it names into `<unit>-secrets`. An Application
copies its whole folder by default.

## connections

A flow between two units exists only when both declare it. Everything else is closed.

### Why two signatures

Several stores here check no password by design: VictoriaMetrics, VictoriaLogs, ClickHouse, Redis. The model gateway takes no
key either. For them the network is the only boundary, and a boundary the caller can open for itself is not one
([ADR-034](../../../../docs/decisions/034-a-flow-exists-when-both-sides-consent.md)).

```yaml
# openknowledge: the site is for the tailnet, its MCP server for the gateway alone
connections:
  exposes:
    - { name: web, kind: http, host: openknowledge.internal.jterrazz.com, to: [tailnet] }
    - { name: mcp, kind: mcp, path: /mcp, to: [agentgateway] }
---
# agentgateway: the second signature
connections:
  consumes: [openknowledge]
```

If the provider does not admit the consumer, the render fails in review, instead of a call that times out in production.

| In `to`, who may reach me | Means |
| --- | --- |
| `internet` | the public, through the tunnel |
| `tailnet` | devices on the private network |
| `applications` | every application |
| `apiserver` | the Kubernetes API, for a webhook |
| a unit's name | that unit |

| In `consumes`, what I use | Means |
| --- | --- |
| a service's name | that service |
| a contract: `telemetry`, `cli-proxy-api` | its provider, and the variables it injects |
| `{ application: <name> }` | an application |
| `internet` | any public address, private ranges excluded |
| `records`, `checked-units` | a right the platform grants by name |
| `apiserver`, `anywhere`, an address | for services only |

- **A contract injects its own address.** `consumes: [telemetry]` sets `OTEL_EXPORTER_OTLP_ENDPOINT`, so a renamed service
  breaks nobody.
- **A route needs a third signature.** The platform [grants an application its hostname](../../policy/README.md). Without it,
  one application could answer for another's name.
- **Workloads of one unit reach each other.** Two units never do without consent, even in one capability.
- **A policy filters ports, not paths.** Two paths on one port need their own control in HTTP.
- **Change both ends in one window.** On 15 December 2026 an application called a renamed service for three hours.

### The keys of a connection

`exposes` is a list of what the unit offers:

| `exposes` key | Holds |
| --- | --- |
| `name` | required |
| `kind` | required: `http`, `mcp` or `tcp` |
| `to` | required, one or more: `internet`, `tailnet`, `applications`, `apiserver`, a unit |
| `workload` | the workload behind it, optional when the unit has one. Beside an upstream chart, its Service name |
| `port` | the pod port. The workload's by default |
| `host` | `http`, `mcp`: the hostname Traefik routes. `*.zone` issues that zone's wildcard certificate |
| `path` | the route's prefix, or the MCP endpoint |
| `except` | prefixes of the host this route does not serve, so what listens there is reached inside the cluster alone |
| `stripPrefix` | `false` keeps the path, `true` strips the route prefix, a string strips that prefix |
| `redirectTo` | a redirect's target, `https://` |
| `preservePath` | the redirect keeps the path |
| `smoke` | `false`, or `{ path, expect, method }`: what the probe from outside expects. `method` is `GET`, `POST` or `HEAD`; `expect` lists statuses below 500. On `kind: mcp`, `false` drops the derived check, for a server that answers no one without a credential |
| `capability` | `{ env: {} }`: the entry's name becomes a contract others consume, and they get that env |
| `scrape` | the path VictoriaMetrics scrapes on this entry's port. Its `to` names `victoria-metrics` |

`consumes` is a list of what the unit uses. An item is a name (`internet`,
`apiserver`, `anywhere`, `records`, `checked-units`, a capability, a unit), or
an object:

| `consumes` key | Holds |
| --- | --- |
| `name` | a name as above; use `name` with an address, or `application` for an app |
| `application` | an Application, which no catalog lists |
| `address` | one IPv4 address outside the cluster, with `ports`; a Service's alone |
| `ports` | ports for an address, application or `internet` |
| `workloads` | which of the unit's workloads dial it; all of them by default |

### What it renders

- **Network rules.** Each `to` of an `exposes` entry opens the provider's side;
  each `consumes` opens the consumer's. An
  Application's namespace also gets `default-deny` and `allow-dns`; the `cluster`
  chart gives a Service's namespace its own baseline.
- **Routes.** An entry with a `host` becomes an IngressRoute, on the `tunnel`
  entrypoint for `to: [internet]` or `websecure` for `to: [tailnet]`, with its
  Middlewares and its smoke test (`studio.jterrazz.com/smoke-*`). `except` leaves
  a path out. A `*.zone` host renders the zone's wildcard certificate instead.
- **Environment.** A consumed capability adds its `capability.env` to the
  consumer's workloads. A value the workload sets itself wins.
- **Scraping.** `scrape: /path`, on an entry whose `to` names `victoria-metrics`,
  annotates the pods, for one entry per workload. The pods of an upstream chart
  are annotated in that chart's values.
- **Clients.** `clients`, for a Service only, creates one ServiceAccount per name,
  with no pod and no rights. It is the identity of a caller outside the cluster,
  which the unit judges itself. The MCP gateway uses it
  ([ADR-038](../../../../docs/decisions/038-agentgateway-is-the-one-mcp-door-and-a-client-is-a-serviceaccount.md)).

### Grants

A few Applications need a right that no manifest can give itself. It is written in
`src/kubernetes/policy/applications.yaml`, and `make generate` copies it to
`files/generated/grants.yaml`, which both charts read.

| Grant | Gives |
| --- | --- |
| `records` | a ServiceAccount that may list the Records, and port 6443 to call the API server |
| `checked-units` | the network path to every port that a declared check names, and nothing else |
| `gateway-mcp` | a one-hour token for the MCP gateway, mounted by the `cluster` chart's admission policy `mcp-reader`, in production only |

An Application whose manifest uses `records` or `checked-units` without the grant
fails its render. Port 6443 is open to any address, because the network policy is
applied after the API server's address has been translated to the node's.

### The catalog

To render a `consumes`, the chart must know the other unit. It reads
`files/generated/catalog.yaml`, which lists each Service's namespace, pod labels,
ports, consumers, capabilities and volume directories. `make generate` writes it
from the folders, and `make check` refuses a stale copy.

It is a file, not a question to the live cluster (`lookup`), so tests and an
application's CI see what a deploy sees. The price is a delay: an Application sees
a change to a Service when it pins a chart version that contains it.

## health

`probes.<workload>` is the kubelet's: `ready` (a path), `alive` (a path),
`exec` (an argv). `ready` serves all three probes when `alive` is absent.

`checks` is the prober's: a list, each with a `name` unique in the unit, a
`level` (`service` by default, or `detail`), a `severity` (`warning` by
default, or `critical`), a confirmation period `for` (`<n>s`, `m`, `h` or
`d`; five minutes by default), and exactly one kind:

| Kind | Keys |
| --- | --- |
| `http` | a target; `path`; `method` (`GET` or `HEAD`); `expect` (`"200,307"`, 200 by default); `contentType` (a prefix); `match` (field to value); `maxAge` (field to a duration) |
| `tcp` | a target |
| `mcp` | `connection` (required, a `kind: mcp` entry), `minTools`, `requiredTools` (all exact names must appear) |
| `metric` | `query` (required); `below` or `above`; `absent` (`fail` by default, or `ok` for a failure counter that exists only after a failure) |

A target is `connection` (an `exposes` entry of the unit), or `workload` and
`port` (a listener `exposes` does not name), never both. A `match` or `maxAge`
field is a dotted path with bracketed list indexes, `data[0].object`. Both levels
notify, on the channel of their severity; what each means is
[Health](../../services/telemetry/README.md#health) and [Alerting](../../services/telemetry/README.md#alerts).

### What the chart does with it

- **It renders `health.probes`** for the kubelet. `ready` decides readiness;
  `alive` decides startup and restarts. Without `alive`, `ready` does all three.
  `exec` runs a command instead.
- **It resolves each check's address** into the Record: the Service of the
  connection or workload it names. A check never crosses Traefik, so an ingress
  outage turns Traefik red and not every unit behind it.
- **It adds the checks nobody wrote.** A route without an `http` check gets one
  from its smoke test, unless that test is a `POST`, since a check only reads. An
  MCP entry without a check gets one, unless it says `smoke: false`: that server
  answers nobody without a credential, and the prober holds none.
- **It admits the prober** on each checked port.

A fact is a check or an alert rule, never both. If a rule already names its
culprit (a certificate, a scrape target, a crash loop), it stays a rule. The
prober that runs the checks is another unit.

## environments

An Application's, one key per environment (lowercase letters and digits).
Each holds a required `deploy` and any of `runtime`, `storage`,
`connections` and `health`, merged into the base.

| Key | Holds |
| --- | --- |
| `deploy` | required. `push`: every push to main deploys it. `release`: a `v*` tag does. Read by the application's CI alone |
| the four sections | a map merges key by key and the environment's value wins; a list replaces the base's |

A new runtime key in an overlay can create a second workload. Inspect the
rendered names in each environment before shipping. The environments an
application may deploy to are a closed list of the platform's
([Policy](../../policy/README.md)).

## The Record

For each unit the chart also writes a **Record**: a custom resource that says what the unit is, exposes, consumes and checks,
with every address resolved. The prober and Studio OS list the Records and read nothing else about a unit. That is why a unit
added today is checked and shown today.

- **Written** by this chart alone, one per unit, in its namespace. An application's staging writes its own.
- **Read** by `studio-prober` and `studio-os`, whose grant allows one verb, `list`. A Record holds no secret.
- **Frozen** as [the catalog](#the-catalog), for renders that cannot ask the cluster.

```text
GET /apis/studio.jterrazz.com/v1/records?limit=<n>&continue=<token>
Authorization: Bearer <the pod's mounted ServiceAccount token>
```

### Its shape

`apiVersion: studio.jterrazz.com/v1`, `kind: Record`, and a `spec`:

| Field | Holds |
| --- | --- |
| `namespace` | required. Equal to `metadata.namespace` |
| `kind` | required. `Host`, `Service` or `Application` |
| `capability` | required. A Service's capability, `application` for an Application and `host` for the Host |
| `environment` | required. The application's environment, `prod` for the Host and the Services |
| `title` | required |
| `description`, `owner`, `repository`, `links` | optional. `links` is a list of `{ name, url }` |
| `workloads` | required. A list of `{ name, image, kind }`, `kind` being `Deployment` or `CronJob` |
| `chart` | optional. An upstream chart's `{ name, version }` |
| `volumes` | required. The volume names |
| `selector`, `volumePaths` | the unit's pod labels and volume directories, which the catalog needs to render a consumer's policy and to refuse a shared directory |
| `exposes` | required. Each entry below |
| `consumes` | required. The names consumed |
| `dashboards` | required. `[{ uid, title }]` the primary release provisions, empty on a staging Record |
| `checks` | required. At most 100, names unique. Empty for a unit that is not checked |

An `exposes` entry holds `name`, `kind` (`http`, `tcp`, `mcp`) and `to`, then
what applies of:

| Field | Holds |
| --- | --- |
| `address` | `<service>.<namespace>.svc.cluster.local:<port>` |
| `internal` | the in-cluster URL, for `http` and `mcp` |
| `host`, `url` | a routed entry's hostname and public address |
| `redirectTo` | a redirect's target |
| `certificate` | a wildcard entry, which has no address |
| `scrape` | the path VictoriaMetrics scrapes |
| `selector`, `port`, `env` | what a consumer's render needs: the pods behind the entry, its port, and the env a contract injects |

A check is resolved by the chart, so a reader dials without resolving
anything:

| Field | Holds |
| --- | --- |
| `name`, `type`, `level`, `severity`, `for` | required. `type` is `http`, `tcp`, `mcp` or `metric` |
| `connection` | the `exposes` entry it checks, when it checks one |
| `internal` | `http`, `mcp`: the URL to dial, on a Service of the Record's namespace |
| `address` | `tcp`: `<service>.<namespace>.svc.cluster.local:<port>` |
| `host`, `url` | a routed target: the Host header to send, the public address |
| `method`, `expect`, `contentType`, `match`, `maxAge` | `http`. `method` is `GET` or `HEAD`, absent meaning `GET` |
| `minTools` | `mcp` |
| `query`, `below`, `above`, `absent` | `metric` |

The checks a Record carries are the unit's declared ones plus the derived
ones. Eligible routes inherit an HTTP check from smoke. Redirects, POST
requests and disabled smoke tests do not. MCP entries get a tool listing
unless opted out. An explicit check of the same kind takes precedence.

### What the API server guarantees

- The schema above, on every write. A check with a `POST` is refused: a
  check never writes.
- Through `record-identity`: `spec.namespace` is the namespace. In an
  application namespace the name is the application, the kind `Application`
  and the environment the namespace's. In a service namespace the kind and
  capability belong to that namespace. Every check dials a Service of the
  Record's own namespace, so no unit can aim the prober elsewhere or make
  another look healthy.
- Not guaranteed: the syntax of `match` keys in a Record written by hand.
  The resource definition cannot type them; the chart's schema does, and the
  prober refuses a bad one.

**Deleting the CRD deletes every Record.** Helm keeps it when the release is uninstalled. To recover, reapply the release and
its units.

## Telemetry

A unit ships Grafana's own files: `telemetry/dashboards/<kind>.json` and
`telemetry/alerts/<name>.yaml`. The chart derives their identity and refuses a
file that writes its own
([ADR-041](../../../../docs/decisions/041-grafana-folders-mirror-the-tree-and-are-derived.md)):

- **Folder**: `Services/<capability>/<service>`, `Applications/<app>` or `Host`.
- **Dashboard**: its uid, title and tags come from the unit and the file name.
- **Rule group**: one per file, named after it. `runtime.yaml` is `runtime`.
- **No repetition**: a rule whose title repeats the unit's name fails the render.
- **No templates**: a dashboard is a full Grafana document, and only for questions
  specific to the unit. Studio OS already links each host to the Ingress dashboard.

Every environment renders these files, so a bad one fails in staging. Only the
main release (`prod` for an Application) installs them, so an alert never exists
twice.

## Versions

The chart is published as `oci://registry.internal.jterrazz.com/charts/manifest`
by the Publish job of the main pipeline. **A published version never changes.**

**If you change a packaged file**, raise `version:` in `Chart.yaml` and add a line
to `../manifest.digests`, with the output of `make chart-digest`. This README,
`tests/`, `ci/` and the changelog are not packaged, so they need neither.

Three guards hold that rule:

- `make check` fails if the packaged chart does not match its version's line.
- The publisher refuses a version without a recorded digest, or one that the
  registry already holds with other content.
- An application pins the version and the digest in its `chart.lock`, and its CI
  refuses any difference. It gets a change by moving that pin.

The digest covers the content of the packaged files, not the archive: the sha256
of each file, sorted by path, then the sha256 of that list
(`tools/deliver/chart.sh digest`).

## Fixtures and tests

`helm unittest --strict .` runs ten suites, one per promise. The example manifests
under `ci/` feed the renders. [Test](../../../../docs/guides/test.md#1-run-the-tree-side-checks)
says what each proves. To see what a change does to the rendered releases, run
`make diff`.
