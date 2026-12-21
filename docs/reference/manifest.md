# The manifest

Every key a `manifest.yaml` may hold. For someone writing or reviewing a unit: a
Service in `src/kubernetes/services/<capability>/<service>/`, the Host in
`src/kubernetes/host/`, or an Application in its own repository's
`.infrastructure/`. What a unit is and why it is one file is
[Units](../concepts/units.md) and
[ADR-033](../decisions/033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md);
what the chart renders from each key is [the chart's
README](../../src/kubernetes/charts/manifest/README.md).

Source: `src/kubernetes/charts/manifest/values.schema.json`, `apiVersion:
studio.jterrazz.com/v2`. The schema is strict at every level: a key it does
not list fails the render. See [Every key](#every-key) for the full view.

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

## identity

| Key | Holds |
| --- | --- |
| `name` | required. The one name: release, image, volume prefix, secrets folder leaf. Kebab-case |
| `title` | what people call it, shown by Studio OS and Grafana |
| `description` | one sentence |
| `owner` | who answers for it; `studio` by default |
| `links` | a list of `{ name, url }`, each `url` starting with `http://` or `https://` |

## runtime

One key per workload (a kebab-case name, its Deployment's), or `chart`, or
`bundled`.

| Workload key | Holds |
| --- | --- |
| `image` | required for a Service. An Application workload with no image takes `context.image` |
| `port` | the container port, and the Service's. Absent: no Service and no default probe |
| `replicas` | an integer, 0 or more |
| `command`, `args` | argv lists |
| `migrate` | the startup task's argv, run without a shell as the pod's init container ([ADR-030](../decisions/030-an-image-runs-the-app-and-the-chart-runs-its-startup-task.md)) |
| `schedule` | a cron expression: the workload is a CronJob, with no Service and no probe |
| `strategy` | `Recreate` or `RollingUpdate`. Unset, it is derived: `Recreate` when a volume is mounted |
| `resources` | `cpu`, `memory`, `memoryLimit`. The limit is twice the request unless written; there is no CPU limit |
| `env` | `KEY: value`, a string, a number or a boolean |
| `secrets` | keys of the unit's own Infisical folder, as env ([Secrets](secrets.md)) |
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

## storage

One key per volume (kebab-case). Verify the path against the data on
disk. `Directory` refuses a missing directory but accepts an empty one.

| Key | Holds |
| --- | --- |
| `size` | required. `<n>Mi`, `<n>Gi` or `<n>Ti` |
| `path` | required. The directory of the node the data is in. A Service writes it in full; an Application writes a path under its own directory, and `.` means a directory named after the volume |
| `backup` | `none` excludes the volume from nightly export. Staging is skipped even without it |

For an Application the root is
`/srv/studio/volumes/applications/<app>/<environment>`. The chart checks
for overlapping paths in the unit and against other catalogued Services.
`make check-names` checks the Service layout, including the node-local
Grafana exception ([Data](../concepts/data.md)).

## connections

`exposes` is a list of what the unit offers:

| `exposes` key | Holds |
| --- | --- |
| `name` | required |
| `kind` | required: `http`, `mcp` or `tcp` |
| `to` | required, one or more: `internet`, `tailnet`, `applications`, `apiserver`, a unit, a capability |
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

`clients`, a Service's alone, lists its callers from outside the cluster: one
ServiceAccount each, in the unit's namespace, mounted by no pod and bound to no
right. The unit itself judges a token minted for it. The MCP gateway's two
clients are the one use
([ADR-038](../decisions/038-agentgateway-is-the-one-mcp-door-and-a-client-is-a-serviceaccount.md)).

What each word of `to` and `consumes` means, and why a flow needs both
manifests, is [Connections](../concepts/connections.md).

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
[Health](../concepts/health.md) and [Alerting](../concepts/alerting.md).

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
([Policy](policy.md)).

## Every key

Run `make -s generate VIEW=manifest`. It reads the schema and shows each key
with its constraints and defaults. A `<workload>`, `<volume>` or
`<environment>` stands for a name the manifest chooses, `[]` for the items of a
list.
