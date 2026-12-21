# host

The unit for everything that belongs to no single service: the machine, the
cluster and the public entrance. It runs nothing. It gives the estate five
shared dashboards, the alert rules that name a culprit, and two checks.

When someone says "something is wrong on the machine", start here.

## Why it is here

A dashboard or a rule belongs to the unit it describes
([ADR-027](../../../docs/decisions/027-a-dashboard-answers-one-audience-and-its-identity-is-derived.md)).
A full disk, a crash loop or an overdue backup describes no single service.
Those files once sat at the root of the repository, attached to a service that
did not exist. Grafana then showed them in the wrong folder.

The host is now a unit like any other: one folder, one `manifest.yaml`, of
`kind: Host`
([ADR-033](../../../docs/decisions/033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)).
Its Grafana folder is `Host`, its namespace `host` and its Infisical folder
`/host`
([ADR-041](../../../docs/decisions/041-grafana-folders-mirror-the-tree-and-are-derived.md)).

## How it works

The helmfile installs one release, `host`, with the
[`manifest` chart](../charts/manifest/README.md) that renders every unit. The
chart turns the files of `telemetry/` into ConfigMaps that Grafana loads. It
also publishes a [Record](../charts/manifest/README.md#the-record) with the two
checks.

```mermaid
flowchart LR
  NE["node-exporter<br/>disk, memory, backups, CI runners"] --> VM[("VictoriaMetrics")]
  KSM["kube-state-metrics<br/>pods, Jobs, volumes"] --> VM
  CM["cert-manager<br/>certificate expiry"] --> VM
  TR["Traefik<br/>requests per route"] --> VM
  AU["Kubernetes audit file"] --> VL[("VictoriaLogs")]

  VM --> RULES["Grafana rules"]
  VL --> RULES
  VM --> DASH["Dashboards"]
  RULES --> RELAY["studio-alerts"] --> SLACK["Slack"]

  REC["Record host<br/>two checks"] --> PROBER["studio-prober"] --> VM
```

| File | Holds |
| --- | --- |
| `telemetry/alerts/node.yaml` | disk of the VM, disk of the Mac, memory, the three-day projection |
| `telemetry/alerts/workloads.yaml` | restarts, unavailable workloads, lost scrapes, memory kills, Jobs |
| `telemetry/alerts/certificates.yaml` | expiry of each certificate cert-manager issued |
| `telemetry/alerts/backups.yaml` | the monthly snapshot, the nightly export, the weekly restore |
| `telemetry/alerts/ingress.yaml` | errors on the public routes, and their missing counters |
| `telemetry/alerts/audit.yaml` | requests refused by Kubernetes admission |
| `telemetry/alerts/ci.yaml` | the CI runners and the GitHub Actions allowance |
| `telemetry/dashboards/` | `host-cluster`, `host-ingress`, `host-node`, `host-runners`, `host-workload` |
| `hooks/` | the restricted account on the node that receives the CI figures from the Mac |
| `tests/*.cases.yaml` | invented series that `make check-alerts` replays against the rules |

`host-workload` is the generic dashboard. A unit ships only what is specific to
it, and links to this one for the rest.

## Boundaries

- **A fact is a rule or a check, never both.** A rule here names its culprit
  with a label: a pod, a certificate, a mount point. What a unit can say about
  itself is that unit's own check.
- **A cause stays a warning.** A workload with no replica is a cause. The
  symptom is its unit's check, which carries the severity.
- **Three rules are critical.** The two disk rules, because a full disk
  corrupts SQLite and stops everything at once. `host-ingress-unavailable`,
  because visitors are being refused now.
- **Names are derived from the place.** The release, the Record and the rule
  prefix are `host`. A dashboard is `host-<kind>`. A rule group has the name of
  its file.
- **Nothing else lives in its namespace.** A helmfile test refuses a second
  release in `host`.

## What was rejected

- **Dashboards at the root of the repository.** They had no owner, and made a
  second way to ship a dashboard.
- **A unit under `services/telemetry`.** Grafana would have shown the node as a
  part of its own stack.
- **A critical alert for each component.** The word then sorts nothing
  ([Alerts](../services/telemetry/README.md#alerts)).
- **One disk rule for both disks.** The first gesture differs, so there are two:
  `host-node-disk` and `host-mac-disk`.

## What can go wrong

- **Everything here dies with the machine.** On 15 December 2026 a drop in
  voltage reset the Mac for 22 minutes, and no rule could say so. The external
  monitor speaks then ([Alerting](../services/telemetry/README.md#alerts)).
- **A missing series is not a breach.** Most rules report "no data" when their
  source stops. An alert once claimed that an export was 30 hours old while the
  series had no point at all.
- **A query that fails is reported as an error**, once per data source. A broken
  query produced 48 alerts on 15 December 2026, one per container.
- **The ingress rules read route names.** Renaming a public route changes the
  name their queries match. `host-ingress-series-missing` notices.
- **The rules' identities changed once.** The unit was called `platform` until
  15 December 2026. Grafana's alert history under the old names is lost.

## Not in code

- **The Mac's disk** appears in the VM at `/mnt/mac`, a share made by OrbStack.
  If the [host changes](../../ansible/README.md#what-this-position-costs), check
  that path in both disk rules and in the dashboard.
- **The backup figures** are files written by timers on the node,
  `studio-export` and `studio-snapshot`. No pod is involved: read their journal
  on the node.
- **A power cut** can stop the VM with its databases open. See
  [power protection](../../../docs/reference/outside.md#the-machines).
- **Exports share the disk of the data.** Read the
  [recovery limits](../../../docs/guides/back-up-and-restore.md#what-exists)
  before counting on them after a disk failure.
- **The error budget** is in [Public error budgets](#public-error-budgets): 99.5%
  of requests without a server error over 30 days, for each public journey.

## CI runners

How private repositories get a machine for each job. To repair the service, see
[Operate](../../../docs/guides/operate.md#ci-runners).

### The life of a job

1. A job queues in a private repository. The controller, on the Mac, asks
   GitHub for a runner registration valid for that one job.
2. It boots a virtual machine on a fresh disk. The machine mounts nothing from
   the Mac, and its network blocks the Mac and private ranges. A deploy joins
   the tailnet from inside, with the job's own identity.
3. The job runs. The machine and its disk are deleted.

The log shows these events, in order: `boot`, `jit` (registration), `busy`, `discarded`. At most four
machines run at once, and one image scan. A public repository never gets one: a stranger's pull request can
change the job it runs.

A job's name carries behaviour: `Scan ·`, with the space after it, reserves the scan slot, and recovery finds Plan, Build and Deploy by name.
Test a partial rerun before you rename one.

Studio OS says **Online** when the service runs and a machine is online or none is needed. It does not prove the
next one will boot. **Unknown** means GitHub refused, or the report is older than three minutes.

### The monthly allowance

The exporter estimates how much of the included Actions minutes is used: the
month's cost of private repositories, at GitHub's [standard Linux
rate](https://docs.github.com/en/billing/concepts/product-billing/github-actions)
of USD 0.006 a minute. A warning leaves at 80%.

- The default allowance is the Free plan's: 2,000 minutes, or USD 12. For
  Pro, set `included-minutes` in the runner directory to 3000.
- It is an estimate. A repository renamed, deleted or made public during the
  month shifts it away from GitHub's own meter.
- The spending limit of zero is set in GitHub and cannot be verified here.
- Without billing access, usage is missing and the runner rows stay.

### Install the exporter

Once the runner itself works:

1. Create an Ed25519 key at `~/.config/studio-ci-runner/metrics`. Put its
   public half in `src/kubernetes/host/hooks/converge.yml` and deploy.
2. Run `python3 tools/ci/install.py` on the Mac.
3. `launchctl list com.jterrazz.studio-ci-metrics` must show exit status zero,
   and Studio OS a current reading.

If GitHub refuses usage, the founder runs `python3
~/.config/studio-ci-runner/vm/authorize.py` again on that Mac and keeps the
device code private. The permissions are the [GitHub
App's](../../../docs/reference/outside.md#the-github-app).

## Public error budgets

How many failed requests each public site may have in a month. The number helps decide what to fix first. It is not
a promise to a customer.

Each production journey targets **99.5% of requests answered without a 5xx
over the trailing 30 days**: five errors per thousand requests. The dashboard
shows the successful fraction and the fraction of the error budget that
remains; a negative remainder means the budget is spent.

99.9% was rejected: on one machine, a single restart breaks it.

### The journeys

| Journey | Product | Public host | Traefik route names counted |
| --- | --- | --- | --- |
| `signews-api` | signews-api | `signews.jterrazz.com` | `0`, `api`, `public` |
| `signews-mobile` | signews-api | `signews-next.jterrazz.com` | `1`, `api-next`, `public-next` |
| `signews-web` | signews-web | `sig.news` | `0`, `web` |
| `jterrazz-web` | jterrazz-web | `www.jterrazz.com` | `0`, `www` |

Several names per journey because a route was renamed while its counters
kept their history: the rule sums the former and the current names. After a
route rename, check these aliases against the rendered public routes. The two
API hosts stay separate journeys: the App Store build still calls
`signews-next.jterrazz.com`, with far less traffic.

Staging, redirects on other hosts, calls inside the cluster and MCP are left
out.

### How it is measured

The source is `traefik_service_requests_total`, per route, in prod namespaces.

- Sum the increases per journey before dividing, never average ratios.
- An absent error counter means zero errors only when the total exists.
- No request at all means unknown, not healthy.

### What warns

| Rule | Fires when | Severity |
| --- | --- | --- |
| `host-ingress-errors-burning` | 5xx exceed 3% over both the last six hours and the last thirty minutes, with at least twenty errors in six hours | warning, one per journey |
| `host-ingress-series-missing` | a journey's request counter is absent for fifteen minutes, confirmed five minutes | warning |

Three percent is six times the allowed rate. The two windows keep an old
burst from warning for hours and a short blip from warning at all; the floor
of twenty errors keeps a handful of failures on a quiet night from reading as
an outage. Recovery needs either window to clear, or the count to fall under
twenty.

A fast and a slow burn-rate pair was rejected: traffic is too uneven between
journeys (millions of requests a week on one, hundreds on another) for two
tiers to carry meaning. No objective is set on latency or freshness for the
same reason: a threshold is the right shape at this volume.

### What it cannot see

- **Low traffic hides a total outage.** With no request there is no ratio.
  Better Stack checks the [monitored URLs](../../../docs/reference/outside.md#better-stack)
  every three minutes. The retiring `signews-mobile` journey has no external
  monitor.
- **A machine that is off serves no 5xx.** Downtime before Traefik (the Mac,
  the tunnel, Cloudflare) is invisible here, and so are Cloudflare cache hits.
- **A 4xx counts as an answer**, even when the user cannot finish a journey.
- **A successful pipeline is not a publication.** Freshness is a check of
  signews-api, not a budget.

Review the budgets monthly beside the external monitor's time availability
where available. The two numbers answer different questions.

## Alerts

Every rule links to its entry below. Three habits serve them all:

1. Treat the VM and the Mac as two machines.
2. Read the culprit the alert names before acting.
3. Confirm recovery on fresh samples, not on a cleared message.

The general method is
[Respond to an alert](../../../docs/guides/operate.md#an-alert-arrived). For the
full list, run `make -s generate VIEW=alerts`.

### host-admission-denied

Why: Kubernetes refused a request that breaks a platform rule. Either a release is broken, or someone is trying to get around a control.

Respond: search VictoriaLogs for `"studio-audit admission-denied"` and compare
its time with the last deploy. If no deploy explains it, treat it as an attempt.

The node filters the Kubernetes audit file every minute. Only the decision, the
time, the status and hashes of the actor, the target and the audit ID leave it.
The Mac keeps 30 days under `~/.local/state/studio-infrastructure/audit`, on the
same machine and with the same trust as the rest.

If the cursor is missing after a rotation, forwarding stops. Investigate the gap
before resuming it. `systemctl status studio-audit.service` on the node proves
that it runs again.

### host-node-disk

Why: every workload shares this disk. Under 10% free, image pulls and the k3s database are the first to stop writing, and a full disk corrupts data instead of slowing it. Critical because waiting makes it irreversible.

Respond: free space before restarting anything. Look at the images
(`crictl images`, the image-prune timer), then at the growth of
`/var/lib/rancher`. Recovered when the free share stays above 10%.

### host-mac-disk

Why: this disk holds the volumes and every scheduled backup, so a full one threatens the data and its copies together. Critical because the loss would be irreversible. The rule sent 2,299 notifications in October 2026.

Respond: on the Mac, compare the size of `volumes` and `backups` under
`~/.local/share/studio-infrastructure`. Check the nightly exports, and look for
duplicate files beside live databases. Never delete a volume directory to make
room. Recovered when the free share stays above 10%.

### host-node-memory

Why: every workload shares this memory. Under 8% available, the kernel is about to kill a process, and it picks the victim. This warning leaves time to choose instead.

Respond: open Host > Node and sort the workloads by resident memory. If one has
grown, review its limit. If all have grown, the VM is too small. Recovered when
available memory stays above 8%.

### host-disk-filling

Why: the two disk rules speak when it is already late. This one speaks when less than a quarter is free and the last 24 hours project a full disk within three days. There is still time to clean calmly.

Respond: find the volume that grows fastest before deleting anything. Check the
retention of logs and metrics, then the archives of the nightly export. The
alert clears by itself when the trend flattens.

### host-pod-crashloop

Why: a container restarted more than three times in thirty minutes. Its unit's check can still pass between two restarts, so users may see failures that no check reports. The rule names the pod and the container.

Respond: read the log of the previous container (`kubectl logs --previous`), then
why it ended (`kubectl describe pod`). Recovered when the restart count has not
moved for thirty minutes.

### host-deployment-unavailable

Why: a workload that should run has had no replica for ten minutes, so whatever it serves is down. For a unit with no check, such as external-dns or the Infisical operator, this is the only signal.

Respond: read the scheduling events, the readiness and the image pull of the
named workload. If its unit's check fires too, it is one incident, not two.
Recovered when a replica is available.

### host-scrape-target-down

Why: a source of metrics stopped answering, so every rule that reads it is going blind. This alert names the job and the pod before those rules run out of data.

Respond: check the target's endpoint, then the network path from
VictoriaMetrics. Recovered when the target answers its scrape again. A target
removed on purpose disappears from the list, so compare with what you expect.

### host-container-oom-killed

Why: a container was killed for exceeding its memory limit. One kill passes under the restart threshold, and the node's memory looks fine. On 15 December 2026 Grafana's alert loader died this way and no rule saw it.

Respond: compare the container's peak memory with its limit, and read its
previous log. Raise the limit in the unit's manifest or values, never by hand.
The alert can clear while the problem remains: a later exit overwrites the
reason. Peak memory under the limit proves recovery.

### host-job-failing

Why: a Job failed, or has been running for over an hour, so its work is not done. Each attempt is a new pod, so no restart counter rises. A k3s upgrade can fail this way, on a Job looping in `kube-system`.

Respond: read the Job's final condition, its owner and the events of its pods
before retrying. After an hour, a Job is stalled, not slow. A successful run
clears the alert.

### host-certificate-expiring

Why: private sites will show a browser error when this certificate expires. cert-manager renews 30 days ahead, so under 14 days left means that renewal has been failing for two weeks.

Respond: run `kubectl describe certificate` on the one named, then read its Order
and its Challenge. The usual cause is the DNS token
([cert-manager](../services/networking/cert-manager/README.md)). Recovered when
clients receive the new expiry, not when it is merely issued.

### host-snapshot-stale

Why: the monthly snapshot is the only consistent copy of the whole tree. Over 36 days old, a month was missed, and a loss would go back further than planned.

Respond: read the journal of `studio-snapshot` on the node. Then run
`make backup MODE=verify`, which decrypts the newest archive. Recovered when the
time of the last success advances.

### host-export-stale

Why: the last complete nightly export is over 30 hours old. A loss now would cost more than a day of data, which the founder does not accept.

Respond: read the journal of `studio-export` on the node. Compare the night's
index with the volumes that should be in it, then run `make backup MODE=export`.
If the alert says "no data", check node-exporter first: the measure is missing,
not the export. Recovered when a complete export is dated today.

### host-export-failed

Why: the last run finished but left at least one volume without a fresh copy. The other volumes succeeded, so the age of the export alone can look fine.

Respond: find the failed rows in the night's index and retry those volumes. The
usual case is a pod that was stopping during the run. Recovered when a run ends
with no failure.

### host-restore-unproven

Why: a backup that cannot be restored protects nothing. An export can succeed with a wrong key, a broken archive or missing rows. No restore has been proven for eight days, or the last drill failed.

Respond: check the LaunchAgent on the Mac, then run the
[weekly drill](../../../docs/guides/back-up-and-restore.md#2-prove-a-night-restores).
Recovered when the proof has a new date and the rule is healthy. A failed drill
clears the proof at once.

### host-export-missed

Why: no export has even started for 26 hours, so the data of the day has no copy. The timer or its process is broken, which the two other export rules cannot tell from a slow night.

Respond: run `systemctl status studio-export.timer` on the node, then look for a
run still in progress. Do not start another one before that: two exports compete
for the same volumes. Recovered when a new run is recorded.

### host-ingress-errors-burning

Why: visitors of one public journey get server errors: over 3% on both six hours and thirty minutes, with at least twenty errors. At that pace its monthly budget is gone in about five days.

Respond: compare the external monitor with the last release of the named journey.
Then read its failing paths and codes on Host > Ingress. With little traffic the
ratio can miss a full outage: trust the external monitor. Recovered when the
error share falls while traffic still flows.

### host-ingress-unavailable

Why: visitors are being refused now. Over 1% of a public site's answers have been 503 for ten minutes. The home page can work while articles do not, so each site has its own measure.

Respond: open Host > Ingress and see who answered the 503. If it is the site,
read its upstream errors and its last release. If no pod received the request,
check for ready endpoints. Recovered when the share is under 1% while traffic
still flows.

### host-ingress-series-missing

Why: a public route has no request counter, so the error rules cannot see it. Visitors could be failing in silence. An empty graph is never proof of health.

Respond: check that Traefik's metrics are scraped. Then compare the route names
in the query with the public routes the charts render. The usual cause is a
renamed route. Recovered when the counter exists and moves.

### runner-inventory

Why: one of the expected CI runners has vanished from the measures, so its repository's private jobs may be waiting. The offline rule names a runner only while its series exists.

Respond: compare the repositories listed on `studio_ci_runner_online` with the
runners that should exist. Restore the missing registration, or repair the
collection. Recovered when a fresh snapshot shows every expected name.

### images-pullable

Why: pods wait because their image cannot be downloaded, so a deploy or a restart is blocked. Our registry or an upstream one is at fault. The metric does not name the image, so no single unit can own this check.

Respond: find the waiting pods and read which image they want. Then test our
registry from the node: its name must resolve to a tailnet address, and `/v2/`
must answer 401. Do not retry a release until it does. Recovered when no pod
waits for an image.

### host-ci-runner-offline

Why: a repository's private jobs wait, because its runner on the Mac takes no work. The runner API may also be unreadable, or the last snapshot too old to trust.

Respond: check both LaunchAgents and the repository's switch on the Mac, then
follow [CI runners](../../../docs/guides/operate.md#ci-runners). A fresh "online"
or "busy" reading clears the alert.

### host-actions-usage-high

Why: over 80% of GitHub's monthly minutes are spent. At 100% every hosted job stops, because no extra spending is allowed. One fifth is left to find the cause.

Respond: find the largest runner charges in GitHub Billing, and confirm that
private jobs still run on the Mac. The alert clears at the monthly reset, but
also when billing data disappears. Check the credential in Studio OS before
believing in a reset.
