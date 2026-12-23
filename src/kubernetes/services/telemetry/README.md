# How the studio knows something is wrong

At three in the morning, Signews stops answering. Nobody is watching a screen. A few
minutes later, one Slack message says who is affected and what to do first. When it is
over, the same message turns green.

## Three questions, three roads

```text
 ┌ the Mac ──────────────────────────┐
 │         every unit                │
 │     │                 ▲           │
 │     │ metrics,        │ are you   │
 │     ▼ logs, traces    │ well?     │
 │  3 stores ◄───── studio-prober    │
 │     │                 │           │
 │  Grafana              │ verdict   │
 │     │ alert           ▼           │
 │  studio-alerts   health page      │
 └─────┼─────────────────▲───────────┘
       ▼                 │ every 3 min
     Slack ◄────── Better Stack ► email
```

1. **What is happening?** Each unit's metrics, logs and traces go to three stores.
2. **Is it healthy?** `studio-prober` asks every unit, every minute.
3. **Is anyone there?** Better Stack, outside the Mac, asks one public page. If the Mac
   dies, it is the one left to say so.

A **unit** is one tool or one application, described by one `manifest.yaml`.

## What every unit gives without trying

A unit deployed today is watched today, with no code: its logs, its memory, its restarts,
and the requests, errors and delays of its routes. An application that writes
`consumes: [telemetry]` can also send its own measures and traces.

| Kind | Answers | Kept in | For |
| --- | --- | --- | --- |
| Metrics | how much, how often? | [VictoriaMetrics](victoria-metrics/README.md) | 30 days |
| Logs | what did it say? | [VictoriaLogs](victoria-logs/README.md) | 90 days |
| Traces | where did this request lose time? | [VictoriaTraces](victoria-traces/README.md) | 30 days, 8 GiB at most |

[Grafana](grafana/README.md) draws all three. The stores are one family because three small
programs that work alike suit a machine short of memory
([ADR-005](../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)).

**Traces stay on the Mac.** They can hold whole conversations with a model, so the
[collector](otel-collector/README.md) that receives them has no way out to the internet.

**Dashboards and rules are files**, kept beside the unit they describe. A change made in
Grafana's interface is lost.

## Health

Only the unit knows what "healthy" means for it, so it says so in its manifest, as a
**check**: "my API answers", "my last sync is under 15 minutes old". The prober finds the
checks by itself. No list of units has to be kept up to date
([ADR-035](../../../../docs/decisions/035-a-unit-declares-its-health-one-prober-runs-it-and-records-are-only-listed.md)).

Most web routes get one for free. A check only reads, calls only its own unit and carries
no password.

**A check is not a probe:**

| | Asked by | If it fails |
| --- | --- | --- |
| **Probe** | Kubernetes | Kubernetes restarts the container, or stops sending it traffic |
| **Check** | the prober | a person is told |

A probe judges its own process and nothing else. If it also tested the database, a slow
database would restart a healthy application: two outages instead of one.

The critical checks are also summed up in one public answer, for the monitor outside.
[health](health/README.md) explains it.

## Alerts

One question sorts everything: **what does the founder do on reading it?**

| Severity | When | Where |
| --- | --- | --- |
| `critical` | someone outside is harmed now, or something irreversible is hours away | `#alerts-critical`, with a mention |
| `warning` | it can wait until tomorrow: a slow drift, an internal tool down | `#alerts-warning` |
| none | there is nothing to do | a panel in Grafana |

`critical` is rare on purpose. In December 2026, 44 checks out of 69 were critical, and the
word no longer meant anything. In this repository, one check and three rules still are
([ADR-044](../../../../docs/decisions/044-only-actionable-service-failures-notify.md)).

An alert names what people suffer, not its cause. Four causes are allowed, because waiting
would be too late: a resource filling up, a deadline approaching, a measure gone silent, a
culprit that belongs to nobody.

### The road of a message

1. **Something fails.** A check fails, or a **rule** in Grafana does: a trend, a ratio, a
   line in the logs.
2. **Grafana waits**, usually five minutes, so that a blink wakes nobody.
3. **`studio-alerts` writes to Slack.** One incident is one message. It is edited as things
   change and turns green at the end, which Grafana cannot do by itself.

A failed check takes about seven minutes to reach you.

**The road itself is watched.** The alert chain sends Better Stack a sign of life every five
minutes, and the daily tests send one every day. If either goes quiet, Better Stack writes to
Slack and by email. A failed workflow writes to Slack directly.

### Who can see what

No watcher sees everything, so there are four.

| Watcher | Sees | Misses |
| --- | --- | --- |
| **Better Stack**, every 3 min | the public sites as a visitor, a dead Mac | the cause, anything private |
| **Checks**, every minute | whether each unit does its job | DNS, certificates, the tunnel |
| **Rules** in Grafana | trends, logs, one culprit among many | its own death |
| **CI**, each change and each morning | routes and permissions, as deployed | what breaks in between |

## Where to look first

| Question | In Grafana |
| --- | --- |
| Is a public site failing? | Host > Ingress |
| What is wrong with one unit? | Host > Workload, on its namespace |
| Why did something not start? | Host > Cluster |
| Are the disks and backups fine? | Host > Node |
| Is a private CI job stuck? | Host > Runners |
| Are the checks themselves running? | studio-prober > Checks |

## What can go wrong

- **Silence can look like health.** If a store stops, graphs empty and rules go quiet. So
  each store has its own checks, and a measure that disappears is treated as a problem.
- **A check proves only what it reads.** The model gateway's lists the models. It does not
  prove that one answers.
- **A restarted prober has forgotten which critical checks existed.** After a release, look
  at what it covers.
- **A message can be lost** if Slack refuses it and the alert clears before the next try.
- **A sign of life proves little.** It shows that the relay can read Slack, not that a
  message was written.
- **No visitor, no error rate.** That is unknown, not healthy.

## Next

- An alert just arrived: [Operate](../../../../docs/guides/operate.md).
- You want to be warned of something: [Add an alert](../../../../docs/guides/add-an-alert.md).
- You want the list: `make -s generate VIEW=alerts` prints every platform alert, its reason
  and its runbook. An application's alerts are in its own README.
