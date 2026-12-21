# Exposing an MCP server

How to give the AI agents a new tool server, through the one gateway. The unit says
it serves MCP, the gateway's policy says who may call what, and the list of
addresses between the two is generated.

> Before: [Gateways](../concepts/gateways.md#the-tool-door). Running the gateway:
> [its README](../../src/kubernetes/services/ai/agentgateway/README.md).

```mermaid
flowchart LR
  U["The unit's manifest<br/>I serve MCP"] -->|"make generate"| G["generated/config.yaml<br/>the addresses"]
  P["upstream/policy.yaml<br/>who may call what"] --> G
  G --> A["agentgateway"]
```

Two kinds of server can join: **a service of this repository**, and **a remote
server** with an HTTPS address. An application's server cannot yet, because the
generator reads only the services' manifests.

Never reach a server around the gateway. The door is worth something only if
nothing goes past it.

## 1. The unit declares it

For a service of this repository:

```yaml
connections:
  exposes:
    - name: mcp
      kind: mcp
      path: /mcp
      to: [agentgateway]
```

This opens the port to the gateway alone and adds a free check, which lists the
tools and never calls one. Three cases need care:

- **The unit also has a web route.** Leave the MCP path off it with
  `except: [/mcp]`. Otherwise the private network could go around the gateway.
- **The server refuses anyone without a credential.** Add `smoke: false`. The prober
  holds no credential of a unit, so its check would always fail.
- **The server checks its `Host` header.** Make it accept
  `<service>.<namespace>.svc.cluster.local`, the only name the gateway sends.

For a remote server, skip this step and write its address in step 2.

## 2. The gateway admits it

In `src/kubernetes/services/ai/agentgateway/`:

1. **Sign the flow.** In `manifest.yaml`, add the service to
   `connections.consumes`. A remote server needs nothing here.
2. **Name the target.** In `upstream/policy.yaml`, add it to the group's targets. A
   remote server gives its address there, as `mcp.host`.
3. **Say who may call it.** Add an `mcpAuthorization` rule for each client that
   needs it, the founder's included. A tool that no rule allows is neither listed
   nor callable. For the agents, list the exact names of the tools.
4. **Watch it.** In `manifest.yaml`, add one stable tool of the server to the
   `requiredTools` of the `studio-tools` check. The gateway drops a dead server
   without an error, and this is what notices.
5. **Give it its credential**, if it needs one. The founder stores it in Infisical,
   under `/services/ai/agentgateway`. Mount it with `secretFiles` and name the file
   in `backendAuth`. A client never sees it.

If the credential does not exist yet, describe the whole server in
`upstream/inactive.yaml` instead: target, rules, key, where to create it, narrowest
rights. It moves to the policy the day the key exists.

A literal `$` is written twice in the policy file, because the gateway expands
variables there.

## 3. Regenerate

A service's new entry changes the catalog, so raise the chart's version first
([Develop](develop.md#before-you-commit)).

```bash
make generate    # the catalog, then the gateway's config
make check       # the declarations, the policy and the inactive list agree
```

## Prove it

After the deploy:

- the founder's client lists the new tools, prefixed by their server:
  `openknowledge_search`;
- the agents' client lists only what its rule names;
- a request without a token gets 401;
- the `studio-tools` check is green in Studio OS.

## If it goes wrong

| Symptom | Cause | Gesture |
| --- | --- | --- |
| A client gets 401 | its token is missing, expired, for another audience, or from before a cluster rebuild | mint one, as the gateway's README says |
| A client gets 403 | it may not enter the group | add it to the group's `authorization` rules |
| A tool is missing | no rule allows it | add its exact name |
| All of a server's tools vanish, without an error | the server is down | look at the unit's own checks |
| The server answers 403 or `invalid host` | it refuses the gateway's `Host` | step 1 |
| A group answers 500 | it has no active server | keep the group in `inactive.yaml` |
