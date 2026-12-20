# Releasing

How a change reaches the cluster. This repository ships four things: the
platform (the host unit, every Service and the `cluster` release), the
`manifest` chart every application deploys through, the images it builds for
tools that ship none, and each unit's dashboards and alert rules. One
pipeline carries all four for one commit.

> **For:** whoever merges to `main`, and whoever must explain what a merge did.
> **Before:** [Delivery](../concepts/delivery.md), [Develop](develop.md), [Test](test.md).
> **Next:** [Operate](operate.md); every workflow is in [CI](../reference/ci.md).

## When to use this

After a pull request is green and before merging it, to know what the merge
will trigger; and after the merge, to follow it to its proof.

## The pipeline

```mermaid
flowchart LR
  M["Merge to main<br/>(or manual run)"] --> C["Check<br/>tree + upgrade test"]
  C -->|"the change touches the platform"| I["Images<br/>build, scan, push"]
  C -->|"only docs/"| X["Nothing is deployed"]
  I --> D["Deploy · platform<br/>platform.yml over the tailnet<br/>then the host contract"]
  D --> P["Publish · manifest<br/>the chart, once per version"]
  P --> V["Verify<br/>Watch from both vantages"]
```

`main.yaml` is the one pipeline of a commit: it calls Check, and when
Check's plan says the change touches the platform it calls Deploy, which
builds images, applies `platform.yml`, publishes the chart and runs Verify.
Every job checks out the same commit, and the `main` concurrency group runs
one pipeline at a time, never cancelling one in flight.

It was not always one pipeline. Deploy used to start from Check through
`workflow_run`, about seven minutes after a merge, and on 2026-12-15 two
Deploy runs displayed one commit while checking out another: a security fix
believed deployed was not. The single pipeline removed that class of error
([ADR-043](../decisions/043-sharing.md)).

## 1. Deploy the platform

1. **Merge.** A merge commit to `main` starts Main. A change confined to
   the manual runs the tree checks and deploys nothing.
2. **Follow that commit in the Main run**, to the end of Verify. In the
   platform job, compare the checkout's full `git log -1 --format=%H`
   result with the merge SHA. Ignore checkouts of dependencies. A skipped
   job proves no rollout.
3. **Do not deploy from the Mac while a Main run is in flight.** Two Helm
   upgrades of one release leave it in `pending-upgrade`
   ([If it goes wrong](#if-it-goes-wrong)).
4. **Serialize coordinated deliveries.** Before merging, check active
   GitHub runs and wait for the previous verification to finish.

From the Mac, `make diff-live` previews a deploy and `make deploy LAYER=platform` runs
one; a manual run of Main does the same through CI. The host layer is never
deployed by CI, since its roles restart sshd and tailscaled under the
runner's own session: a change under a host role ships with `make deploy`.

What CI needs to deploy: it joins the tailnet as a tagged device, runs
Ansible over SSH with `CI_DEPLOY_SSH_PRIVATE`, and hands the play the
`studio-host` identity that fetches every other secret
([ADR-015](../decisions/015-deploy-secrets-are-fetched-once-by-ansible.md)).

## 2. Publish the chart

The Publish job runs `tools/deliver/chart.sh publish`. It packages
`src/kubernetes/charts/manifest`, pushes it to
`oci://registry.internal.jterrazz.com/charts/manifest` and tags the commit
`manifest-v<version>`.

- **A version is published once.** Zot refuses to overwrite it. If the
  version exists, the job verifies its digest against
  `src/kubernetes/charts/manifest.digests` and fails on a mismatch. So a
  change to the packaged files that forgot its version bump fails the next
  deploy, loudly, rather than shipping two different charts under one
  number.
- **The digest is part of the contract.** It is computed over the packaged
  chart's files, not the archive, so timestamps never enter it. An
  application pins the version and the digest together.
- **Applications move when their pin moves.** In studio-actions,
  `make pin-chart VERSION=<version>` updates `chart.lock` for every
  application; each application then renders its own manifest against the
  new chart in its own CI before anything builds.

Why a published chart and not a `lookup` of the live cluster: an
application's CI must render exactly what a deploy renders, offline. The
price is that a change to what a Service exposes reaches an application only
at the chart version it pins.

## 3. Redeploy the applications, when the contract moved

A chart change that alters what an application renders (a renamed
namespace, a new injected variable) is not live until each application
redeploys with the new pin.

1. Publish the chart (steps 1 and 2).
2. Move the pin in studio-actions.
3. Redeploy: a push to `main` for an environment that deploys on push, a
   `v*` tag for one that deploys on release.
   `make redeploy-apps` saves the fleet and its exact releases to standard
   output. Replay is explicit in [Repave](repave-the-cluster.md).

For each environment verify staging first where present. Match the Plan
source to the intended SHA and the Build and Deploy digests to the image
running in every ready pod. Check the probes and [recapture the receipts](repave-the-cluster.md#1-record-the-fleet).
For a manual release promotion use `restore-release` with the latest tag,
`@` and its verified full SHA. Verify tag runs explicitly.

Check registry cleanup across all environments of the repository. Protect
retained Kubernetes revisions and the last two verified references per
environment. On a cleanup warning, read the registry again. A cached image
cannot prove that a rollback can still pull the digest.

A consumer and its provider switch in the same window. When the provider's
side lands first and the consumer waits for a later step, the consumer
calls a name that no longer exists
([Rename a host](rename-a-host.md#why-a-twin-and-not-a-redirect)).

## 4. Ship an image built here

A Service whose folder holds `image/Dockerfile` (OpenKnowledge) has its
image built, scanned with Trivy and pushed by the Images workflow, which
Deploy calls before it applies the platform. The manifest names the tag,
`<upstream version>-<revision>`. A published tag is never rebuilt, so a
change to the Dockerfile ships by a new revision in the manifest. Images
also accepts a manual run, for a branch that needs its image before the
merge.

## 5. Ship dashboards and alert rules

A unit's live in its folder, `telemetry/dashboards/<kind>.json` and
`telemetry/alerts/<group>.yaml`: a Service's here, an application's in its
own repository
([ADR-033](../decisions/033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)).
They ship with the unit's next deploy, provisioned from its primary release
alone (the host, a Service, or an application's `prod`) and checked in every
environment, so a bad file fails staging first.

After every platform deploy, the `releases` role brings Grafana's folders
back to the tree: it deletes the rules no file delivers any more and prunes
emptied folders
([ADR-041](../decisions/041-grafana-folders-mirror-the-tree-and-are-derived.md)).
A rule's `uid` is its identity: keep it across edits, or its state history
restarts. How a dashboard is built is the `studio-grafana` skill and
[ADR-027](../decisions/027-a-dashboard-answers-one-audience-and-its-identity-is-derived.md).

## Prove it

- The Main run of your commit is green to the end of Verify, and the
  Deploy job's checkout line names your commit.
- `helm list -A --failed` is empty, `make test VANTAGE=auto` is green from the Mac.
- For a chart: `helm show chart oci://registry.internal.jterrazz.com/charts/manifest --version <version>`
  answers, and the tag `manifest-v<version>` exists.
- For an application wave: every application release carries the new chart
  version (`helm list -A`), and `https://health.jterrazz.com/healthz`
  answers 200.

## If it goes wrong

| Symptom | Cause | Gesture |
| --- | --- | --- |
| The run is green but the change is not live | the run deployed another commit, or the change was only docs/ | read the checkout line; run Main by hand on `main` |
| A release is in `pending-upgrade` | a local deploy crossed a CI Deploy | let CI finish, then on the node `helmfile sync -l name=<release>` |
| A release is `failed` and later deploys skip it | Helm diffs against the failed revision | fix the cause, then `helmfile sync -l name=<release>` ([Operate](operate.md#a-failed-release-stays-failed)) |
| Publish fails on a digest mismatch | the chart changed without a version bump | bump the version and record its digest ([Develop](develop.md#before-you-commit)) |
| Deploy fails at the registry login | the registry is down or mid-rotation | [Rotate a credential](rotate-a-credential.md#2-rotate-the-registry-accounts); if `zot` itself is gone, `make deploy LAYER=platform` from the Mac |
| Verify is red on the tailnet job only | a namespace or route not there yet, or a runner glitch | `make test VANTAGE=auto` from the Mac with Tailscale up, then rerun |
| The deploy must be undone | | revert the commit and let Main deploy the revert; for data, never revert first: read [Back up and restore](back-up-and-restore.md) |

A rollback of a change that tightened admission goes in reverse order: the
platform revert first, then the applications, since the policy otherwise
refuses the older shape.
