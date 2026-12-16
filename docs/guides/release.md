# Releasing

How a change reaches the cluster. This repository ships four things: the
platform (every Service and the `cluster` release), the `manifest` chart every
application deploys through, the images it builds for tools that ship none,
and each unit's dashboards and alert rules. What each workflow does is
[CI](../reference/ci.md); what a change owes before it is merged is
[Develop](develop.md#before-you-commit).

## The platform

A merge to main starts `main.yaml`. The Check jobs run first, including the
upgrade test. When the change affects the platform, Deploy builds the images,
applies `platform.yml` over the tailnet, publishes the chart and runs Verify
from both vantages. Each job checks out the same commit.

Follow that commit in the Main run. A manual dispatch runs the same pipeline.
Wait for the run to finish before deploying from the Mac. Concurrent Helm
upgrades can leave a release in `pending-upgrade`.

From the Mac, `make diff` previews a deploy and `make deploy-platform` runs
one. The host layer is never deployed by CI: a change under a host role ships
with `make deploy`.

## The manifest chart

The Publish job runs `src/scripts/chart.sh publish`. It publishes
`src/kubernetes/charts/manifest` to `oci://registry.internal.jterrazz.com/charts/manifest`
and tags the commit `manifest-v<version>`. Zot accepts a version once.
If it exists, the job verifies its digest and fails on a mismatch.

A change to the packaged files bumps the version and adds its digest in the
same commit ([Develop](develop.md#before-you-commit)). In studio-actions,
`make pin-chart VERSION=<version>` updates `chart.lock` for every application.

## Images built here

A Service whose folder holds `image/Dockerfile` (OpenKnowledge) has its
image built, scanned with Trivy and pushed by `.github/workflows/images.yaml`,
which Deploy calls before it applies the platform. The manifest names the tag,
`<upstream version>-<revision>`; a published tag is never rebuilt, so a change
to the Dockerfile ships by a new revision in the manifest. The Images
workflow also accepts a manual run for a branch that needs an image before
the merge.

## Dashboards and alert rules

A unit's live in its folder, `telemetry/dashboards/<kind>.json` and
`telemetry/alerts/<name>.yaml`, a Service's here and an application's in its
own repository ([ADR-033](../decisions/033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)).
They ship with the unit's next deploy, provisioned from its primary release
alone (a Service, an application's `prod`, a shared application), and checked
in every environment, so a bad file fails staging first. A rule removed stays
in Grafana's database until a `deleteRules` file deletes it. How a dashboard is
built is the `studio-telemetry` skill and
[ADR-027](../decisions/027-a-dashboard-answers-one-audience-and-its-identity-is-derived.md).
