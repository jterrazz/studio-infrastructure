# ADR-035: A unit declares its health, one prober runs it, and Records are only listed

**Status:** Accepted
**Date:** 2026-12-15

## Context

What "healthy" meant lived in three places: Kubernetes probes, the smoke
annotations that the platform's tests read, and alert rules written by hand for
each service. The gaps were real.

- A third-party tool with no metric had no alert at all.
- An MCP server nobody had listed could die unseen.
- OpenPanel's liveness probe restarted the API whenever a datastore blinked.

The founder wanted one mechanism for a service, an application and an MCP server,
and one place that shows the estate.

The first draft published three ConfigMaps per unit (`catalog`, `checks`, `mcp`).
It was rejected for three reasons. Reading them meant listing every ConfigMap of
the cluster, config files included. Nobody judged their shape. And their identity
was a label that any writer in the namespace could set, so one namespace could
shadow another's unit or make it look healthy.

## Decision

Each unit declares what healthy means. The chart publishes that as a **Record**, a
small custom resource, and one prober lists the Records and runs their checks.

| Role | Owner | Never |
| --- | --- | --- |
| Declare what healthy means | the unit, in `health` of its manifest | runs a check or alerts |
| Publish the declaration | `charts/manifest`, one `Record` per unit | holds a list of units |
| Run the checks | `studio-prober`, one application in `studio-prober-prod` | holds a credential of any unit |
| Store and alert | VictoriaMetrics and Grafana, with one generic rule, the prober's | knows a unit by name |
| Show | `studio-os`, and Grafana | stores a state of its own |

### Probes and checks

- **`health.probes` belong to Kubernetes**: restart and readiness. `alive` never
  depends on another service.
- **`health.checks` belong to the prober**: `http`, `tcp`, `mcp` or `metric`, each
  with a `level` (`service` or `detail`), a `severity` (`critical` or `warning`)
  and a `for`.
- **A check can only read.** The schema and the resource definition admit `GET` and
  `HEAD` alone. An `mcp` check lists tools and never calls one.
- **A check dials a Service in its unit's own namespace**, never a pod and never
  through Traefik.
- **A detail check is an endpoint the unit exposes itself**, answering healthy or
  not with its own credentials. Declaring a check consents to be probed on that
  port alone. The prober's egress reaches nothing else.

### Records

- **A Record is the one contract between the chart and its readers**
  (`studio.jterrazz.com/v1`, defined in `charts/cluster`). There is one per unit,
  named after it, in its namespace. The policy `record-identity` binds its fields
  to that namespace for every writer, the platform's deploy included.
- **Records are listed, never got or watched.** The role `record-reader` grants
  `list records` and nothing else. It is bound to the applications that
  `policy/applications.yaml` grants `records`.
- **The prober and studio-os are the only readers.** They read Records and, for
  verdicts, VictoriaMetrics. Both also hold `gateway-mcp`, a one-hour token for the MCP
  gateway ([ADR-038](038-agentgateway-is-the-one-mcp-door-and-a-client-is-a-serviceaccount.md)).

## Consequences

- **Some checks cost nothing to write.** A route gets one from its smoke contract,
  and a `kind: mcp` entry gets an `mcp` check.
- **One Grafana rule serves every check**, because the prober applies `for` itself.
  The rules of the `host` unit alert on what has a named culprit.
- **`context.prober` is gone.** The prober is admitted from its grant.
- **The two readers reach VictoriaMetrics on its `query` port alone.** Its own port
  takes deletions as well as queries, with no key. A vmauth beside the store
  forwards the query API and nothing else.

## An external monitor reads one verdict (amended 2026-12-16)

The machine that runs the alert rules cannot report its own outage. A monitor
outside needs one bit: is the latest completed cycle good?

**The prober does not answer it directly.** A public route would expose a pod that
can list every Record and dial every checked unit. The admission rule that keeps
Record readers on internal hosts stays in force.

**A separate [health service](../../src/kubernetes/services/telemetry/health/README.md)
owns the public route.** It has no grants, no mounted token and no secret.

- Its only destination is the prober, on TCP 8081. The prober admits this unit on
  that port, and keeps 8080 for the metrics store.
- It accepts GET on one exact path, and fixes the upstream method and URI. It
  discards the request's body and headers, except the client address the edge
  gives, used for throttling.
- It never caches a successful verdict. A timeout or a missing upstream is a
  failure.

The prober alone decides whether a critical service has failed or the cycle is
stale. The external monitor checks this URL independently, so the prober never
consumes its own verdict. The cost is one small proxy, and a chart release to put
its identity in the consumers' catalog.

## Service verdicts and diagnostic details (amended 2026-12-16)

A service check can notify. A detail check keeps its severity and history for
diagnosis.

- **Three things make the external verdict fail**: a critical service failure,
  stale discovery, and the loss of a known critical service.
- **Internal tools and staging warn.** The production pipeline can be critical
  before a missed publication is visible.
- **The prober remembers critical identities only while it runs.** Verify coverage
  after a restart and after changing a Record.

[Alerting](../../src/kubernetes/services/telemetry/README.md#alerts) also covers independent rules, external
monitors and the limits of a heartbeat.

## Revisions

Revised 2026-12-21, to mention the `gateway-mcp` grant.

Revised 2026-12-16: the prober runs in `studio-prober-prod`, studio-os is the second reader, the grants' source is `policy/applications.yaml`, and the readers query VictoriaMetrics through its read-only port.

The owner accepted it on 2026-12-15 ("accept them all").
