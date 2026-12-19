# Testing

What proves a change here, in which order, and what nothing proves. The
evidence comes in four kinds, each seeing what the others cannot: checks on
the tree, alert tests on synthetic series, the real deploy on a throwaway
cluster, and a contract read from the live platform from two vantages.

> **For:** anyone who must decide whether a change is safe, or why a job is red.
> **Before:** [Develop](develop.md), [Delivery](../concepts/delivery.md).
> **Next:** [Release](release.md); the workflows are [CI](../reference/ci.md).

## When to use this

Before a commit (step 1), when a pull request's Check is red (steps 1 and
2), after a deploy (step 3), and when writing a new test, to know where it
lives.

## The proof pyramid

```mermaid
flowchart TB
  L4["4 · The live platform contract<br/>specs/ from the tailnet and from the internet<br/>after every deploy, and daily"]
  L3["3 · The upgrade test<br/>the real platform.yml on k3d, base tree then this one"]
  L2["2 · Alert tests<br/>thresholds on synthetic series, a real Grafana engine"]
  L1["1 · Tree-side checks<br/>lint, schema, unit tests, snapshots, generated files, docs"]

  L1 --> L2 --> L3 --> L4
```

| Layer | Needs | Proves | Cannot prove |
| --- | --- | --- | --- |
| 1 | the tree alone | every file is well formed and every render is the expected one | that it applies on a cluster |
| 2 | the tree, then docker | a rule fires and clears when it should, and reaches a receiver | that the live series look like the synthetic ones |
| 3 | a k3d cluster in CI | every release applies on top of the previous tree; admission admits and denies | that pods start (the secrets are dummies) |
| 4 | the live cluster | routes answer, certificates hold, the boundary is closed | what breaks between two runs (the prober and the rules watch in between) |

## Where a test lives

A test lives beside what it proves and belongs to the owner of the thing
under test ([ADR-043](../decisions/043-sharing.md)). A platform test that
needs an application's manifest is testing the wrong thing: the chart's
behaviour is proved on synthetic values, and the application's use of it in
the application's own CI
([ADR-042](../decisions/042-the-platform-knows-an-application-only-by-its-grants-and-records.md)).

| What is proved | Location | Tool |
| --- | --- | --- |
| a chart's behaviour | `charts/<chart>/tests/*_test.yaml` | helm-unittest, synthetic values only |
| a chart's test inputs | `charts/manifest/ci/<scenario>-values.yaml` | the Helm `ci/` convention, kubeconform |
| the contract the chart offers | `charts/manifest/values.schema.json` | the schema, enforced at every render |
| a unit's own config or rules | `<unit>/tests/` (`*.test.sh`, `*.cases.yaml`) | bash, the alert replayer |
| a script | the owning tool’s `tests/` folder | bash, synthetic inputs |
| an Ansible role | `src/ansible/roles/<role>/tests/` | ansible-playbook on synthetic inputs, bash |
| the helmfile's ordering | `src/kubernetes/tests/helmfile-passes.test.sh` | bash |
| the live platform | `specs/specs/` | vitest on `@jterrazz/test` |
| an application's manifest and behaviour | the application's repository | studio-actions' manifest gate, its own `make test` |

The names of real applications appear in a test only where they are the
policy under test: a grant in `src/kubernetes/policy/applications.yaml`, or
a Service's consent to its client.

## 1. Run the tree-side checks

`make check` is the local form of the Check workflow's
tree-side jobs. CI also runs the isolated Grafana engine and, on platform
changes, the upgrade test.

| Target | Proves |
| --- | --- |
| `make check-versions` | the generated pip and Galaxy requirements match `versions.yaml` |
| `make check-reference` | generated reference pages match their sources |
| `make check-alerts` | every metric rule's threshold and pending period on synthetic series, and the generated alert catalogue is current |
| `make check-scripts` | ShellCheck on every script and shell proof, then the offline script and role tests, the nightly export against a fake cluster included |
| `make check-ansible` | ansible-lint, registry accounts and edge convergence on synthetic input, and a syntax check of each playbook with its inventory |
| `make check-charts` | generated files fresh, names against the grammar, the chart's digest, `helm lint`, strict unit tests for both charts and catalog snapshots, every unit's own shell proof, release ordering |
| `make check-workflows` | actionlint on the workflows |
| `make check-secrets` | gitleaks on the working tree |
| `make check-docs` | the manual's layout, Markdown, prose gates, comment keywords, names, credentials |
| `make check-specs` | types, lint, format and test conventions of the specs project |

`make doctor` lists common dependencies. The PostgreSQL test in
`make check-scripts` also needs a running Docker engine with free space. The chart
checks need the network for upstream charts and schema catalogs.

### The fixtures are the validation contract

The chart renders nothing with default values, so CI exercises only what its
fixtures reach, under `src/kubernetes/charts/manifest/ci/`:

| Fixture | Reaches |
| --- | --- |
| `test-values.yaml` | an Application, every key, in `prod` and `staging` |
| `application-shared-values.yaml` | a production-only Application |
| `api-with-storage-values.yaml` | an API in two environments that differ: startup task, secrets, a volume, an `mcp` entry |
| `web-public-values.yaml` | a public site with redirects, at the heap-cap threshold |
| `web-tailnet-with-storage-values.yaml` | a tailnet-only application with a database and two checks |
| `shared-relay-values.yaml` | a relay only a platform service calls, with a tailnet status page |
| `shared-reader-values.yaml` | the shape of a platform reader, rendered under the granted names |
| `service-workloads-values.yaml` | a Service of several workloads and volumes |
| `service-chart-values.yaml` | a Service beside an upstream chart |
| `service-bundled-values.yaml` | a Service k3s bundles |

Every fixture is synthetic and named after the scenario it reaches, never
after an application. Every Service of the tree is rendered too, by the
helmfile render. Nothing can tell that a new template branch went without a
fixture: adding a branch means adding the values that reach it, in the same
change.

### What the render checks cover

- **kubeconform** over the `cluster` chart and over `manifest` rendered
  with each fixture in each environment it declares, with the Record's and
  the InfisicalSecret's schemas (both generated and checked by
  `make check-generated`). Never `-ignore-missing-schemas`; the one kind
  skipped by name is `CustomResourceDefinition`
  ([ADR-020](../decisions/020-validation-gates-fail-loudly-and-pin-what-they-run.md)).
- **`helmfile template`** over every release: a bad chart version, a moved
  values file or a dangling `needs:` fails here, not in the middle of a
  deploy.

## 2. Test an alert

An alert without a test is a hypothesis: on the day of the cutover, two
false critical alerts came from an inverted comparison and a wrong JSON
index. Two tools exist
([ADR-044](../decisions/044-only-actionable-service-failures-notify.md)):

- **`make check-alerts`** replays each metric rule on synthetic time series
  written beside it (`<unit>/tests/<group>.cases.yaml`): when it must stay
  silent, when it must fire, when it must clear. It needs no cluster.
- **`make test`** starts real engines in isolated containers
  and exercises provisioning, evaluation and webhook delivery to a test
  receiver. CI runs it with the chart checks.

Writing the cases is [Add an alert](add-an-alert.md).

## The upgrade test runs the deploy itself

On a disposable Linux arm64 runner, `DISPOSABLE_RUNNER=yes make rehearse`
creates its own k3d cluster and kubeconfig. Never point it at a workstation
or a production node. The Ansible inventory uses the runner as localhost.

After the upgrade the runner verifies every original volume binding. For a
service removed from both the tree and catalog, it then uninstalls the old
release and deletes its dedicated namespace in k3d. Every original data
directory must still hold its marker. Production retirement is manual and
requires a verified export before the uninstall.

Six temporary pods first reach each other across three namespaces on
two ports. The rendered policy then admits a named client on one port
and allows egress to a different peer. Five forbidden connections must
fail inside wget. The runner kills its k3d server and verifies the same
namespace, a new serving container, DNS, Service routing and both packet
matrices. It repeats the node's admission dry runs. Real services need
their own credentials and their own data.

After the cold start, a local issuer serves discovery and a public key
on the private Docker network. The API server loads the rendered claim
rules with the fixture issuer and CA. Four signed identities must reach
their own user and group. Nine rejected identities must return HTTP 401,
including a wrong audience, a different workflow and a topic branch.
A timeout or a missing API permission fails the test.

The Upgrade test is a job of the Check workflow. It creates a k3d cluster at
the production k3s version and runs the real `platform.yml` twice: from the
base tree (the pull request's base, the commit before a push, or a
dispatched `base`), then from this one
([ADR-021](../decisions/021-the-deploy-is-tested-on-a-throwaway-k3d-cluster.md)).

- It proves every release applies on top of the previous tree: schemas, Pod
  Security, the admission policies, immutable fields, a task that breaks on
  a second run. Each helmfile pass ends on `helm list --failed`.
- It then runs `specs/specs/policy` and `specs/specs/admission` against the
  cluster as admin (`make rehearse`), never `specs/specs/health`.
- It does not prove pods start: with dummy secrets most cannot, nothing
  syncs and no certificate issues, so `platform_helm_wait: false` keeps Helm
  from waiting.

It runs only when the change can move the platform (`Makefile`, `tools/`, `versions.yaml`,
`src/ansible/`, `src/kubernetes/`, `specs/`, the workflows); a manual run
always runs it.

## 3. Read the live platform

A green playbook is not "the site loads". An apply can succeed and leave a
service unreachable, or leave a door open that nothing reached for. The
platform contract closes both gaps, read from the live objects rather than
from a list
([ADR-022](../decisions/022-the-platform-contract-is-a-typescript-suite-run-from-two-vantages.md)):
every IngressRoute carries its expectations as `studio.jterrazz.com/smoke-*`
annotations, stamped by the chart, so a route an application added yesterday
is probed today with no edit here.

### The two vantages

```mermaid
flowchart LR
  subgraph T["Tailnet vantage (CI job 1, or the Mac with Tailscale up)"]
    T1["private + public routes, certificates"]
    T2["cluster invariants, health"]
  end
  subgraph I["Internet vantage (CI job 2, never on the tailnet)"]
    I1["public routes"]
    I2["boundary: private hosts must not answer"]
  end
  T -->|"snapshot of the IngressRoutes"| I
```

One vantage cannot prove both halves: a machine on the tailnet reaches the
private hosts, so it can never prove the internet cannot. The tailnet job
reads the cluster as `github:jterrazz/studio-infrastructure` through the
read-only `platform-reader` role and hands a snapshot of the routes to the
internet job. The Watch workflow runs both as every deploy's Verify, every
day at 07:17 UTC, and on demand. The node's own specs run from the Deploy
job after the play, over its SSH connection.

### The suite, file by file

`specs/` is a TypeScript project of its own, its suite under `specs/specs/`:

| Specs | Proves | Runs from |
| --- | --- | --- |
| `api/routes/public.spec.ts` | every public route answers its contract through the tunnel, including HSTS and any redirect location | either vantage |
| `api/routes/private.spec.ts` | every tailnet-only route answers its contract with HSTS | the tailnet |
| `api/routes/access.spec.ts` | protected operations refuse missing credentials or redirect to login | the tailnet |
| `api/certificates/` | each host negotiates TLS 1.2 or newer and presents a trusted certificate that covers it, more than 21 days from expiry | the host's vantage |
| `api/boundary/internet.spec.ts` | a private host never answers, and a public host refuses a request naming a private one | the internet only |
| `delivery/images/` | application controllers and startup tasks reference the digest in the Record | the API server |
| `secrets/folders/` | the operator reports a successful sync for each declared folder | the API server |
| `policy/schema/` | strict Ajv compilation and an invalid manifest | local and CI |
| `policy/rbac/` | exactly the allow-listed service accounts may list Secrets; the application deployers neither list Secrets nor exec | the API server |
| `policy/traefik/` | no Service holds a nodePort, Traefik admits `100.64.0.0/10` alone, every route sits on `tunnel` or `websecure`, no private host on the tunnel | the API server |
| `policy/namespaces/ownership.test.ts` | every namespace states its tier; a service lives in `<capability>-<service>`, an application in `<app>-<env>` with its repository | the API server |
| `policy/network-policies/` | every NetworkPolicy selects pods some controller creates, and every peer it names exists | the API server |
| `policy/agentgateway/jwks.test.ts` | the gateway's key set is the cluster's signing key | the API server |
| `health/` | workloads ready, Services with endpoints, Certificates Ready, volumes Bound and `Retain` | the API server |
| `admission/app-deployer-ownership/` | the ownership policy and `record-identity`, admitted and denied, as an application's identity | k3d, in the upgrade test |
| `admission/host-access/policy.test.ts` | only kube-system and the two named telemetry agents may touch the host | k3d, in the upgrade test |
| `node/` | sshd takes keys alone, the nft guard, no wildcard listener but sshd's, unattended upgrades, Secret encryption, the Pod Security default, the resolvers, the data modes, telemetry coverage, kernel settings, audit activity and Helm release state | the node, as root |

A status outside the annotated set fails (a 502, a 503 and `unreachable`
never are in it), and so does a certificate within 21 days of expiry:
cert-manager renews at 30, so 21 leaves nine days for renewal.

### Running it from the Mac

```bash
make verify                   # Tailscale down: public routes, certificates, boundary, cluster, health
                             # Tailscale up: the private routes instead of the boundary
make verify VANTAGE=internet  # force a vantage; the boundary then needs a machine off the tailnet
make verify VANTAGE=node               # the node, as root through orb
make verify
make verify VANTAGE=node
DISPOSABLE_RUNNER=yes make rehearse   # disposable Linux arm64 runner only
```

`make verify CLUSTER_KUBECTL=` reads `$KUBECONFIG`, then the kubectl default,
instead of `orb`; `cd specs && npx vitest --run <path>` runs any subset. The
admission specs impersonate application identities and create namespaces,
so supply a
disposable cluster only. The Makefile checks that `KUBECONFIG` is set.
It cannot verify that the cluster is disposable.

## 4. Test the backups for real

`make test` is the one test of the backups that runs real engines.
With docker, it starts the PostgreSQL and ClickHouse images the cluster
runs, puts a kubectl shim in front of them, runs the node's export, then the
restore drill on what it wrote, and checks the drill fails on a falsified
count. It also runs the PostgreSQL major script's own test. It touches no
cluster, and CI does not run it.

## Prove it

A change is proved when, in order: `make check` is green; the pull request's
Check is green, upgrade test included; after the merge the Main run ends on
a green Verify from both vantages; and the checks of the units you touched
are green in os.

### Private access

Every private route, including a health probe opt-out, must match one
entry in `src/kubernetes/policy/private-routes.yaml`. The internet job
asks each public edge for the private host and path and requires HTTP 403.
DNS failure alone cannot satisfy that test. The tailnet job checks each
additional login gate without a cookie or token. A tailnet entry exercises the network gate.
The model gateway also challenges management requests. Its [isolated
test](../../src/kubernetes/services/ai/cli-proxy-api/tests/management.sh)
checks a refusal and a successful login with a fixture. Repeating the
refusal on the live gateway would ban the shared proxy.

## What nothing proves

- **That a deploy changes only what it should.** `make diff-live` previews it
  from a tailnet client and `make diff` compares renders; both are
  habits before a deploy. A new volume alone changes the verdict. `render-diff` does not compare
  `matchExpressions` selectors (`TODO.md`).
- **That the checks a unit declares hold before the deploy.** The prober
  runs them on the live cluster; nothing runs them in CI.
- **That last night's export restores.** The alert proves a night was
  written; only `make restore-test`, by hand with the private key, proves it
  loads ([Back up and restore](back-up-and-restore.md#2-prove-a-night-restores)).
- **Every admission case in production.** The node checks each policy with
  server dry runs. Cases that create fixture namespaces run on k3d alone.
- **A template branch no fixture reaches.**
- **A stale vendored InfisicalSecret schema** still validates
  ([External pairs](../reference/external-pairs.md)).
- **End-to-end alert delivery in production.** The engine test proves the
  chain in containers. Verify **Alerting** and **Infrastructure** separately
  ([Connect alert monitors](connect-alert-monitors.md)).

## If it goes wrong

| Red job | Read first |
| --- | --- |
| a tree-side job | run the same `make` target locally; the output is identical |
| Upgrade test | the failing release in `helm list -A` at the end of the job; an immutable field or an admission denial is the usual cause |
| Smoke · tailnet right after a deploy | whether a runner glitch: rerun; the routes are probed from the Mac with `make verify` |
| Smoke · internet on the boundary | a private host exposed `to: [internet]` by mistake |
| Host contract | the named spec under `specs/specs/node/`, then the role that owns it |
