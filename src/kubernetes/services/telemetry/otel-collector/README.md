# OpenTelemetry Collector

The one address where applications send their logs, metrics and traces. It cleans them and
writes each kind to its own store, so no application needs to know where its data goes.

It speaks OTLP, the OpenTelemetry protocol
([upstream](https://opentelemetry.io/docs/collector/)). What pods print to their console
takes another road: [node-logs](../../agents/node-logs/README.md).

## Why it is here

An application writes `consumes: [telemetry]` in its manifest. It receives
`OTEL_EXPORTER_OTLP_ENDPOINT` and the right to reach it, and nothing more. The stores can
then change with no change in any application. That happened when the estate moved to the
VictoriaMetrics family
([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)).

## How it works

```mermaid
flowchart LR
  APP["applications<br/>OTLP, 4318 http or 4317 grpc"] --> C["otel-collector"]

  C -->|"metrics"| VM[("victoria-metrics")]
  C -->|"logs"| VL[("victoria-logs")]
  C -->|"traces"| VT[("victoria-traces")]
```

| Signal | Store | What happens on the way |
| --- | --- | --- |
| metrics | VictoriaMetrics | each resource attribute becomes a label, so staging and production stay apart |
| logs | VictoriaLogs | grouped in batches |
| traces | VictoriaTraces | reduced to a list of reviewed attributes |

It only receives what is sent to it. VictoriaMetrics collects the `/metrics` pages by
itself.

## Trace content

Every duration and every error reaches the store. The content is filtered, because a trace
can carry a credential:

- **A closed list of attributes is kept**: route templates, database operations, the model
  called, its usage and its cost.
- **Only chat spans keep the text** sent to a model and its answer. Web addresses inside it
  are replaced by `[url]`.
- **Events and status messages are removed.** Both are free text.

Operation names are not filtered. An application must use fixed names, with no user data
in them.

### Model usage

A cost reported by the application is kept as it is. For Claude Haiku 5.5 without one, the
collector estimates it in USD from the
[price list](https://platform.claude.com/docs/en/about-claude/pricing), checked on 19
December 2026.

- Input includes what is read from and written to the cache.
- Cache writes are counted at the five-minute price.
- Above 100,000 input tokens, the price for long prompts applies.
- With no usage, or another model, the cost stays empty.

This is an estimate, not what a subscription charges.

## Boundaries

- **Every application may write to it**, on its two OTLP ports alone. A service must be
  admitted by name.
- **It has no internet access, no root, no host path and no right to read the cluster.**
- **Ready does not mean useful.** Its health page says that the process started. Its checks
  read what really reached the stores.

## What was rejected

- **Alloy**, another collector. One is enough
  ([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)).
- **Collecting `/metrics` pages here.** The store does it.

## What can go wrong

- **A store is unreachable.** The data waits in queues in memory. Read the export counters
  before restarting the pod: a restart loses what is queued.

## Alerts

### exporting-metrics

Why: applications' own metrics arrive only through here, and none has left. Their dashboards and rules are going blind while the collector still says it is ready.

Respond: read the collector's log for export errors, then check that VictoriaMetrics
answers. Recovered when points are being sent and an application's series are fresh.

### export-queue

Why: over 80% of a queue is full because a store is slow or down. When it is full, the collector drops data for good.

Respond: find which exporter's queue grows, then check that store's disk and readiness.
Recovered when the queue empties.

### export-failures

Why: a store refuses what the collector sends, so logs or metrics are missing. Refused traces do not count here.

Respond: read that exporter's error in the collector's log, then check its store.
Recovered when no send fails any more.
