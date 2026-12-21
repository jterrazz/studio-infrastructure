# Exposing an MCP server

How an MCP server becomes a tool the founder's agents can call, through the
one door. The unit says it serves MCP, the gateway's policy says who may
call what, and the server list between the two is generated.

> Before: [Gateways](../concepts/gateways.md#the-tool-door),
> [Connections](../concepts/connections.md). Next: the gateway's
> [README](../../src/kubernetes/services/ai/agentgateway/README.md), which owns
> its operation.

## When to use this

A unit serves MCP and agents should reach it, or an external server (GitHub,
Google) should join a group. Reaching a server around the gateway is never the
answer: the door is worth something only if nothing goes around it
([ADR-038](../decisions/038-agentgateway-is-the-one-mcp-door-and-a-client-is-a-serviceaccount.md)).

## The three pieces

```mermaid
flowchart LR
  U["Unit manifest<br/>exposes kind: mcp<br/>to: [agentgateway]"] -->|"make generate"| C["Catalog of Records"]
  C -->|"make generate"| G["generated/config.yaml<br/>the group's targets"]
  P["upstream/policy.yaml<br/>who enters, which tools"] --> G
  I["upstream/inactive.yaml<br/>servers waiting on a credential"] -. "excluded until active" .-> G
  G --> A["agentgateway"]
```

| Piece | Family | Written by |
| --- | --- | --- |
| "I serve MCP here" | Declaration, in the unit's manifest | the unit's owner |
| "This client may enter this group and call these tools" | Policy, `upstream/policy.yaml` | the platform, by hand |
| "The group's servers are these addresses" | Derived, `generated/config.yaml` | `make generate` |

The address of a server is never typed twice: it comes from the unit's
Record. Admission to a group is never derived: deriving a permission from a
request would let a caller grant itself access.

### What the generator supports

`tools/generate/generate.sh` derives local addresses from Service Records. It
skips inactive units and joins target policies by name. For a remote server
supply a complete HTTPS URL in `mcp.host` in the studio policy. Use
`backendAuth.key.file` for a mounted credential. Keep values out of generated
files. An application's MCP server cannot be a target today: its Record exists
only on the cluster.

## 1. The unit declares it

In the manifest of the unit that serves it:

```yaml
connections:
  exposes:
    - name: mcp
      kind: mcp
      path: /mcp
      to: [agentgateway]
```

That entry opens the unit's port to the gateway, lists the
server in the unit's Record, and gives it an `mcp` check (connect, then
`tools/list`, never a tool call).

- **Keep it off every route.** If a route of the unit serves the same host,
  leave the path off it with `except: [/mcp]`, so the tailnet cannot reach
  the server around the gateway. A server never gets a host of its own: it
  is a path of `agentgateway.internal.jterrazz.com/<group>/mcp`.
- **A server that answers no one without a credential** takes `smoke: false`:
  the prober holds no credential of a unit, so a direct check would only ever
  say 401.
- **A server that checks its `Host` header** must accept its own fully
  qualified Service name, `<service>.<namespace>.svc.cluster.local`, the
  only name the gateway sends. Most take it by configuration
  (`PAPERCLIP_ALLOWED_HOSTNAMES`, mcp-grafana's `--allowed-hosts`);
  OpenKnowledge's proxy rewrites it, in its
  `upstream/front-door.yaml`.

## 2. The gateway admits it

In `src/kubernetes/services/ai/agentgateway/`:

1. **`manifest.yaml`**: add the unit to `connections.consumes`. This is the
   gateway's half of the flow; without it the NetworkPolicy stays closed.
2. **`upstream/policy.yaml`**: the group's `authorization` rules say which
   clients enter; add an `mcpAuthorization` rule for each client that needs the
   server, the founder's included. A tool no rule allows is neither listed nor
   callable. The agents' rule is an allow-list by exact tool name: a tool a new
   version adds is neither listed nor callable until written there.
3. **`manifest.yaml`, the `studio-tools` check**: add one stable tool of the
   server to `requiredTools`. The gateway drops a dead server silently, and this
   is what notices. `make check` refuses an active server without one.
4. **A credential the server needs** (an API key, a token for an external
   server) goes to Infisical `/services/ai/agentgateway`, is mounted under
   `/secrets/` with `secretFiles` and reaches the server through
   `backendAuth`. A client never sees it.
5. **Its credential does not exist yet**: the server goes to
   `upstream/inactive.yaml` instead, whole (target, rules, key, Infisical
   folder, where to create it, narrowest scope). It leaves that file the
   day the founder creates the key, in one pull request.

A literal `$` is written doubled in the policy file: the gateway expands
environment variables across it.

## 3. Regenerate

```bash
make generate        # the catalog, then the gateway's generated/config.yaml
make chart-digest    # the catalog changed: raise the chart's version, record this digest
make check           # tests/config.test.sh holds the declarations, the policy and inactive.yaml together
```

`make generate` refuses an empty group, a duplicate target and a `to:` that
names an unknown application. The catalog changed, so the chart's version
and digest move ([Develop](develop.md#before-you-commit)). To validate the
rendered file with the pinned binary, every file under `/secrets/` present:
`agentgateway -f config.yaml --validate-only`.

## Prove it

After the deploy:

- a client of the group lists the server's tools, prefixed by its target
  name (`openknowledge_search`);
- the founder's client and the agents' client each list what their rules
  allow, and a request with no token gets 401;
- the unit's `mcp` check is green in Studio OS when it permits unauthenticated
  listing.

## If it goes wrong

| Symptom | Cause | Gesture |
| --- | --- | --- |
| A client gets 401 | no token, an expired one, a wrong audience (check `jwtAuth.audiences`), or a rebuilt cluster's new signing key | mint a token as the gateway's README says; compare the key set with `kubectl get --raw /openid/v1/jwks` |
| A client gets 403 | its ServiceAccount is not in the group's `authorization` rules | add the rule, by namespace and name |
| A tool is missing from the list | no `mcpAuthorization` rule allows it | add its exact name to the allow-list |
| The server's tools vanish without an error | its upstream is dead and the group is `failOpen` | read the unit's own `mcp` check |
| The server answers 403 or "invalid host" to the gateway | it guards its `Host` | make it accept its Service name (step 1) |
| A group answers 500 | it has no active server | keep the group in `inactive.yaml` until its first server is active |
