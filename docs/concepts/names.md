# Names

Every name is derived from what a unit is and where it sits in the tree. One
file holds the patterns, and nobody spells a namespace or a path by hand. This
page also lists the names that break the rule on purpose.

> **Run** · [The node](node.md) · [Units](units.md) · **Names** · next:
> [Networking](networking.md)

## Why it matters

A name here is how you get from one system to another. The former rule had been
revised five times, one exception at a time: namespaces were `<env>-<app>` while
volumes were `<app>-<env>`, and one prefix was spelled in thirty files. Going
from a dashboard to its data took a lookup table
([ADR-045](../decisions/045-names-and-paths-follow-one-grammar.md)).

## One tree, everywhere

```mermaid
flowchart LR
  unit["services/analytics/openpanel"] --> ns["Namespace<br/>analytics-openpanel"]
  unit --> secrets["Infisical<br/>/services/analytics/openpanel"]
  unit --> folder["Grafana<br/>Services/analytics/openpanel"]
  unit --> volumes["Data<br/>volumes/services/analytics/openpanel/"]
```

| System | Host | Service | Application |
| --- | --- | --- | --- |
| Repository | `src/kubernetes/host/` | `src/kubernetes/services/<capability>/<service>/` | its own, `.infrastructure/` |
| Namespace | `host` | `<capability>-<service>` | `<app>-<environment>` |
| Infisical | `/host` | `/services/<capability>/<service>` | `/applications/<app>` |
| Grafana | `Host` | `Services/<capability>/<service>` | `Applications/<app>` |
| Data, under `/srv/studio/volumes` | none | `services/<capability>/<service>/<volume>` | `applications/<app>/<environment>/<volume>` |

The patterns are in `src/kubernetes/charts/manifest/files/names.yaml`. It
ships inside the published chart, so applications use the same ones.
`make check` compares the tree with it.

## Choosing a name

- **A service takes the software's name**: `grafana`, `zot`. The capability
  above it already says its role. Replacing the software means a new unit with
  new data, so the name never lies.
- **An application takes its repository's name**, `<brand>-<role>`:
  `signews-api`, `studio-os`.
- **A workload is prefixed by its unit**: `kaneo-postgres`.
- **An internal host names the tool or product**: `grafana.internal`,
  `kaneo.internal`. A second name for the role would force a translation
  between the URL and the catalog.
- **An injected variable follows the client's protocol**, not our names. A
  consumer of the model gateway gets `OPENAI_BASE_URL` and `OPENAI_API_KEY`,
  which SDKs read by themselves
  ([ADR-050](../decisions/050-gateway-variables-follow-the-client.md)).

## Two roots for data

| Root on the node | Where the bytes are | After a rebuild |
| --- | --- | --- |
| `/srv/studio/volumes` | the Mac: `~/.local/share/studio-infrastructure/volumes` | still there |
| `/var/lib/studio` | the VM's own disk | gone |

Each side follows its own system's convention: XDG on the Mac (data in
`~/.local/share`, credentials in `~/.config`, logs in `~/.local/state`), the
Linux hierarchy in the VM.

## The exceptions

Each was examined and stays. Do not fix them.

| Name | What it breaks | Why it stays |
| --- | --- | --- |
| `registry.internal.jterrazz.com` | names a role, not `zot` | every image reference in every repository contains it |
| `analytics.jterrazz.com` | names a role, not `openpanel` | the public sites' pages send events to it |
| `signews.jterrazz.com` | a product API outside `sig.news` | the mobile application calls it, whatever happens to the site |
| `signews-next.jterrazz.com` | a second host for the same API | the App Store build still calls it, until that build is replaced |
| `signews.internal.jterrazz.com` | the unit is `signews-api` | a product keeps one label in every zone |
| Traefik in `kube-system` | not in `networking-traefik` | k3s runs it there |
| Grafana's data in `/var/lib/studio` | not under the persistent root | it is disposable: dashboards and rules are files |
| Infisical project `studio-ci` | outside the mirrored tree | CI reads it with an identity federated from GitHub, which deserves its own project |

## What was rejected

- **`k8s-data` as the data root.** It named a technology.
- **k3s' own volume provisioner.** Its paths are opaque, and a recreated claim
  gets an empty directory.
- **Short application names** (`os`, `alerts`). The repository's name wins;
  the product may still be displayed as "os".

## What can go wrong

- **Renaming a namespace invalidates the tokens bound to it**, such as the MCP
  clients'. Rotate them in the same window.
- **Changing the grammar is a chart version.** Every application must move its
  pin to follow.
- **Renaming a host breaks clients you cannot see.** Use
  [Rename a host](../guides/rename-a-host.md).

Every pattern with an example, and every hostname, is in
[Names and hosts](../reference/names.md).
