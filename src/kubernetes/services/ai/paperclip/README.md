# Paperclip

The control plane the founder runs his AI agents from ([paperclip.ing](https://paperclip.ing),
MIT): one place that holds the agents' company, their tasks, their schedules and their
credentials. It is for whoever asks where the agents live and how they reach a machine.
Private on the tailnet at `https://paperclip.internal.jterrazz.com`, in its
`authenticated` and `private` mode: every user signs in.

## Why it is here

A team of agents needs a memory outside any one conversation: who owns a ticket, what
runs on a schedule, which credential an agent may use. Paperclip is that, on the
founder's own machine, so the company's state and secrets sit beside the rest of the
estate's data and are exported with it. It is a third-party tool run as it ships, so a
Service
([ADR-037](../../../../../docs/decisions/037-third-party-tools-are-services-and-the-founders-code-is-an-application.md)).

## How it works

```mermaid
flowchart LR
  U["Founder, tailnet"] --> T["Traefik"] --> P["paperclip<br/>UI, API, scheduler"]
  P --> DB[("paperclip-postgres<br/>PostgreSQL 18")]
  P --- H[("volume home<br/>master key, dumps, workspaces")]

  P -->|"ssh, port 22, one address"| W["Agent workstation<br/>agent CLIs"]
  W -.->|"API calls relayed through the ssh bridge"| P
  W -->|"MCP, token of mcp-client-agents"| G["gateway-mcp"]
```

| Workload             | Role                                                                 |
| -------------------- | -------------------------------------------------------------------- |
| `paperclip`          | the server, UI and API; migrates on boot; drives the agents over ssh |
| `paperclip-postgres` | PostgreSQL 18, reached by `paperclip` alone                          |

The agents do not run in the pod. They run on **the agent workstation**, the second Mac
(`jterrazz-mac-mini-new`, user `jterrazz.ops`, `100.101.233.46`), through a Paperclip SSH
environment set in the UI. The server opens ssh across the tailnet, bundles the workspace
over, runs the agent's CLI there, and relays the agent's API calls back through its
callback bridge.

## Boundaries

- **People**: the tailnet, then a sign-in.
- **Agents**: the pod's egress opens one address on port 22 and nothing else private; the
  tailnet policy grants `tag:cluster` the same host and port. That grant is the one thing
  the node may initiate on the tailnet.
- **Tools**: the agents reach MCP servers through
  [agentgateway](../agentgateway/README.md) with their own client identity. Paperclip's
  own API is used natively and is not behind the gateway.
- **Spwn is out of bounds** for the company (spwn, spwn-web, spwn-motion, studio-fleet):
  another agent builds it.
- **Agents never push or merge** without the founder.

## What was rejected

- **A company per brand**: the founder talks to one agent and never switches spaces, so
  one company, `JTE`, holds every brand. What a brand is lives in a dossier
  (the `studio-brands` skill), not in a role.
- **Paperclip's own Tailscale connection**: tried and dropped, since it joined as an
  untagged device with the founder's rights. The node is already on the tailnet as
  `tag:cluster`, and ssh through it is enough.
- **A public API URL for remote agents** (`PAPERCLIP_API_URL`, PR #13, closed): the
  server relays their calls through its bridge.
- **Agents in the pod**: an agent with no environment would run inside the container as
  uid 1000 under its memory limit, with none of the workstation's tools. Every agent is
  bound to the workstation.
- **Liveness over HTTP**: the app's hostname guard refuses a probe on the pod's address
  (403), so both probes are an `exec` of curl on loopback.

## What can go wrong

- **Losing `home` loses every credential.** `home/instances/default/secrets/master.key`
  encrypts every secret stored in the UI. The volume is exported nightly; a restore
  without that key restores nothing usable.
- **`/health` proves nothing.** The app answers 200 with its HTML shell on every path it
  does not know. The check reads `/api/health` and matches its JSON.
- **A PostgreSQL major is a dump and restore**, never an image swap. The move to 18 on
  2026-12-16 went through
  [Upgrade a datastore](../../../../../docs/guides/upgrade-a-datastore.md): 355 tables and
  their row counts compared before the writers restarted.
- **A deploy stops runs in progress**, with 30 s of grace; the 3.4 GB image makes a
  version bump a long first pull.
- **A new address for the workstation is three edits**: the tailnet policy's `hosts`
  line, this unit's `agent-ssh` egress address, and the environment's host in the UI.
- **One Unix account holds too much.** The agents run as `jterrazz.ops`, which can read
  the founder's MCP token and holds the ssh key of the cluster's Mac. A separate account
  is deferred until the machine changes (TODO.md, security S1).
- **Upstream bug #18557**: unset, the server verifies the Claude ACP engine against a
  path outside the root it allows, and every Claude agent fails its environment test.
  The two `PAPERCLIP_ACPX_PROVIDER_PACKAGE_*` variables work around it; drop them once
  the fix ships in the image.

## Not in code

### The agent company

Its org (v4.1, applied 2026-12-13) is by focus, drawn from what the founder keeps
correcting, not by trade:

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

- **No per-brand roles and no Dispatch.** Every agent reads the dossier of the project it
  works on first, only Vision amends one, and the Chief of Staff puts the owner on the
  ticket. The CPO, the per-brand Visions and Dispatch were terminated.
- **State on 2026-12-16.** A read-only count of the agent records behind
  the UI found 12 paused and six terminated, all on `claude_local`. No
  agent was running. JTE-3 is the earlier workstation setup check.
- The live instance holds the company instructions and skills. No versioned
  company package was found in the studio repositories reviewed. Verify
  the source before importing a package over live instructions.

### The agent workstation

Set up on 2026-12-13. None of it is in this repository:

| What                  | Where, and why                                                                                                   |
| --------------------- | ---------------------------------------------------------------------------------------------------------------- |
| Paperclip environment | driver ssh, `jterrazz.ops@100.101.233.46:22`, strict host key, network `direct`                                    |
| Key                   | ed25519 `paperclip-environment`, stored in the environment; its public half in the account's `authorized_keys`     |
| Workspaces            | `/Users/jterrazz.ops/paperclip-workspaces`; each run gets its own workspace under `.paperclip-runtime`             |
| Claude                | the CLI in `~/.local/bin`; no login on the host: Paperclip injects the subscription's `CLAUDE_CODE_OAUTH_TOKEN`    |
| Engine                | every agent is `engine: cli`; the default ACP lane needs Paperclip's patched `claude-agent-acp` on the host        |
| Node 24               | `brew install node@24`: Paperclip runs a Node script on the host before each run                                   |
| gh                    | logged in with `--insecure-storage`: the macOS keychain is locked in an ssh session                                |
| `~/.zprofile`         | the runner sources it with a temporary `HOME`, so every path is absolute (below)                                   |

```sh
eval "$(/opt/homebrew/bin/brew shellenv)"
export PATH="/Users/jterrazz.ops/.local/bin:$PATH"
export PATH="/opt/homebrew/opt/node@24/bin:$PATH"
export GIT_CONFIG_GLOBAL=/Users/jterrazz.ops/.gitconfig   # gh as git's credential helper
export GH_CONFIG_DIR=/Users/jterrazz.ops/.config/gh
```

`gh` has the founder's full access for now; a narrower token is a later step. Each run
prints `/proc/self/oom_score_adj: No such file or directory`, a Linux-only path in
Paperclip's shell prefix, harmless on macOS. The machine is due to be renamed
`studio-vm-linux`, a role a VM will take over; the rename is deferred (TODO.md).

### Working on the instance from outside

The import API matches agents by the slug of their name: a `&` changes the slug, so
`Structure & Naming` is renamed `Structure and Naming` around an import. An import never
overwrites an existing `AGENTS.md`; PUT `/agents/:id/instructions-bundle/file` with its
`baseHash` does. New agents arrive as `paperclip_runner` and are patched to
`claude_local`. A channel is updated by POST to the same path; PATCH answers 404.

### Data and secrets

| Volume     | Size | Holds                                                                        |
| ---------- | ---- | ---------------------------------------------------------------------------- |
| `postgres` | 2Gi  | PGDATA, in a `pgdata/` subdirectory so initdb never sees the mount root      |
| `home`     | 20Gi | `PAPERCLIP_HOME`: the master key, uploads, the server's hourly database dumps (kept 7 days) and the agents' workspaces |

Both live under `/srv/studio/volumes/services/ai/paperclip/`. Infisical
`/services/ai/paperclip` (environment `prod`), generate independent random secrets and construct `DATABASE_URL` from the connection details:

| Key                                    | Read by                                                        |
| -------------------------------------- | -------------------------------------------------------------- |
| `POSTGRES_PASSWORD`                    | paperclip-postgres                                             |
| `DATABASE_URL`                         | paperclip; it embeds the password and the host `paperclip-postgres` |
| `BETTER_AUTH_SECRET`                   | paperclip, the sessions                                        |
| `PAPERCLIP_AGENT_JWT_SECRET`           | paperclip, the tokens agents call the API with                 |
| `PAPERCLIP_TOOL_ACTION_SIGNING_SECRET` | paperclip, the approval-gated tool actions                     |

LLM keys and subscriptions are set in the UI's Secrets, encrypted with the master key.

### Operations

```bash
kubectl logs -n ai-paperclip deploy/paperclip --tail=50
kubectl exec -n ai-paperclip deploy/paperclip -- curl -fsS http://127.0.0.1:3100/api/health
```

- **First user**: the first browser to open the instance claims it ("Claim this
  instance"); the CLI's `bootstrap-ceo` does not work in the container.
- **Upgrade**: bump the tag; the server migrates on boot.

## Alerts

An internal tool: its only users are the founder and his agents, so nothing here is
critical. Leave pending approvals alone while responding.

### api-healthy

Why: `/api/health` reports the server and its bootstrap as ready; when it fails no agent run starts and no schedule fires. A warning: the founder notices by using it, the alert spares the diagnosis.

Respond: compare the pod's readiness with PostgreSQL's, then read the last rollout and
the volume's events. Recovered when the API answers `status: ok` and
`bootstrapStatus: ready`.

### database-backup

Why: Paperclip's own hourly dump, as it reports it. It explains a recovery point older than expected; the nightly export covers the volume either way. A detail, it notifies nobody.

Respond: check free space on `home` and the server's log around the last dump.

### postgres

Why: explains a failing API: the database Deployment has no available replica. A detail; the host rule on unavailable workloads names the same Deployment.

Respond: read the database pod's log and its volume mount before restarting anything.
