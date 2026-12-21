# AI

The studio runs on agents, and they go through two doors. Applications call
[cli-proxy-api](cli-proxy-api/README.md) for a language model. Agents call
[agentgateway](agentgateway/README.md) for tools, over MCP (the Model Context Protocol).
[Paperclip](paperclip/README.md) is where the founder directs those agents.

**Each door holds the credentials, so no caller does.** Without them, every agent would hold a provider key
and a configuration for every tool. A key copied into seven places is rotated in none.

```mermaid
flowchart LR
  apps["Applications"] --> ai["cli-proxy-api"]
  ai --> providers["Model providers"]

  clients["The founder's client<br/>The agents' client"] --> mcp["agentgateway"]
  mcp --> inside["Tools in the cluster"]
  mcp --> outside["Remote tools"]
```

## The model door

An application writes `consumes: [cli-proxy-api]` and receives `OPENAI_BASE_URL` and `OPENAI_API_KEY`,
which SDKs read by themselves. The key is a placeholder they insist on.

- **The network is its boundary.** It checks no key. Adding a caller is one reviewed line in its `to`.
- **Its login is data.** The subscription's login is in the unit's volume, and the gateway renews it. If the
  provider refuses, callers keep working for about four hours, and an alert uses that margin.

From a laptop on the tailnet:

```sh
export OPENAI_BASE_URL=https://cli-proxy-api.internal.jterrazz.com/v1
export OPENAI_API_KEY=gateway-noauth
```

## The tool door

Agents have one address, `https://agentgateway.internal.jterrazz.com/<group>/mcp`. Three parties each declare
one thing, and none can declare it for another
([ADR-038](../../../../docs/decisions/038-agentgateway-is-the-one-mcp-door-and-a-client-is-a-serviceaccount.md)).

| Who | Declares | Where |
| --- | --- | --- |
| the unit | "I serve MCP, to the gateway" | its manifest: `kind: mcp`, `to: [agentgateway]` |
| the platform | which client calls which tool | the gateway's `upstream/policy.yaml`, by hand |
| the generator | the servers' addresses | `generated/config.yaml` |

- **A client is an identity, not a shared password.** Each is a ServiceAccount whose token the gateway checks
  offline.
- **The agents have a list of exact tool names.** A tool added by an update stays invisible until someone admits
  it.
- **Nothing goes around the door.** A tool's own web route leaves its MCP path out.
- **One route is not MCP.** Studio OS has no internet access, so it will read GitHub through the gateway
  ([The GitHub route](agentgateway/README.md#the-github-route)). The route waits for its token.

To give the agents a new tool:
[Expose an MCP server](agentgateway/README.md#expose-an-mcp-server).
