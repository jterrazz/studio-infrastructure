# ADR-038: agentgateway is the one MCP door, and a client is a ServiceAccount

**Status:** Accepted
**Date:** 2026-12-15

## Context

MCP, the Model Context Protocol, is how an AI agent calls a tool. On 2026-12-14,
agentgateway was chosen as the gateway in front of every MCP server that the
founder and their agents use. It is one Rust binary with one YAML file and no
database. It offered groups (`/studio/mcp`, `/home/mcp`), a client per key,
admitted by the key's sha256, and rules per tool.

Three questions stayed open:

- Should ToolHive, which models each MCP server as a Kubernetes resource, replace
  or complement it?
- Could a client carry an identity that expires, rather than a static key?
- How can it reach servers that refuse any `Host` but their own: OpenKnowledge,
  Paperclip, mcp-grafana?

### What the trials showed

Both were tried on 2026-12-14, against throwaway k3s v1.37.1 clusters.

- **ToolHive v0.79.1** was installed in an isolated namespace, then uninstalled.
  Its ServiceAccount tokens and per-client Cedar rules worked. It refuses to set
  `Host`, so OpenKnowledge's guard could only be passed by pinning a Service's IP.
  It weighs an operator, 14 resource types, a gateway per group restarted on every
  change, and 30 releases in 8 weeks.
- **agentgateway v1.8.1** validated real ServiceAccount tokens: 401 for a wrong
  audience, issuer or expiry, 403 for an unlisted account. It applied rules per
  client and per tool, labelled its metrics with the client, and never passed the
  client's token upstream.
- **OpenKnowledge accepts its own Service name**, fully qualified, when that name is
  its one `OK_BIND` entry and `hostAliases` resolves it to `0.0.0.0`. The other
  guarded servers take their Service name by configuration. No adapter route and no
  pinned address are needed.
- **ToolHive does one thing better**: hosting a stdio server. The one candidate was
  Paperclip's package, and Paperclip already offers its own MCP endpoint to the
  founder and its API to the agents.

## Decision

agentgateway is the only way to an MCP server, and each client is a Kubernetes
ServiceAccount. ToolHive is not installed.

- **The door is the unit `services/ai/agentgateway`**, at
  `agentgateway.internal.jterrazz.com`.
- **The clients are ServiceAccounts**: `mcp-client-founder` and `mcp-client-agents`
  in `ai-agentgateway`, the prober's own (`studio-prober` in
  `studio-prober-prod`) for `tools/list` alone, and `studio-os` in `studio-os-prod` for the
  few read tools its rules name.
- **Each presents a token for the configured audience.** The gateway validates it
  against the cluster's public signing keys (JWKS), committed in its config. A pod
  gets a projected token that the kubelet renews: for the two applications, the
  `gateway-mcp` grant mounts it, in production only, valid one hour. A command line on the Mac holds a
  one-year token from `kubectl create token`.
- **A server declares itself**, with an `exposes` entry `kind: mcp` and
  `to: [agentgateway]`. `make generate` lists the servers of the `studio` group
  from the catalog into `generated/config.yaml`.
- **The gateway declares who may call what**, in `upstream/policy.yaml`: which
  client reaches which group and which tools. Declaring a server lists it.
  Admitting a client stays a policy decision.
- **A server is reached by its fully qualified Service name.**
- **There is no way around the door.** A server's MCP path is off every route
  (`except`), and its network policy admits the gateway alone.
- **A group survives a dead server.** `failureMode: failOpen` keeps the others, and
  `statefulMode: stateless` makes a `tools/list` one request.

## Consequences

- **No key hash is in the repository**, every client expires, and pods and the Mac
  share one kind of identity.
- **Revoking a client means removing its ServiceAccount from the gateway's
  `authorization` rule.** Deleting the ServiceAccount revokes nothing, since
  validation is offline.
- **A cluster rebuilt without its signing key locks every client out**
  (`/var/lib/rancher/k3s/server/tls/service.key`), because the committed JWKS no
  longer matches. `specs/specs/policy/agentgateway/jwks.test.ts` compares it with
  the live one.
- **`failOpen` hides a dead server from clients.** The MCP check on each server is
  what sees it.
- **The switch from hashed keys was one deploy** that also minted the two tokens and
  updated both clients. Between the deploy and the mint, both clients got 401.
- **A client from outside the cluster is a manifest key**, `connections.clients`
  (chart 2.1.0): a ServiceAccount no pod mounts.
- **A server still waiting for its credential** is declared by its unit and written,
  whole, in the gateway's `upstream/inactive.yaml`. A test holds the tree, the
  config and that file together.
- **A group with no server answers 500.** So `home` is not served until one of its
  servers is active.
- **A server that answers no one without a credential has no `mcp` check of its own**
  (`smoke: false`), because the prober holds no credential. When this was decided,
  listing it through the gateway waited on a projected token the chart could not
  mount yet. The `gateway-mcp` grant has since brought it.

## Revisions

Revised 2026-12-21, to add studio-os as a client and the `gateway-mcp` grant.

Revised 2026-12-18. The unit is `agentgateway` in `ai-agentgateway`, the host is `agentgateway` and the audience stays independent of DNS, the `studio` group's servers are generated from the catalog, and a spec compares the committed JWKS with the live one.

The owner accepted it on 2026-12-15 ("accept them all").
