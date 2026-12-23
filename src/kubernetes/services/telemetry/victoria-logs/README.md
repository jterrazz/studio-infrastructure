# VictoriaLogs

The store of every log: what each pod prints and what applications send, kept 90 days. Look here when
something broke and you need to know why
([upstream](https://docs.victoriametrics.com/victorialogs/)).

Read it in [Grafana](../grafana/README.md), with the LogsQL language.

## Why it is here

One place to search, instead of asking each pod in turn, and it still answers after the pod is gone.
It replaced Loki. It is one small process, of the same family as the other two stores
([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)).

## How it works

- **Pods write nothing special.** [node-logs](../../agents/node-logs/README.md) reads what they print and
  sends it here. Applications may also send logs through the [collector](../otel-collector/README.md).
- **Search by four fields first**: namespace, pod, container and `app`. They are indexed, so they are
  fast.
- **Web requests are already split into fields**, such as `RequestHost`, `DownstreamStatus` and
  `Duration`. Filter on them directly.

## Its limits

- **It is not an audit trail.** Nothing legal or contractual may depend on it. Such a need is reviewed on
  its own, before any identifying data is collected.
- **It is reachable only inside the cluster**, by the units its manifest names.
- **It has no nightly backup.** The monthly snapshot is its only copy
  ([Data](../../../../../docs/concepts/data.md)).
- **A crash loses up to a minute of lines.** It writes to disk every 60 seconds, to spare the Mac's shared
  folder
  ([ADR-008](../../../../../docs/decisions/008-storage-on-orbstack-spends-fsyncs-not-bytes.md)).

## What can go wrong

- **Silence looks healthy.** The rules that read logs take "no line" for "no problem". The check
  `ingesting` says when nothing arrives any more.
- **One missing source hides in the total.** The checks prove that logs arrive, not that those of one pod
  do. Search for that pod.
- **A secret written to a log stays 90 days.** Stop it at the source, or in the reader.
- **Too many indexed fields.** Without the `VL-Stream-Fields` header, every attribute becomes one and the
  index explodes.
- **The store starts empty** if the claim named in `upstream/values.yaml`, `victoria-logs-data`, no longer
  matches the volume in the manifest.

## Alerts

Three rules of other units read this store: two of cli-proxy-api, and
[`host-admission-denied`](../../../host/README.md#host-admission-denied). This unit has only
checks.

### answers

Why: logs cannot be read, so nobody can explain an incident. The rules that read logs fail instead of judging.

Respond: check the pod and its volume. Recovered when `/health` answers and a query returns
recent lines.

### ingesting

Why: no new log arrives. The rules that read logs take silence for health, so a refused model credential or a refused request would go unseen. Only this check says so.

Respond: check `exporting-logs` of [node-logs](../../agents/node-logs/README.md) first, then
this store's disk. Recovered when lines arrive again and a known pod has a recent one.

### rows-dropped

Why: the store refused some lines, usually malformed or too long. They are missing from any search, and will not come back.

Respond: read the reason in the store's own log, then fix the producer. Recovered when the
count of dropped lines stops rising.

### storage-writable

Why: the disk is nearly full, so the store has stopped accepting logs. What happens now leaves no trace.

Respond: free space on the Mac. Recovered when the read-only flag clears, which it does by
itself.
