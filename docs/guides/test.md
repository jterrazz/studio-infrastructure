# Test

Four kinds of test guard the platform. Each one sees something the others cannot.

| It tests | Run | Where | It cannot see |
| --- | --- | --- | --- |
| **The files** | `make check` | your computer | whether they install |
| **The real programs** | `make test` | containers | the real platform |
| **A rehearsed deploy** | CI does it | a throwaway cluster | real secrets, real data |
| **The live platform** | `make test VANTAGE=…` | CI after a deploy, or a Mac | what breaks tomorrow |

For most changes, `make check` before the pull request is enough. CI does the rest.

## Check the files

`make check` needs no cluster. `make doctor` lists the tools it uses and which are missing. To
run one part, name it:

| Target | Proves |
| --- | --- |
| `check-versions` | the tools in use match `versions.yaml` |
| `check-alerts` | each metric rule stays quiet, fires and clears on invented data, and every alert says what to do |
| `check-scripts` | the scripts pass ShellCheck and their own tests |
| `check-yaml` | every plain YAML file, including static chart templates |
| `check-ansible` | lint, syntax, and some roles run on invented input |
| `check-charts` | generated files are fresh, the rendered chart examples pass yamllint and every release has a schema |
| `check-workflows` | the workflows are valid and safe |
| `check-secrets` | no credential in the working copy of tracked files or new files visible to Git |
| `check-docs` | the layout, prose and links of these pages |
| `check-specs` | the live tests compile |

`make check-alerts` reads the vmutils archive in small blocks to verify its SHA-256 digest.
`make test` does the same for the Grafana plugin. Both verify downloads before caching them
and recheck cached files before use. If a cached file fails, remove the file named in the error
and rerun the check.

The Kubernetes version in `versions.yaml` selects the API server schema for
`CustomResourceDefinition`. Update the SHA-256 of its v3 `apiextensions.k8s.io` document
with each Kubernetes upgrade, then run `make generate`.

**Did you add a branch to the chart?** Add an example that reaches it, in
`src/kubernetes/charts/manifest/ci/`. The chart renders nothing by default, so no test can notice
a branch that no example uses. The examples are invented and named for a shape: a public site, an
API with storage.

## Try the real programs

`make test` starts real databases, a real Grafana and a real gateway in containers. It needs
Docker.

- **Backups**: it exports PostgreSQL and ClickHouse with the script the platform uses, restores
  them, and checks that a falsified row count is refused.
- **Alerts**: a rule fires in Grafana, and its message reaches a test receiver.
- **Access**: the gateways refuse what they should.

Real data is proved separately, by a
[restore every week](back-up-and-restore.md#2-prove-a-night-restores).

## The rehearsed deploy

When a change can move the platform, CI deploys it for real, on a throwaway cluster with the same
Kubernetes version. It installs today's platform first, then your change on top, as the real
deploy will ([why](../decisions/021-the-deploy-is-tested-on-a-throwaway-k3d-cluster.md)).

It proves that:

- every release upgrades from the one before it;
- every volume keeps its directory, and every directory its content;
- the network lets through what it should and blocks the rest, even after a crash;
- the right GitHub identities may deploy, and the wrong ones may not;
- an application cannot write what its manifest would not produce.

**It does not prove that programs start.** Its secrets are fake, so most of them cannot.

`make rehearse` installs packages on the machine it runs on. It accepts only a disposable Linux
arm64 machine. Never force it on a workstation or on the cluster's machine.

## Question the live platform

A green deploy is not a working site. The tests in `specs/` read what is installed, then check that
it answers as declared. Each address carries its own expected answer, so one added yesterday is
tested today ([why](../decisions/022-the-platform-contract-is-a-typescript-suite-run-from-two-vantages.md)).

They run from three places, called **vantages**:

| Vantage | Stands | Proves |
| --- | --- | --- |
| `internet` | outside | public sites answer, private ones do not |
| `tailnet` | on the private network | routes, permissions, certificates and health |
| `node` | on the cluster's machine | sshd, firewall, encryption, DNS, file modes |

Two are needed for the routes, because a machine inside the private network cannot prove that the
internet stays out.

```sh
make test VANTAGE=auto      # inside or outside, whichever this Mac is
make test VANTAGE=node      # on the cluster's Mac
```

CI runs all three after each deploy, and the first two every day at 07:17 UTC. `internet` covers more
when it can also read the cluster.

**One rule for a private address**: it needs a line in `src/kubernetes/policy/private-routes.yaml`,
with what it answers to someone without access. The tests fail if the file and the live routes
differ.

**Never try a wrong password on a live service** to see it refused. That can lock out everyone who
shares the connection. An isolated copy tests it.

To run one part, use `cd specs && npx vitest --run <path>`. It reaches the cluster with your own
kubeconfig, or through the `CLUSTER_KUBECTL` command.

Run `npm ls --prefix specs minimatch qs` to see which versions the test tools load.
The overrides in `specs/package.json` give Stryker a patched version of `minimatch` and
its HTTP client, `typed-rest-client`, a patched version of `qs`.

When either tool requests a fixed version itself, remove that override and refresh the lockfile.
Run `npm audit --prefix specs` and `make check` to verify the change.

## Where a test lives

Beside what it proves.

| It proves | Put it in |
| --- | --- |
| a chart | `charts/<chart>/tests/`, examples in `charts/manifest/ci/` |
| a unit's settings or rules | `<unit>/tests/` |
| a script or a role | its own `tests/` folder |
| the order of releases | `src/kubernetes/tests/` |
| the live platform | `specs/specs/` |
| an application's manifest | that application's repository |

Use an invented name. A real application appears in a test only when the test is about its own
permission.

## What nothing proves

- **That a deploy changes only what it should.** Read `make diff`.
- **That a new check holds.** The prober runs it for the first time on the live unit.
- **That an alert reaches Slack in production.**
  [Test the whole road](../reference/outside.md#test-the-whole-road) by hand.

## If it goes wrong

| Red job | Read first |
| --- | --- |
| A check of the files | the same `make` target on your computer. It prints the same thing |
| Upgrade test | the failing release, at the end of the log. Usually a field Kubernetes refuses to change, or a refused permission |
| Smoke · tailnet | the failed line, then the step **Diagnose tailnet connectivity**: what the runner saw of the network, DNS and TLS. If `make test VANTAGE=auto` passes from a Mac, the fault is the runner's |
| Smoke · internet, on the boundary | a private address was exposed to the internet. Treat it as urgent |
| Host contract | the named test in `specs/specs/node/`, then its role |

## Next

- [Release](release.md): what happens once the tests pass.
- [Add an alert](add-an-alert.md): what watches between two tests.
