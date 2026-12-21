# agentgateway

The MCP gateway: the one door to every MCP server the founder and their agents use,
private on the tailnet at `https://agentgateway.internal.jterrazz.com`. It is for whoever
asks "what can this agent reach, and who decided". A client is a Kubernetes
ServiceAccount, admitted to the groups its rules open and the tools they allow, nothing
else. The software is agentgateway ([agentgateway.dev](https://agentgateway.dev),
Apache-2.0, a Linux Foundation project): one Rust binary, no database, no session.

## Why it is here

Agents need tools, and tools are MCP servers scattered across units and vendors, some
with no authentication at all (OpenKnowledge's server writes, deletes and imports). One
door gives three things at once: a single place that answers what each agent can reach,
reviewed in a pull request; one identity per client instead of a shared password; and
upstream credentials that a client never sees. The decision is
[ADR-038](../../../../../docs/decisions/038-agentgateway-is-the-one-mcp-door-and-a-client-is-a-serviceaccount.md);
the concept is [Gateways](../../../../../docs/concepts/gateways.md#the-tool-door).

The host follows the tool. A DNS change leaves the token audience intact
([Names](../../../../../docs/concepts/names.md)).

## How it works

```mermaid
flowchart LR
  F["Founder's Claude Code<br/>token of mcp-client-founder"] --> G
  A["Paperclip's agents, CLIs<br/>token of mcp-client-agents"] --> G
  O["Studio OS<br/>tasks and roster"] --> G
  P["studio-prober<br/>tools/list only"] --> G

  G["agentgateway<br/>agentgateway.internal /studio/mcp"] --> OK["openknowledge"]
  G --> S["openpanel, betterstack, cloudflare, kaneo, paperclip"]
  G -.->|"inactive"| PL["github, grafana"]
  H["/home/mcp<br/>not served yet"] -.->|"inactive"| GO["gmail, calendar, drive"]
```

1. **A unit declares that it serves MCP**: an `exposes` entry `kind: mcp` with
   `to: [agentgateway]`. That is all it knows.
2. **The gateway's policy is one hand-written file**, `upstream/policy.yaml`: the groups,
   who enters each, which tools each client may call.
3. **`make generate` joins the two** into `generated/config.yaml`, the file the pod
   mounts read-only: the targets of the `studio` group are the servers the catalog of
   Records lists plus the HTTPS targets from policy, minus those waiting in `upstream/inactive.yaml`.
4. **A client presents a ServiceAccount token** for the configured audience. The gateway
   checks it offline against the cluster's public key, written in the config. It never
   calls the API server and never passes the token on to a server.

### The catalogue

- **A group** is an entry of `mcp.endpoints`: a path (`/studio/mcp`), its servers and two
  rule lists. Its servers are multiplexed into one, each tool prefixed by its server's
  name (`openknowledge_search`). A group with no server answers 500, so `home` waits,
  whole, in `upstream/inactive.yaml`.
- **Who enters a group** is its `authorization` rules, a namespace and a ServiceAccount:
  anyone else gets 403; a missing, forged, expired or wrongly addressed token 401.
- **What a client may call** is its `mcpAuthorization` rules, in CEL. A tool no rule
  allows is neither listed nor callable (`unknown resource`).

| Client               | `studio`                                                                      | `home`     |
| -------------------- | ----------------------------------------------------------------------------- | ---------- |
| `mcp-client-founder` | all internal tools within scope, same remote tools as agents | every tool |
| `mcp-client-agents`  | OpenKnowledge 1.0.1, only `exec`, `properties`, `search`, `read_asset` and `links`. The virtual shell can move and remove files. OpenPanel analytics, Kaneo tasks, Paperclip task reads and comments without approvals or generic API access, Better Stack monitoring and incident reads plus acknowledge, resolve and comment, Cloudflare search and execute with read-only credentials. | none (403) |
| `studio-os` | Kaneo task lists and relations, Paperclip connection identity and agent list | none (403) |
| `studio-prober`      | `tools/list` alone                                                            | `tools/list` alone |

Production readers receive a rotating token with the `gateway-mcp` audience
from the [application policy](../../../policy/applications.yaml). The
gateway checks the namespace and ServiceAccount before evaluating exact
tool names. Project selection and field minimization happen in the private
application. This role has no write, approval or invocation tools. The
prober keeps a separate listing role.

This policy takes effect in stages. The application must deploy with a
chart that contains both sides of the network rule. Its next pod receives
the token. A healthy gateway probe proves that listing works for the
prober. Check each source in Studio OS to verify its own access.
The connection response includes the user and permission context. The
private reader selects only the company ID for the roster request.

## Boundaries

- **It is the only way to an MCP server.** Each upstream's MCP entry is
  `to: [agentgateway]` and left off every route (`except`). OpenKnowledge's `/mcp`
  answers 404 on the tailnet.
- **An MCP server never has a host of its own**: it is a path of `agentgateway`.
- It hosts no stdio server and brokers no OAuth to SaaS servers. Paperclip's agents use
  Paperclip's API natively.
- claude.ai's web connectors stay outside: every client runs on the tailnet.
- The UI edits nothing: the config is a read-only mount, so a save fails. A change is a
  pull request here.

## What was rejected

- **ToolHive** (trial of 2026-12-14, v0.79.1, installed in an isolated namespace then
  uninstalled): an operator, 14 CRDs and a proxy per server, and it refuses to set the
  `Host` a guarded server needs. The one thing it does better, hosting a stdio server,
  had a single candidate that is not needed.
- **Obot and ContextForge**: weighed in ADR-038 and set aside for the same weight
  against one static file.
- **Hashed API keys in the config** (the state before 2026-12-15): nothing expired, and
  a hash sat in git. ServiceAccount tokens expire and store nothing here.
- **`failClosed` groups**: one dead upstream would take every tool of its group down.

## What can go wrong

- **A rebuilt cluster signs with another key.** Rebuilt without
  `/var/lib/rancher/k3s/server/tls/service.key`, every client gets 401 until `jwks` in
  `upstream/policy.yaml` is replaced with `kubectl get --raw /openid/v1/jwks`. The spec
  under `specs/specs/policy/agentgateway` compares the committed key with the live one.
- **Changing the namespace changes the policy match.** Offline validation
  does not check whether a namespace still exists. The clients were minted
  again on 2026-12-16. The founder listed 19 tools and agents 14.
- **Tokens last one year.** Those minted in December 2026 expire in December 2027; an
  expired token is a plain 401, with nothing to warn before.
- **`failOpen` hides a dead upstream.** The prober requires a tool from
  each target in one authenticated listing. OpenKnowledge retains its direct check.
- **One Unix user reads both tokens.** Every client runs on the agent workstation
  as `jterrazz.ops`. The two identities distinguish callers in logs. The
  shared account can still access both credentials.
- **A literal dollar sign must be doubled**: agentgateway expands environment variables
  across the whole file.

## Not in code

### Clients

A client's token is minted on the agent workstation, where every client runs, by the
cluster's admin, straight into `~/.config/studio-mcp/keys.env` (0600, sourced by
`~/.zprofile`), never printed.

```sh
# invariant: run from this service directory. The policy owns the audience.
AUDIENCE=$(yq -er '.mcp.policies.jwtAuth.audiences[0]' upstream/policy.yaml)
# value: one line per client; a failed mint writes nothing.
mint() { T=$(ssh "${CLUSTER_SSH:?set the cluster Mac SSH destination}" "export PATH=\$HOME/.orbstack/bin:\$PATH; \
  orb -m studio-infrastructure sudo k3s kubectl -n ai-agentgateway create token $1 \
  --audience ${AUDIENCE:?missing policy audience} --duration 8760h </dev/null") && [ -n "$T" ] \
  && sed -i '' "/^$2=/d" ~/.config/studio-mcp/keys.env \
  && printf '%s=%s\n' "$2" "$T" >> ~/.config/studio-mcp/keys.env; unset T; }
mint mcp-client-founder MCP_TOKEN_FOUNDER
mint mcp-client-agents MCP_TOKEN_AGENTS
```

**The founder's Claude Code** (user scope):

```sh
claude mcp remove --scope user studio
claude mcp add --scope user --transport http studio https://agentgateway.internal.jterrazz.com/studio/mcp \
  --header 'Authorization: Bearer ${MCP_TOKEN_FOUNDER}'
```

**mcporter** (`~/.mcporter/mcporter.json`): the token stays a reference, resolved at run
time, so a generated CLI holds none.

```sh
npx mcporter config add studio https://agentgateway.internal.jterrazz.com/studio/mcp \
  --header 'Authorization=Bearer ${MCP_TOKEN_FOUNDER}' --scope home
npx mcporter list studio --status --json --exit-code   # counts.ok, and an exit code
npx mcporter call studio.openknowledge_search query="…"
```

**Paperclip's agents** (the `claude_local` adapter): a config file of their own, and the
adapter's extra arguments. Paperclip adds `--strict-mcp-config` when it injects servers
of its own, which drops the user scope: the file is what survives it.

```sh
cat > ~/.config/studio-mcp/agents.mcp.json <<'EOF'
{"mcpServers":{"studio":{"type":"http","url":"https://agentgateway.internal.jterrazz.com/studio/mcp","headers":{"Authorization":"Bearer ${MCP_TOKEN_AGENTS}"}}}}
EOF
chmod 600 ~/.config/studio-mcp/agents.mcp.json
```

Each agent's `adapterConfig.extraArgs` gains `--mcp-config` with that file's absolute
path, and `MCP_TOKEN_AGENTS` reaches its process because the runs source `keys.env`.

**Revoking** a client is removing its ServiceAccount from the group's `authorization`
rule: validation is offline, so deleting the ServiceAccount revokes nothing. A lost token
is a new one minted and the rule's name changed.

### Server credentials

`upstream/inactive.yaml` holds the servers whose credential does not exist yet, each with
its exact Infisical key and folder, where to create it and the narrowest scope that
works. Nothing mounts the file. Only the renewer mounts the Paperclip grant.

| Server                 | Key                             | Infisical folder                  | Scope                                                              |
| ---------------------- | ------------------------------- | --------------------------------- | ------------------------------------------------------------------ |
| openpanel | `OPENPANEL_MCP_TOKEN` | `/services/ai/agentgateway` | Root client for the founder, aggregate analytics for agents |
| betterstack | `BETTERSTACK_MCP_TOKEN` | `/services/ai/agentgateway` | team token with read and write access |
| cloudflare | `CLOUDFLARE_MCP_TOKEN` | `/services/ai/agentgateway` | account token, zone reads only |
| paperclip | `PAPERCLIP_MCP_OAUTH_JSON` | `/services/ai/agentgateway` | device grant for one company |
| kaneo                  | `KANEO_MCP_TOKEN`               | `/services/ai/agentgateway`       | project member with task editing rights |
| github                 | `GITHUB_MCP_TOKEN`              | `/services/ai/agentgateway`       | fine-grained token, chosen repositories; read, plus issues and pull requests write |
| grafana                | `GRAFANA_SERVICE_ACCOUNT_TOKEN` | `/services/telemetry/grafana-mcp` | a service account `mcp-grafana`, role Viewer; the server runs `--disable-write` |
| gmail, calendar, drive | `GOOGLE_ADC_JSON`               | `/services/ai/agentgateway`       | an `authorized_user` file with read-only scopes                    |

[Kaneo](https://kaneo.app/docs/core/integrations/mcp) needs user consent.
The [2.53.0 endpoint](https://github.com/usekaneo/kaneo/blob/v2.53.0/apps/api/src/mcp/index.ts)
accepts a bearer session and has no refresh grant. Its validation drops
`x-api-key`. The hourly `/api/auth/get-session` call uses the supported
[rolling session](https://better-auth.com/docs/concepts/session-management).
The expiry comes from the response. The gateway reaches `/api/mcp` internally.
The founder gets every tool the account can use. Agents can read project
and task context, create tasks and update tasks or their status. The
[exact list](upstream/policy.yaml) follows the
[2.53.0 registry](https://github.com/usekaneo/kaneo/blob/v2.53.0/packages/mcp/src/tools/register.ts).

Even listing needs a session. The prober checks for `kaneo_get_task`
through the gateway and never holds the Kaneo session.

For either renewal, only the founder runs the private helpers on the agents'
Mac. Set `INFISICAL_PROJECT_ID` to the infrastructure project ID from the
Infisical console. Sign in to Infisical Europe first. Never share a login
code or approve a connection on someone else's behalf.

### Check the studio catalogue

The service check verifies a subset. From the infrastructure root on the
tailnet, point `STUDIO_PROBER_ROOT` at a trusted, current Studio Prober clone.
The local probe uses its MCP handshake and listing code with both client
identities. It calls no tools. Keep the environment file private.

```bash
unit=src/kubernetes/services/ai/agentgateway
bun test "$unit/tests/catalogue.test.ts"
bun --env-file="$HOME/.config/studio-mcp/keys.env" "$unit/tests/catalogue.ts"
```

Require success for both clients. Check the per-target counts against the
previous listing. The founder must see every required tool. The agent list
must also match the generated allow-list exactly, even when totals agree.

### Studio targets

[OpenPanel 2.3.0](https://github.com/Openpanel-dev/openpanel/blob/v2.3.0/apps/public/content/docs/mcp/index.mdx)
serves MCP on the API workload. Use the MCP token from API Clients as a bearer.
Check for `openpanel_get_analytics_overview`, `betterstack_monitors` and
`cloudflare_search` in both client lists after deployment.

[Better Stack](https://betterstack.com/docs/mcp/tools/) serves the monitoring and
incident tools. The team listing provides acknowledge and resolve but omits
comment creation. The separate `betterstack-comments` target maps only
[create comment](https://betterstack.com/docs/uptime/api/create-a-new-comment/)
to a fixed POST using the same bearer. Listing checks the schema. It does
not post a test comment. Keep both client rules. Both remote servers see the
gateway as User-Agent. Forwarding a generic HTTP library name can cause a 403.
[Cloudflare](https://github.com/cloudflare/mcp) exposes a general API through
`execute`. Both clients rely on the same account token for read enforcement.
Check its All Domains policy for Read alone on DNS, Zone, Analytics, Firewall
Services and Zone WAF. Never reuse a DNS automation token.

[Paperclip](https://github.com/paperclipai/paperclip/blob/v2026.1214.0/server/src/services/public-mcp/oauth.ts)
requires founder consent. Keep the OAuth endpoints available for the browser.
Set its own forwarded hostname and origin on gateway requests. Paperclip
checks the forwarded hostname before its Service name.
A device grant supplies a client ID and rotating refresh token. Never send that
bundle as a bearer. The renewer holds a single writer lock. Every ten minutes
it marks the current grant spent before exchange, then commits the successor
by atomic rename and fsync before publishing the 15-minute bearer. Only the
access file is shared with the gateway. Both directories are private and
excluded from backup because restoring a spent token revokes the grant.

After a lost response or disk loss, issue a new client by running
`python3 ~/codex/founder/paperclip-mcp.py "$INFISICAL_PROJECT_ID"`
after signing in to Infisical Europe. A comment runs as the connected
person and may wake an agent. The agent rule excludes generic API calls,
connection management and approvals.

### Activate a server

Add a prefixed name to `requiredTools` and check both Mac clients.
A count alone can miss the loss of a target.

Activating one is a single pull request, after the key exists in Infisical:

1. explicitly grant the founder the reviewed target or its approved names. The entry leaves `upstream/inactive.yaml`, and its `rules` join its group's
   `mcpAuthorization` in `upstream/policy.yaml` (for `home`, the group itself first);
2. its key joins `secretFiles` in `manifest.yaml` (`/secrets/<KEY>: <KEY>`), unless the
   server holds it;
3. what its `manifest:` line says: a `consumes`, the new unit for Grafana's server;
4. `make generate`, then `make check`, which holds the three files to the tree.

For a local target add its name and policies to the studio targets in
`upstream/policy.yaml`. The generator adds the address from the Record.
For an external target include the full HTTPS URL as `mcp.host`. The
Google servers were proven against a fake token endpoint only: try one call by hand
before creating the key.

### The UI

`https://agentgateway.internal.jterrazz.com/ui`. The htpasswd entry for the admin
login is `UI_HTPASSWD` in Infisical `/services/ai/agentgateway`, mounted as a file; the
clear password is `UI_PASSWORD` in `~/.config/studio-mcp/keys.env` on the
agent workstation (0600). Only the htpasswd line belongs in Infisical. The UI shows the groups,
their servers and policies, the raw config and a tool playground.

### Operations

```bash
kubectl logs -n ai-agentgateway deploy/agentgateway --tail=50     # one line per request, with `client`
kubectl port-forward -n ai-agentgateway deploy/agentgateway 15000  # the admin port: config_dump, never exposed
```

- **Upgrade**: bump the tag, then validate with the pinned binary and every file under
  `/secrets/` present: `agentgateway -f config.yaml --validate-only`.
- **Metrics** on port 15020 (scraped): `agentgateway_requests_total{reason}` and
  `agentgateway_mcp_requests_total{server, resource}`, each with `client`, the
  ServiceAccount, refusals included. Who called what is read there, never guessed.
- A hostname target is sent its own name as `Host`: a server that guards its Host must
  accept its own Service name (OpenKnowledge does, through `OK_BIND`).

## Alerts

An internal tool: the founder and the agents are its only users and notice an outage by
using it, so nothing here is critical. The alert spares the diagnosis, not the discovery.

### gateway-answers

Why: `/health` is a direct response of the gateway's own config, so a failure means the listener is down or the file did not load, and every agent has lost every tool. A warning: internal users only.

Respond: read the pod's log for the rejected config line, then compare the mounted
revision with the last deploy. Recovered when `/health` answers and a permitted
`tools/list` returns, without calling a tool.

### config-synchronized

Why: explains a gateway that answers but serves an old catalogue: the metric says whether the file on disk is the one loaded.

Respond: restart the Deployment if the mount changed and the metric stays at zero; brief
absences during a rollout are expected.

### studio-tools

Why: a healthy gateway can silently drop a server. One authenticated listing must include every required name, including the three incident actions.

Respond: compare the founder and agent listings with the policy, then check the missing target and its credentials. For an ambiguous Paperclip exchange the founder must issue a new client grant.

### agentgateway-kaneo-expiry

Why: the Kaneo session has at most 48 hours left or the renewer stopped reporting.

Respond: check the renewer and Kaneo availability. If the session no longer rolls, run `infisical login --domain=https://eu.infisical.com/api && python3 ~/codex/founder/kaneo-mcp.py "$INFISICAL_PROJECT_ID"` on the Mac and confirm the expiry moves forward.
