# VictoriaMetrics

The metrics store, kept 30 days, and the scraper of every pod that consents to it
(`scrape:` on an `exposes` entry whose `to` names `victoria-metrics`).

## Why it is here

One binary for scrape and storage, PromQL-compatible, light on one node
([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)).

## Boundaries

- Reached inside the cluster alone, by Grafana, the collector, the prober and the portal.
- **Its port takes writes and deletions as well as queries, with no key**: every reader
  admitted could delete series. A read-only door (vmauth) is open work.
- It scrapes what is discovered at runtime, so its egress is `anywhere`; each namespace
  guards its own ingress.
- A down target is the rule `platform-scrape-target-down`, not a check.

## Not in code

- `upstream/values.yaml` mounts `victoria-metrics-data` by name: renaming either
  starts the store empty.
- `backup: none`: the monthly cold snapshot is the only copy.

## Alerts

Check the query path, ingestion rate and read-only state. Inspect disk space
before restarting anything. Verify recent samples, rule evaluation and a fresh
external heartbeat.
