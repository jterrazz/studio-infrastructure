# Migration notes: one manifest, one chart

What the restructure of 2026-12 changed, why, where it left the spec, and everything the
cutover must know. Written on the branch `restructure/manifest`; the tag `pre-restructure`
is the tree before it. Nothing here has been applied to the cluster.

## What exists now

| Thing                         | Where                                                                |
| ----------------------------- | -------------------------------------------------------------------- |
| The chart that renders a unit | `src/kubernetes/charts/manifest` ([README](src/kubernetes/charts/manifest/README.md)) |
| The cluster's own objects     | `src/kubernetes/charts/cluster` (namespaces, RBAC, admission)        |
| Every platform service        | `src/kubernetes/services/<capability>/<service>/manifest.yaml`, 20 units |
| The releases                  | derived by `src/kubernetes/helmfile.yaml.gotmpl`, which names no service |
| The five applications' files  | `src/kubernetes/charts/manifest/ci/applications/`, rendered and pinned by tests |
| The proof of what changes     | `src/scripts/render-diff.sh` (`make render-diff`)                    |
| The catalog `consumes` reads  | `src/kubernetes/charts/manifest/files/catalog.yaml`, generated (`make catalog`) |
| The temporary secrets table   | `src/kubernetes/charts/manifest/files/secrets-path-overrides.yaml`   |
| The image built here          | `.github/workflows/images.yaml` (OpenKnowledge), called by Deploy    |

`charts/app`, `charts/platform`, `charts/common`, `.infrastructure/`, `service.yaml` and the
per-workload values files are gone from the tree. `charts/app` stays in the registry as last
published; nothing here writes it any more.

## Decisions, and why

### Capability discovery is a file in the chart, not a `lookup`

`files/catalog.yaml` lists
what every Service exposes; `src/scripts/catalog.sh` generates it from the manifests and
`make check` refuses a stale copy. A `lookup` reads the live cluster, so `helm template`, the
unit tests, `render-diff` and an application's own CI would all see nothing and render
different objects than a deploy. With the file, all of them see what a deploy sees, and a
consumer the provider does not admit fails the render. The cost is stated in the chart: a
change to what a Service exposes reaches an Application only through a chart version it pins.

### A volume's directory is always written

The spec derived the host path and let `path:`
pin a legacy directory. A derived default is the one way this migration could lose data: a
renamed unit or volume would silently mount a new empty directory beside the old one. So
`storage.<volume>.path` is required. A Service writes the absolute directory; an Application
writes a path relative to `/var/lib/k8s-data/<instance>` and cannot leave it. Three guards
back it: `src/kubernetes/charts/manifest/tests/storage_paths_test.yaml` pins all 18 live directories by hand, the render
fails on a volume that shares or nests a directory (within the unit, or with another unit
through the catalog), and a Service's volume is `hostPath.type: Directory`, so a directory
that does not exist stops the pod instead of being created empty.

### A PersistentVolume names its claim

`claimRef` binds each volume to the one claim of its
own unit's namespace. Ansible's "Released PV" task now removes only the dead claim's `uid`
instead of the whole `claimRef`: a volume left with none is one any claim may take.

### A Service's port is the pod's port

The app chart put every Service on port 80. One
number, the one the workload listens on, is now on the Service, the route and the
NetworkPolicy. It is the largest visible difference in `render-diff`, and it matters at the
cutover wherever a URL names no port (see below).

### The platform's own dashboards are the unit `telemetry/platform`

The draft named it
`studio-infrastructure`, the repository's name, in a tree where every other unit is named
after what it is. It holds the four shared dashboards (cluster, node, ingress, workload)
and the platform's alert rules, and runs nothing. Their uids become `platform-*`.

### `charts/common` is folded in

One consumer left; a library chart for one chart is a
second place to look.

### `runtime.chart` is wired without a second list

The helmfile reads each manifest: a unit
with `runtime.chart` becomes two releases, `<service>-manifest` (this chart: volumes, Secret,
routes, policy, records; pass `claims`) and `<service>` (the upstream chart). `crds: true`
puts the upstream chart in the `operators` pass.

### cli-proxy-api runs upstream's image

`eceasy/cli-proxy-api:v8.0.44` with the config
mounted at `/CLIProxyAPI/config.yaml`, as uid 1000, under the baseline Pod Security profile.
The studio-intelligence repository and its image are no longer needed. Not verified by
running it: see "Not verified".

### OpenKnowledge is built here

`upstream/Dockerfile` is the openknowledge repository's,
`upstream/startup.sh` its migrate script. `images.yaml` builds, scans with Trivy and
publishes `registry.internal.jterrazz.com/openknowledge:<version>-<revision>` with the
studio-actions actions, and never rebuilds a published tag. Deploy calls it first.

### mcp-gateway is agentgateway

, named for what it does. Its egress is now the one pod it
routes to instead of a whole namespace and the internet.

## Security findings folded in

From `reports/security-audit.md`, in `charts/cluster` (`app-deployer-ownership`):

| Finding                                                  | What closes it                                                                                           |
| -------------------------------------------------------- | -------------------------------------------------------------------------------------------------------- |
| A volume's name and path were not bound to the app       | the instance must be `<app>` or `<app>-<environment>` with a one-word environment, for an app of the deploying repository; a `claimRef` must name that instance's namespace; a namespace's environment is one word |
| A route could point at another namespace's Service       | services and middlewares by plain name in the route's own namespace, `kind: Service` only, no `name@provider`; entrypoints `websecure` or `tunnel` only; Traefik's `allowCrossNamespace` is now `false` |
| An app could declare things about another unit           | a Middleware is `stripPrefix` or `redirectRegex` only; a Service is a ClusterIP with no external address; a record speaks for the namespace's own app |
| The chart was pulled unversioned                         | published by version, never overwritten; an application pins one                                         |

## Where this leaves the spec

| The spec said                                                        | What was built                                                                                      |
| -------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------- |
| host path derived, `path:` pins a legacy directory                   | `path` required, always                                                                             |
| a capability is "a discoverable record in the cluster"               | an entry of the generated catalog file; the records in the cluster are for the portal, prober, gateway |
| `health.checks` renders "one generic alert rule, an ingress rule admitting the prober" | both rendered only with `context.prober.enabled`, off until the prober exists: a rule on a metric nobody writes would fire, and a peer that matches no pod proves nothing |
| checks: `http`, `tcp`, `mcp`, `metric`                                | plus the health inventory's keys: `for`, `expect`, `method`, `contentType`, `match`, `maxAge`, `workload`+`port`, `minTools`, `absent`; and a default check per route from its smoke contract |
| `to:` is `internet`, `tailnet`, a unit, a capability                  | plus `applications` (every app namespace) and `apiserver`                                           |
| `consumes` is a list of names                                         | plus `{ application: <name> }`, since no catalog lists an Application                               |
| unit `telemetry/studio-infrastructure`                                | `telemetry/platform`                                                                                |

## The cutover

`reports/cutover-runbook.md` is the procedure. This section is what the tree imposes on it.

### No directory moves

`render-diff` shows the same host path for every one of the 18 volumes. The cutover creates
no directory and moves no file. If a step needs `platform_create_volumes=true` to pass, the
path is wrong: stop.

### Volumes that change name or namespace

A PersistentVolume is owned by the Helm release that created it, and a claim lives in a
namespace. Each of these needs its old release uninstalled before the new one applies (the
PV object goes, the directory stays, since the policy is `Retain` and the path is a
hostPath), and the workload stopped first.

| Directory                                  | PV before                  | PV after              | Claim's namespace before -> after              |
| ------------------------------------------ | -------------------------- | --------------------- | ---------------------------------------------- |
| `/var/lib/k8s-data/registry/zot`           | `registry-zot`             | `zot-data`            | `platform-registry` (same)                     |
| `/var/lib/k8s-data/studio-intelligence`    | `studio-intelligence-data` | `cli-proxy-api-data`  | `studio-intelligence` -> `platform-ai`         |
| `/var/lib/k8s-data/openknowledge`          | `openknowledge-data`       | same                  | `openknowledge` -> `platform-workspace`        |
| `/var/lib/k8s-data/plan/{postgres,objects,backups}` | `plan-*`          | same                  | `platform-planning` -> `platform-workspace`    |
| `/var/lib/k8s-data/paperclip/{home,postgres}` | `paperclip-*`           | same                  | `platform-agents` -> `platform-ai`             |
| `/var/lib/k8s-data/openpanel/*`, `victoria-*`, `/var/lib/grafana-node-local` | same | same | same namespace; the owning release changes   |

Every volume changes its owning release, even where its name and namespace stay: Helm
refuses to adopt an object another release owns. Either uninstall the old release first or
re-annotate the PV and its claim (`meta.helm.sh/release-name`, `release-namespace`) to the
new one. The runbook chooses per service.

### Releases

Before: 39 releases. After: 31. The old `<service>-platform` and per-workload releases
(`op-api`, `plan-web`, `paperclip-postgres`, ...) become one release per unit.

| Before                                                              | After                                   |
| ------------------------------------------------------------------- | --------------------------------------- |
| `traefik-platform` (kube-system)                                    | `traefik-manifest`                      |
| `<svc>-platform` + upstream `<svc>` (grafana, victoria-*, otel-collector, external-dns) | `<svc>-manifest` + `<svc>` |
| `cert-manager`, `infisical`, `kube-state-metrics`, `node-exporter`  | same, plus a new `<svc>-manifest`       |
| `cloudflared` + `cloudflared-platform`                              | `cloudflared`                           |
| `registry` + `registry-platform`                                    | `zot`                                   |
| `op-api`, `op-worker`, `op-dashboard`, `op-postgres`, `op-redis`, `op-clickhouse`, `openpanel-platform` | `openpanel` |
| `plan-api`, `plan-web`, `plan-worker`, `plan-postgres`, `plan-objects`, `plan-platform` (platform-planning) | `plan` (platform-workspace) |
| `paperclip`, `paperclip-postgres`, `paperclip-platform`, `agentgateway` (platform-agents) | `paperclip`, `mcp-gateway` (platform-ai) |
| app release `openknowledge` (namespace `openknowledge`)             | `openknowledge` (platform-workspace)    |
| app release `studio-intelligence` (namespace `studio-intelligence`) | `cli-proxy-api` (platform-ai)           |
| nothing                                                             | `platform` (platform-telemetry)         |

Workload and Service names are kept where a secret's value names them: `plan-postgres`,
`plan-objects`, `plan-api`, `plan-web`, `paperclip-postgres`, `op-postgres`, `op-redis`,
`op-clickhouse`, `op-api` (checked in `render-diff`: every one is `=`). A `DATABASE_URL`
that uses the short name keeps working in the new namespace; one that spells the old
namespace does not, and only the founder can read which it is.

### Order

1. **Before anything**: remove the deploy crons of the openknowledge and studio-intelligence
   repositories (a scheduled deploy would recreate the old namespace mid-cutover), repair
   the failed `agentgateway` release, publish the OpenKnowledge image (run `Images` by hand:
   `registry.internal.jterrazz.com/openknowledge:0.89.22-1` does not exist yet).
2. **`cluster`** first: it creates `platform-workspace` and `platform-ai`, and the new
   admission rules. The old `platform-planning` and `platform-agents` namespaces leave the
   chart but stay on the cluster (`helm.sh/resource-policy: keep`), with what they hold;
   their default-deny policies go with the chart, so until they are emptied their pods are
   reachable from inside the cluster. Delete the two namespaces by hand once empty.
3. **Traefik's HelmChartConfig** (`allowCrossNamespace: false`): Ansible applies it before
   the releases. Check every route still answers before going further.
4. **Stateless units**, then **each stateful unit alone**: stop, uninstall the old releases,
   apply the new one, check the data is the same data (the runbook's fingerprint).
   Suggested: zot last among the platform units, since every other pull depends on it.
5. **Applications**, each from its own repository once it holds its `manifest.yaml` and pins
   the chart version; `studio-alerts` and Grafana's contact point in the same window (below).

### Things that break if forgotten

- **Grafana -> studio-alerts.** The contact point's URL
  (`services/telemetry/grafana/upstream/contact-point-slack.yaml`) has no port, so it means
  80. studio-alerts' Service becomes 8080 when its repository moves to this chart. Add
  `:8080` to the URL and deploy Grafana in the same window, or alerts stop arriving
  silently.
- **signews-api -> cli-proxy-api.** While signews-api is on the old chart it calls
  `studio-intelligence.studio-intelligence.svc` and its egress names that namespace. From
  the moment cli-proxy-api moves until signews-api redeploys with the new chart, its AI
  calls fail.
- **An application on the old chart loses nothing by itself**: the admission rules still
  admit the old chart's objects (a volume without `claimRef`, routes on port 80). They
  refuse only what the old chart never rendered.
- **`spwn-web` stays on the published `app` chart.** Its dashboard links to
  `/d/studio-infrastructure-workload`, which becomes `/d/platform-workload`: a dead link,
  nothing else.
- **Grafana alert rules change folder** (`studio-infrastructure` -> `platform`). Rules are
  provisioned by file, so the old ones are removed and the new ones created; their firing
  state restarts.
- **The CI upgrade test cannot go from the old tree to this one**: it applies the new tree
  over releases that own the same volumes. Prove the branch with a manual `Check` run and
  `base=HEAD`.
- **OTel env is no longer injected into Services.** `OTEL_SERVICE_NAME` and
  `OTEL_RESOURCE_ATTRIBUTES` were set on every platform workload by the app chart and read
  by none of them. Applications still get them.

### Secrets

Nothing moves in Infisical for the cutover: the override table maps every derived folder to
where the secrets are today, and the folders Ansible reads resolve to the same ones as
before (checked by resolving them locally). After the cutover the founder moves each folder
to its derived path and deletes its line; the table ends as `{}` and the chart's version is
bumped.

## What is not closed

- **A volume without `claimRef` is still admitted**, because the published `app` chart
  renders none and `spwn-web` deploys through it. Once no application uses that chart, make
  `claimRef` mandatory in the ownership policy.
- **An app named `<repo>-<word>` and shared** would have the instance name a repository
  `<repo>` may claim with environment `<word>`. No such pair exists today. The naming
  `<app>-<environment>` cannot be split unambiguously; a label on the volume checked against
  the namespace would need the policy to read another object, which CEL cannot.
- **One registry push account for every repository, and one Infisical identity for the
  operator** (audit findings 3 and 4) are untouched: they are Infisical and registry
  configuration, the founder's part.
- **Nothing owns a hostname** (ADR-017, unchanged): an application can still declare a
  route on any host.

## Verified, and not

Verified on a throwaway k3d cluster, by a manual `Check` run on the branch with `base=HEAD`
(run 49375872551, job "Upgrade test"): the whole tree applies with the real `platform.yml`
(no release failed), a second apply changes nothing, and the 50 cases of
`specs/specs/admission/app-deployer-ownership` and the cluster contract pass against a real
API server. That test starts no pod (ADR-021).

Not verified:

- No object of this branch has been applied to the live cluster, and no pod of it has ever
  started.
- `allowCrossNamespace: false` against a running Traefik: the entrypoints' middlewares are
  named by provider, which should not count as a cross-namespace reference.
- cli-proxy-api's upstream image as uid 1000 with `MANAGEMENT_STATIC_PATH=/data/static`.
- The `images.yaml` workflow and the `publish` role have never run.
- Whether any secret's value spells an old namespace.

## Pages of `docs/` this invalidates

`make check-docs` fails on the broken links among them; the pages themselves still describe
the two-chart world.

| Page                                                   | What is stale                                                   |
| ------------------------------------------------------ | --------------------------------------------------------------- |
| `docs/concepts/architecture.md`                        | the three charts, `<svc>-platform` releases, `.infrastructure/` |
| `docs/concepts/security.md`                            | admission rules, cross-namespace routes                         |
| `docs/guides/develop.md`, `release.md`, `test.md`      | chart names, fixtures, unversioned publishing                   |
| `docs/guides/operate.md`                               | "add a service" (`service.yaml`), README links, namespaces      |
| `docs/reference/deploy-contract.md`, `dockerfile.md`   | `application.yaml`, the app chart, "an app never pins a chart"  |
| `docs/reference/platform-services.md`                  | namespaces, release names, README links                         |
| `docs/reference/secrets.md`, `hand-synced-pairs.md`    | paths, `charts/app`, `src/kubernetes/schemas`                   |
| `docs/reference/ci.md`                                 | the path filter, the chart steps, `images.yaml`                 |
| ADR-001, 002, 003, 009, 010, 011, 013, 014, 016, 017, 018, 019, 020, 025, 029 | paths and chart names in their text; 010 and 025 are superseded and need a new ADR for this design |
| `skills/studio-infrastructure`, `skills/studio-observability` | `application.yaml` vocabulary beyond the pointers fixed here |
| `services/*/*/README.md` (openpanel, plan, paperclip, mcp-gateway, cloudflared) | per-workload values files, old release names |
