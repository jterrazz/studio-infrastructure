# CI

Every workflow of this repository: when it runs, what it does, how to read it. The path of
a change is [Delivery](../concepts/delivery.md). The applications' pipelines are in
[studio-actions](https://github.com/jterrazz/studio-actions).

| Workflow | Runs | Does |
| --- | --- | --- |
| **Check** | on a pull request, and first in Main | everything `make check` and `make test` do, then the upgrade test |
| **Main** | on a push to `main` | Check, then Deploy if the change touches the platform |
| **Deploy** | from Main, or by hand | images, platform, chart, Verify |
| **Watch** | after a deploy, every day at 07:17 UTC, or by hand | questions the live platform |
| **Warn** | when a run on `main` fails | sends one message to `#alerts-warning` |

All of them are in [`.github/workflows/`](../../.github/workflows/).

## Check

[`plan.py`](../../tools/checks/plan.py) reads the change and decides whether it can move the
platform. If it can, the **upgrade test** is required: a real deploy on a throwaway cluster
([Test](../guides/test.md#the-rehearsed-deploy)). A unit's README alone does not count as a
platform change. A manual run, or a missing history, always does.

**Platform checks** is the job that decides. It requires every other to have passed, and the
upgrade test to have passed or been rightly skipped.

## Deploy

Four stages, in order, one deploy at a time:

1. **Images.** For each service that builds its own, the manifest names a tag. If the
   registry has it, nothing is built. If not, the image is built, scanned, then tagged.
2. **Platform.** The runner joins the private network with its GitHub identity, connects to
   the node and runs `platform.yml`. The machine's own tests follow.
3. **Chart.** The version is published if it is new. If it exists with another digest, the
   job fails.
4. **Verify.** Watch's two test jobs.

`host.yml`, which configures the machine itself, is not deployed here. It runs from the Mac
with `make deploy`.

Run by hand, Deploy does not wait for Check. Prefer running Main.

## Watch

| Job | Stands | Proves |
| --- | --- | --- |
| **Smoke · tailnet** | on the private network | routes, certificates, permissions and health. It also records the list of routes for the next job. When it fails, it prints its tailnet, DNS and TLS state, without addresses, since the logs are public |
| **Smoke · internet** | outside | public sites answer, private ones do not |
| **Site drift** | on the private network | the machine and the platform still match this repository |

After a deploy, only the first two run. Every day, all three must pass before Watch sends its
sign of life to Better Stack. `renew_heartbeat` sends it from a manual run, to replace a
daily run that was missed.

## If it goes wrong

| Symptom | Cause | Gesture |
| --- | --- | --- |
| Main is green and nothing was deployed | the change does not touch the platform | expected. Run Deploy by hand to force one |
| Deploy passed, then something failed | the new version is live | look at the platform before you rerun. Nothing is rolled back |
| Deploy cannot join the network | its GitHub identity changed | the job must have no `environment:`, which would change it |
| Images refuses a tag | the tag does not start with the version installed, or a critical flaw has a fix | raise the revision, or justify the exception in the unit's `.trivyignore.yaml` |
| The chart is refused | its content changed, its version did not | raise it ([Develop](../guides/develop.md#before-you-commit)) |
| Only the tailnet job is red | a route, certificate or workload is wrong, or the runner lost its connection | read the run's **Diagnose tailnet connectivity** step, then run `make test VANTAGE=auto` from a Mac. If it passes, the fault is on the runner's side |

Never deploy from the Mac while a Deploy runs: the two would leave a release stuck.
