# CI runners

How private repositories get CI capacity: one disposable virtual machine per
job, on the agents' Mac. Why they run there is in
[Delivery](../concepts/delivery.md#where-jobs-run). What to type when a job is
stuck is in [Operate](../guides/operate.md#ci-runners).

Source: the controller and exporter in `jterrazz/studio-ci`.

## The life of a job

1. A job queues in a private repository. The controller, on the Mac, asks
   GitHub for a runner registration valid for that one job.
2. It boots a virtual machine on a fresh disk. The machine mounts nothing from
   the Mac, and its network blocks the Mac and private ranges. A deploy joins
   the tailnet from inside, with the job's own identity.
3. The job runs. The machine and its disk are deleted.

The log shows these events, in order: `boot`, `jit` (registration), `busy`,
`discarded`.

| Limit | Value |
| --- | --- |
| Machines at once | 4 |
| Image scans at once | 1 |
| Repositories served | private ones where the App is installed, with a local switch and the repository variable `STUDIO_RUNNER` agreeing |

Changing the variable affects new jobs only; a queued one keeps its labels.
`Scan ·` in a job's name, trailing space included, reserves the scan slot.
Recovery matches the Plan, Build and Deploy jobs by name: test a partial rerun
before renaming one.

## What Studio OS shows

Every minute an exporter on the Mac reads the controller and GitHub, and sends
one document to the node over a restricted SSH key. No GitHub credential
leaves the Mac.

| Shown | Means |
| --- | --- |
| Online | the service runs, its switch is on, and a guest is online or none is needed. It does not prove the next machine will boot |
| Unknown | GitHub's API refused, or the report is older than three minutes |
| No runner listed | normal between two jobs |

Capacity unavailable for fifteen minutes raises a warning, also when the Mac
itself stops reporting.

## The monthly allowance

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

## Install the exporter

After [the runner itself](../guides/operate.md#ci-runners):

1. Create an Ed25519 key at `~/.config/studio-ci-runner/metrics`. Put its
   public half in `src/kubernetes/host/hooks/converge.yml` and deploy.
2. Run `python3 tools/ci/install.py` on the Mac.
3. `launchctl list com.jterrazz.studio-ci-metrics` must show exit status zero,
   and Studio OS a current reading.

If GitHub refuses usage, the founder runs `python3
~/.config/studio-ci-runner/vm/authorize.py` again on that Mac and keeps the
device code private. The permissions are the [GitHub
App's](outside.md#the-github-app).
