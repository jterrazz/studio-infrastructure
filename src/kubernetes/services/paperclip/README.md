# Paperclip

The control plane for teams of AI agents ([paperclip.ing](https://paperclip.ing),
MIT) in `platform-agents`, private on the tailnet at
`paperclip.internal.jterrazz.com`, in its `authenticated` / `private` mode:
every user signs in.

```text
tailnet ─► paperclip.internal.jterrazz.com ─► Traefik ─► paperclip ─► paperclip-postgres
                                                            └─► ssh ─► agent-mac ─► agent CLIs
```

| Release              | Role                                                              |
| -------------------- | ----------------------------------------------------------------- |
| `paperclip`          | the server, UI and API; migrates on boot; runs the agents for now |
| `paperclip-postgres` | PostgreSQL 17, `isolated`                                         |
| `paperclip-platform` | the two volumes (`service.yaml`)                                  |

The agents run on **agent-mac** (`jterrazz-mac-mini-new`, user `jterrazz.ops`,
`100.101.233.46`) through a Paperclip SSH environment set in the UI: the server
opens ssh across the tailnet, bundles the workspace over, runs the agent's CLI
there, and relays the agent's API calls back through its callback bridge. The
pod's egress opens that one address on port 22 and nothing else private; the
tailnet policy grants `tag:cluster` the same host and port. An agent with no
environment still runs inside the pod, as uid 1000, under its 2560Mi limit.

## Data

| PVC                  | Size | Path under `/var/lib/k8s-data`                          |
| -------------------- | ---- | ------------------------------------------------------- |
| `paperclip-postgres` | 2Gi  | `paperclip/postgres` (PGDATA in `pgdata/`)              |
| `paperclip-home`     | 20Gi | `paperclip/home`, `PAPERCLIP_HOME`                      |

`home/instances/default/` holds `secrets/master.key`, which encrypts every
credential stored in the UI, and `data/backups/`, the server's own database
dump, hourly, kept 7 days. The agents' workspaces sit beside them.

## Secrets

Infisical `/studio-infrastructure/paperclip` (env `prod`), each from
`openssl rand -hex 32`:

| Key                                    | Read by                                                                         |
| -------------------------------------- | ------------------------------------------------------------------------------- |
| `POSTGRES_PASSWORD`                    | paperclip-postgres                                                              |
| `DATABASE_URL`                         | paperclip: `postgres://paperclip:<POSTGRES_PASSWORD>@paperclip-postgres:5432/paperclip` |
| `BETTER_AUTH_SECRET`                   | paperclip, the sessions                                                         |
| `PAPERCLIP_AGENT_JWT_SECRET`           | paperclip, the tokens agents call the API with                                  |
| `PAPERCLIP_TOOL_ACTION_SIGNING_SECRET` | paperclip, the approval-gated tool actions                                      |

LLM keys and subscriptions are set in the UI's Secrets, encrypted with the
master key.

## Operations

```bash
kubectl logs -n platform-agents deploy/paperclip --tail=50
kubectl exec -n platform-agents deploy/paperclip -- curl -fsS http://127.0.0.1:3100/api/health
```

- **First user**: the first browser to open the instance claims it ("Claim this
  instance"); the CLI's `bootstrap-ceo` does not work in the container.
- **Upgrade**: bump the tag; the server migrates on boot, and a deploy stops
  runs in progress (30s of grace).
