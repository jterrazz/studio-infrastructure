# VictoriaLogs

The store of every log: what each pod prints and what applications send, kept 90 days. It
is where to look when something broke and the reason is needed.

It has no page of its own. Read it in Grafana, with the LogsQL language
([upstream](https://docs.victoriametrics.com/victorialogs/)).

## Why it is here

It replaced Loki. It is one small process, from the same family as the stores for metrics
and traces, and it indexes a few chosen fields instead of a set of labels per line
([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)).

## How it works

```mermaid
flowchart LR
  APP["applications"] --> C["otel-collector"] --> VL[("victoria-logs<br/>90 days")]
  PODS["pod output, audit file"] --> N["node-logs"] --> VL
  VL --> G["Grafana<br/>panels and rules"]
```

- **Four fields index the pods' logs**: namespace, pod, container and `app`. node-logs fixes
  that list.
- **Traefik's access log is already split into fields**, such as `RequestHost`,
  `DownstreamStatus` and `Duration`. Filter on them directly.

## Boundaries

- **It is not an audit trail.** Nothing legal or contractual may depend on it.
- **It has no hostname and no login.** The NetworkPolicy alone protects it.
- **It has no Kubernetes token.**

## What was rejected

- **Loki and its language, LogQL.** The datasource is named after this store, so that nobody
  writes LogQL by mistake.
- **A nightly export.** Losing old logs is acceptable. The monthly snapshot includes them.
- **Using it as the audit log.** Its retention and its copies serve operations. An audit need
  must be reviewed on its own before any identifying data is collected.

## What can go wrong

- **Silence looks healthy.** The rules that read logs treat "no line" as "no problem". If
  nothing arrives, they go quiet. The check `ingesting` says so.
- **One lost source hides in the total.** The checks prove that logs arrive, not that those
  of a given pod do. Search for that pod.
- **Too many index fields.** Without the `VL-Stream-Fields` header, every attribute becomes
  one and the index explodes.
- **The store starts empty** if the claim named in `upstream/values.yaml`
  (`victoria-logs-data`) no longer matches the volume in the manifest.
- **A secret written to a log stays 90 days.** Stop it at the source, or in the collector.

## Not in code

- **The data** is on the Mac's share, in
  `/srv/studio/volumes/services/telemetry/victoria-logs/data`. The monthly snapshot is its
  only copy.
- **A crash loses up to a minute of lines.** The store writes to disk every 60 seconds
  instead of 5, to spare the share
  ([ADR-008](../../../../../docs/decisions/008-storage-on-orbstack-spends-fsyncs-not-bytes.md)).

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
