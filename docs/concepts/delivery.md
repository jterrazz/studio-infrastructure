# Delivery

A change reaches the cluster by exactly two roads. The platform is deployed
by this repository's pipeline, on platform changes to `main`. An application is
deployed by its own repository's pipeline, through a chart this repository
publishes. Nothing is deployed by a controller watching git, and nothing is
deployed by hand without going back through CI. This page explains both
roads and what proves a deploy.

> **For:** anyone about to merge a change, here or in an application's
> repository. **Before:** [Units](units.md). **Next:**
> [Develop](../guides/develop.md), [Test](../guides/test.md),
> [Release](../guides/release.md), and the [CI reference](../reference/ci.md).

## Why it exists in this form

Two forces pull apart. The platform must be able to change a service without
asking seven application repositories, and an application must be able to
ship ten times a day without a commit here. The published chart is the hinge:
the platform versions a contract, each application pins the version it has
proved itself against, and neither waits for the other.

## CI runners

Public repositories use GitHub-hosted runners. A public pull request can
change the workflow that runs it. No public repository gets a runner on
the agents' Mac. Private applications use a temporary Linux VM there to
save the account's included minutes. Privileged Docker builds and k3d
rehearsals belong off the production node. A future iOS build needs a
macOS VM on a Mac.

The Mac asks GitHub for a just-in-time runner for one private repository
after a job queues. Each job boots its own disposable disk over a clean
image. No host directory is mounted. A user-mode network blocks access
to the Mac and private networks. A deployment joins the tailnet inside
the guest with the job's identity. The registration credential stays on
the Mac. The guest and its writable disk go away after one job.

An offline runner leaves a job queued. [Recover a runner](../guides/operate.md#ci-runners)
before retrying a release.

## Road one: the platform

```mermaid
flowchart LR
  pr["Pull request"] --> check["Check<br/>tree-side gates,<br/>upgrade test on k3d"]
  check --> merge["Merge to main"]
  merge --> main["Main pipeline"]

  subgraph main_p["One pipeline, one commit"]
    c2["Check"] --> img["Images"]
    img --> dep["Deploy:<br/>Ansible platform play,<br/>helmfile apply"]
    dep --> pub["Publish the chart"]
    pub --> ver["Verify:<br/>the platform contract<br/>from two vantages"]
  end

  main --> c2
```

- **Check** runs on every pull request: linters, the charts' unit tests and
  snapshots, the alert rule tests, the generated files' drift checks, a
  secret scan, and for platform changes an upgrade test that deploys the base revision then
  the new one onto a throwaway k3d cluster
  ([ADR-021](../decisions/021-the-deploy-is-tested-on-a-throwaway-k3d-cluster.md)).
  `make check` runs the tree checks. CI adds the isolated alert engine
  and the upgrade rehearsal.
- **Deploy** runs only when the change can move a deployed resource. It joins
  the tailnet, runs the platform play over ssh, and the play runs the
  helmfile on the node.
- **Publish** pushes the manifest chart when its version is new. A version is
  frozen by a digest recorded in the repository, and the registry refuses to
  overwrite one.
- **Verify** runs the platform contract, the TypeScript suite in `specs/`,
  once from a tailnet runner and once from a plain internet runner
  ([ADR-022](../decisions/022-the-platform-contract-is-a-typescript-suite-run-from-two-vantages.md)).
  The same suite runs every morning as **Watch**, so a drift with no deploy is
  seen within a day.

All of it is one pipeline for one commit. Until December 2026 the deploy was
a second workflow triggered when the first one completed. On 15 December a
run displayed one commit and checked out another, and a security fix stayed
undeployed until someone compared the two. One workflow that expresses its
dependencies with `needs` cannot do that.

## Road two: an application

```mermaid
flowchart LR
  push["Push to main,<br/>or a version tag"] --> gate["Manifest gate:<br/>render against the pinned chart"]
  gate --> build["Build and scan<br/>the image"]
  build --> check["Wait for checks and scan"]
  check --> deploy["helm upgrade,<br/>as the repository's<br/>GitHub identity"]
  deploy --> adm["Admission:<br/>ownership, shape<br/>and grants"]

  chart["Published chart<br/>version + digest"] -.-> gate
  chart -.-> deploy
```

An application's repository owns its `.infrastructure/manifest.yaml` and
calls shared workflows from `jterrazz/studio-actions`. Each environment in
the manifest says how it ships: `deploy: push` on every push to `main`,
`deploy: release` on a version tag. The job authenticates with its GitHub
OIDC token and stores no secret ([Security](security.md)).

The application pins a pair: the chart's version and its digest. Its CI
pulls the version, recomputes the digest, and refuses a mismatch. A commit
here that changes no packaged chart file therefore never breaks an
application's build. What the two repositories owe each other is
[the deploy contract](../reference/deploy-contract.md).

## What a version of the chart means

The chart carries more than templates: the manifest schema, the naming
grammar, the catalog of what every service exposes, and the script that
collects a deploy's context. So anything an application must read the same
way as the platform travels in one versioned package
([Sharing](sharing.md)).

Any change to a packaged file bumps the version and records a new digest. An
application receives it by moving its pin. A breaking change is a major
version, and the platform accepts both shapes only for the duration of the
window in which every application moves.

## What was rejected

- **GitOps (Argo CD, Flux).** An always-on controller with cluster-wide
  credentials, to replace one command that CI already runs. With one
  cluster, there is no fleet to reconcile.
- **Deploying applications from this repository.** A central list of
  applications is exactly what [The boundary](boundary.md) forbids, and it
  would put every application's release behind this repository's pipeline.
- **`workflow_run` between Check and Deploy**: the anomaly described above.
- **Unpinned charts.** "Latest" would let a platform commit break an
  application's deploy at a time nobody chose.
- **`@latest` tools in CI.** Every tool version is pinned in one file,
  `versions.yaml`, so a green tree does not turn red the day a tool ships a
  release ([ADR-020](../decisions/020-validation-gates-fail-loudly-and-pin-what-they-run.md)).

## What can go wrong

| Situation | What happens | What to do |
| --- | --- | --- |
| A local deploy runs while CI deploys | two helmfile runs collide and leave a release pending | never deploy from the Mac during a CI deploy; check the pipeline first |
| The pipeline is green but the change is not live | the run may not have deployed the commit it displays | read the checked-out commit in the log ([Release](../guides/release.md)) |
| An application depends on a service change | it does not see it until it moves its chart pin | publish the chart, then bump the pin in the application |
| A provider is renamed while its consumer is not redeployed | the consumer calls a name that no longer resolves | switch both in one window ([Rename a host](../guides/rename-a-host.md)) |
| The registry is unreachable from a runner | builds and deploys fail at the push or pull | the registry's check and the tailnet path, in [Operate](../guides/operate.md) |

## Where it lives

- The workflows: `.github/workflows/` (`main`, `check`, `deploy`, `images`,
  `watch`), described job by job in [CI](../reference/ci.md).
- The chart's version and digests: `src/kubernetes/charts/manifest/Chart.yaml`
  and `src/kubernetes/charts/manifest.digests`, guarded by `make check-chart`.
- The pinned tools: `versions.yaml` ([Versions](../reference/versions.md)).
- The shared application workflows:
  [jterrazz/studio-actions](https://github.com/jterrazz/studio-actions).
