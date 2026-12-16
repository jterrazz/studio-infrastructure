# It's a Plan

The project tracker the founder and his agents plan in
([itsaplan.dev](https://itsaplan.dev), AGPL-3.0, the Community edition). Private on the
tailnet: the UI at `https://plan.internal.jterrazz.com`, the API and its MCP endpoint
at `https://plan-api.internal.jterrazz.com`. Five workloads, one unit of the
`workspace` capability.

## Why it is here

Work on the estate is tracked as issues an agent can read and write as easily as a
person. Self-hosted so the plans, the attachments and the provider keys stored in it
stay on the machine. Upstream ships a compose file and a chart; the compose stack is
what this manifest renders, as for
[OpenPanel](../../analytics/openpanel/README.md). Upstream's Telegram bot is not
deployed.

## How it works

```mermaid
flowchart LR
  F["founder and agents, tailnet"] -->|"plan.internal"| WEB["plan-web"]
  F -->|"plan-api.internal"| API["plan-api"]
  WEB -->|"/media, through the Service"| API

  API --> PG[("plan-postgres")]
  API --> OBJ[("plan-objects<br/>RustFS, S3")]
  WK["plan-worker"] --> PG
  WK --> OBJ
  API -. "/mcp, for agentgateway" .-> GW["agentgateway<br/>(inactive until its key exists)"]
```

| Workload | Role |
| --- | --- |
| `plan-api` | the API and `/mcp`; its startup task creates the bucket, dumps the database, then migrates |
| `plan-worker` | webhook and notification delivery, imports, the agent schedules; listens on no port |
| `plan-web` | the Next.js UI |
| `plan-postgres` | PostgreSQL 18, reached by the unit's own workloads alone |
| `plan-objects` | RustFS, the S3 store for attachments, the same |

## Boundaries

- Its datastores take no traffic from outside the unit. plan-api streams every
  attachment byte through itself, so nothing else reaches the object store.
- It reaches the internet for model providers, webhooks and imports; the datastores
  dial nothing.
- Its checks are warnings: only the founder and his agents use it, and they notice by
  using it.

## What was rejected

- **One host with the API under `/api`.** better-auth mounts at `/api/auth/*` and reads
  any path in `API_URL` as its base path, so the API cannot sit under a prefix of the
  web host. Two sibling hosts, `plan` and `plan-api`, is the one shape that works: the
  documented exception to "one product, one host", named `<product>-<component>`.
- **Upstream's Helm chart.** The manifest chart renders the same stack with the
  estate's flows, secrets and health, like every other unit.
- **The image's own start command.** It migrates then serves through a shell. The
  startup task does the first half and the command the second
  ([ADR-030](../../../../../docs/decisions/030-an-image-runs-the-app-and-the-chart-runs-its-startup-task.md)).
- **Exposing `/mcp` to the tailnet for good.** An MCP server is reached through the
  gateway alone ([Gateways](../../../../../docs/concepts/gateways.md#the-mcp-door)).

## What can go wrong

- **The session cookie covers the whole private zone.** The two hosts are siblings, so
  the cookie is set on `.internal.jterrazz.com`. It is what upstream derives, written in
  the manifest so it is never a surprise.
- **A new `APP_ENCRYPTION_KEY` makes stored provider keys unreadable.** It is never
  rotated.
- **A failed migration holds the pod in `Init`.** Read
  `kubectl logs -n services-workspace deploy/plan-api -c migrate`; the dump taken just
  before is in the `backups` volume.
- **The MCP endpoint is in between.** It answers 401 without a key, so it has no check
  of its own, and it is still on the API's tailnet route. It moves behind the gateway
  when the founder creates its key (the gateway's `upstream/inactive.yaml`, `TODO.md`);
  activated before the prober can list through the gateway, a refused key would drop
  it from the group silently.
- **A PostgreSQL major** is a dump and restore, never an image swap:
  [Upgrade a datastore](../../../../../docs/guides/upgrade-a-datastore.md). The move to
  18 on 2026-12-16 restored 125 of 125 tables with identical counts.
- **RustFS follows upstream.** Its tag is the one upstream pins beside each Plan
  release; bumping it alone is untested.

## Data

| Volume | Size | Directory under `/srv/studio/volumes/services/workspace/plan/` | Nightly export |
| --- | --- | --- | --- |
| `postgres` | 2Gi | `postgres` (PGDATA in `pgdata/`) | `pg_dumpall` |
| `objects` | 5Gi | `objects` | files |
| `backups` | 1Gi | `backups`, the dump taken before each migration, kept 30 days | none: dumps of a database already exported |

## Not in code

Secrets, in `/services/workspace/plan` (env `prod`), each generated with
`openssl rand -base64 32` unless noted:

| Key | Read by |
| --- | --- |
| `POSTGRES_PASSWORD` | plan-postgres |
| `DATABASE_URL` | plan-api, plan-worker: `postgres://itsaplan:<POSTGRES_PASSWORD>@plan-postgres:5432/itsaplan` |
| `BETTER_AUTH_SECRET` | plan-api |
| `APP_ENCRYPTION_KEY` | plan-api, plan-worker; encrypts the provider keys stored in the database |
| `S3_ACCESS_KEY_ID` | plan-api, plan-worker, and plan-objects as a file; any name over 3 characters |
| `S3_SECRET_ACCESS_KEY` | the same three |

- Mail, model provider keys, SSO and integrations are set in the UI and stored
  encrypted in the database. The first account to sign up becomes the instance admin.
- **Upgrade**: bump `itsaplan-api`, `itsaplan-worker` and `itsaplan-web` together, and
  RustFS to the tag upstream's `docker-compose.yml` pins for that release.
- Upstream's anonymous usage telemetry is off (`TELEMETRY_DISABLED`).

## Alerts

This unit owns no rule file. Two service checks, three detail checks.

### web-answers

Why: `/login` renders without a session and without the API, so it isolates the UI. The
tracker is internal, hence a warning: the alert spares the diagnosis, not the discovery.

Respond: read plan-web's logs. Recovery is the login page rendering.

### api-answers

Why: every action in the UI and every agent call goes through the API. It answers
`status: ok` only once its startup task has migrated.

Respond: check whether the pod is held in `Init` by the migration, then the database.
Recovery is `status: ok` and a successful login.

### objects-ready

Why: explains failing uploads and missing attachments: RustFS reports its storage, IAM
and locks on `/health/ready`.

Respond: read plan-objects' logs and the free disk of its volume.

### postgres

Why: explains a failing `api-answers`: no available replica of the database.

Respond: describe the plan-postgres pod and read its logs.

### worker-running

Why: explains notifications, webhooks, imports and agent schedules that silently stop
while the UI works: the worker has no port, so nothing else sees it.

Respond: read plan-worker's logs and confirm an available replica.
