# Releasing

How a change reaches the cluster. This repository ships four things: the
platform (every Service and the `cluster` release), the `manifest` chart every
application deploys through, the images it builds for tools that ship none,
and each unit's dashboards and alert rules. What each workflow does is
[CI](../reference/ci.md); what a change owes before it is merged is
[Develop](develop.md#before-you-commit).

## The platform

A merge to main deploys itself: `check.yaml` runs on the push, its Upgrade
test included, and `deploy.yaml` starts only once that whole Check passed. It
publishes the images the tree builds, runs `platform.yml` over the tailnet,
then its Verify runs the jobs of `watch.yaml`, which probe the result from
both vantages. A change the Check's Plan judges unable to move the platform
(the manual, the scripts, a workflow other than `check.yaml`) merges and
deploys nothing ([CI](../reference/ci.md)).

Watching a merge land:

- **Deploy starts late**, by `workflow_run` once the Check of the merged
  commit completes, about 7 minutes after the merge. "No Deploy running" right
  after a merge proves nothing: wait for that commit's Check, then its Deploy.
- **A Deploy run's listed head commit is not what it deploys.** It checks out
  its Check's commit (`workflow_run.head_sha`), while the run list shows
  main's tip. Read the commit in its checkout step; if a merge was skipped,
  run Deploy by hand (`workflow_dispatch` deploys main's tip).
- **Never deploy from the Mac while a CI Deploy runs**: two `helm upgrade`s
  of one release leave it `pending-upgrade`.

From the Mac, `make diff` previews a deploy and `make deploy-platform` runs
one. The host layer is never deployed by CI: a change under a host role ships
with `make deploy`.

## The manifest chart

The deploy's `publish` role pushes `src/kubernetes/charts/manifest` to
`oci://registry.internal.jterrazz.com/charts/manifest` at its `version:`.

- **A version is published once.** zot grants `charts/**` read and create,
  never update; when the version already exists, the role pulls it, compares it
  file by file with the tree's, and **fails the deploy** if they differ.
- **So any change to the chart bumps its version**, in the same commit
  ([Develop](develop.md#before-you-commit)).
- **An application pins a version** (studio-actions' `scripts/chart.sh`) and
  gets a change by moving its pin.
- **A version that removes or renames a key** is a major, and applications
  move to it one by one.

`charts/app`, the chart applications deployed through before, stays in the
registry as last published, read-only, for spwn-web alone.

## Images built here

A Service whose folder holds `upstream/Dockerfile` (OpenKnowledge) has its
image built, scanned with Trivy and pushed by `.github/workflows/images.yaml`,
which Deploy calls before it applies the platform. The manifest names the tag,
`<upstream version>-<revision>`; a published tag is never rebuilt, so a change
to the Dockerfile ships by a new revision in the manifest. From the Mac,
`make image UNIT=openknowledge` builds and scans under CI's gate, and
`ARGS=--push` pushes, refusing a tag already published.

## Dashboards and alert rules

A unit's live in its folder, `telemetry/dashboards/<kind>.json` and
`telemetry/alerts/<name>.yaml`, a Service's here and an application's in its
own repository ([ADR-033](../decisions/033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)).
They ship with the unit's next deploy, provisioned from its primary release
alone (a Service, an application's `prod`, a shared application), and checked
in every environment, so a bad file fails staging first. A rule removed stays
in Grafana's database until a `deleteRules` file deletes it. How a dashboard is
built is the `studio-observability` skill and
[ADR-027](../decisions/027-a-dashboard-answers-one-audience-and-its-identity-is-derived.md).
