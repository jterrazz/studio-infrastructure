# OpenTelemetry Collector

Applications send OTLP logs, metrics and traces to the collector. It writes
only to the three local Victoria stores. The [node agent](../../agents/node-logs/README.md) handles files.

## Why it is here

An application should know one address and no store. It writes `consumes: [telemetry]`
in its manifest and gets `OTEL_EXPORTER_OTLP_ENDPOINT` and the egress to reach it. The
stores can then change behind the collector without a line changing in any application,
which is what happened when the stack moved to the VictoriaMetrics family ([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)).

The separate agent tails `/var/log/pods`, so a third-party tool that knows nothing of
OTLP has its output stored like everything else.

## How it works

```mermaid
flowchart LR
  APP["applications<br/>OTLP 4318 http, 4317 grpc"] --> C
  PODS["node-logs"] --> VL
  C["otel-collector"]

  C -->|"remote write"| VM[("victoria-metrics")]
  C -->|"OTLP logs"| VL[("victoria-logs")]
  C -->|"OTLP traces"| VT[("victoria-traces")]

  VM -. "scrapes /metrics itself" .-> TARGETS["annotated pods"]
```

Each signal has one pipeline.

| Pipeline | From | To | What it does on the way |
| --- | --- | --- | --- |
| `metrics` | OTLP | VictoriaMetrics | every resource attribute becomes a label, so environments do not collide |
| `logs` | OTLP | VictoriaLogs | batches |
| `traces` | OTLP | VictoriaTraces | keeps reviewed attributes and chat content |

The collector is not the scraper: VictoriaMetrics discovers and scrapes `/metrics`
endpoints itself. The collector only receives what is pushed.

## Trace content

All durations and errors reach the store. A closed list of attributes keeps
route templates, database operations, model identity, usage and cost. Only
chat spans carry model inputs and outputs. Events and status text are
discarded before batching. Applications must use fixed operation names.

### Model usage

A reported cost takes precedence. For Claude Haiku 5.5, the collector
estimates USD from the [API price list](https://platform.claude.com/docs/en/about-claude/pricing)
checked on 19 December 2026. Input includes cache reads and writes. The
estimate assumes five-minute writes and uses the long prompt tier above
100,000 input tokens. It does not represent a subscription charge.
Missing usage or an unknown model leaves cost absent.

## Boundaries

- Ingest is open to every application namespace (`to: [applications]`) on the two OTLP
  ports alone. A service does not send here unless it is admitted.
- It runs without internet access, root, host mounts or a Kubernetes reader role.
- Its health endpoint says the process started, never that exports pass. Its checks
  read what actually reached the stores.

## What was rejected

- **Alloy, and a scraper inside the collector.** One shipper, and the store scrapes
  ([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)).

## What can go wrong

If the collector cannot reach a store, its queues fill. Check the
export counters before restarting a pod with queued data.

## Alerts

### exporting-metrics

Why: applications' own metrics reach the store through this exporter alone. At zero,
every application dashboard and every rule over an application metric goes blind while
the collector still reports ready.

Respond: read the collector's logs for export errors and check VictoriaMetrics answers.
Recovery is a sent-points rate above zero and fresh application series.

### export-queue

Why: explains a coming loss. A queue over 80% full means a store is slow or down and the
collector will start dropping.

Respond: find which exporter's queue grows and look at that store's disk and readiness.

### export-failures

Why: explains missing data. Failed sends name the exporter that cannot write.

Respond: read the failing exporter's error in the collector's logs.
