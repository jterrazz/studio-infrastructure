# Gateways

Agents and applications reach AI through two doors, and only two. The model
gateway is the one address applications call for a language model. The MCP
gateway is the one address agents call for tools. Each door holds the
credentials so that no caller does, and each is named for its contract, not
for the software behind it. This page explains both and why nothing goes
around them.

> **For:** anyone wiring an application to a model, giving an agent a tool,
> or reviewing what an agent can reach. **Before:**
> [Connections](connections.md), [Names](names.md). **Next:**
> [Expose an MCP](../guides/expose-an-mcp.md), and the READMEs of
> [cli-proxy-api](../../src/kubernetes/services/ai/cli-proxy-api/README.md)
> and [agentgateway](../../src/kubernetes/services/ai/agentgateway/README.md).

## Why two doors exist

The studio runs on agents: coding agents, Paperclip's agents, the founder's
own assistant. Without a door, every one of them would hold a provider key,
and every MCP server would be configured in every client. A key copied into
seven places is rotated in none. A door gives one place that holds the
credential, one place that says who may call what, and one name clients
configure.

```mermaid
flowchart LR
  apps["Applications<br/>consumes: gateway-ai"] --> ai["gateway-ai<br/>(cli-proxy-api)"]
  ai --> providers["Model providers"]

  clients["Agents and the founder<br/>one identity each"] --> mcp["gateway-mcp<br/>(agentgateway)"]
  mcp --> ok["OpenKnowledge"]
  mcp -. "waiting on a credential" .-> more["Plan, GitHub, Grafana, Google"]
```

## The model gateway

`gateway-ai` is an OpenAI-compatible API in front of the estate's one model
subscription. An application writes `consumes: [gateway-ai]`, receives
`GATEWAY_AI_BASE_URL`, and never sees a provider key. The founder reaches
the same service at `gateway-ai.internal.jterrazz.com` to manage the login.

- **Its boundary is the network.** The gateway takes no client key on
  purpose. The applications its manifest names and the tailnet route are its
  whole perimeter, so adding a caller is one reviewed line in its `to`.
- **Its login is data.** The subscription login lives in the unit's volume
  and is renewed by the gateway itself. When the provider refuses the
  renewal, callers keep working for about four hours on the token already
  issued; a log-based rule uses that margin to warn first.
- **The name outlives the vendor.** The unit is `cli-proxy-api`, the
  software. The contract is `gateway-ai`. It was called `intelligence` until
  December 2026; the hostname, the `consumes` key and the variable all moved
  to the contract's word together.

Signews' news pipeline depends on it, which is why this internal service's
failure counts as critical while other internal tools only warn
([Alerting](alerting.md)).

## The MCP door

`gateway-mcp.internal.jterrazz.com/<group>/mcp` is the only way to an MCP
server ([ADR-038](../decisions/038-agentgateway-is-the-one-mcp-door-and-a-client-is-a-serviceaccount.md)).
Three parties each declare one thing, and none can declare for another.

```mermaid
sequenceDiagram
  participant A as Agent
  participant G as agentgateway
  participant S as MCP server (a unit)

  A->>G: request with a ServiceAccount token, audience gateway-mcp
  Note over G: validates the token offline against the cluster's public keys
  Note over G: looks up the client's groups and allowed tools
  G->>S: forwards inside the cluster
  S-->>G: tools or a result
  G-->>A: only what this client may see
```

- **A unit declares that it serves MCP**: an `exposes` entry of kind `mcp`
  with `to: [agentgateway]`. That is all the unit knows.
- **The gateway declares the policy**: which servers form which group
  (`studio`, `home`), which client reaches which group, which tools a client
  may call. The list of servers is generated from the catalog; the policy is
  written by hand, because admission is a decision
  ([Sharing](sharing.md)).
- **A client is an identity, not a shared password.** Each client is a
  Kubernetes ServiceAccount of the gateway's unit. Its token is validated
  offline, so the gateway stores nothing to steal. Today
  `mcp-client-founder` reaches every tool and `mcp-client-agents` a subset;
  the tokens last one year.

### Nothing goes around the door

A door is worth something only if it is the only way in. An upstream's MCP
path is left off its own Traefik route, and its network policy admits the
gateway's pods alone. OpenKnowledge's MCP endpoint has no authentication of
its own and its tools write and delete; it is reachable through the gateway
and by nothing else.

### Servers that wait

A server whose credential the founder has not created yet is still declared
by its unit, and written whole in the gateway's `upstream/inactive.yaml`:
the key it needs, the Infisical folder, the narrowest scope. Activating one
is a pull request, not a design. The `home` group (mail, calendar, drive) is
written and not served: all its servers wait on one Google credential.

## What was rejected

- **ToolHive.** Trialled on 14 December 2026 in an isolated namespace, then
  uninstalled. It could not reach a server that answers only to its own
  hostname without a fragile workaround, and it brought an operator and
  fourteen custom resource definitions. Its good idea, a client identified by
  a ServiceAccount token, was adopted in agentgateway. The only reason left
  to keep it, hosting stdio servers, has no user today.
- **Hashed static keys in a config file**, the gateway's first design.
  Something to store, rotate by hand and leak.
- **A hostname per MCP server.** Each would need a route, a certificate
  path and a client configuration; a path under one door needs none.
- **Redirecting the former hostnames.** Model and MCP clients POST with an
  authorization header and do not follow redirects; the old names were
  served beside the new until no request arrived
  ([Rename a host](../guides/rename-a-host.md)).
- **`OPENAI_BASE_URL` as the injected variable.** Any SDK would pick it up
  unasked, and the name would put a vendor back in every client.
- **claude.ai's web connectors.** They call from the internet; every client
  of the door is on the tailnet.

## What can go wrong

- **The subscription login is refused.** The gateway answers 503 once the
  last token expires. Two rules of the `cli-proxy-api` unit give the warning;
  its README has the login procedure.
- **An upstream dies silently.** The gateway drops a dead server from its
  group without an error, so each server has its own `mcp` check.
- **A token expires or its namespace is renamed.** The clients' tokens name
  the gateway's namespace and expire on 15 December 2027. Renewal is in
  [Rotate a credential](../guides/rotate-a-credential.md).
- **The prober cannot yet list tools through the door.** It checks each
  server directly; checking through the gateway waits on a projected token
  ([TODO.md](../../TODO.md)).

## Where it lives

- The two units and Paperclip, the agents' control plane:
  `src/kubernetes/services/ai/`.
- The gateway's policy and generated config: `upstream/policy.yaml` and
  `generated/config.yaml` in its folder, held together by
  `src/kubernetes/services/ai/agentgateway/tests/config.test.sh`.
- The live proof that tokens validate: `specs/specs/cluster/agentgateway/jwks.test.ts`.
