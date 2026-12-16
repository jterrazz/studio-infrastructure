# Paperclip

The control plane for teams of AI agents ([paperclip.ing](https://paperclip.ing),
MIT) in `services-ai`, private on the tailnet at
`paperclip.internal.jterrazz.com`, in its `authenticated` / `private` mode:
every user signs in.

```text
tailnet ─► paperclip.internal.jterrazz.com ─► Traefik ─► paperclip ─► paperclip-postgres
                                                            └─► ssh ─► agent-mac ─► agent CLIs
```

| Workload             | Role                                                              |
| -------------------- | ----------------------------------------------------------------- |
| `paperclip`          | the server, UI and API; migrates on boot; drives the agents over ssh |
| `paperclip-postgres` | PostgreSQL 18, reached by `paperclip` alone                       |

It is here because the agents need one place that holds their company, their tasks
and their schedules, on the founder's machine. Its boundary: the tailnet and signed-in
users for people, one ssh target for its agents (it is not behind `agentgateway` yet). What
is not in code, the agent company and agent-mac, is below.

The agents run on **agent-mac** (`jterrazz-mac-mini-new`, user `jterrazz.ops`,
`100.101.233.46`) through a Paperclip SSH environment set in the UI: the server
opens ssh across the tailnet, bundles the workspace over, runs the agent's CLI
there, and relays the agent's API calls back through its callback bridge. The
pod's egress opens that one address on port 22 and nothing else private; the
tailnet policy grants `tag:cluster` the same host and port. An agent with no
environment would run inside the pod, as uid 1000, under its 2560Mi limit; every
agent of the company is bound to agent-mac.

## The agent company

One company, `JTE`, holds every brand: the founder talks to one agent and never
switches spaces, so a company per brand was rejected. Its org (v4.1, applied
2026-12-13) is by focus, drawn from what the founder keeps correcting, not by trade:

```text
Chief of Staff (Fable)            the founder's one interlocutor, the sync bus to the owners
├─ Vision                         one for every brand
├─ Architecture (Fable)           thinking: boundaries
│  ├─ State of the Art
│  └─ Design
├─ Release (Opus)                 doing
│  ├─ Platform
│  └─ Builder                     a pool of 3 (channel build-product, maxConcurrency 3)
├─ Proof (Opus)                   keeping: tests and gates
│  ├─ Structure & Naming
│  └─ Simplicity
└─ Memory
```

- **No per-brand roles.** What a brand is (its users, its tone, its product)
  is information, not a role: the `studio-brands` skill holds one dossier per
  project, every agent reads the dossier of the project it works on first, and
  only Vision amends one.
- **No Dispatch.** The Chief of Staff puts the owner on the ticket.
- **Terminated:** the CPO, the SigNews, Soon and Spwn Visions, Dispatch.
- **State:** all 12 agents are paused, on `claude_local`. Nothing runs until
  the founder validates the setup end to end. JTE-2, the CEO strategy, is
  parked in backlog; the Chief of Staff redoes it. JTE-3 is the setup check
  that proved a run on agent-mac.
- **Spwn is out of bounds** (spwn, spwn-web, spwn-motion, studio-fleet):
  another agent builds it on the Mac.
- **Agents never push or merge** without the founder.

The company package (agents' `AGENTS.md`, `SOUL.md`, skills, `COMPANY.md`
0.4.1) is not versioned yet; the live instance is its home.

## agent-mac

The host the agents run on, set up 2026-12-13. None of it is in this repository:

| What                     | Where, and why                                                                                                           |
| ------------------------ | ------------------------------------------------------------------------------------------------------------------------ |
| Paperclip environment    | `agent-mac` (`cbe911f3-…`), driver ssh, `jterrazz.ops@100.101.233.46:22`, strict host key, network `direct`               |
| Key                      | ed25519 `paperclip-environment`, stored in the environment; its public half in `~jterrazz.ops/.ssh/authorized_keys`      |
| Workspaces               | `/Users/jterrazz.ops/paperclip-workspaces`; each run gets `.paperclip-runtime/runs/<id>/workspace`                       |
| Claude                   | the CLI in `~/.local/bin`; no login on the host: Paperclip injects the subscription's `CLAUDE_CODE_OAUTH_TOKEN`          |
| Engine                   | every agent is `engine: cli`; the default ACP lane needs Paperclip's patched `claude-agent-acp` on the host              |
| Node 24                  | `brew install node@24`: Paperclip runs a Node script on the host before each run, to keep its files out of the task's git |
| gh                       | logged in with `--insecure-storage` (`~/.config/gh/hosts.yml`): the macOS keychain is locked in an ssh session           |
| `~/.zprofile`            | the runner sources it with a temporary `HOME`, so every path is absolute (below)                                         |

```sh
eval "$(/opt/homebrew/bin/brew shellenv)"
export PATH="/Users/jterrazz.ops/.local/bin:$PATH"
export PATH="/opt/homebrew/opt/node@24/bin:$PATH"
export GIT_CONFIG_GLOBAL=/Users/jterrazz.ops/.gitconfig   # gh as git's credential helper
export GH_CONFIG_DIR=/Users/jterrazz.ops/.config/gh
```

`gh` has the founder's full access for now; a narrower token is a later step.
Each run prints `/proc/self/oom_score_adj: No such file or directory`, a
Linux-only path in Paperclip's shell prefix, harmless on macOS.

### Why ssh, and not Paperclip on the tailnet

The node is already on the tailnet as `tag:cluster`, so Paperclip reaches the
Mac through it. Paperclip's own Tailscale connection was tried and dropped: it
joined as an untagged device with the founder's rights. Remote agents need no
API URL either: the server relays their API calls through its bridge, which is
why the `PAPERCLIP_API_URL` change (PR #13) was closed.

### The tailnet policy

The source of truth is the Tailscale admin console; this is the part Paperclip
needs, and the tests that guard it:

```jsonc
"hosts": { "agent-mac": "100.101.233.46" },
// The cluster's one outbound exception: ssh to agent-mac.
{"src": ["tag:cluster"], "dst": ["agent-mac"], "ip": ["tcp:22"]},
// tests
{"src": "tag:cluster", "accept": ["agent-mac:22"],
 "deny": ["agent-mac:443", "agent-mac:5900", "100.122.88.89:22", "100.98.133.14:22"]},
{"src": "tag:ci", "deny": ["agent-mac:22"]},
{"src": "tag:ci-deploy", "accept": ["tag:cluster:6443"], "deny": ["tag:cluster:22", "tag:cluster:443", "agent-mac:22"]},
```

A new address for the Mac means three edits: the policy's `hosts` line, this
service's egress `ip:` peer, and the environment's host in the UI.

### Working on the instance from outside

The import API matches agents by the slug of their name: a `&` changes the slug,
so `Structure & Naming` is renamed `Structure and Naming` around an import. An
import never overwrites an existing `AGENTS.md`; PUT
`/agents/:id/instructions-bundle/file` with its `baseHash` does. New agents
arrive as `paperclip_runner` and are patched to `claude_local`. A channel is
updated by POST to the same path; PATCH answers 404.

## Data

| Volume     | Size | Directory                                                    |
| ---------- | ---- | ------------------------------------------------------------ |
| `postgres` | 2Gi  | `/srv/studio/volumes/services/ai/paperclip/postgres` (PGDATA in `pgdata/`) |
| `home`     | 20Gi | `/srv/studio/volumes/services/ai/paperclip/home`, `PAPERCLIP_HOME`         |

`home/instances/default/` holds `secrets/master.key`, which encrypts every
credential stored in the UI, and `data/backups/`, the server's own database
dump, hourly, kept 7 days. The agents' workspaces sit beside them.

## Secrets

Infisical `/services/ai/paperclip` (env `prod`), each from
`openssl rand -hex 32`:

| Key                                    | Read by                                                                         |
| -------------------------------------- | ------------------------------------------------------------------------------- |
| `POSTGRES_PASSWORD`                    | paperclip-postgres                                                              |
| `DATABASE_URL`                         | paperclip: `postgres://paperclip:<POSTGRES_PASSWORD>@paperclip-postgres:5432/paperclip` |
| `BETTER_AUTH_SECRET`                   | paperclip, the sessions                                                         |
| `PAPERCLIP_AGENT_JWT_SECRET`           | paperclip, the tokens agents call the API with                                  |
| `PAPERCLIP_TOOL_ACTION_SIGNING_SECRET` | paperclip, the approval-gated tool actions                                      |

LLM keys and subscriptions are set in the UI's Secrets, encrypted with the
master key.

## Operations

```bash
kubectl logs -n services-ai deploy/paperclip --tail=50
kubectl exec -n services-ai deploy/paperclip -- curl -fsS http://127.0.0.1:3100/api/health
```

- **First user**: the first browser to open the instance claims it ("Claim this
  instance"); the CLI's `bootstrap-ceo` does not work in the container.
- **Upgrade**: bump the tag; the server migrates on boot, and a deploy stops
  runs in progress (30s of grace).

## Alerts

For a failed API check, compare readiness with PostgreSQL and the age of the
database backup. Check the last rollout and volume events. Confirm the API
responds and a current backup exists. Leave pending approvals alone.
