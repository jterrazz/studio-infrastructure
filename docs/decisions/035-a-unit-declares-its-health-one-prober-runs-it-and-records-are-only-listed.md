# ADR-035: A unit declares its health, one prober runs it, and Records are only listed

**Status:** Accepted
**Date:** 2026-12-15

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
| Run the checks               | `studio-prober`, one Application in `studio-prober-prod`  | hold a credential of any unit       |
| Store and alert              | VictoriaMetrics and Grafana; one generic rule, the prober's | know a unit by name               |
| Show                         | `studio-os`, and Grafana                                  | store a state of its own            |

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
  ServiceAccounts of the Applications `policy/applications.yaml` grants
  `records` (projected into `files/generated/grants.yaml`). The prober and
  studio-os are the only readers, and read nothing but Records (and, for
  verdicts, VictoriaMetrics).

## Consequences

- A route gets a check from its smoke contract and a `kind: mcp` entry an
  `mcp` check, with nothing written.
- The prober applies `for` itself, so one Grafana rule serves every check.
- `context.prober` is gone; the prober is admitted from its grant.
- VictoriaMetrics' own port takes deletions as well as queries, with no key,
  so the two readers are admitted on its `query` port alone: a vmauth beside
  the store forwards the query API and nothing else.
- Both readers list Records. The rules of the `host` unit
  alert on what has a named culprit; the prober's one rule on every declared
  check.

## An external monitor reads one verdict (amended 2026-12-16)

The machine that runs the alert rules cannot report its own outage. An
external monitor needs one bit of information from the latest completed
cycle. Giving the prober a public route would expose a pod that can list
every Record and dial every checked unit. The admission rule limiting every
Record reader to internal hosts remains in force.

A separate [health Service](../../src/kubernetes/services/telemetry/health/README.md)
owns the tunnel route. It has no grants, mounted token or secrets. Its only
application destination is the prober on TCP 8081. The prober admits this
unit on that port and keeps 8080 for the metrics store. The relay accepts
GET on one exact path, fixes the upstream method and URI and discards the
request body and headers except the edge client address used for throttling.

The prober alone decides whether a critical service has failed or the cycle
is stale. The relay never caches a successful verdict. A timeout or missing
upstream fails closed. The external monitor checks this URL independently
so the prober never consumes its own verdict. The cost is one small proxy
and a chart release to put its identity in the consumers' catalog.

## Service verdicts and diagnostic details (amended 2026-12-16)

A service check can notify. A detail check keeps its severity and history
for diagnosis. A critical service failure, stale discovery or loss of a
known critical service makes the external verdict fail. Internal tools and
staging warn. The production pipeline can be critical before a missed
publication is visible. The prober remembers critical identities only
while it runs. Verify coverage on restart and after changing a Record.

The [alerting policy](../concepts/alerting.md) also covers independent rules,
external monitors and the limits of a heartbeat.

## Revisions

Revised 2026-12-16: the prober runs in `studio-prober-prod`, studio-os is the second reader, the grants' source is `policy/applications.yaml`, and the readers query VictoriaMetrics through its read-only port.

The owner accepted it on 2026-12-15 ("accept them all").
