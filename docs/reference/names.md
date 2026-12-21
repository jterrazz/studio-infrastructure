# Names and hosts

Find what belongs to a unit, or which unit a name belongs to. Why names have
this shape, and which exceptions stay, is [Names](../concepts/names.md).

Source: `src/kubernetes/charts/manifest/files/names.yaml`. For the exact
patterns, run `yq ".service, .application, .host"` on it.

## From a unit to its names

| Name | Service, for `kaneo` | Application, for `signews-api` in `prod` |
| --- | --- | --- |
| Folder | `src/kubernetes/services/workspace/kaneo/` | `.infrastructure/` in its repository |
| Namespace | `workspace-kaneo` | `signews-api-prod` |
| Infisical folder | `/services/workspace/kaneo` | `/applications/signews-api` |
| Grafana folder | `Services/workspace/kaneo` | `Applications/signews-api` |
| Data directory | `/srv/studio/volumes/services/workspace/kaneo/` | `/srv/studio/volumes/applications/signews-api/prod/` |
| Release, Record | `kaneo` | `signews-api` |
| Synced Secret | `kaneo-secrets` | `signews-api-secrets` |
| Volume | `kaneo-postgres` | `signews-api-prod-data` |
| Claim | `<unit>-<volume>` | `signews-api-data` |
| Dashboard uid | `<unit>-<file name>` | `signews-api-business` |

A service installed from a vendor's chart has two releases: `grafana`, and
`grafana-manifest` for what this repository adds.

## Hosts

| Zone | Reached from |
| --- | --- |
| `<name>.internal.jterrazz.com` | the tailnet |
| `<product>.staging.jterrazz.com` | the tailnet |
| any other | the internet |

Run `make -s generate VIEW=hosts` for every hostname, its unit and its
audience. For an application, the view shows what the platform grants; what it
serves is in its Record.

An MCP server has no hostname of its own. It is a path of
`agentgateway.internal.jterrazz.com`.

## Who reads the patterns

| Reader | For |
| --- | --- |
| the manifest chart | every name in the table above |
| the helmfile | the namespace of each service |
| Ansible, role `node_k3s` | which GitHub identities the API accepts |
| `tools/deliver/chart.sh`, `tools/generate/generate.sh` | the registry and the chart's address |
| `make check-names` | comparing the tree with the patterns |
| studio-actions | deploying an application, through the chart it pins |

A change to the file is therefore a new chart version.
