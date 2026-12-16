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
  in `platform-telemetry`, Grafana's namespace, and runs nothing for it.
- The prober's one generic rule alerts on declared checks; these rules on the rest.
