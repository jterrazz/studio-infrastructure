# Paperclip

Where the founder runs a team of AI agents. It remembers who owns a task, what runs on a schedule and which credential
an agent may use, whatever conversation the work came from.

It is private, at `https://paperclip.internal.jterrazz.com`, and every user signs in. The software is
[Paperclip](https://paperclip.ing), under the MIT licence.

## Why it is here

A conversation with an agent ends, and its memory with it. A team needs a memory outside any one of them. Paperclip is
that memory, and also the studio's one list of missions. It runs on the founder's own machine, so its data is kept and
exported with the rest.

## How it works

```text
 Founder       agentgateway
    │               │ /mcp/paperclip
 ┌──┴───────────────┴──┐
 │ paperclip           │
 │ pages, API, schedule│── PostgreSQL
 └──────────┬──────────┘
            │ ssh
 ┌──────────┴──────────┐
 │ a separate machine, │
 │ where agents run    │
 └─────────────────────┘
```

**The agents do not run here.** They run in a virtual machine on the second Mac, away from the cluster and from the
founder's files. For each run, the server:

1. opens an ssh connection over the private network;
2. copies the workspace over;
3. starts the agent's command-line tool there;
4. carries the agent's calls back to Paperclip through that same connection.

| Volume | Size | Holds |
| --- | --- | --- |
| `postgres` | 2Gi | the database (PostgreSQL 18), reached by the server alone |
| `home` | 20Gi | the master key, uploads, workspaces, and the server's own hourly database dumps, kept 7 days |

Both are exported every night.

## Its limits

- **The server reaches one private machine**, on the ssh port alone.
- **Agents reach the internet and no private address**: not the Macs, the cluster, or
  [agentgateway](../agentgateway/README.md). A tool server for them needs its own reviewed opening.
- **Paperclip is also a tool server.** Its MCP endpoint is left off its web address and admits the gateway alone.
- **The agents' organisation is not in this repository.** Their roles and instructions belong to the founder's private
  tools.

## What was rejected

- **Agents in the pod.** They would share the server's memory limit and lack their tools. An agent bound to no machine
  runs exactly there, so bind every agent to the virtual machine.
- **Paperclip's own connection to the private network.** It joined with the founder's rights. The node already has its
  own, narrower ones.
- **A public address for remote agents** (`PAPERCLIP_API_URL`). The server already carries their calls.
- **An HTTP probe.** Paperclip refuses a call to the pod's address with a 403, so the probe runs `curl` inside.

## What can go wrong

- **Losing the `home` volume loses every credential.** Its `home/instances/default/secrets/master.key` encrypts each
  secret stored in Paperclip. A restore without that key brings back secrets nobody can read.
- **`/health` proves nothing.** The application answers 200 with a page on any path it does not know. Read
  `/api/health` and its JSON.
- **Every run fails at its environment test** when the agents' virtual machine is off. Start it.
- **A new address for that machine is three edits**: the private network's policy, `agent-ssh` in this manifest, and the
  environment's host in Paperclip.
- **A deploy stops the runs in progress**, after 30 seconds. The image weighs 3.4 GB, so a new version is a long first
  download.
- **Claude agents fail their environment test** without the two `PAPERCLIP_ACPX_PROVIDER_PACKAGE_*` variables (upstream
  bug #18557). Remove them once the image contains the fix, #20710.
- **A new PostgreSQL major needs a dump and a restore**, never an image swap
  ([Upgrade a datastore](../../../../../docs/guides/upgrade-a-datastore.md)).

## Not in code

In Infisical, environment `prod`, under `/services/ai/paperclip`. Generate each random value on its own.

| Key | Used for |
| --- | --- |
| `POSTGRES_PASSWORD` | the database's own password |
| `DATABASE_URL` | the server's connection. It contains that password and the host `paperclip-postgres` |
| `BETTER_AUTH_SECRET` | user sessions |
| `PAPERCLIP_AGENT_JWT_SECRET` | the tokens with which agents call the API |
| `PAPERCLIP_TOOL_ACTION_SIGNING_SECRET` | tool actions that wait for an approval |

Model credentials are set in Paperclip itself, under Secrets, and encrypted with the master key.

- **First user.** The first browser to open a new instance claims it ("Claim this instance"), so do it at once. The
  `bootstrap-ceo` command does not work in the container.
- **Upgrade.** Change the image's tag and digest. The server migrates its database when it starts.

```bash
kubectl logs -n ai-paperclip deploy/paperclip --tail=50
kubectl exec -n ai-paperclip deploy/paperclip -- curl -fsS http://127.0.0.1:3100/api/health
```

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
