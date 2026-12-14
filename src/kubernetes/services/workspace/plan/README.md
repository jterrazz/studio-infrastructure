# It's a Plan

The project tracker ([itsaplan.dev](https://itsaplan.dev), AGPL-3.0, the
Community edition) in `platform-workspace`, private on the tailnet: the UI at
`plan.internal.jterrazz.com`, the API and its MCP endpoint at
`plan-api.internal.jterrazz.com`. Upstream ships a compose file and a chart;
this is the compose stack rendered as app-chart releases, like
[OpenPanel](../../analytics/openpanel/README.md).

```text
tailnet ─► plan.internal.jterrazz.com ─────► Traefik ─► plan-web ─┐ /media
tailnet ─► plan-api.internal.jterrazz.com ─► Traefik ─► plan-api ◄┘
plan-api, plan-worker ─► plan-postgres · plan-objects
```

| Release         | Role                                                                    |
| --------------- | ----------------------------------------------------------------------- |
| `plan-api`      | the API and `/mcp`; its startup task creates the bucket and migrates    |
| `plan-worker`   | webhook and notification delivery, imports, the agent schedules         |
| `plan-web`      | the Next.js UI                                                          |
| `plan-postgres` | PostgreSQL 17, `isolated`                                               |
| `plan-objects`  | RustFS, the S3 store for attachments, `isolated`                        |
| `plan-platform` | the three volumes and the object store's credential files (`service.yaml`) |

Upstream's Telegram `bot` is not deployed. The API has its own host because
better-auth reads a path in `API_URL` as its base path; the two sibling hosts
put the session cookie on `.internal.jterrazz.com`.

## Data

| PVC             | Size | Path under `/var/lib/k8s-data`                    |
| --------------- | ---- | ------------------------------------------------- |
| `plan-postgres` | 2Gi  | `plan/postgres` (PGDATA in `pgdata/`)             |
| `plan-objects`  | 5Gi  | `plan/objects`                                    |
| `plan-backups`  | 1Gi  | `plan/backups`, the dump taken before a migration |

## Secrets

Infisical `/studio-infrastructure/plan` (env `prod`), each generated with
`openssl rand -base64 32` unless noted:

| Key                    | Read by                                                                 |
| ---------------------- | ----------------------------------------------------------------------- |
| `POSTGRES_PASSWORD`    | plan-postgres                                                           |
| `DATABASE_URL`         | plan-api, plan-worker: `postgres://itsaplan:<POSTGRES_PASSWORD>@plan-postgres:5432/itsaplan` |
| `BETTER_AUTH_SECRET`   | plan-api                                                                |
| `APP_ENCRYPTION_KEY`   | plan-api, plan-worker; encrypts the provider keys stored in the database, never rotated |
| `S3_ACCESS_KEY_ID`     | plan-api, plan-worker, and plan-objects as a file; any name over 3 characters |
| `S3_SECRET_ACCESS_KEY` | the same three                                                          |

Mail, LLM provider keys, SSO and integrations are set in the UI, stored
encrypted in the database. The first account to sign up becomes the instance
admin; god mode is under its profile.

## Operations

```bash
kubectl logs -n platform-workspace deploy/plan-api -c migrate
kubectl logs -n platform-workspace deploy/plan-api --tail=50
claude mcp add --transport http plan https://plan-api.internal.jterrazz.com/mcp
```

- **Upgrade**: bump `itsaplan-api`, `itsaplan-worker` and `itsaplan-web`
  together, and RustFS to the tag upstream's `docker-compose.yml` pins for that
  release. plan-api's `migrate` container dumps the database to `plan/backups`,
  then migrates; a failure holds the pod in `Init` (ADR-030).
- **A PostgreSQL major** is a dump and restore, as for OpenPanel.
