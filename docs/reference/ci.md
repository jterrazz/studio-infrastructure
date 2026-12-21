# CI

Read [Delivery](../concepts/delivery.md) for the application path and
[Test](../guides/test.md) for the local checks. The
[workflows](../../.github/workflows/) define the jobs. Application pipelines
live in [studio-actions](https://github.com/jterrazz/studio-actions).

## One pipeline for one commit

A pull request runs Check. A push to main runs Main, which calls Check
then Deploy for that commit if the plan requires it. Warn links failed
runs on main in Slack through the [warning webhook](secrets.md#read-by-warn).

## Check

Run `make check` and `make test` locally. CI runs those targets in parts. The
required **Platform checks** job expects every base job to succeed. A platform
change also requires [an upgrade on
k3d](../decisions/021-the-deploy-is-tested-on-a-throwaway-k3d-cluster.md) with
`make rehearse`. Otherwise the upgrade must be skipped.

[Plan](../../tools/checks/plan.py) checks both sides of renames. A unit's
own README sits outside the chart package and image build context.
Changing only that file still runs the tree checks and validates the
runbooks. Missing history and manual runs require the upgrade.

## Reading Main

Main checks the latest result of each required job, including both live
checks after a deployment. If Deploy passed before a later failure,
inspect the live state before retrying. No rollback runs automatically.

## Deploy

Main waits for Check through `needs`. A standalone manual Deploy has no such
dependency. Its four stages run in order, one deploy at a time (the concurrency
group `platform` also covers drift).

1. **Images.** Each service folder that holds `image/Dockerfile` names its
   tag in its manifest. A tag already in the registry builds nothing; a new
   one is built, scanned, and only then given the name the manifest pulls.
2. **Deploy platform.** The runner joins the tailnet with its GitHub OIDC
   token, reaches the node over SSH with the deploy key, and runs
   `platform.yml`. Then the host contract (`specs/specs/node`) runs against
   the node.
3. **Publish manifest.** `tools/deliver/chart.sh publish` pushes the chart
   version if the registry lacks it, and refuses one whose digest is not the
   line of `manifest.digests`.
4. **Verify.** The Watch jobs: a deploy is green only once the platform answers
   as its contract says
   ([ADR-022](../decisions/022-the-platform-contract-is-a-typescript-suite-run-from-two-vantages.md)).

The host layer (`host.yml`: the VM, k3s, the firewall, the backups) is not
deployed by CI. It runs from the Mac, with `make deploy`.

## Watch

At 07:17 UTC, on demand and after deployment, the tailnet job checks routes,
certificates, cluster invariants and health, and snapshots the IngressRoutes.
The internet job, never on the tailnet, stands where an outsider does: public
routes answer, private hosts do not. It reads the snapshot, since it cannot
reach the API server.

On main, scheduled and manual Watch runs also check
[drift](../concepts/node.md#two-playbooks-two-owners) in a separate job. Only
this job receives the SSH key. The daily Infrastructure heartbeat requires all
three results. Dispatch with `renew_heartbeat` only when replacing a missed
daily run. Deploy already holds the platform lock and calls just the two smoke
tests.

## Why one pipeline

A separate trigger once checked out an older commit. A local deployment
also crossed a queued one and left a release pending. Main pins the
commit across its calls ([ADR-043](../decisions/043-sharing.md)).
The Mac still needs coordination with CI.

## What can go wrong

| Symptom | Cause | Gesture |
| --- | --- | --- |
| Main is green and nothing deployed | the plan found no platform change | expected for a change to the manual; run Deploy by hand to force one |
| Deploy fails joining the tailnet | the job's OIDC subject is not the one the tailnet trusts. The job has no `environment:` on purpose: it rewrites the subject | do not add an environment to the deploy job |
| Images fails on a tag | the tag does not start with the version its Dockerfile installs, or a critical vulnerability has a published fix | bump the revision in the manifest's tag; fix or state the exception in the unit's `.trivyignore.yaml` |
| Publish refuses the chart | the packaged chart's digest is not its version's line | a published version is frozen: bump the version ([Release](../guides/release.md)) |
| Verify is red on the tailnet alone | a route, a certificate or a workload does not hold its contract | read the failing spec, then [Operate](../guides/operate.md) |
| A deploy from the Mac while CI deploys | two `helmfile apply` cross | never deploy locally while a Deploy runs |
