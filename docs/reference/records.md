# Records

The Record is what a unit publishes about itself: what it is, what it runs,
what it exposes and consumes, and its checks, already resolved. For someone
writing a reader of the estate, or debugging why the prober or Studio OS sees
a unit the way it does. Why a custom resource, and why it is only listed, is
[Health](../concepts/health.md) and
[ADR-035](../decisions/035-a-unit-declares-its-health-one-prober-runs-it-and-records-are-only-listed.md).

Source: the resource definition
`src/kubernetes/charts/cluster/templates/crds/record.yaml`, the template
`src/kubernetes/charts/manifest/templates/records.yaml` and the admission
policy `record-identity`.

## Who writes, who reads

```mermaid
flowchart LR
  M["manifest.yaml"] -->|charts/manifest| R["Record<br/>one per unit, in its namespace"]
  R -->|list| P["studio-prober<br/>runs the checks"]
  R -->|list| O["studio-os<br/>shows the estate"]
  M -->|make generate| C["catalog.yaml<br/>the same shape, frozen in the chart"]

  C -->|resolves consumes| X["every render"]
```

- **Written** by `charts/manifest` alone: one Record per unit, named after
  the unit, in the unit's namespace. A staging release writes its own, in its
  own namespace. The policy `record-identity` judges every write, the
  platform's deploy included.
- **Read** by `studio-prober` and `studio-os` alone, each granted `records`
  in [the policy](policy.md). Their ServiceAccount is bound to the
  ClusterRole `record-reader`, which grants one verb: `list` on `records`.
  No `get`, no `watch`. A Record holds no secret.
- **Frozen** as the catalog: `make generate` renders the Record of every
  Service into `charts/manifest/files/generated/catalog.yaml`, which the
  chart resolves `consumes` and `to` against without a cluster
  ([Connections](../concepts/connections.md)).

```text
GET /apis/studio.jterrazz.com/v1/records?limit=<n>&continue=<token>
Authorization: Bearer <the pod's mounted ServiceAccount token>
```

A Record's identity is its namespace and its name: the same unit name in two
namespaces is two units, an application's staging and prod.

## The shape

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
Every one of the platform's is listed in
[Alerts](alerts.md).

## What the API server guarantees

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

## What can go wrong

- **Uninstalling the `cluster` release deletes every Record.** The resource
  definition is a template of that release, not a `crds/` file. Records are
  derived, and each comes back with its unit's next deploy. Moving the
  definition is open work (`TODO.md`).
- **A change to what a Service exposes reaches an application late.** The
  live Record changes at the next deploy; the catalog an application renders
  against changes only at the chart version it pins.
- **A stale reader sees a stale estate.** Records are listed, never watched:
  the prober's view is as old as its last cycle.
