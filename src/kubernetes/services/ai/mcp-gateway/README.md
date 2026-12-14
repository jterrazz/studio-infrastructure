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
is the answer to "what can each agent reach":

- **A group** is an entry of `mcp.endpoints`: its path (`/studio/mcp`,
  `/home/mcp`), its servers, and the keys it admits. Its servers are
  multiplexed into one, their tools prefixed by the server's name
  (`openknowledge_search`).
- **A client** is a key, admitted by its **sha256** under the group's
  `policies.apiKey.keys`, with `metadata.client` naming it in the logs and in
  `mcpAuthorization` rules. The key itself is never in this repository.
- **A tool rule** is a CEL expression under the group's
  `policies.mcpAuthorization.rules` (`mcp.tool.name`, `apiKey.client`), for a
  client that must not reach every tool of a group.
- **An upstream's own credential** (Plan's agent key, a GitHub token) lives in
  Infisical `/agentgateway` and reaches the server as a
  file through `backendAuth.key.value.file`; the client never sees it.

Adding a server: an adapter route on the `upstreams` gateway (port 8081,
loopback only) that hands it its own Host and path (`urlRewrite`), a target in
its group pointing at that route (`http://127.0.0.1:8081/<name>/mcp`), an
`egress` peer to its namespace here, and the gateway in that service's
`exposeTo`. The adapter exists because agentgateway sets a hostname target's
Host itself, over any header rule, and a server that guards its Host
(OpenKnowledge, Paperclip) refuses the in-cluster name.

agentgateway expands environment variables across the whole file: a literal
dollar sign is written doubled.

## The UI

`https://agentgateway.internal.jterrazz.com/ui`, user `admin@jterrazz.com`, the password
`UI_PASSWORD` in `~/.config/studio-mcp/keys.env` on agent-mac. Its htpasswd
line lives in Infisical, `/agentgateway` `UI_HTPASSWD`,
mounted as a file: even a bcrypt hash stays out of this repository. The UI
shows the groups, their servers and policies, the raw config, and a tool
playground that calls a group with a client key. It edits nothing: the config
is a read-only ConfigMap mount, so a save fails; a change is a pull request here.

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
kubectl port-forward -n platform-agents deploy/agentgateway 15000   # the admin port: config_dump, debug, never exposed
```

- **Upgrade**: bump the tag; `agentgateway -f config.yaml --validate-only`
  checks a change before it is pushed.
