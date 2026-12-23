# What runs

Everything the cluster runs is a **unit**: one folder, one `manifest.yaml`, one name. The deploy
installs every folder it finds, so there is no list of services to keep up to date.

| Folder | Holds |
| --- | --- |
| [`services/`](services/README.md) | the tools, one folder per capability (what a tool brings), then one per tool |
| [`host/`](host/README.md) | what watches the machine itself |
| [`policy/`](policy/README.md) | who may do what |
| [`charts/manifest/`](charts/manifest/README.md) | the engine that turns a manifest into Kubernetes objects |
| `charts/cluster/` | what must exist before any unit: namespaces, permissions, admission rules |
| `helmfile.yaml.gotmpl` | reads the folders and installs what it finds |

A new tool also owes a few lines elsewhere, such as its tests. [Add a service](services/README.md#add-a-service)
lists them.

## Three kinds of unit

| Kind | What it is | Its manifest lives in |
| --- | --- | --- |
| `Service` | someone else's tool | `services/<capability>/<tool>/` |
| `Application` | the studio's own code | `.infrastructure/`, in its own repository |
| `Host` | the machine, the cluster and the public entrance, seen as one. It runs nothing | `host/` |

Who wrote the code decides, not how important it is. The relay that sends alerts is an application,
even though the platform relies on it.

## Why one file per unit

A tool was once described in up to five places: chart values, a service file, a helmfile entry, a
network policy, a list in the prober. They drifted. Now one file is reviewed in one diff, and
everything else is derived from it
([ADR-033](../../docs/decisions/033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)).

## A unit's folder

```text
<unit>/
  manifest.yaml   what the unit is
  README.md       why, and what to do
                  about its alerts
  telemetry/      Grafana's own files:
    dashboards/   one per audience
    alerts/       one per rule group
  upstream/       the tool's settings
  image/          to build its image,
                  if it ships none
  tests/          proofs of this unit
```

**Whoever owns a format owns its file.** We never invent our own version of another tool's format. A
Grafana dashboard stays a Grafana file, stored beside the manifest.

## Installed in four passes

Each pass needs what the one before created
([ADR-009](../../docs/decisions/009-one-helmfile-declares-every-platform-release.md)).

1. **The cluster**: namespaces, permissions, admission rules.
2. **The operators**: tools that teach Kubernetes new kinds of object.
3. **The claims**: volumes and Secrets.
4. **Everything else.**

An application does not go through here. Its own pipeline renders its manifest with the published chart.

## One name finds everything

Know where a unit's folder is, and you know its name in every other system.

| System | Service | Application | Host |
| --- | --- | --- | --- |
| Namespace | `<capability>-<tool>` | `<app>-<environment>` | `host` |
| Infisical, the secrets | `/services/<capability>/<tool>` | `/applications/<app>` | `/host` |
| Grafana | `Services/<capability>/<tool>` | `Applications/<app>` | `Host` |
| Data, under `/srv/studio/volumes` | `services/<capability>/<tool>/<volume>` | `applications/<app>/<environment>/<volume>` | none |

So Grafana, in `services/telemetry/grafana/`, runs in the namespace `telemetry-grafana`.

The patterns are in `charts/manifest/files/names.yaml`. Never spell one by hand: `make check` compares
the tree with them. Changing one takes a new chart version, which every application must adopt.

- **A service takes the software's name**: `grafana`, not `dashboards`. Its capability says its role.
- **An application takes its repository's name**, `<brand>-<role>`: `signews-api`.
- **A private address names the tool or product**: `kaneo.internal.jterrazz.com`.

### The exceptions

Each was examined and stays. Do not fix them.

| Name | Why it stays |
| --- | --- |
| `registry.internal.jterrazz.com`, not `zot` | every image reference in every repository contains it |
| `analytics.jterrazz.com`, not `openpanel` | the public sites send events to it |
| `signews.jterrazz.com`, outside `sig.news` | the mobile application calls it |
| `signews-next.jterrazz.com`, a second address for one API | the App Store build calls it, until it is replaced |
| `signews.internal.jterrazz.com`, for `signews-api` | a product keeps one label in every zone |
| `os.internal.jterrazz.com`, for `studio-os` | the address drops the studio's own name |
| Traefik in `kube-system` | k3s runs it there |
| Grafana's data in `/var/lib/studio` | it is disposable: dashboards and rules are files |
| Infisical project `studio-ci`, outside the tree | CI reads it with an identity GitHub signs |

## What can go wrong

- **A renamed unit loses its volume.** The release and the namespace are the identity of the data. A
  rename is an operation, not an edit.
- **A renamed namespace invalidates the tokens bound to it**, such as the MCP clients'.
- **A deleted folder uninstalls nothing.** The release keeps running until someone removes it
  ([Operate](../../docs/guides/operate.md)).
