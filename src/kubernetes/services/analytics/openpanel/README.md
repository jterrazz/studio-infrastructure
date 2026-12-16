# OpenPanel

Self-hosted product analytics: the dashboard is private at
`openpanel.internal.jterrazz.com`, the ingest is public at
`analytics.jterrazz.com/api/track`. Six workloads, one unit.

```text
browser ─► analytics.jterrazz.com/api/track ─► tunnel ─► Traefik ─► openpanel-api (/track)
tailnet ─► openpanel.internal.jterrazz.com ──────────────► Traefik ─┬─ /api/* ─► openpanel-api
                                                                    └─ /*     ─► openpanel-dashboard
openpanel-api, openpanel-worker ─► openpanel-postgres · openpanel-clickhouse · openpanel-redis
```

| Workload                                   | Role                                                           |
| ------------------------------------------ | -------------------------------------------------------------- |
| `openpanel-api`                                   | the API; runs the Prisma and ClickHouse migrations on boot     |
| `openpanel-worker`                                | the BullMQ queues and crons                                    |
| `openpanel-dashboard`                             | the Next.js UI, rendering server-side through openpanel-api's Service |
| `openpanel-postgres`, `openpanel-clickhouse`, `openpanel-redis` | the datastores, reached by the unit's own workloads alone      |

## Why it is here

The applications' product analytics, self-hosted so the events stay on the machine.
The datastore versions are
[ADR-019](../../../../../docs/decisions/019-openpanel-datastores-run-supported-versions.md).

## Boundaries

- The public host serves `/api/track` alone (the `ingest` entry, `to: [internet]`); the
  dashboard, `/api/export` and `/api/live` stay on the tailnet.
- ClickHouse and Redis hold no credential: the network is their boundary.
- Redis is a rebuildable queue (`backup: none`); PostgreSQL and ClickHouse are exported
  every night.

## Data

| Volume       | Size | Directory                                                       |
| ------------ | ---- | --------------------------------------------------------------- |
| `postgres`   | 3Gi  | `/srv/studio/volumes/services/analytics/openpanel/postgres` (PGDATA in `pgdata/`)    |
| `clickhouse` | 10Gi | `/srv/studio/volumes/services/analytics/openpanel/clickhouse`                        |
| `redis`      | 1Gi  | `/srv/studio/volumes/services/analytics/openpanel/redis`                             |

## Not in code

`/services/analytics/openpanel` (env `prod`) holds `POSTGRES_PASSWORD`, `COOKIE_SECRET`,
`DATABASE_URL` and `DATABASE_URL_DIRECT`
(`postgresql://openpanel:<POSTGRES_PASSWORD>@openpanel-postgres:5432/openpanel`). Each workload
reads only the keys it lists.

A new sending site adds every origin a browser can be on (`https://x.com` and
`https://www.x.com`) to `API_CORS_ORIGINS` in the manifest; a missing one is refused at
the CORS preflight with nothing in openpanel-api's logs.

## Operations

```bash
kubectl logs -n services-analytics deploy/openpanel-api --tail=50
kubectl exec -n services-analytics deploy/openpanel-clickhouse -- \
  clickhouse-client --query "SELECT count() FROM openpanel.events"
```

- **Upgrade OpenPanel**: bump the tag of openpanel-api, openpanel-worker and openpanel-dashboard
  together and watch openpanel-api's log for "Migrations finished". A PostgreSQL major
  is the dump and restore [below](#the-postgresql-major-migration).
- **Add a user**: set `ALLOW_REGISTRATION: "true"` on openpanel-api in the manifest, the only
  reader, deploy, invite, set it back. Always keep a password login: OAuth-only
  with signup disabled locks you out (upstream #363).

## Backup and restore

The node exports both stores every night, `openpanel-postgres` as a
`pg_dumpall` and `openpanel-clickhouse` as a ClickHouse `BACKUP`; the commands
that restore each are in
[the operate guide](../../../../../docs/guides/operate.md#restoring-from-backup).
Redis is a rebuildable queue, exported by nothing.

## The PostgreSQL major migration

For the move from PostgreSQL 17 to 18 and every later major, use
`src/scripts/postgres-major.sh` around the deployment. Stop the writers
`openpanel-api`, `openpanel-worker` and `openpanel-dashboard` together.
[Operate](../../../../../docs/guides/operate.md#a-postgresql-major) covers
the dump, restore, table counts and rollback. The previous upgrade from
14 to 17 took about 15 minutes of dashboard and ingest downtime.

## Alerts

Check the API and dashboard separately. For missing events, compare successful
site GETs with the latest stored event from `www.jterrazz.com`. The detail check
reads only a UTC timestamp from ClickHouse. It can fail on an unreadable query
too. Inspect the failure reason, ingest POST statuses, worker lag and ClickHouse
readiness. Confirm new rows and a fresh cycle. The warning requires 100 successful
GETs in six hours and ten minutes of confirmation. Bots can inflate traffic and
consent can reduce events. A single event can hide partial loss.
