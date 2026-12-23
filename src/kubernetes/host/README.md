# host

What watches the machine itself: disk space, memory, backups, certificates and errors on the
public sites. It runs no program. It holds five dashboards, the alert rules nobody else could
own, and two checks.

When someone says "something is wrong on the machine", start here.

## Why it is here

A rule belongs to the unit it describes. A full disk or a late backup describes no single tool,
so those files once hung at the root of the repository, under a service that did not exist. The
host is now a unit like any other: one folder, one `manifest.yaml`, of `kind: Host`
([ADR-033](../../../docs/decisions/033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)).

## How it works

```text
 Node      disk, memory, backups
 Cluster   pods, jobs, volumes
 Traefik   requests per site
 Audit     refused requests
             │
 VictoriaMetrics, VictoriaLogs
      │                 │
 Dashboards      Grafana rules
                        │
                 studio-alerts
                        │
                      Slack
```

| Rules in `telemetry/alerts/` | Watch |
| --- | --- |
| `node.yaml` | both disks, memory, and a disk about to fill |
| `workloads.yaml` | restarts, missing replicas, lost metrics, memory kills, jobs |
| `certificates.yaml` | the expiry of each certificate |
| `backups.yaml` | the nightly export, the monthly snapshot, the weekly restore |
| `ingress.yaml` | errors on the public sites, and their missing counters |
| `audit.yaml` | requests refused by Kubernetes admission |
| `ci.yaml` | the CI runners and the GitHub Actions allowance |

The dashboards are in `telemetry/dashboards/`. **Host > Workload** works for any unit, so each
unit ships only what is specific to it. `make check-alerts` replays invented figures from
`tests/` against the rules.

- **A rule names its culprit**: a pod, a certificate, a disk. What a unit can say about itself is
  that unit's own check, never a rule here.
- **Three rules are critical.** The two disks, because a full one corrupts data and stops
  everything at once. `host-ingress-unavailable`, because visitors are being refused now. The
  rest can wait for the morning.

## Its limits

- **Everything here dies with the machine.** Then the outside monitor speaks
  ([Better Stack](../../../docs/reference/outside.md#better-stack)).
- **A missing figure is not a failure.** Most rules report "no data" when their source stops. One
  alert once claimed an export was 30 hours old, when the measure had no point at all.
- **A broken query alerts once per container.** One produced 48 alerts on 15 December 2026.
- **The ingress rules read route names.** Rename a public route and their queries no longer match.
  `host-ingress-series-missing` notices.
- **The Mac's disk is seen through a share**, at `/mnt/mac`. After an OrbStack change, check that
  path in both disk rules and in the dashboard.
- **The backup figures are files** written on the node by `studio-export` and `studio-snapshot`.
  No pod is involved: read their journal on the node.

## CI runners

Each private job gets a computer of its own, used once.

1. A job waits in a private repository. The controller, on the agents' Mac, asks GitHub for a
   registration valid for that one job.
2. It starts a virtual machine on a fresh disk. The machine cannot see the Mac's files, the Mac or
   any private network. A deploy joins the tailnet from inside, with the job's own identity.
3. The job runs. The machine and its disk are deleted.

At most four machines run at once, and one image scan. **A public repository never gets one**: a
stranger's pull request can change the job it runs.

- **Some job names carry behaviour.** `Scan ·`, with the space after it, reserves the scan slot,
  and recovery finds Plan, Build and Deploy by name. Test a partial rerun before you rename one.
- **"Online" in Studio OS does not prove the next machine will boot.** "Unknown" means GitHub
  refused, or the report is over three minutes old.

GitHub's own runners cost minutes. The allowance is 2,000 a month on the Free plan, and spending
beyond it is blocked. The figure here is an estimate, from the month's cost at GitHub's
[Linux rate](https://docs.github.com/en/billing/concepts/product-billing/github-actions). A
repository renamed, deleted or made public during the month shifts it.

To repair the service: [Operate](../../../docs/guides/operate.md#ci-runners).

## Public error budgets

Each public site aims for **99.5% of requests answered without a server error over 30 days**: five
errors allowed per thousand. The dashboard shows how much of that is left. It helps decide what to
fix first, and promises nothing to a customer. 99.9% was rejected: on one machine, a single restart
breaks it.

| Journey | Address | Route names counted |
| --- | --- | --- |
| `signews-api` | `signews.jterrazz.com` | `0`, `api`, `public` |
| `signews-mobile` | `signews-next.jterrazz.com` | `1`, `api-next`, `public-next` |
| `signews-web` | `sig.news` | `0`, `web` |
| `jterrazz-web` | `www.jterrazz.com` | `0`, `www` |

A journey has several names because its route was renamed while its counters kept their history.
After a rename, check them against the public routes the charts render.

**The alert waits for 3%**, six times the allowed rate, over both six hours and thirty minutes. Two
windows, so neither an old burst nor a short blip warns. It also needs twenty errors, so a few
failures on a quiet night do not look like an outage. Finer tiers were rejected, because one journey
has millions of requests a week and another hundreds.

**What it cannot see:**

- **An outage with no visitors.** Without a request there is no ratio: that is unknown, not healthy.
- **A machine that is off**, a broken tunnel, or a page served from Cloudflare's cache.
- **A 4xx**, which counts as an answer even when the visitor is stuck.

The outside monitor covers the first two, except for `signews-mobile`, which is being retired.
Compare both once a month.

## Alerts

Every alert links to its entry below. Three habits serve them all:

1. Treat the virtual machine and the Mac as two machines.
2. Read the culprit the alert names before acting.
3. Confirm recovery on fresh figures, not on a cleared message.

The general method is
[Respond to an alert](../../../docs/guides/operate.md#an-alert-arrived). For the
full list, run `make -s generate VIEW=alerts`.

### host-admission-denied

Why: Kubernetes refused a request that breaks a platform rule. Either a release is broken, or someone is trying to get around a control.

Respond: search VictoriaLogs for `"studio-audit admission-denied"` and compare
its time with the last deploy. If no deploy explains it, treat it as an attempt.

The node filters the Kubernetes audit file every minute, and sends hashes rather
than names. The Mac keeps 30 days of it. If the filter loses its place after a
rotation, it stops. Investigate the gap before you resume it. Then
`systemctl status studio-audit.service` on the node proves that it runs again.

### host-node-disk

Why: every workload shares this disk. Under 10% free, image pulls and the k3s database are the first to stop writing, and a full disk corrupts data instead of slowing it. Critical because waiting makes it irreversible.

Respond: free space before restarting anything. Look at the images
(`crictl images`, the image-prune timer), then at the growth of
`/var/lib/rancher`. Recovered when the free share stays above 10%.

### host-mac-disk

Why: this disk holds the volumes and every scheduled backup, so a full one threatens the data and its copies together. Critical because the loss would be irreversible.

Respond: on the Mac, compare the size of `volumes` and `backups` under
`~/.local/share/studio-infrastructure`. Check the nightly exports, and look for
duplicate files beside live databases. Never delete a volume directory to make
room. Recovered when the free share stays above 10%.

### host-node-memory

Why: every workload shares this memory. Under 8% available, the system is about to kill a program of its own choosing. This warning leaves you time to choose instead.

Respond: open Host > Node and sort the workloads by resident memory. If one has
grown, review its limit. If all have grown, the VM is too small. Recovered when
available memory stays above 8%.

### host-disk-filling

Why: the two disk rules speak when it is already late. This one speaks when less than a quarter is free and the last 24 hours project a full disk within three days. There is still time to clean calmly.

Respond: find the volume that grows fastest before deleting anything. Check the
retention of logs and metrics, then the archives of the nightly export. The
alert clears by itself when the trend flattens.

### host-pod-crashloop

Why: a container restarted more than three times in thirty minutes. Its unit's check can still pass between two restarts, so users may see failures that no check reports. The alert names the pod and the container.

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

Why: a container was killed for exceeding its memory limit. One kill is too few for the restart rule, and the node's memory looks fine. Grafana's alert loader once died this way unseen.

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

Respond: check the LaunchAgent on the Mac, then start `weekly.py` as in
[the weekly drill](../../../docs/guides/back-up-and-restore.md#2-prove-a-night-restores).
`make restore-test` alone does not renew the proof.
Recovered when the proof has a new date and the rule is healthy. A failed drill
clears the proof at once.

### host-export-missed

Why: no export has finished for 26 hours, even with failures, so the data of the day has no copy. The timer or its process is broken, which the two other export rules cannot tell from a slow night.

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
