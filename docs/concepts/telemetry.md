# Telemetry

Metrics, logs and traces from every unit are stored on the node and read in
Grafana. Each dashboard and alert rule is a file, in the folder of the unit it
describes.

> **Observe** · **Telemetry** · [Health](health.md) ·
> [Alerting](alerting.md)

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

What a unit gets without writing any code:

- **Its logs**, because the node agent reads every pod's output.
- **Its request rate, errors and latency**, because Traefik measures every
  route once. The access log keeps no client address, header or query string.
- **Its memory, restarts and quota**, from the machine and the cluster.

An application that wants more writes `consumes: [telemetry]` and sends
OpenTelemetry. It never knows which store receives it.

**Traces stay local.** They can hold whole prompts and answers, so the
collector has no way out to the internet
([ADR-051](../decisions/051-traces-stay-local.md)).

## Why these stores

The first stack was Prometheus, Loki and Tempo, with two shippers: three query
languages and several engines, on one machine short of memory. The
VictoriaMetrics family does the same with three single-process stores of one
design
([ADR-005](../decisions/005-telemetry-runs-on-the-victoriametrics-family.md)).

## Dashboards are files

A dashboard is Grafana's own JSON in `telemetry/dashboards/`, a rule its own
YAML in `telemetry/alerts/`. The chart ships them with the unit. Nothing is
saved from Grafana's interface: its database is disposable.

The chart derives their identity, so Grafana's folders mirror the repository:
`Services/analytics/openpanel`, `Applications/signews-api`, `Host`
([ADR-041](../decisions/041-grafana-folders-mirror-the-tree-and-are-derived.md)).

**One dashboard answers one reader**
([ADR-027](../decisions/027-a-dashboard-answers-one-audience-and-its-identity-is-derived.md)).

| File | Reader | Question |
| --- | --- | --- |
| `service.json` | whoever responds to a problem | does it work, and where does it break? |
| `business.json` | whoever owns the product | does it produce what it should? |
| a subsystem's name | an investigator | what is this part doing? |

A catch-all name such as `overview` fails the render: such a page grows until
nobody reads it.

## Where to look first

An alert links to the panel that explains it. Without an alert:

| Question | Open |
| --- | --- |
| Is a public site failing? | Host / Ingress |
| What is wrong with one unit? | Host / Workload, on its namespace |
| Why did something not start? | Host / Cluster |
| Are the disks and backups fine? | Host / Node |
| Is a private CI job stuck? | Host / Runners |
| Are the checks themselves running? | studio-prober / Checks |

## What was rejected

- **A hosted service.** A bill, and data leaving the machine, for signals one
  person reads.
- **Backing up telemetry every night.** It is useful and owed to nobody.

## What can go wrong

- **Blind without knowing.** If a store or a collector stops, graphs empty and
  alerts go quiet. Each declares its own checks, and a missing series is an
  alert, never a zero.
- **The disk fills.** The stores are the largest writers. Retention is
  bounded, and rules watch both disks.

- **A link to a dashboard leads nowhere.** The unit is pinned to an old chart that
  names a dashboard since renamed. Move its pin.

The tools are under `src/kubernetes/services/telemetry/`, and the shared
dashboards under [`src/kubernetes/host/`](../../src/kubernetes/host/README.md).
