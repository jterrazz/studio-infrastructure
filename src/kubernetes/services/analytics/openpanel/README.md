# OpenPanel

Product analytics for the founder's sites: what is read, and what converts. It
runs here, so visitors' events stay on the founder's machine.

- **The dashboard** is private, at `https://openpanel.internal.jterrazz.com`.
- **The ingest** (the address that receives events) is public, at
  `https://analytics.jterrazz.com/api/track`. Visitors' browsers call it.

## Why it is here

The sites need numbers, and a hosted product would take the events elsewhere.
Upstream ships a compose file, and this manifest describes the same stack.

**An event that is not received is lost for good.** That makes this the one
internal tool whose silent failure destroys data.

## How it works

```mermaid
flowchart LR
  B["Visitor's browser"] -->|"analytics /api/track"| API["openpanel-api"]
  F["Founder, tailnet"] --> DASH["openpanel-dashboard"]
  F -->|"/api"| API
  DASH --> API
  G["agentgateway"] -->|"/mcp"| API
  API --> RD[("redis<br/>queue")]
  RD --> W["openpanel-worker"]
  W --> CH[("clickhouse<br/>events")]
  API --> CH
  API --> PG[("postgres<br/>accounts")]
  W --> PG
```

An event travels in three steps:

1. The browser sends it to the public address.
2. The API validates it and puts it in a queue, in Redis.
3. The worker moves it to ClickHouse, where the dashboard reads it through the
   API.

| Workload | Role |
| --- | --- |
| `openpanel-api` | the API, the ingest and the MCP server. It migrates PostgreSQL and ClickHouse before it starts |
| `openpanel-worker` | the queues and scheduled jobs that move events into ClickHouse |
| `openpanel-dashboard` | the web interface |
| `openpanel-postgres` | accounts, projects and dashboards (PostgreSQL 18) |
| `openpanel-clickhouse` | the events, which cannot be rebuilt (26.3 LTS) |
| `openpanel-redis` | queues and buffers that hold a few minutes (7.4) |

## Boundaries

- **The public address serves `/api/track` alone.** The dashboard, `/api/export`
  and `/api/live` stay on the tailnet.
- **MCP admits [agentgateway](../../ai/agentgateway/README.md) alone.** Agents
  read the analytics through it.
- **ClickHouse and Redis have no password**, as upstream ships them. The network
  policy protects them: only this unit's pods reach them, plus the prober on
  ClickHouse's HTTP port.
- **The datastores cannot reach the internet.** The API, the worker and the
  dashboard can, on port 443, for enrichment and avatars.
- **The session cookie stays on the dashboard's host**
  (`CUSTOM_COOKIE_DOMAIN`). Without it, OpenPanel shares the session with every
  host of `jterrazz.com`. `make test VANTAGE=tailnet` checks it.
- **No application consumes it inside the cluster.** Sites send their events
  through the public address.

## What was rejected

- **A hosted analytics product.** The events would leave the machine.
- **The datastore versions upstream pins.** They go out of support: PostgreSQL
  14, and a ClickHouse 26.1 with a known injection. Each store runs the newest
  version backed by a support statement or a test on the live data
  ([ADR-019](../../../../../docs/decisions/019-openpanel-datastores-run-supported-versions.md)).
- **Redis 8 and ClickHouse after 26.4.** Nobody vouches for the queue library on
  Redis 8. ClickHouse 26.5 changes how dates are read, and 26.7 refuses
  OpenPanel's views.
- **`/healthcheck` to decide a restart.** It fails when any datastore is down, so
  the API and the worker restarted in a loop, which repaired nothing. It now
  informs a check only.
- **A fake event to prove the ingest.** A check never writes, and fake events
  would pollute the data. Real traffic is the proof.
- **Renaming `analytics.jterrazz.com`.** The address is embedded in every site
  and in visitors' cached pages. It names the role, not the tool.

## What can go wrong

- **A new site sends nothing.** Each origin a browser can be on, `https://x.com`
  and `https://www.x.com`, must be in `API_CORS_ORIGINS`. A missing one is
  refused by the browser's preflight request, with nothing in the API's log.
- **The dashboard prints its secrets.** In 2.3.0, each page rendered by the
  server logs its whole environment. The probe reads a static file for that
  reason, and the collector drops those lines.
- **Renaming a workload is an outage.** It changes the datastores' addresses. On
  2026-12-16 it cost 313 refused calls in about eleven minutes, then a second cut
  of 30 seconds. Events sent meanwhile were lost.
- **Everyone can be locked out.** Login through OAuth alone, with registration
  closed, admits nobody (upstream issue 363). Always keep a password login.
- **A ClickHouse upgrade can fail on real data.** Even for a minor version,
  first run the start test on a copy of the data.

## Data

| Volume | Size | Nightly export |
| --- | --- | --- |
| `postgres` | 3Gi | `pg_dumpall` |
| `clickhouse` | 10Gi | ClickHouse `BACKUP` |
| `redis` | 1Gi | none: a queue that rebuilds itself |

Each is a folder of that name under
`/srv/studio/volumes/services/analytics/openpanel/`. To bring one back:
[Back up and restore](../../../../../docs/guides/back-up-and-restore.md).

## Not in code

Infisical, environment `prod`, `/services/analytics/openpanel`:

- `POSTGRES_PASSWORD` and `COOKIE_SECRET`.
- `DATABASE_URL` and `DATABASE_URL_DIRECT`, both
  `postgresql://openpanel:<POSTGRES_PASSWORD>@openpanel-postgres:5432/openpanel`.

### Operations

```bash
kubectl logs -n analytics-openpanel deploy/openpanel-api --tail=50
kubectl exec -n analytics-openpanel deploy/openpanel-clickhouse -- \
  clickhouse-client --query "SELECT count() FROM openpanel.events"
```

- **Upgrade OpenPanel.** Change the tag and digest of the API, the worker and the
  dashboard together. The API's log must say "Migrations finished".
- **Add a site.** Add its origins to `API_CORS_ORIGINS`.
- **Add a user.** Set `ALLOW_REGISTRATION: "true"` on `openpanel-api`, deploy,
  invite, then set it back and deploy again.

### The PostgreSQL major migration

A new major needs a dump and a restore, never an image swap: the new version
refuses the old data directory. Stop the three writers together
(`openpanel-api`, `openpanel-worker`, `openpanel-dashboard`) and follow
[Upgrade a datastore](../../../../../docs/guides/upgrade-a-datastore.md). Expect
an interruption of the dashboard and the ingest: about 15 minutes for the move
from 14 to 17, on 2026-09-19.

## Alerts

One rule and six checks. All are warnings, since only the founder reads this
data.

### openpanel-events-missing

Why: visitors' events are being lost for good, and no visitor sees an error. The site served at least 100 pages in six hours and no event arrived, so a quiet night does not trigger it.

Respond: read why `site-events` fails, then the status of the ingest's POST
calls, then the worker's delay. Recovered when a new event is in ClickHouse and
`site-events` passes.

### ingest-ready

Why: the API or one of its three datastores is down. The ingest may refuse events, and those never come back.

Respond: read which dependency `/healthcheck` names, then go to that datastore's
check. Recovered when it answers `ready: true` and new events arrive.

### dashboard-answers

Why: the founder cannot read the data. Collection may still work. The founder would notice by using it; the alert saves the diagnosis.

Respond: check the dashboard pod's events, then the API. Do not print the
dashboard's raw log: it can contain secrets. Recovered when the dashboard opens.

### site-events

Why: events from `www.jterrazz.com` may no longer be stored. The latest is over six hours old, or ClickHouse cannot answer the question. This explains `openpanel-events-missing`.

Respond: read the failure reason. An old date points to the ingest or to a quiet
site; a failed query points to ClickHouse. Recovered when the latest event is
recent.

### clickhouse

Why: events cannot be stored and the dashboard is empty, because the event store does not answer. This explains a failing ingest.

Respond: read the log of `openpanel-clickhouse` and the free space of its volume.
Recovered when `/ping` answers and the count of events grows.

### postgres

Why: nobody can sign in and the ingest is not ready, because the accounts database has no available replica. This explains a failing `ingest-ready`.

Respond: describe the `openpanel-postgres` pod, then read its log. Recovered when
the replica is available and `ingest-ready` passes.

### redis

Why: events cannot reach storage, because the queue between the API and the worker has no available replica.

Respond: describe the `openpanel-redis` pod. Its data can be rebuilt. Recovered
when the replica is available and new events reach ClickHouse.
