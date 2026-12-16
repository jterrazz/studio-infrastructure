# It's a Plan

The project tracker ([itsaplan.dev](https://itsaplan.dev), AGPL-3.0, the Community
edition), private on the tailnet: the UI at `plan.internal.jterrazz.com`, the API and its
MCP endpoint at `plan-api.internal.jterrazz.com`. Five workloads, one unit.

```text
tailnet ─► plan.internal.jterrazz.com ─────► Traefik ─► plan-web ─┐ /media
tailnet ─► plan-api.internal.jterrazz.com ─► Traefik ─► plan-api ◄┘
plan-api, plan-worker ─► plan-postgres · plan-objects
```

| Workload        | Role                                                                    |
| --------------- | ----------------------------------------------------------------------- |
| `plan-api`      | the API and `/mcp`; its `migrate` creates the bucket and migrates     |
| `plan-worker`   | webhook and notification delivery, imports, the agent schedules         |
| `plan-web`      | the Next.js UI                                                          |
| `plan-postgres` | PostgreSQL 18, reached by the unit's own workloads alone             |
| `plan-objects`  | RustFS, the S3 store for attachments, the same                          |

## Why it is here

The studio's tracker, self-hosted so its data stays on the machine. Upstream ships a
compose file and a chart; the compose stack is what this manifest renders, as for
[OpenPanel](../../analytics/openpanel/README.md). Upstream's Telegram `bot` is not deployed.

## Boundaries

- The API has its own host because better-auth reads a path in `API_URL` as its base path;
  the two sibling hosts put the session cookie on `.internal.jterrazz.com`.
- Its datastores take no traffic from outside the unit: the workloads of one unit reach
  each other, nothing else does.
- Its `/mcp` is still reached on the API's tailnet host, not through the gateway; it moves
  behind `agentgateway` with the others ([MCP](../../../../../docs/concepts/mcp.md)).

## Data

| Volume    | Size | Directory                                                  |
| --------- | ---- | ---------------------------------------------------------- |
| `postgres` | 2Gi  | `/srv/studio/volumes/services/workspace/plan/postgres` (PGDATA in `pgdata/`)   |
| `objects`  | 5Gi  | `/srv/studio/volumes/services/workspace/plan/objects`                          |
| `backups`  | 1Gi  | `/srv/studio/volumes/services/workspace/plan/backups`, the dump taken before a migration; `backup: none` |

## Not in code

Secrets, in `/services/workspace/plan` (env `prod`), each generated with
`openssl rand -base64 32` unless noted:

| Key                    | Read by                                                                 |
| ---------------------- | ----------------------------------------------------------------------- |
| `POSTGRES_PASSWORD`    | plan-postgres                                                           |
| `DATABASE_URL`         | plan-api, plan-worker: `postgres://itsaplan:<POSTGRES_PASSWORD>@plan-postgres:5432/itsaplan` |
| `BETTER_AUTH_SECRET`   | plan-api                                                                |
| `APP_ENCRYPTION_KEY`   | plan-api, plan-worker; encrypts the provider keys stored in the database, never rotated |
| `S3_ACCESS_KEY_ID`     | plan-api, plan-worker, and plan-objects as a file; any name over 3 characters |
| `S3_SECRET_ACCESS_KEY` | the same three                                                          |

Mail, LLM provider keys, SSO and integrations are set in the UI, stored encrypted in the
database. The first account to sign up becomes the instance admin.

- **Upgrade**: bump `itsaplan-api`, `itsaplan-worker` and `itsaplan-web` together, and
  RustFS to the tag upstream's `docker-compose.yml` pins for that release. plan-api's
  `migrate` dumps the database to `backups`, then migrates; a failure holds the pod in
  `Init` ([ADR-030](../../../../../docs/decisions/030-an-image-runs-the-app-and-the-chart-runs-its-startup-task.md)).
- **A PostgreSQL major** is a dump and restore, as for OpenPanel.
- Logs of the migration: `kubectl logs -n services-workspace deploy/plan-api -c migrate`.

## Alerts

Check the web and API results separately. Inspect object storage, PostgreSQL and
the worker deployment to locate the failure. Confirm both endpoints recover and
the worker has ready replicas.
