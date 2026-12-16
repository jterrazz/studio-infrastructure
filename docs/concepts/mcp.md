# MCP

How the founder's agents reach their tools: one gateway, groups of servers,
one identity per client. Why agentgateway, why ServiceAccount tokens and why
no ToolHive is [ADR-038](../decisions/038-agentgateway-is-the-one-mcp-door-and-a-client-is-a-serviceaccount.md);
operating the gateway is [its README](../../src/kubernetes/services/ai/agentgateway/README.md);
adding a server is [Expose an MCP](../guides/expose-an-mcp.md).

## The shape

```text
Claude Code, the founder's agent, Paperclip's agents (CLIs on the agent workstation)
        │ one identity per client
        ▼
agentgateway (services-ai)              one door: groups `studio` and `home`, rights per client
        │
        ├── servers units declare: `exposes` kind: mcp, to: [agentgateway]
        │   (OpenKnowledge; Plan declared, waiting on its key; Grafana, signews-api next)
        └── external servers the gateway will hold a credential for (GitHub, Google),
            written in upstream/inactive.yaml until the founder creates it
```

## Who declares what

- **A unit declares that it serves MCP**, in its connections: an `exposes`
  entry `kind: mcp` with `to: [agentgateway]`. That is all it knows. The entry
  is in its Record, and gets an `mcp` check that lists its tools.
- **The gateway declares the catalogue**, in one file
  (`services/ai/agentgateway/generated/config.yaml`): which servers form which
  group, which client reaches which group, which tools a client may call.
  One place answers "what can this agent reach", reviewed in a pull request.
- **A client is an identity**, not a shared password: a Kubernetes
  ServiceAccount per client (`connections.clients` of the gateway), its token
  validated by the gateway offline against the cluster's public key:
  `mcp-client-founder` reaches every tool, `mcp-client-agents` a subset (both
  in `services-ai`, one-year tokens minted on the agent workstation), and the prober's own
  lists and calls nothing.
- **A server waiting on its credential** is declared by its unit all the same,
  and written whole in the gateway's `upstream/inactive.yaml`: the key, its
  Infisical folder, its narrowest scope. `src/kubernetes/services/ai/agentgateway/tests/config.test.sh`
  holds the declarations, the config and that file together.

## The door is the only way in

The gateway is worth something only if nothing goes around it. An upstream's
MCP path is left off every Traefik route (`except: [/mcp]`), and its
NetworkPolicy admits the gateway's pod alone. OpenKnowledge's `/mcp`, which
has no authentication and whose tools write, delete and import, is reached
this way alone.

A server that answers only to its own name (OpenKnowledge, Paperclip,
mcp-grafana) is reached by its fully qualified Service name, which it is
configured to accept: no adapter route and no pinned address. OpenKnowledge
has no setting for that, so its one listen entry is its Service name, which a
`hostAliases` entry resolves to every interface (`hazard:` in its manifest).

## What it does not do

- It hosts no stdio server: the one candidate, Paperclip's package, is not
  needed while Paperclip serves its own endpoint and API.
- claude.ai's web connectors stay outside: every client runs on the tailnet.
- One dead upstream drops out of its group without an error (`failOpen`), so
  the per-server `mcp` check is what notices.
- The `home` group (mail, calendar, drive) is written but not served: all of its
  servers wait on one Google credential.
