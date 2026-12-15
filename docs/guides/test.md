# Testing

What proves a change here, and what nothing proves. The evidence is of three
kinds: tree-side checks, which read files and render templates with no cluster;
the upgrade test, which runs the real deploy against a throwaway cluster; and
the platform contract, a TypeScript suite run against the deployed state from
two vantages. The workflows that carry them are [CI](../reference/ci.md).

## Where a test lives

A test lives beside what it proves and belongs to the owner of the thing under
test. A platform test that needs an application's manifest is testing the
wrong thing: the chart's behaviour is proved on synthetic values, and the
application's use of it in the application's own CI.

| Layer                                  | Location                                                   | Tool                                    | Owner                     |
| -------------------------------------- | ---------------------------------------------------------- | --------------------------------------- | ------------------------- |
| a chart's behaviour                    | `charts/<chart>/tests/*_test.yaml`                         | helm-unittest, synthetic values only    | this repository           |
| a chart's test inputs                  | `charts/<chart>/ci/<scenario>-values.yaml`                 | the Helm `ci/` convention, kubeconform  | this repository           |
| the contract the chart offers apps     | `charts/manifest/values.schema.json`                       | the schema, enforced at every render    | this repository (provider) |
| an application's use of that contract  | the application's `.infrastructure/manifest.yaml`          | studio-actions `scripts/manifest.sh`, against the pinned chart and this repository's host grants | the application (consumer) |
| a script's behaviour                   | `src/scripts/tests/<script>.test.sh`                       | bash, synthetic inputs                  | this repository           |
| an Ansible role                        | `src/ansible/roles/<role>/tests/`                           | ansible-playbook on synthetic inputs, the upgrade test | this repository      |
| the live platform contract             | `specs/specs/`                                             | vitest on `@jterrazz/test`              | this repository           |
| an application's behaviour             | the application's repository                               | its own `make test`                     | the application           |

The names of real applications appear in a test only where they are the
policy under test: a grant (`files/grants.yaml`, `applicationHosts`,
`repositoryApplications`), or a service's consent to its client.

## The tree-side checks

`make check` (alias `make lint`) is the local form of `check.yaml`'s tree-side jobs:

| Check                                                                     | Proves                                                                                           |
| ------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------ |
| `shellcheck` on `src/scripts/`, its `lib/` and `tests/`, and `roles/backup/files/` | the shell is not quietly wrong: quoting, unset variables, word splitting                |
| `src/scripts/tests/studio-export.test.sh`                                 | the node's nightly export against a fake cluster: what is exported, skipped, sealed, counted, pruned, and what a failure leaves |
| `src/scripts/tests/alert-relay-port.test.sh`                              | Grafana's contact point dials a port the chart serves for a shared relay      |
| `src/scripts/tests/grafana-folders.test.sh`                               | the deploy authenticates with the variable names in the rendered alerts sidecar and removes orphaned rules and empty folders without losing dashboards |
| `src/scripts/tests/mcp-gateway.test.sh`                                   | every MCP server a unit declares is held by the gateway or waits for its credential, and clients are ServiceAccounts |
| `src/scripts/tests/helmfile-passes.test.sh`                               | each release lands in the right pass: an operator's own objects before the operator              |
| `ansible-lint -c src/ansible/.ansible-lint src/ansible/`                  | the whole Ansible tree, roles, templates and inventories                                         |
| `helm lint` of `cluster`, and of `manifest` against `ci/test-values.yaml` | the charts render, and render something                                                          |
| `src/scripts/catalog.sh --check`                                          | the catalog the chart ships is the tree's                                                        |
| `src/scripts/tests/record-schema.test.sh`                                 | the Record schema kubeconform reads is the CRD's                                                 |
| `src/scripts/tests/chart-pin.test.sh`                                     | the packaged `manifest` chart is the digest recorded for its version                             |
| `helm unittest --strict` on `manifest` and `cluster`                      | what the templates computed, every volume's directory included; `--strict` makes a typo'd assertion an error |
| `actionlint`                                                              | the workflow files                                                                               |
| `make check-docs`                                                         | the repository as content: the manual's shape, the Markdown, the comments, the names, no secret  |
| `make check-specs`                                                        | the specs project against its own toolchain: types, lint, format, `@jterrazz/test`'s conventions |

actionlint, helm-unittest, `make check-docs` and `make check-specs` skip softly on a
machine without them, because CI runs every one unconditionally; any other
missing tool fails `make check`.

### What only CI runs

- **`ansible-playbook --syntax-check`** of both playbooks, each against the
  inventory that runs it.
- **kubeconform** over the `cluster` chart and over `manifest` rendered with
  each fixture in each environment it declares, every synthetic scenario
  included, with the Record's and the InfisicalSecret's schemas from
  `charts/manifest/ci/kubeconform/` (the Record's generated from its CRD, with
  a drift guard). Never `-ignore-missing-schemas`; the one kind skipped by name
  is `CustomResourceDefinition`, which no catalog describes and the upgrade
  test installs ([ADR-020](../decisions/020-validation-gates-fail-loudly-and-pin-what-they-run.md)).
- **`helmfile template`** over every declared release: a bad chart version, a
  moved values file or a dangling `needs:` fails here, not mid-deploy.
- **gitleaks** over the checked-out tree, never the history, which holds
  rotated credentials.

### The fixtures are the validation contract

The chart renders nothing with default values, so CI exercises only what its
fixtures reach, under `src/kubernetes/charts/manifest/ci/`:

| Fixture                                 | Reaches                                                                                  |
| --------------------------------------- | ---------------------------------------------------------------------------------------- |
| `test-values.yaml`                      | an Application, every key, in `prod` and `staging`                                       |
| `application-shared-values.yaml`        | the smallest shared Application                                                          |
| `api-with-storage-values.yaml`          | an API in two environments that differ: startup task, secrets, a volume, an `mcp` entry |
| `web-public-values.yaml`                | a public site with redirects, at the heap-cap threshold                                  |
| `web-tailnet-with-storage-values.yaml`  | a tailnet-only app with a database and two checks                                        |
| `shared-relay-values.yaml`              | a shared relay only a platform service calls, with a tailnet status page                 |
| `shared-reader-values.yaml`             | the shape of a platform reader; `grants_test.yaml` renders it under the granted names    |
| `service-workloads-values.yaml`         | a Service of several workloads and volumes                                               |
| `service-chart-values.yaml`             | a Service beside an upstream chart                                                       |
| `service-bundled-values.yaml`           | a Service k3s bundles                                                                    |

Every fixture is synthetic, named after the scenario it reaches, never after an
application: the platform keeps no copy of an application's manifest
([architecture](../concepts/architecture.md#the-platform-knows-an-application-by-its-grants-and-its-records)).
Each application renders its own manifest against the pinned chart in its own
CI, on every pull request and before every build (studio-actions,
`scripts/manifest.sh`), and checks there that the platform grants each host it
routes.

Every Service of the tree is rendered too, by the snapshot suite. Nothing can
tell a new branch went unfixtured: adding a branch means adding the values
that reach it, in the same change. A failing snapshot is read before
`helm unittest -u` regenerates it.

## The upgrade test runs the deploy itself

The Upgrade test (a job of `check.yaml`) creates a k3d cluster at the production k3s version and
runs the real `platform.yml` twice: from the base tree (the pull request's
base, the commit before a push, or a dispatched `base`; `HEAD` tests a re-run),
then from this one. It proves every release applies on top of the previous
tree: schemas, Pod Security, the two admission policies, immutable fields, a
task that breaks on a re-run. Each pass ends on `helm list --failed`. It then runs
`specs/specs/cluster` and `specs/specs/admission` against the cluster as admin,
never `specs/specs/health`. It does not prove pods start: with dummy secrets
most cannot, nothing syncs and no certificate issues, so
`platform_helm_wait: false` keeps helm from waiting
([ADR-021](../decisions/021-the-deploy-is-tested-on-a-throwaway-k3d-cluster.md)).

## What a deploy proves

A green playbook is not "the site loads". An apply can succeed and leave a
service unreachable, or leave a door open nothing reached for. The platform
contract closes both gaps, read from the live objects rather than from a list
([ADR-022](../decisions/022-the-platform-contract-is-a-typescript-suite-run-from-two-vantages.md)):
every IngressRoute carries its expectations as `studio.jterrazz.com/smoke-*`
annotations, which the charts stamp, so a route an app added yesterday is
probed today with no edit here.

### The suite, file by file

`specs/` is a TypeScript project of its own, its suite under `specs/specs/`:

| Specs                                             | Proves                                                                                                                                 | Runs from                |
| ------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------- | ------------------------ |
| `api/routes/public.spec.ts`                       | every public route answers its contract through the tunnel, a redirect its `Location`                                                  | either vantage           |
| `api/routes/private.spec.ts`                      | every tailnet-only route answers its contract                                                                                          | the tailnet              |
| `api/certificates/{public,private}`               | every host presents a trusted certificate that covers it, 15 days or more from expiry                                                  | the host's vantage       |
| `api/boundary/internet.spec.ts`                   | a private host never answers, and a public host refuses a request naming a private one                                                 | the internet only        |
| `cluster/rbac/secrets.test.ts`                    | exactly the allow-listed service accounts may list Secrets cluster-wide                                                                | the API server           |
| `cluster/rbac/github-actions.test.ts`             | the app deployers may create namespaces, and neither list Secrets nor exec anywhere                                                    | the API server           |
| `cluster/traefik/service.test.ts`                 | no Service holds a nodePort, and Traefik admits `100.64.0.0/10` alone                                                                  | the API server           |
| `cluster/traefik/entrypoints.test.ts`             | every route sits on `tunnel` or `websecure` alone, no private host on the tunnel, a route published exactly when public                | the API server           |
| `cluster/namespaces/ownership.test.ts`            | every namespace states its tier; a platform one is `platform-*`, an app one `<app>-<env>`, or `<app>` when shared, with its repository | the API server           |
| `cluster/network-policies/`                       | every NetworkPolicy selects pods some controller creates, and every peer it names exists                                               | the API server           |
| `health/workloads/ready.test.ts`                  | every controller runs as many ready pods as it asks for, and every CronJob's last run succeeded                                        | the API server           |
| `health/services/endpoints.test.ts`               | every Service that selects pods has a ready one behind it                                                                              | the API server           |
| `health/certificates/ready.test.ts`               | every Certificate is Ready (the two wildcards)                                                                                         | the API server           |
| `health/secrets/synced.test.ts`                   | every InfisicalSecret syncs from its folder                                                                                            | the API server           |
| `health/volumes/bound.test.ts`                    | every PersistentVolume is Bound and `Retain`                                                                                           | the API server           |
| `admission/app-deployer-ownership/`               | the ownership policy and `record-identity`, admitted and denied, as an app's identity: volumes, routes, secrets, network, Records | k3d, in the upgrade test |
| `admission/host-access/policy.test.ts`            | only kube-system and the two named telemetry agents may touch the host                                                                 | k3d, in the upgrade test |
| `host/`                                           | sshd takes keys alone, the nft guard, no wildcard listener but sshd's, unattended-upgrades, Secret encryption, the Pod Security default, kubelet's resolv.conf and every upstream answering, the data root 0700 and the model login 0600 | the node, as root        |

A status outside the annotated set fails (a 502, a 503 and `unreachable` never
are in it), and so does a certificate within 15 days of expiry: cert-manager
renews at 30, so 15 means renewal has failed for two weeks.

### The two vantages

- **The tailnet** (`watch.yaml`'s first job): routes and certificates of both
  scopes, `specs/specs/cluster` and `specs/specs/health`, reading the cluster as
  `github:jterrazz/studio-infrastructure` through the read-only
  `platform-reader` role. It snapshots the IngressRoutes for the second job.
- **The internet** (the second job, never on the tailnet): the public routes
  and `api/boundary`, against that snapshot.

The host specs run from `deploy.yaml` after the play, over its SSH
connection. `watch.yaml` runs as every platform deploy's Verify, every day at
07:17 UTC, and on demand; Grafana's alerts watch in between.

### Running it from the Mac

The Mac is the internet vantage unless its Tailscale is up, and reaches the
cluster and the node through OrbStack:

```bash
make smoke                   # Tailscale down: public routes and certificates, boundary, cluster, inventory
                             # Tailscale up: the private routes instead of the boundary
make smoke VANTAGE=internet  # force a vantage; the boundary then needs a machine off the tailnet
make test-host               # the node, as root through orb
make test-admission KUBECONFIG=<a k3d kubeconfig>   # a throwaway cluster only
```

`make test-export` is the one test of the backups that runs real engines: with
docker, it starts the PostgreSQL and ClickHouse images the cluster runs, puts
a kubectl shim in front of them, runs the node's export, then
`export-drill.sh` on what it wrote, and checks the drill fails on a falsified
count. It touches no cluster, and CI does not run it.

`make smoke CLUSTER_KUBECTL=` reads `$KUBECONFIG`, then `./kubeconfig.yaml`,
instead of `orb`; `cd specs && npx vitest --run <path>` runs any subset.

## What nothing proves

- **That a deploy changes only what it should.** `make diff` previews it from a
  tailnet client and `make render-diff` compares the tree's render with a git
  ref's; both are habits before a deploy, not gates. `render-diff` does not
  compare `matchExpressions` selectors.
- **That the checks a unit declares hold.** The prober runs them on the live
  cluster; nothing runs them in CI.
- **That last night's export restores.** The alert proves a night was
  written; only `make export-drill`, by hand with the private key, proves it
  loads ([Operate](operate.md#the-restore-drill)).
- **The admission policies on the live cluster.** Their cases impersonate apps
  and offer host-touching pods, so they run on k3d against the same manifests.
- **A template branch no fixture reaches** ([above](#the-fixtures-are-the-validation-contract)).
- **A stale vendored InfisicalSecret schema** still validates
  ([Hand-synced pairs](../reference/hand-synced-pairs.md)).
