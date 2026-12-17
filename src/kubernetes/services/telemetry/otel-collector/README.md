# OpenTelemetry Collector

The provider of the `telemetry` contract: the one endpoint every application sends its
logs, metrics and traces to. It also tails every pod's log file on the node. It writes
the three Victoria stores, and one filtered stream of traces to Langfuse's cloud. It is
for every unit that emits a signal; nobody opens it.

## Why it is here

An application should know one address and no store. It writes `consumes: [telemetry]`
in its manifest and gets `OTEL_EXPORTER_OTLP_ENDPOINT` and the egress to reach it. The
stores can then change behind the collector without a line changing in any application,
which is what happened when the stack moved to the VictoriaMetrics family ([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)).

The same process tails `/var/log/pods`, so a third-party tool that knows nothing of
OTLP has its output stored like everything else.

## How it works

```mermaid
flowchart LR
  APP["applications<br/>OTLP 4318 http, 4317 grpc"] --> C
  PODS["/var/log/pods on the node"] -->|"file_log, offsets kept"| C
  C["otel-collector"]

  C -->|"remote write"| VM[("victoria-metrics")]
  C -->|"OTLP logs, two stream shapes"| VL[("victoria-logs")]
  C -->|"OTLP traces"| VT[("victoria-traces")]
  C -->|"prod chat spans only"| LF["Langfuse cloud"]

  VM -. "scrapes /metrics itself" .-> TARGETS["annotated pods"]
```

Five pipelines, each with a reason:

| Pipeline | From | To | What it does on the way |
| --- | --- | --- | --- |
| `metrics` | OTLP | VictoriaMetrics | every resource attribute becomes a label, so environments do not collide |
| `logs` | OTLP | VictoriaLogs | batches |
| `logs/pods` | the node's log files | VictoriaLogs | adds pod metadata, parses Traefik's access lines into fields, drops OpenPanel's environment dumps |
| `traces` | OTLP | VictoriaTraces | drops parentless client spans |
| `traces/langfuse` | OTLP | Langfuse | keeps the `chat` span of prod alone |

The collector is not the scraper: VictoriaMetrics discovers and scrapes `/metrics`
endpoints itself. The collector only receives what is pushed and what is tailed.

## Boundaries

- Ingest is open to every application namespace (`to: [applications]`) on the two OTLP
  ports alone. A service does not send here unless it is admitted.
- It writes the three stores and Langfuse, and reads pod and namespace metadata from
  the API server for the attributes it adds. Nothing else.
- It runs as root, read-only on `/var/log`, which the `host-access` policy admits for
  its ServiceAccount
  ([ADR-018](../../../../../docs/decisions/018-pod-security-baseline-is-enforced-by-default.md)).
- Its health endpoint says the process started, never that exports pass. Its checks
  read what actually reached the stores.

## What was rejected

- **A DaemonSet.** One node means one collector sees every log file, and the OTLP
  Service is backed by exactly one endpoint. A second node needs `mode: daemonset`.
- **A rolling update.** The read offsets are one bbolt file a single process holds;
  a surged pod dies on the lock and the deploy times out. The strategy is `Recreate`.
- **The chart's Kubernetes preset.** It injects `k8s_attributes` into every pipeline,
  the Langfuse one included, and labels every tailed line as the collector's own.
- **Alloy, and a scraper inside the collector.** One shipper, and the store scrapes
  ([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)).
- **Every span to Langfuse.** It bills per span, so it receives prod's `chat` spans.

## What can go wrong

- **It starts fine and ships nothing.** The image's own uid cannot open the files under
  `/var/log/pods`. Verify by content, not by readiness:
  `kubectl logs -n services-telemetry -l app.kubernetes.io/instance=otel-collector | grep -i 'permission denied'`.
- **A replay after downtime spikes memory.** `start_at: beginning` with stored offsets
  resumes from files still on disk. `memory_limiter` limits the catch-up.
- **A dropped `health_check` extension** fails the probes forever: lists replace when
  Helm values merge, so `service.extensions` names both extensions.
- **Secrets in logs.** openpanel-dashboard prints its whole environment on every server
  render (OpenPanel 2.3.0). The `filter/drop-env-dumps` processor keeps those lines out
  of the store; a new tool with the same habit needs its own filter.
- **Lost offsets** (a repave) cost one gap or one replay, nothing more.

## Not in code

- `LANGFUSE_BASIC_AUTH` is base64 of `pk:sk` of the Langfuse project, in
  `/services/telemetry/otel-collector`.
- The offsets live on the node at `/var/lib/studio/otelcol`, created by `roles/node_base`,
  off the Mac share and never backed up.
- The filter conditions DROP what they match: a condition is written for what leaves.

## Alerts

The collector owns no rule file. Two service checks say that signals still reach the
stores; two detail checks explain why not.

### exporting-metrics

Why: applications' own metrics reach the store through this exporter alone. At zero,
every application dashboard and every rule over an application metric goes blind while
the collector still reports ready.

Respond: read the collector's logs for export errors and check VictoriaMetrics answers.
Recovery is a sent-points rate above zero and fresh application series.

### exporting-logs

Why: every pod log passes here. Two rules of cli-proxy-api read logs and treat no data
as healthy, so silent log loss would hide a refused model credential.

Respond: grep the collector's logs for `permission denied` and export failures, then
check VictoriaLogs. Recovery is a recent line from the affected pod in the store.

### export-queue

Why: explains a coming loss. A queue over 80% full means a store is slow or down and the
collector will start dropping.

Respond: find which exporter's queue grows and look at that store's disk and readiness.

### export-failures

Why: explains missing data. Failed sends name the exporter that cannot write.

Respond: read the failing exporter's error in the collector's logs.
