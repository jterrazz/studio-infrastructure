# VictoriaLogs

The logs store: every pod's output and the applications' OTLP logs, kept 90 days. It
answers inside the cluster alone, on port 9428, and is queried in LogsQL, never LogQL.
It is what a person reads when something broke, and what two alert rules read.

## Why it is here

The VictoriaMetrics family's store for logs: one small process on one node, indexed by
a handful of stream fields instead of a label set per line ([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)). It replaced Loki.

## How it works

The collector is its only writer, over OTLP, in two shapes: applications' own log
records, and the lines tailed from the node with their stream fields pinned to
namespace, pod, container and `app`. Grafana reads it through the VictoriaLogs
datasource plugin. VictoriaMetrics scrapes its counters.

Traefik's access lines arrive already parsed into fields (`RequestHost`,
`DownstreamStatus`, `Duration`), so a dashboard filters on a field instead of
unpacking every line it scans.

## Boundaries

- Written by the collector alone, read by Grafana, scraped by VictoriaMetrics.
- It is not an audit trail. Nothing legal or contractual may depend on it.
- It has no hostname and no authentication: the NetworkPolicy is its boundary.

## What was rejected

- **Loki**, and LogQL with it. A datasource uid named `loki` would invite the wrong
  query language, so the uid is the store's own name.
- **Backing logs up.** Telemetry is disposable (`backup: none`). It also keeps client
  addresses from leaving the machine with an offsite copy.
- **Using it for legal logs.** The hosting obligation to keep identification data for
  about a year applies to hosts of third-party content, which the estate is not today.
  If an application ever opens accounts, the audit table belongs in that application's
  database, purged at 12 months and backed up with it. 90 days here is within the
  6 to 12 months recommended for access logs. To be validated by a lawyer on that day.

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
- Its pod mounts a ServiceAccount token it does not need.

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
