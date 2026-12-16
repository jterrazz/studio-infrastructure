# VictoriaMetrics

The metrics store, kept 30 days, and the scraper of every pod that consents to it. It
answers inside the cluster alone: writers and Grafana on port 8428, read-only readers
on port 8427. It is what every metric check, every dashboard and most alert rules read.

## Why it is here

One binary scrapes and stores, speaks PromQL, and holds the whole estate's series in a
few hundred megabytes on one node ([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)). It replaced a Prometheus whose memory and
write pattern did not fit a single VM whose disk is a share of the Mac.

## How it works

```mermaid
flowchart LR
  T["pods and Services annotated<br/>prometheus.io/scrape"] -->|"scraped every 1m"| S
  K["kubelet and cAdvisor"] -->|"scraped"| S
  C["otel-collector"] -->|"remote write, 8428"| S
  S[("victoria-metrics<br/>30 days")]

  S -->|"8428, full API"| G["Grafana"]
  S --> A["vmauth sidecar<br/>8427, query paths only"]
  A --> P["studio-prober"]
  A --> O["studio-os"]
```

- **Scrape by consent.** A unit writes `scrape: /metrics` on an `exposes` entry whose
  `to` names `victoria-metrics`; the chart annotates the pods and opens the flow. The
  targets are discovered at runtime, so this unit's egress is `anywhere` and each
  namespace guards its own ingress.
- **Two doors.** Port 8428 takes queries, writes and deletions with no key, so only the
  collector and Grafana are admitted to it. A vmauth container beside the store listens
  on 8427 and forwards the query API alone; an import, a write or a deletion there
  answers 4xx. The prober and Studio OS read through that door.
- **One minute resolution.** No panel reads finer, and each sample is a write to the
  Mac share
  ([ADR-008](../../../../../docs/decisions/008-storage-on-orbstack-spends-fsyncs-not-bytes.md)).
- **No control plane series.** k3s is one binary, so the kubelet's endpoint also serves
  the API server's registry: 65 000 series read by nothing. The kubelet job keeps
  `kubelet_*` alone and the API server job is gone.

## Boundaries

- Reached inside the cluster alone; it has no hostname.
- It stores what it is given and deletes by age only. A disk cap would silently clip
  the window, so there is none.
- A down scrape target is the rule `host-scrape-target-down`, which names the target.
  It is not a check of this unit.

## What was rejected

- **Prometheus.** Heavier on one node, and a separate remote-write receiver to run.
- **OTLP for metrics into the store.** Remote write changes nothing in the wire format
  or the label semantics, so it stayed.
- **A 15 second scrape.** Four times the writes for no reader.
- **Readers on the write port.** Until the vmauth door existed, every admitted reader
  could delete series.
- **Nightly export.** Telemetry is disposable: `backup: none`. Losing the history is
  accepted; being blind without knowing it is not, which is what the checks are for.

## What can go wrong

- **A scrape change deploys green and the old jobs keep running.** The store reads its
  scrape config once unless `promscrape.configCheckInterval` is set (2026-10-25).
- **Duplicate targets.** A multi-port pod or Service yields one target per port; the
  `keep_if_equal` relabel dedups them and its `if` guard is load-bearing: without it
  the kube-state-metrics and node-exporter targets disappear, with both dashboards.
- **The store starts empty** if the claim name in `upstream/values.yaml`
  (`victoria-metrics-data`) and the volume in the manifest stop agreeing.
- **A full disk turns it read-only.** New samples are refused and every metric check
  goes stale within minutes.

## Not in code

- The data is on the Mac share, `/srv/studio/volumes/services/telemetry/victoria-metrics/data`,
  so it survives a repave. The monthly snapshot is its only copy.
- The working set was about 320Mi at 20 000 samples per scrape (2026-10-25); the limit
  leaves room for a merge.
- 30 days is a choice, not a limit: 13 months would give yearly trends at the cost of
  disk.

## Alerts

This unit owns no rule file. When it is down, every metric check of the estate fails
together: treat this one first.

### answers

Why: the prober's metric checks and Studio OS read through the query door. If the store
does not answer, half the checks of the estate fail at once for one cause.

Respond: check the pod, its disk and the vmauth container. Recovery is a build info
answer on port 8427 and metric checks turning green together.

### ingesting

Why: a store that answers but takes no new rows serves frozen data: dashboards look
plausible and every threshold rule reads the past.

Respond: check free disk and the read-only flag before restarting anything. Recovery is
an insert rate above zero and a fresh sample on any dashboard.

### storage-writable

Why: explains a stopped ingest. The store turns read-only when its disk is nearly full.

Respond: free disk on the Mac, then confirm the flag clears by itself.
