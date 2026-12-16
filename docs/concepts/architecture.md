# Architecture

One machine, four layers, one contract. This page is the shape of the system
and the reason for each boundary; how a flow is consented is
[Connections](connections.md), how health is judged [Health](health.md), how
agents reach tools [MCP](mcp.md), and the boundary gate by gate
[Security](security.md).

## The rule

**A capability is the one name.** A capability is what the cluster offers,
and there are seven: `networking`, `secrets`, `registry`, `telemetry`,
`analytics`, `workspace`, `ai`. Its word is the folder, the namespace and the secrets folder of every service
that provides it ([ADR-032](../decisions/032-a-capability-is-the-one-name-of-a-platform-service.md)):

| Where         | Grafana, a telemetry service             |
| ------------- | ---------------------------------------- |
| Folder        | `src/kubernetes/services/telemetry/grafana/` |
| Namespace     | `platform-telemetry`                     |
| Secrets       | Infisical `/services/telemetry/grafana`  |
| Release, unit | `grafana`                                |

So `ls src/kubernetes/services/` lists what the cluster can do, and one word
finds a service's code, pods, secrets and consumers. There is no hierarchy of
"foundations" under "products": everything depends on everything, so things
are filed by what they bring.

## Two kinds of unit

Everything that runs is a **unit**: one folder, one `manifest.yaml`, one
release, one identity. A unit is one of two kinds, decided by who wrote its
code ([ADR-037](../decisions/037-third-party-tools-are-services-and-the-founders-code-is-an-application.md)).

| Kind          | What it is                     | Lives in                                               | Deployed by                       | Namespace                      |
| ------------- | ------------------------------ | ------------------------------------------------------ | --------------------------------- | ------------------------------ |
| `Service`     | a third-party tool             | `src/kubernetes/services/<capability>/<service>/` here | this repository's Deploy, from main | `platform-<capability>`       |
| `Application` | the founder's code             | its own repository, `.infrastructure/`                 | its own CI, as its GitHub identity | `<app>-<env>`, or `<app>` when shared |

Both kinds write the same file and get the same treatment: one schema, one
chart, one Record, one way to declare health and flows. What differs is only
who deploys and where the image comes from: a Service pins an upstream image
(or builds one here from `upstream/Dockerfile` when the tool ships none); an
Application's CI builds its own. The portal and the prober are Applications
like any other, granted by name what they may read.

## The unit folder

**Whoever owns a format owns its file** ([ADR-033](../decisions/033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)).
What is written in our vocabulary is one file under one strict schema; what is
written in another tool's format keeps that tool's file.

```text
<unit>/                     services/<capability>/<service>/, or .infrastructure/ of an app
  manifest.yaml             ours: identity, runtime, storage, connections, health, environments
  telemetry/dashboards/     Grafana's: one <kind>.json per dashboard
  telemetry/alerts/         Grafana's: one <name>.yaml per rule group, named by the file
  upstream/                 the tool's: its chart's values.yaml, its config, its Dockerfile
  README.md                 what the code cannot say (a service's)
```

| To...                                       | Open                                |
| ------------------------------------------- | ----------------------------------- |
| bump a version, change memory, read a secret | `runtime`                          |
| know who talks to whom, open a flow         | `connections`                       |
| touch a volume (the one place data is lost) | `storage`                           |
| add a check                                 | `health`                            |
| change a dashboard or an alert              | `telemetry/`                        |
| tune the tool itself                        | `upstream/`                         |

The unit's place in the tree is also its place elsewhere: Infisical
`/services/<capability>/<service>` or `/applications/<app>`
([Secrets](../reference/secrets.md)), and the Grafana folder
`Services/<capability>/<service>` or `Applications/<app>`, derived by the chart
for its dashboards and rule groups alike
([ADR-041](../decisions/041-grafana-folders-mirror-the-tree-and-are-derived.md)).
The host level is the same word in every place: `src/kubernetes/host/` (the
unit `platform`: the node, the cluster, the ingress), Infisical `/host`, the
Grafana folder `Host`.

```text
Grafana
├── Host                                   cluster · ingress · node · workload, the platform-* rules
├── Services/<capability>/<service>        a third-party tool's own
└── Applications/<app>                     the founder's code
```

One file, because its sections reference each other (a check names a
connection, which names a workload): one schema judges them together and a
review is one diff. Every key is [the manifest reference](../reference/manifest.md).

## Who does what

Each piece has one responsibility, and what it never does is as much the
boundary as what it does.

| Piece                     | Does                                                                                  | Never                                         |
| ------------------------- | ------------------------------------------------------------------------------------- | --------------------------------------------- |
| Ansible (`src/ansible/`)  | the host: VM, k3s, tailnet, firewall, backups; then runs the helmfile on the node      | holds a chart fact                            |
| The helmfile              | derives one release per unit folder, in passes                                        | names a unit                                  |
| `charts/manifest`         | renders one manifest: workloads, volumes, Secret, routes, policies, telemetry, Record | invents a volume's directory                  |
| `charts/cluster`          | namespaces, RBAC, admission policies, the Record CRD, Traefik's shared objects        | renders a workload                            |
| The catalog               | what every Service exposes, generated into the chart (`files/catalog.yaml`)           | is edited by hand                             |
| studio-actions            | an application's build, scan, manifest gate and deploy                               | owns the chart                                |
| The admission policies    | refuse an application anything its manifest would not render                          | see a read                                    |
| A Record                  | one per unit: what it is, exposes, consumes, and its checks, resolved                 | is written by anything but the chart          |
| studio-prober             | runs every declared check, exposes the results                                       | holds a credential of a unit                  |
| Grafana                   | shows every unit's dashboards; alerts on the prober's results and the platform's rules | knows a unit by name in its generic rule      |
| studio-portal             | shows the estate from Records and VictoriaMetrics                                    | stores a state                                |
| The MCP gateway           | the one door to every MCP server, by group and client                                | is bypassed                                   |
| The Infisical operator    | syncs each unit's own folder into `<unit>-secrets`                                    | reads a folder the unit did not derive        |

## The platform knows an application by its grants and its Records

An application belongs to its repository: its manifest, its tests, its
dashboards and rules are there, and its own CI renders the manifest against the
pinned chart before anything builds. The platform never holds a copy of an
application's manifest, and no chart test, fixture or script is keyed on one:
the chart is proved on synthetic scenarios (`charts/manifest/ci/*-values.yaml`,
[Testing](../guides/test.md#where-a-test-lives)), and an application learns
what the chart refuses from its own CI.

The platform names an application only where the name is the platform's own
policy, each kind in one place:

| Kind                                               | The one place                                                             |
| -------------------------------------------------- | ------------------------------------------------------------------------- |
| the hosts an application may route                 | `charts/cluster/values.yaml`, `applicationHosts`                          |
| a repository deploying an app named apart from it   | `charts/cluster/values.yaml`, `repositoryApplications`                    |
| who reads the Records, who dials every checked unit | `charts/manifest/files/grants.yaml`                                       |
| a Service consenting to an application as client   | that Service's `manifest.yaml` (`exposes ... to:`), and the generated catalog |
| where Grafana sends a notification                 | `services/telemetry/grafana/upstream/contact-point-slack.yaml`            |
| who the MCP gateway admits                         | `services/ai/mcp-gateway/upstream/config.yaml`                            |

Everything else the platform knows of an application it reads from the
application's Records, live
([ADR-042](../decisions/042-the-platform-knows-an-application-only-by-its-grants-and-records.md)).

## The machine

A single OrbStack VM (`studio-infrastructure`, Debian 13 trixie, arm64) on
the dev Mac, running single-node k3s on SQLite
([ADR-007](../decisions/007-k3s-runs-single-node-on-sqlite.md)).
`src/scripts/deploy.sh` creates it with one `orbctl create` when it does not
exist, Ansible configures it, and Helmfile deploys onto it.

There is no provisioning state: the VM's existence is the state. There is no
GitOps controller: a deploy is `helmfile apply`, run on the node from CI or
from the Mac. There is no second target: bringing a rented one back is
[Resurrect Hetzner](../guides/resurrect-hetzner.md)
([ADR-004](../decisions/004-one-orbstack-vm-is-the-only-target.md)).

## Four layers

| Layer             | What it covers                                                                                           | Applied by                                      |
| ----------------- | -------------------------------------------------------------------------------------------------------- | ----------------------------------------------- |
| Host              | the VM itself: `roles/{base,security,resolved,tailscale,k3s,backup}`                                     | `make deploy`, from the Mac only                |
| Cluster           | the `cluster` release (`charts/cluster`), plus Traefik's bundled config and CoreDNS (`roles/cluster`)    | the first helmfile pass, and `roles/cluster`    |
| Platform services | one release per `services/<capability>/<service>/manifest.yaml`, two beside an upstream chart            | Deploy on merge, or `make deploy-platform`      |
| Applications      | each application's own repository, through the published `charts/manifest` at the version it pins       | each application's own pipeline                 |

The helmfile applies its releases in passes ([ADR-009](../decisions/009-one-helmfile-declares-every-platform-release.md)):
`cluster` (namespaces, policies, the Record CRD), `operators` (a unit whose
upstream chart installs CRDs others use: cert-manager, the Infisical
operator), `claims` (every `<service>-manifest` an upstream chart mounts),
then everything else.

## Two ways in, neither an open port

Public traffic arrives through an outbound tunnel: the Cloudflare edge, then
`cloudflared` in `platform-networking`, then Traefik's `tunnel` entrypoint,
then the unit; external-dns writes each public host's record off its
IngressRoute. Private traffic (every `*.internal` and `*.staging` host, the
API server) is tailnet-only: Traefik's LoadBalancer admits the Tailscale range
alone, a private route sits on `websecure`, which cloudflared cannot reach,
and the nft guard keeps every other port of the node shut
([ADR-002](../decisions/002-public-traffic-enters-through-a-cloudflare-tunnel.md),
[ADR-003](../decisions/003-traefiks-service-is-the-tailnet-gate.md),
[ADR-006](../decisions/006-the-host-has-no-public-inbound-path.md),
[ADR-026](../decisions/026-a-public-route-is-published-by-its-ingressroute.md)).

```text
 INTERNET · Cloudflare edge                     TAILNET · SSH, CI runners, laptops
        ▲ outbound QUIC tunnel                    │ tailscale0, 100.64.0.0/10
┌───────┼─── OrbStack VM · nft guard ─────────────┼─────────────────────────┐
│ ┌─────┼───── k3s ───────────────────────────────┼───────────────────────┐ │
│ │ cloudflared ──► :tunnel ── Traefik ── :websecure ◄── klipper-lb       │ │
│ │ platform-networking  │                 │  admits the tailnet alone    │ │
│ │                      ▼                 ▼                              │ │
│ │      public: jterrazz.com      private: *.internal.jterrazz.com       │ │
│ │      sig.news · spwn.sh                 *.staging.jterrazz.com        │ │
│ └───────────────────────────────────────────────────────────────────────┘ │
└───────────────────────────────────────────────────────────────────────────┘
```

## Data outlives the cluster

Every volume is a hostPath PersistentVolume, `Retain`, under
`/var/lib/k8s-data`, a symlink to `~/.studio-infrastructure/data` on the Mac
through OrbStack's `/mnt/mac` share, so `make destroy && make deploy` repaves
the VM and keeps the data
([ADR-008](../decisions/008-storage-on-orbstack-spends-fsyncs-not-bytes.md)).
A volume's directory is the one fact never derived: `storage.<volume>.path` is
always written; a test pins every Service's, and the rule an Application's
follows (`/var/lib/k8s-data/<instance>`). Every volume is exported each
night; how, and how it comes back, is [Operate](../guides/operate.md#backups).

## Names

Every name says who owns the thing
([ADR-023](../decisions/023-names-follow-the-owner-and-one-name-runs-through-everything.md)).
A platform namespace is `platform-<capability>`, declared in
`charts/cluster/values.yaml`; which service runs in which is
[Services](../reference/services.md). An application is `<brand>-<role>`
(`studio-console`, `signews-api`): that one name is its release, image, volume,
data directory and Infisical folder, with a namespace `<app>-<env>` per
environment, created by its own deploy, or one `<app>` when `scope: shared`.

Every namespace but Kubernetes' own carries `studio.jterrazz.com/tier:
service | application` (`platform | app` until each is relabelled: the
cluster chart and an app's next deploy move them, and the selectors admit
both until then), and an app namespace also `studio.jterrazz.com/repository`,
`studio.jterrazz.com/app` and `studio.jterrazz.com/environment` (or
`studio.jterrazz.com/scope: shared`), which the ownership policy and the
platform contract select on. Every key the estate invents is under
`studio.jterrazz.com/`.

Two words carry more than one meaning:

- **platform** is the layer above k3s: `playbooks/platform.yml`,
  `make deploy-platform`, the `platform-*` namespaces, and the unit
  `platform` at the host level (`src/kubernetes/host/`, Grafana's `Host`) that
  holds the dashboards and rules of the node, the cluster and the ingress,
  which no single service owns.
- **capability** is a folder under `services/`, and also an `exposes` entry
  that injects env into its consumers (`telemetry`, `intelligence`): the
  second is consumed by name, and `intelligence` is provided by a service of
  the `ai` capability.

## The tree

```text
src/
├── ansible/        playbooks/site.yml      base → security → resolved → tailscale → k3s → backup → platform
│                   playbooks/platform.yml  cluster → cloudflare → helm → releases → publish, what CI runs
│                   inventories/            orbstack.yml · ci.yml · k3d.yml, and group_vars/all/
├── kubernetes/     helmfile.yaml.gotmpl    every release, derived from services/ and host/ (ADR-009)
│                   charts/                 manifest · cluster
│                   services/<capability>/<service>/   one unit each
│                   host/                   the host level: the unit platform (Grafana's Host)
└── scripts/        deploy.sh · helmfile.sh · render-diff.sh · generate.sh · chart.sh · backup.sh · export-drill.sh
specs/specs/        the platform contract on @jterrazz/test (ADR-022)
docs/               this manual and its decisions
skills/             the agent skills other repositories load
```

## What is still temporary

Each clause below is marked `hazard: temporary` where it lives, and
[TODO.md](../../TODO.md) says what removes it:

- `v1-http`: an Application's Service also answers on port 80 while anything
  written against the `app` chart dials it there;
- a rule group's `name: <its file's name>`, which `charts/manifest` 2.3.0
  still accepts, since 2.2.0 requires it;
- `secrets-path-overrides.yaml`, in the tree and in the chart: empty, every
  unit reads its derived folder; the code that reads it is still there.
