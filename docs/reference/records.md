# Records

The one contract between `charts/manifest` and the estate's readers: what each
unit publishes about itself, and how it may be read. Why a custom resource and
why only listed is [ADR-035](../decisions/035-a-unit-declares-its-health-one-prober-runs-it-and-records-are-only-listed.md).
The CRD is `src/kubernetes/charts/cluster/templates/crds/record.yaml`.

## Who writes, who reads

- **Written** by `charts/manifest` alone: one `Record` per unit, named after
  the unit, in the unit's namespace (a staging release writes its own, in its
  own namespace). Nothing else writes one, and the policy `record-identity`
  judges every write, the platform's deploy included.
- **Read** by `studio-prober` and `studio-os` alone, granted by name in
  `charts/manifest/files/generated/grants.yaml` (`consumes: [records]`). Their
  ServiceAccount is bound to the ClusterRole `record-reader`, which grants one
  verb: `list` on `records`. No `get`, no `watch`.

```text
GET /apis/studio.jterrazz.com/v1/records?limit=<n>&continue=<token>
Authorization: Bearer <the pod's mounted ServiceAccount token>
```

A Record's identity is `(metadata.namespace, metadata.name)`: the same unit
name in two namespaces is two units (an application's staging and prod).

## The shape

`apiVersion: studio.jterrazz.com/v1`, `kind: Record`, and a `spec`:

| Field         | Holds                                                                                     |
| ------------- | ----------------------------------------------------------------------------------------- |
| `namespace`   | required; equal to `metadata.namespace`                                                    |
| `kind`        | required; `Host`, `Service` or `Application`                                                       |
| `capability`  | required; a Service's capability, `application` for an Application                        |
| `environment` | required; the application environment, or `prod` for the Host and Services                   |
| `title`       | required                                                                                  |
| `description`, `owner`, `repository`, `links` | optional; `links` is `[{ name, url }]`                     |
| `workloads`   | required; `[{ name, image, kind }]`, `kind` `Deployment` or `CronJob`                      |
| `chart`       | optional; an upstream chart's `{ name, version }`                                          |
| `volumes`     | required; the volume names                                                                 |
| `exposes`     | required; each entry below                                                                 |
| `consumes`    | required; the names consumed                                                               |
| `dashboards`  | required; `[{ uid, title }]` the primary release provisions, `[]` on a staging Record      |
| `checks`      | required; at most 100, names unique; each check below. `[]` is a unit that is not checked |

An `exposes` entry: `name`, `kind` (`http`, `tcp`, `mcp`), `to`, and what
applies of `address` (`<svc>.<ns>.svc.cluster.local:<port>`), `internal`
(`http://<svc>.<ns>.svc.cluster.local:<port><path>`, for `http` and `mcp`),
`host` and `url` (a routed entry), `redirectTo`, `certificate` (a wildcard
entry, with no address) and `scrape`.

A check, resolved by the chart so the reader dials without resolving anything:

| Field                             | Holds                                                             |
| --------------------------------- | ----------------------------------------------------------------- |
| `name`, `type`, `level`, `severity`, `for` | `type` is `http`, `tcp`, `mcp` or `metric`               |
| `connection`                      | the `exposes` entry it checks, when it checks one                 |
| `internal`                        | `http`, `mcp`: the URL to dial, on a Service of the Record's namespace |
| `address`                         | `tcp`: `<svc>.<ns>.svc.cluster.local:<port>`                      |
| `host`, `url`                     | a routed target: the Host header to send, the public address      |
| `method`, `expect`, `contentType`, `match`, `maxAge` | `http`; `method` is `GET` or `HEAD`, absent meaning `GET` |
| `minTools`                        | `mcp`                                                             |
| `query`, `below`, `above`, `absent` | `metric`; `query` at most 4096 characters                       |

## What the API server guarantees

- The schema above, on every write (a `POST` check is refused).
- Through `record-identity`: `spec.namespace` is the namespace; in an app
  namespace the name is the app, `kind: Application`, `capability:
  application`, the environment the namespace's; in `services-<capability>`,
  `kind: Service` of that capability; every check's target is a Service of the
  Record's own namespace.
- Not guaranteed: the syntax of `match` keys in a Record written by hand
  (the CRD cannot type them; the chart's schema does, and the prober refuses a
  bad one).

The CRD is a template of the `cluster` release, not a `crds/` file:
uninstalling that release deletes every Record. They are derived, and come back
with each unit's next deploy.
