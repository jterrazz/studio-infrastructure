# Health

Each unit says what healthy means. One prober checks it from outside every
minute, and one public address tells the internet whether all is well.

> **Observe** · [Telemetry](telemetry.md) · **Health** ·
> [Alerting](alerting.md)

## Why one mechanism

"Healthy" used to be written in three places: Kubernetes probes, tests after a
deploy, and hand-written alert rules. A tool without metrics had no alert. A
tool server nobody had listed could die unseen
([ADR-035](../decisions/035-a-unit-declares-its-health-one-prober-runs-it-and-records-are-only-listed.md)).

Now the unit declares, and nothing on the path holds a list of units.

```mermaid
flowchart LR
  M["manifest.yaml<br/>health.checks"] --> R["Record"]
  R --> P["studio-prober<br/>every 60 s"]
  P -- "calls" --> U["The unit"]
  P --> V[("Metrics")]

  V --> G["Grafana<br/>one rule for every check"] --> S["Slack"]
  V --> O["Studio OS"]
  P --> H["health.jterrazz.com"] --> X["External monitor"]
```

## Probes and checks

| | Asked by | Question | If it fails |
| --- | --- | --- | --- |
| **Probe** | Kubernetes, inside | restart this container? send it traffic? | it acts |
| **Check** | the prober, outside | should someone be told? | a person acts |

A probe judges its own process and nothing else. One that also tests the
database restarts a healthy process and turns one outage into two.

## What a check can prove

| Type | Proves |
| --- | --- |
| `http` | a status, a field of the answer, the age of a timestamp |
| `tcp` | something accepts a connection |
| `mcp` | the server lists its tools. It never calls one |
| `metric` | a query stays on the right side of a line |

Each check also says two independent things:

- **`level`**: `service` if the unit is down without it, `detail` if it
  explains why.
- **`severity`**: `critical` or `warning`, which picks the Slack channel
  ([Alerting](alerting.md)).

It counts as failing only after it has failed for its whole `for`, five minutes
by default.

**Some checks are free.** An eligible route gets one, and so does each MCP
endpoint. A new unit with a route is watched before its author has written a
line about health.

## The public verdict

The machine cannot report its own death. So the prober's result is reduced to
one answer that an external monitor can read, at
`https://health.jterrazz.com/healthz`.

| Answer | Means |
| --- | --- |
| `200`, `ok` | fresh results, and no critical service check is failing |
| `503`, `failing` | a critical service check is |
| `503`, `stale` | the prober has no fresh result, or a critical check it knew has disappeared |
| `503`, no timestamp | the relay cannot reach the prober, or the prober has not finished its first cycle |
| nothing | the Mac, the tunnel or the relay is down |

It names no unit and gives no reason. A small relay serves it, rather than the
prober: the prober can list every unit and call them all, which is not
something to put on the internet.

## Why it can be trusted

- **A check cannot write.** The API server refuses a Record whose check uses
  anything but `GET` or `HEAD`.
- **A check calls its own unit.** Admission refuses any other target, so no
  unit can make another look healthy.
- **The prober holds no secret of a unit.** Its one credential lists the MCP
  gateway's tools and can call none. A check that needs access is an endpoint
  the unit exposes itself, answering only whether it is well.

## What was rejected

- **An alert rule per service**, which names every unit and forgets the next.
- **Declaring units in ConfigMaps**, the first draft. Reading them gave access
  to every configuration, and any writer could pretend to be another unit. A
  typed Record with an admission rule replaced them.

## What can go wrong

- **A check proves only what it reads.** The model gateway's lists the models;
  it does not prove the subscription answers. Log rules cover that.
- **Checks cross no route.** The prober calls a unit inside the cluster, so it
  cannot see a broken certificate, DNS record or tunnel. The external monitor
  and the daily tests can.
- **A restarted prober has forgotten** which critical checks existed. Look at
  the coverage after each of its releases.

To declare one: [Add a check](../guides/add-a-check.md).
