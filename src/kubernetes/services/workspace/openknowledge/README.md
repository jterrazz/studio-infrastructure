# OpenKnowledge

The notes that the founder and their AI assistants share. People edit the pages in a browser, assistants through
tools, and every page is a plain Markdown file in a git repository.

The editor is private, at `https://openknowledge.internal.jterrazz.com`, behind a password. Assistants come through
[agentgateway](../../ai/agentgateway/README.md).

## Why it is here

People want an editor and assistants want tools, and both must write to the same pages.
[OpenKnowledge](https://openknowledge.com) offers both over plain files. GitHub holds the truth, in
`jterrazz/studio-knowledge`. This unit holds a working copy and keeps the two in step.

## How it works

```text
 Founder       agentgateway
    │ password      │ /mcp
 ┌──┴───────────────┴──┐
 │ front door          │
 └──────────┬──────────┘
 ┌──────────┴──────────┐
 │ server, and a clone │
 │ of the repository   │
 └──────────┬──────────┘
            │ every 30 seconds
         GitHub
```

**The front door** is a small proxy (`upstream/front-door.yaml`). It lets the gateway through to `/mcp`, and asks
everyone else for the password.

**The server** runs OpenKnowledge, which listens only to its own machine since
[version 1](https://openknowledge.com/docs/reference/local-host-upgrade) and no longer syncs with git. Two scripts add
what is missing:

- `upstream/server.mjs` passes the traffic on, checks the browser's origin and gives the editor its address for live
  collaboration.
- `upstream/sync.sh` fetches `main`, commits local edits and pushes, 30 seconds after the previous pass. If the two
  sides have diverged, it stops and keeps both. The editor goes on working.

**The volume** holds the clone, and inside it, under `.git/openknowledge`, a private database that git does not see.
Restore the volume whole.

The tool ships no image, so `image/Dockerfile` builds one from its npm package. The tag is
`<npm version>-<revision>`: a change ships as a new revision, never as the same tag
([Release](../../../../../docs/guides/release.md)).

## Its limits

- **The front door is the only way in.** The server leaves access control to whatever stands in front of it, so the
  network admits only this unit's own pods and the prober.
- **The editor is locked.** Without the password, every path but `/health` and `/mcp` answers 401. The tests expect
  that 401, so a lock left open fails them.
- **`/mcp` belongs to the gateway**, which checks each client. The private web address leaves it out
  (`except: [/mcp]`), and must: a network rule filters ports, not paths.
- **The server may reach any internet address.** It needs GitHub, and network rules do not filter by domain.
- **OpenKnowledge never receives the GitHub token.** Only the sync does.

## What was rejected

- **An editor without a password**, as it was before 15 December 2026. A security review added the front door.
- **A password checked by Traefik.** The lock would be outside the unit, and a second route could go around it.
- **An address of its own for `/mcp`.** Assistants have one address, the gateway's.
- **A minimal image without a shell.** The sync needs `git` and `gh`.
- **Removing the unit.** It would destroy data, and nothing replaces it.

## What can go wrong

- **Live collaboration does not connect.** `EDITOR_ORIGIN` must be exactly the editor's address, without a trailing
  slash, and the browser must reach `/collab` there over WSS.
- **Assistants get a 403 while the `mcp` check passes.** The server saw an outside address, passed on by Traefik, which
  the check cannot see from inside. After a change to the proxy, list the tools from the private network.
- **The editor answers 503.** Without `WEB_HTPASSWD`, the front door refuses to start rather than open.
- **Ready does not mean synced.** `/readyz` ignores GitHub on purpose, so a failed sync does not take the editor away.
  `github-sync` watches it.
- **Every sync stops while the editor still answers.** The log says `a process could not start`, and an `exec` into the
  container can fail too: dead processes have filled its limit. On the node, compare `pids.current` with `pids.max` in
  the pod's cgroup, and look for `git` processes in state `Z`. Restarting the pod clears them. If they return, check
  that process 1 is `tini`, which image `1.0.1-2` added to clean them up.
- **A dollar sign must be doubled** in the front door's configuration, where variables are expanded.
- **A new password has no effect** until the front door restarts.
- **Its idle shutdown must stay off.** It does not see remote sessions, and would stop while assistants work.

### Go back to version 0

On its first start, version 1 kept the old `.ok` and `.okignore` under `.git/v0-*`, and the old history stays in
`.git/ok`. Old comments are only in the backup
([migration guide](https://openknowledge.com/docs/migrate/v0-to-v1)).

1. Restore the backup taken before the upgrade in a separate place, with the version 0 image.
2. Bring the newer edits over to it.
3. Only then switch the writers.

## Not in code

In Infisical, under `/services/workspace/openknowledge`:

- `GH_TOKEN`, a fine-grained GitHub token that reads and writes the contents of `jterrazz/studio-knowledge` and nothing
  else. Git offers it to that address alone.
- `WEB_HTPASSWD`, the editor's password line, made with `htpasswd -nB founder`. The founder keeps the password.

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
