# ADR-035: A unit declares its health, one prober runs it, and Records are only listed

**Status:** Accepted
**Date:** 2026-12-15

The owner accepted it on 2026-12-15 ("accept them all").

## Context

What "healthy" meant lived in three places: the kubelet's probes, the smoke
annotations the platform contract reads, and alert rules written by hand per
service. A third-party tool with no metric had no alert at all; an MCP server
nobody listed could die unseen; OpenPanel's liveness probe restarted the API
whenever a datastore blinked. The founder wants one mechanism for a service,
an application and an MCP server, and one place that shows the estate.

The first draft published three ConfigMaps per unit (`catalog`, `checks`,
`mcp`). Reading them meant `list configmaps` on the whole cluster, config
files included; nobody judged their shape; and their identity was a label any
writer in the namespace could set, so one namespace could shadow another's
unit or make it look healthy.

## Decision

| Role                         | Owner                                                     | Never                               |
| ---------------------------- | --------------------------------------------------------- | ----------------------------------- |
| Declare what healthy means   | the unit, in `health` of its manifest                     | run a check or alert                |
| Publish the declaration      | `charts/manifest`, one `Record` per unit                  | hold a list of units                |
| Run the checks               | `studio-prober`, one Application in `studio-prober`       | hold a credential of any unit       |
| Store and alert              | VictoriaMetrics and Grafana; one generic rule, the prober's | know a unit by name               |
| Show                         | `studio-portal`, and Grafana                              | store a state of its own            |

- **`health.probes`** are the kubelet's (restart and readiness); `alive` never
  depends on another service. **`health.checks`** are the prober's (alerting):
  `http`, `tcp`, `mcp` or `metric`, each with `level` (`service` or `detail`),
  `severity` (`critical` or `warning`) and `for`.
- **A check is read-only by construction**: `GET` or `HEAD`, in the schema and
  in the CRD; an `mcp` check lists tools and never calls one. A check dials a
  Service of its unit's own namespace, never a pod and never through Traefik.
- **A detail check is an endpoint the unit exposes itself**, answering healthy
  or not with its own credentials. Declaring a check consents to be probed on
  that port alone; the prober's egress reaches nothing else.
- **A Record** (`studio.jterrazz.com/v1`, a CRD of `charts/cluster`) is the
  one contract between the chart and its readers. One per unit, named after
  the unit, in the unit's namespace. The policy `record-identity` binds its
  fields to that namespace for every writer, the platform's deploy included.
- **Records are listed, never got or watched**: the ClusterRole
  `record-reader` grants `list records` and nothing else, bound to the
  ServiceAccounts of the Applications `files/grants.yaml` names. The prober
  and the portal are the only readers, and read nothing but Records (and,
  for verdicts, VictoriaMetrics).

## Consequences

- A route gets a check from its smoke contract and a `kind: mcp` entry an
  `mcp` check, with nothing written.
- The prober applies `for` itself, so one Grafana rule serves every check.
- `context.prober` is gone; the prober is admitted from its grant.
- VictoriaMetrics' port takes deletions as well as queries, with no key: the
  readers it admits for verdicts could write. A read-only door (vmauth) is
  open work.
- On 2026-12-15 neither reader reads Records yet: both list ConfigMaps, and
  each must change before it deploys. Until the prober runs, the rules of
  `telemetry/platform` are what alerts.
