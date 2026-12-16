# The manifest

Every key a `manifest.yaml` may hold, read off the chart's schema
(`src/kubernetes/charts/manifest/values.schema.json`, `apiVersion:
studio.jterrazz.com/v2`). The schema is strict: a key not listed here fails the
render, at every level. What the chart renders from each key is
[the chart's README](../../src/kubernetes/charts/manifest/README.md); why one
file is [ADR-033](../decisions/033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md).

## The file

```yaml
apiVersion: studio.jterrazz.com/v2   # required, this exact value
kind: Service                        # required: Service | Application
identity: {}                         # required: who the unit is
runtime: {}                          # what runs
storage: {}                          # what it keeps
connections: {}                      # who reaches it, what it reaches
health: {}                           # how it is judged
environments: {}                     # an Application's: what differs per environment
scope: shared                        # an Application's: one release for every environment
deploy: push                         # a shared Application's: push | release
```

| Rule                 | A Service                                   | An Application                                      |
| -------------------- | ------------------------------------------- | --------------------------------------------------- |
| `environments`       | none                                         | at least one, unless `scope: shared`                |
| `scope`, `deploy`    | none                                         | `scope: shared` requires a root `deploy`, and no `environments` |
| `runtime.chart`, `runtime.bundled` | allowed                        | refused                                             |
| `storage.<v>.path`   | absolute, under `/var/lib/`                  | relative to `/srv/studio/volumes/<instance>`; `.` is that directory |
| `consumes` an address, `apiserver`, `anywhere` | allowed            | refused                                             |

`context` and `defaults` are in the schema but never in a manifest: the
deployer writes `context`, the chart's `values.yaml` holds `defaults`.

## identity

| Key           | Holds                                                                              |
| ------------- | ---------------------------------------------------------------------------------- |
| `name`        | required; the one name: release, image, volume prefix, secrets folder leaf; kebab-case, 40 characters at most; a Service's equals its folder |
| `title`       | what people call it                                                                |
| `description` | one sentence                                                                       |
| `owner`       | who answers for it                                                                 |
| `links`       | `[{ name, url }]`, `url` starting with `http://` or `https://`                     |

## runtime

One key per workload (a kebab-case name, its Deployment's), or `chart`, or
`bundled`.

| Workload key     | Holds                                                                                          |
| ---------------- | ---------------------------------------------------------------------------------------------- |
| `image`          | required for a Service; an Application's workload named like the app takes its CI's image     |
| `port`           | the container port, and the Service's; absent, no Service and no default probe                 |
| `replicas`       | an integer, 0 or more; 1 by default                                                            |
| `command`, `args`| argv lists                                                                                     |
| `migrate`        | the startup task's argv, run without a shell as the pod's init container ([ADR-030](../decisions/030-an-image-runs-the-app-and-the-chart-runs-its-startup-task.md)) |
| `schedule`       | a cron expression: the workload is a CronJob, with no Service and no probe                     |
| `strategy`       | `Recreate` or `RollingUpdate`; derived when unset                                              |
| `resources`      | `cpu`, `memory`, `memoryLimit` (strings)                                                       |
| `env`            | `KEY: value`, a string, number or boolean                                                      |
| `secrets`        | keys of the unit's own Infisical folder, as env                                               |
| `secretFiles`    | container path → a key of the unit's folder, or `<secret>/<key>` of a Secret the deploy writes |
| `mounts`         | a volume of `storage` → container path                                                         |
| `files`          | container path → a file of the unit's folder, mounted read-only                                |
| `hostAliases`    | address → names written to the pod's `/etc/hosts`; for a server that answers only to a name it resolves itself, never to reach another unit |
| `securityContext`| the container's, beside the chart's; privilege escalation and added capabilities (but `NET_BIND_SERVICE`) are refused |
| `runAsRoot`      | `true` drops the chart's uid 1000; written with a reason                                       |

| `chart` key       | Holds                                                                    |
| ----------------- | ------------------------------------------------------------------------ |
| `repository`      | required; the Helm repository, `https://` or `oci://`                    |
| `name`, `version` | required; the chart and its pin                                          |
| `values`          | the values file, under `upstream/`                                       |
| `selector`        | the upstream pods' labels, when they lack `app.kubernetes.io/instance=<unit>` |
| `crds`            | `true`: it installs CRDs other units render, so it goes first            |
| `secrets`         | keys synced into `<unit>-secrets`, which the upstream values read by name |
| `secretTemplates` | key of `<unit>-secrets` → a file the Infisical operator renders          |

| `bundled` key | Holds                                                       |
| ------------- | ----------------------------------------------------------- |
| `namespace`   | required; where k3s runs it                                 |
| `selector`    | required; its pods' labels                                  |
| `config`      | the HelmChartConfig the cluster role applies                |

## storage

One key per volume (kebab-case). **The only section where a mistake loses
data.**

| Key      | Holds                                                                                             |
| -------- | ------------------------------------------------------------------------------------------------- |
| `size`   | `<n>Mi`, `<n>Gi` or `<n>Ti`                                                                       |
| `path`   | the directory the data is in, always written (the chart fails without it, though the schema does not require it) |
| `backup` | `none`: the nightly export leaves it out (rebuilt, or exported by its owner)                      |

## connections

| `exposes` key  | Holds                                                                                        |
| -------------- | -------------------------------------------------------------------------------------------- |
| `name`         | required                                                                                     |
| `kind`         | required: `http`, `mcp`, `tcp`                                                               |
| `to`           | required, one or more: `internet`, `tailnet`, `applications`, `apiserver`, a unit, a capability |
| `workload`     | the workload behind it, optional when the unit has one; an upstream chart's Service name     |
| `port`         | the pod port; the workload's by default                                                      |
| `host`         | `http`, `mcp`: the hostname Traefik routes; `*.zone` issues that zone's wildcard certificate |
| `path`         | the route's prefix, or the MCP endpoint                                                      |
| `except`       | prefixes of the host this route does not serve                                               |
| `stripPrefix`  | `true`, or the prefix to strip                                                               |
| `redirectTo`   | a redirect's target                                                                          |
| `preservePath` | a redirect keeps the path                                                                    |
| `smoke`        | `false`, or `{ path, expect, method }`: what the outside probe expects (`method` `GET`, `POST`, `HEAD`; `expect` statuses below 500); on `kind: mcp`, `false` drops the derived `mcp` check, for a server that answers no one without a credential |
| `capability`   | `{ env: {} }`: the entry's name becomes a capability, and its consumers get that env          |
| `scrape`       | the path VictoriaMetrics scrapes on this entry's port; `to` names `victoria-metrics`         |

`clients` (a Service's alone) lists its callers from outside the cluster: one
ServiceAccount each, in the unit's namespace, mounted by no pod and bound to no
right; a token minted for it (`kubectl create token`) is judged by the unit
itself. The MCP gateway's two clients are the one use
([ADR-038](../decisions/038-agentgateway-is-the-one-mcp-door-and-a-client-is-a-serviceaccount.md)).

`consumes` is a list. An item is a name (`internet`, `apiserver`, `anywhere`,
`records`, `checked-units`, a capability, a unit), or an object with exactly
one of `name` and `application`, and optionally `workloads` (which of the
unit's workloads dial it), `address` (one IPv4 outside the cluster, with
`ports`, for a Service). What each name means is
[Connections](../concepts/connections.md#the-words).

## health

`probes.<workload>`: `ready` (a path), `alive` (a path), `exec` (an argv).
`ready` serves all three probes when `alive` is absent.

`checks`: a list, each with a `name` (unique in the unit), optional `level`
(`service` by default, or `detail`), `severity` (`warning` by default, or
`critical`) and `for` (`<n>s|m|h|d`, 5m by default), and exactly one of:

| Kind     | Keys                                                                                                   |
| -------- | ------------------------------------------------------------------------------------------------------ |
| `http`   | a target; `path`; `method` (`GET`, `HEAD`); `expect` (`"200,307"`, 200 by default); `contentType` (a prefix); `match` (field → value); `maxAge` (field → `<n>s|m|h|d`) |
| `tcp`    | a target                                                                                               |
| `mcp`    | `connection` (required, a `kind: mcp` entry); `minTools`                                               |
| `metric` | `query` (required); `below` or `above`; `absent` (`fail` by default, or `ok`)                           |

A target is `connection` (an `exposes` entry of the unit) or `workload` and/or
`port` (a listener `exposes` does not name), never both. A `match` or `maxAge`
field is a dotted path with bracketed list indexes, `data[0].object`.

## environments

An Application's, one key per environment (lowercase letters and digits),
each with a required `deploy` (`push` or `release`) and any of `runtime`,
`storage`, `connections`, `health`, merged into the base: a map merges key by
key, a list replaces. An environment that names a workload the base does not
declare fails the render. The environments an application may deploy to are a
closed list in the ownership policy: `prod` and `staging`.
