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

| Question                                                  | Page                                                             |
| --------------------------------------------------------- | ---------------------------------------------------------------- |
| What is this, and why is it built this way?               | [docs/concepts/principles.md](docs/concepts/principles.md), [docs/concepts/architecture.md](docs/concepts/architecture.md) |
| What is a unit? What does the chart derive?               | [docs/concepts/units.md](docs/concepts/units.md)                 |
| How is something named? Which exceptions are kept?        | [docs/concepts/names.md](docs/concepts/names.md)                 |
| Where does a new shared file or constant go?              | [docs/concepts/sharing.md](docs/concepts/sharing.md)             |
| May this repository name an application here?             | [docs/concepts/boundary.md](docs/concepts/boundary.md)           |
| Who may talk to whom?                                     | [docs/concepts/connections.md](docs/concepts/connections.md)     |
| What keeps a request out, and what proves it?             | [docs/concepts/security.md](docs/concepts/security.md)           |
| Where is the data, and what is backed up?                 | [docs/concepts/data.md](docs/concepts/data.md)                   |
| How is health judged? Who gets which alert, and why?      | [docs/concepts/health.md](docs/concepts/health.md), [docs/concepts/alerting.md](docs/concepts/alerting.md) |
| How do applications reach models and agents reach tools?  | [docs/concepts/gateways.md](docs/concepts/gateways.md)           |
| I am editing a manifest, values file, template or role    | [docs/guides/develop.md](docs/guides/develop.md)                 |
| What does a `manifest.yaml` key mean?                     | [docs/reference/manifest.md](docs/reference/manifest.md)         |
| What does the manifest chart render from it?              | [src/kubernetes/charts/manifest/README.md](src/kubernetes/charts/manifest/README.md) |
| What proves this change? What does a deploy prove?        | [docs/guides/test.md](docs/guides/test.md)                       |
| How does a change reach the cluster?                      | [docs/concepts/delivery.md](docs/concepts/delivery.md), [docs/guides/release.md](docs/guides/release.md) |
| Something is broken                                       | [docs/guides/respond-to-an-alert.md](docs/guides/respond-to-an-alert.md), [docs/guides/operate.md](docs/guides/operate.md) |
| Backup, restore, upgrade a database, rotate, repave       | the guides of [docs/README.md](docs/README.md#guides)            |
| What runs on the cluster? What is one service for?        | [docs/reference/services.md](docs/reference/services.md), then its folder's README |
| Where does a secret live, and who reads it?               | [docs/reference/secrets.md](docs/reference/secrets.md)           |
| What is configured in a console, under which name, and why? | [docs/concepts/outside.md](docs/concepts/outside.md)           |
| I am deploying or configuring an application              | [docs/reference/deploy-contract.md](docs/reference/deploy-contract.md) |
| I am building a dashboard or an alert rule                | the `studio-grafana` skill, [docs/guides/add-an-alert.md](docs/guides/add-an-alert.md) |
| Why was a choice made?                                    | [docs/decisions/](docs/decisions/)                               |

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
