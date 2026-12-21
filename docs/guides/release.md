# Releasing

How a merge reaches the cluster, and how to follow it to its proof. One
pipeline carries the platform, the chart, the images built here and the
dashboards, for one commit.

```mermaid
flowchart LR
  M["Merge"] --> C["Check"]
  C -- "touches the platform" --> I["Images"]
  C -- "manual only" --> X["Nothing deployed"]
  I --> D["Deploy"]
  D --> P["Publish the chart"]
  P --> V["Verify"]
```

## 1. Deploy the platform

1. **Wait for the previous run on `main` to finish**, and never deploy from the
   Mac during one. Two upgrades of one release leave it stuck.
2. **Merge.**
3. **Follow that commit to the end of Verify.** In the platform job, compare
   the full hash printed after the checkout with your merge commit. A skipped
   job deployed nothing.

From the Mac, `make diff-live` previews and `make deploy LAYER=platform` runs
the same deploy. A change to a **host role** is never deployed by CI: run
`make deploy` after the merge.

## 2. Publish the chart

The Publish job pushes `charts/manifest` to the registry when its version is
new, and tags the commit `manifest-v<version>`.

- **A version is written once.** If it exists, its digest must match the one in
  `src/kubernetes/charts/manifest.digests`, or the job fails. A forgotten
  version bump is therefore caught here.
- **The digest covers the files, not the archive**, so a timestamp never
  changes it. Applications pin both.

## 3. Redeploy the applications, when the contract moved

A new chart changes nothing for an application until it redeploys with it.

1. In studio-actions, run `make pin-chart VERSION=<version>`. Each application
   then renders its own manifest with the new chart, in its own CI.
2. Redeploy, staging first: a push to `main` where the environment says
   `deploy: push`, a `v*` tag where it says `deploy: release`.
3. For each environment, check that the digest running in every ready pod is
   the one the job built.

`make redeploy-apps` records the fleet and its exact releases, and can replay
them ([Repave the cluster](repave-the-cluster.md#1-record-the-fleet)).

If a provider changes, its consumers change in the same window
([Rename a host](rename-a-host.md)).

## 4. Ship an image built here

A service with an `image/Dockerfile` has its image built, scanned and pushed
before the deploy. Its tag, `<upstream version>-<revision>`, is in the
manifest. A published tag is never rebuilt: to ship a change to the Dockerfile,
raise the revision.

## 5. Ship dashboards and alert rules

They are in the unit's `telemetry/` folder and ship with its next deploy, here
or in the application's repository. Each platform deploy then removes from
Grafana the rules no file delivers
([ADR-041](../decisions/041-grafana-folders-mirror-the-tree-and-are-derived.md)).
Keep a rule's `uid` across edits: it is its identity.

## The workflows

| Workflow | Runs | Does |
| --- | --- | --- |
| **Check** | on a pull request, and first in Main | everything `make check` and `make test` do, then the upgrade test |
| **Main** | on a push to `main` | Check, then Deploy if the change touches the platform |
| **Deploy** | from Main, or by hand | images, platform, chart, Verify |
| **Watch** | after a deploy, every day at 07:17 UTC, or by hand | questions the live platform |
| **Warn** | when a run on `main` fails | sends one message to `#alerts-warning` |

**Check** reads the change and decides whether it can move the platform. If it can, a real deploy is rehearsed on a
throwaway cluster ([Test](test.md#the-rehearsed-deploy)). A README alone never counts. **Platform checks** is the job
that decides: it requires every other.

**Deploy** builds the images, deploys the platform, publishes the chart, then runs Verify, one deploy at a time.

**Watch** runs three jobs, and all must pass before it sends its sign of life to Better Stack. After a deploy, only the first two run.

| Job | Stands | Proves |
| --- | --- | --- |
| **Smoke · tailnet** | on the private network | routes, certificates, permissions and health. It also records the list of routes for the next job. When it fails, it prints its tailnet, DNS and TLS state, without addresses, since the logs are public |
| **Smoke · internet** | outside | public sites answer, private ones do not |
| **Site drift** | on the private network | the machine and the platform still match this repository |

`renew_heartbeat` sends that sign from a manual run, to replace a daily run that was missed, not to hide one.

## Prove it

- The run of **your commit** is green to the end of Verify.
- `helm list -A --failed` is empty, and `make test VANTAGE=auto` passes.
- For a chart, `helm show chart
  oci://registry.internal.jterrazz.com/charts/manifest --version <version>`
  answers.
- `https://health.jterrazz.com/healthz` answers 200.

## If it goes wrong

| Symptom | Cause | Gesture |
| --- | --- | --- |
| Green, but the change is not live | another commit was deployed, or only the manual changed | read the checkout line; run Main by hand |
| A release is `pending-upgrade` | a deploy from the Mac crossed one from CI | let CI finish, then [sync that release](operate.md#a-failed-release-stays-failed) |
| A release is `failed`, later deploys skip it | Helm compares with the failed revision | [fix it, then sync](operate.md#a-failed-release-stays-failed) |
| Publish fails on the digest | the chart changed, its version did not | bump it ([Develop](develop.md#before-you-commit)) |
| Deploy fails at the registry login | the registry is down, or its password is changing | [Rotate a credential](rotate-a-credential.md#2-rotate-the-registry-accounts). If `zot` is gone, `make deploy LAYER=platform` from the Mac |
| Only Verify's tailnet job is red | the runner lost its connection, or a route is late | read the run's **Diagnose tailnet connectivity** step, then run `make test VANTAGE=auto` from the Mac ([Test](test.md#if-it-goes-wrong)) |
| Main is green and nothing was deployed | the change does not touch the platform | expected. To force one, run Main by hand: Deploy alone skips Check |
| Deploy passed, then something failed | the new version is live | look at the platform before you rerun. Nothing is rolled back |
| Deploy cannot join the network | its GitHub identity changed | the job must have no `environment:`, which would change it |
| Images refuses a tag | the tag does not start with the version installed, or a critical flaw has a fix | raise the revision, or justify the exception in the unit's `.trivyignore.yaml` |

**To undo a deploy**, revert the commit and let Main deploy it. Two exceptions:

- If data moved, do not revert first. Read
  [Back up and restore](back-up-and-restore.md).
- If the change tightened admission, revert the platform before the
  applications. The rule would refuse their older shape.
