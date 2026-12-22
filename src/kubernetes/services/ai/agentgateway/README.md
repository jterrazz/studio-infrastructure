# agentgateway

The one door between AI agents and their tools. A tool server speaks MCP, the
Model Context Protocol; every client reaches every such server through this
gateway, which decides who may call what and keeps the servers' credentials.

It is private, at `https://agentgateway.internal.jterrazz.com`. The software is
[agentgateway](https://agentgateway.dev), an Apache-2.0 project of the Linux
Foundation: one Rust binary, with no database and no client session.

## Why it is here

Tool servers are scattered across units and vendors, and some check nobody's
identity: OpenKnowledge's own server writes, deletes and imports for anyone who
reaches it. One door gives three things:

- **One place that says what each agent can reach**, reviewed in a pull request.
- **One identity per client**, instead of a shared password.
- **Server credentials that no client ever sees.**

The concept is [Gateways](../README.md#the-tool-door).
The decision is
[ADR-038](../../../../../docs/decisions/038-agentgateway-is-the-one-mcp-door-and-a-client-is-a-serviceaccount.md).

## How it works

```mermaid
flowchart LR
  C["Clients<br/>founder, agents, Studio OS, prober"] -->|"ServiceAccount token<br/>/studio/mcp"| G["agentgateway"]
  G --> I["In the cluster<br/>openknowledge, openpanel,<br/>kaneo, paperclip"]
  G --> R["Remote<br/>betterstack, cloudflare"]
  N["renew"] -->|"fresh Paperclip token"| G
  N -->|"keeps two logins alive"| I
```

Two workloads run:

- `agentgateway` is the door itself.
- `renew` is a small script that keeps two logins alive. It extends the Kaneo
  session every hour, replaces the Paperclip token about every ten minutes, and
  publishes the time the Kaneo session has left.

The gateway's configuration comes from two sides:

1. **A unit declares that it serves MCP**: an `exposes` entry with `kind: mcp`
   and `to: [agentgateway]`. That is all it knows.
2. **The policy is written by hand** in `upstream/policy.yaml`: the groups, who
   enters each, and which tools each client may call.
3. **`make generate` joins the two** into `generated/config.yaml`, which the pod
   mounts read-only. The addresses of cluster servers come from the catalog; a
   remote server's address is in the policy.

A client then presents its token. The gateway checks it offline, against the
cluster's public key written in the configuration. It never calls the API server
and never passes the client's token on to a tool server.

### The catalogue

- **A group** is a path, such as `/studio/mcp`, and the servers behind it. The
  client sees them as one server, with each tool prefixed by its server's name:
  `openknowledge_search`.
- **Entering a group** depends on its `authorization` rules, which name a
  namespace and a ServiceAccount. Anyone else gets 403. A missing, forged,
  expired or misaddressed token gets 401.
- **Calling a tool** depends on the `mcpAuthorization` rules. A tool that no
  rule allows is neither listed nor callable (`unknown resource`).

| Client | What it may do in `studio` |
| --- | --- |
| `mcp-client-founder` | every tool of the four cluster servers, and the same remote tools as the agents |
| `mcp-client-agents` | an allow list by exact tool name, below |
| `studio-os` | read Kaneo task lists and relations; in Paperclip the connection, pending approvals, tasks, agents and projects; in OpenPanel `get_analytics_overview` alone |
| `studio-prober` | list the tools, and call none |

The agents' list, exact in [the policy](upstream/policy.yaml), covers:

- **OpenKnowledge**: `exec`, `properties`, `search`, `read_asset` and `links`.
  `exec` is a virtual shell that can also move and remove files.
- **OpenPanel**: analytics reads.
- **Kaneo**: read projects and tasks, create and update tasks.
- **Paperclip**: search and read tasks, list agents, comment. No approval, no
  connection management, no generic API call.
- **Better Stack**: read monitors and incidents; acknowledge, resolve and
  comment on an incident.
- **Cloudflare**: `search` and `execute`, with a read-only token.

A second group, `home`, is meant for the founder's mail, calendar and files. It
is not served: none of its servers has a credential yet, and an empty group
answers 500. It waits in `upstream/inactive.yaml`.

### Clients inside the cluster

Studio OS and the prober run in the cluster, so nobody mints their token. The
`gateway-mcp` grant in [the application policy](../../../policy/applications.yaml)
mounts one in their pod, valid for one hour and rotated.

After such a grant changes, the application must deploy with a chart that opens
its side of the network, and its next pod receives the token. A green prober
check proves only the prober's access. Check each source in Studio OS to prove
its own.

Paperclip's connection response includes the user and their permissions. Studio
OS keeps only the company ID, for its approval and task requests. Task search
returns the identifiers of agents and projects; the two lists give their names.

### The SigNews route

Studio OS shows what SigNews published, and has no internet access.
`/signews/articles` is a plain HTTP route to the public list at
`https://signews.jterrazz.com/api/articles`, not an MCP server.

- **The caller** sends the token it already uses for `/studio/mcp`. Only
  `studio-os` of `studio-os-prod` is admitted. Any other client gets 403; a
  missing or invalid token gets 401.
- **The gateway** drops that token and sends no credential: the list is public.
- **Only `GET /signews/articles` passes**, with any query. Any other method, or
  path under `/signews`, gets 403 and never reaches SigNews. That includes a
  single article, `/signews/articles/<id>`.

### The GitHub route

Studio OS follows a run to its deployment and pull requests, and has no internet
access. `/github` is a plain HTTP route to `api.github.com`, not an MCP server.
It waits in `upstream/inactive.yaml` until its token exists, and until then the
gateway serves nothing there.

- **The caller** sends the token it already uses for `/studio/mcp`. Only
  `studio-os` of `studio-os-prod` is admitted. The founder, the agents and the
  prober get 403; a missing or invalid token gets 401.
- **The gateway** drops that token and sends `GITHUB_READ_TOKEN`, which the
  caller never sees.
- **Only `GET` passes**, under `/github/repos/jterrazz/<repository>/`, with any
  query. Any other method or path gets 403 and never reaches GitHub.

| Path after the repository | Reads |
| --- | --- |
| `actions/runs`, `actions/runs/<id>`, `actions/runs/<id>/jobs` | runs and their jobs |
| `actions/workflows/<file>/runs` | the runs of one workflow |
| `actions/jobs/<id>` | one job, without its log |
| `deployments`, `deployments/<id>`, `deployments/<id>/statuses` | deployments and their statuses |
| `commits`, `commits/<ref>`, `commits/<ref>/pulls` | commits and their pull requests |

- **Some names are refused**: a repository or ref that starts with a dot, and a
  ref that holds a slash.
- **Page with `page=`.** GitHub's `Link` headers, and its redirect for a renamed
  repository, name `api.github.com`, which the caller cannot reach.
- **A commit includes its diff.** The token's repository list therefore decides
  whose code Studio OS can see.

## Boundaries

- **It is the only way to a server of the catalogue.** Each cluster server's MCP
  path is left off its web route (`except`). On the tailnet, OpenKnowledge's
  `/mcp` answers 404.
- **A server never gets a host of its own here.** It joins a group's path.
- **It hosts no stdio server** (one that runs as a local process), and it does
  not broker logins to vendors' servers.
- **Clients are on the tailnet or in the cluster.** claude.ai's web connectors
  call from the internet, so they stay outside.
- **The UI changes nothing.** The configuration is mounted read-only, so a save
  fails. A change is a pull request.

## What was rejected

- **ToolHive**, tried on 2026-12-14. It brought an operator, 14 resource types
  and a proxy per server, and could not set the `Host` that a guarded server
  needs. It hosts stdio servers better, but the only candidate was not needed.
- **Obot and ContextForge.** The same weight, against one static file.
- **Hashed API keys in the configuration**, used until 2026-12-15. Nothing
  expired, and a hash sat in git.
- **Failing a whole group with one server** (`failClosed`). One dead server
  would take every tool down.

## What can go wrong

- **A rebuilt cluster signs with another key**, unless
  `/var/lib/rancher/k3s/server/tls/service.key` was restored. Every client then
  gets 401. Replace `jwks` in `upstream/policy.yaml` with the output of
  `kubectl get --raw /openid/v1/jwks`. A test in
  `specs/specs/policy/agentgateway` compares the two.
- **A renamed namespace locks its clients out.** The rules name namespaces, and
  offline validation does not notice that one no longer exists.
- **A minted token lasts one year.** Those of December 2026 expire in December
  2027. The only sign is a 401; nothing warns before.
- **A dead server disappears without an error** (`failOpen`). The `studio-tools`
  check exists for this: it requires a known tool of each target.
- **One Unix account reads both clients' tokens.** Every client on the agent
  workstation runs as `jterrazz.ops`. The two identities separate callers in the
  logs; they do not isolate them.
- **A dollar sign must be doubled** in the policy. agentgateway expands
  environment variables across the whole file.

## Not in code

### Clients

The founder's and the agents' tokens are minted by the cluster's administrator,
on the founder's Mac, where these clients run. They go straight into
`~/.config/studio-mcp/keys.env` (mode 0600, sourced by `~/.zprofile`) and are
never printed.

**1. Mint the tokens**, from this folder:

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

**2. Connect the founder's Claude Code**, in its user scope:

```sh
claude mcp remove --scope user studio
claude mcp add --scope user --transport http studio https://agentgateway.internal.jterrazz.com/studio/mcp \
  --header 'Authorization: Bearer ${MCP_TOKEN_FOUNDER}'
```

**3. Connect mcporter**, a command-line MCP client. `~/.mcporter/mcporter.json`
keeps a reference to the token, resolved when it runs:

```sh
npx mcporter config add studio https://agentgateway.internal.jterrazz.com/studio/mcp \
  --header 'Authorization=Bearer ${MCP_TOKEN_FOUNDER}' --scope home
npx mcporter list studio --status --json --exit-code   # counts.ok, and an exit code
npx mcporter call studio.openknowledge_search query="…"
```

**Paperclip's agents are not clients.** They run in a VM with no route to this
gateway ([The agent workstation](../paperclip/README.md#the-agent-workstation)).

**To revoke a client**, remove its ServiceAccount from the group's
`authorization` rule. Deleting the ServiceAccount revokes nothing, because
validation is offline. If a token is lost, mint one for a new client name and
replace the old name in the rules.

### Server credentials

Each credential is one key in Infisical. The first five are in use. The others
wait: `upstream/inactive.yaml` says where to create each and with which rights,
and nothing mounts that file.

| Server | Key | Rights |
| --- | --- | --- |
| openpanel | `OPENPANEL_MCP_TOKEN` | a root client; the gateway limits agents to analytics reads |
| betterstack | `BETTERSTACK_MCP_TOKEN` | a team token that reads and writes; the gateway narrows it to the tools above |
| cloudflare | `CLOUDFLARE_MCP_TOKEN` | an account token, zone reads only |
| paperclip | `PAPERCLIP_MCP_OAUTH_JSON` | a device grant for one company; only `renew` mounts it |
| kaneo | `KANEO_MCP_TOKEN` | the session of a project member who may edit tasks |
| github-rest, a route | `GITHUB_READ_TOKEN` | a fine-grained token on the repositories Studio OS lists: read on Actions, Contents, Deployments and Pull requests |
| github | `GITHUB_MCP_TOKEN` | a fine-grained token on chosen repositories: read, plus write on issues and pull requests |
| grafana | `GRAFANA_SERVICE_ACCOUNT_TOKEN` | a service account `mcp-grafana`, role Viewer; its server also runs `--disable-write` |
| gmail, calendar, drive | `GOOGLE_ADC_JSON` | an `authorized_user` file with read-only scopes |

They live in `/services/ai/agentgateway`, except Grafana's: its server will hold
it, in `/services/telemetry/grafana-mcp`.

**The founder alone renews the Kaneo and Paperclip logins**, with private
scripts on the founder's Mac. Sign in to Infisical Europe first, and set
`INFISICAL_PROJECT_ID` to the infrastructure project's ID from the Infisical
console. Never share a login code or approve a connection for someone else.

### Studio targets

What each server needs that its address does not say.

**[Kaneo](https://kaneo.app/docs/core/integrations/mcp)** accepts only a user's
session as a bearer. Its
[MCP endpoint](https://github.com/usekaneo/kaneo/blob/v2.53.0/apps/api/src/mcp/index.ts)
has no refresh grant and drops `x-api-key`, so `renew` calls
`/api/auth/get-session` every hour to extend the
[rolling session](https://better-auth.com/docs/concepts/session-management). Even
listing its tools needs that session. The agents' tool names follow
[its registry](https://github.com/usekaneo/kaneo/blob/v2.53.0/packages/mcp/src/tools/register.ts).

**[Paperclip](https://github.com/paperclipai/paperclip/blob/v2026.1214.0/server/src/services/public-mcp/oauth.ts)**
needs the founder's consent in a browser, so its OAuth endpoints stay on its web
route. It checks the forwarded hostname before `Host`, so the policy sets that
hostname and the origin. A comment runs as the connected person and may wake an
agent.

Its grant is a client ID and a refresh token that works once. Never send that
bundle as a bearer. `renew` handles it in this order:

1. take the only writer's lock;
2. mark the current grant spent, before the exchange;
3. exchange it, then save its successor with an atomic rename;
4. publish the 15-minute access token, the only file the gateway sees.

Replaying a spent token revokes the grant. Both directories are therefore left
out of the backup. After a lost response or a lost disk, sign in to Infisical
Europe and issue a new client:

```sh
python3 ~/codex/founder/paperclip-mcp.py "$INFISICAL_PROJECT_ID"
```

**[OpenPanel](https://github.com/Openpanel-dev/openpanel/blob/v2.3.0/apps/public/content/docs/mcp/index.mdx)**
serves MCP from its API workload. Its bearer is the MCP token shown under API
Clients. That client covers every project, so each call must name its
`projectId`. The policy limits the tools a client calls, not the projects it
reads.

**[Better Stack](https://betterstack.com/docs/mcp/tools/)** lists its incident
tools without one that writes a comment. A second target,
`betterstack-comments`, maps only
[that operation](https://betterstack.com/docs/uptime/api/create-a-new-comment/)
to a fixed POST with the same token. The check verifies that the tool is listed;
it posts nothing.

**[Cloudflare](https://github.com/cloudflare/mcp)** exposes its whole API through
`execute`. Only the token keeps it read-only. Its All Domains policy must hold
Read alone, on DNS, Zone, Analytics, Firewall Services and Zone WAF. Never reuse
the token that automates DNS.

Both remote vendors see the gateway as the `User-Agent`. The name of a generic
HTTP library can be refused with a 403.

### Activate a server

[Expose an MCP server](#expose-an-mcp-server) covers a new
server. For one that waits in `upstream/inactive.yaml`, once its key exists in
Infisical, open a single pull request:

1. Move its `target` and `rules` into its group in `upstream/policy.yaml`. For
   `home`, add the group itself first. A cluster server needs only its name and
   policies there, since the generator adds the address.
2. Add a rule that grants the founder the reviewed server or tool names.
3. Mount its key with `secretFiles` in `manifest.yaml`, unless the server holds
   it itself.
4. Apply what its `manifest:` line says: a `consumes`, or a new unit for Grafana.
5. Add one of its tools, with its prefix, to `requiredTools`.
6. Delete its entry from `upstream/inactive.yaml`.
7. Run `make generate`, then `make check`.

A plain HTTP route follows the steps written above `routes` in that file. It joins
`routes` in the policy with the door's `jwtAuth`, and its key joins `secretFiles`.

The three Google servers were proven against a fake token endpoint only. Try one
real call by hand before creating their key.

### Check who may do what

`tests/authorization.py` calls the Paperclip and OpenPanel tools as every client,
and each HTTP route, waiting or active. It starts the pinned image with the committed rules, a disposable
signing key and fake upstreams, without a network. It needs Docker and runs under
`make test`.

### Check the studio catalogue

The `studio-tools` check verifies one tool per server. This one compares both
clients' full lists with the policy, and calls no tool. It needs the tailnet, a
trusted and current clone of Studio Prober in `STUDIO_PROBER_ROOT`, and the
private `keys.env`. From the repository root:

```bash
unit=src/kubernetes/services/ai/agentgateway
bun test "$unit/tests/catalogue.test.ts"
bun --env-file="$HOME/.config/studio-mcp/keys.env" "$unit/tests/catalogue.ts"
```

Both clients must succeed. The founder must see every required tool, and the
agents' list must match the generated allow list exactly. Compare the counts per
server with the previous run: an equal total can hide a lost server.

### The UI

`https://agentgateway.internal.jterrazz.com/ui` shows the groups, their servers
and policies, the raw configuration and a tool playground.

Its login is `admin`. Infisical holds only the htpasswd line, `UI_HTPASSWD` in
`/services/ai/agentgateway`, mounted as a file. The clear password is
`UI_PASSWORD` in `~/.config/studio-mcp/keys.env` on the founder's Mac.

### Operations

```bash
kubectl logs -n ai-agentgateway deploy/agentgateway --tail=50     # one line per request, with `client`
kubectl port-forward -n ai-agentgateway deploy/agentgateway 15000  # the admin port: config_dump, never exposed
```

- **Who called what** is in the metrics, on port 15020:
  `agentgateway_requests_total{reason}` and
  `agentgateway_mcp_requests_total{server, resource}`. Each carries `client`, the
  ServiceAccount, refusals included.
- **To upgrade**, change the image tag and digest, then validate with that
  binary and every file under `/secrets/` present:
  `agentgateway -f config.yaml --validate-only`.
- **A server is called by its own Service name** in `Host`. If it accepts only
  another name, the policy or the server's own front door must rewrite it.

## Expose an MCP server

How to give the agents a new tool server. The unit says it serves MCP, the policy says who may call what, and the
addresses between the two are generated.

Two kinds of server can join: **a service of this repository**, and **a remote
server** with an HTTPS address. An application's server cannot yet, because the
generator reads only the services' manifests.

Never reach a server around the gateway. The door is worth something only if
nothing goes past it.

### 1. The unit declares it

For a service of this repository:

```yaml
connections:
  exposes:
    - name: mcp
      kind: mcp
      path: /mcp
      to: [agentgateway]
```

This opens the port to the gateway alone and adds a free check, which lists the
tools and never calls one. Three cases need care:

- **The unit also has a web route.** Leave the MCP path off it with
  `except: [/mcp]`. Otherwise the private network could go around the gateway.
- **The server refuses anyone without a credential.** Add `smoke: false`. The prober
  holds no credential of a unit, so its check would always fail.
- **The server checks its `Host` header.** Make it accept
  `<service>.<namespace>.svc.cluster.local`, the only name the gateway sends.

For a remote server, skip this step and write its address in step 2.

### 2. The gateway admits it

In this folder:

1. **Sign the flow.** In `manifest.yaml`, add the service to
   `connections.consumes`. A remote server needs nothing here.
2. **Name the target.** In `upstream/policy.yaml`, add it to the group's targets. A
   remote server gives its address there, as `mcp.host`.
3. **Say who may call it.** Add an `mcpAuthorization` rule for each client that
   needs it, the founder's included. A tool that no rule allows is neither listed
   nor callable. For the agents, list the exact names of the tools.
4. **Watch it.** In `manifest.yaml`, add one stable tool of the server to the
   `requiredTools` of the `studio-tools` check. The gateway drops a dead server
   without an error, and this is what notices.
5. **Give it its credential**, if it needs one. The founder stores it in Infisical,
   under `/services/ai/agentgateway`. Mount it with `secretFiles` and name the file
   in `backendAuth`. A client never sees it.

If the credential does not exist yet, describe the whole server in
`upstream/inactive.yaml` instead: target, rules, key, where to create it, narrowest
rights. It moves to the policy the day the key exists.

A literal `$` is written twice in the policy file, because the gateway expands
variables there.

### 3. Regenerate

A service's new entry changes the catalog, so raise the chart's version first
([Develop](../../../../../docs/guides/develop.md#before-you-commit)).

```bash
make generate    # the catalog, then the gateway's config
make check       # the declarations, the policy and the inactive list agree
```

### Prove it

After the deploy:

- the founder's client lists the new tools, prefixed by their server:
  `openknowledge_search`;
- the agents' client lists only what its rule names;
- a request without a token gets 401;
- the `studio-tools` check is green in Studio OS.

### If it goes wrong

| Symptom | Cause | Gesture |
| --- | --- | --- |
| A client gets 401 | its token is missing, expired, for another audience, or from before a cluster rebuild | mint one, [as above](#clients) |
| A client gets 403 | it may not enter the group | add it to the group's `authorization` rules |
| A tool is missing | no rule allows it | add its exact name |
| All of a server's tools vanish, without an error | the server is down | look at the unit's own checks |
| The server answers 403 or `invalid host` | it refuses the gateway's `Host` | step 1 |
| A group answers 500 | it has no active server | keep the group in `inactive.yaml` |

## Alerts

Only the founder and the agents use this gateway, and they notice an outage by
using it. So every alert here is a warning: it saves the diagnosis.

### gateway-answers

Why: every agent has lost every tool. The gateway answers `/health` by itself, so a failure means that it is down or that it refused its configuration.

Respond: read the pod's log for the rejected configuration line, and compare the
mounted revision with the last deploy. Recovered when `/health` answers and a
client can list its tools again.

### config-synchronized

Why: agents may be working with an old catalogue. The gateway answers, but the configuration it loaded is not the file on its disk, so a permission added or removed is not in force.

Respond: wait for a rollout in progress to finish. If the metric stays at zero,
restart the Deployment. Recovered when it returns to one.

### studio-tools

Why: agents have silently lost a server. The gateway drops a dead one without an error, so this check lists the tools and requires a known one from each server, including the three incident actions.

Respond: find the missing prefix, then check that server and its credential. If
an exchange with Paperclip was interrupted, the founder must
[issue a new client](#studio-targets). Recovered when every required tool is
listed.

### agentgateway-kaneo-expiry

Why: the founder and the agents will lose access to Kaneo's tasks within 48 hours, or the workload that renews the session has stopped reporting.

Respond: check that `renew` runs and that Kaneo answers. If the session no longer
extends, the founder runs `infisical login --domain=https://eu.infisical.com/api && python3 ~/codex/founder/kaneo-mcp.py "$INFISICAL_PROJECT_ID"`
on the founder's Mac. Recovered when the time left goes up.
