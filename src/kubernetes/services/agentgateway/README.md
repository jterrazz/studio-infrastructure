# agentgateway

The MCP gateway ([agentgateway.dev](https://agentgateway.dev), Apache-2.0, a
Linux Foundation project) in `platform-agents`, private on the tailnet at
`agentgateway.internal.jterrazz.com`. Every MCP server the founder and his
agents use sits behind it, in groups; a client holds one key, and the key
opens the groups it is listed in and nothing else.

```text
founder's agents ─┐                                        ┌─► openknowledge
Paperclip agents ─┼─► agentgateway.internal…/studio/mcp ───┤   (later: plan, paperclip, github, grafana)
CLIs on agent-mac ┘                                        └
                     agentgateway.internal…/home/mcp ─────►  (later: mail, calendar, drive)
```

| Release        | Role                                                         |
| -------------- | ------------------------------------------------------------ |
| `agentgateway` | one Rust binary; its whole catalogue is `config.yaml` (below) |

## The catalogue is the config

`agentgateway.yaml`'s `configFiles` holds the gateway's one file, and that file
is the answer to "what can each agent reach": a route per group
(`/studio/mcp`, `/home/mcp`), its targets, and the keys it admits.

- **A group** is a route whose backend multiplexes several MCP servers into
  one; a client sees their tools prefixed by the server's name
  (`openknowledge_search`) once there is more than one.
- **A client** is a key, admitted by its **sha256** under `apiKey.keys`, with
  `metadata.client` naming it in the logs and in `mcpAuthorization` rules. The
  key itself is never in this repository.
- **A tool rule** is a CEL expression under the route's
  `mcpAuthorization.rules` (`mcp.tool.name`, `apiKey.client`), for a client
  that must not reach every tool of a group.
- **An upstream's own credential** (Plan's agent key, a GitHub token) lives in
  Infisical `/studio-infrastructure/agentgateway` and reaches the target as a
  file through `backendAuth.key.value.file`; the client never sees it.

Adding a server: an adapter route on port 8081 that hands it its own Host and
path (`urlRewrite`), a target under its group pointing at that route
(`http://127.0.0.1:8081/<name>/mcp`), an `egress` peer to its namespace here,
and the gateway in that service's `exposeTo`. The adapter exists because
agentgateway sets a hostname target's Host itself, over any header rule, and a
server that guards its Host (OpenKnowledge, Paperclip) refuses the in-cluster
name. Port 8081 is in no Service and no NetworkPolicy rule.

## Clients

| Client    | Groups   | Key held in                                                  |
| --------- | -------- | ------------------------------------------------------------ |
| `founder` | `studio` | `~/.config/studio-mcp/keys.env` on agent-mac, `MCP_KEY_FOUNDER` |
| `agents`  | `studio` | same file, `MCP_KEY_AGENTS`; Paperclip's runs source it         |

The keys were generated on agent-mac (`openssl rand -hex 32`) into that 0600
file and never printed; this repository holds only their hashes. Every client
runs on agent-mac as `jterrazz.ops`, so one Unix user can read both keys: the
split names who called what, it is not isolation. A lost key is regenerated
and its hash replaced here.

```sh
claude mcp add --transport http studio https://agentgateway.internal.jterrazz.com/studio/mcp \
  --header "Authorization: Bearer $MCP_KEY_FOUNDER"
```

## Why agentgateway, and why no way around it

Chosen 2026-12-14 against Obot, ContextForge and ToolHive (the founder's call,
on a Fable survey): one binary and one YAML file, so the catalogue is code
reviewed in a pull request, and no database. What it does not do in open
source is broker OAuth to SaaS servers; those run in the cluster with their
own credential from Infisical, and the gateway proxies them.

There is no fallback path: the gateway is meant to be the one place that says
what an agent can reach, so each upstream admits it alone once it is behind
it, and the cluster is one node anyway. claude.ai's web connectors stay
outside: every client runs on the tailnet.

## Operations

```bash
kubectl logs -n platform-agents deploy/agentgateway --tail=50
kubectl port-forward -n platform-agents deploy/agentgateway 15000   # the admin UI, read-only view of the config
```

- **Upgrade**: bump the tag; `agentgateway -f config.yaml --validate-only`
  checks a change before it is pushed.
