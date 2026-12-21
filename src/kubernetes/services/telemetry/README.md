# Telemetry, health and alerts

How we know it works. Every unit's metrics, logs and traces land in three stores on the machine. Each unit
says what healthy means, one prober checks it, and a message leaves only when someone has something to do.

## The path of a signal

```mermaid
flowchart LR
  app["An application<br/>consumes: telemetry"] -- "OpenTelemetry" --> col["otel-collector"]
  pods["Every pod's output"] --> reader["node-logs"]
  scraped["Pods that declare scrape,<br/>the machine, the cluster"] --> vm

  col --> vt[("Traces<br/>30 days or 8 GiB")]
  col --> vl[("Logs<br/>90 days")]
  col --> vm[("Metrics<br/>30 days")]
  reader --> vl

  vm --> graf["Grafana"]
  vl --> graf
  vt --> graf
```

A unit gets this without writing any code: its logs, the request rate, errors and latency of its routes, its
memory and restarts. An application that wants more writes `consumes: [telemetry]` and sends OpenTelemetry,
without knowing which store receives it.

- **Three stores of one design** replaced Prometheus, Loki and Tempo, on a machine short of memory
  ([ADR-005](../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)).
- **Traces stay local.** They can hold whole prompts and answers, so the collector has no way out to the internet
  ([ADR-051](../../../../docs/decisions/051-traces-stay-local.md)).
- **Dashboards and rules are files**, in the folder of the unit they describe. Nothing is saved from Grafana's
  interface, and its folders mirror the repository.
- **One dashboard answers one reader.** `service.json`: does it work, and where does it break? `business.json`: does it
  produce what it should?

### Where to look first

| Question | Open in Grafana |
| --- | --- |
| Is a public site failing? | Host / Ingress |
| What is wrong with one unit? | Host / Workload, on its namespace |
| Why did something not start? | Host / Cluster |
| Are the disks and backups fine? | Host / Node |
| Is a private CI job stuck? | Host / Runners |
| Are the checks themselves running? | studio-prober / Checks |

## Health

"Healthy" used to be written in three places, and a tool nobody had listed could die unseen. Now the unit declares it,
and nothing on the path holds a list of units
([ADR-035](../../../../docs/decisions/035-a-unit-declares-its-health-one-prober-runs-it-and-records-are-only-listed.md)).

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

| | Asked by | Question | If it fails |
| --- | --- | --- | --- |
| **Probe** | Kubernetes | restart this container? send it traffic? | Kubernetes acts |
| **Check** | the prober | should someone be told? | a person acts |

A probe judges its own process and nothing else. One that also tests the database restarts a healthy process, and turns
one outage into two.

**Some checks are free.** Most routes get one, and so does each MCP endpoint: a new unit is watched before its author has
written a line about health.

A check can be trusted because it only reads, calls only its own unit, and holds no secret of that unit. The API server and
admission refuse anything else.

### The public verdict

The machine cannot report its own death. So all critical checks are reduced to one answer that an external monitor reads, at
`https://health.jterrazz.com/healthz`.

| Answer | Means |
| --- | --- |
| `200`, `ok` | fresh results, and no critical service check is failing |
| `503`, `failing` | a critical service check is |
| `503`, `stale` | the prober has no fresh result, or a critical check it knew has disappeared |
| `503`, no timestamp | the relay cannot reach the prober, or the prober has not finished its first cycle |
| nothing | the Mac, the tunnel or the relay is down |

## Alerts

One question sorts every fact: **what does the founder do on reading it?**

| Severity | When | Channel |
| --- | --- | --- |
| `critical` | someone outside is harmed now, or something irreversible is hours away | `#alerts-critical`, with a mention |
| `warning` | a drift, a shrinking margin, an internal tool down. Tomorrow is soon enough | `#alerts-warning` |
| none | it calls for no gesture | a panel in Grafana |

A message that asks for nothing teaches its reader to ignore the channel. Before 16 December 2026, 44 checks out of 69 were
critical, and the word sorted nothing
([ADR-044](../../../../docs/decisions/044-only-actionable-service-failures-notify.md)).

**An alert names a symptom.** Four causes are admitted, because waiting for the symptom would be too late: a resource filling,
a deadline approaching, a measure gone silent, a culprit nobody owns.

### Four layers

No layer sees everything, so each fact goes to the one that can.

| Layer | Sees | Cannot see |
| --- | --- | --- |
| **External monitor**, every 3 min | the public sites as a visitor, a dead machine | the cause, anything private |
| **Checks**, every minute | whether each unit does its job | DNS, certificates, the tunnel |
| **Rules** in Grafana | trends, ratios, log lines, one culprit among many | its own death |
| **CI**, on each change and every morning | routes, privacy and permissions, as deployed | what breaks in between |

### The road of a message

```mermaid
flowchart LR
  subgraph machine["The machine"]
    rules["Grafana<br/>rules and checks"] --> relay["studio-alerts"]
  end
  relay --> slack["Slack"]
  ci["A failed workflow"] --> slack

  monitor["Better Stack"] --> slack
  monitor --> email["Email"]
  relay -. "Alerting: alive, every 5 min" .-> monitor
  ci2["Watch"] -. "Infrastructure: verified, every day" .-> monitor
```

- **One incident, one message.** The relay edits it as things change and turns it green at the end. Grafana cannot edit a Slack
  message, which is why the relay exists.
- **The road is watched from outside.** If the alert chain or the daily tests go quiet, Better Stack writes, by email too.
- **A check takes about seven minutes to reach you**: a cycle of the prober, five minutes of confirmation, then up to two more for
  Grafana.

The rule behind every check is in the `studio-prober` repository, not here. An application's runbooks are in its own
README. To list every platform alert with its runbook, run `make -s generate VIEW=alerts`. To add one:
[Add an alert](../../../../docs/guides/add-an-alert.md). One just arrived:
[Operate](../../../../docs/guides/operate.md).

## What can go wrong

- **Blind without knowing.** If a store stops, graphs empty and alerts go quiet. Each store has its own checks, and a missing
  series is an alert, never a zero.
- **A check proves only what it reads.** The model gateway's lists the models; it does not prove the subscription answers.
- **A restarted prober has forgotten** which critical checks existed. Look at the coverage after each of its releases.
- **A message can be lost** if Slack refuses it and the alert clears before Grafana tries again.
- **A living heartbeat proves less than it seems.** It shows the relay can read Slack, not that a message was written.
- **Little traffic hides an outage.** With no request there is no error ratio. That is unknown, not healthy.
