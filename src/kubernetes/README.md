# What runs

Everything the cluster runs is a **unit**: one folder, one `manifest.yaml`, one identity. The
folders are the only list. Adding a folder adds a unit: there is no
list of services to edit ([what a new one still owes](services/README.md#add-a-service)).

| Folder | Holds |
| --- | --- |
| [`services/`](services/README.md) | the tools, one folder per capability, then one per tool |
| [`host/`](host/README.md) | the dashboards and alerts of what belongs to no single tool |
| [`policy/`](policy/README.md) | what the platform grants, to applications above all |
| [`charts/manifest/`](charts/manifest/README.md) | turns any manifest into Kubernetes objects. Published for applications |
| `charts/cluster/` | what the cluster needs before any unit: namespaces, permissions, admission rules |
| `helmfile.yaml.gotmpl` | reads the folders and installs what it finds |

## Why one file per unit

Until December 2026 a tool was described in up to five places: chart values, a service file, a
helmfile entry, a network policy, a list in the prober. They drifted. One file under one strict
schema is reviewed in one diff, and everything else is derived from it
([ADR-033](../../docs/decisions/033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)).

## Three kinds

| Kind | What it is | Where |
| --- | --- | --- |
| `Service` | someone else's tool | `services/<capability>/<service>/` |
| `Application` | the founder's code, one release per environment | `.infrastructure/` in its own repository |
| `Host` | the machine, the cluster and the public entrance, seen as one. It runs nothing | `host/` |

Who wrote the code decides, not how important it is. The alert relay is an application, even
though the platform relies on it.

## A unit's folder

```text
<unit>/
  manifest.yaml            ours: what the unit is
  README.md                what the code cannot say, and what to do about its alerts
  telemetry/dashboards/    Grafana's format, one file per audience
  telemetry/alerts/        Grafana's format, one file per rule group
  upstream/                the tool's own format: chart values, config files
  image/                   a build context, when the tool ships no image
  tests/                   proofs of this unit
```

**Whoever owns a format owns its file.** What we define is in the manifest. What another tool reads
keeps that tool's format. Nothing is translated.

## From folders to releases

```mermaid
flowchart LR
  tree["The folders"] --> p1["1. Cluster<br/>namespaces, permissions, admission"]
  p1 --> p2["2. Operators<br/>charts that define new resource types"]
  p2 --> p3["3. Claims<br/>volumes and Secrets"]
  p3 --> p4["4. Everything else"]
```

Each pass finds what it needs from the one before
([ADR-009](../../docs/decisions/009-one-helmfile-declares-every-platform-release.md)). An application
does not go through here: its own pipeline renders its manifest with the published chart.

## One name finds everything

A unit's place in the tree gives its name in every other system.

| System | Service | Application | Host |
| --- | --- | --- | --- |
| Namespace | `<capability>-<service>` | `<app>-<environment>` | `host` |
| Infisical, the secrets | `/services/<capability>/<service>` | `/applications/<app>` | `/host` |
| Grafana | `Services/<capability>/<service>` | `Applications/<app>` | `Host` |
| Data, under `/srv/studio/volumes` | `services/<capability>/<service>/<volume>` | `applications/<app>/<environment>/<volume>` | none |

The patterns are in `charts/manifest/files/names.yaml`. Never spell one by hand: `make check` compares
the tree with them. Changing one is a new chart version, which every application must adopt.

- **A service takes the software's name**: `grafana`, not `dashboards`. Its capability says its role.
- **An application takes its repository's name**, `<brand>-<role>`: `signews-api`.
- **A private host names the tool or product**: `kaneo.internal.jterrazz.com`.

### The exceptions

Each was examined and stays. Do not fix them.

| Name | Why it stays |
| --- | --- |
| `registry.internal.jterrazz.com`, not `zot` | every image reference in every repository contains it |
| `analytics.jterrazz.com`, not `openpanel` | the public sites send events to it |
| `signews.jterrazz.com`, outside `sig.news` | the mobile application calls it |
| `signews-next.jterrazz.com`, a second host for one API | the App Store build calls it, until it is replaced |
| `signews.internal.jterrazz.com`, for `signews-api` | a product keeps one label in every zone |
| Traefik in `kube-system` | k3s runs it there |
| Grafana's data in `/var/lib/studio` | it is disposable: dashboards and rules are files |
| Infisical project `studio-ci`, outside the tree | CI reads it with an identity federated from GitHub |

## What can go wrong

- **A renamed unit loses its volume.** The release and the namespace are the identity of the data. A
  rename is an operation, not an edit.
- **A renamed namespace invalidates the tokens bound to it**, such as the MCP clients'.
- **A deleted folder uninstalls nothing**
  ([what to do](../../docs/guides/operate.md#objects-that-need-a-gesture-before-they-move)).
