# OpenKnowledge

The estate's knowledge base: a live clone of the repository `jterrazz/studio-knowledge`
with a browser editor at `https://openknowledge.internal.jterrazz.com` and an MCP
server the agents reach through the MCP gateway. Two workloads: the server, whose image
is built here, and a front door that holds the editor's password.

## Why it is here

The founder's and the agents' shared memory, as Markdown in git. People edit it in the
browser, agents through MCP, and both land in the same repository, synced both ways:
GitHub holds the truth, the volume holds a working clone. Upstream
(`@inkeep/openknowledge@1.0.1`) ships an npm package and no image, so `image/Dockerfile`
builds one ([Release](../../../../../docs/guides/release.md#4-ship-an-image-built-here)).

The founder decided on 2026-12-15 to keep it: it is the only server behind the
gateway's `studio` group today, and `studio-knowledge` depends on it.

## How it works

```mermaid
flowchart LR
  F["founder, tailnet"] -->|"openknowledge.internal<br/>every path but /mcp"| FD
  A["agents"] --> GW["agentgateway<br/>holds client identities"]
  GW -->|"/mcp"| FD

  FD["openknowledge (front door)<br/>basic auth on the editor"] -->|"/mcp to /brain-mcp"| S["openknowledge-server"]
  S <-->|"pull and push"| GH["github.com<br/>jterrazz/studio-knowledge"]
  S --- V[("data volume: the clone")]
```

- **The server** runs one local brain. [Version 1](https://openknowledge.com/docs/reference/local-host-upgrade)
  removed remote binding and Git sync. The CLI listens on loopback. Our
  `upstream/server.mjs` forwards HTTP and WebSocket traffic, checks the browser
  origin, returns the editor's secure collaboration URL and maps the gateway's
  `/mcp` to `/brain-mcp`. The CLI runs without the GitHub token.
- **The volume** holds the same clone. On first start, `startup.sh` preserves
  the old `.ok` and `.okignore` under `.git/v0-*`. The old shadow history stays
  in `.git/ok`. The [migration guide](https://openknowledge.com/docs/migrate/v0-to-v1)
  describes the new timeline and why old comments stay in the backup.
  The private profile, including SQLite, lives under `.git/openknowledge`,
  outside both the index and the brain. Keep the whole volume when restoring.
  To roll back, restore the pre-upgrade backup separately with the v0 image
  and reconcile newer edits before switching writers.
- **Git** runs every 30 seconds after the previous pass. It fetches main,
  commits local changes, fast-forwards and pushes. Divergence stops the sync
  with both commits intact. The editor remains available.
- **The front door** is an agentgateway process used as a small reverse proxy
  (`upstream/front-door.yaml`). It keeps the unit's name and Service, so every route
  and the gateway dial it. `/health` it answers itself; `/mcp` it forwards; everything
  else it forwards only with the founder's password.

## Boundaries

- The server has no authentication of its own, and both its MCP tools and its HTTP API
  write, delete, rename and restore. Only the front door is routed to it; its
  NetworkPolicy admits the unit's pods and the prober's checks alone.
- The editor is on the tailnet behind basic auth: every path but `/health` and `/mcp`
  answers 401 without the password. The route's smoke contract is that 401, so a lock
  that falls open fails the smoke test and the derived `web` check.
- `/mcp` is left off the tailnet's route (`except: [/mcp]`) and passes the front door
  without a password. The gateway checks client identities. The prober
  also dials the front door directly. NetworkPolicy allows traffic by
  port, so the route exclusion matters even for callers on the tailnet
  ([Gateways](../../../../../docs/concepts/gateways.md#the-tool-door)).
- The server uses `internet` to sync with GitHub. Its egress rule does
  not limit connections to one domain.

## What was rejected

- **The editor open to the tailnet.** Until 2026-12-15 the UI and `/api` answered
  anyone on the tailnet with no login, and the API deletes pages. The security review
  of that day added the front door.
- **A Traefik basic-auth middleware.** The lock would live in the route, outside the
  unit, and a second route could bypass it. The front door checks the password on
  editor traffic before forwarding to the server.
- **`/mcp` on a hostname.** An MCP server never has a host of its own: it is a path of
  the gateway.
- **A distroless image.** The sync helper uses `git` and
  `gh` for its credential. A slim Debian image is the honest runtime.
- **Removing the unit.** Proposed during the cleanup and refused by the founder: it is
  destructive (volume, repository, the gateway's only target) and nothing replaces it.

## What can go wrong

- **A wrong editor origin** breaks collaboration. Keep `EDITOR_ORIGIN` identical
  to the editor URL, without a trailing slash. Check the browser connects to
  `/collab` on that host over WSS.
- **A 403 through the gateway with a healthy MCP probe** can mean that
  Traefik's client address reached the local brain. The probe starts inside
  the cluster. Test `tools/list` through the tailnet after a proxy change.
- **A missing password closes the route.** Without `WEB_HTPASSWD` the front door does
  not start and the editor answers 503. It fails closed, never open.
- **Ready does not mean synced.** `/readyz` says ready while the sync with GitHub
  fails; that is the `github-sync` check, kept out of the readiness probe so a failed
  pull never takes the editor off its route.
- **A literal dollar in the front door's config** must be doubled: agentgateway expands
  environment variables across the file.
- **A new htpasswd line** reaches the pod at its next restart.

## Not in code

- `GH_TOKEN` in `/services/workspace/openknowledge` is a fine-grained personal
  access token: contents read and write on `jterrazz/studio-knowledge` alone
  (since 2026-12-18; another private repository answers 404). The Git helper
  also matches that exact clone URL. The helper limits where Git offers the
  credential; the token's own scope limits what a leak is worth.
- `WEB_HTPASSWD` is the editor's htpasswd line (`htpasswd -nB founder`, bcrypt), in the
  same folder; the password stays with the founder.
- The image tag is `<npm version>-<revision>`. A change to the Dockerfile ships as a
  new revision, never a rebuilt tag; the Images workflow refuses a tag that disagrees
  with the Dockerfile's pinned version.
- The volume holds the clone, GitHub the truth, and the nightly export a copy.
- Remote MCP sessions are invisible to the server's idle timer, so idle shutdown is off.

## Alerts

This unit owns no rule file. Its four service checks are warnings: an internal tool.

### editor-ready

Why: `/readyz` lists one file through the local API, past the front door, which would
answer 401 to the prober. Without it neither the editor nor the agents' tools work.

Respond: read openknowledge-server's logs; a failed clone at startup holds the pod in
`Init`. Recovery is `ready: true` and a page opening in the editor.

### github-sync

Why: the sync is what keeps the knowledge base from living in one pod. A sync older
than 15 minutes or a failed push means edits stay in the volume and agents read a stale
copy.

Respond: check `git status` and compare HEAD with origin/main before reconciling
divergent edits. Check the token still works. Recovery is `synced: true` and a
fresh `lastPullOkUtc` at `/api/sync/status`.

### mcp

Why: the gateway's `studio` group fails open, so a dead upstream drops out of the
agents' tool list without an error. This check, which lists the server's tools, is what
notices.

Respond: check the front door forwards `/mcp` and the adapter reaches `/brain-mcp`.
Recovery is a tool list with at least one tool, here and through the gateway.

### web

Why: derived from the route. It expects 401 without a password, so it proves both that
the editor is reachable and that its lock is closed.

Respond: a 200 means the lock fell open: treat as a security fault. A 503 means the
front door did not start: check `WEB_HTPASSWD`.
