# OpenKnowledge

The shared memory of the founder and their agents: Markdown pages, edited in a
browser or through an MCP server. Every page is a file of the git repository
`jterrazz/studio-knowledge`, which this unit keeps in sync both ways.

The editor is private, at `https://openknowledge.internal.jterrazz.com`, behind a
password. Agents come through the MCP gateway.

## Why it is here

People want an editor and agents want tools, and both must write to the same
pages. [OpenKnowledge](https://openknowledge.com) offers both over plain files in
git. GitHub holds the truth; the volume holds a working copy.

Upstream publishes an npm package (`@inkeep/openknowledge@1.0.1`) and no image,
so `image/Dockerfile` builds one
([Release](../../../../../docs/guides/release.md#4-ship-an-image-built-here)).

## How it works

```mermaid
flowchart LR
  F["Founder, tailnet"] -->|"every path but /mcp"| FD["openknowledge<br/>front door"]
  A["Agents"] --> GW["agentgateway"] -->|"/mcp"| FD
  FD --> S["openknowledge-server"]
  S --- V[("volume data<br/>the clone")]
  S <-->|"every 30 seconds"| GH["GitHub<br/>studio-knowledge"]
```

**The front door** is a small reverse proxy, an agentgateway process configured
in `upstream/front-door.yaml`. It answers `/health` itself, forwards `/mcp`, and
forwards everything else only with the founder's password.

**The server** runs OpenKnowledge, which since
[version 1](https://openknowledge.com/docs/reference/local-host-upgrade) listens
only on its own loopback and no longer syncs with git. Two scripts add what is
missing:

- `upstream/server.mjs` receives the traffic and forwards it to OpenKnowledge. It
  checks the browser's origin, gives the editor its secure collaboration address,
  and maps `/mcp` to OpenKnowledge's `/brain-mcp`.
- `upstream/sync.sh` runs 30 seconds after the previous pass ends. It fetches
  `main`, commits local edits, fast-forwards and pushes. If the two sides have
  diverged, it stops and keeps both. The editor goes on working. Git's automatic
  maintenance runs inside the pass, never detached.

The container's main process is `tini`. It reaps the processes whose parent has
exited, and forwards SIGTERM to `server.mjs`.

OpenKnowledge itself never receives the GitHub token.

**The volume** holds the clone. OpenKnowledge's private profile, with its SQLite
database, is inside it under `.git/openknowledge`, where git does not index it.
Restore the volume whole.

### Go back to version 0

On its first start, version 1 kept the old `.ok` and `.okignore` under
`.git/v0-*`, and the old history stays in `.git/ok`. Old comments are only in the
backup ([migration guide](https://openknowledge.com/docs/migrate/v0-to-v1)). To
roll back:

1. Restore the backup taken before the upgrade in a separate place, with the
   version 0 image.
2. Bring the newer edits over to it.
3. Only then switch the writers.

## Boundaries

- **The server checks nobody's identity**, and its tools and API can write,
  delete, rename and restore. So only the front door has a route to it, and the
  network policy admits this unit's pods and the prober alone.
- **The editor is locked.** Without the password, every path but `/health` and
  `/mcp` answers 401. The tests expect that 401, so a lock left open fails them.
- **`/mcp` has no password at the front door**, so it is left off the tailnet
  route (`except: [/mcp]`). That exclusion is necessary: a network policy filters
  ports, not paths. The gateway checks each client's identity
  ([Gateways](../../ai/README.md#the-tool-door)).
- **The server may reach any internet address.** It needs GitHub, and the network
  policy does not filter by domain.

## What was rejected

- **An editor open to the whole tailnet**, the state before 2026-12-15. Anyone
  there could delete pages. A security review added the front door.
- **A password checked by Traefik.** The lock would be on the route, outside the
  unit, and a second route could go around it.
- **A hostname for `/mcp`.** Agents have one address, the gateway's.
- **A minimal image without a shell.** The sync needs `git` and `gh`.
- **Removing the unit.** Proposed during a cleanup and refused by the founder on
  2026-12-15: it would destroy data, and nothing replaces it.

## What can go wrong

- **Live collaboration does not connect.** `EDITOR_ORIGIN` must be exactly the
  editor's address, without a trailing slash. The browser must reach `/collab` on
  that host over WSS.
- **Agents get a 403 while the `mcp` check passes.** The server saw an outside
  client address, passed on by Traefik. The check starts inside the cluster and
  cannot see it. After a change to the proxy, list the tools from the tailnet.
- **The editor answers 503.** Without `WEB_HTPASSWD`, the front door refuses to
  start. It fails closed.
- **Ready does not mean synced.** `/readyz` ignores GitHub on purpose, so a failed
  sync does not take the editor away. `github-sync` watches it.
- **Zombie processes stop every sync** while the editor still answers. The log
  says `a process could not start`, and an `exec` into the container can fail too.
  Until image `1.0.1-2`, Node was the main process and never reaped git's detached
  maintenance. To recognise it, on the node, compare `pids.current` with
  `pids.max` in the pod's cgroup, and look for `git` processes in state `Z`.
  Restarting the pod clears them. If they return, check that process 1 is `tini`.
- **A dollar sign must be doubled** in the front door's configuration, where
  environment variables are expanded.
- **A new password has no effect** until the front door restarts.

## Not in code

In Infisical, under `/services/workspace/openknowledge`:

- `GH_TOKEN`, a fine-grained GitHub token that reads and writes the contents of
  `jterrazz/studio-knowledge` and no other repository. Git also offers it to that
  exact address alone.
- `WEB_HTPASSWD`, the editor's password line, made with
  `htpasswd -nB founder`. The founder keeps the password itself.

The image tag is `<npm version>-<revision>`. A change to the Dockerfile ships as
a new revision, never as the same tag. The Images workflow refuses a tag that
disagrees with the version in the Dockerfile.

OpenKnowledge's idle shutdown is off: it does not see remote MCP sessions, and
would stop while agents work.

## Alerts

Four checks, no alert rule. All are warnings, since only the founder and the
agents use it.

### editor-ready

Why: neither the founder nor the agents can open a page. The check reads the server directly, past the front door and its password.

Respond: read the log of `openknowledge-server`. A pod held in `Init` means the
clone failed at startup. Recovered when `/readyz` says `ready: true` and a page
opens in the editor.

### github-sync

Why: new edits exist only in this volume, and agents may read an old copy. The last sync is over 15 minutes old, or it failed.

Respond: read the reason in the log of `openknowledge-server` first. `a process
could not start` points at the pod's process limit, not at GitHub
([What can go wrong](#what-can-go-wrong)). Otherwise, in the clone, run `git status`
and compare `HEAD` with `origin/main` before reconciling anything. Then check that
the token still works. Recovered when `/api/sync/status` says `synced: true` with a
recent `lastPullOkUtc`.

### mcp

Why: agents have lost the knowledge base, without an error: the gateway drops a dead server from their list of tools.

Respond: check that the front door forwards `/mcp`, then that the server reaches
`/brain-mcp`. Recovered when the tools are listed here and through the gateway.

### web

Why: either the founder cannot reach the editor, or its lock is open. The check expects a 401 without a password, which proves both at once.

Respond: a 200 means the lock is open: treat it as a security fault. A 503 means
the front door did not start: check `WEB_HTPASSWD`. Recovered when a request
without a password gets 401 again.
