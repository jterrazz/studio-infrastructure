# OpenKnowledge

The estate's knowledge base: a live clone of the repository `jterrazz/studio-knowledge`
with a browser editor at `https://openknowledge.internal.jterrazz.com` and an MCP
server the agents reach through the MCP gateway. Two workloads: the server, whose image
is built here, and a front door that holds the editor's password.

## Why it is here

The founder's and the agents' shared memory, as Markdown in git. People edit it in the
browser, agents through MCP, and both land in the same repository, synced both ways:
GitHub holds the truth, the volume holds a working clone. Upstream
(`@inkeep/open-knowledge`) ships an npm package and no image, so `image/Dockerfile`
builds one ([Release](../../../../../docs/guides/release.md#4-ship-an-image-built-here)).

The founder decided on 2026-12-15 to keep it: it is the only server behind the
gateway's `studio` group today, and `studio-knowledge` depends on it.

## How it works

```mermaid
flowchart LR
  F["founder, tailnet"] -->|"openknowledge.internal<br/>every path but /mcp"| FD
  A["agents"] --> GW["agentgateway<br/>holds client identities"]
  GW -->|"/mcp"| FD

  FD["openknowledge (front door)<br/>basic auth on the editor"] -->|"Host rewritten for /mcp"| S["openknowledge-server"]
  S <-->|"pull and push"| GH["github.com<br/>jterrazz/studio-knowledge"]
  S --- V[("data volume: the clone")]
```

- **The server** serves the editor, its HTTP API and `/mcp`, and syncs with GitHub in
  both directions. At each pod start, `upstream/startup.sh` clones the repository into
  an empty volume and sets the sync to full.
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
  ([Gateways](../../../../../docs/concepts/gateways.md#the-mcp-door)).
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
- **A distroless image.** OpenKnowledge shells out to `git` for history and sync and to
  `gh` for its credential. A slim Debian image is the honest runtime.
- **Removing the unit.** Proposed during the cleanup and refused by the founder: it is
  destructive (volume, repository, the gateway's only target) and nothing replaces it.

## What can go wrong

- **The Host check.** The server answers a Host only if it is loopback, the external
  URL's, or an entry of `OK_BIND`, and it has no other setting for that. Its one bind
  entry is therefore its own Service's fully qualified name, which a `hostAliases` entry
  resolves to every interface. The short name and a trailing dot are refused; a second
  entry would be a second listener on the same port, which fails. This is a `hazard:` in
  the manifest: change it only with the MCP check in view.
- **A missing password closes the route.** Without `WEB_HTPASSWD` the front door does
  not start and the editor answers 503. It fails closed, never open.
- **Ready does not mean synced.** `/readyz` says ready while the sync with GitHub
  fails; that is the `github-sync` check, kept out of the readiness probe so a failed
  pull never takes the editor off its route.
- **A literal dollar in the front door's config** must be doubled: agentgateway expands
  environment variables across the file.
- **A new htpasswd line** reaches the pod at its next restart.

## Not in code

- The Git helper matches the exact clone URL of `jterrazz/studio-knowledge`.
  The founder still needs to replace the broad `GH_TOKEN` in
  `/services/workspace/openknowledge` with a fine-grained token granting
  contents read and write to that repository alone. The helper limits
  where Git offers the credential. Only replacement reduces the rights
  of the token held by the process.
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

Why: `/readyz` is the server's own readiness, read past the front door, which would
answer 401 to the prober. Without it neither the editor nor the agents' tools work.

Respond: read openknowledge-server's logs; a failed clone at startup holds the pod in
`Init`. Recovery is `ready: true` and a page opening in the editor.

### github-sync

Why: the sync is what keeps the knowledge base from living in one pod. A pull older
than 15 minutes or a conflict means edits stay in the volume and agents read a stale
copy.

Respond: read `/api/sync/status` for conflicts before retrying; check `GH_TOKEN` still
works. Recovery is a fresh `lastPullOkUtc` and zero conflicts.

### mcp

Why: the gateway's `studio` group fails open, so a dead upstream drops out of the
agents' tool list without an error. This check, which lists the server's tools, is what
notices.

Respond: check the front door forwards `/mcp` and the server answers its own Host.
Recovery is a tool list with at least one tool, here and through the gateway.

### web

Why: derived from the route. It expects 401 without a password, so it proves both that
the editor is reachable and that its lock is closed.

Respond: a 200 means the lock fell open: treat as a security fault. A 503 means the
front door did not start: check `WEB_HTPASSWD`.
