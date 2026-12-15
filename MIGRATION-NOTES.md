# Migration notes: one manifest, one chart

What the restructure of 2026-12 changed, why, where it left the spec, and everything the
cutover must know. The tag `pre-restructure` is the tree before it.

**Status (2026-12-15):** applied. Cutover steps 00 to 24 ran on the cluster (merged as
pull request 22): every unit and the six application releases render through `charts/manifest`,
no row was lost and every volume kept its directory. Two steps wait on the founder, and
everything below that they remove stays until then:

- **25**: delete `src/kubernetes/cutover.yaml`, the six aliases and the four retired
  namespaces (`openknowledge`, `studio-intelligence`, `platform-planning`,
  `platform-agents`), once the founder confirms no secret spells an old namespace.
- **26**: the founder moves each Infisical folder to its derived path, and the
  `secrets-path-overrides.yaml` table empties line by line.

What follows 26 (the export's skip list, `v1-http`, spwn-web) is in [TODO.md](TODO.md).
The sections below were written before the cutover and keep its tense.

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
| The temporary secrets table   | `src/kubernetes/secrets-path-overrides.yaml`   |
| Who reads the Records, who dials checked units | `src/kubernetes/charts/manifest/files/grants.yaml`, read by both charts |
| What a unit publishes         | one `Record` (`studio.jterrazz.com/v1`, `charts/cluster/templates/crds/record.yaml`) per unit |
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

The type is final and has no switch: `Directory` for a Service, `DirectoryOrCreate` for an
Application (its first deploy has no directory and its repository cannot make one). The
draft's `context.createVolumes` is gone; a node's very first deploy creates the directories
in Ansible, before the releases (`-e platform_create_volumes=true`, `roles/releases`).
`hostPath.type` cannot be changed on a PersistentVolume that exists, and every live volume
is `DirectoryOrCreate`: see "Volumes" under the cutover.

### A PersistentVolume names its claim

`claimRef` binds each volume to the one claim of its
own unit's namespace. Ansible's "Released PV" task now removes only the dead claim's `uid`
instead of the whole `claimRef`: a volume left with none is one any claim may take.
The ownership policy reads a volume's instance off that claim's namespace, never off its
name or its path.

### A Service's port is the pod's port

The app chart put every Service on port 80. One
number, the one the workload listens on, is now on the Service, the route and the
NetworkPolicy. It is the largest visible difference in `render-diff`. An Application's
Service also keeps answering on 80 (`v1-http`, temporary), so nothing written against the
app chart breaks on the day an application changes chart (see "Ports").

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

### The chart is 2.0.0, frozen by its digest

**Rule: any change to a packaged file of `charts/manifest` (templates, schema, `values.yaml`,
`files/`: the catalog, the applications' secrets lines, the grants) bumps `version:` in its
`Chart.yaml` and appends the new version's digest to `charts/manifest.digests`; an
application gets the change by moving its pin.** The digest is `src/scripts/chart-digest.sh`'s:
every file `helm package` writes, sorted by path, `sha256  ./path` per line, then the sha256 of
those lines. `src/scripts/tests/chart-pin.test.sh` (`make check`, Check) fails a tree whose
packaged chart is not its version's line, so 2.0.0 is frozen from the commit that recorded
it, published or not. The README, `tests/` and `ci/` are not packaged (`.helmignore`): a
sentence of documentation never moves the digest.

A published version is never rewritten: zot grants `charts/**` read and create, never update;
the `publish` role refuses a version whose digest is not recorded, and **fails the deploy**
when the registry holds the version with other content. The first version published is
**2.0.0**: `charts/manifest` was never in the registry, and 1.0.0 is skipped because
studio-actions pinned it while the chart still moved.

**What an application pins** (studio-actions, `scripts/chart.sh`): the pair, version and
digest, nothing else. Build pulls the version and refuses an archive whose digest differs;
Check renders a copy fetched from any commit of this repository, verified the same way
against the same digest, so the commit is an address, never the trust. No commit here that
leaves the packaged files alone can break an application's build.

The temporary secrets table is `src/kubernetes/secrets-path-overrides.yaml`, outside the chart:
deleting a Service's line is a deploy, not a chart change. Its `/applications/*` lines are
also in `files/secrets-path-overrides.yaml`, the copy an application's CI reads from the chart
it pins; deleting one is a bump (cutover step 26 does it).

### Records are a kind of their own, not ConfigMaps

The three ConfigMap records (`catalog`, `checks`, `mcp`) are one `Record` per unit, a
namespaced custom resource the cluster chart defines. A ConfigMap could not be granted
narrowly (reading the records would be reading every ConfigMap of the estate, with its
config files), its shape was judged by nobody, and its identity was a label any writer in
the namespace could set. A Record is listed under its own RBAC verb (`record-reader`:
`list records`, nothing else), its schema is judged by the API server on write, its identity
is (namespace, name), and the policy `record-identity` binds its fields to its namespace for
every writer, the platform's deploy included. A dedicated namespace for records was the other
option, refused: a unit would write outside its own namespace, and a deleted unit would leave
a record behind that nothing owns. The `mcp` record is gone: nothing read it (the gateway is
configured by its own manifest), and a `kind: mcp` entry is in `exposes`.

The chart and the reader agree on one contract (the chart's README, Records). Two
platform Applications read it, granted by name in `files/grants.yaml`: `records` (the portal,
the prober: a ServiceAccount bound to `record-reader`, egress to port 6443 at any address,
which `app-deployer-ownership` admits for them alone) and `checked-units` (the prober: egress
to every app and platform namespace and Traefik's pod; each checked unit admits it on the
ports it checks). No ordinary Application gets `apiserver`. `scrape: /path` on an entry is
the consent to VictoriaMetrics: `to` must name it, and the pods carry the annotations it
discovers. The Record lists the dashboards the primary release provisions.

### Checks are read-only, and dial a Service of their own namespace

A check is `GET` or `HEAD`, in the manifest schema and in the CRD; OpenPanel's `track-route`
(a POST to the public ingest) is deleted, and a route whose smoke is a POST gets no derived
check. A check never targets a pod: `workload:` + `port` resolves to the workload's Service,
which gains that port; `record-identity` refuses a check whose target is in another
namespace. `match` paths index lists in brackets (`data[0].object`, cli-proxy-api's
`models-listed`); the schema refuses `data.0`. `context.prober` is gone: the probers are
admitted from the grant, and the prober ships the one generic alert rule over its own metric.

### The metrics store has a read path

VictoriaMetrics' port 8428 takes imports and `delete_series` as well as queries, with no key.
Only its writer (otel-collector) and Grafana reach it now. The prober and the portal read
through `query`, port 8427 of the same pod: vmauth (`upstream/values.yaml`, the store's own
release v1.153.0, pinned by digest) forwards `/api/v1/query`, `query_range`, `series`,
`labels`, `label/<name>/values` and `status/buildinfo` to 127.0.0.1:8428 and answers 4xx to
anything else. The store's `answers` check reads `status/buildinfo` through it, so the prober is
admitted on 8427 alone. Their `METRICS_STORE_URL` / `METRICS_URL` name port 8427.

### `observability/` is `telemetry/`

A unit's folder is `telemetry/dashboards/*.json` and `telemetry/alerts/*.yaml`, and the
chart's key `context.telemetry`. The helmfile fails on a unit that still has
`observability/`. studio-actions' `context.sh` and the applications' folders must say
`telemetry/` before they deploy through 2.0.0; the rehearsal's deploy script carries a
`hazard: temporary` shim until they do.

### mcp-gateway is agentgateway

, named for what it does. Its egress is now the one pod it
routes to instead of a whole namespace and the internet.

## Security findings folded in

From `reports/security-audit.md` and its verification. In `charts/cluster`
(`app-deployer-ownership`) unless said otherwise; every line has a case in
`specs/specs/admission/app-deployer-ownership`, run against a real API server.

| Finding                                                        | What closes it                                                                                     |
| -------------------------------------------------------------- | -------------------------------------------------------------------------------------------------- |
| F1: a volume's name and path were not bound to the app          | the instance is the namespace of the claim the volume names (`claimRef.namespace`), which must be `<app>` or `<app>-<environment>` for an app of the deploying repository and an environment of the closed list (`environments`: prod, staging); a volume with no claim is refused |
| F2: a route could reach what is not the app's                   | Services and Middlewares by plain name in the route's own namespace, `kind: Service` only (no `TraefikService`, so no `api@internal`), no `name@provider`; a route and its references hold the keys the charts write and no other (no `serversTransport`, no `priority`); entrypoints `websecure` or `tunnel`; no TLS option, store, resolver or domain; Traefik's `allowCrossNamespace` is `false` |
| F2, wider: a route could answer for any host                    | `match` is ``Host(`h`)`` with at most one `PathPrefix` and excluded prefixes, for a host granted to the app in `applicationHosts`. This ends "nothing owns a hostname" for applications (ADR-039) |
| F2: a Middleware could forward a request anywhere               | `stripPrefix` or `redirectRegex` only: no `forwardAuth`, `chain`, `errors`, `plugin`                |
| F19: the Infisical operator writes wherever a CR says           | an InfisicalSecret holds the keys the charts write and no other, at every level (an allowlist): no `managedKubeConfigMapReferences`, no `tokenSecretReference`, no `recursive`, no other auth method, no template key but `data` |
| A certificate for any name of the zone                          | `app-namespace-admin` grants nothing on `cert-manager.io`: an application asks for no Certificate   |
| An app writes its own NetworkPolicies                           | an `ipBlock` is the public internet with all six private ranges left out, and every egress rule names a peer; the manifest chart refuses an Application an address, `apiserver` or `anywhere` |
| An app namespace could take a platform name                     | `default`, `kube-*` and `platform-*` are refused, whatever the repository is called                 |
| F7: an app namespace had no baseline                            | the manifest chart renders `default-deny` and `allow-dns` in an Application's namespace             |
| F9: every pod of `kube-system` was admitted where a route is    | the Traefik peer is its namespace and its pod label (`charts/manifest`, `_flows.tpl`)               |
| F3: a chart version could be overwritten in the registry        | zot: `charts/**` is read and create, never update or delete; `charts/app` is read-only (frozen). Replayed on a throwaway zot with fake accounts |
| A database image tag that moves                                 | the three `postgres:17-alpine` are pinned to the digest the cluster runs                            |
| The OIDC issuer trusted an account name                         | `repository_owner_id == '18480834'` beside the name (`roles/k3s`, `authentication.yaml.j2`); **host layer: it restarts the API server, and a wrong id locks every application's deploy out** |
| OpenKnowledge's `/mcp` answered anyone on the tailnet           | left out of the tailnet route (`except: [/mcp]`); the gateway alone reaches it                      |
| The chart was pulled unversioned                                | published by version, never overwritten; an application pins one                                    |

Deliberately not done here: the nftables forward chain, `restricted` Pod Security by
default, hardening of the collector and of VictoriaMetrics' scrape reach
(`consumes: [anywhere]`), a second Infisical project or identity, Tailscale ACLs, GitHub
repository settings. Each is the founder's configuration or its own change.

## Where this leaves the spec

| The spec said                                                        | What was built                                                                                      |
| -------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------- |
| host path derived, `path:` pins a legacy directory                   | `path` required, always                                                                             |
| a capability is "a discoverable record in the cluster"               | an entry of the generated catalog file; the `Record`s in the cluster are for the portal and the prober |
| `health.checks` renders "one generic alert rule, an ingress rule admitting the prober" | the ingress rule, from `files/grants.yaml`; the generic rule is the prober's own, shipped with it |
| checks: `http`, `tcp`, `mcp`, `metric`                                | one vocabulary (the chart's README, Health): `level`, `severity`, `for`; a target that is a `connection` or a `workload` (+`port`), never both; `path`, `method`, `expect`, `contentType`, `match`, `maxAge`; `minTools`; `below`/`above`, `absent`; and a default check per route from its smoke contract |
| `to:` is `internet`, `tailnet`, a unit, a capability                  | plus `applications` (every app namespace) and `apiserver`                                           |
| `consumes` is a list of names                                         | plus `{ application: <name> }`, since no catalog lists an Application                               |
| nothing about backups                                                 | `storage.<volume>.backup: none` opts a volume out of the nightly export (ADR-031)                   |
| nothing about a route's shape beyond host and path                    | `except: [/prefix]` leaves prefixes out of a route; `runtime.<workload>.hostAliases`                 |
| unit `telemetry/studio-infrastructure`                                | `telemetry/platform`                                                                                |

## The cutover

This section is the one list of what the cutover must know. `reports/cutover-runbook.md`
is the procedure built on it; where the two disagree, this one describes the tree.

### How it is cut: one unit at a time

`src/kubernetes/cutover.yaml` is the cutover's state, and the only file a step edits.

- `cutover.pending` lists the units whose pre-restructure releases still run. **The helmfile
  renders no release for a pending unit**, so a deploy at any moment applies the `cluster`
  release and the units already cut over, and nothing else. On the branch every unit is
  pending: the first deploy of this tree changes the `cluster` release alone.
- **A step** is, for one unit: stop its workloads, uninstall its old releases (the
  "Releases" table), delete its line from `pending`, `make deploy-platform`, check it. Each
  step stands alone; stopping between two leaves a working cluster.
- The file also keeps, until they are removed by hand: the old baseline policies of each
  namespace (`legacy`), the old Cloudflare and tunnel policies, the two retired namespaces,
  the aliases (below), and the admission of the openknowledge and studio-intelligence
  repositories' old deploys.
- **A repave or a new node during the cutover** must pass
  `-e platform_cutover_pending=none` (it holds no old release, so nothing is pending); CI
  and `render-diff` do. Once the file is deleted this is the default.

- **An empty cluster** (a repave after the cutover) was rehearsed on 2026-12-14: control plane
  destroyed, data directory kept, everything deployed again from this tree. It found one
  order to fix: an operator's own objects (`cert-manager-manifest`, `infisical-manifest`:
  their NetworkPolicy) now land in the operators pass, before the operator, whose install
  waits on a check that must reach the API server
  (`src/scripts/tests/helmfile-passes.test.sh`). And one fact nothing here fixes:
  `signews-api-staging` cannot start on an empty cluster while its Infisical folder is
  missing in `staging`; today it lives on a Secret synced before.

### Order

0. **Before anything**
   - Disable the scheduled deploys of the openknowledge and studio-intelligence
     repositories. Their old pipelines are still admitted (`legacyChartApps`,
     `applicationHosts` in `cutover.yaml`), so a run before their step changes nothing; a
     run **after** their step would recreate the old namespace and a second pod on the same
     directory.
   - Publish the OpenKnowledge image (below): `openknowledge:0.89.22-1` is not in the
     registry.
   - Repair the failed `agentgateway` release (platform-agents) **before step 2**: every
     platform deploy ends by asserting that no release is failed (`roles/releases`,
     `apply.yml`), so it stops step 2 and every step after it, long before step
     `mcp-gateway` uninstalls it. Sync it again, alone, from the tree at `pre-restructure`
     (`helmfile sync --skip-needs -l name=agentgateway`). Rehearsed: the release returns to
     `deployed` and no pod is replaced.
1. **Host layer** (`make deploy`, or the roles one by one). It carries three things that are
   not Helm: the nightly export (`roles/backup`), the OIDC rule on the account's id
   (`roles/k3s`; restarts the API server), and Traefik's `allowCrossNamespace: false`
   (`roles/cluster`, applied before the releases; restarts Traefik). **The third is not
   gated by `pending`**: after it, check every public and tailnet route before going on.
   Then run one export (`make backup ARGS=--export`): the `platform-export-stale` alert
   arrives with unit `platform` and fires on no data.
2. **`cluster`**, alone (every unit pending). It adds `platform-workspace` and
   `platform-ai`, the new baselines beside the old ones, and the new admission rules.
   Replayed on a throwaway cluster over the pre-restructure chart: old pods keep their
   traffic; without `cutover.yaml` they lose DNS (the negative control).
3. **Units, in the order of `pending`**: platform, kube-state-metrics, node-exporter,
   cert-manager, infisical, external-dns, traefik, cloudflared, otel-collector,
   victoria-traces, victoria-logs, victoria-metrics, grafana, openpanel, plan,
   openknowledge, mcp-gateway, paperclip, cli-proxy-api, zot. Zot is last: every pull of an
   in-house image depends on it.
4. **Applications**, each from its own repository once it holds a `manifest.yaml` and pins
   the chart version. Nothing in this tree waits for them, in either order.
5. **Clean up** (the last section).

### Pairs to cut in the same window

A flow exists when both sides declare it, and the two sides name each other's namespace
and labels. Across the old and new trees those names differ, so between the two steps of a
pair the flow is cut:

| Consumer -> provider                         | What is cut between their steps                                      |
| -------------------------------------------- | -------------------------------------------------------------------- |
| otel-collector, grafana -> victoria-*         | metrics, logs and traces written and read; do the five back to back   |
| victoria-metrics -> every scrape target       | scrapes of a unit not yet cut over (its old policy admits the old pod labels); gaps in series, no loss of state |
| cloudflared -> traefik                        | **the public sites**: do the two back to back and check a public URL  |
| mcp-gateway -> openknowledge                  | the gateway's tools; the old gateway is already down                  |
| signews-api (old chart) -> cli-proxy-api      | its AI calls, from the cli-proxy-api step until signews-api deploys through the manifest chart: it calls `studio-intelligence.studio-intelligence.svc`, which no alias keeps |
| grafana -> studio-alerts                      | nothing: see "Ports"                                                  |

Inferred from the rendered policies, not replayed: no throwaway cluster ran the old pods
beside the new ones for these pairs.

### Volumes: the PersistentVolume objects are deleted and created again

- **No directory moves.** `render-diff` shows the same host path for all 18 volumes.
- **Every Service's PersistentVolume and claim are deleted and created again at its
  step.** Two reasons, either sufficient: Helm refuses an object another release owns, and
  `hostPath.type` goes from `DirectoryOrCreate` to `Directory`, which the API server
  refuses to change on an existing volume. Uninstalling the old release deletes both
  objects; the policy is `Retain` and the source a hostPath, so **the directory and its
  content are untouched**. The new release creates them again, bound by `claimRef`.
- **Do not patch or re-annotate a PersistentVolume into the new release.** An adopted
  volume keeps its old type and the upgrade fails on the immutable field.
- **Stop the workload first**, and check no pod of the old release remains before the new
  one starts: two pods on one data directory is the way to corrupt it.
- If a new pod stays `ContainerCreating` on "hostPath type check failed", the path is
  wrong: stop. **Never pass `platform_create_volumes=true` on this node**; it is for a node
  that holds no data.
- An application's volume stays `DirectoryOrCreate` and is recreated the same way when its
  repository changes chart.

| Directory                                  | PV before                  | PV after              | Claim's namespace before -> after              |
| ------------------------------------------ | -------------------------- | --------------------- | ---------------------------------------------- |
| `/var/lib/k8s-data/registry/zot`           | `registry-zot`             | `zot-data`            | `platform-registry` (same)                     |
| `/var/lib/k8s-data/studio-intelligence`    | `studio-intelligence-data` | `cli-proxy-api-data`  | `studio-intelligence` -> `platform-ai`         |
| `/var/lib/k8s-data/openknowledge`          | `openknowledge-data`       | same                  | `openknowledge` -> `platform-workspace`        |
| `/var/lib/k8s-data/plan/{postgres,objects,backups}` | `plan-*`          | same                  | `platform-planning` -> `platform-workspace`    |
| `/var/lib/k8s-data/paperclip/{home,postgres}` | `paperclip-*`           | same                  | `platform-agents` -> `platform-ai`             |
| `/var/lib/k8s-data/openpanel/*`, `victoria-*`, `/var/lib/grafana-node-local` | same | same | same                                           |

### Releases

Before: 39 releases. After: 31. An upstream release that keeps its name and namespace
(`grafana`, `victoria-*`, `otel-collector`, `external-dns`, `cert-manager`, `infisical`,
`kube-state-metrics`, `node-exporter`) is upgraded in place; what is uninstalled is the
left column's other releases. (Inferred from Helm's behaviour; not replayed over real old
releases.)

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

### Names, ports and secrets: no Infisical value changes

- **Folders.** The override table maps every derived folder to where the secrets are today.
- **Service names.** Kept wherever a value may name them: `plan-postgres`, `plan-objects`,
  `plan-api`, `plan-web`, `paperclip-postgres`, `paperclip`, `op-postgres`, `op-redis`,
  `op-clickhouse`, `op-api` (each `=` in `render-diff`).
- **Namespaces.** Plan and Paperclip change namespace. A value that spells the short name
  keeps working; one that spells `plan-postgres.platform-planning.svc...` keeps working
  through an **alias**: `cutover.aliases` renders an ExternalName Service of the old full
  name in the old namespace, from the deploy that cuts the unit over. Nobody but the
  founder can read which spelling a value uses (key names only were read: no key is a URL
  but Paperclip's `DATABASE_URL`; Plan's were not checked). The aliases were created on a
  throwaway cluster; **a lookup through one was not replayed**.
- **Ports.** A Service's port is now the pod's. Found with `render-diff`, every consumer:

  | Service                    | 80 before, now | Who names it, and what was done                                        |
  | -------------------------- | -------------- | ---------------------------------------------------------------------- |
  | the five applications      | pod port **and 80** | Grafana's contact point (`http://studio-alerts.studio-alerts.svc`, no port) and anything else written against the app chart keep working: `v1-http`, temporary |
  | grafana                    | 3000           | its route and its datasource consumers, in this tree                    |
  | cli-proxy-api              | 8317           | the `intelligence` capability's env, injected by the chart              |
  | openknowledge              | 8080           | the gateway's config, in this tree                                      |
  | mcp-gateway, cloudflared   | pod port       | routes and probes, in this tree                                         |
  | plan-worker                | no Service     | nothing dialled it                                                      |

  The Grafana contact point is unchanged and needs no window.

### OpenKnowledge

- **The image before main.** `images.yaml` is not on the default branch, so GitHub cannot
  dispatch it. From this Mac, on the tailnet, logged in to the registry with the push
  account: `make image UNIT=openknowledge` builds for linux/arm64 and scans with Trivy
  0.75.0 under CI's gate (run: 0 fixable critical); `make image UNIT=openknowledge
  ARGS=--push` then pushes `openknowledge:0.89.22-1` and refuses a tag already published.
  The bytes are not CI's (the base tag and `apt` resolve on the day of the build).
- **The Host check.** OpenKnowledge answers only to the name it is bound to. `OK_BIND` is
  the Service's full name and `hostAliases` resolves that name to `0.0.0.0` in the pod, so
  it listens everywhere and accepts that one Host. Replayed with the built image: the full
  name 200, another Host 403, Traefik's forwarded headers 200. A client must dial the full
  name; the short one is refused.
- **`/mcp` is closed on the tailnet**: the web route leaves it out, and the gateway (which
  admits a client by its ServiceAccount token since 2026-12-15, ADR-038) is the one way in. Replayed with agentgateway and this tree's config: no
  key 401, 19 tools through `/studio/mcp`.

### The nightly export

`roles/backup` installs `studio-export` and its timer on the node (ADR-031, Proposed). It
reads the volumes off the cluster and skips those marked `backup: none`. Its skip list in
`inventories/group_vars/all/backup.yml` is temporary: the old releases' volumes carry no
annotation, so until a unit is cut over the list stands in for it; delete the list after
the last step.

### spwn-web

It is out of scope and stays on the published `app` chart. The tree owes it three things,
each tested (`charts/cluster/tests/ownership_test.yaml`,
`specs/specs/admission/app-deployer-ownership/spwn-web.test.ts`, which submits the objects
that chart renders for it):

- `legacyChartApps: [spwn-web]` (`charts/cluster/values.yaml`, `hazard: temporary`): its
  secrets folder `/spwn-web` and a volume that names no claim are admitted, for it alone;
- `applicationHosts.spwn-web: [spwn.sh]`: its route is admitted;
- its Service keeps port 80, being the old chart's.

Remove the first when its repository holds a `manifest.yaml` and deploys through
`charts/manifest`. One thing does break: its dashboard links to
`/d/studio-infrastructure-workload`, now `/d/platform-workload` (a dead link).

### Things that change without breaking

- Grafana alert rules change folder (`studio-infrastructure` -> `platform`); their firing
  state restarts.
- `OTEL_SERVICE_NAME` and `OTEL_RESOURCE_ATTRIBUTES` are no longer set on Services (none
  read them). Applications still get them.
- The CI upgrade test cannot go from the old tree to this one. Prove the branch with a
  manual `Check` run and `base=HEAD`.
- An Application on the old chart must already satisfy the new admission rules at its next
  deploy: a host granted in `applicationHosts`, no Certificate. The five fixtures and
  spwn-web's objects pass; an app whose real objects differ from its fixture would be
  refused, which is a failed deploy and not an outage.

### Clean up, after the last step

Pending, the founder's (Status, above): 1 to 3 are cutover step 25, 4 is step 26, the
export's skip list and 5 are in [TODO.md](TODO.md).

1. `kubectl get all,pvc -n platform-planning` and `-n platform-agents` hold only the
   aliases; the `openknowledge` and `studio-intelligence` namespaces are empty: delete the
   latter two.
2. When the founder has checked no secret spells an old namespace: remove the aliases,
   then the two retired namespaces (`kubectl delete namespace`; Helm keeps them).
3. Delete `src/kubernetes/cutover.yaml`, its line in `helmfile.yaml.gotmpl`, the `legacy`
   and `cutover` branches of `charts/cluster`, and the skip list of the export.
4. Move each Infisical folder to its derived path and delete its line of the override
   table; it ends as `{}`.
5. When every application has left port 80: remove `v1-http` from `charts/manifest`.
   Grafana's contact point dials studio-alerts on port 80 today, which both the old
   `app` chart and this one serve (`src/scripts/tests/alert-relay-port.test.sh`): move the
   contact point to the pod's port first.

## Health: what each unit asserts, and what waits

Every unit's `health` section is written from `reports/health-inventory.md`, with the
checks that hold on the cluster today and no other. Probes it proved wrong are fixed:
VictoriaLogs and VictoriaTraces are `kind: http`, Paperclip's smoke is `/api/health`,
OpenPanel's API and worker use `/healthz/ready` and `/healthz/live`, cloudflared's liveness
is `/healthcheck`, plan-objects' is `/health`.

Waiting on something outside this tree's charts, and therefore **not** written as checks:

| Check                                                    | What it waits for                                              |
| -------------------------------------------------------- | -------------------------------------------------------------- |
| signews-web, jterrazz-web: `alive: /healthz`             | a static route in each application (owner's code)              |
| signews-api: age of the last successful pipeline run     | a gauge `signews_pipeline_last_success_timestamp_seconds`      |
| studio-alerts: deliveries to Slack                       | a counter `studio_alerts_deliveries_total{result}`; until then nothing can report that notifications themselves are down |
| cloudflared: tunnel connections                          | its `/metrics` scraped (annotation and admission of victoria-metrics) |
| external-dns: last sync, soft errors                     | the same                                                       |
| infisical: reconcile errors                              | the same                                                       |
| mcp-gateway: config synchronized, 5xx rate               | the same                                                       |
| openpanel: queue depth, buffer flushes                   | op-worker's metrics scraped, and a threshold after a week      |
| infisical: an InfisicalSecret that stopped syncing       | a `customResourceState` entry in kube-state-metrics            |
| disk used by each volume                                 | nothing offers it for a hostPath volume                        |

The prober (`jterrazz/studio-prober`) runs since 2026-12-15 and alerts on the checks the
Records declare, beside the rules of `telemetry/platform`.

## What is not closed

- **An app named `<repo>-<word>` and shared** would have the instance name a repository
  `<repo>` may claim with environment `<word>`. The environment list is closed (prod,
  staging), so the pair would need an app literally named `<repo>-staging`; none exists.
- **One registry push account for every repository, and one Infisical identity for the
  operator**: Infisical and registry configuration, the founder's part. The registry rule
  added here stops a chart version being overwritten, not one repository pushing another's
  image.
- **The hosts an application may use are a second list** (`applicationHosts`), beside the
  host its manifest writes. Adding a host to an application is now two changes in two
  repositories.
- `automountServiceAccountToken` for VictoriaLogs and VictoriaTraces, and the items listed
  under "Security findings folded in" as deliberately not done.
- `render-diff` does not compare `matchExpressions` selectors and has no table of renames;
  `applications_test.yaml` names the repository `jterrazz/studio-console` where the live
  one is `studio-os`.

## Verified, and not

Verified, on throwaway clusters and containers on a Mac (2026-12-14), never on the node:

- `helm unittest` on both charts, and `make check` but for `check-docs`.
- The `cluster` release with `cutover.yaml` applied over the pre-restructure cluster chart
  and stand-in old pods: their traffic holds; without the file it is cut.
- The whole tree, nothing pending, applies on an empty k3s (31 releases, none failed). No
  pod is waited for there.
- `specs/specs/admission/app-deployer-ownership` and `host-access`: 104 cases against a real
  API server (k3s 1.37.1) with the Infisical, Traefik and cert-manager definitions installed,
  among them the Record identity, a check aimed at another namespace, a POST check, and the
  readers' port 6443 (2026-12-15).
- The `Record` CRD accepted by that API server, and every Record the tree renders (20
  Services, the fixtures, the prober) accepted by it in a server dry run.
- The whole cutover, 00 to 25, replayed on the rehearsal cluster from a reset of the old
  tree, each step dry-run first (run `infra-final-2`, 2026-12-15, 1823s, every baseline
  compared): chart 2.0.0 pushed once, then judged identical on every later deploy; 26 Records
  at the end (20 Services, 6 Applications), no release failed. The apps deployed through the
  rehearsal's own shim, not studio-actions.
- The OpenKnowledge image built and scanned; its Host check; the gateway reaching it.
- The registry's access rules, on a throwaway zot with fake accounts.
- The nightly export's script against stub and real engines (`make test-export`).

Since verified in production (2026-12-15, steps 00 to 24): every unit's step over its
real old release, each volume created again on its directory with no row lost, the
applications' deploys as their GitHub OIDC identity, `allowCrossNamespace: false` with every
route answering, and cli-proxy-api as uid 1000 with the live login. The pairs table held
but for one pair, signews-api -> cli-proxy-api, cut about 3 h between steps 21 and 23.

Not verified before the cutover (the list as written then):

- No object of this branch has been applied to the live cluster.
- **A unit's step over its real old release**: the uninstall, the PersistentVolume created
  again on a directory that holds data, the pod starting on it.
- The pairs table, and a lookup through an alias.
- `allowCrossNamespace: false` against the running Traefik.
- The OIDC rule on the account's id against a real token (the id was read from GitHub's
  API; a token's claim is a string, which the rule assumes).
- cli-proxy-api's upstream image as uid 1000.
- `images.yaml` and the `publish` role have never run; `image.sh --push` has not pushed.
- Whether any secret's value spells an old namespace.

## The manual

`docs/` describes this design since 2026-12-15: ADR-032 to ADR-039 (Proposed) record its
decisions, ADR-010, 025 and 029 are superseded by ADR-033, and every service folder holds a
README. What is still open after the cutover is in [TODO.md](TODO.md).
