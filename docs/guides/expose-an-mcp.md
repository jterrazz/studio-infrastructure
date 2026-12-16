# Exposing an MCP server

How an MCP server becomes a tool the agents can call, through the one door.
Why there is one door is [MCP](../concepts/mcp.md); operating the gateway is
[its README](../../src/kubernetes/services/ai/agentgateway/README.md).

## 1. The unit declares it

In the manifest of the unit that serves it, a Service or an Application:

```yaml
connections:
  exposes:
    - name: mcp
      kind: mcp
      path: /mcp
      to: [agentgateway]
```

That entry is the server's whole declaration: it opens the unit's port to the
gateway's pod alone, lists the server in the unit's Record, and gives it an
`mcp` check (connect, `tools/list`, never a call). If a route of the unit
serves the same host, leave the path off it with `except: [/mcp]`, so the
tailnet cannot reach the server around the gateway.

**A server that answers no one without a credential** (Plan) takes
`smoke: false`: the prober holds no credential, so a direct check would only
ever say 401.

**A server that checks its Host** must accept its own fully qualified Service
name, `<service>.<namespace>.svc.cluster.local`, the only name the gateway
sends. Most take it by configuration (`PAPERCLIP_ALLOWED_HOSTNAMES`,
mcp-grafana's `--allowed-hosts`); OpenKnowledge's way is in its manifest.

## 2. The gateway admits it

In `src/kubernetes/services/ai/agentgateway/`:

- **`manifest.yaml`**: the unit in `connections.consumes` (an Application as
  `{ application: <name> }`), the other half of the flow.
- **`upstream/config.yaml`**: a target in its group, by the Service's full
  name. Prefer the `{host, port, path}` form when the path carries a query
  string, which the URL form drops.
- **A credential the server needs** (an API key, a token for an external
  server) goes to Infisical `/services/ai/agentgateway` and reaches the server
  as a file through `backendAuth`; a client never sees it.
- **Who may call it**: the group's client rules, and a tool rule when one
  client must not reach every tool.
- **Its credential does not exist yet**: the server goes to
  `upstream/inactive.yaml` instead, whole (target, rules, key, Infisical folder,
  where to create it, scope), and moves to `config.yaml` the day the key exists.

Validate before pushing: `agentgateway -f config.yaml --validate-only` with the
pinned binary, every file under `/secrets/` present. A literal `$` is written
doubled in that file. `make check` runs `src/kubernetes/services/ai/agentgateway/tests/config.test.sh`.

## 3. Prove it

After the deploy, a client of the group lists the server's tools, prefixed by
its target name (`openknowledge_search`), and the unit's `mcp` check passes.
