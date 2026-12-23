# AI

Applications need a model. Assistants need tools. Agents need someone to direct them. Three programs answer, one
need each.

| Program | Gives | To |
| --- | --- | --- |
| [cli-proxy-api](cli-proxy-api/README.md) | a language model | applications |
| [agentgateway](agentgateway/README.md) | tools: the knowledge base, analytics, tasks, monitoring | the founder's assistants, and Studio OS |
| [paperclip](paperclip/README.md) | tasks, schedules and credentials | the founder's team of agents |

The first two are **doors**. Each holds the credentials of what is behind it, so an application or an assistant
never sees them. A key copied into seven places is rotated in none.

```text
 applications        assistants
      │                   │
 cli-proxy-api       agentgateway
      │               │        │
   a model         tools    tools
   provider        here     elsewhere
```

**Paperclip's agents use neither door.** They run in a separate virtual machine that can reach no private address
here. Paperclip gives each run the model credential it needs, and relays the agent's calls to itself.

## The model door

An application writes `consumes: [cli-proxy-api]` in its manifest. It receives `OPENAI_BASE_URL` and
`OPENAI_API_KEY`, which its library already reads. No key to ask for, none to rotate.

- **The network is its boundary.** The key is a public placeholder that libraries insist on. To add a caller is one
  reviewed line in the door's `to`, and one in the caller's own manifest.
- **There is a margin when it breaks.** If the provider refuses to renew the login, calls go on for about four hours.
  An alert uses that time.

## The tool door

Assistants speak MCP, the Model Context Protocol, to one address:
`https://agentgateway.internal.jterrazz.com/<group>/mcp`. Three parties each declare one thing, and none can declare
it for another
([ADR-038](../../../../docs/decisions/038-agentgateway-is-the-one-mcp-door-and-a-client-is-a-serviceaccount.md)).

| Who | Declares | Where |
| --- | --- | --- |
| the tool | "I offer tools, to the gateway" | its manifest |
| the platform | who may call which tool | the gateway's `upstream/policy.yaml`, by hand |
| the generator | where each tool answers | `generated/config.yaml` |

- **A client has an identity, not a shared password.** The gateway checks its token by itself.
- **Assistants have a list of exact tool names.** A tool that arrives with an update stays invisible until someone
  adds it.
- **Nothing goes around the door.** A tool's own web address leaves its MCP path out.

Next: [give assistants a new tool](agentgateway/README.md#expose-an-mcp-server).
