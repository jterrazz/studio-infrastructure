# Paperclip

The control plane for teams of AI agents ([paperclip.ing](https://paperclip.ing),
MIT) in `platform-agents`, private on the tailnet at
`paperclip.internal.jterrazz.com`, in its `authenticated` / `private` mode:
every user signs in.

```text
tailnet ─► paperclip.internal.jterrazz.com ─► Traefik ─► paperclip ─► paperclip-postgres
                                                            └─► agent CLIs ─► LLM providers, git hosts
```

| Release              | Role                                                              |
| -------------------- | ----------------------------------------------------------------- |
| `paperclip`          | the server, UI and API; migrates on boot; runs the agents for now |
| `paperclip-postgres` | PostgreSQL 17, `isolated`                                         |
| `paperclip-platform` | the two volumes (`service.yaml`)                                  |

The agents' CLIs (Claude Code, Codex, Gemini, opencode) run inside the
`paperclip` pod, as uid 1000, under its 2560Mi limit, with the chart's egress:
the internet, never a private address. An SSH environment, set in the UI, moves
them to another machine and leaves the pod the server alone.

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
