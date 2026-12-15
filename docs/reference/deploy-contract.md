# The deploy contract

What an application's repository owes this one, and what it gets back. The
chart and the policies are owned here; the workflows that execute the
contract are [jterrazz/studio-actions](https://github.com/jterrazz/studio-actions).
Adding one, step by step, is [Add an application](../guides/add-an-application.md).

## What an application's repository owes

- **One manifest**, `.infrastructure/manifest.yaml`, `kind: Application`,
  rendered by `charts/manifest` at the version studio-actions pins (2.0.0).
  Every key is [the manifest reference](manifest.md).
- **`deploy:` on every environment**, or at the root of a shared app:
  `push` deploys it on every push to main and on the weekly rebuild,
  `release` on a `v*` tag, with the image built for that tag. An environment
  that names neither fails the schema, so nothing deploys by default.
- **An image that starts the app and nothing else**: distroless, `USER
  1000:1000`, an exec-form `ENTRYPOINT`, its migration declared as the
  workload's `migrate:` ([the Dockerfile standard](dockerfile.md),
  [ADR-030](../decisions/030-an-image-runs-the-app-and-the-chart-runs-its-startup-task.md)).
- **One universal CI interface**: `make build`, `make lint`, `make test`,
  whatever the toolchain.
- **Its telemetry files in Grafana's format**, under `.infrastructure/telemetry/`:
  `dashboards/<kind>.json`, named by audience (`service.json`, `business.json`,
  a subsystem's name; never `overview`), and `alerts/<name>.yaml`. The chart
  derives the uid (`<app>-<kind>`), title, tags, folder (`Applications/<app>`,
  rule groups included, ADR-041) and links: a dashboard holds panels only, and the CPU, memory and log panels every
  workload shares are `studio-infrastructure / Workload`'s, linked rather than
  copied ([ADR-027](../decisions/027-a-dashboard-answers-one-audience-and-its-identity-is-derived.md)).
  An alert rule carries `__dashboardUid__` and `__panelId__` for the panel
  that explains it. The folder is `telemetry/` and nothing else
  ([ADR-033](../decisions/033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)),
  with one temporary exception: spwn-web's `dashboards/`, read by the frozen
  `app` chart.
- **No secret at all.** The calling job grants
  `permissions: { contents: read, id-token: write }`; Infisical, Tailscale and
  the cluster each accept the job's GitHub OIDC token.

## How a deploy authenticates

With nothing stored. The deploy job's GitHub OIDC token, audience
`studio-infrastructure`, is accepted by the apiserver for any
`jterrazz/<repo>` workflow running on `main` or a `v*` tag, as user
`github:jterrazz/<repo>`
([authentication.yaml.j2](../../src/ansible/roles/k3s/templates/authentication.yaml.j2),
[ADR-017](../decisions/017-app-repositories-deploy-as-their-github-oidc-identity.md)).

What the identity may do is
[`charts/cluster/templates/rbac/app-deployers.yaml`](../../src/kubernetes/charts/cluster/templates/rbac/app-deployers.yaml) and
[`charts/cluster/templates/admission/app-deployer-ownership.yaml`](../../src/kubernetes/charts/cluster/templates/admission/app-deployer-ownership.yaml),
which list no application. The rule is
[ADR-039](../decisions/039-an-application-writes-only-what-its-own-manifest-renders.md):
an application writes only what its own manifest renders. A repository:

1. creates one namespace per environment on its first deploy, `<app>-<env>`
   (`<app>` for a shared app), labelled `studio.jterrazz.com/tier: app`,
   `studio.jterrazz.com/app`, `studio.jterrazz.com/environment` (or
   `studio.jterrazz.com/scope: shared`) and `studio.jterrazz.com/repository`,
   and from then on owns them and nothing else; the app is the repository's
   own name, or one the policy pairs with it;
2. grants itself `app-namespace-admin` inside each of them with a RoleBinding,
   the only way it reads or writes anything namespaced;
3. may create a volume only under its own data directory,
   `/var/lib/k8s-data/<app>-<env>/`, bound to a claim of its namespace, and may
   not opt a namespace out of Pod Security;
4. may route only the hosts `applicationHosts` grants it, through
   Middlewares and Services of its own namespace, and asks for no Certificate:
   a public host is covered by Cloudflare's edge, a private one by its zone's
   wildcard, which the platform issues;
5. may sync only its own Infisical folder `/applications/<app>`, in its
   namespace's own environment (`prod` for a shared app), and the registry pull
   pair through the chart's exact template;
6. may write a NetworkPolicy only in the chart's shape, and only its own
   Record, whose checks dial its own namespace.

`studio-actions/actions/deploy-app` does the first two before `helm upgrade`,
and deploys the image by digest.

## What the application gets

- **A first deploy that needs no change here**, once its hosts are granted:
  namespace and RoleBinding are created by the deploy itself.
- **Flows by name**: `consumes: [telemetry]` and `[intelligence]` inject the
  endpoint and open the egress; a Service it names must name it back
  ([Connections](../concepts/connections.md)).
- **Health by declaration**: its routes are probed from their smoke contract,
  its checks run by the prober, its Record shown by the portal, with nothing
  listed here ([Health](../concepts/health.md)).
- **Its data kept**: every volume exported nightly unless it says
  `backup: none`, restorable by [Operate](../guides/operate.md#restoring-from-backup).

## Not aligned yet

studio-actions still renders the chart at 1.0.0, which was never published,
and hands it `context.observability`, the folder's old name. Until its
`chart.sh` pins 2.0.0 and its deploy passes `context.telemetry`, no
application deploys through this contract; and each application's
`.infrastructure/observability/` must become `telemetry/` in the same move.

## Consequences worth knowing

Renaming an app creates a new release in a new namespace, and the old one
keeps running: `helm uninstall <old> -n <old>-<env> && kubectl delete ns
<old>-<env>`. Its volume's directory, `/var/lib/k8s-data/<old>-<env>`, is moved
to the new name by hand before the first deploy under it, or the app starts
empty.

Node and Next.js packaging traps (pnpm `--ignore-scripts`, `output:
'standalone'`, `mkdir -p public`) are the shared workflows' business, in
`studio-actions`.
