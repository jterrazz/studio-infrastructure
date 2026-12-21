# Grafana

The screen of the estate and its alert engine, at
[grafana.internal.jterrazz.com](https://grafana.internal.jterrazz.com). It draws
every unit's dashboards, evaluates every unit's alert rules, and hands each alert to
the relay that writes to Slack.

The founder and their agents use it ([upstream](https://grafana.com/oss/grafana/)).
No application calls it.

## Why it is here

Each unit keeps its dashboards and rules as files beside its manifest. Something must
load them, draw them and evaluate them. Grafana does all three
([ADR-025](../../../../../docs/decisions/025-dashboards-and-alerts-ship-as-files-in-dot-infrastructure.md)).

It holds nothing precious. The measures are in the Victoria stores and the files are
in git. A rebuilt Grafana loses only logins, preferences and alert history.

Rules live here because one node does not need a second engine. An alert can then link
to the panel that shows the same query
([ADR-028](../../../../../docs/decisions/028-an-alert-is-one-slack-message-that-resolves-in-place.md)).

## How it works

```mermaid
flowchart LR
  U["a unit's telemetry/<br/>dashboards and alerts"] -->|"manifest chart"| CM["labelled ConfigMaps"]
  CM --> SC["sidecars"]
  SC -->|"files, one directory per folder"| G["Grafana"]

  VM[("victoria-metrics")] --> G
  VL[("victoria-logs")] --> G
  VT[("victoria-traces")] --> G

  G -->|"webhook"| R["studio-alerts"]
  R --> S["Slack"]
```

- **Loading.** The chart turns each file of `telemetry/` into a ConfigMap. Two
  sidecars, small containers beside Grafana, watch every namespace and copy those
  files where Grafana reads them. A change made in the interface is overwritten: edit
  the file.
- **Folders.** They follow the repository: `Host`, `Services/<capability>/<service>`
  or `Applications/<app>`
  ([ADR-041](../../../../../docs/decisions/041-grafana-folders-mirror-the-tree-and-are-derived.md)).
- **From a log to its trace.** In Explore, choose **View trace** on a log that has a
  `trace_id`. On the trace, **Related logs** shows the same request in every service.
- **Two ways to read traces.** The Jaeger datasource opens one trace. `victoria-spans`
  reads the same store with LogsQL, for the tables of slow and failed traces.
- **Notifications.** Alerts are grouped by folder and name. The relay keeps one Slack
  message per incident and turns it green at the end.
- **Cleaning.** Grafana never removes what a file stopped providing.
  `hooks/folders.py` does it after each deploy: it deletes orphan rules, merges twin
  folders and removes empty ones. It never deletes a dashboard.

## Boundaries

- **It reads ConfigMaps and nothing else in the cluster.** The upstream chart would let
  it read every Secret, so its role is replaced
  ([ADR-013](../../../../../docs/decisions/013-grafana-gets-768mi-and-configmap-only-reach.md)).
- **It owns one rule**, the watchdog below. Each unit owns its own, and
  [host](../../../host/README.md) owns the shared ones.
- **It names no unit.** One generic rule covers every failing
  [check](../../../../../docs/concepts/health.md), whatever its unit.
- **It cannot announce its own death**, nor the relay's. An external heartbeat does
  ([Alerting](../../../../../docs/concepts/alerting.md)).

## What was rejected

- **A dashboard or a rule kept in Grafana's database.** It would escape review and
  disappear with the VM.
- **Folders named by hand.** Until 15 December 2026 they were flat and drifted from the
  repository. A unit that moves now takes its folder with it.
- **The unit's name in every title.** The folder already says it, and Slack shows the
  folder.
- **Quiet hours.** Alerts leave at any hour
  ([ADR-044](../../../../../docs/decisions/044-only-actionable-service-failures-notify.md)).

## What can go wrong

- **An upgrade cannot be undone.** A new version changes the database at its first
  start. Before a major version, copy the data directory: going back means restoring it.
- **Too little memory freezes it.** Under about 512Mi it spends its time reclaiming
  memory. The limit is 768Mi, and five preinstalled apps are disabled.
- **`preinstall_disabled` breaks every log panel and log rule.** It also skips the
  VictoriaLogs plugin (26 October 2026). Use `disable_plugins`.
- **A new pod fails on `SQLITE_BUSY`** while the old one still runs, unless the database
  is in WAL mode. `upstream/values.yaml.gotmpl` sets it.
- **A new database can hold twin folders.** Dashboards and rules are loaded in parallel
  and each creates its own. The cleaning hook merges them.
- **A new major of the chart can rename the sidecar's credentials.** Chart 15 did, and
  the hook failed the deploy (16 December 2026). It now reads `GRAFANA_API_USERNAME` and
  `GRAFANA_API_PASSWORD`.
- **The contact point file is read at start.** A change to it restarts the pod. After
  the rollout, check which contact points are loaded.

## Not in code

- **The data** is on the VM's own disk, in
  `/var/lib/studio/volumes/services/telemetry/grafana/data`. SQLite is slow on the
  Mac's share
  ([ADR-008](../../../../../docs/decisions/008-storage-on-orbstack-spends-fsyncs-not-bytes.md)).
  Rebuilding the VM therefore resets logins and alert history, on purpose.
- **The admin login and the contact points** come from
  `/services/telemetry/grafana`. The Infisical operator writes them into
  `grafana-secrets`, so no Helm release holds a credential.
- **Both contact points go to the relay.** One carries incidents, the other only the
  watchdog ([what is connected](../../../../../docs/guides/connect-alert-monitors.md#what-is-connected)).
- **Two tests use a real Grafana in a container** (`make test`). `tests/engine.py` loads
  the real rules and checks that they evaluate and reach `tests/receiver.py`.
  `tests/grafana-folders.test.sh` proves the cleaning hook.

## Alerts

### grafana-watchdog

Why: this rule always fires, on purpose. Its signal keeps the external heartbeat alive while the prober runs and Slack accepts messages. If it stops, real alerts may reach nobody.

Respond: check the time of the prober's last cycle, then the failed deliveries of the
last 25 minutes. Recovered when the relay's log shows a new accepted heartbeat. This rule
never writes to Slack.

### ui-answers

Why: Grafana or its database does not answer. No rule is evaluated and no dashboard opens, so the founder has lost both the screen and the alerts.

Respond: read the pod's log for a migration or SQLite error, then check the data volume.
Recovered when `/api/health` says `database: ok` and a dashboard opens. `/healthz` proves
less: it ignores the database.

### rules-loaded

Why: Grafana runs with no active rule, so nothing can alert while everything looks green. The sidecar that loads the rules was probably evicted, or lost its access to the API.

Respond: compare the rule ConfigMaps in the cluster with the files in the alerts sidecar,
then restart the pod. Recovered when the number of active rules is back to normal.

### notifications-delivered

Why: an alert was sent and nobody received it. On 15 December 2026 two out of three were lost to a DNS fault that had lasted three weeks. If the road itself is down, only the external heartbeat can say so.

Respond: search the relay's log for `Alert not relayed`, then test DNS from a pod.
Recovered when a real alert arrives in Slack. A counter that stops rising is not enough.

### rules-evaluate

Why: a rule could not read its data, so the problem it watches would go unseen. It explains a missing alert, or a rule in the `Error` state.

Respond: open the failing rule in Grafana and run its query against the store. Recovered
when the rule leaves the `Error` state.

### scheduler-on-time

Why: rules run more than a minute late, so alerts arrive late too. Grafana is usually short of CPU or memory.

Respond: read its CPU and memory on the `Workload` dashboard before restarting it.
Recovered when the delay is back under a minute.
