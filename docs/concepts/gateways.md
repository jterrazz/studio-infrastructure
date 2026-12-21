# Gateways

AI goes through two doors. Applications call `cli-proxy-api` for a language
model. Agents call `agentgateway` for tools, over MCP (the Model Context
Protocol). Each door holds the credentials, so no caller does.

> **Reach** · [Networking](networking.md) · [Connections](connections.md) ·
> **Gateways** · next: [Security](security.md)

## Why doors

The studio runs on agents. Without a door, each would hold a provider key and
a configuration for every tool. A key copied into seven places is rotated in
none. A door gives one place that holds the credential, one that says who may
do what, and one address to configure.

```mermaid
flowchart LR
  apps["Applications"] --> ai["cli-proxy-api"]
  ai --> providers["Model providers"]

  clients["The founder's client<br/>The agents' client"] --> mcp["agentgateway"]
  mcp --> inside["Tools in the cluster"]
  mcp --> outside["Remote tools"]
```

## The model door

`cli-proxy-api` puts an OpenAI-compatible API in front of the studio's model
subscription. An application writes `consumes: [cli-proxy-api]` and receives
`OPENAI_BASE_URL` and `OPENAI_API_KEY`. The key is a placeholder that SDKs
insist on.

- **The network is its boundary.** It checks no client key. Adding a caller is
  one reviewed line in its manifest's `to`.
- **Its login is data.** The subscription login is in the unit's volume and the
  gateway renews it. If the provider refuses a renewal, callers keep working
  for about four hours, and an alert uses that margin.

On a laptop connected to the tailnet, use the same two variables:

```sh
export OPENAI_BASE_URL=https://cli-proxy-api.internal.jterrazz.com/v1
export OPENAI_API_KEY=gateway-noauth
```

## The tool door

Agents have one address:
`https://agentgateway.internal.jterrazz.com/<group>/mcp`. Three parties each
declare one thing, and none can declare it for another
([ADR-038](../decisions/038-agentgateway-is-the-one-mcp-door-and-a-client-is-a-serviceaccount.md)).

| Who | Declares | Where |
| --- | --- | --- |
| the unit | "I serve MCP, to the gateway" | its manifest: `kind: mcp`, `to: [agentgateway]` |
| the platform | which client enters which group and calls which tool | the gateway's `upstream/policy.yaml`, by hand |
| the generator | the addresses of the servers | `generated/config.yaml`, from the catalog |

**A client is an identity, not a shared password.** Each is a Kubernetes
ServiceAccount whose token the gateway verifies offline. The founder's client
reaches every tool served from the cluster. The agents' client has an allow
list by exact tool name, so a tool added by an update stays invisible until
someone admits it. Studio OS reads tasks and the agent roster, and the prober
may only list tools.

**No server of the catalogue has a way around the door.** Its own web route
leaves the MCP path out. Signews publishes an MCP endpoint of its own, a product
feature that is not one of the agents' tools. A server that still waits for its
credential is described in `upstream/inactive.yaml` and is not served.

## What was rejected

- **ToolHive.** Tried, then removed: it added an operator and fourteen resource
  types, and needed a fragile workaround to reach a server that answers only to
  its own hostname. Its best idea, a client identified by a ServiceAccount, was
  kept.
- **Static keys in a file.** Something to store, rotate and leak.
- **A hostname per server.** Each would need a route and a configuration in
  every client.
- **Access from claude.ai's web connectors.** They call from the internet;
  this door is on the tailnet.

## What can go wrong

- **The provider refuses the login.** The gateway then answers 503. Its
  [README](../../src/kubernetes/services/ai/cli-proxy-api/README.md) has the
  login procedure.
- **A tool disappears silently.** The gateway drops a dead server from its
  group without an error. A check therefore requires one known tool from each.
- **Every client gets 401.** Its token expired after a year, its namespace was
  renamed, or the cluster was rebuilt with a new signing key
  ([agentgateway](../../src/kubernetes/services/ai/agentgateway/README.md)).

To add a server: [Expose an MCP server](../guides/expose-an-mcp.md).
