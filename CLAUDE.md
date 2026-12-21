# Agent brief

One k3s cluster on one machine, deployed by one pipeline. This file routes;
the knowledge is in [docs/README.md](docs/README.md).

## Mental model

`tools/deliver/deploy.sh` creates an OrbStack VM on the Mac, Ansible
(`src/ansible/`) configures it, and Helmfile deploys `src/kubernetes/` onto it.
Everything that runs is a **unit**: one folder, one `manifest.yaml`, of kind
`Host`, `Service` or `Application`. A third-party tool is a `Service`, in
`src/kubernetes/services/<capability>/<service>/`, namespace
`<capability>-<service>`, secrets `/services/<capability>/<service>`; the
founder's code is an `Application`, in its own repository's `.infrastructure/`,
namespace `<app>-<environment>`, deployed by its own CI as its GitHub OIDC
identity. Two charts: `cluster` (namespaces, RBAC, admission, the Record CRD)
and `manifest`, which renders any unit and is published for applications. The
helmfile derives every release from the tree and names no service.

Each unit declares its flows (`connections`, consent from both sides) and its
health (`health.checks`); the chart publishes both in a Record, which the
prober and studio-os only list. Dashboards and rules are Grafana's files in
`telemetry/`, a tool's own config in `upstream/`. Models are reached through
`cli-proxy-api`, MCP servers through `agentgateway` alone.
`specs/` is the platform contract, a TypeScript suite
run against the live cluster.

Three properties explain most of the tree. There is no provisioning state:
the VM's existence is the state. There is no second target: a `target`,
`manageDns` or `deployment_target` branch is never the answer. And every name
is derived from `src/kubernetes/charts/manifest/files/names.yaml`: never spell
a namespace, a secrets folder or a volume root by hand. Prometheus, Loki,
Tempo, Alloy, n8n, Portainer, LibreChat and ToolHive were removed or rejected;
a list that names one is stale, never a cue to bring it back.

## Layout

| Path              | Holds                                                                    |
| ----------------- | ------------------------------------------------------------------------ |
| `src/ansible/`    | the playbooks and roles: the node layer, then the platform layer         |
| `src/kubernetes/` | the helmfile, the two charts, `policy/`, `host/`, `services/<capability>/<service>/` |
| `tools/`    | deploy, generate, render-diff, chart, backup, drills, the reference generators |
| `specs/`          | the platform contract (`specs/specs/`), a TypeScript project of its own  |
| `docs/`           | the manual and the decisions                                             |

## Where to read

| Question | Page |
| --- | --- |
| **The whole** | |
| What is this, and why this way? | [Principles](docs/concepts/principles.md), [Architecture](docs/concepts/architecture.md) |
| What does this word mean? | [Glossary](docs/reference/glossary.md) |
| Why was a choice made? | [docs/decisions/](docs/decisions/) |
| **Run** | |
| What is a unit, and what does the chart derive? | [Units](docs/concepts/units.md), [the chart](src/kubernetes/charts/manifest/README.md) |
| What does a `manifest.yaml` key mean? | [Manifest](docs/reference/manifest.md) |
| How is it named? Which exceptions stay? | [Names](docs/concepts/names.md) |
| What runs, and what is one service for? | [Architecture](docs/concepts/architecture.md#what-runs), then its folder's README |
| **Reach** | |
| Who may talk to whom? | [Connections](docs/concepts/connections.md) |
| How do applications reach models, and agents tools? | [Gateways](docs/concepts/gateways.md) |
| **Protect** | |
| What keeps a request out, and what proves it? | [Security](docs/concepts/security.md) |
| Where does a secret live, and who reads it? | [Secrets](docs/reference/secrets.md) |
| Where is the data, and what is backed up? | [Data](docs/concepts/data.md) |
| What is set in a console, under which name? | [Outside the repository](docs/reference/outside.md) |
| **Change** | |
| I am editing a manifest, template, role or page | [Develop](docs/guides/develop.md) |
| What proves this change? | [Test](docs/guides/test.md) |
| How does it reach the cluster? | [Delivery](docs/concepts/delivery.md), [Release](docs/guides/release.md) |
| May this repository name an application here? | [The boundary](docs/concepts/boundary.md) |
| Where does a shared file or constant go? | [Sharing](docs/concepts/sharing.md) |
| I am deploying an application | [Deploy contract](docs/reference/deploy-contract.md) |
| **Observe** | |
| How is health judged, and who gets which alert? | [Health](docs/concepts/health.md), [Alerting](docs/concepts/alerting.md) |
| I am building a dashboard or a rule | the `studio-grafana` skill, [Add an alert](docs/guides/add-an-alert.md) |
| Something is broken | [Respond to an alert](docs/guides/respond-to-an-alert.md), [Operate](docs/guides/operate.md) |

Every other procedure (backup, restore, upgrade, rotation, repave) is in
[the map](docs/README.md).

## Gestures

```bash
make check                    # run the CI checks on the tree
make diff                     # compare rendered releases with origin/main offline
make generate                 # refresh generated files
make -s generate VIEW=alerts  # print the alert catalogue
make deploy                   # create the VM if absent and run the site playbook
make diff-live                # compare the platform with the running cluster
make test                     # run isolated service and database tests
make test VANTAGE=auto        # select tailnet or internet from this Mac
make test VANTAGE=tailnet     # check public and private routes, TLS and shared specs
make test VANTAGE=node        # check the node contract
```

What each one proves is [docs/guides/test.md](docs/guides/test.md); what a change
owes before it is committed is [docs/guides/develop.md](docs/guides/develop.md).

## Rules an agent breaks most often

- Read reference views on demand. Edit the sources, then run `make generate`.
- A unit's README carries one `### <name>` entry with `Why:` and `Respond:` per
  alert rule and check; the catalogue is generated from them and fails without.
- A decision record is written `Proposed`; only the founder writes `Accepted`.
- Never deploy from the Mac while a CI deploy runs, and read the checked-out
  commit in a deploy's log before calling a change live.
