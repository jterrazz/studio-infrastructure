---
name: studio-telemetry
description: "Grafana dashboards and alert rules for jterrazz apps and the platform: the kinds, the derived identity, the shared platform dashboards, LogsQL and PromQL against the Victoria stores. Use when creating, changing or reviewing a dashboard or an alert rule, in a unit's telemetry/ folder (an app's .infrastructure/telemetry/ or a service's in studio-infrastructure)."
---

# studio-telemetry

Every unit ships its dashboards as `telemetry/dashboards/<kind>.json` and its
alert rules as `telemetry/alerts/<name>.yaml`, beside its `manifest.yaml`: an
app in `.infrastructure/telemetry/`, a platform service in its folder of
studio-infrastructure. The `manifest` chart renders them into Grafana
(`grafana.internal.jterrazz.com`, tailnet only). The folder is `telemetry/`,
never `dashboards/` or `observability/` (ADR-033). Instrumenting code (logs,
spans, metrics) is the `studio-telemetry` skill's, not this one's.

## The rules, in one breath

- **One dashboard, one audience, one question.** `service`: is it broken, and
  where (on call, hours). `business`: does it produce what it should (product,
  days). A subsystem only when an investigation keeps coming back to it. Never
  `overview`: the render refuses it. Value decides what stays, not a count.
- **Write panels, never identity.** The chart derives uid `<owner>-<kind>`, title
  `<Kind>`, tags, folder and links from the owner and the file name,
  and overwrites whatever the file says. The folder is the tree's:
  `Services/<capability>/<service>`, `Applications/<app>` or `Host`; it names
  the unit, so no name under it repeats it (ADR-041). A rules file is one group,
  named by the file (`telemetry/alerts/runtime.yaml` is `runtime`), with no
  `folder`; a rule's title says the problem alone (`Event-loop lag high`).
- **Do not copy what the platform already shows.** CPU, memory, restarts and
  a container's logs are `Host > Workload` (uid `host-workload`, linked
  from every app dashboard); request rate, errors and latency of a routed app
  are `Host > Ingress`. An app dashboard holds what is its own: its
  domain, its dependencies, its runtime.
- **Top row first**: four to six numbers with thresholds; then symptoms before
  causes; a description and a unit on every panel; datasources by uid.
- **A rule has one of two levels**: `critical` when users are affected now or
  within hours without action, `warning` when it is degraded with no impact yet.
  Each has its Slack channel (`#alerts-critical`, `#alerts-warning`); nothing is
  `info`, since an alert asks for an action (ADR-028).
- **An alert says its impact and its value**: `summary` is one sentence a
  reader acts on, `value` renders the number with its unit and threshold
  (`{{ humanize $values.B.Value }} ms (alert over 1000 ms)`). Slack shows both;
  the relay `studio-alerts` turns the message green when it resolves (ADR-028).
- **An alert points at its panel** (`__dashboardUid__`, `__panelId__`), never sets
  `execErrState: OK`, and keeps a uid under 40 characters.

## Where to read

| Need                                                 | Read (in studio-infrastructure)                                                      |
| ---------------------------------------------------- | ------------------------------------------------------------------------------------ |
| Why the rules are what they are                      | `docs/decisions/027-a-dashboard-answers-one-audience-and-its-identity-is-derived.md` |
| The unit folder, and why `telemetry/`                | `docs/decisions/033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md`     |
| What an app repo owes                                | `docs/reference/deploy-contract.md`                                                  |
| What the chart does with the files                   | `src/kubernetes/charts/manifest/README.md`                                           |
| The derivation itself                                | `src/kubernetes/charts/manifest/templates/telemetry.yaml`                            |
| The platform's own dashboards and rules, as examples | `src/kubernetes/host/telemetry/`                                                     |
| What each store holds                                | `docs/reference/services.md`, then the store's README                                |
| A check instead of a rule                            | `docs/guides/add-a-check.md`                                                         |

## Rendering, as reviewed on screen

- **Healthy is neutral.** A stat's healthy colour is transparent; only orange or
  red paint it, so a colour always means something.
- **A count is bars over a fixed interval** (`interval` on the panel); a sparse
  series never spans its gaps, so a missing point stays a gap, not a ramp.
- **Guard an empty global count with source freshness before using `or vector(0)`**: when its series vanishes, a stat shows
  its last value, and a pod that was Pending an hour ago reads as failing now.
- **Aggregate node series** (`max`, `sum by`): node-exporter's `instance` changes
  with its pod, and a bare selector shows each value twice.
- **Percentiles need buckets or exact samples.** Traefik's buckets run 50 ms to
  60 s; for a low-traffic app, take quantiles from its access lines instead.
- **A VictoriaLogs table holds numbers only**, labels turned into columns
  (`labelsToFields` keyed by `__name__`, then `merge`): a text value fails the
  query. A log panel shows one line per entry, no prettified JSON.
- **A log panel reads as messages.** Format the line at query time: a JSON
  line shows its `msg`, a Go bracket line its message and source, an access
  line its status, method, host, path and duration; the level becomes a field
  Grafana colours. The store keeps the raw line.
- **Every app dashboard marks its deploys**: an annotation on
  `kube_deployment_metadata_generation` changing. It holds no dashboard
  variable: Grafana 13 never runs an annotation query that does, so the markers
  cover all the app's environments and name the namespace.
- **Name things as people know them.** A route is its host and path, read from
  the access lines, never Traefik's `<app>-<index>` service label.
- **Check the render, not only the query**: open every dashboard and look at
  every panel; a query that returns data can still draw nothing useful.

## The stores

| Datasource uid     | Holds                                                          | Query in            |
| ------------------ | -------------------------------------------------------------- | ------------------- |
| `victoria-metrics` | kube-state-metrics, node-exporter, Traefik, apps' OTLP metrics | PromQL (MetricsQL)  |
| `victoria-logs`    | every pod's stdout and the apps' OTLP logs                     | LogsQL, never LogQL |
| `victoria-traces`  | the apps' spans                                                | Jaeger API          |

- A log stream is `{k8s.namespace.name="<app>-<env>"}`; OTLP logs also carry
  `service.name`. Stdout JSON keeps its level inside `_msg`
  (`severity_text` is `Unspecified`): filter with `i(error)`.
- In LogsQL a filter after a pipe needs `| filter`; a Go duration (`3.82s`) turns
  into seconds with `| math dur / 1e9 as seconds` once its padding is stripped.
- Traefik's `service` label is `<namespace>-<route>-<hash>@kubernetescrd`;
  `Host > Ingress` shows how to group it by app.
- Traefik's access lines are fields in `{k8s.namespace.name="kube-system"}`:
  filter on `KubernetesIngressRouteNamespace:="<app>-prod"`, read
  `RequestPath`, `DownstreamStatus`, `Duration` (nanoseconds). Fold ids into
  `:id` before grouping by path. Studio OS links each HTTP host to Ingress
  by namespace and host. Only allowlisted paths may reach the dashboard.

## Before calling a dashboard done

Run every query against the store with the variables filled in, and open the
dashboard: an empty panel is either a bug or a panel nobody needs. Preview an
app's dashboard without publishing anything by upgrading its release from the
local chart with `--reuse-values --set-file context.telemetry.dashboards.<kind>=<file>`.
