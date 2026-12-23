# VictoriaTraces

The store of traces. A trace follows one request through the applications, step by step. Open one to see
where a slow or failed request spent its time
([upstream](https://docs.victoriametrics.com/victoriatraces/)).

Read it in [Grafana](../grafana/README.md).

## Why it is here

A log says what happened in one place. A trace says where the time went between places. It replaced Tempo,
so that metrics, logs and traces are run in the same way
([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)).

## How it works

An application sends its traces to the [collector](../otel-collector/README.md), which
[removes sensitive content](../otel-collector/README.md#trace-content) and writes them here. The store
keeps 30 days, or less if they exceed 8 GiB.

## Its limits

- **It is reachable only inside the cluster.** The collector writes, Grafana reads, and VictoriaMetrics
  collects its counters.
- **It can hold conversations with models**, so it never sends anything out.
- **Losing traces is accepted.** A crash can lose the last five minutes, and there is no nightly backup.
  The monthly snapshot is its only copy.
- **No check says "traces have stopped".** With no visitor there is no trace, and that is normal. An alarm
  that rings every night teaches people to ignore it.

## What can go wrong

- **A request has no trace, though the store is healthy.** Usually the application did not send it, or the
  time range excludes it.
- **An upgrade can break it.** Its chart is still at 0.1, so any new version may change anything. We accept
  that for traces only.
- **The store starts empty** if the claim named in `upstream/values.yaml`, `victoria-traces-data`, no longer
  matches the volume in the manifest.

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
