# VictoriaMetrics

The store of every number: memory, requests, errors, backup dates. It fetches most of them itself,
once a minute, and keeps them 30 days
([upstream](https://docs.victoriametrics.com/victoriametrics/)).

Read it in [Grafana](../grafana/README.md), with the PromQL language.

## Why it is here

Almost every dashboard, rule and check starts here. One program collects, stores and answers, in a
few hundred megabytes of memory. It replaced Prometheus, which used too much memory and wrote too
often to the Mac's shared folder
([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)).

## How it works

- **A unit asks to be measured.** It writes `scrape: /metrics` on an entry of `exposes`, with
  `victoria-metrics` in its `to`. The next reading includes it.
- **Applications can also push**, through the [collector](../otel-collector/README.md).
- **Once a minute is enough.** No panel reads finer, and every measure is a write to the disk.

**It has two doors**, because anyone who can write can also delete:

| Port | Accepts | For |
| --- | --- | --- |
| 8428 | everything | the collector and Grafana |
| 8427 | questions only | the prober and Studio OS |

A small proxy, vmauth, guards the second one.

## Its limits

- **It is reachable only inside the cluster.**
- **It deletes by age, never by size.** A size limit would shorten the 30 days without a word.
- **A unit that stops answering is not its problem.** The rule
  [`host-scrape-target-down`](../../../host/README.md#host-scrape-target-down) names it.
- **It has no nightly backup.** Losing history is accepted, going blind without knowing is not. The
  monthly snapshot is its only copy
  ([Data](../../../../../docs/concepts/data.md)).
- **It ignores the API server's own series.** There are 65,000, and nothing reads them.

## What can go wrong

- **The store starts empty** if the claim named in `upstream/values.yaml`, `victoria-metrics-data`,
  no longer matches the volume in the manifest.
- **A new collection setting has no effect.** It is read once, at start, unless
  `promscrape.configCheckInterval` is set. Without it, a deploy looked green while the old settings
  kept running.
- **A unit is counted twice, or not at all.** A pod with several ports would be read once per port, so
  the `keep_if_equal` rule keeps one. Do not remove its `if` guard: kube-state-metrics and
  node-exporter would disappear, with their dashboards.
- **A full disk makes it read-only.** New measures are refused, and every metric check goes stale
  within minutes.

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
