# Names

Every name in the estate is derived from two facts: what kind of unit it is,
and where it sits in the tree. One grammar file states the patterns, every
reader derives from it, and nobody spells a namespace or a path by hand. This
page explains the grammar, the rule for hostnames, and the exceptions that
were kept on purpose.

> **For:** anyone naming a new thing, or wondering why a name looks odd.
> **Before:** [Units](units.md). **Next:** the generated
> [names reference](../reference/names.md) and
> [hosts reference](../reference/hosts.md).

## Why it exists

Names had drifted five times. Application namespaces were `<env>-<app>` while
their volumes were `<app>-<env>`. The data root was named after a technology
(`k8s-data`) and mixed four layouts. Service namespaces said `platform-`,
which described the repository, not the thing. Gateway hosts used a second name for the same tool.

Each drift cost the same thing: a reader could not go from one place to the
next without a lookup table, and a rename had to touch thirty files because
the prefix was spelled in thirty files. The answer has two parts: one tree
that every system mirrors, and one file that holds the patterns
([ADR-045](../decisions/045-names-and-paths-follow-one-grammar.md)).

## One tree, mirrored everywhere

A unit's place in the repository is its place in every other system.

```mermaid
flowchart LR
  unit["services/analytics/openpanel"] --> ns["namespace<br/>analytics-openpanel"]
  unit --> secrets["Infisical<br/>/services/analytics/openpanel"]
  unit --> folder["Grafana folder<br/>Services/analytics/openpanel"]
  unit --> volumes["volumes<br/>/srv/studio/volumes/services/analytics/openpanel/"]
  unit --> release["release, Record<br/>openpanel"]
```

| System | Host level | A service | An application |
| --- | --- | --- | --- |
| Repository | `src/kubernetes/host/` | `src/kubernetes/services/<capability>/<service>/` | its own repository, `.infrastructure/` |
| Namespace | `host` | `<capability>-<service>` | `<app>-<environment>` |
| Infisical | `/host` | `/services/<capability>/<service>` | `/applications/<app>` |
| Grafana | `Host` | `Services/<capability>/<service>` | `Applications/<app>` |
| Volumes | none | `/srv/studio/volumes/services/<capability>/<service>/<volume>` | `/srv/studio/volumes/applications/<app>/<environment>/<volume>` |
| Label `studio.jterrazz.com/tier` | `service` | `service` | `application` |

Reserve `/host` for the node and deployment machinery when no single unit
owns the key. A key for one Service belongs in `/services/<capability>/<service>`,
and one for an Application in `/applications/<app>`, even when the deploy or a
person uses it. Tunnel administration follows cloudflared. The edge policy
covers all public zones and stays in `/host`.

Traefik runs in `kube-system`. Grafana's data uses `/var/lib/studio/volumes`
in the VM. For applications the final component is the manifest path, which
can span several directories.

Each service has a namespace of its own, so its quota, its pod security
level and its Secrets stop at its edge. A service and an application may
share a prefix; rendering and admission refuse only an exact collision.

The patterns are data, in
`src/kubernetes/charts/manifest/files/names.yaml`. The manifest chart, helmfile, Ansible and scripts read it. Admission
also constrains paths and namespace shapes. `make check` compares the tree and the generated catalog with it.

## What a unit is called

- **A service carries the software's name**: `grafana`, `zot`,
  `cli-proxy-api`. Its role is already said by the capability above it, and
  changing the software means a new unit with new data, so the name never
  lies. The MCP gateway was once named for its role; it is `agentgateway`.
- **An application carries its repository's name**, `<brand>-<role>`:
  `signews-api`, `studio-os`. That one name is its release, image, volume
  prefix and secrets folder.
- **A workload inside a unit is prefixed by the unit**: `kaneo-postgres`,
  `openpanel-postgres`. The prefix keeps the workload recognizable in
  cluster-wide reports.

## What a hostname is called

**An internal host names the tool or product.** The two gateways follow the
same rule as Grafana and Paperclip. A separate role name forced readers to
translate between the URL and the service in the catalog. The founder chose
consistency across internal hosts on 18 December 2026.

Private hosts live under `internal.jterrazz.com`, staging ones under
`staging.jterrazz.com`, both reachable from the tailnet alone
([Networking](networking.md)). A product keeps the same first label in both
zones.

A gateway keeps the tool name for its host and connection. Its environment
variables follow the client protocol so an SDK can use them directly
([ADR-050](../decisions/050-gateway-variables-follow-the-client.md)).
A consumer of `cli-proxy-api` gets `OPENAI_BASE_URL` including `/v1` and
`OPENAI_API_KEY`. The same names apply [outside the cluster](outside.md#model-clients).

An MCP server never has a hostname of its own. It is a path behind the one
door, `agentgateway.internal.jterrazz.com/<group>/mcp`
([Gateways](gateways.md)).

## The exceptions

Each of these breaks a rule above, was examined, and stays. They are written
here so that nobody "fixes" one.

| Name | Rule it bends | Why it stays |
| --- | --- | --- |
| `signews.jterrazz.com` | a product's public API under the founder's domain, not `sig.news` | the mobile application calls it; on the founder's own domain it survives any change to the site |
| `signews-next.jterrazz.com` | a second public host for one API | the App Store release 4.0.0 still calls it; keep it until that build is replaced |
| `signews.internal.jterrazz.com` | names the product, while the unit is `signews-api` | a product keeps one label across zones; `signews-api.internal` would break the symmetry with `signews.staging` |
| `registry.internal.jterrazz.com` | never to be renamed | every image reference in every repository and every running pod contains it |
| `analytics.jterrazz.com` | names a function, served by OpenPanel | the ingest address is embedded in the public sites' pages; it is a contract, not a product |
| OpenKnowledge | a service some plans retired | kept: it is the knowledge base the agents read through the MCP door |
| Traefik in `kube-system` | the bundled controller and its shared middlewares | k3s bundles and runs it there; the unit declares its connections all the same |
| Infisical project `studio-ci` | a second project beside the mirrored tree | a separate project is the cleanest boundary for an identity federated from GitHub |

## Two machines, two path conventions

The same data is named twice, once by each operating system's own rule.

| Where | Convention | Paths |
| --- | --- | --- |
| The Mac | XDG, under the account's home | data in `~/.local/share/studio-infrastructure`, credentials in `~/.config/studio-infrastructure/.env`, audit logs in `~/.local/state/studio-infrastructure` |
| The VM | the Linux hierarchy | persistent data under `/srv/studio`, node-local data under `/var/lib/studio` |

On the Mac the three directories separate what is backed up, what is secret
and what is disposable, and nothing sits in a checkout. In the VM `/srv`
says the data is served by this machine and outlives it, `/var/lib` that a
rebuild erases it ([Data](data.md)).

## Names outside the tree

Objects in a console follow the same idea: the name says the job
([Outside the repository](outside.md)).

| Object | Pattern | Examples |
| --- | --- | --- |
| A vendor API token | `studio-<job>` | `studio-dns`, `studio-certificates` |
| A tailnet trust credential | `studio-ci-<subject>` | `studio-ci-main`, `studio-ci-deploy` |
| A tailnet tag | `tag:<role>` | `tag:cluster`, `tag:ci-deploy` |
| An Infisical identity | `studio-<reader>` | `studio-host`, `studio-ci` |
| A heartbeat | what it proves alive | **Alerting**, **Infrastructure** |
| A Slack channel | `alerts-<severity>` | `alerts-critical`, `alerts-warning` |

The two Macs carry names that predate the rule. The tailnet policy already
calls them by role (`cluster-host`, `agent-mac`). Their device names are
decided (`studio-nucleus` for the cluster Mac, `studio-vm-linux` for the
agents' Mac). Use their current device names until the rename takes effect.

## Renaming without breaking a client

The two gateways switched with their clients, without aliases. For a staged
rename, serve both hosts until the last client switches. A redirect is not used for an API or an MCP
endpoint: clients that POST with an authorization header do not follow one.
The procedure is [Rename a host](../guides/rename-a-host.md).

## What was rejected

- **`/var/lib/k8s-data`.** It named a technology and could not be derived from
  a unit's identity.
- **k3s' own volume provisioner.** Its paths are opaque (`pvc-<uid>`), and a
  recreated volume points at an empty directory
  ([ADR-007](../decisions/007-k3s-runs-single-node-on-sqlite.md)).
- **One root for everything under `/var/lib`.** By convention that is state a
  rebuild erases. Two roots say which data survives: `/srv/studio` persists,
  `/var/lib/studio` is local to the node and disposable ([Data](data.md)).
- **Short names for applications** (`os`, `alerts`). The repository rule gives
  `studio-os`; the product is displayed as "os".

## What can go wrong

- **A renamed namespace kills tokens bound to it.** The MCP clients' tokens
  name their ServiceAccount's namespace, so a namespace rename is also a
  token rotation, done in the same window.
- **A renamed release orphans its volume.** The volume's claim reference
  carries the namespace. Paths and namespaces therefore moved together, once.
- **A change to the grammar is a chart version.** `names.yaml` ships in the
  published chart: every application must move its pin to follow.
