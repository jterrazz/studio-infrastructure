# Telemetry

Telemetry is how the estate is seen: metrics, logs and traces from every
unit, stored on the node, read in Grafana. One collector handles OTLP and pod
logs. Three stores keep the signals, and every dashboard and alert
rule is a file in the folder of the unit it describes. This page explains the
path of a signal and why dashboards are organised by audience.

> **For:** anyone instrumenting an application, building a dashboard, or
> wondering where a log line went. **Before:** [Units](units.md). **Next:**
> [Health](health.md) and [Alerting](alerting.md), which decide what is done
> with the signals.

## Why it exists in this form

The first stack, in spring 2026, was Prometheus, Loki and Tempo with two
shippers: four stores' worth of storage engines and three query languages on
one memory-bound node. The VictoriaMetrics family replaced it with three
small stores of the same design, each a single process, all speaking
compatible query languages
([ADR-005](../decisions/005-telemetry-runs-on-the-victoriametrics-family.md)).
Fewer moving parts is the whole argument: one human operates this.

## The path of a signal

```mermaid
flowchart LR
  app["An application<br/>consumes: telemetry"] -- "OTLP" --> col["otel-collector"]
  pods["Every pod's stdout"] -- "tailed on the node" --> reader["node-logs"] --> vl

  col --> vl[("VictoriaLogs<br/>90 days")]
  col --> vt[("VictoriaTraces<br/>30 days")]
  col --> vm[("VictoriaMetrics<br/>30 days")]

  ksm["kube-state-metrics"] --> vm
  ne["node-exporter<br/>and the node's textfiles"] --> vm
  annotated["Pods that declare a scrape"] --> vm

  vm --> graf["Grafana"]
  vl --> graf
  vt --> graf
```

- **An application writes one word.** `consumes: [telemetry]` injects the
  collector's address and opens the flow. It then emits OpenTelemetry and
  knows nothing about the stores.
- **Logs need nothing.** The node agent tails every pod's output on the node,
  so a unit with no instrumentation still has searchable logs.
- **Metrics are pulled.** VictoriaMetrics scrapes pods that declare
  `scrape:` on a connection, plus two exporters: kube-state-metrics for the
  cluster's objects, node-exporter for the machine. The node's own jobs
  (backups) report through small text files that node-exporter reads.
- **The ingress is instrumented once.** Traefik's metrics and its access log
  give every routed unit request rate, errors and latency without a line of
  code in the unit. The access log carries no client address, header or
  query string.
- **One export leaves the machine.** Traces of model calls in production are
  also sent to Langfuse, filtered to one span kind because that service bills
  per span.

## Dashboards and rules are files

A dashboard or an alert rule is Grafana's own file, stored beside the unit
it describes: `telemetry/dashboards/<audience>.json` and
`telemetry/alerts/<group>.yaml`
([ADR-025](../decisions/025-dashboards-and-alerts-ship-as-files-in-dot-infrastructure.md)).
The chart ships them with the unit's release, and Grafana loads them at
startup. Nothing is edited in Grafana's interface and saved there: its
database is disposable ([Data](data.md)).

The file holds panels and queries. Its identity is derived
([ADR-041](../decisions/041-grafana-folders-mirror-the-tree-and-are-derived.md)):

| Derived | From | Example |
| --- | --- | --- |
| folder | the unit's place in the tree | `Services/analytics/openpanel`, `Applications/signews-api`, `Host` |
| dashboard uid and title | the unit and the file name | `signews-api-service`, titled `Service` |
| rule group | the file name | `telemetry/alerts/runtime.yaml` is the group `runtime` |

So no name is written twice under a folder that already names the unit, and
Grafana's tree reads like the repository's.

## One dashboard, one audience

A dashboard answers one question for one reader
([ADR-027](../decisions/027-a-dashboard-answers-one-audience-and-its-identity-is-derived.md)).

| Kind | Reader | Question | Horizon |
| --- | --- | --- | --- |
| `service` | whoever responds to a problem | does it work, and where does it break | hours |
| `business` | whoever owns the product | does it produce what it should | days |
| a subsystem's name | an investigator | what is this one part doing | as needed |

A catch-all name (`overview`, `general`) fails the render. What every
workload shares lives once, in the `host` unit: `Node`, `Cluster`, `Ingress`, `Runners`
and the generic `Workload` dashboard that every unit's own dashboards link
to. An application's dashboards hold only what is its own.

An alert rule points at the panel that explains it, so a notification opens
the graph that shows the same query ([Alerting](alerting.md)).

## Where to start

Follow the alert to its panel. A threshold crossing alone cannot tell you
how long it has lasted. For a site without custom telemetry, open its
Studio OS card and select the host. The link carries the Record namespace
and host even when the unit publishes no dashboard.

| Open | First question | Next step |
| --- | --- | --- |
| Host / Ingress | Which public journey burns budget? | Compare downstream and origin codes, then open Workload. |
| Host / Workload | Which replica changed? | Compare readiness, exits, resource limits and classified output. |
| Host / Cluster | What failed to start? | Check admission, sync readiness and active requests. |
| Host / Node | Are storage and copies safe? | Check the exporter before reading ages. Verify power outside the Mac. |
| Host / Runners | Can a private job start? | Check report age, repository state and billing access. |
| studio-prober / Checks | Can we trust the probes? | Compare discovery and coverage before checking delivery. |
| cli-proxy-api / Service | Do model calls succeed? | Compare POST failures and latency of successful chat calls. |
| openpanel / Service | Did traffic produce an event? | Check the GET guard before investigating the collector. |
| signews-api / Service | Is the API serving and publishing? | Select the environment and follow the cycle trace. |
| signews-api / Business | What did the pipeline produce? | Compare UTC days, distinct articles and measured generation usage. |

The admission rule opens Cluster panel 41. Panel 42 shows the readiness
of existing sync objects. Infisical still owns the rule. For Kaneo use
Checks and follow its workload. The watchdog normally runs. Its link
opens Checks panel 60, while Better Stack confirms receipt outside the Mac.

## What was rejected

- **Prometheus, Loki, Tempo and Alloy.** Removed in 2026 for the reasons
  above. A list that names one of them is stale, never a cue to bring it
  back.
- **Dashboards edited in Grafana.** They would live in a VM database
  outside review, lost at a repave unless restored from an export.
- **One large dashboard per application.** It grows until nobody reads it; a
  panel nobody reads is deleted, not moved.
- **Backing up telemetry.** History is useful but owed to no one. It is
  excluded from the nightly export, which also keeps visitor-related data on
  the machine.
- **A hosted observability service.** A recurring bill and data leaving the
  machine, for signals one person reads.

## What can go wrong

- **Blind without knowing.** If the collector or a store stops, graphs go
  empty and alerts go quiet at once. Each store and the collector declare
  checks, the prober has its own silence rule, and an empty graph is never
  read as "healthy" ([Alerting](alerting.md)).
- **A rule's query breaks.** One broken datasource once produced 48
  identical error alerts in a minute. Grouping errors by source is part
  of the pending [routing change](https://github.com/jterrazz/studio-infrastructure/pull/88).
- **A unit redeploys under an old chart.** Its dashboards link to the
  `Workload` dashboard by uid; a unit pinned before a rename of that uid
  links to nothing until it redeploys.
- **The disk fills.** The three stores are the largest writers. Retention is
  fixed, and two rules watch the disks of the VM and of the Mac.

## Where it lives

- The eight services: the READMEs under `src/kubernetes/services/telemetry/`.
- The shared dashboards and the host-level rules:
  [the host unit](../../src/kubernetes/host/README.md).
- The derivation: `src/kubernetes/charts/manifest/templates/telemetry.yaml`,
  and Grafana's folder hook under the `grafana` unit.
- Building one: the `studio-telemetry` skill in `skills/`, and
  [Add an alert](../guides/add-an-alert.md).
