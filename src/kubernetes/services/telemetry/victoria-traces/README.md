# VictoriaTraces

The traces store: the applications' spans, kept 30 days, queried through the Jaeger API.

## Why it is here

The VictoriaMetrics family's store for traces, knowingly pre-1.0
([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)).

## Boundaries

- Written by the collector alone, read by Grafana and scraped by VictoriaMetrics.
- No ingestion check: with no traffic there are no traces, and zero is legitimate.

## Not in code

- `upstream/values.yaml` mounts `victoria-traces-data` by name: renaming either
  starts the store empty.
- `backup: none`: the monthly cold snapshot is the only copy.
- Its pod mounts a ServiceAccount token it does not need.

## Alerts

Check readiness and writable storage. Search for a recent trace from the affected
application and compare its spans with collector failures. Confirm a fresh
complete trace after recovery.
