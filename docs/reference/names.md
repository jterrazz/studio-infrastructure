# Names

Every name the estate derives, and the pattern it is derived from. For someone
who has a unit in hand and needs its namespace, its secrets folder, its data
directory or its Grafana folder, or the reverse. Why the grammar is cut this
way, and which names are kept as exceptions, is
[Names](../concepts/names.md); the decision is
[ADR-045](../decisions/045-names-and-paths-follow-one-grammar.md).

Source: `src/kubernetes/charts/manifest/files/names.yaml`.

## Who reads the grammar

The file ships inside the published manifest chart, so one copy reaches every
reader. Nobody spells a name a second time:

| Reader | Reads it to |
| --- | --- |
| `charts/manifest` (`templates/_names.tpl`) | derive a unit's namespace, secrets folder, volume root and Grafana folder |
| the helmfile | name each service namespace, and hand the cluster chart its namespaces and policy |
| Ansible, `roles/node_k3s` | write the API server's issuer rules: the account, its id, the audience |
| `tools/deliver/chart.sh`, `generate.sh` | find the registry, the chart repository and the namespace pattern |
| `tools/checks/rules.sh` | compare the service tree and its Records with the grammar (`make check-names`) |
| studio-actions | deploy an application with the chart it pins, which carries this file |

Changing a value here is a chart version: an application sees it at the
version it pins ([Release](../guides/release.md)).

## The constants

Read the [shared constants](../../src/kubernetes/charts/manifest/files/names.yaml) at the revision you deploy.

## The patterns

A `%s` takes, in order, the capability then the service for a Service, and the
application then the environment for an Application. The host level takes
nothing: it is one unit.

Inspect `yq ".service, .application, .host" src/kubernetes/charts/manifest/files/names.yaml`.

What the patterns do not cover is derived by the chart from the same parts:

| Name | Form | Example |
| --- | --- | --- |
| Release, Record, unit | the unit's `identity.name` | `grafana`, `signews-api` |
| Synced Secret | `<unit>-secrets` | `kaneo-secrets` |
| PersistentVolume | `<service>-<volume>`, or `<app>-<environment>-<volume>` | `kaneo-postgres`, `signews-api-prod-data` |
| Claim | `<unit>-<volume>` | `signews-api-data` |
| Dashboard uid | `<unit>-<kind>`, the file's name | `host-node`, `signews-api-business` |
| Rule group | the rules file's name | `backups` |
| Beside an upstream chart | release `<service>`, and `<service>-manifest` for what this chart adds | `grafana`, `grafana-manifest` |

A hostname is not in the grammar: it is declared by the unit that answers it.
Every one is listed in [Hosts](hosts.md).
