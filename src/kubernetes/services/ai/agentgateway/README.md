# agentgateway

One address where AI assistants find every tool: the knowledge base, analytics, tasks, monitoring. It decides who
may call what, and holds the tools' credentials so that no assistant ever sees them.

It is private, at `https://agentgateway.internal.jterrazz.com`. The software is
[agentgateway](https://agentgateway.dev), a single program with no database.

## Why it is here

Tools that speak MCP, the Model Context Protocol, are scattered across units and vendors, each with its own login. One
door gives one reviewed list of what each client can reach, and one identity per client instead of a shared password.

## How it works

```text
 Assistants, Studio OS, prober
          │  a token each
   ┌──────┴───────┐
   │ agentgateway │◄── renew
   └──┬────────┬──┘   keeps two
      │        │      logins alive
  in the     remote
  cluster    vendors
```

1. **A unit says it offers tools**, with `kind: mcp` and `to: [agentgateway]` in its manifest.
2. **The policy says who may call them**, in `upstream/policy.yaml`, written by hand.
3. **`make generate` joins the two** into `generated/config.yaml`, which the pod reads and cannot change.

A client sees one server, `/studio/mcp`, whose tools carry their origin in their name: `openknowledge_search`. The
gateway checks the client's token by itself, against the cluster's public key, and never passes it on.

### Who may do what

| Client | In `studio` |
| --- | --- |
| the maintainer's personal assistant | every tool of the four cluster servers, and the same remote tools as the agents |
| the agents' client | an exact list of names: search and edit knowledge, read analytics, work on tasks, answer an incident, read Cloudflare |
| Studio OS | read tasks, their relations, pending approvals, agents and projects |
| the prober | list the tools, and call none |

[The policy](upstream/policy.yaml) holds the exact names. [Paperclip's agents](../paperclip/README.md) are not
clients: they have no route to this gateway.

Studio OS and the prober run in the cluster. A [grant](../../../policy/README.md) mounts a token in their pod, valid for
an hour.

### The SigNews route

Studio OS has no internet access, so the gateway also serves plain HTTP routes for it. `/signews/articles` reads the
public list of articles. Only Studio OS is admitted, only `GET` on that exact path passes, and the caller's token is
dropped.

### The GitHub route

`/github` will let Studio OS follow a run to its deployment and its pull requests, and read the known flaws of its
projects, under the same rules. It waits in
`upstream/inactive.yaml` for its token, `GITHUB_READ_TOKEN`, and serves nothing until then. That file holds the paths it
admits.

- **Page with `page=`.** GitHub's own links name `api.github.com`, which the caller cannot reach. Dependabot alerts and
  advisories have no page number: take `after=` from the link, and send it to this route.
- **Of a repository's files, only a `bun.lock` passes.** GitHub's alerts see only the direct packages of that file, so
  Studio OS reads it and asks `/github/advisories`, a public list.
- **A commit includes its diff**, so the token's list of repositories decides whose code Studio OS can see.

### The GitGuardian route

`/gitguardian` will let Studio OS read the exposed keys, resolve, ignore or reopen one, add a note, and send a text to be
searched for keys. It waits in `upstream/inactive.yaml` for its token, `GITGUARDIAN_TOKEN`. That file holds the paths it
admits.

- **Sharing, assigning, deleting, members and tokens are refused**, even if the token had the right.
- **GitGuardian shows every change under the name of the token's owner.** Its scopes are `scan`, `incidents:read` and
  `incidents:write`.
- **A scan sends its text out of the cluster**, to GitGuardian.

- **Page with `cursor=`**, taken from the link, for the same reason.
- **The address is that of the United States.** An account in Europe needs `api.eu1.gitguardian.com`.

## Its limits

- **It is the only way to these tools.** A tool's web address leaves its MCP path out.
- **It runs no tool itself**, so a server that only works as a local process cannot join.
- **Clients are on the private network or in the cluster.** Assistants that call from the internet stay outside.
- **Its web page changes nothing.** A change is a pull request.
- **The group `home`**, for personal mail, calendar and files, waits for its credentials.

## Expose an MCP server

Give assistants a new tool server. It can be a service of this repository, or a remote server with an HTTPS address.
An application's cannot join yet, because the generator reads only the services' manifests.

### 1. The unit declares it

For a remote server, go to step 2.

```yaml
connections:
  exposes:
    - name: mcp
      kind: mcp
      path: /mcp
      to: [agentgateway]
```

This opens the port to the gateway alone, and adds a free check that lists the tools. Three cases need care:

| If the server | Then |
| --- | --- |
| also has a web address | leave the MCP path off it, `except: [/mcp]`, or the private network goes around the gateway |
| refuses anyone without a credential | add `smoke: false`, because the prober holds none |
| checks the `Host` header | make it accept `<service>.<namespace>.svc.cluster.local`, the only name the gateway sends |

### 2. The gateway admits it

1. **Open this side.** Add the service to `connections.consumes` in `manifest.yaml`. Not for a remote server.
2. **Name the target** in `upstream/policy.yaml`. A remote server gives its address there, as `mcp.host`.
3. **Say who may call it**: one `mcpAuthorization` rule per client, the personal assistant included. For the agents, list exact
   tool names.
4. **Watch it.** Add one stable tool to `requiredTools` of the `studio-tools` check. The gateway drops a dead server
   without an error, and only this notices.
5. **Give it its credential**, if it needs one. The maintainer stores it in Infisical, under
   `/services/ai/agentgateway`. Mount it with `secretFiles` and name the file in `backendAuth`.

In the policy, write a literal `$` twice, because the gateway expands variables there.

### 3. Regenerate

A service's new entry changes the catalog, so [raise the chart's version](../../../charts/manifest/README.md#versions)
first.

```bash
make generate    # the catalog, then the gateway's config
make check       # the manifests, the policy and the waiting list agree
```

To try every client against every rule, with fake servers and no network, run `tests/authorization.py`. It needs Docker.

After the deploy, the personal assistant lists the new tools, the agents' lists only what its rule names, a request
without a token gets 401, and `studio-tools` is green.

### Activate a server

A server that has no credential yet waits in `upstream/inactive.yaml`, with its rules, its key, where to create that key
and the narrowest rights. Nothing reads that file. Once the key exists, one pull request activates it:

1. Move its `target` and `rules` into its group in `upstream/policy.yaml`. For `home`, add the group first.
2. Add a rule that lets the personal assistant use it.
3. Mount its key with `secretFiles` in `manifest.yaml`, unless the server holds it itself.
4. Do what its `manifest:` line says: a `consumes`, or a new unit.
5. Add one of its tools to `requiredTools`, then delete its entry from `upstream/inactive.yaml`.
6. [Regenerate](#3-regenerate).

A plain HTTP route follows the steps written above `routes` in that file. The three Google servers were tried against a
fake login only, so make one real call by hand first.

### If it goes wrong

| Symptom | Cause | What to do |
| --- | --- | --- |
| A client gets 401 | its token is missing, expired, or older than a cluster rebuild | [create a new one](#clients) |
| A client gets 403 | it may not enter the group | add it to the group's `authorization` rules |
| A tool is missing | no rule allows it | add its exact name |
| All of a server's tools vanish | the server is down | read that unit's own checks |
| The server answers 403 or `invalid host` | it refuses the gateway's `Host` | step 1 |
| A group answers 500 | it has no active server | keep the group in `inactive.yaml` |

## What can go wrong

- **A rebuilt cluster signs with another key**, and every client gets 401, unless
  `/var/lib/rancher/k3s/server/tls/service.key` was restored. Replace `jwks` in `upstream/policy.yaml` with the
  output of `kubectl get --raw /openid/v1/jwks`. A live test compares the two.
- **A renamed namespace locks its clients out.** The rules name namespaces, and `make check` cannot see that one is
  gone.
- **A client's token expires after a year, and nothing warns before.** The only sign is a 401. Write the date down.
- **Green for the prober is not green for Studio OS**, since each has its own access. After a change to its grant,
  deploy Studio OS again, then look at each source there.

## Not in code

### Clients

The cluster's administrator creates a token for a client outside the cluster. It goes straight into a private file on
the client's machine. Run this from the unit's folder:

```bash
AUDIENCE=$(yq -er '.mcp.policies.jwtAuth.audiences[0]' upstream/policy.yaml)
umask 077   # the token goes to a file, never to the screen
kubectl -n ai-agentgateway create token <client> \
  --audience "${AUDIENCE:?}" --duration 8760h > "${TOKEN_FILE:?}"
```

**To revoke a client**, remove its ServiceAccount from the group's `authorization` rule. Deleting the ServiceAccount
revokes nothing, because the gateway does not ask the cluster. If a token is lost, create one under a new client name
and replace the old name in the rules.

### Studio targets

Every credential is a key of `/services/ai/agentgateway` in Infisical. What each server needs beyond that:

| Server | Its credential | Worth knowing |
| --- | --- | --- |
| OpenPanel | the MCP token shown under API Clients | served by its API workload |
| Better Stack | a team token | like Cloudflare, it can refuse a generic `User-Agent`, so the gateway sends its own. It lists no tool to comment, so `betterstack-comments` maps one fixed call |
| Cloudflare | an account token with Read alone, on DNS, Zone, Analytics, Firewall Services and Zone WAF | `execute` reaches its whole API, so only the token keeps it read-only. Never reuse the one that automates DNS |
| Kaneo | a user's session | it has no renewal of its own, so `renew` extends it every hour |
| Paperclip | a one-time login grant for one company | `renew` replaces its access about every ten minutes. A comment runs as the connected person and may wake an agent |

**Paperclip's grant works once.** `renew` marks it spent, exchanges it, then saves its successor. Using a spent one
again revokes everything, so both of its directories are left out of the backups.

**After a restore, a lost disk or an interrupted exchange**, consent must be given again: a new client, approved in
the browser and stored in Infisical. Only the maintainer does this, and renews the Paperclip and Kaneo logins. Never share a login code
or approve a connection for someone else.

### Operations

```bash
kubectl logs -n ai-agentgateway deploy/agentgateway --tail=50      # one line per request, with its client
kubectl port-forward -n ai-agentgateway deploy/agentgateway 15000  # the admin port, never exposed
```

- **Who called what** is in the metrics `agentgateway_requests_total` and `agentgateway_mcp_requests_total`, refusals
  included.
- **To compare each client's full list with the policy**, run `tests/catalogue.ts`. Compare the counts per server: an
  equal total can hide a lost one.
- **To upgrade**, change the image's tag and digest, then run that version with `--validate-only` on the
  configuration, every file of `/secrets/` present.

## What was rejected

ToolHive needed an operator and a proxy per server, and Obot and ContextForge weighed as much. Keys written in the
configuration never expired
([ADR-038](../../../../../docs/decisions/038-agentgateway-is-the-one-mcp-door-and-a-client-is-a-serviceaccount.md)).

## Alerts

Only one person and the assistants use this gateway, and they notice an outage by using it. So every alert is a
warning: it saves the diagnosis.

### gateway-answers

Why: every assistant has lost every tool. The gateway answers `/health` by itself, so a failure means that it is down or that it refused its configuration.

Respond: read the pod's log for the rejected configuration line, and compare the
mounted revision with the last deploy. Recovered when `/health` answers and a
client can list its tools again.

### config-synchronized

Why: assistants may be working with an old list of tools. The gateway answers, but the configuration it loaded is not the file on its disk, so a permission added or removed is not in force.

Respond: wait for a rollout in progress to finish. If the metric stays at zero,
restart the Deployment. Recovered when it returns to one.

### studio-tools

Why: assistants have silently lost a server. The gateway drops a dead one without an error, so this check lists the tools and requires a known one from each server, including the three incident actions.

Respond: find the missing prefix, then check that server and its credential. If
an exchange with Paperclip was interrupted, the maintainer must
[give consent again](#studio-targets). Recovered when every required tool is
listed.

### agentgateway-kaneo-expiry

Why: you and the assistants will lose access to Kaneo's boards within 48 hours, or the workload that renews the session has stopped reporting.

Respond: check that `renew` runs and that Kaneo answers. If the session no longer
extends, the maintainer signs in to Kaneo again with the private renewal script, which
stores the new session in Infisical as `KANEO_MCP_TOKEN`. Recovered when the time
left goes up.
