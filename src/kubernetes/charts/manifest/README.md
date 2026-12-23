# The manifest

One file says what an application or a tool is. This chart turns it into everything Kubernetes needs to
run it: an address, a disk, its secrets, a closed network, health checks.

Read the example first. The rest of the page is a reference: every key, section by section.

## One file becomes ten objects

An invented application, complete:

```yaml
apiVersion: studio.jterrazz.com/v2
kind: Application
identity:
  name: my-app
  title: My app
  description: Serves the public site.

runtime:
  my-app:
    port: 3000
    resources: { cpu: 100m, memory: 256Mi }
    secrets: [API_KEY]
    mounts: { data: /data }
storage:
  data: { path: data, size: 1Gi }
health:
  probes: { my-app: { ready: /health } }

environments:
  prod:
    deploy: release
    connections:
      exposes:
        - { name: web, kind: http, to: [internet],
            host: my-app.jterrazz.com }
```

| You write | The chart creates |
| --- | --- |
| `identity` | a **Record**: what the unit is, for the tools that watch it |
| `runtime` | a **Deployment** and its **Service**, as a user with no privilege |
| `secrets` | an **InfisicalSecret**, which copies the values from the secret store |
| `storage` | a **PersistentVolume** and its **claim**. The data stays if the application is deleted, and is exported every night |
| `exposes` | an **IngressRoute**, from which the DNS record follows |
| nothing | three **NetworkPolicies**: everything is closed but DNS and what `connections` opens |
| `probes` | the restarts and the readiness of the pod, and a check of the public route |

**A mistake stops the render.** An unknown key is an error, so a typing slip never becomes an ignored setting.
The same chart runs in an application's own CI and in the platform's deploy, so both see the same result.

## The seven sections

```yaml
apiVersion: studio.jterrazz.com/v2   # required, this exact value
kind: Service                        # required: Host | Service | Application
identity: {}                         # required: who the unit is
runtime: {}                          # what runs
storage: {}                          # what it keeps
connections: {}                      # who reaches it, what it reaches
health: {}                           # how it is judged
environments: {}                     # an Application's: what differs in each
```

A **Service** is someone else's tool, an **Application** is the founder's code, and the **Host** is the machine
itself. The kind limits the rest:

| Section | `Host` | `Service` | `Application` |
| --- | --- | --- | --- |
| `identity.name` | `host` | its folder's name | its repository's name, or one the policy pairs with it |
| `runtime` | empty | workloads, `chart` or `bundled` | workloads only |
| `storage` | empty | a full path | a path under its own directory |
| `environments` | none | none | at least one |

`make -s generate VIEW=manifest` prints every key with its type, constraint and default.

**What a manifest never holds.** The deployer passes `context` beside the file: the environment, the image digest
and the repository for an Application, the capability and the node for a Service, and the content of the files the
manifest names. `defaults` belongs to the chart's `values.yaml`, and `global` to Helm.

## identity

| Key | Holds |
| --- | --- |
| `name` | required. Kebab-case. It names the release, the image, the volumes and the secrets folder |
| `title` | what people call it, in Studio OS and Grafana |
| `description` | one sentence |
| `owner` | who answers for it. `studio` by default |
| `links` | a list of `{ name, url }`, over `http://` or `https://` |

## runtime

A unit runs one of three things:

| Shape | Use it for | What happens |
| --- | --- | --- |
| `runtime.<workload>` | an image | a Deployment, or a CronJob if it has a `schedule` |
| `runtime.chart` | a tool shipped as a Helm chart | that chart is installed as `<service>`, and this one beside it as `<service>-manifest`, for the volumes, secrets, routes, network and Record |
| `runtime.bundled` | what k3s already runs, which is Traefik | nothing is installed. The unit declares its connections |

### A workload's keys

| Key | Holds |
| --- | --- |
| `image` | required for a Service. Without it, an Application runs the image its CI just built |
| `port` | the port the container listens on. Without one: no Service, no default probe |
| `replicas` | 0 or more. 1 by default |
| `command`, `args` | lists of arguments |
| `migrate` | a command to run before each start, without a shell ([why](../../../../docs/decisions/030-an-image-runs-the-app-and-the-chart-runs-its-startup-task.md)). If it fails, the new pod does not start |
| `schedule` | a cron expression. The workload becomes a CronJob, with no Service and no probe |
| `strategy` | `Recreate` or `RollingUpdate`. Derived when absent |
| `resources` | `cpu` (`100m` by default), `memory` (`256Mi`), `memoryLimit` |
| `env` | `KEY: value`: a string, a number or a boolean |
| `secrets` | names of secrets, given as environment variables |
| `secretFiles` | a path in the container, and the secret to put there ([Secrets](#secrets)) |
| `mounts` | a volume of `storage`, and its path in the container |
| `files` | a path in the container, and a file of the unit's folder. Read-only |
| `hostAliases` | an address and its names, for the pod's `/etc/hosts`. Only for a server that answers to a name it resolves itself, never to reach another unit |
| `securityContext` | exceptions to the container's defaults, within [limits](#what-a-workload-may-not-do) |
| `runAsRoot` | `true` drops the default user 1000. Write the reason beside it |

### What a workload gets without asking

| Subject | Rule |
| --- | --- |
| Memory limit | twice the request, unless `memoryLimit` says otherwise. There is no CPU limit |
| Rollout | `Recreate` if it mounts a volume, so that two copies never write at once. `RollingUpdate` otherwise |
| `PORT` | the workload's `port` |
| `NODE_OPTIONS` | a heap of 75% of the memory request, from 512Mi up, unless `env` sets it |
| Telemetry names | `OTEL_SERVICE_NAME` and the environment, for an Application |
| `/tmp` | 256Mi, writable, for an Application |
| Pull secret | only for an image of the studio's registry |

### What a workload may not do

Each container runs as user and group 1000, without privilege escalation or any Linux capability. `runAsRoot` and
`securityContext` declare an exception. Two limits hold whatever they say:

- **No privilege.** `privileged`, `allowPrivilegeEscalation` and any added capability but `NET_BIND_SERVICE` fail
  the render.
- **An Application cannot write to its own image.** Its root filesystem is read-only. A Service's is writable
  unless its `securityContext` says otherwise.

### An upstream chart's keys

| `chart` key | Holds |
| --- | --- |
| `repository` | required. `https://` or `oci://` |
| `name`, `version` | required |
| `values` | its values file, under `upstream/` |
| `selector` | its pods' labels, when they lack `app.kubernetes.io/instance=<unit>` |
| `crds` | `true` if it defines resource types that other units use. It is then installed first |
| `secrets` | secrets copied into `<unit>-secrets`, which its values read by name |
| `secretTemplates` | a key of `<unit>-secrets`, and a file that the Infisical operator fills in |

| `bundled` key | Holds |
| --- | --- |
| `namespace` | required. Where k3s runs it |
| `selector` | required. Its pods' labels |
| `config` | the HelmChartConfig file, which Ansible applies |

## storage

```yaml
storage:
  postgres:
    size: 10Gi
    path: /srv/studio/volumes/services/workspace/kaneo/postgres
```

| Key | Holds |
| --- | --- |
| `size` | required: `<n>Mi`, `<n>Gi` or `<n>Ti` |
| `path` | required. The directory that holds the data |
| `backup` | `none` leaves the volume out of the nightly export: a cache, a queue, or data exported by its owner. Staging is never exported |

**Compare every path with the data on disk before a deploy.** A wrong path would start a database empty, beside
its data. So nothing here is guessed:

| Guard | How |
| --- | --- |
| The path is always written | a Service writes it in full, under `/srv/` or `/var/lib/`. An Application writes it under its own `/srv/studio/volumes/applications/<app>/<environment>`, where `.` means a directory named after the volume |
| It stays at home | an Application cannot leave its directory. The cluster refuses it too |
| No two volumes share or nest a directory | the render fails, across units as well |
| The directory must exist | the pod waits instead of starting empty. An existing but empty directory is accepted, so look inside |
| The volume waits for its own claim | no other claim can take it |
| Changes are reviewed | `tests/storage_test.yaml` lists every Service's directory by hand. A line changes only with a migration of its data |

- **To create the directories on a new machine**, run the platform playbook with `-e platform_create_volumes=true`.
  It creates the Services'. An Application's is created before its first deploy
  ([Add an application](../../../../docs/guides/add-an-application.md)).
- **To change `hostPath.type`**, delete the PersistentVolume object and create it again, because Kubernetes refuses
  to edit it. The directory and its content are not touched. Never move the object to another release by editing its
  annotations.

## Secrets

A manifest names a secret and never holds its value. The folder it comes from follows from the unit's name, so a
unit cannot ask for another's ([where each folder is](../../README.md#one-name-finds-everything)).

| You write | The container gets |
| --- | --- |
| `secrets: [API_KEY]` | an environment variable |
| `secretFiles: { /run/key: API_KEY }` | a file |
| `secretFiles: { /auth/file: other-secret/key }` | a file, from a Secret that the deploy itself writes |

A Service copies only the secrets it names. An Application that names one copies its whole folder.

## connections

Two units can talk only when each manifest names the other. Everything else is closed.

```yaml
# openknowledge: people use the site, only the gateway uses the tools
connections:
  exposes:
    - { name: web, kind: http, host: openknowledge.internal.jterrazz.com, to: [tailnet] }
    - { name: mcp, kind: mcp, path: /mcp, to: [agentgateway] }
---
# agentgateway: the other side
connections:
  consumes: [openknowledge]
```

If one side is missing, the render fails in review. The alternative is a call that times out in production.

### Why two signatures

Several databases here ask for no password, and neither does the model gateway. The network rules are what
protects them. If a caller could open that door alone, it would not be a door
([ADR-034](../../../../docs/decisions/034-a-flow-exists-when-both-sides-consent.md)).

- **A route needs a third agreement.** The platform [grants an application its hostname](../../policy/README.md).
  Otherwise one application could answer in another's name.
- **Workloads of one unit reach each other.** Two units never do by default, even in the same capability.
- **A network rule filters ports, not paths.** Two paths on one port need their own control in HTTP.
- **Rename both ends in one go.** On 15 December 2026 an application called a renamed service for three hours.

### The names you can use

| In `to`: who may reach me | Means |
| --- | --- |
| `internet` | the public, through the tunnel |
| `tailnet` | devices on the private network |
| `applications` | every application |
| `apiserver` | the Kubernetes API, for a webhook |
| a unit's name | that unit |

| In `consumes`: what I use | Means |
| --- | --- |
| a service's name | that service |
| `telemetry`, `cli-proxy-api` | a service that also gives its address, as environment variables |
| `{ application: <name> }` | an application |
| `internet` | any public address, never a private one |
| `records`, `checked-units` | a right [the platform grants](#grants) |
| `apiserver`, `anywhere`, an address | for a Service only |

`consumes: [telemetry]` sets `OTEL_EXPORTER_OTLP_ENDPOINT`. No caller writes the address, so a renamed service
breaks no code.

### The keys of `exposes`

| Key | Holds |
| --- | --- |
| `name` | required |
| `kind` | required: `http`, `mcp` or `tcp` |
| `to` | required. One or more names from the table above. For both `internet` and `tailnet`, write two entries |
| `workload` | who answers. Optional when the unit has one. Beside an upstream chart, its Service's name |
| `port` | the pod's port. The workload's by default |
| `host` | the hostname, for `http` and `mcp`. `*.zone` creates that zone's wildcard certificate instead of a route |
| `path` | the route's prefix, or the MCP endpoint |
| `except` | prefixes this route leaves out. They answer 404 here and stay reachable inside the cluster |
| `stripPrefix` | by default the workload does not see the prefix `path`. `false` keeps it, a string removes that one instead |
| `redirectTo` | the target of a redirect, over `https://`. Not with `path` |
| `preservePath` | whether the redirect keeps the path. `true` by default |
| `smoke` | what a test from outside expects: `{ path, expect, method }`, or `false` |
| `capability` | `{ env: {} }`: the variables a consumer of this entry's name receives |
| `scrape` | the path where VictoriaMetrics reads metrics. `to` must name `victoria-metrics` |

**The default `smoke`** asks for the workload's `ready` path and expects 200, or 301 for a redirect. A route that
strips a prefix other than its own `path` has none. `method` is `GET`,
`POST` or `HEAD`. `expect` lists statuses below 500. On `kind: mcp`, `false` removes the free check, for a server that
answers nobody without a credential.

### The keys of `consumes`, and `clients`

An item is a name, or an object:

| Key | Holds |
| --- | --- |
| `name` | a name from the table above, or a label for an `address` |
| `application` | an Application, which the catalog does not list |
| `address` | one IPv4 address outside the cluster, with its `ports`. For a Service only |
| `ports` | for an address, an application or `internet` |
| `workloads` | which of the unit's workloads call it. All by default |

`connections.clients`, for a Service only, names callers that live outside the cluster. Each gets a ServiceAccount
with no pod and no right: an identity, which the unit judges itself. The
[MCP gateway](../../services/ai/agentgateway/README.md) uses it.

### What it renders

- **A route** listens on the public entrance or the private one, never both.
- **A Service's namespace** gets its closed baseline from the `cluster` chart, an Application's from this one.
- **A variable the workload sets itself** wins over one a service gives.
- **`scrape`** marks the pods, for one entry per workload. The pods of an upstream chart are marked in that chart's
  values.

### Grants

A few Applications need a right that no manifest can give itself. It is written in
`src/kubernetes/policy/applications.yaml`, and `make generate` copies it to `files/generated/grants.yaml`.

| Grant | Gives |
| --- | --- |
| `records` | the right to list the [Records](#the-record), and port 6443 to ask the API server |
| `checked-units` | the network path to every port that a declared check names, and nothing else |
| `gateway-mcp` | a one-hour token for the MCP gateway, in production only |

Using `records` or `checked-units` without the grant fails the render. The rule allows port 6443 to any address: by
the time Kubernetes applies it, the API server's address has already been rewritten.

### The catalog

To open a connection, the chart must know the other unit. It reads `files/generated/catalog.yaml`: each Service's
namespace, labels, ports, consumers and volume directories. `make generate` writes it from the folders, and
`make check` refuses a stale copy.

It is a file and not a question to the live cluster, so a test sees what a deploy sees. The price is a delay: an
Application sees a change to a Service once it uses a chart version that contains it.

## health

Two readers ask two questions. Kubernetes asks **"should I restart or wait?"** and reads `probes`. The prober asks
**"does it do its job?"** every minute, reads `checks`, and warns the founder.

| `probes.<workload>` key | Holds |
| --- | --- |
| `ready` | the path that says it can take traffic. Without `alive`, it also decides restarts |
| `alive` | the path that decides startup and restarts |
| `exec` | a command to run instead |

Without a probe, Kubernetes only tests that the port accepts a connection.

| `checks[]` key | Holds |
| --- | --- |
| `name` | required, unique in the unit |
| `level` | `service` by default, or `detail` |
| `severity` | `warning` by default, or `critical` |
| `for` | how long it must fail before it counts: `<n>s`, `m`, `h` or `d`. `5m` by default |
| one kind | exactly one of the four below |

| Kind | Keys |
| --- | --- |
| `http` | a target; `path`; `method` (`GET`, `HEAD`); `expect` (`"200,307"`, 200 by default); `contentType` (a prefix); `match` (field to value); `maxAge` (field to a duration) |
| `tcp` | a target |
| `mcp` | `connection` (required, a `kind: mcp` entry); `minTools`; `requiredTools` (exact names) |
| `metric` | `query` (required); `below` or `above`; `absent`: `fail` by default, or `ok` for a counter that exists only after a first failure |

- **A target** is a `connection` of `exposes`, or a `workload` and `port` that `exposes` does not name. Never both.
- **A field** of `match` or `maxAge` is a path into the JSON answer: `data[0].object`.
- **Levels and severities** are explained in [Telemetry](../../services/telemetry/README.md).

### The checks nobody writes

- **A route** without an `http` check gets one from its `smoke`, named after the entry. Not a redirect, nor a `POST`,
  since a check only reads.
- **An MCP entry** without an `mcp` check gets one, named `<entry>-mcp`, unless it says `smoke: false`.

A check calls the unit's Service directly and never crosses Traefik. An outage of the entrance therefore turns Traefik
red, and not every unit behind it. The chart opens each checked port to the prober.

A fact is a check or an alert rule, never both. When a rule already names its culprit, such as a certificate or a
crash loop, it stays a rule.

## environments

For an Application, one key per environment, in lowercase letters and digits. Each is a separate release.

| Key | Holds |
| --- | --- |
| `deploy` | required. `push`: every push to main deploys it. `release`: a `v*` tag does |
| `runtime`, `storage`, `connections`, `health` | what differs from the base |

**Maps merge key by key, and a list replaces the whole list.** An environment nobody declared fails the render. A
misspelt workload name does not: it adds a second workload. Compare the rendered names before you ship.

The [policy](../../policy/README.md) holds the closed list of environments an application may deploy to.

## The Record

The chart writes one **Record** per unit: an object in the cluster that says what the unit is, exposes, uses and
checks, with every address worked out. The prober and Studio OS list the Records and read nothing else about a unit.
That is why a unit added today is checked and shown today.

```text
GET /apis/studio.jterrazz.com/v1/records?limit=<n>&continue=<token>
Authorization: Bearer <the pod's mounted ServiceAccount token>
```

This chart alone writes it, and it holds no secret. An application's staging has its own.

### Its shape

`apiVersion: studio.jterrazz.com/v1`, `kind: Record`, and a `spec`. Every field is required unless marked.

| Field | Holds |
| --- | --- |
| `namespace` | the Record's own namespace |
| `kind` | `Host`, `Service` or `Application` |
| `capability` | a Service's, or `application`, or `host` |
| `environment` | the application's, or `prod` |
| `title` | `identity.title`, or the name |
| `description`, `owner`, `repository`, `links` | optional |
| `workloads` | `{ name, image, kind }`, a `Deployment` or a `CronJob` |
| `chart` | optional. An upstream chart's `{ name, version }` |
| `volumes` | the volumes' names |
| `selector`, `volumePaths` | optional. Labels and directories, for [the catalog](#the-catalog) |
| `exposes`, `checks` | below. At most 100 checks, with unique names |
| `consumes` | names |
| `dashboards` | `{ uid, title }`. Empty for staging |

| Field of `exposes` | Holds |
| --- | --- |
| `name`, `kind`, `to` | as in the manifest |
| `address` | `<service>.<namespace>.svc.cluster.local:<port>` |
| `internal` | the URL inside the cluster, for `http` and `mcp` |
| `host`, `url` | the hostname and public address of a route |
| `redirectTo`, `certificate`, `scrape` | for a redirect, a wildcard (which has no address), a metrics path |
| `selector`, `port`, `env` | what a consumer's render needs |

| Field of `checks` | Holds |
| --- | --- |
| `name`, `type`, `level`, `severity`, `for` | always. `type` is `http`, `tcp`, `mcp` or `metric` |
| `connection` | the entry it checks, if any |
| `internal`, or `address` for `tcp` | where to call |
| `host`, `url` | the Host header to send, and the public address |
| `method`, `expect`, `contentType`, `match`, `maxAge` | for `http`. No `method` means `GET` |
| `minTools`, `requiredTools` | for `mcp` |
| `query`, `below`, `above`, `absent` | for `metric` |

### What the API server guarantees

- **The shape**, on every write. A check with a `POST` is refused.
- **The identity.** A Record speaks only for its own namespace, and its checks call only Services of that namespace.
  No unit can make another look healthy.
- **Not the syntax of `match` keys** in a Record written by hand. The chart's schema checks it, and the prober refuses
  a bad one.

**Deleting the resource definition deletes every Record.** Helm keeps it when the release is uninstalled. To recover,
apply the release and its units again.

## Telemetry

A unit ships Grafana's own files, `telemetry/dashboards/<kind>.json` and `telemetry/alerts/<name>.yaml`. The chart
gives them their place. It refuses a file that writes its own, or a rule that repeats the unit's name in its title
([ADR-041](../../../../docs/decisions/041-grafana-folders-mirror-the-tree-and-are-derived.md)).

| Part | Comes from |
| --- | --- |
| Folder | `Services/<capability>/<service>`, `Applications/<app>` or `Host` |
| A dashboard's uid, title and tags | the unit and the file's name |
| A rule group | one per file, with its name: `runtime.yaml` is `runtime` |

A dashboard is a full Grafana document, for questions specific to the unit. Studio OS already links each host to the
shared Ingress dashboard.

Every environment renders these files, so a bad one fails in staging. Only production installs them, so an alert
never exists twice.

## Versions

The main pipeline publishes the chart as `oci://registry.internal.jterrazz.com/charts/manifest`. **A published version
never changes**, so an application gets a change only when it moves its own pin.

**If you change a packaged file**, raise `version:` in `Chart.yaml` and add a line to `../manifest.digests` with the
output of `make chart-digest`. This README, `tests/`, `ci/` and the changelog are not packaged and need neither.

Three guards hold the rule:

1. `make check` fails if the chart does not match its version's line.
2. The publisher refuses a version without a recorded digest, or one the registry holds with other content.
3. An application pins the version and the digest in its `chart.lock`, and its CI refuses any difference.

The digest covers the files and not the archive: the sha256 of each file, sorted by path, then the sha256 of that list.

## Tests

`helm unittest --strict .` runs ten suites, one per promise. The example manifests under `ci/` feed them.
[Test](../../../../docs/guides/test.md) says what each proves, and `make diff` shows what a change does to the
rendered releases.

Next: [add an application](../../../../docs/guides/add-an-application.md), or
[add a tool](../../services/README.md#add-a-service).
