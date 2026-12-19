# CI

The seven workflows of this repository, what triggers each and what each
proves. For someone who merged a change and wants to know what happens next,
or who reads a red run. How a change travels from a commit to the cluster is
explained in [Delivery](../concepts/delivery.md); what each check proves is
[Test](../guides/test.md).

The required job **Platform checks** verifies every base job and the exact
Upgrade test outcome. Only a change outside the platform permits a skip.

Source: the seven files under `.github/workflows/`. An application's pipeline
is not here: it lives in
[studio-actions](https://github.com/jterrazz/studio-actions) and is described
by [the deploy contract](deploy-contract.md).

## One pipeline for one commit

```mermaid
flowchart LR
  PR["pull request"] --> CHK
  PUSH["push to main"] --> MAIN["Main"]
  MAIN --> CHK["Check<br/>tree checks, upgrade test"]

  CHK -->|"Main + platform change"| DEP["Deploy"]
  CHK -->|"PR, standalone Check or no platform change"| STOP["nothing deployed"]

  subgraph DEP_S["Deploy, same commit"]
    IMG["Images"] --> PLAT["Deploy platform<br/>platform.yml, host contract"]
    PLAT --> PUB["Publish manifest chart"]
    PUB --> VER["Verify<br/>Watch, two vantages"]
  end
  DEP --> IMG

  CRON["daily 07:17 UTC"] --> WATCH["Watch"]
```

| Workflow | Triggered by | Does |
| --- | --- | --- |
| `main.yaml` | a push to `main`, or by hand | calls Check, then Deploy for the same commit when Check's plan says the platform changed |
| `check.yaml` | a pull request, Main, or by hand with a base revision | the tree checks, and the upgrade test when the platform changed |
| `deploy.yaml` | Main, or by hand (redeploys `main`) | Images, the platform layer, the chart's publication, then Verify |
| `images.yaml` | Deploy, or by hand | builds, scans and publishes each image the tree builds itself, once per tag |
| `watch.yaml` | daily at 07:17 UTC, Deploy (as Verify), or by hand | the platform contract against the live cluster, from the tailnet then from the internet |
| `drift.yaml` | daily at 06:43 UTC or by hand | runs site.yml in check mode and reports task names without sensitive diffs |
| `warn.yaml` | a failed run of one of the six workflows above on `main` | reads the [warning webhook](secrets.md#read-by-warn) over OIDC and links the failed run in Slack |

## Check

Local `make check` runs the tree gates. CI adds planning, the isolated
alert engine and, for platform changes, a disposable cluster.

| Job | Runs | Proves |
| --- | --- | --- |
| Plan | a diff against the base | whether the change can move the platform |
| Scripts | `make check-versions check-scripts check-workflows` | tool pins, shell, the offline script and role tests, the workflows |
| Docs | `make check-docs` | the manual's layout, prose, comments, names, no credential |
| Specs | `make check-specs` | the platform contract's own project |
| Ansible | `make check-ansible` | the roles and both playbooks |
| Kubernetes | `make check-charts check-alerts check-reference test` | both charts, the catalog, the names, every alert rule on synthetic series, the generated reference pages, the alert engine and recovery tests in containers |
| Secrets | `make check-secrets` | no credential in the tree |
| Upgrade test | `platform.yml` on a throwaway k3d cluster: the base tree, then this one | the releases apply over the previous tree, and the cluster and admission contracts hold ([ADR-021](../decisions/021-the-deploy-is-tested-on-a-throwaway-k3d-cluster.md)) |

Scripts and Kubernetes use an isolated Docker configuration to pull
public test images. A registry login on the runner can fail before
PostgreSQL or Grafana even starts.

The plan says the platform changed when the diff touches `Makefile`, `tools/`, `versions.yaml`,
`src/ansible/`, `src/kubernetes/`, `specs/` or one of Main, Check, Deploy, Images and Watch. A
manual run always says so. A change confined to `docs/` and `warn.yaml` runs the tree checks alone. A README
under `src/kubernetes/` counts as a platform change too.

The upgrade test runs at the production k3s version with synthetic
credentials. It checks release installation, network isolation, cold
start of the probes and signed identities against a local issuer.
The full services need live data and credentials.

## Reading Main

The platform summary reads only job metadata for the run, including
the latest attempt of each job. It reports durations and local checks.
A missing gate fails the summary. If Deploy passed before a later
failure, inspect the live state before retrying.

## Deploy

Main waits for Check through `needs`. A standalone manual Deploy
has no such dependency. Its four stages run in order, one deploy at a time (the concurrency
group `deploy-platform` queues, never cancels).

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
4. **Verify.** The Watch jobs: a deploy is green only once the platform
   answers as its contract says
   ([ADR-022](../decisions/022-the-platform-contract-is-a-typescript-suite-run-from-two-vantages.md)).

The host layer (`host.yml`: the VM, k3s, the firewall, the backups) is not
deployed by CI. It runs from the Mac, with `make deploy`.

## Watch

Two jobs, two vantages. The tailnet job checks routes, certificates, cluster
invariants and health, and snapshots the IngressRoutes. The internet job,
never on the tailnet, stands where an outsider does: public routes answer,
private hosts do not. It reads the snapshot, since it cannot reach the API
server.

The daily run catches what no deploy triggers, beside the Grafana alerts. A
cancelled observation would read as unknown, so Watch is never cancelled.

## Why one pipeline

Until 2026-12-16, Deploy was a separate workflow started by `workflow_run`
when Check finished, and the upgrade test was found by its display name. Two
things went wrong with that shape:

- **The run did not say what it deployed.** On 2026-12-15 at 21:00, two
  Deploy runs showed one commit as their head and checked out the previous
  one. A security fix was reported deployed while the unprotected version
  still answered. It was caught by probing the route, not by the run.
- **A merge and its deploy were seven minutes apart**, with nothing linking
  them. A local deploy started in that gap crossed the CI deploy and left a
  Helm release pending.

One workflow now expresses the dependencies between checks, images, deploy,
publication and verification for a single commit, with `needs` and
`workflow_call` rather than a trigger and a name
([ADR-043](../decisions/043-sharing.md)).

## What can go wrong

| Symptom | Cause | Gesture |
| --- | --- | --- |
| Main is green and nothing deployed | the plan found no platform change | expected for a change to the manual; run Deploy by hand to force one |
| Deploy fails joining the tailnet | the job's OIDC subject is not the one the tailnet trusts. The job has no `environment:` on purpose: it rewrites the subject | do not add an environment to the deploy job |
| Images fails on a tag | the tag does not start with the version its Dockerfile installs, or a critical vulnerability has a published fix | bump the revision in the manifest's tag; fix or state the exception in the unit's `.trivyignore.yaml` |
| Publish refuses the chart | the packaged chart's digest is not its version's line | a published version is frozen: bump the version ([Release](../guides/release.md)) |
| Verify is red on the tailnet alone | a route, a certificate or a workload does not hold its contract | read the failing spec, then [Operate](../guides/operate.md) |
| A deploy from the Mac while CI deploys | two `helmfile apply` cross | never deploy locally while a Deploy runs |
