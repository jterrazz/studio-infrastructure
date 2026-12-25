# OpenPanel

What visitors read on the studio's sites, and what makes them stay. It runs here, so their visits are not handed to
an analytics company.

| Address | For |
| --- | --- |
| `https://openpanel.internal.jterrazz.com` | the dashboard, private |
| `https://analytics.jterrazz.com/api/track` | visitors' browsers, which send their events there |

## Why it is here

The sites need numbers, and a hosted product would take the events elsewhere. [OpenPanel](https://openpanel.dev) ships
the whole stack, and this manifest describes it.

**An event that is not received is lost for good.** Few tools here can lose data by failing silently. This one can,
so its checks look for missing events as well as for errors.

## How it works

```text
 a visitor's browser
         │ /api/track
   ┌─────┴─────┐
   │    API    │── PostgreSQL
   └─────┬─────┘   accounts
       Redis
         │ a queue
      worker
         │
    ClickHouse ◄── the dashboard,
     the events    through the API
```

The browser sends an event to the public address. The API checks it and puts it in a queue. The worker moves it to
ClickHouse, where the dashboard reads it. Assistants read the same numbers through
[agentgateway](../../ai/agentgateway/README.md).

| Volume | Holds | Nightly export |
| --- | --- | --- |
| `clickhouse`, 10Gi | the events, which cannot be rebuilt | ClickHouse `BACKUP` |
| `postgres`, 3Gi | accounts, projects and dashboards | `pg_dumpall` |
| `redis`, 1Gi | a few minutes of queue | none: it rebuilds itself |

To bring one back: [Back up and restore](../../../../../docs/guides/back-up-and-restore.md).

## Its limits

- **The public address serves `/api/track` alone.** The dashboard and the rest of the API stay on the private network.
- **The databases are closed.** Only this unit's pods reach them, plus the prober on ClickHouse's HTTP port. They cannot
  reach the internet. The API, the worker and the dashboard can, on port 443, for enrichment and avatars.
- **The worker admits VictoriaMetrics alone.** Its port also serves Bull Board, the queue library's page, which has no
  login and can delete a job.
- **Tools for assistants admit the gateway alone.**
- **The session cookie stays on the dashboard's host** (`CUSTOM_COOKIE_DOMAIN`). Otherwise OpenPanel shares it with every
  host of `jterrazz.com`. `make test VANTAGE=tailnet` checks it.
- **No check sends a fake event.** It would pollute the data. Real traffic is the proof.

## What was rejected

- **The database versions OpenPanel pins.** They go out of support. Each store runs the newest version backed by a
  support statement, or by a test on the live data
  ([ADR-019](../../../../../docs/decisions/019-openpanel-datastores-run-supported-versions.md)).
- **Redis 8, and ClickHouse after 26.4.** Nobody vouches for the queue library on Redis 8. ClickHouse 26.5 changes how
  dates are read, and 26.7 refuses OpenPanel's views.
- **`/healthcheck` to decide a restart.** It fails when any database is down, so the API and the worker restarted in a
  loop, which repaired nothing. It now informs a check only.
- **Renaming `analytics.jterrazz.com`.** The address is in every site and in visitors' cached pages.

## What can go wrong

- **A new site sends nothing.** Each origin, `https://x.com` and `https://www.x.com`, must be in `API_CORS_ORIGINS`. The
  browser refuses a missing one, with nothing in the API's log.
- **Renaming a workload is an outage.** It changes the databases' addresses. On 16 December 2026 it cost 313 refused
  calls in about eleven minutes, then a second cut of 30 seconds. The events sent meanwhile were lost.
- **Everyone can be locked out.** Login through OAuth alone, with registration closed, admits nobody (upstream issue
  363). Always keep a password login.
- **A ClickHouse upgrade can fail on real data**, even a minor one. First run the start test on a copy.
- **The dashboard's raw log is private.** Never print or share it. Its probe reads a static file so as not to feed it.

## Not in code

Infisical, environment `prod`, `/services/analytics/openpanel`:

- `POSTGRES_PASSWORD` and `COOKIE_SECRET`.
- `DATABASE_URL` and `DATABASE_URL_DIRECT`, both
  `postgresql://openpanel:<POSTGRES_PASSWORD>@openpanel-postgres:5432/openpanel`.

### Operations

| To | Do |
| --- | --- |
| Add a site | add its origins to `API_CORS_ORIGINS` |
| Add a user | set `ALLOW_REGISTRATION: "true"` on `openpanel-api`, deploy, invite, then set it back and deploy again |
| Upgrade OpenPanel | change the tag and digest of the API, the worker and the dashboard together. The API's log must say "Migrations finished" |
| Upgrade PostgreSQL to a new major | stop the API, the worker and the dashboard together, then [dump and restore](../../../../../docs/guides/upgrade-a-datastore.md). Never swap the image: the new version refuses the old directory. From 14 to 17 it took about 15 minutes, without dashboard or ingest |

```bash
kubectl logs -n analytics-openpanel deploy/openpanel-api --tail=50
kubectl exec -n analytics-openpanel deploy/openpanel-clickhouse -- \
  clickhouse-client --query "SELECT count() FROM openpanel.events"
```

## Alerts

One rule and seven checks. All are warnings, since only you read this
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

Why: you cannot read the data. Collection may still work. You would notice by using it; the alert saves the diagnosis.

Respond: check the dashboard pod's events, then the API. Do not print the
dashboard's raw log: it is private. Recovered when the dashboard opens.

### site-events

Why: events from `www.jterrazz.com` may no longer be stored. The latest is over six hours old, or ClickHouse cannot answer the question. This explains `openpanel-events-missing`.

Respond: read the failure reason. An old date points to the ingest or to a quiet
site; a failed query points to ClickHouse. Recovered when the latest event is
recent.

### queue-drained

Why: visitors' events pile up and never reach ClickHouse, for any site. Over 500 have waited for ten minutes, while the worker normally empties its queue every ten seconds. Nothing is lost yet.

Respond: read the failure reason first. `threshold` means a real queue: check
`clickhouse`, then the worker's log for a failed flush, then restart the worker.
`absent` means that nobody measures it: check the worker's pod and its scrape.
Recovered when the count falls back to a few events.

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
