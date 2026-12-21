# VictoriaTraces

The store of traces: the path of one request through the applications, step by step, kept up
to 30 days. Open it to see where a slow or failed request spent its time.

It has no page of its own. Read it in Grafana
([upstream](https://docs.victoriametrics.com/victoriatraces/)).

## Why it is here

It replaced Tempo. Logs, metrics and traces now come from one family of tools, operated in the
same way
([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)).

## How it works

```mermaid
flowchart LR
  APP["applications"] --> C["otel-collector<br/>filters the content"]
  C --> VT[("victoria-traces<br/>30 days or 8 GiB")]
  VT --> G["Grafana"]
```

A trace is made of spans, one per step. The collector
[removes sensitive content](../otel-collector/README.md#trace-content) before writing them.
The store keeps 30 days, or less if they exceed 8 GiB.

## Boundaries

- **The collector alone writes to it, and Grafana alone reads the traces.** VictoriaMetrics
  collects its counters.
- **It has no hostname and no login.** The NetworkPolicy alone protects it.
- **It has no Kubernetes token.**
- **A crash can lose the last five minutes.** Traces are the one signal where that is accepted.

## What was rejected

- **Tempo.** A second family to operate, for one signal.
- **A check that traces arrive.** With no traffic there is no trace, and that is normal. A
  check that fails every night teaches its reader to ignore it.
- **Backing traces up** (`backup: none`). Old traces may be lost.

## What can go wrong

- **An upgrade can break it.** Its chart is still at 0.1, so a minor version may change
  anything. This is accepted for traces only.
- **The store starts empty** if the claim named in `upstream/values.yaml`
  (`victoria-traces-data`) no longer matches the volume in the manifest.
- **A request has no trace, though the store is healthy.** Usually the application did not
  send it, or the time range excludes it.

## Not in code

- **The data** is on the Mac's share, in
  `/srv/studio/volumes/services/telemetry/victoria-traces/data`. The monthly snapshot is its
  only copy.
- **Conversations with models are stored here**, and stay inside the cluster.

## Alerts

### answers

Why: traces cannot be read, and those sent while the store is down may be lost for good. No other check covers traces.

Respond: check the pod and its volume. Recovered when `/health` answers and an application's
new trace is complete.

### storage-writable

Why: the disk is nearly full, so the store has stopped accepting traces. A slow or failed request can no longer be explained.

Respond: free space on the Mac. Recovered when the read-only flag clears, which it does by
itself.

### storage-budget

Why: 80% of the 8 GiB is used. If growth continues, the store will delete whole days early, and an investigation will not be able to look back 30 days.

Respond: compare the daily growth of `vt_data_size_bytes` with the free disk. Look for probes
sending traces in a loop before raising the limit. Keep failed operations, slow requests and
pipeline runs. Recovered when the ratio is under 0.8.

Data and index share this budget. The store always keeps the last two days, so a sudden burst
can pass the limit. The size written on the volume claim is nominal and limits nothing.
