# OpenTelemetry Collector

The one address where applications send their metrics, logs and traces. It cleans them, then
writes each kind to its own store ([upstream](https://opentelemetry.io/docs/collector/)).

## Why it is here

An application should not know where its data ends up. It writes `consumes: [telemetry]`,
receives one address, `OTEL_EXPORTER_OTLP_ENDPOINT`, and sends everything there in the standard
OpenTelemetry format.

That has already paid off: the stores were all replaced once, and no application changed
([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)).

## How it works

| It receives | It writes to | On the way |
| --- | --- | --- |
| metrics | [VictoriaMetrics](../victoria-metrics/README.md) | staging and production stay apart |
| logs | [VictoriaLogs](../victoria-logs/README.md) | grouped in batches |
| traces | [VictoriaTraces](../victoria-traces/README.md) | the content is filtered |

Two things take another road. What a pod prints goes through
[node-logs](../../agents/node-logs/README.md). A `/metrics` page is read by VictoriaMetrics
directly.

## Trace content

A trace can carry a password by accident: in an error message, or in an address. So every
duration and every error is kept, but the content is filtered.

- **Only listed fields pass**: the route, the database operation, the model called, its usage
  and its cost.
- **Only chat steps keep the text** sent to a model and its answer. Web addresses inside it
  become `[url]`.
- **Events and status messages are removed**, because they are free text.

Names of operations are not filtered. An application must use fixed names, with no user data in
them.

### What a model call costs

A cost sent by the application is kept as it is. For Claude Haiku 5.5 without one, the collector
estimates it in USD from the
[price list](https://platform.claude.com/docs/en/about-claude/pricing), checked on 19 December
2026.

- The input includes what is read from and written to the cache.
- Cache writes are counted at the five-minute price.
- Above 100,000 input tokens, the price for long prompts applies.
- With no usage, or another model, the cost stays empty.

This is an estimate, not what a subscription charges.

## Its limits

- **It has no internet access**, no administrator right, and no view of the machine or the
  cluster.
- **Any application may write to it.** A tool must be admitted by name.
- **"Ready" only means that it started.** Its checks read what really reached the stores.

## What can go wrong

- **A store stops answering.** The data waits in memory. Read the export counters before you
  restart the pod: a restart loses what is waiting.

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
