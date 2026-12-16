# Health

How the estate knows it works. Each unit says what healthy means, the chart
publishes that as a Record, one prober runs every check, Grafana alerts on the
result, Studio OS shows it, and one public address answers a single bit to the
outside world.

> **For:** someone who wants to understand why a unit is shown red, or who is
> about to declare a check. **Before:** [Architecture](architecture.md),
> [Units](units.md), [Connections](connections.md). **Next:**
> [Alerting](alerting.md), [Add a check](../guides/add-a-check.md),
> [Records](../reference/records.md).

## Why it exists

Before 2026-12-15, "healthy" lived in three places: the kubelet's probes, the
smoke annotations the platform contract reads, and alert rules written by hand
per service. A third-party tool with no metric had no alert at all. An MCP
server nobody listed could die unseen. OpenPanel's liveness probe restarted
its API whenever a datastore blinked, hiding an outage behind a crash loop.

The founder asked for one mechanism that serves a service, an application and
an MCP server alike, and one place that shows the estate
([ADR-035](../decisions/035-a-unit-declares-its-health-one-prober-runs-it-and-records-are-only-listed.md)).
The answer cuts the work into roles, each with one owner, so that nothing in
the path holds a list of units.

## How it works

### Two readers, two questions

`health` in a manifest has two parts, read by two different things.

| Part | Reader | Question | Judges |
| --- | --- | --- | --- |
| `probes` | the kubelet | restart this container (`alive`)? send it traffic (`ready`)? | the process, from inside its pod |
| `checks` | studio-prober | should someone be told? | the unit, from outside its pod, through its Service |

`alive` judges the process and nothing it depends on. A liveness probe that
fails on a database restarts a healthy process and turns one outage into two.

A check is one of four types.

| Type | Proves |
| --- | --- |
| `http` | a status, a content type, JSON fields (`match`), the age of a timestamp (`maxAge`) |
| `tcp` | a listener accepts a connection |
| `mcp` | the server connects and lists at least `minTools` tools; never a tool call |
| `metric` | a query against VictoriaMetrics stays `below` or `above` a line |

Each check carries a `level`, a `severity` and a `for`.

- **`level: service`** means the unit is down without it. Only these notify.
- **`level: detail`** explains why. It is shown in Studio OS and never sent.
- **`severity`** selects the channel of a service check
  ([Alerting](alerting.md#severity-and-routing)).
- **`for`** is how long it must fail before it counts, five minutes by
  default.

### The path of a check

```mermaid
flowchart LR
  M["manifest.yaml<br/>health.checks"] -->|"charts/manifest"| R["Record<br/>one per unit"]
  R -->|"list records"| P["studio-prober"]
  P -->|"dials each Service, every 60 s"| U["the unit"]
  P -->|"/metrics"| V[("VictoriaMetrics")]

  V --> G["Grafana<br/>one generic rule"]
  G --> A["studio-alerts"] --> S["Slack"]
  V --> O["Studio OS"]
  R -->|"list records"| O
  P -->|":8081"| H["health"] --> X["external monitor"]
```

The prober needs no list of units. The chart turns each declaration into a
Record. The prober lists Records and runs what they say. The one Grafana rule,
shipped by the prober over its own metric, fires once per failing service
check, by its labels. A unit added yesterday is checked today.

Some checks are written by nobody.

- **A route gets an `http` check** from its smoke contract: same path past
  the prefix Traefik strips, same expected codes, at `service` level and
  `warning` severity. A redirect, a route that opts out (`smoke: false`) and
  one whose contract is a POST get none. A route keeping all or part of
  a non-root prefix must opt in explicitly.
- **A `kind: mcp` entry gets an `mcp` check**, unless `smoke: false` opts it out.
- **An explicit check on the same connection wins**, so a unit never carries
  both.

A fact that already has a rule naming its culprit (a certificate, a scrape
target, a crash loop) stays a rule of `host/`. It is never also a check.

### The Record

A [Record](../reference/records.md) is a custom resource: one per unit, named
after the unit, in the unit's namespace. It holds what the unit is, what it
exposes and consumes, its dashboards, and its checks already resolved to the
address to dial. The reader resolves nothing.

Two applications may read Records, granted by name in
`src/kubernetes/policy/applications.yaml`: the prober and Studio OS. Their
right is one verb, `list`. They never get one Record, never watch, and read
nothing else of the cluster.

### The prober

`studio-prober` is an application of its own repository. Every 60 seconds it
lists the Records, runs each check and exposes the results.

| Series | Says |
| --- | --- |
| `studio_check_success` | what is true now: 1 passed, 0 failed |
| `studio_check_firing` | what is worth telling someone: 1 once the check failed for its whole `for` |
| `studio_check_failure{reason}` | why, from a closed list of reasons, never text read from an answer |
| `studio_prober_last_cycle_timestamp_seconds` | the prober's own pulse |

Success and firing are two series because `for` belongs to the check, not to
the rule: one rule serves every check only if the waiting is done before it.

### The public verdict

The machine that runs the rules cannot report its own outage, so an external
monitor needs one bit from the latest cycle, at
`https://health.jterrazz.com/healthz`.

| Answer | Means |
| --- | --- |
| `200`, `"status":"ok"` | the last cycle is fresh and no critical service check is firing |
| `503`, `"status":"failing"` | a critical service check has failed for its whole `for` |
| `503`, `"status":"stale"` | no cycle ended within three minutes, discovery is stale, or a known critical check went missing |
| `503`, `"checked_at":null` | the relay could not reach the prober |
| nothing, or an edge error | the Mac, the VM, the tunnel or the relay is down: the most important alert of all |

The body carries `status` and `checked_at` only: no unit, no check, no
reason. Every other path of the host answers 404.

The prober does not hold this route. A public route on the prober would
expose a pod that can list every Record and dial every checked unit, and
admission keeps every Record reader on internal hosts. A separate Service,
[health](../../src/kubernetes/services/telemetry/health/README.md), owns the
tunnel route: an nginx with no grant, no token and no secret, whose only
destination is the prober's verdict port. It forwards a GET on one exact
path, drops the request's headers and body, caches nothing and fails closed.

The verdict is never probed by the prober itself (`smoke: false`): a check of
the verdict would feed the previous cycle into the next.

### Boundaries by construction

| Role | Owner | Never |
| --- | --- | --- |
| say what healthy means | the unit | checks another unit |
| publish it | the chart, as a Record | is overridden by another namespace's writer |
| run it | studio-prober | holds a credential, writes, reaches an undeclared port |
| store and alert | VictoriaMetrics, Grafana, studio-alerts | know a unit by name |
| show | Studio OS, Grafana | store a state of their own |
| answer the outside | health | decide the verdict |

These hold by construction, not by convention.

- **A check never writes.** `method` is `GET` or `HEAD`, in the manifest
  schema and in the Record's CRD; the API server refuses a Record with a POST.
- **A check dials its own unit.** Its target is a Service of the Record's
  namespace, which the admission policy `record-identity` enforces for every
  writer, the platform's deploy included. No namespace can aim the prober
  elsewhere, or make another unit look healthy.
- **A detail check is the unit's own endpoint.** It does its work with its
  own credentials and answers healthy or not, nothing sensitive. The prober
  reaches it by a NetworkPolicy derived from the declaration: declaring a
  check consents to being probed on that port alone.
- **The prober has nothing to steal.** No Secret, no token but the one that
  lists Records, and an egress that reaches the ports checks name, the API
  server and VictoriaMetrics.

## What was rejected

- **Three ConfigMaps per unit** (the first draft: catalog, checks, mcp).
  Reading them meant `list configmaps` on the whole cluster, config files
  included; nobody judged their shape; and their identity was a label any
  writer of the namespace could set, so one namespace could shadow another's
  unit. A typed Record with an admission policy replaced them.
- **Alert rules written per service.** A tool with no metric got none, and
  every rule named a unit. One generic rule over the prober's metric needs no
  list.
- **A public route on the prober.** See above: the relay costs one small
  proxy and keeps the prober private.
- **`status.jterrazz.com` for the verdict.** That name already belongs to the
  Better Stack status page, and external-dns never replaces a record it does
  not own. The verdict is on `health.jterrazz.com`, and the status page can
  display the monitor that reads it.
- **Watching or getting Records one by one.** `list` alone keeps the two
  readers' right as small as their need.
- **A liveness probe that checks a dependency.** OpenPanel's did, and
  restarted a healthy API on every datastore blink.

## What can go wrong

- **The prober restarts.** It learns which critical checks exist as it runs.
  After a restart that memory is empty and confirmation starts again, so
  the verdict no longer notices a critical check that vanished before the
  restart. Verify coverage after each release and after changing a Record.
- **The prober is silent or blind.** Its own rules say so
  (`studio-prober-silent`, `studio-prober-blind`), but from the same machine:
  the public verdict turning stale is the outside witness.
- **A check passes on the wrong thing.** A check proves what it reads. The
  model gateway's lists models, not that the subscription answers: a
  completion would spend it on every probe. Its log rules carry that proof.
- **A check goes through no route.** The prober dials the Service, so a
  broken certificate, DNS record or tunnel is invisible to it. Those belong
  to the external monitor and the platform contract.
- **A query fails while ingestion works.** The prober and Studio OS
  reach VictoriaMetrics through vmauth on port 8427. Check that read path
  independently of Grafana's connection to port 8428 ([Security](security.md)).
- **The Record CRD belongs to the `cluster` release.** Uninstalling that
  release deletes every Record; each comes back with its unit's next deploy.

## Where it lives

| What | Where |
| --- | --- |
| The declaration | `health` of each `manifest.yaml`; keys in [the manifest reference](../reference/manifest.md#health) |
| The rendering | `src/kubernetes/charts/manifest/templates/_health.tpl`, `records.yaml` |
| The Record's shape and its policy | `src/kubernetes/charts/cluster/templates/crds/record.yaml`, `admission/record-identity.yaml` |
| The readers' grants | `src/kubernetes/policy/applications.yaml` |
| The prober and its generic rule | studio-prober's repository |
| The public relay | `src/kubernetes/services/telemetry/health/` |
| The proof | the chart's `records_test.yaml` and `verdict_test.yaml`, `specs/specs/health/` on the live cluster |
