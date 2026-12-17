# OpenTelemetry Collector

The provider of the `telemetry` contract: the one endpoint every application sends its
logs, metrics and traces to. The [node agent](../../agents/node-logs/README.md) handles files. It writes
the three Victoria stores, and one filtered stream of traces to Langfuse's cloud. It is
for every unit that emits a signal; nobody opens it.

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
  C -->|"prod chat spans only"| LF["Langfuse cloud"]

  VM -. "scrapes /metrics itself" .-> TARGETS["annotated pods"]
```

Four pipelines, each with a reason:

| Pipeline | From | To | What it does on the way |
| --- | --- | --- | --- |
| `metrics` | OTLP | VictoriaMetrics | every resource attribute becomes a label, so environments do not collide |
| `logs` | OTLP | VictoriaLogs | batches |
| `traces` | OTLP | VictoriaTraces | drops parentless client spans |
| `traces/langfuse` | OTLP | Langfuse | keeps the `chat` span of prod alone |

The collector is not the scraper: VictoriaMetrics discovers and scrapes `/metrics`
endpoints itself. The collector only receives what is pushed.

## Boundaries

- Ingest is open to every application namespace (`to: [applications]`) on the two OTLP
  ports alone. A service does not send here unless it is admitted.
- It runs without root, host mounts or a Kubernetes reader role.
- It writes the three stores and Langfuse.
- Its health endpoint says the process started, never that exports pass. Its checks
  read what actually reached the stores.

## What was rejected

- **Alloy, and a scraper inside the collector.** One shipper, and the store scrapes
  ([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)).
- **Every span to Langfuse.** It bills per span, so it receives prod's `chat` spans.

## What can go wrong

If the collector cannot reach a store, its queues fill. Check the
export counters before restarting a pod with queued data.

## Not in code

The Langfuse credential is provided by the secret operator.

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
