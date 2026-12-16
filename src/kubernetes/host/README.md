# host

Runs nothing. It carries the dashboards and alert rules of what no single service
owns: the node, the cluster and the ingress, in the Grafana folder
`Host` (the host level, as Infisical's `/host`), and the
generic `Workload` dashboard (uid `host-workload`) every unit's own links to.

## Why it is here

A dashboard is owned by the unit it describes; the host as a whole is a unit too, so
its files follow the same rule (`telemetry/dashboards`, `telemetry/alerts`) instead of
living at the repository's root
([ADR-027](../../../docs/decisions/027-a-dashboard-answers-one-audience-and-its-identity-is-derived.md),
[ADR-033](../../../docs/decisions/033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)).

## Boundaries

- Its rules name their culprit (a certificate, a scrape target, a crash loop, a stale
  backup): a fact here is never also a check of another unit.
- Its name is `host`, the level it sits at: release, Record, dashboard uids `host-<kind>` and rule
  uids `host-<problem>` (all `platform*` until 2026-12-15); its folder `Host`, derived from its place in the tree like every unit's (ADR-041);
  its rule groups are its rules files: `node`, `workloads`, `certificates`, `backups`.
- It sits at the host level, not under a capability: the helmfile installs it as the release `host`
  in `services-telemetry`, Grafana's namespace, and runs nothing for it.
- The prober's one generic rule alerts on declared checks; these rules on the rest.

## Alerts

- **Disk and memory**. Compare VM root and Mac free space separately. Under
  ten percent free, protect the datastore first. Check growth and retention
  before removing anything. A three-day extrapolation below a quarter free
  is an early warning. Verify both mounts still report and usage stabilizes.
- **Workloads**. Check the named pod and container, previous logs, limits and
  events. A recent OOM can affect a sidecar alone. Confirm desired replicas
  return and restarts stop. A later exit may overwrite an OOM between scrapes.
  For Jobs check the terminal condition, owner and start time. A successful
  retry clears the symptom. Recreation can reset the observed age.
- **Scrapes and certificates**. Check the named endpoint or issuer challenge.
  Verify fresh samples or a new served chain. A removed target can disappear
  entirely, so compare the expected endpoints during Verify.
- **Backups**. Inspect the export timer, journal and completed index. Compare
  every eligible volume with exactly one primary archive plus its SQLite copies.
  Confirm the last run has no failures and the last success advances. Verify
  the monthly snapshot separately. Local success says nothing about offsite
  recovery. Missing samples call for checking the textfile collector first.
- **Public ingress**. Use the [journey objectives](../../../docs/reference/slo.md)
  to distinguish a missing counter from excess 5xx. Check the external result
  before attributing an outage to a release.
