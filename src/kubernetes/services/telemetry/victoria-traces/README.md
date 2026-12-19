# VictoriaTraces

The traces store: the applications' spans, kept 30 days, read through the Jaeger API.
It answers inside the cluster alone, on port 10428. It is what a person opens to see
where one request spent its time.

## Why it is here

The VictoriaMetrics family's store for traces, so the three signals share one family,
one operating model and one datasource style in Grafana ([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)). It replaced Tempo.

## How it works

Applications send OTLP spans to the collector, which removes sensitive attributes.
The store retains up to 30 days within an 8 GiB budget. Grafana reads the store as a Jaeger datasource. VictoriaMetrics
scrapes its counters.

## Boundaries

The store has no Kubernetes API token.

- Written by the collector alone, read by Grafana, scraped by VictoriaMetrics.
- It has no hostname and no authentication: the NetworkPolicy is its boundary.
- A crash can lose recent spans: in-memory data is flushed every 300 seconds.

## What was rejected

- **Tempo.** A second family to operate for one signal.
- **An ingestion check.** With no traffic there are no traces, and zero is legitimate.
  A check that fails at night teaches the reader to ignore it.
- **Backing traces up.** Telemetry is disposable (`backup: none`).

## What can go wrong

- **It is pre-1.0, knowingly.** The chart is 0.1.x. A breaking change in a minor is
  possible; this is accepted for traces alone and is never a licence for the two
  stores that are 1.x.
- **The store starts empty** if the claim name in `upstream/values.yaml`
  (`victoria-traces-data`) and the manifest's volume stop agreeing.
- **A healthy store with no trace of a request** usually means the application did not
  export, or the query window excluded the request.

## Not in code

- The data is on the Mac share, `/srv/studio/volumes/services/telemetry/victoria-traces/data`.
  The monthly snapshot is its only copy.
- Model spans stay inside the cluster.
- Its pod mounts a ServiceAccount token it does not need.

## Alerts

This unit owns no rule file.

### answers

Why: a store that does not answer loses the spans sent meanwhile for good, and Grafana's
trace panels error. Nothing else reports it, since no ingestion check exists.

Respond: check the pod and its volume. Recovery is `/health` answering and a fresh
complete trace from an application.

### storage-writable

Why: explains missing traces. The store turns read-only when its disk is nearly full.

Respond: free disk on the Mac, then confirm the flag clears by itself.

### storage-budget

Why: at 80% of the retention budget, growth could soon shorten the 30-day
window. The storage and index share this budget. The hostPath claim is
nominal. VictoriaTraces deletes whole days and always keeps the latest two,
so a sudden burst can exceed the threshold.

Respond: compare the daily change in vt_data_size_bytes with free disk.
Check for probe loops before raising the cap. Preserve failed operations,
slow requests and pipeline runs. Confirm the ratio falls below 0.8.
