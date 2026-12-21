# Kaneo

The founder's boards and tasks, at
[kaneo.internal.jterrazz.com](https://kaneo.internal.jterrazz.com). AI agents
read and update them through the MCP gateway.

## Why it is here

The founder and the agents need one shared list of what is open, who does it
and by when. Kaneo ([upstream](https://kaneo.app)) offers it as one small image
and one PostgreSQL database, with an MCP server of its own. This repository's
own open work is there too, never in its files.

## How it works

One container starts the API, migrates the database, then serves the board and
the API with nginx on port 5173. One private route covers both.

```mermaid
flowchart LR
  F(["Founder"]) -- "private route" --> K["kaneo<br/>nginx and API"]
  A(["AI agents"]) --> G["agentgateway"]
  G -- "/api/mcp" --> K
  K --> P[("PostgreSQL 18")]
```

## Boundaries

- **MCP is off the route.** Only the gateway reaches it, with a device session
  that it renews by itself.
- **Registration is off the route too.** The first account becomes
  administrator even when registration is disabled, so it was created from
  inside the pod. Later registrations and guests are disabled.
- **It has no way out to the internet.**
- **An anonymous read must fail.** A 200 on the board proves only that the HTML
  is served; `/api/workspace` must answer 401.

## What can go wrong

- **A migration fails at an upgrade.** The API stays unready. Restore the dump
  taken before the upgrade, then the former image. Prove a night restores
  before any upgrade ([Back up and restore](../../../../../docs/guides/back-up-and-restore.md)).
- **Attaching a file does not work.** Uploads need an S3 endpoint the browser can
  reach, and there is none. Use text and links.

## Not in code

Infisical, `prod`, `/services/workspace/kaneo`:

- `POSTGRES_PASSWORD`, read by both workloads, and `AUTH_SECRET`. Generate each
  with 32 random bytes. Changing the second ends every session.
- `KANEO_FOUNDER_EMAIL` and `KANEO_FOUNDER_PASSWORD`, the founder's login. No
  workload reads them.

## Alerts

### web-answers

Why: the board needs the HTML shell even when the API answers.

Respond: check the nginx startup and the response type on the root path.

### api-answers

Why: a cached board can still display while task reads fail.

Respond: check startup migrations and the API health response. Sign in
and open a project after recovery.

### postgres

Why: an unavailable database replica prevents the board from saving edits.

Respond: check the claim, data directory and database readiness before
following the restore guide.
