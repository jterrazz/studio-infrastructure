# VictoriaMetrics

The store of every metric, kept 30 days, and the collector that fetches them. Almost every
dashboard, alert rule and metric check reads it.

It has no page of its own. Read it in Grafana, with the PromQL language
([upstream](https://docs.victoriametrics.com/victoriametrics/)).

## Why it is here

One program collects, stores and answers queries, and holds the whole estate in a few
hundred megabytes of memory. It replaced a Prometheus that used too much memory, and wrote
too often for a VM whose disk is a share of the Mac
([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)).

## How it works

```mermaid
flowchart LR
  T["pods that declare scrape"] -->|"every minute"| S[("victoria-metrics<br/>30 days")]
  K["kubelet and cAdvisor"] -->|"every minute"| S
  C["otel-collector"] -->|"writes, 8428"| S

  S -->|"8428, everything"| G["Grafana"]
  S --> A["vmauth<br/>8427, queries only"]
  A --> P["studio-prober"]
  A --> O["studio-os"]
```

- **A unit agrees to be measured.** It writes `scrape: /metrics` on an entry of `exposes`
  whose `to` names `victoria-metrics`. The chart marks the pods and opens the flow. Targets
  are found while running, so this unit may call anywhere. Each namespace guards its own
  door.
- **Two doors.** Port 8428 accepts queries, writes and deletions with no key, so only the
  collector and Grafana may use it. On port 8427, a small proxy called vmauth passes queries
  and refuses the rest. The prober and Studio OS read there.
- **One measure per minute.** No panel reads finer, and each one is a write to the Mac's
  share
  ([ADR-008](../../../../../docs/decisions/008-storage-on-orbstack-spends-fsyncs-not-bytes.md)).
- **No series about the Kubernetes API server.** k3s mixes 65,000 of them with the kubelet's,
  and nothing reads them. Only `kubelet_*` is kept from that page.

## Boundaries

- **It is reachable from inside the cluster alone.** It has no hostname.
- **It deletes by age only.** A limit in size would shorten the 30 days without a word.
- **A target that stops answering is not its problem.** The rule
  [`host-scrape-target-down`](../../../host/README.md#host-scrape-target-down) names it.

## What was rejected

- **Prometheus.** It is heavier, and needs a separate receiver for what is pushed.
- **OTLP between the collector and the store.** It brings nothing that the present protocol,
  remote write, does not.
- **A measure every 15 seconds.** Four times the writes, for no reader.
- **Readers on the writing port.** Until vmauth existed, any reader could delete series.
- **A nightly export** (`backup: none`). Losing the history is accepted. Going blind without
  knowing it is not, and the checks are there for that.

## What can go wrong

- **A new scrape setting has no effect.** The store reads its settings once, at start,
  unless `promscrape.configCheckInterval` is set. The deploy looked green while the old jobs
  kept running (25 October 2026).
- **A target is counted twice, or not at all.** A pod with several ports would give one
  target per port, so the `keep_if_equal` rule keeps one. Do not remove its `if` guard:
  kube-state-metrics and node-exporter would disappear, with their dashboards.
- **The store starts empty** if the claim named in `upstream/values.yaml`
  (`victoria-metrics-data`) no longer matches the volume in the manifest.
- **A full disk makes it read-only.** New measures are refused, and every metric check goes
  stale within minutes.

## Not in code

- **The data** is on the Mac's share, in
  `/srv/studio/volumes/services/telemetry/victoria-metrics/data`. It survives a rebuild of the
  VM. The monthly snapshot is its only copy.
- **Its memory limit has room to spare.** It used about 320Mi for 20,000 samples a minute on
  25 October 2026. The rest is for merges.
- **30 days is a choice.** 13 months would show yearly trends, and cost disk.

## Alerts

When this store is down, every metric check of the estate fails with it. Treat it first.

### answers

Why: the prober and Studio OS cannot read any metric. Many checks across the estate fail at once, for this one cause.

Respond: check the pod, its disk and the vmauth container. Recovered when port 8427 answers
on `/api/v1/status/buildinfo` and the metric checks turn green together.

### ingesting

Why: the store answers but takes no new measure. Dashboards look plausible, and every rule is judging the past.

Respond: check the free disk and the read-only flag before restarting anything. Recovered when
rows are being inserted and a dashboard shows a fresh point.

### storage-writable

Why: the disk is nearly full, so the store has stopped accepting measures. Dashboards and rules are about to go blind.

Respond: free space on the Mac. Recovered when the read-only flag clears, which it does by
itself.
