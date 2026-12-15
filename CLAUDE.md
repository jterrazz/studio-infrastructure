# Agent brief

One k3s cluster on one machine, deployed by one script. This file routes; the
knowledge is in [docs/README.md](docs/README.md).

## Mental model

`src/scripts/deploy.sh` creates an OrbStack VM on the Mac, Ansible
(`src/ansible/`) configures it, and Helmfile deploys `src/kubernetes/` onto it.
Everything that runs is a **unit**: one folder, one `manifest.yaml`. A
third-party tool is a `Service`, in `src/kubernetes/services/<capability>/<service>/`,
namespace `platform-<capability>`, secrets `/services/<capability>/<service>`;
the founder's code is an `Application`, in its own repository's
`.infrastructure/`, deployed by its own CI as its GitHub OIDC identity. The
capability is the one name. Two charts: `cluster` (namespaces, RBAC, admission,
the Record CRD) and `manifest`, which renders any unit. The helmfile derives
every release from the tree and names no service.

Each unit declares its flows (`connections`, consent from both sides) and its
health (`health.checks`); the chart publishes both in a Record, which the
prober and the portal only list. Dashboards and rules are Grafana's files in
`telemetry/`, a tool's own config in `upstream/`. MCP servers are reached
through `ai/mcp-gateway` alone. `specs/` is the platform contract, a
TypeScript suite on `@jterrazz/test` run against the live cluster.

The restructure of 2026-12 runs on the cluster since 2026-12-15 (cutover
steps 00 to 24). Two steps wait on the founder: 25 (delete `cutover.yaml`,
the aliases and the four retired namespaces) and 26 (move the Infisical
folders, empty `secrets-path-overrides.yaml`). Until then every clause marked
`hazard: temporary` stays; [MIGRATION-NOTES.md](MIGRATION-NOTES.md) holds them.

Two properties explain most of the tree. There is no provisioning state: the
VM's existence is the state. And there is no second target: a `target`,
`manageDns` or `deployment_target` branch is never the answer. Prometheus,
Loki, Tempo, Alloy, n8n, Portainer, LibreChat and ToolHive were removed or
rejected; a list that names one is stale, never a cue to bring it back.

## Layout

| Path              | Holds                                                                   |
| ----------------- | ----------------------------------------------------------------------- |
| `src/ansible/`    | the playbooks and roles: host layer, then the platform layer            |
| `src/kubernetes/` | the helmfile, the two charts, `services/<capability>/<service>/`        |
| `src/scripts/`    | `deploy.sh`, `helmfile.sh`, `render-diff.sh`, `catalog.sh`, `image.sh`, `backup.sh`, `export-drill.sh` |
| `specs/`          | the platform contract (`specs/specs/`), a TypeScript project of its own |
| `docs/`           | the manual and the decisions                                            |

## Where to read

| Question                                                     | Page                                                                   |
| ------------------------------------------------------------ | ---------------------------------------------------------------------- |
| How does the system fit together? How are things named?      | [docs/concepts/architecture.md](docs/concepts/architecture.md)         |
| Who may talk to whom?                                        | [docs/concepts/connections.md](docs/concepts/connections.md)           |
| How is health judged and alerted?                            | [docs/concepts/health.md](docs/concepts/health.md)                     |
| How do agents reach MCP servers?                             | [docs/concepts/mcp.md](docs/concepts/mcp.md)                           |
| What keeps a request out, and what proves it?                | [docs/concepts/security.md](docs/concepts/security.md)                 |
| I am editing a manifest, values file, template or role       | [docs/guides/develop.md](docs/guides/develop.md)                       |
| What does a `manifest.yaml` key mean?                        | [docs/reference/manifest.md](docs/reference/manifest.md)               |
| What does the manifest chart render from it?                 | [src/kubernetes/charts/manifest/README.md](src/kubernetes/charts/manifest/README.md) |
| What proves this change? What does a deploy prove?           | [docs/guides/test.md](docs/guides/test.md)                             |
| How does a change reach the cluster?                         | [docs/guides/release.md](docs/guides/release.md)                       |
| Troubleshooting, repave, backup, restore, rotate             | [docs/guides/operate.md](docs/guides/operate.md)                       |
| Adding a service, an application, a check, an MCP server     | [docs/guides/](docs/README.md#guides)                                  |
| What runs on the cluster? What is one service for?           | [docs/reference/services.md](docs/reference/services.md), then its folder's README |
| Where does a secret live, and who reads it?                  | [docs/reference/secrets.md](docs/reference/secrets.md)                 |
| I am deploying or configuring an application                 | [docs/reference/deploy-contract.md](docs/reference/deploy-contract.md) |
| What does a Record hold, who reads it?                       | [docs/reference/records.md](docs/reference/records.md)                 |
| What does CI run, and what does a merge trigger?             | [docs/reference/ci.md](docs/reference/ci.md)                           |
| I am changing a version, a digest or a shared value          | [docs/reference/hand-synced-pairs.md](docs/reference/hand-synced-pairs.md) |
| I am building a dashboard or an alert rule                   | the `studio-observability` skill, [ADR-027](docs/decisions/027-a-dashboard-answers-one-audience-and-its-identity-is-derived.md) |
| How do I bring a rented target back?                         | [docs/guides/resurrect-hetzner.md](docs/guides/resurrect-hetzner.md)   |
| Why was a choice made?                                       | [docs/decisions/](docs/decisions/)                                     |
| What the restructure changed, and the cutover                | [MIGRATION-NOTES.md](MIGRATION-NOTES.md)                               |

## Gestures

```bash
make check      # everything CI runs on the tree (alias: make lint)
make deploy     # create the VM if absent, then Ansible site.yml
make diff       # what a platform deploy would change, without changing it
make render-diff # what the tree changes against a git ref, without a cluster
make smoke      # the platform contract from this Mac: routes, certificates, boundary, cluster
make test       # smoke, then the node itself (sshd, nft guard, upgrades, k3s)
```

What each one proves is [docs/guides/test.md](docs/guides/test.md); what a change
owes before it is committed is
[docs/guides/develop.md](docs/guides/develop.md#before-you-commit).
