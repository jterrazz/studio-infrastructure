# Kaneo

The studio's former task boards, kept as an archive. Since 22 December 2026, missions live in
[Paperclip](../../ai/paperclip/README.md).

It still runs, at [kaneo.internal.jterrazz.com](https://kaneo.internal.jterrazz.com), and its three boards can still be
read. Do not open new work there.

## Why it is here

[Kaneo](https://kaneo.app) gave the founder and the assistants one shared list of what was open, who did it and by
when, in one small image and one database. The work then moved to the tool that also runs
the agents. The boards remain for their history.

## How it works

```text
 Founder      agentgateway
    │              │ /api/mcp
 ┌──┴──────────────┴──┐
 │ kaneo              │
 │ pages and API      │
 └─────────┬──────────┘
      PostgreSQL 18
```

One container migrates the database when it starts, then serves the pages and the API on port 5173. Assistants reach it
through the gateway, with a user session that [the gateway renews](../../ai/agentgateway/README.md#studio-targets). The
2Gi volume `postgres` is exported every night.

## Its limits

- **Assistants go through the gateway.** The MCP endpoint is left off the web address.
- **Nobody can sign up.** Registration and guests are disabled, and the sign-up path is left off the web address.
- **It cannot reach the internet.**
- **An anonymous read must fail.** A 200 on the page proves only that HTML is served. `/api/workspace` must answer 401.
- **A file cannot be attached.** Uploads need a storage service that is not here.

## What can go wrong

- **A migration fails at an upgrade**, and the API stays unready. Restore the dump taken before the upgrade, then the
  former image. Before any upgrade, prove that a night's export restores
  ([Back up and restore](../../../../../docs/guides/back-up-and-restore.md)).
- **A new PostgreSQL major needs a dump and a restore**, never an image swap
  ([Upgrade a datastore](../../../../../docs/guides/upgrade-a-datastore.md)).

## Not in code

Infisical, environment `prod`, `/services/workspace/kaneo`: `POSTGRES_PASSWORD`, read by both workloads, and
`AUTH_SECRET`. Generate each with 32 random bytes. Changing the second ends every session.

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
