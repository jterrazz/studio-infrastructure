# VictoriaLogs

The logs store: every pod's output and the applications' OTLP logs, kept 90 days. It
answers inside the cluster alone, on port 9428, and is queried in LogsQL, never LogQL.
It is what a person reads when something broke, and what two alert rules read.

## Why it is here

The VictoriaMetrics family's store for logs: one small process on one node, indexed by
a handful of stream fields instead of a label set per line ([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)). It replaced Loki.

## How it works

Two collectors write over OTLP. `otel-collector` forwards application logs.
`node-logs` reads audit files and pod logs. It pins the stream fields of pod
logs to namespace, pod, container and `app`. Grafana reads the store through
the VictoriaLogs datasource plugin. VictoriaMetrics scrapes its counters.

Traefik's access lines arrive already parsed into fields (`RequestHost`,
`DownstreamStatus`, `Duration`), so a dashboard filters on a field instead of
unpacking every line it scans.

## Boundaries

The store has no Kubernetes API token.

- It is not an audit trail. Nothing legal or contractual may depend on it.
- It has no hostname and no authentication: the NetworkPolicy is its boundary.

## What was rejected

- **Loki**, and LogQL with it. A datasource uid named `loki` would invite the wrong
  query language, so the uid is the store's own name.
- **Nightly log exports.** The monthly snapshot includes the store. Nightly
  exports omit it because losing telemetry history is acceptable.
- **Using the telemetry store as an audit log.** Its retention and backups
  serve operations. Review any audit requirement separately before
  collecting identifying data.

## What can go wrong

- **Unpinned stream fields.** Without the `VL-Stream-Fields` header every attribute
  becomes a stream field and the index explodes; the collector pins four.
- **Silence looks healthy.** The two log rules of cli-proxy-api treat no data as OK. If
  nothing is ingested they go quiet, and the `ingesting` check is what says so.
- **A global rate hides one lost source.** The checks prove the store ingests, not that
  a given pod's lines arrive. Search for the producer.
- **The store starts empty** if the claim name in `upstream/values.yaml`
  (`victoria-logs-data`) and the manifest's volume stop agreeing.
- **Secrets in logs stay 90 days.** Keep them out at the collector.

## Not in code

- The data is on the Mac share, `/srv/studio/volumes/services/telemetry/victoria-logs/data`.
  The monthly snapshot is its only copy.
- In-memory data is flushed every 60 seconds rather than 5, to spend fewer fsyncs on
  the share. A crash loses up to a minute of lines.

## Alerts

This unit owns no rule file.

### answers

Why: Grafana's log panels and the two log rules of cli-proxy-api read here. A store
that does not answer makes those rules error instead of judging.

Respond: check the pod and its volume. Recovery is `/health` answering and a log
query returning recent lines.

### ingesting

Why: two alert rules over logs treat no data as healthy. If ingestion stops they go
quiet, so this check is the only thing that says the silence is a fault.

Respond: check the collector's `exporting-logs` first, then this store's disk.
Recovery is an ingest rate above zero and a recent line from a known pod.

### rows-dropped

Why: explains missing lines. The store refused rows, usually for a malformed or
oversized record.

Respond: read the store's own logs for the reason it gives.

### storage-writable

Why: explains a stopped ingest. The store turns read-only when its disk is nearly full.

Respond: free disk on the Mac, then confirm the flag clears by itself.
