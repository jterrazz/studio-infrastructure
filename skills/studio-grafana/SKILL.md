---
name: studio-grafana
description: "Grafana dashboards and alert rules for jterrazz apps and the platform: the kinds, the derived identity, the shared platform dashboards, LogsQL and PromQL against the Victoria stores. Use when creating, changing or reviewing a dashboard or an alert rule, in a unit's telemetry/ folder (an app's .infrastructure/telemetry/ or a service's in studio-infrastructure)."
---

# studio-grafana

Every unit ships its Grafana dashboards and alert rules as files beside its
`manifest.yaml`, and the `manifest` chart installs them. Follow this page to
write one that the render accepts and that a reader can act on.

- **Dashboards**: `telemetry/dashboards/<kind>.json`.
- **Alert rules**: `telemetry/alerts/<name>.yaml`.
- **The unit's folder** is `.infrastructure/` in an application's repository, or
  `src/kubernetes/services/<capability>/<service>/` in studio-infrastructure.
- **Grafana** is at `grafana.internal.jterrazz.com`, on the tailnet only.

Adding logs, spans or metrics to code is another subject: the `studio-telemetry`
skill.

## Dashboards

- **One dashboard answers one question for one audience.** `service`: is it
  broken, and where? `business`: does it produce what it should? Add a subsystem
  only when investigations keep coming back to it. The render refuses `overview`.
- **Write panels, never identity.** The chart derives the uid (`<unit>-<kind>`),
  title, tags, folder and links, and overwrites what the file says.
- **Do not copy what the platform shows.** CPU, memory, restarts and container
  logs are in `Host > Workload`, linked from every unit's dashboard. Requests,
  errors and latency of a route are in `Host > Ingress`. Keep only what is
  specific to the unit: its domain, its dependencies, its runtime.
- **Start with four to six numbers that have thresholds.** Then show symptoms
  before causes. Give each panel a description and a unit, and name each
  datasource by its uid.

## Alert rules

- **Choose the level by who is harmed.** `critical`: someone outside is affected
  now, or will be within hours. `warning`: something is degraded. A tool that only
  the founder and the agents use is never critical. Nothing is `info`: an alert
  asks for an action.
- **Say the impact and the value.** `summary` is one sentence the reader can act
  on. `value` gives the number, its unit and the threshold:
  `{{ humanize $values.B.Value }} ms (alert over 1000 ms)`. Slack shows both.
- **Point at the panel** with `__dashboardUid__` and `__panelId__`.
- **Title the problem alone**: `Event-loop lag high`. The folder already names the
  unit, and a title that repeats it fails the render.
- **One file is one group**, named after the file. Write no `folder`.
- **Never set `execErrState: OK`**: a broken query would stay green. Keep a uid
  within 40 characters.
- **In studio-infrastructure, write its runbook**: a `### <name>` entry in the
  unit's README, with `Why:` and `Respond:`. `make check-alerts` fails without it.

## Panels that read well

- **Healthy has no colour.** Only orange and red paint a number, so a colour
  always means something.
- **Draw a count as bars over a fixed interval** (`interval` on the panel). Do not
  connect the points of a sparse series: a missing point must stay a gap.
- **Do not hide a dead source.** When a series vanishes, a number keeps its last
  value. `or vector(0)` fixes an empty count, but only after a check that the
  source is still fresh.
- **Aggregate node metrics** (`max`, `sum by`). The `instance` label changes with
  the exporter's pod, so a bare selector shows each value twice.
- **Compute percentiles from enough data.** Traefik's buckets go from 50 ms to
  60 s. For an application with little traffic, use its access lines.
- **A table from VictoriaLogs holds numbers only.** Turn labels into columns with
  `labelsToFields` keyed by `__name__`, then `merge`. A text value fails the query.
- **A log panel shows messages, one line each.** Format them in the query: the
  `msg` of a JSON line, the message and source of a Go line, the status, method,
  host, path and duration of an access line. The store keeps the raw line.
- **Mark the deploys** on every application's dashboard, with an annotation on a
  change of `kube_deployment_metadata_generation`. Use no dashboard variable in
  it: Grafana 13 never runs such an annotation.
- **Use names people know.** A route is its host and path, never Traefik's
  internal service label.

## The stores

| Datasource uid | Holds | Query language |
| --- | --- | --- |
| `victoria-metrics` | metrics of Kubernetes, the node, Traefik and the applications | PromQL (MetricsQL) |
| `victoria-logs` | every pod's output and the applications' OTLP logs | LogsQL, never LogQL |
| `victoria-traces` | the applications' spans | Jaeger API |

- **An application's logs** are in `{k8s.namespace.name="<app>-<env>"}`. OTLP logs
  also carry `service.name`. A JSON line on stdout keeps its level inside `_msg`,
  so filter with `i(error)`.
- **In LogsQL**, a filter after a pipe needs `| filter`. To turn a Go duration
  (`3.82s`) into seconds, strip its padding, then
  `| math dur / 1e9 as seconds`.
- **Traefik's metrics** label a service
  `<namespace>-<route>-<hash>@kubernetescrd`. `Host > Ingress` shows how to group
  it by application.
- **Traefik's access lines** are in `{k8s.namespace.name="kube-system"}`. Filter
  on `KubernetesIngressRouteNamespace:="<app>-prod"` and read `RequestPath`,
  `DownstreamStatus` and `Duration` (nanoseconds). Replace ids with `:id` before
  grouping by path. Show only allowlisted paths.

## Before you call it done

1. Run every query against the store, with its variables filled in.
2. Open the dashboard and look at every panel. A query can return data and the
   panel still draw nothing useful. An empty panel is a bug, or a panel nobody
   needs.
3. For a rule, run `make check-alerts` in studio-infrastructure.

To preview an application's dashboard without publishing anything, upgrade its
release from the local chart with
`--reuse-values --set-file context.telemetry.dashboards.<kind>=<file>`. This
changes a live release, so it needs the authority to deploy.

## Read more

All in studio-infrastructure.

| Need | Read |
| --- | --- |
| Write a rule, step by step | `docs/guides/add-an-alert.md` |
| Use a check instead of a rule | `docs/guides/add-an-alert.md` |
| The levels and the path to Slack | `src/kubernetes/services/telemetry/README.md` |
| What each store holds | `src/kubernetes/services/telemetry/README.md` |
| What an application's repository owes | `docs/guides/add-an-application.md` |
| What the chart does with the files | `src/kubernetes/charts/manifest/README.md` |
| Examples | `src/kubernetes/host/telemetry/` |
| Why a dashboard has one audience | `docs/decisions/027-a-dashboard-answers-one-audience-and-its-identity-is-derived.md` |
| Why folders mirror the tree | `docs/decisions/041-grafana-folders-mirror-the-tree-and-are-derived.md` |
