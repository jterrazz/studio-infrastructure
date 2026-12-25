# Agent brief

**Read [the constitution](CONSTITUTION.md) first.** It says what the maintainer expects of this project, and it wins
over the code and every other page. Never edit it: when a task goes against it, stop and ask.

One k3s cluster on one Mac mini, deployed by one pipeline. Everything that runs is a **unit**: one folder,
one `manifest.yaml`. **The explanation of a folder is its README.** Read the one of the folder you are about
to change; [docs/README.md](docs/README.md) holds what crosses them.

## Where to go

| You are about to | Read |
| --- | --- |
| understand the whole | [Architecture](docs/concepts/architecture.md) |
| edit a `manifest.yaml`, or the chart | [The manifest](src/kubernetes/charts/manifest/README.md) |
| add or change a tool | [Services](src/kubernetes/services/README.md), then the tool's README |
| name something | [One name finds everything](src/kubernetes/README.md#one-name-finds-everything) |
| give a right, or name an application here | [Policy](src/kubernetes/policy/README.md) |
| change the machine or a role | [The machine](src/ansible/README.md) |
| put an application on the platform | [Add an application](docs/guides/add-an-application.md) |
| add a check, a rule or a dashboard | [Add an alert](docs/guides/add-an-alert.md), the `studio-grafana` skill |
| touch a secret, or a vendor's console | [Security](docs/concepts/security.md#secrets), [Outside the repository](docs/reference/outside.md) |
| commit anything | [Develop](docs/guides/develop.md#before-you-commit) |
| repair something | [Operate](docs/guides/operate.md) |

Why a choice was made is in [docs/decisions/](docs/decisions/).

## Commands

```bash
make check                    # run the CI checks on the tree
make diff                     # what your change does to the rendered releases, offline
make generate                 # refresh generated files
make -s generate VIEW=alerts  # print a view: alerts, hosts, services, secrets, manifest
make test VANTAGE=auto        # question the live platform from this Mac
make help                     # everything else
```

## What agents get wrong

- **Never spell a name by hand.** Namespaces, secrets folders and volume roots derive from
  `src/kubernetes/charts/manifest/files/names.yaml`.
- **Never edit a file under `generated/`.** Edit its source, then run `make generate`.
- **There is one target.** A `target`, `manageDns` or `deployment_target` branch is never the answer.
- **Do not bring back** Prometheus, Loki, Tempo, Alloy, n8n, Portainer, LibreChat or ToolHive. They were removed or
  rejected.
- **An alert or a check needs its `### <name>` entry**, with `Why:` and `Respond:`, in its unit's README.
- **Write a decision `Proposed`.** Only the founder writes `Accepted`.
- **Never deploy from the Mac while CI deploys.** Read the checked-out commit in a deploy's log before you call a change
  live.
