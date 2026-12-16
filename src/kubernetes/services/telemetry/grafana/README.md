# Grafana

`grafana.internal.jterrazz.com`: every unit's dashboards and alert rules, read from
VictoriaMetrics, VictoriaLogs and VictoriaTraces, with notifications to Slack through
the relay `studio-alerts`.

## Why it is here

One place to look and one place that alerts. It stores no telemetry of its own; its
dashboards and rules are files in each unit's `telemetry/` folder, provisioned by the
chart, so a rebuilt Grafana loses logins and history only
([ADR-013](../../../../../docs/decisions/013-grafana-gets-768mi-and-configmap-only-reach.md),
[ADR-027](../../../../../docs/decisions/027-a-dashboard-answers-one-audience-and-its-identity-is-derived.md),
[ADR-028](../../../../../docs/decisions/028-an-alert-is-one-slack-message-that-resolves-in-place.md)).

## Boundaries

- It reads dashboards and rules from labelled ConfigMaps of every namespace, through its
  two sidecars, and nothing else of the cluster.
- It owns no dashboard: each unit owns its own; the platform's are `host/` (the unit `platform`).
  A rule changed in the UI is overwritten by the next deploy.
- It alerts on what the platform's rules and the prober's generic rule say; it knows no
  unit by name in that rule.
- It cannot report that notifications themselves are down: that alert takes the same road.

## Not in code

- The database migrates on first boot of a new version, irreversibly: a rollback is a
  data restore. It lives in the VM (`/var/lib/studio/volumes/services/telemetry/grafana/data`), off virtiofs.
- The admin password is read by the deploy from `/services/telemetry/grafana`; the Slack
  webhook, optional, is rendered into the contact point by the Infisical operator.
- Folders are nested and mirror the tree: `Services/<capability>/<service>`,
  `Applications/<app>`, created by title from the paths the chart derives
  ([ADR-041](../../../../../docs/decisions/041-grafana-folders-mirror-the-tree-and-are-derived.md)).
- A rule removed from a file stays in Grafana's database until a `deleteRules` file
  deletes it; `roles/releases` does that after each deploy, merges twin folders (a
  twin holding dashboards or rules is left and named) and removes every emptied folder.
  The script runs in `grafana-sc-alerts` beside the rule files in `FOLDER`. It calls
  Grafana on localhost with `GRAFANA_API_USERNAME` and `GRAFANA_API_PASSWORD`, which
  the chart reads from the Grafana Secret.
- Grafana calls the relay on port 8080. With the optional webhook configured,
  alerts for the relay's production namespace go straight to Slack. Helmfile
  hashes the contact template into the pod annotations so a policy or URL
  change replaces the pod and refreshes the subPath mount. Rotating only
  the webhook in Infisical still takes effect at the next restart.

## Alerts

Compare active rule UIDs with the delivered ConfigMaps, the sidecar files and
scheduler lag. Check datasource health and notification failures before resending.
Verify the latest external heartbeat and a genuine delivery. A heartbeat alone
cannot prove a Slack write.
