# platform

Runs nothing. It carries the dashboards and alert rules of what no single service
owns: the node, the cluster and the ingress, in the Grafana folder `platform`, and the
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
- Its uids are `platform-*`, its folder `platform`.
- The prober (since 2026-12-15) alerts on the units' checks; these rules on the facts no
  unit owns.

## Not in code

- The folder kept the name `studio-infrastructure` before the restructure; alert rules
  moved folder at the cutover, which restarted their firing state.
