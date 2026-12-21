# Testing

What proves a change, in which order, and what nothing proves. Four kinds of
evidence exist, and each sees what the others cannot.

> Before: [Develop](develop.md). Next: [Release](release.md). Every job is in
> [CI](../reference/ci.md).

| Evidence | Command | Runs on | Cannot see |
| --- | --- | --- | --- |
| **The tree** | `make check` | your checkout | an installation |
| **Real engines** | `make test` | isolated containers | the real platform |
| **A rehearsed deploy** | `make rehearse` | a disposable CI runner | real secrets, real data |
| **The live platform** | `make test VANTAGE=…` | CI after a deploy, or a Mac | what breaks tomorrow |

## 1. Run the tree-side checks

`make check` runs them all, and `make doctor` lists the tools they need.

| Target | Proves |
| --- | --- |
| `check-versions` | derived tool requirements match `versions.yaml` |
| `check-alerts` | each metric rule stays silent, fires and clears on invented data; every alert has a runbook |
| `check-scripts` | ShellCheck, then the scripts' own tests, the nightly export included, on fakes |
| `check-yaml` | YAML style and structure |
| `check-ansible` | lint, syntax, and roles run on invented input |
| `check-charts` | derived files are fresh, names follow the grammar, both charts pass their tests, every release renders |
| `check-workflows` | the workflows are valid and safe |
| `check-secrets` | no credential in the tree |
| `check-docs` | the manual's layout, prose and links |
| `check-specs` | the live suite compiles and lints |

**The chart renders nothing by default**, so CI only exercises what its
fixtures reach, in `src/kubernetes/charts/manifest/ci/`. Each is invented and
named for a shape: a public site, an API with storage, a relay. Nothing can
detect a template branch without a fixture, so add the values that reach yours
in the same change. Every real service is rendered as well.

## 2. Test an alert

An untested alert is a hypothesis. `make check-alerts` replays each metric rule
on the series written beside it, in `<unit>/tests/<group>.cases.yaml`.
`make test` then starts a real Grafana in containers and follows a
notification to a test receiver. Writing the cases is
[Add an alert](add-an-alert.md).

## The rehearsed deploy

When a change can move the platform, Check deploys it for real, on a throwaway
cluster at production's k3s version: first the base tree, then yours on top
([ADR-021](../decisions/021-the-deploy-is-tested-on-a-throwaway-k3d-cluster.md)).

It proves that:

- every release upgrades from the previous tree: schemas, Pod Security,
  admission, immutable fields;
- every volume keeps its binding, and every data directory its content;
- the network policies block and admit what they should, also after the cluster
  is killed and restarted;
- the API server accepts the right GitHub identities and refuses the wrong
  ones;
- the admission rules refuse what an application may not write.

It does **not** prove that pods start. Its secrets are dummies, so most
cannot.

`make rehearse` runs only on a disposable Linux arm64 machine: GitHub's, or one
that says so with `DISPOSABLE_RUNNER=yes`. Never point it at a workstation or
the node.

## 3. Read the live platform

A green deploy is not a working site. The suite in `specs/` reads the live
objects and checks them. Each route carries its own expectations, stamped by the
chart, so a route added yesterday is tested today
([ADR-022](../decisions/022-the-platform-contract-is-a-typescript-suite-run-from-two-vantages.md)).

```bash
make test VANTAGE=auto      # tailnet or internet, from this Mac's Tailscale
make test VANTAGE=node      # the machine itself, through OrbStack
```

**Two vantages are needed.** A machine on the tailnet reaches the private hosts,
so it can never prove that the internet cannot. CI runs both after each deploy
and every day at 07:17 UTC.

| Folder in `specs/specs/` | Proves |
| --- | --- |
| `api/routes/` | public and private routes answer as declared; protected ones refuse without credentials |
| `api/certificates/` | valid certificates, more than 21 days from expiry |
| `api/boundary/` | from the internet, a private host is refused |
| `policy/` | who may read Secrets, which entrance each route uses, namespaces, network policies, the MCP gateway's key |
| `delivery/`, `secrets/`, `health/` | the running image is the declared one, secrets sync, workloads and volumes are ready |
| `node/` | sshd, firewall, encryption, resolvers, file modes, kernel settings |
| `admission/` | what an application is refused. On the throwaway cluster only |

**Every private route has one entry** in
`src/kubernetes/policy/private-routes.yaml`, with the refusal it owes to someone
without access. The suite fails if the file and the live routes differ. From the
internet it asks two things: the private host never answers directly, and its
name sent to a public address gets a 403.

Never repeat a failed login on the live model gateway: it would ban the proxy
that every client shares. An isolated test covers that refusal.

Run a subset with `cd specs && npx vitest --run <path>`. With
`CLUSTER_KUBECTL=` empty, the suite uses your kubeconfig instead of `orb`.

## 4. Test the backups for real

`make test` starts the PostgreSQL and ClickHouse versions the cluster runs,
exports them with the node's own script, restores the result, and checks that a
falsified row count is refused. The proof on real data is weekly
([Back up and restore](back-up-and-restore.md#2-prove-a-night-restores)).

## Where a test lives

Beside what it proves ([Sharing](../concepts/sharing.md)).

| What it proves | Location |
| --- | --- |
| a chart | `charts/<chart>/tests/`, fixtures in `charts/manifest/ci/` |
| a unit's config or rules | `<unit>/tests/` |
| a script or a role | its own `tests/` folder |
| the order of releases | `src/kubernetes/tests/` |
| the live platform | `specs/specs/` |
| an application's manifest | that application's repository |

A real application's name appears in a test only when it is the policy under
test.

## Prove it

A change is proved when four things are green:

1. `make check`, on your machine;
2. the pull request's Check;
3. Verify from both vantages, at the end of the run on `main`;
4. the checks of the units you touched, in Studio OS.

## What nothing proves

- **That a deploy changes only what it should.** Read `make diff`, and
  `make diff-live` from the tailnet.
- **That a new check holds**, before the prober runs it on the live unit.
- **That a template branch without a fixture works.**
- **That an alert reaches Slack in production.** Test both heartbeats
  separately ([Connect alert monitors](connect-alert-monitors.md)).

## If it goes wrong

| Red job | Read first |
| --- | --- |
| A job on the tree | the same `make` target, locally: identical output |
| Upgrade test | the failing release at the end of the log. Usually an immutable field or an admission refusal |
| Smoke · tailnet | compare the assertion's connection error with the run's **Diagnose tailnet connectivity** step: Tailscale, DNS and TLS as the runner saw them. Then run `make test VANTAGE=auto` from a Mac. If it passes, the fault is on the runner's side |
| Smoke · internet, on the boundary | a private host exposed `to: [internet]` |
| Host contract | the named spec in `specs/specs/node/`, then its role |
