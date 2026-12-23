# Grafana

The screen of the estate, and its alarm. It draws every unit's dashboards and evaluates every
alert rule, at [grafana.internal.jterrazz.com](https://grafana.internal.jterrazz.com)
([upstream](https://grafana.com/oss/grafana/)).

## Why it is here

Each unit keeps its dashboards and alert rules as files, beside its manifest. Something has to
load, draw and evaluate them. Grafana does all three, so one machine needs no second alert
engine, and an alert can link to the panel that shows the same numbers
([ADR-025](../../../../../docs/decisions/025-dashboards-and-alerts-ship-as-files-in-dot-infrastructure.md)).

**It holds nothing precious.** The measures are in the stores and the files are in git. A
rebuilt Grafana loses only logins, preferences and alert history.

## How it works

```text
 a unit's telemetry/ files
        │ deployed
 two small loaders, beside Grafana
        │
 Grafana ◄── metrics, logs, traces
        │ alert
 studio-alerts ──► Slack
```

- **Edit the file, never the interface.** The next load overwrites what you changed on screen.
- **Folders follow the repository**: `Host`, `Services/<capability>/<service>` or
  `Applications/<app>`. A unit that moves takes its folder along
  ([ADR-041](../../../../../docs/decisions/041-grafana-folders-mirror-the-tree-and-are-derived.md)).
- **Each deploy cleans up.** Grafana never removes what a file stopped providing, so
  `hooks/folders.py` deletes orphan rules and empty folders. It never deletes a dashboard.
- **One rule covers every failing [check](../README.md#health)**, whatever its unit. The other
  rules belong to the unit they watch, and shared ones to the
  [host](../../../host/README.md).

**From a log to its trace.** In Explore, choose **View trace** on a log that has a `trace_id`.
On the trace, **Related logs** shows the same request in every service.

## Its limits

- **It cannot read secrets.** The upstream chart would let it read all of them, so its role is
  replaced ([ADR-013](../../../../../docs/decisions/013-grafana-gets-768mi-and-configmap-only-reach.md)).
- **It cannot announce its own death.** A monitor outside the Mac does
  ([Alerts](../README.md#the-road-of-a-message)).
- **It has no quiet hours.** A message that can wait is a warning.

## What can go wrong

- **An upgrade cannot be undone.** A new version changes the database at its first start.
  Before a major version, copy the data directory: going back means restoring it.
- **Too little memory freezes it.** Under about 512Mi it spends its time reclaiming memory. The
  limit is 768Mi, and five preinstalled apps are off.
- **`preinstall_disabled` breaks every log panel and log rule**, because it also skips the
  VictoriaLogs plugin. Use `disable_plugins`.
- **A new pod fails on `SQLITE_BUSY`** while the old one runs, unless the database is in WAL
  mode. `upstream/values.yaml.gotmpl` sets it.
- **A new database can hold two folders of one name.** Dashboards and rules load in parallel,
  and each creates its own. The cleanup merges them.
- **A major version of the chart can rename the credentials the cleanup reads.** Chart 15 did,
  and the deploy failed. They are now `GRAFANA_API_USERNAME` and `GRAFANA_API_PASSWORD`.
- **The contact points are read at start.** After changing them, check which ones are loaded.

Its database is on the virtual machine's own disk, because SQLite is slow on the Mac's shared
folder. Rebuilding the machine resets it, on purpose
([ADR-008](../../../../../docs/decisions/008-storage-on-orbstack-spends-fsyncs-not-bytes.md)).

`make test` starts a real Grafana in a container. It loads the real rules, delivers an alert to
a test receiver, and proves the cleanup.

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

Why: an alert was sent and nobody received it. A DNS fault once lost one alert in three for three weeks. If the road itself is down, only the external heartbeat can say so.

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
