# VictoriaLogs

The logs store: every pod's output and the applications' OTLP logs, kept 90 days.
Queried in LogsQL, never LogQL.

## Why it is here

The VictoriaMetrics family's store for logs, light on one node
([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)).

## Boundaries

- Written by the collector alone, read by Grafana and scraped by VictoriaMetrics.
- Two rules of cli-proxy-api read these logs and treat no data as healthy: its ingestion
  check is what notices silence.

## Not in code

- `upstream/values.yaml` mounts `victoria-logs-data` by name: renaming either starts
  the store empty.
- `backup: none`: the monthly cold snapshot is the only copy.
- Its pod mounts a ServiceAccount token it does not need.

## Alerts

Check readiness, ingest rate, dropped rows and writable space. Look for recent
records from the affected producer. A global ingest rate can hide the loss of one
source. Verify a fresh result for that producer.
