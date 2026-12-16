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
| `postgres`   | 3Gi  | `/var/lib/k8s-data/openpanel/postgres` (PGDATA in `pgdata/`)    |
| `clickhouse` | 10Gi | `/var/lib/k8s-data/openpanel/clickhouse`                        |
| `redis`      | 1Gi  | `/var/lib/k8s-data/openpanel/redis`                             |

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
kubectl logs -n platform-analytics deploy/openpanel-api --tail=50
kubectl exec -n platform-analytics deploy/openpanel-clickhouse -- \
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

How OpenPanel's PostgreSQL went from 14 to 17, kept for the next major: about
15 minutes of dashboard and ingest downtime at this data size. Dump with the
newer major's `pg_dumpall`. The namespace's egress baseline refuses a throwaway
`kubectl run` pod, so run the newer client as an ephemeral container inside the
PostgreSQL pod, under `--profile=baseline`: the default debug profile adds
`SYS_PTRACE`, which Pod Security refuses.

```bash
# 1. Stop the writers, not postgres; keep the deploy workflow quiet meanwhile.
kubectl scale -n platform-analytics --replicas=0 deploy/openpanel-api deploy/openpanel-worker deploy/openpanel-dashboard

# 2. Dump with the newer client; check it ends in \unrestrict and holds every CREATE TABLE.
kubectl debug -q -i pod/<openpanel-postgres-pod> -n platform-analytics --profile=baseline \
  --image=postgres:<new>-alpine --env PGPASSWORD="$POSTGRES_PASSWORD" -- \
  pg_dumpall -h 127.0.0.1 -U openpanel --quote-all-identifiers > openpanel-all-$(date +%F).sql

# 3. Stop postgres and MOVE the old data aside: it is the rollback.
kubectl scale -n platform-analytics --replicas=0 deploy/openpanel-postgres
mv ~/.studio-infrastructure/data/openpanel/postgres/pgdata \
   ~/.studio-infrastructure/data/openpanel/postgres/pgdata-pg<old>-$(date +%F)
mkdir -p ~/.studio-infrastructure/data/openpanel/postgres/pgdata

# 4. Bump openpanel-postgres' image in the manifest and deploy it.
kubectl rollout status -n platform-analytics deploy/openpanel-postgres --timeout=180s

# 5. Restore, then bring the writers back; openpanel-api migrates on boot.
kubectl exec -i -n platform-analytics deploy/openpanel-postgres -- \
  psql -X -U openpanel -d postgres < openpanel-all-YYYY-MM-DD.sql
kubectl scale -n platform-analytics --replicas=1 deploy/openpanel-api deploy/openpanel-worker deploy/openpanel-dashboard
```

Verify that `\dt` lists the tables, the dashboard loads its projects and a test
event reaches ClickHouse. To roll back, scale everything to 0, move the old
directory back to `pgdata`, restore the old image and scale up.

## Alerts

Check the API and dashboard separately. For missing events, compare successful
site GETs with the latest stored event from `www.jterrazz.com`. The detail check
reads only a UTC timestamp from ClickHouse. It can fail on an unreadable query
too. Inspect the failure reason, ingest POST statuses, worker lag and ClickHouse
readiness. Confirm new rows and a fresh cycle. The warning requires 100 successful
GETs in six hours and ten minutes of confirmation. Bots can inflate traffic and
consent can reduce events. A single event can hide partial loss.
