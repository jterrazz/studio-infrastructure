# Kaneo

The founder's boards and tasks, at
[kaneo.internal.jterrazz.com](https://kaneo.internal.jterrazz.com). AI agents
read and update them through the MCP gateway.

## Why it is here

The founder and the agents need one shared list of what is open, who does it
and by when. [Kaneo](https://kaneo.app) offers it as one small image and one
PostgreSQL database, with an MCP server of its own. This repository's own open
work is there too, never in its files.

## How it works

On start, one container migrates the database, then serves the board and its
API with nginx on port 5173. One private route covers both.

```mermaid
flowchart LR
  F(["Founder"]) -- "private route" --> K["kaneo<br/>nginx and API"]
  A(["AI agents"]) --> G["agentgateway"]
  G -- "/api/mcp" --> K
  K --> P[("PostgreSQL 18")]
```

## Boundaries

- **MCP is off the route.** Only the gateway reaches it, with a user session
  that [the gateway's unit](../../ai/agentgateway/README.md#studio-targets)
  renews.
- **Registration is off the route too.** The first account becomes
  administrator even when registration is disabled, so it was created from
  inside the pod. Later registrations and guests are disabled.
- **It cannot reach the internet.**
- **An anonymous read must fail.** A 200 on the board proves only that the HTML
  is served; `/api/workspace` must answer 401.

## What can go wrong

- **A migration fails at an upgrade.** The API stays unready. Restore the dump
  taken before the upgrade, then the former image. Before any upgrade, prove that
  a night's export restores
  ([Back up and restore](../../../../../docs/guides/back-up-and-restore.md)).
- **Attaching a file does not work.** Uploads need an S3 endpoint the browser can
  reach, and there is none. Use text and links.

## Not in code

Infisical, environment `prod`, `/services/workspace/kaneo`:

- `POSTGRES_PASSWORD`, read by both workloads, and `AUTH_SECRET`. Generate each
  with 32 random bytes. Changing the second ends every session.
- `KANEO_FOUNDER_EMAIL` and `KANEO_FOUNDER_PASSWORD`, the founder's login. No
  workload reads them.

## Alerts

Only the founder and the agents use it, so every alert is a warning.

### web-answers

Why: the founder cannot open the boards. The page itself is not served, even if the API still answers.

Respond: read how nginx started in the pod's log, then check that `/` returns
HTML. Recovered when the board opens.

### api-answers

Why: the founder and the agents cannot read or change tasks, while a board already open in a browser can still look normal.

Respond: read the database migration in the pod's log, then `/api/health`.
Recovered when it answers `status: ok` and a project opens after a sign-in.

### postgres

Why: no task can be read or saved, because the database has no available replica. This explains a failing `api-answers`.

Respond: check the volume's claim, the data directory and the database's log.
Follow the restore guide only if the data is damaged. Recovered when the replica
is available and a task can be saved.
