# OpenPanel

Self-hosted product analytics for the founder's sites. The dashboard is private at
`https://openpanel.internal.jterrazz.com`; the ingest is public at
`https://analytics.jterrazz.com/api/track`, called by visitors' browsers. Six
workloads, one unit: the only member of the `analytics` capability.

## Why it is here

The sites need to know what is read and what converts, and the events should stay on
the founder's machine rather than at a vendor. Upstream ships a compose file; this
manifest renders the same stack. An event that is not ingested is lost for good, which
makes this the one internal tool whose silent failure costs data.

## How it works

The dashboard and its API share one host. `CUSTOM_COOKIE_DOMAIN` keeps the session
on that host. Without it OpenPanel takes the last two labels of the dashboard
hostname and shares the session with every sibling. `make verify VANTAGE=tailnet`
checks the cookies an anonymous sign-out expires.

```mermaid
flowchart LR
  B["visitor's browser"] -->|"analytics.jterrazz.com/api/track"| T1["tunnel, Traefik"]
  F["founder, tailnet"] -->|"openpanel.internal.jterrazz.com"| T2["Traefik"]

  T1 -->|"/api stripped"| API["openpanel-api"]
  T2 -->|"/api/*"| API
  T2 -->|"everything else"| DASH["openpanel-dashboard"]
  DASH -->|"server-side fetches"| API

  API --> PG[("openpanel-postgres")]
  API --> CH[("openpanel-clickhouse")]
  API --> RD[("openpanel-redis")]
  W["openpanel-worker"] --> PG
  W --> CH
  W --> RD
```

| Workload | Role |
| --- | --- |
| `openpanel-api` | the API and the ingest; runs the Prisma and ClickHouse migrations before it starts |
| `openpanel-worker` | the BullMQ queues and crons that move events from Redis into ClickHouse |
| `openpanel-dashboard` | the Next.js UI, rendering server-side through openpanel-api's Service |
| `openpanel-postgres` | accounts, projects, dashboards (PostgreSQL 18) |
| `openpanel-clickhouse` | the events, the data that cannot be rebuilt (26.3 LTS) |
| `openpanel-redis` | queues and buffers of minutes (7.4) |

An event's path: the browser POSTs to the public host, the API validates and queues it
in Redis, the worker flushes it to ClickHouse. The dashboard reads ClickHouse through
the API.

## Boundaries

- The public host routes the `/api/track` prefix (the `ingest` entry, `to: [internet]`). The
  dashboard, `/api/export` and `/api/live` stay on the tailnet.
- ClickHouse and Redis hold no credential, as upstream ships them: the unit's own
  NetworkPolicy is their boundary, and the prober can reach the ClickHouse HTTP port for its checks.
- The datastores have no public egress. The three application workloads reach the internet on
  443 for enrichment and avatars.
- No application of the estate consumes OpenPanel inside the cluster: no manifest names
  it in `consumes`, and sites send through the public host.

## What was rejected

- **A hosted analytics product.** The events would leave the machine.
- **Upstream's datastore pins.** They age out of support: PostgreSQL 14, ClickHouse
  26.1 with a known injection. Each store runs the newest line a support statement or a
  test on the live data covers
  ([ADR-019](../../../../../docs/decisions/019-openpanel-datastores-run-supported-versions.md)).
- **Redis 8, ClickHouse past 26.4.** Nobody states BullMQ on Redis 8; ClickHouse 26.5
  changes date parsing at ingest and 26.7 rejects the shape of OpenPanel's views.
- **`/healthcheck` as the liveness probe.** It answers for Redis, PostgreSQL and
  ClickHouse at once, so a datastore outage restarted the API and the worker in a loop,
  which repaired nothing and hid the cause. Liveness is the process; readiness is the
  dependencies.
- **A synthetic event to prove ingest.** A check never writes, and fake events would
  pollute the data. Ingest is judged from real traffic instead.
- **Renaming `analytics.jterrazz.com`.** The host is a contract embedded in every site
  and in visitors' cached pages. It names the role, not the tool, and stays.
- **Short workload names.** The workloads were `op-*` until 2026-12-16; they carry the
  unit's name like every other unit's.

## What can go wrong

- **A new site sends nothing.** Every origin a browser can be on (`https://x.com` and
  `https://www.x.com`) must be in `API_CORS_ORIGINS`. A missing one is refused at the
  CORS preflight with nothing in the API's logs.
- **The dashboard prints its environment.** Every server-rendered response of
  openpanel-dashboard logs the whole environment, secrets included (2.3.0). Its probe
  reads a static file for that reason, and the collector drops those lines.
- **A rename is an outage.** Renaming the workloads changed the datastores' DNS names
  and `DATABASE_URL`: 313 responses 503 over 649 seconds on 2026-12-16, then a second
  cut of about 30 seconds when the secret reloaded. No event stored was lost; events
  sent during the window were.
- **A PostgreSQL major is never an image swap.** The data directory of one major does
  not start under the next. Use the procedure below.
- **Locked out.** OAuth-only login with signup disabled locks everyone out (upstream
  issue 363). Always keep a password login.
- **A ClickHouse minor bump** re-runs the boot test on a copy of the data first.

## Data

| Volume | Size | Directory under `/srv/studio/volumes/services/analytics/openpanel/` | Nightly export |
| --- | --- | --- | --- |
| `postgres` | 3Gi | `postgres` (PGDATA in `pgdata/`) | `pg_dumpall` |
| `clickhouse` | 10Gi | `clickhouse` | ClickHouse `BACKUP` |
| `redis` | 1Gi | `redis` | none: a rebuildable queue |

How each comes back is
[Back up and restore](../../../../../docs/guides/back-up-and-restore.md).

## Not in code

`/services/analytics/openpanel` (env `prod`) holds `POSTGRES_PASSWORD`, `COOKIE_SECRET`,
`DATABASE_URL` and `DATABASE_URL_DIRECT`
(`postgresql://openpanel:<POSTGRES_PASSWORD>@openpanel-postgres:5432/openpanel`). Each
workload reads only the keys it lists.

```bash
kubectl logs -n analytics-openpanel deploy/openpanel-api --tail=50
kubectl exec -n analytics-openpanel deploy/openpanel-clickhouse -- \
  clickhouse-client --query "SELECT count() FROM openpanel.events"
```

- **Upgrade OpenPanel**: bump the tag of openpanel-api, openpanel-worker and
  openpanel-dashboard together and watch the API's log for "Migrations finished".
- **Add a user**: set `ALLOW_REGISTRATION: "true"` on openpanel-api in the manifest,
  its only reader, deploy, invite, set it back.
- **Add a sending site**: add its origins to `API_CORS_ORIGINS`.

## The PostgreSQL major migration

A major is a dump and a restore around the deploy, driven by
`tools/data/postgres-major.sh`: stop the three writers (`openpanel-api`,
`openpanel-worker`, `openpanel-dashboard`) together, dump and count, deploy the new
image on an empty directory, load, compare every count, start the writers. The steps
and the rollback are
[Upgrade a datastore](../../../../../docs/guides/upgrade-a-datastore.md). The move from
14 to 17 (2026-09-19) took about 15 minutes of dashboard and ingest downtime; the move
to 18 (2026-12-16) restored 36 of 36 tables with identical counts.

## Alerts

One rule and six checks. Only the rule and the two service checks notify.

### openpanel-events-missing

Why: an event not ingested is lost for good, and a broken ingest returns nothing to
the visitor. The rule fires only when the site saw at least 100 successful page loads in
six hours and no event arrived, so a quiet night does not alert.

Respond: read the `site-events` failure reason, then the ingest's POST statuses and the
worker's lag. Recovery is a new row in ClickHouse and a fresh check cycle.

### ingest-ready

Why: `/healthcheck` answers for the API with its three datastores. When it fails, the
ingest refuses events and each minute of it is data that never comes back.

Respond: read which dependency the answer names, then that datastore's detail check.
Recovery is `ready: true` and events arriving again.

### dashboard-answers

Why: the UI is how the founder reads the data. It is an internal tool, so a warning:
he would notice by using it, the alert spares him the diagnosis.

Respond: check the dashboard's pod events and the API's Service. Avoid raw dashboard logs, which can contain secrets.

### site-events

Why: explains `openpanel-events-missing`. It reads the timestamp of the latest event
from `www.jterrazz.com` in ClickHouse and fails when it is over six hours old, or when
the query itself cannot run.

Respond: read the failure reason: an old timestamp and an unreadable query are two
different faults.

### clickhouse

Why: explains a failing ingest or an empty dashboard: the event store does not answer
its ping.

Respond: read openpanel-clickhouse's logs and the free disk of its volume.

### postgres

Why: explains a failing `ingest-ready`: no available replica of the accounts database.

Respond: describe the openpanel-postgres pod and read its logs.

### redis

Why: explains events accepted but never stored: the queue between the API and the
worker has no available replica.

Respond: describe the openpanel-redis pod; its data is rebuildable.
