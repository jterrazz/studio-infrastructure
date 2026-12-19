# host

The unit of what no single service owns: the node, the cluster and the ingress, seen as
one. It runs nothing. It carries the four global dashboards, the alert rules that name a
culprit by a label, and two checks. It is for whoever is told "something is wrong on the
machine" and needs the first place to look. Its Grafana folder is `Host`, its namespace
`host`, its Infisical folder `/host`: the same word at every level of the tree.

## Why it is here

A dashboard or a rule is owned by the unit it describes
([ADR-027](../../../docs/decisions/027-a-dashboard-answers-one-audience-and-its-identity-is-derived.md)).
A full disk, a crash loop, a stale backup or a burning error budget describe no one
service, so before this unit existed they lived at the repository root, in a pseudo-service
of the telemetry capability. That hid them in the wrong folder and made Grafana's tree
differ from the repository's. The host is a unit like any other instead: one folder, one
`manifest.yaml` of `kind: Host`, its files under `telemetry/`
([ADR-033](../../../docs/decisions/033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md),
[ADR-041](../../../docs/decisions/041-grafana-folders-mirror-the-tree-and-are-derived.md)).

## How it works

The helmfile installs one release, `host`, in the namespace `host`, from the same
`manifest` chart every unit renders through. The chart turns `telemetry/dashboards` and
`telemetry/alerts` into ConfigMaps Grafana's sidecars load, and publishes a Record that
holds the unit's checks.

```mermaid
flowchart LR
  NE["node-exporter<br/>disk, memory, textfiles"] --> VM[("VictoriaMetrics")]
  KSM["kube-state-metrics<br/>pods, Jobs, volumes"] --> VM
  CM["cert-manager<br/>certificate expiry"] --> VM
  TR["Traefik<br/>requests per route"] --> VM

  VM --> RULES["Grafana rules<br/>telemetry/alerts"]
  VM --> DASH["Dashboards<br/>cluster, ingress, node, workload"]
  RULES --> RELAY["studio-alerts"] --> SLACK["Slack"]

  REC["Record host<br/>images-pullable and runner-inventory"] --> PROBER["studio-prober"] --> VM
```

| File                             | Holds                                                              |
| -------------------------------- | ------------------------------------------------------------------ |
| `telemetry/alerts/node.yaml`     | disk of the VM, disk of the Mac, memory, the three-day projection  |
| `telemetry/alerts/workloads.yaml` | restarts, unavailable workloads, lost scrapes, OOM kills, Jobs    |
| `telemetry/alerts/certificates.yaml` | expiry of each certificate cert-manager issued                 |
| `telemetry/alerts/backups.yaml`  | the monthly snapshot and the nightly export                        |
| `telemetry/alerts/ingress.yaml`  | the error budget of each public journey, and its missing counters  |
| `telemetry/dashboards/`          | `host-cluster`, `host-ingress`, `host-node`, `host-runners`, `host-workload`       |
| `tests/*.cases.yaml`             | synthetic series replayed against each rule by `make check-alerts` |

`host-workload` is the generic dashboard every unit's own dashboards link to: a unit
ships what is specific to it and borrows the rest.

## Boundaries

- **A fact is a rule or a check, never both.** A rule here names its culprit by a label
  (a pod, a certificate, a mount point). A fact a unit can state about itself is that
  unit's check. The prober's one generic rule alerts on checks; these rules on the rest.
- **A cause stays a warning.** A workload with no replica is a cause; the symptom is its
  unit's own check, which carries the severity. Only the two disk rules are critical:
  a full disk corrupts SQLite and stops everything at once.
- **Its names are derived from its place.** Release, Record and rule prefix `host`,
  dashboard uids `host-<kind>`, rule groups named by their file. Until 2026-12-15 the unit
  was `platform`; the rename changed every rule uid once, and Grafana's state history of
  the old uids was accepted as lost.
- **Nothing else lives in its namespace.** A helmfile test refuses a second release in
  `host`.

## What was rejected

- **Dashboards at the repository root**: no owner, no folder rule, and a second way to
  ship a dashboard beside the unit's own.
- **A unit under `services/telemetry`**: the files would have sat in
  `Services/telemetry/platform` in Grafana, as if Grafana's stack owned the node.
- **One alert per component next to its symptom**: 44 of 69 checks were critical before
  the rework of 2026-12-16, so the word sorted nothing
  ([ADR-044](../../../docs/decisions/044-only-actionable-service-failures-notify.md)).
- **A merged disk rule** (`host-disk-low` with a `mountpoint` label) was designed; the
  tree keeps two rules, `host-node-disk` and `host-mac-disk`, because the first gesture
  differs.

## What can go wrong

- **Everything here dies with the machine.** These rules run on the node they watch. On
  2026-12-15 an undervoltage reset took the Mac, the VM, Grafana and the relay down for
  22 minutes and no rule could say so. The external monitor of `health.jterrazz.com` is
  what speaks then ([Alerting](../../../docs/concepts/alerting.md)).
- **A missing series is not a breach.** Most rules are `noDataState: NoData`: when
  node-exporter's textfile collector or kube-state-metrics stops, the rules say "no
  data" instead of affirming an age. Before the rework the one open alert claimed an
  export was 30 hours old while the series had no point at all.
- **A broken query once produced 48 alerts** (2026-12-15, one per container). Every rule
  is `execErrState: Error`, reported once per data source.
- **The ingress rules read route names.** A rename of a public route changes the Traefik
  service name the queries match; `host-ingress-series-missing` is what notices.

## Not in code

- The Mac's disk is seen from the VM as the mount `/mnt/mac`, OrbStack's share. A move to
  another machine changes that mount point in two rules and one dashboard (TODO.md,
  the station server).
- The backup metrics are written as textfiles by the node's own timers
  (`studio-export`, `studio-snapshot`), not by a pod: read their journal on the node.
- The Mac has no battery behind it. A power cut stops the VM with its databases open
  (2026-12-15, an undervoltage reset); a UPS with a clean shutdown is in TODO.md.
- Local success says nothing about offsite recovery. The exports sit on the same disk as
  the data until the offsite project lands (TODO.md).
- The request budget is [the objectives](../../../docs/reference/slo.md): 99.5% of requests
  without a 5xx over 30 days, per public journey.

## Alerts

### host-admission-denied

Why: an admission refusal can indicate either a broken release or an
attempt to bypass a platform control.

Respond: search VictoriaLogs for `"studio-audit admission-denied"` and
correlate its timestamp with Deploy. The node filters the Kubernetes
audit file every minute. Only the decision, time, status and hashes
of actor, target and audit ID leave the source. The Mac holds 30 days
under `~/.local/state/studio-infrastructure/audit`. This copy shares the Mac and its trust boundary.
A missing cursor after rotation stops forwarding. Investigate the gap
before resuming. Verify with `systemctl status studio-audit.service`.

Every rule links here. Compare the VM and the Mac separately, read the named culprit
before acting, and confirm recovery on fresh samples, not on a cleared message. The
generated index is [Alerts](../../../docs/reference/alerts.md); how to respond in general is
[Respond to an alert](../../../docs/guides/respond-to-an-alert.md).

### host-node-disk

Why: under 10% free on the VM's root, image pulls and k3s' SQLite datastore stop writing first, and a full disk corrupts rather than degrades. Critical because waiting makes it irreversible.

Respond: inspect image usage (`crictl images`, the image-prune timer) and the growth of
`/var/lib/rancher`. Free space before restarting anything. Recovered when the free share
is back above 10% and stays there.

### host-mac-disk

Why: the Mac's disk holds every volume and every backup, so under 10% free threatens the data and its only copies at once. This rule sent 2,299 notifications in October 2026: the risk is real, not theoretical.

Respond: on the Mac, compare `~/.local/share/studio-infrastructure/volumes` with `~/.local/share/studio-infrastructure/backups`. Check
nightly exports and look for duplicate files beside live databases. Never delete a volume
directory to make room.

### host-node-memory

Why: under 8% of memory available, the kernel is about to reclaim or kill, and it chooses the victim. The warning gives time to choose instead.

Respond: open Host > Node, then resident memory by workload. A single grown workload is a
limit to revisit; a general rise is the VM's size. Recovered when available memory stays
above 8%.

### host-disk-filling

Why: the threshold rules fire when it is already late. This one fires below a quarter free when the last 24 hours project a full disk within three days, which leaves time to clean calmly.

Respond: find the fastest growing volume before deleting anything. Check retention of
logs and metrics, then the nightly export's archives. It clears by itself when the trend
flattens.

### host-pod-crashloop

Why: a container restarting more than three times in thirty minutes belongs to a unit whose own check may still pass between restarts. The rule names the namespace, pod and container that no check names.

Respond: read the previous container's log and its termination reason
(`kubectl logs --previous`, `kubectl describe pod`). Recovered when the restart count
stops rising for thirty minutes.

### host-deployment-unavailable

Why: a Deployment, StatefulSet or DaemonSet that wants replicas and has none for ten minutes is the cause behind a unit's failing check, and the only signal for a unit with no check (external-dns, the Infisical operator, a worker).

Respond: inspect scheduling events, readiness and image pulls of the named workload. If
its unit's check also fires, this is the same incident, not a second one.

### host-scrape-target-down

Why: a target that stops answering its scrape makes every rule reading it blind. Partial blindness has a named culprit here, the job and pod, before a rule goes "no data".

Respond: check the target's endpoint and the collector's network path to it. A target
removed on purpose disappears entirely, so compare the expected endpoints during Verify.

### host-container-oom-killed

Why: on 2026-12-15 Grafana's alert sidecar was killed at its 128Mi limit and no rule saw it: node memory was fine and one kill is under the restart threshold. One OOM kill names its container.

Respond: compare the container's peak memory with its limit and read its previous logs.
Raise the limit in the unit's manifest or values, never by hand. A later exit can
overwrite the reason between scrapes.

### host-job-failing

Why: every pod of a Job is new, so a failing Job never raises a restart counter. The k3s upgrade risk of December 2026 was a `helm-install` Job looping in `kube-system`, invisible to every other rule.

Respond: read the Job's terminal condition, its owner and its pod events before retrying.
A Job active for over an hour is stalled, not slow. A successful retry clears it.

### host-certificate-expiring

Why: cert-manager renews 30 days before expiry, so a certificate with under 14 days left means renewal has been failing for two weeks. The rule names the certificate, which a check could not.

Respond: `kubectl describe certificate` on the named one, then its Order and Challenge.
The usual cause is the DNS-01 token ([cert-manager](../services/networking/cert-manager/README.md)).
Recovered when the new expiry is served, not only issued.

### host-snapshot-stale

Why: the monthly snapshot is the only consistent copy of the whole tree. Over 36 days old (five weeks plus a day) means a month was missed.

Respond: read the `studio-snapshot` unit's journal on the node, then run
`make backup MODE=verify`, which decrypts the newest archive. Recovered when the last
success timestamp advances.

### host-export-stale

Why: no complete nightly export for over 30 hours means a loss now costs more than a day of data, the one thing the founder does not accept losing.

Respond: read the `studio-export` unit's journal, compare the night's index with the
eligible volumes, then run `make backup MODE=export`. "No data" means the textfile
collector, not the export: check node-exporter first.

### host-export-failed

Why: a run can finish and still leave one volume unprotected. The age rule would stay green on the other volumes' success.

Respond: inspect the failed rows of the night's index and retry the affected volume. A
volume whose pod was terminating during the run is the usual case.

### host-restore-unproven

Why: an export can succeed while the private key, the archive or the restored counts are wrong. A failed drill clears the proof immediately. Eight days allow one day of delay.

Respond: check the Mac LaunchAgent and run the [weekly drill](../../../docs/guides/back-up-and-restore.md#2-prove-a-night-restores). Confirm a new proof timestamp and a healthy rule.

### host-export-missed

Why: no run at all in 26 hours means the timer or the process is broken, which the two other export rules cannot tell from a slow night.

Respond: `systemctl status studio-export.timer` on the node, then the last process.
Inspect before starting another run: two exports at once compete for the same volumes.

### host-ingress-errors-burning

Why: a public journey above 3% server errors on both six hours and thirty minutes, with at least twenty errors, burns its monthly budget six times too fast. A global ratio hid a small site behind a large one.

Respond: compare the external monitor with the latest release of the named journey, then
its failing paths and codes on Host > Ingress. Low traffic can hide a total outage: the
external monitor decides.

### host-ingress-unavailable

Why: sustained 503 responses can stop readers opening articles while the home page still works.
Each public web route has its own five-minute share. Ten minutes above one percent fires the alert.

Respond: open Ingress and compare the origin and downstream status. For an origin 503, inspect
the site's upstream error classes and the last release. With no origin, check ready endpoints.
Confirm the share falls below one percent with traffic still flowing.

### host-ingress-series-missing

Why: a missing request counter makes the budget rule silent, and silence reads as health. Never infer availability from an empty graph.

Respond: check Traefik's scrape target, then compare the route names the query expects
with the rendered public routes. A renamed route is the usual cause.

### runner-inventory

Why: the offline rule can name a runner only while its series exists. A partial snapshot could otherwise leave every visible repository healthy.

Respond: compare the repository labels on `studio_ci_runner_online` with the runner grants. Restore the missing registration or repair collection. Confirm that all expected names appear in a fresh snapshot.

### images-pullable

Why: a broken registry, or an unreachable upstream one, shows as pods waiting in `ImagePullBackOff`. The waiting reason carries no image label, so the fact is filed at the host level and not under zot.

Respond: find the waiting pods, then test the registry from the node: it must resolve
to a tailnet address and answer 401 on `/v2/`. Do not retry a release while the registry
is unreachable.

### host-ci-runner-offline

Why: private jobs wait when the Mac stops accepting work. The runner API
can also become unreadable or the last snapshot go stale.

Respond: inspect both LaunchAgents and the repository switch on the Mac.
Follow [CI runners](../../../docs/guides/operate.md#ci-runners) to recover.
A fresh online or busy reading clears the warning.

### host-actions-usage-high

Why: hosted jobs stop at the monthly allowance with the zero extra budget.
The warning leaves one fifth of the allowance to investigate.

Respond: check the largest runner charges in GitHub Billing and confirm
that private jobs still use the Mac. The warning clears on reset or when
billing data disappears. Check the credential in Studio OS before assuming
a reset.
