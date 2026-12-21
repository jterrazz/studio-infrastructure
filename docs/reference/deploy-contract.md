# The deploy contract

What an application's repository owes the platform, and what it gets back.
For someone whose code must run on the cluster, or who reviews a change to
either side. Why the platform holds no copy of an application is
[Boundary](../concepts/boundary.md); the steps to add one are
[Add an application](../guides/add-an-application.md).

Source: the manifest chart and the `cluster` chart's access rules here; the
workflows that execute the contract are
[jterrazz/studio-actions](https://github.com/jterrazz/studio-actions).

## The two sides at a glance

```mermaid
sequenceDiagram
  participant R as Application repository
  participant A as studio-actions
  participant K as API server
  participant C as Cluster

  R->>A: push to main, or a v* tag
  A->>A: make build, lint, test, render the manifest
  A->>A: build the image, scan it

  A->>K: GitHub OIDC token, audience studio-infrastructure
  K->>K: accept as github:jterrazz/<repo>
  A->>K: helm upgrade with the pinned manifest chart
  K->>K: admission checks ownership and object constraints

  K->>C: namespace, workloads, routes, Record
  C-->>A: Verify: the routes answer
```

## What the repository owes

- **One manifest**, `.infrastructure/manifest.yaml`, `kind: Application`,
  rendered by the manifest chart at the version studio-actions pins, with
  its digest. Every key is in [the manifest reference](manifest.md).
- **`deploy:` on every environment.** `push` deploys on every push to main;
  `release` deploys on a `v*` tag, with the image built for that tag. An
  environment that names neither fails the schema, so nothing deploys by
  default.
- **An image that starts the application and nothing else**: distroless, `USER
  1000:1000`, an exec-form `ENTRYPOINT`, its migration declared as the
  workload's `migrate` ([the Dockerfile standard](dockerfile.md),
  [ADR-030](../decisions/030-an-image-runs-the-app-and-the-chart-runs-its-startup-task.md)).
- **One CI interface**: `make build`, `make lint`, `make test`, whatever the
  toolchain.
- **Its telemetry in Grafana's format**, under `.infrastructure/telemetry/`:
  `dashboards/<kind>.json` named by audience, and `alerts/<name>.yaml`, one rule
  group per file. The chart derives the uid, title, tags, folder and links, so a
  dashboard holds panels only
  ([ADR-027](../decisions/027-a-dashboard-answers-one-audience-and-its-identity-is-derived.md),
  [ADR-041](../decisions/041-grafana-folders-mirror-the-tree-and-are-derived.md)).
- **No name twice**: a rule's title says the problem, never the
  application's name, and a rule carries the dashboard and panel that
  explain it.
- **No stored secret.** The calling job grants `contents: read` and
  `id-token: write`; Infisical, Tailscale and the cluster each accept the
  job's GitHub OIDC token.

## What the platform must grant first

One line in `src/kubernetes/policy/applications.yaml`, in this repository: the
application name, its instances, routes by environment and entrypoint, and its
grants if it reads Records ([Policy](policy.md)). An application without a host
grant cannot publish a route. The repository identity itself determines its
default namespace rights. The founder also creates its Infisical folder,
`/applications/<app>`, if it reads a secret.

## How a deploy authenticates

With nothing stored. The deploy job's GitHub OIDC token, audience
`studio-infrastructure`, is accepted by the API server for the SHA-pinned shared
Deploy called by the Deploy workflow of a `jterrazz` repository running on
`main` or on a `v*` tag, as the user `github:jterrazz/<repo>` ([the issuer
rules](../../src/ansible/roles/node_k3s/templates/authentication.yaml.j2),
[ADR-017](../decisions/017-app-repositories-deploy-as-their-github-oidc-identity.md)).
The rules hold the account's id as well as its name, so a renamed or
re-registered account mints nothing the API server accepts.

What that identity may do is in [the role
bindings](../../src/kubernetes/charts/cluster/templates/rbac/app-deployers.yaml)
and [the ownership
policy](../../src/kubernetes/charts/cluster/templates/admission/app-deployer-ownership.yaml),
which list no application. The rule is
[ADR-039](../decisions/039-an-application-writes-only-what-its-own-manifest-renders.md):
an application writes only what its own manifest renders. A repository:

1. deploys to the `<app>-<environment>` namespaces the platform creates from
   `policy/applications.yaml`, each enforcing restricted Pod Security,
2. receives `app-namespace-admin` inside each through a RoleBinding to its
   GitHub identity,
3. may create a volume only under its own data directory,
   `/srv/studio/volumes/applications/<app>/<environment>/`, bound to a claim
   of its namespace, and may not opt a namespace out of Pod Security;
4. may route only the hosts the policy grants it, through Middlewares and
   Services of its own namespace, and asks for no Certificate: a public host
   is covered by Cloudflare's edge, a private one by its zone's wildcard;
5. may sync only its own Infisical folder, in its namespace's environment,
   and the registry pull pair through the chart's exact template;
6. may write a NetworkPolicy only in the chart's shape, and only its own
   Record, whose checks dial its own namespace.

The platform applies namespaces and RoleBindings without pruning. A policy
removal needs a separate revocation and storage review. During the transition
chart 3 deployers still apply the same bindings. Admission requires each
container and init container to use the application's registry path and
an immutable SHA-256 digest. A route needs a grant for its environment and
entrypoint. A tailnet grant cannot publish through the tunnel.

## What the application gets

- **An assigned namespace.** Deploy the platform after adding an instance
  and before its first release.
- **Flows by name.** `consumes: [telemetry]` and `[cli-proxy-api]` inject the
  endpoint and open the egress; a Service it names must name it back
  ([Connections](../concepts/connections.md)).
- **Health by declaration.** Its routes are probed from their smoke
  contract, its checks run by the prober, its Record shown by Studio OS, with
  nothing listed here ([Health](../concepts/health.md)).
- **Its data kept.** Production volumes are exported nightly unless explicitly
  excluded ([Data](../concepts/data.md)), and restored by [Back up and
  restore](../guides/back-up-and-restore.md).
- **The same chart as the platform's own services**, proved here on
  synthetic scenarios. Its own CI renders its manifest against the pinned
  chart before anything builds, so it learns what the chart refuses from its
  own run.

## What can go wrong

- **A volume's directory must exist before the first deploy.** A volume is a
  hostPath of type `Directory`: a missing directory stops the pod instead of
  starting the application on an empty one. The deployer has no access to the
  node, so the operator runs [the first
  install](../guides/add-an-application.md#4-its-data-if-any) on the Mac.
- **Renaming an application creates a second release** in a new namespace,
  and the old one keeps running until it is uninstalled and its namespace
  deleted. Its data directory is moved to the new name by hand before the
  first deploy under it.
- **A change to a Service reaches an application at the chart version it
  pins**, not at the platform's next deploy. A consumer and its provider
  that change together are deployed in the same window: on 2026-12-15 an
  application called a provider's former name for three hours because they
  were not.
- **A chart bump is refused when the digest differs.** A published version
  is frozen; the pair of version and digest is pinned in studio-actions.
- Node and Next.js packaging traps are the shared workflows' business, in
  studio-actions.
