# Grafana

The one place the estate is looked at and the one engine that alerts on it:
`https://grafana.internal.jterrazz.com`, on the tailnet. It reads the three Victoria
stores, shows every unit's dashboards and evaluates every unit's alert rules, then hands
each notification to the relay `studio-alerts`, which posts to Slack. It is for the
founder and his agents; no application calls it.

## Why it is here

A unit ships its dashboards and rules as files beside its manifest, and something has to
load them, draw them and evaluate them. Grafana does the three, and stores nothing that
matters: the telemetry is in the stores, the dashboards and rules are in git, so a
rebuilt Grafana loses logins, preferences and alert history only
([ADR-013](../../../../../docs/decisions/013-grafana-gets-768mi-and-configmap-only-reach.md),
[ADR-025](../../../../../docs/decisions/025-dashboards-and-alerts-ship-as-files-in-dot-infrastructure.md)).

Alerting lives here rather than in a separate rule engine because one node does not
need two: the rules sit next to the panels that show the same query, and a notification
links to its panel
([ADR-028](../../../../../docs/decisions/028-an-alert-is-one-slack-message-that-resolves-in-place.md)).

## How it works

```mermaid
flowchart LR
  U["a unit's telemetry/<br/>dashboards and alerts"] -->|"charts/manifest"| CM["labelled ConfigMaps<br/>in the unit's namespace"]
  CM -->|"watched through the API server"| SC["sidecars<br/>dashboards, alerts, datasources"]
  SC -->|"files, one directory per folder"| G["Grafana"]

  VM[("victoria-metrics")] --> G
  VL[("victoria-logs")] --> G
  VT[("victoria-traces")] --> G

  G -->|"webhook, port 8080"| R["studio-alerts"]
  R --> S["Slack"]
```

- **Provisioning.** The chart turns each file of a unit's `telemetry/` into a ConfigMap
  labelled for Grafana. Two sidecars watch ConfigMaps in every namespace and write them
  where Grafana's provisioners read. Nothing is clicked together in the UI: a rule or
  dashboard edited there is overwritten by the next deploy.
- **Folders.** Each ConfigMap carries the path the chart derives from the unit's place
  in the tree: `Host`, `Services/<capability>/<service>` or `Applications/<app>`. The
  sidecar writes the file into that directory and Grafana makes one nested folder per
  directory, for dashboards and rule groups alike
  ([ADR-041](../../../../../docs/decisions/041-grafana-folders-mirror-the-tree-and-are-derived.md)).
- **Datasources.** Three, named by the store's own name and uid (`victoria-metrics`,
  `victoria-logs`, `victoria-traces`), so nobody writes a query against a uid called
  `loki`. The VictoriaLogs plugin installs from grafana.com at every pod start.
- **Notifications.** One contact point, the relay's webhook, grouped by folder and
  alert name. The relay keeps one Slack message per incident and resolves it in place.
- **The cleanup hook.** `hooks/folders.py` runs inside the alerts sidecar after each
  deploy (`roles/releases`). It deletes rules no file provides any more, merges twin
  folders of one title, and removes emptied folders. It never deletes a dashboard.

## Boundaries

- It reads ConfigMaps and nothing else of the cluster: the upstream chart's ClusterRole
  reads every Secret, so it is replaced by `grafana-sidecar-configmaps`
  ([ADR-013](../../../../../docs/decisions/013-grafana-gets-768mi-and-configmap-only-reach.md)).
- It owns no dashboard and no rule. Each unit owns its own; what belongs to no service
  is the host unit's, in `Host`.
- It knows no unit by name. The prober's one generic rule fires per failing service
  check by its labels ([Health](../../../../../docs/concepts/health.md)).
- It cannot announce its own death, nor the relay's. That is the job of the external
  heartbeat ([Alerting](../../../../../docs/concepts/alerting.md)).

## What was rejected

- **A dashboard or rule kept in Grafana's database.** It would be the one piece of
  configuration outside git, lost at a repave and invisible to review.
- **A flat folder per unit.** Before 2026-12-15 folders were flat and named by hand;
  the same tree as the repository, Infisical and the namespaces is now derived, so a
  unit that moves takes its folder with it.
- **Unit names repeated in titles.** Dashboard titles, rule groups and rule titles no
  longer carry the unit: the folder says it, and Slack shows the folder.
- **Quiet hours.** Rules evaluate and notify at every hour; presence is not modelled
  ([ADR-044](../../../../../docs/decisions/044-only-actionable-service-failures-notify.md)).

## What can go wrong

- **A rollback is a data restore.** `grafana.db` migrates on the first boot of a new
  version, irreversibly. Keep a copy of the data directory before a major.
- **Memory.** Under about 512Mi Grafana spirals in direct reclaim at its CPU cap; the
  limit is 768Mi and the five preinstalled apps are disabled. Never use
  `preinstall_disabled`: it also skips the VictoriaLogs plugin, and every log panel and
  log rule then errors "plugin not registered" (2026-10-26).
- **A rolled pod fails its migration** on `SQLITE_BUSY` behind the running one unless
  the database is in WAL mode, which `upstream/values.yaml` sets.
- **Twin folders on a fresh database.** The dashboard and alert provisioners race into
  two folders of one title (2026-10-26 repave); the cleanup hook merges them.
- **A removed rule keeps evaluating** until the hook deletes it: provisioning alone
  never removes what a file stopped providing.
- **A chart major can rename the sidecar's credentials.** Chart 15 exposes them as
  `GRAFANA_API_USERNAME` and `GRAFANA_API_PASSWORD`; the hook failed the deploy until
  it read those names (2026-12-16).
- **A new webhook lands at the next restart**: the contact point is a `subPath` mount,
  which does not follow a Secret update.

## Not in code

- The data directory is in the VM, `/var/lib/studio/volumes/services/telemetry/grafana/data`,
  off the Mac share: SQLite over virtiofs pays an fsync tax
  ([ADR-008](../../../../../docs/decisions/008-storage-on-orbstack-spends-fsyncs-not-bytes.md)).
  A repave therefore resets logins and alert history, by design.
- The admin login and the contact point are rendered by the Infisical operator into
  `grafana-secrets` from `/services/telemetry/grafana`, never by Helm, so no release
  stores a credential.
- `SLACK_WEBHOOK_URL`, when present in that folder, adds a second contact point that
  goes straight to Slack for alerts about the relay's own namespace. It is a fallback
  that shares the cluster's DNS and Slack with what it backs up; retiring it waits on
  48 hours of proven external heartbeat. The running matcher still named
  `studio-alerts` on 2026-12-16. Check it against `studio-alerts-prod` after
  restart ([rollout status](../../../../../docs/guides/connect-alert-monitors.md#rollout-status)).
- `tests/engine.py` (`make test-alert-engine`) provisions the real rule files into a
  real Grafana in a container and checks evaluation and webhook delivery against
  `tests/receiver.py`. `tests/grafana-folders.test.sh` proves the cleanup hook.

## Alerts

Grafana owns no rule file. Its checks say whether the alerting engine itself can be
trusted; a failure here means other alerts may be missing, so treat it before them.

### ui-answers

Why: `/api/health` answers 503 when Grafana's database does not, which `/healthz` would
not notice. Without the database no rule evaluates and no dashboard loads.

Respond: read the Grafana pod's logs for a migration or SQLite error and check the data
volume. Recovery is `database: ok` and a dashboard that opens.

### rules-loaded

Why: a Grafana with zero active rules is green and silent. A sidecar that was evicted or
lost its API access provisions nothing, and no other signal says so.

Respond: compare the rule ConfigMaps in the cluster with the files in the alerts
sidecar, then restart the pod. Recovery is the active rule count back at its usual value.

### notifications-delivered

Why: a failed notification is an alert nobody received. On 2026-12-15 two of three were
lost to a DNS fault that had lasted since 2026-11-24. This check cannot report its own
road being down; the external heartbeat covers that.

Respond: read the relay's logs for `Alert not relayed`, then test DNS from a pod.
Recovery is a real alert arriving in Slack, not only the counter going flat.

### rules-evaluate

Why: explains a missing alert. An evaluation failure means a rule could not read its
datasource, which Grafana also reports as an `Error` state for that rule.

Respond: open the failing rule in Grafana and run its query against the store.

### scheduler-on-time

Why: explains late alerts. A scheduler more than a minute behind means rules evaluate
late, usually because Grafana is starved of CPU or memory.

Respond: read Grafana's memory and CPU on the `Workload` dashboard before restarting it.
