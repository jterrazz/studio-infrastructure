# ADR-005: Telemetry runs on the VictoriaMetrics family, with a separate pod log reader

**Status:** Accepted
**Date:** 2026-07-26

## Context

The first telemetry stack (2026-03-08) was Grafana with Prometheus, Loki and
Tempo, an OpenTelemetry collector and a separate log agent. It ran on one node,
short of memory, whose persistent volumes are on virtiofs, the folder shared with
the Mac.

Four stores and two shippers were many moving parts for one machine. Each store
had its own query language and its own storage engine to tune.

## Decision

Metrics, logs and traces go to three single-node stores of one family:
VictoriaMetrics, VictoriaLogs and VictoriaTraces. Grafana reads all three. Two
OpenTelemetry deployments feed them: one receives what applications send, and one,
`node-logs`, alone reads pod and audit files from the host.

### The log reader

- **One Deployment reads every pod log**, because there is one node. Before a
  second node, switch it to `mode: daemonset` and add
  `filter.node_from_env_var: K8S_NODE_NAME` to `k8s_attributes`. Otherwise one
  node's logs would silently disappear.
- **It stops before its successor starts** (`Recreate`). Its read offsets are in
  one bbolt file that a single process can hold. A second pod dies at startup
  (exit 2, right after "Starting stanza receiver"), the old one is never drained,
  and the deploy times out on a correct change. One replica and one lock leave no
  way to restart without a gap in reading.
- **It runs as root, read-only on `/var/log`.** containerd creates those files
  for root, and the image's own user, 10001, cannot open them. A collector that
  starts well and ships nothing is the worst failure here. After tightening
  anything, verify by content:
  `kubectl logs -n agents-node-logs deploy/node-logs | grep -i 'permission denied'`.
- **Its offsets are on the node's own disk** (`/var/lib/studio/otelcol`). An
  emptyDir is deleted with the pod, which every `helm upgrade` does.
  `/srv/studio/volumes` would put bbolt on virtiofs for data worth nothing after a
  rebuild; losing it costs one gap.
- **`start_at: beginning` is safe only with those offsets**, which limit it to
  files never seen. `end` would silently drop every line written while the
  collector was down.
- **It reads `/var/log/pods/*/*/*.log`**, never `/var/log/containers`. The
  `container` operator finds the pod, namespace and container by parsing that
  path, and knows no other layout.
- **It matches a log to its pod by `k8s.pod.uid` alone.** The chart's preset ends
  with `from: connection`, which would label every line as the collector's own.
  The preset would also add the processor to the audit pipeline, where it does not
  belong, so it is not used.
- **In the chart's values, lists replace and maps merge.** Keep `health_check`
  beside `file_storage` in `service.extensions`, or the probes stop working.

### The OTLP receiver

- **It keeps every span it receives.** Applications skip their health routes
  themselves. Manual client spans also describe background work and failed
  attempts. The collector filters attributes and events before storing them.
- **Component names use underscores** (`k8s_attributes`, `otlp_http`,
  `prometheus_remote_write`, `file_log`), the official spelling since Collector
  0.149. The old names still load, as deprecated aliases.

### The metrics store

- **Metrics arrive two ways on port 8428.** VictoriaMetrics scrapes targets with
  a configuration that reproduces the default jobs of
  prometheus-community/prometheus 29.19.0, minus three unused parts: the blackbox
  `kubernetes-services` probe, the disabled pushgateway and the two `-slow` jobs.
  The collector also writes to `/api/v1/write`, kept rather than OTLP because the
  wire format and labels do not change.
- **`resource_to_telemetry_conversion` keeps environments apart.** It promotes
  `service.name` and `deployment.environment` to labels. Without it, an
  application's prod, next and staging series collide.
- **Scraping is every minute**, not the chart's 15 seconds. No panel reads finer,
  and each sample is a write to virtiofs. Memory follows the number of active
  series, not the rate.
- **No control-plane series.** k3s is one binary, so the kubelet's `/metrics`
  also serves the API server's registry. Two jobs stored the same 65,000 series
  (`apiserver_*`, `etcd_*`, `workqueue_*`, `rest_client_*`), 80% of everything,
  read by no panel or rule. The API server job is gone, and the kubelet job keeps
  `kubelet_*` alone.
- **A service with several ports yields one target per port.** A `keep_if_equal`
  rule removes the duplicates, since the regular expressions here (RE2) have no
  backreferences. Its `if` guard matters: kube-state-metrics and
  node-exporter set no `prometheus.io/port`, and without the guard the rule drops
  both, and with them both dashboards.
- **Targets are found by annotation**, so these releases install in any order.

### The log and trace stores

- **Log streams are fixed by a header.** `VL-Stream-Fields` on the pod-log
  exporter names four: namespace, pod, container and `app`. Left open, every
  attribute counts, `k8s.pod.uid` and the node included, and too many streams are
  the one way to make a small log store miserable. Application logs keep the
  default, a small and meaningful set: that is why there are two exporters. The
  query language is LogsQL, not LogQL.
- **VictoriaTraces is accepted at version 0.x.** No production traffic depends on
  trace history, the one signal this cluster can afford to lose. The two other
  stores, at 1.x, get no such tolerance.
- **Its write path is not standard.** The exporter sets `traces_endpoint` (and
  `logs_endpoint` for VictoriaLogs), never `endpoint`, which would append
  `/v1/traces`. Grafana reads it through the Jaeger API at `/select/jaeger`, the
  documented and stable surface.
- **Traces end after 30 days, or earlier under disk pressure.** They keep chat
  content, so the store has its own byte budget. Logs stay 90 days. Metrics have
  no byte limit.

### Their volumes

- **Each store mounts the claim its `<name>-manifest` release creates**, named in
  `existingClaim: <name>-data`. Unset, the chart provisions a new volume and
  starts empty.
- **Logs and traces run with `runAsUser: 0`**, because the charts' fsGroup does
  not apply to a host directory and they must write a new one.
- **Memory requests are small on purpose.** The caches are sized from
  `-memory.allowedPercent` of the limit, not of the request.

### Grafana

- **The datasource uids are frozen**: `victoria-metrics`, `victoria-logs` and
  `victoria-traces`. Every dashboard and alert rule refers to one. A fourth,
  `victoria-spans`, reads the trace store through LogsQL.
- **An alert rule lives with the unit that emits the metric.** The manifest chart
  turns each file of `telemetry/alerts/` into a ConfigMap labelled
  `grafana_alert=1`, which a sidecar picks up from any namespace
  ([ADR-033](033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)).
  This repository applies no application's rules: such a rule would outlive the
  application it watches.
- **VictoriaLogs needs a plugin**, signed and served by Grafana's catalog, which
  installs at every pod start with no exception for unsigned plugins. Metrics and
  traces need none.

## Consequences

- The log reader can restart without interrupting what applications send.
- The single node is written into the log reader's mode. A second node is a
  migration, not a change of scale.
- How often these stores flush to disk is decided in
  [ADR-008](008-storage-on-orbstack-spends-fsyncs-not-bytes.md).
- A VictoriaTraces upgrade may lose the trace history. That is accepted.
- Compute the node's CPU as a ratio of summed mode rates, never as an `avg` over
  CPUs. OrbStack's added virtual CPUs advance less than a second per second: the
  average read 38% while the node used 0.7 cores, about 10% (2026-10-25).

## Revisions

Revised 2026-12-19. Bound trace storage and retain all instrumented operations.

Revised 2026-12-19. [ADR-051](051-traces-stay-local.md) replaces the cloud export.

Revised 2026-12-18 for the split between the host log reader in
`agents-node-logs` and the OTLP receiver in `telemetry-otel-collector`.

Revised 2026-12-15: each store's volume is its unit's `storage`, rendered by `<name>-manifest` ([ADR-033](033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)).

Revised 2026-10-25: the control plane's series are no longer scraped.

Written 2026-10-24 from the comments in `src/kubernetes/services/{otel-collector,
victoria-*,grafana,kube-state-metrics}/` (commit 5093096 and its follow-ups
30c461e and 61be749) that this record replaces.
