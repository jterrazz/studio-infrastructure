# Paperclip

The control plane from which the founder runs their AI agents. It holds the
agents' organisation, their tasks, their schedules and their credentials in one
place, whatever conversation they come from.

It is private, at `https://paperclip.internal.jterrazz.com`, and every user signs
in. The software is [Paperclip](https://paperclip.ing), under the MIT licence.

## Why it is here

A team of agents needs a memory outside any one conversation: who owns a ticket,
what runs on a schedule, which credential an agent may use. Paperclip is that
memory. It runs on the founder's own machine, so its data and secrets are kept
and exported with the rest of the estate.

It is a third-party tool, run as it ships, so it is a Service
([ADR-037](../../../../../docs/decisions/037-third-party-tools-are-services-and-the-founders-code-is-an-application.md)).

## How it works

```mermaid
flowchart LR
  U["Founder, tailnet"] --> P["paperclip<br/>UI, API, scheduler"]
  P --> DB[("paperclip-postgres")]
  P --- H[("volume home")]
  P -->|"ssh"| M["agent-mac<br/>relays only"]
  M -->|"ssh"| W["VM paperclip-agents<br/>where agents run"]
  G["agentgateway"] -->|"/mcp/paperclip"| P
```

| Workload | Role |
| --- | --- |
| `paperclip` | the server: UI, API and scheduler. It migrates its database on start and drives the agents over ssh |
| `paperclip-postgres` | PostgreSQL 18, reached by `paperclip` alone |

**The agents do not run in the pod.** They run in the agent workstation, a Linux
VM on the second Mac, named `agent-mac` in the tailnet policy. The Mac only
relays: its forced command opens every session inside the VM. For each run, the
server:

1. opens an ssh connection across the tailnet;
2. copies the workspace over;
3. starts the agent's command-line tool there;
4. relays the agent's calls to Paperclip's API back through that connection.

## Boundaries

- **People** need the tailnet, then a sign-in.
- **The server reaches one private machine**: `agent-mac`, on port 22. The
  tailnet policy grants the cluster's tag the same host and port.
- **Agents reach the internet and no private address**: not the Macs, the
  tailnet, the cluster or [agentgateway](../agentgateway/README.md). Paperclip's
  own API comes through the ssh connection. An MCP server for them needs its own
  reviewed opening.
- **Paperclip is also a tool server.** Its MCP endpoint, `/mcp/paperclip`, is
  left off its web route and admits the gateway alone.
- **Agents never push or merge** without the founder.
- **Spwn is out of bounds** for this company (spwn, spwn-web, spwn-motion,
  studio-fleet): another agent builds it.

## What was rejected

- **One company per brand.** The founder talks to one agent and never switches
  spaces, so one company, `JTE`, holds every brand. What a brand is lives in a
  dossier (the `studio-brands` skill), not in a role.
- **Paperclip's own Tailscale connection.** It joined as an untagged device with
  the founder's rights. The node is already on the tailnet under its own tag.
- **A public API address for remote agents** (`PAPERCLIP_API_URL`). The server
  already relays their calls.
- **Agents in the pod.** They would run under the server's memory limit, without
  the workstation's tools. An agent with no environment does exactly that, so
  every agent is bound to the workstation.
- **An HTTP probe.** The hostname guard refuses a call to the pod's address with
  a 403, so the probe runs `curl` inside the container.

## What can go wrong

- **Losing the `home` volume loses every credential.** Its
  `home/instances/default/secrets/master.key` encrypts each secret stored in the
  UI. A restore without that key brings back secrets nobody can read.
- **`/health` proves nothing.** The app answers 200 with its HTML page on any
  path it does not know. Read `/api/health` and its JSON.
- **A new PostgreSQL major needs a dump and a restore**, never an image swap
  ([Upgrade a datastore](../../../../../docs/guides/upgrade-a-datastore.md)).
- **A deploy stops the runs in progress**, after 30 seconds of grace. The image
  weighs 3.4 GB, so a new version is a long first download.
- **A new address for the workstation is three edits**: the `hosts` line of the
  tailnet policy, the `agent-ssh` address in this manifest, and the environment's
  host in the UI.
- **Every run fails at its environment test** when the VM is off, or Spwn is
  closed on the Mac. Start `paperclip-agents` in Spwn, which also starts it with
  the Mac.
- **Claude agents fail their environment test** without the two
  `PAPERCLIP_ACPX_PROVIDER_PACKAGE_*` variables (upstream bug #18557). Remove
  them once the image contains the fix, #20710.

## Not in code

### The agent company

The organisation (v4.1, applied on 2026-12-13) follows what the founder keeps
correcting, not trades:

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

- **No role belongs to a brand.** Each agent first reads the dossier of the
  project it works on. Only Vision amends a dossier. The Chief of Staff names the
  owner on the ticket.
- **On 2026-12-16 no agent was running.** The records behind the UI showed 12
  paused and six terminated, all on the `claude_local` adapter.
- **The instructions and skills live in this instance alone.** No versioned copy
  was found in the studio repositories reviewed. Verify the source of a package
  before importing it over them.

### The agent workstation

Set up by hand, and moved into a VM on 2026-12-21. Until then the agents ran as the
founder's own account, with its files, its keys and its full GitHub access.

| What | Where, and why |
| --- | --- |
| Paperclip environment | ssh driver, the Mac's account on `agent-mac` port 22, strict host key, network `direct` |
| Key | ed25519 `paperclip-environment`, stored in the environment; its public half is in the Mac's `authorized_keys` |
| Relay | that line carries `restrict` and a forced command, so the key opens the VM and nothing on the Mac |
| Machine | the Spwn VM `paperclip-agents`: Ubuntu 24.04, 6 CPU, 10 GB, started with the Mac |
| Account | `agent`, without sudo; the VM's administrator is another account, which it cannot read |
| Workspaces | `~/workspaces`, also reachable at the path the environment already named |
| Studio OS | a clone in `~/studio-os`; its deploy key reads that one repository and pushes nowhere |
| Claude | Claude Code in `/usr/local/bin`, not logged in: Paperclip injects `CLAUDE_CODE_OAUTH_TOKEN` |
| Engine | `engine: cli` on every agent; the default ACP engine needs Paperclip's patched `claude-agent-acp` on the host |
| Node 24, Bun | `/usr/local/bin`: Paperclip runs a Node script on the host before each run |

**Check it** after any change, from the `agent` account. The internet answers. The
Macs, the cluster's hosts, `sudo`, a push and any other private repository are refused.

### Work on the instance through its API

- **Before an import, rename `Structure & Naming`** to `Structure and Naming`,
  and back afterwards. An import matches agents by the slug of their name, and
  `&` changes it.
- **An import never overwrites an existing `AGENTS.md`.** Send the file with PUT
  to `/agents/:id/instructions-bundle/file`, with its `baseHash`.
- **A new agent arrives as `paperclip_runner`.** Patch it to `claude_local`.
- **Update a channel with POST** on its own path. PATCH answers 404.

### Data and secrets

| Volume | Size | Holds |
| --- | --- | --- |
| `postgres` | 2Gi | the database, in a `pgdata/` subfolder |
| `home` | 20Gi | the master key, the uploads, the agents' workspaces, and the server's own hourly database dumps, kept 7 days |

Both are under `/srv/studio/volumes/services/ai/paperclip/` and exported every
night.

The secrets are in Infisical, environment `prod`, under `/services/ai/paperclip`.
Generate each random value independently.

| Key | Used for |
| --- | --- |
| `POSTGRES_PASSWORD` | the database's own password |
| `DATABASE_URL` | the server's connection; contains that password and the host `paperclip-postgres` |
| `BETTER_AUTH_SECRET` | user sessions |
| `PAPERCLIP_AGENT_JWT_SECRET` | the tokens with which agents call the API |
| `PAPERCLIP_TOOL_ACTION_SIGNING_SECRET` | tool actions that wait for an approval |

Model keys and subscriptions are set in the UI, under Secrets, and encrypted with
the master key.

### Operations

```bash
kubectl logs -n ai-paperclip deploy/paperclip --tail=50
kubectl exec -n ai-paperclip deploy/paperclip -- curl -fsS http://127.0.0.1:3100/api/health
```

- **First user.** The first browser to open a new instance claims it ("Claim this
  instance"). The `bootstrap-ceo` command does not work in the container.
- **Upgrade.** Change the image tag and digest. The server migrates its database
  on start.

## Alerts

Only the founder and their agents use Paperclip, so every alert is a warning.
Never decide a pending approval while responding.

### api-healthy

Why: no agent run starts and no schedule fires while the server is not ready. The founder would notice by using it; the alert saves the diagnosis.

Respond: compare the readiness of the server and of PostgreSQL, then read the
last rollout and the volume's events. Recovered when `/api/health` answers
`status: ok` and `bootstrapStatus: ready`.

### database-backup

Why: a restore would lose more work than expected, because Paperclip's own hourly dump has failed. The nightly export still covers the volume.

Respond: check the free space on `home`, then the server's log around the last
dump. Recovered when `/api/health` reports `databaseBackup.status: ok`.

### postgres

Why: the server cannot read or save anything, because its database has no available replica. This explains a failing `api-healthy`.

Respond: read the database pod's log and its volume mount before restarting
anything. Recovered when the replica is available and `api-healthy` passes.
