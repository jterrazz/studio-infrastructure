# platform

Runs nothing. It carries the dashboards and alert rules of what no single service
owns: the node, the cluster and the ingress, in the Grafana folder
`Services/telemetry/platform`, and the
generic `platform / Workload` dashboard every unit's own links to.

## Why it is here

A dashboard is owned by the unit it describes; the platform as a whole is a unit too, so
its files follow the same rule (`telemetry/dashboards`, `telemetry/alerts`) instead of
living at the repository's root
([ADR-027](../../../../../docs/decisions/027-a-dashboard-answers-one-audience-and-its-identity-is-derived.md),
[ADR-033](../../../../../docs/decisions/033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)).

## Boundaries

- Its rules name their culprit (a certificate, a scrape target, a crash loop, a stale
  backup): a fact here is never also a check of another unit.
- Its uids are `platform-*`, its folder `Services/telemetry/platform`, derived like every unit's (ADR-041).
- The prober's one generic rule alerts on declared checks; these rules on the rest.
