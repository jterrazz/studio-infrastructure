# MCP gateway

agentgateway ([agentgateway.dev](https://agentgateway.dev), Apache-2.0, a Linux
Foundation project), private on the tailnet at `agentgateway.internal.jterrazz.com`.
Every MCP server the founder and his agents use sits behind it, in groups; a client is
admitted to the groups it is listed in and nothing else. The concept is
[MCP](../../../../../docs/concepts/mcp.md); the decision, and why not ToolHive, Obot or ContextForge, is
[ADR-038](../../../../../docs/decisions/038-agentgateway-is-the-one-mcp-door-and-a-client-is-a-serviceaccount.md).

```text
founder's agents ─┐                                        ┌─► openknowledge
Paperclip agents ─┼─► agentgateway.internal…/studio/mcp ───┤   (later: plan, paperclip, github, grafana)
CLIs on agent-mac ┘                                        └
                     agentgateway.internal…/home/mcp ─────►  (later: mail, calendar, drive)
```

One workload, `mcp-gateway`: one Rust binary, whose whole catalogue is
`upstream/config.yaml`, mounted read-only. No database, no state.

## Boundaries

- It is the only way to an MCP server: each upstream's MCP entry is `to: [mcp-gateway]`
  and left off every route (`except`). Plan's and Paperclip's endpoints are not behind it
  yet.
- It holds the upstreams' credentials; a client never sees one.
- It hosts no stdio server and brokers no OAuth to SaaS servers.
- One dead upstream fails its whole group until `failOpen` is set; each server's own
  `mcp` check is what names it.

## The catalogue is the config

`upstream/config.yaml` is the answer to "what can each agent reach":

- **A group** is an entry of `mcp.endpoints`: its path (`/studio/mcp`,
  `/home/mcp`), its servers, and the keys it admits. Its servers are
  multiplexed into one, their tools prefixed by the server's name
  (`openknowledge_search`).
- **A client** is today a key, admitted by its **sha256** under the group's
  `policies.apiKey.keys`, with `metadata.client` naming it in the logs and in
  `mcpAuthorization` rules. The key itself is never in this repository. The decision is
  a ServiceAccount token per client instead (below).
- **A tool rule** is a CEL expression under the group's
  `policies.mcpAuthorization.rules` (`mcp.tool.name`, `apiKey.client`), for a
  client that must not reach every tool of a group.
- **An upstream's own credential** (Plan's agent key, a GitHub token) lives in
  Infisical `/services/ai/mcp-gateway` and reaches the server as a
  file through `backendAuth.key.value.file`; the client never sees it.

Adding a server is [Expose an MCP](../../../../../docs/guides/expose-an-mcp.md). agentgateway sets a
hostname target's Host itself, over any header rule: a server that guards its Host must
accept its own Service name (OpenKnowledge does, through `OK_BIND`).

agentgateway expands environment variables across the whole file: a literal
dollar sign is written doubled.

## The UI

`https://agentgateway.internal.jterrazz.com/ui`, user `admin@jterrazz.com`, the password
`UI_PASSWORD` in `~/.config/studio-mcp/keys.env` on agent-mac. Its htpasswd
line lives in Infisical, `/services/ai/mcp-gateway` `UI_HTPASSWD`,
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

The switch (ADR-038): one ServiceAccount per client in `platform-ai`
(`mcp-client-founder`, `mcp-client-agents`), a token minted with audience `mcp-gateway`,
validated offline against the cluster's JWKS committed in the config; the prober's own
token for `tools/list`. The JWKS changes when the cluster is rebuilt: the switch brings
a check that compares it with the API server's.

## Not in code

- The client keys, in `~/.config/studio-mcp/keys.env` on agent-mac (above).
- Its upstreams' and the UI's secrets, in `/services/ai/mcp-gateway` (today where
  `charts/manifest/files/secrets-path-overrides.yaml` says).
- claude.ai's web connectors stay outside: every client runs on the tailnet.
- Its `/metrics` are not scraped yet: config sync and the 5xx rate are not checked.

## Operations

```bash
kubectl logs -n platform-ai deploy/mcp-gateway --tail=50
kubectl port-forward -n platform-ai deploy/mcp-gateway 15000   # the admin port: config_dump, debug, never exposed
```

- **Upgrade**: bump the tag; `agentgateway -f config.yaml --validate-only`
  checks a change before it is pushed.
