# The deploy contract

What an application's repository owes the platform, and what it gets in return. To add one, follow
[Add an application](../guides/add-an-application.md). Why the two are separate is
[The boundary](../concepts/boundary.md).

The pipelines that execute this contract are in
[studio-actions](https://github.com/jterrazz/studio-actions).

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

| It owes | In detail |
| --- | --- |
| **One manifest** | `.infrastructure/manifest.yaml`, `kind: Application` ([every key](manifest.md)) |
| **A release rule per environment** | `deploy: push` ships each push to `main`, `deploy: release` each `v*` tag. Without one, the manifest is refused |
| **An image that only starts the application** | [the Dockerfile standard](dockerfile.md). A migration is `migrate:` in the manifest |
| **Three commands** | `make build`, `make lint`, `make test`, whatever the language |
| **Its dashboards and rules** | in Grafana's own format, under `.infrastructure/telemetry/`. A dashboard is named for its reader. The chart gives it its identity, folder and links |
| **No stored secret** | the calling job asks for `contents: read` and `id-token: write`. Infisical, Tailscale and the cluster recognise its GitHub token |

## What the platform must grant first

One entry in `src/kubernetes/policy/applications.yaml`: its environments, its hosts, and any special
right ([Policy](policy.md)). Without a host, it can deploy but not publish a route. If it reads secrets,
the founder also creates `/applications/<app>` in Infisical.

## How a deploy authenticates

Nothing is stored. GitHub signs a token for the job, and the API server accepts it as
`github:jterrazz/<repository>` when all of this is true:

- the repository belongs to the `jterrazz` account, checked by its number as well as its name;
- the job runs on `main` or a `v*` tag;
- it was started by the Deploy workflow, which calls the shared one at its pinned commit.

([The rules](../../src/ansible/roles/node_k3s/templates/authentication.yaml.j2),
[ADR-017](../decisions/017-app-repositories-deploy-as-their-github-oidc-identity.md))

## What that identity may do

It writes only what its own manifest renders
([ADR-039](../decisions/039-an-application-writes-only-what-its-own-manifest-renders.md)).

| Object | Limit |
| --- | --- |
| Namespaces | only its own `<app>-<environment>`, which the platform created |
| Images | only from its own path in the registry, by digest |
| Routes | only the hosts granted for that environment and that entrance. A private host cannot be published to the internet |
| Volumes | only under `/srv/studio/volumes/applications/<app>/<environment>/` |
| Secrets | only its own Infisical folder, and the registry's read-only account |
| Network policies | only the shape the chart renders |
| Its Record | only about itself, with checks that call only itself |

Permissions and admission enforce this, not the chart: nothing forces a deploy to use the chart. Both
rules are in the `cluster` chart, and neither names an application:
[bindings](../../src/kubernetes/charts/cluster/templates/rbac/app-deployers.yaml),
[ownership](../../src/kubernetes/charts/cluster/templates/admission/app-deployer-ownership.yaml).

Removing an environment from the policy deletes neither its namespace, its data, nor the right to deploy
there ([how to revoke it](policy.md#applications)).

## What the application gets

- **A namespace per environment**, created by the platform before the first release.
- **Addresses, without writing them.** `consumes: [telemetry]` or `[cli-proxy-api]` opens the flow and
  injects the address. Another service must also name the application in its `to`
  ([Connections](../concepts/connections.md)).
- **Checks, a dashboard entry and alerts** from what its manifest declares
  ([Health](../concepts/health.md)).
- **A nightly export of its production data**, unless it declines it ([Data](../concepts/data.md)).
- **Early refusals.** Its own CI renders its manifest with the same chart before it builds anything.

## What can go wrong

- **The data directory does not exist.** The pod waits rather than start on an empty one. The operator
  creates it once ([how](../guides/add-an-application.md#4-its-data-if-any)).
- **The application is renamed.** That is a second application: the old one keeps running until someone
  removes it, and its data must be moved by hand first.
- **A service it uses has changed.** The application sees it only at the chart version it pins. Change
  both in the same window. On 15 December 2026, one called a former name for three hours.
- **The chart is refused for its digest.** The pinned version and digest do not match. A published version
  never changes, so correct the pin.
