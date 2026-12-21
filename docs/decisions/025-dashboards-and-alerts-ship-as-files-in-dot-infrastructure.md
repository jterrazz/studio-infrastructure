# ADR-025: Dashboards and alerts ship as files in `.infrastructure/`

**Status:** Superseded by [ADR-033](033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)
**Date:** 2026-10-25

## Context

Applications shipped their dashboards as `.infrastructure/dashboards/*.json` but
their alerts inline in `application.yaml`, because the deploy read only the
dashboards folder. The platform kept its dashboards under `services/grafana/`,
and had no alert at all on disks, crash loops, certificates or backups.

Two faults hid behind that. Every application's rule set `execErrState: OK`, so a
broken query stayed green. And the datasources were still called `prometheus`,
`loki` and `tempo` for VictoriaMetrics, VictoriaLogs and VictoriaTraces:
signews-api's log panels were written in LogQL against `loki`, and every one
failed to parse.

## Decision

Dashboards and alert rules are files with the same layout in every repository, and
one validation covers them all.

- **One layout.** Dashboards are `.infrastructure/dashboards/<name>.json`. Alert
  rule groups are `.infrastructure/alerts/<name>.yaml`, in Grafana's own format.
- **Two roads to the cluster.** In an application, `deploy-app` turns each file
  into a `spec.dashboards` or `spec.alerts` entry. The platform's files are in this
  repository's root `.infrastructure/`; `grafana-platform` renders them through the
  platform chart's `dashboards` and `alerts`.
- **One validation**, `common.alerts`, for both charts: an `apiVersion: 1`
  document, named groups, a unique uid of at most 40 characters, and never
  `execErrState: OK`. A bad file fails the render instead of Grafana's reload of
  every rule.
- **Datasources take their store's name**: `victoria-metrics`, `victoria-logs`,
  `victoria-traces`.
- **The platform's rules** watch the disks of the machine and the Mac, the node's
  memory, restarting containers, unavailable Deployments, scrape targets that
  stopped answering, certificate expiry and the backup's age, a time the backup
  writes for node-exporter. They reach Slack.

## Consequences

- Adding a dashboard or a rule is adding a file. Deleting the file deletes it,
  except for a rule: Grafana keeps it until a `deleteRules` file removes it (app
  chart README).
- The play copies `src/kubernetes` and `.infrastructure` with the repository's own
  layout, so the helmfile's relative paths hold on the node.

## Revisions

Revised 2026-10-25: a file is named by its kind and the chart derives each
dashboard's identity ([ADR-027](027-a-dashboard-answers-one-audience-and-its-identity-is-derived.md)).
