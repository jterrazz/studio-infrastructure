# ADR-038: agentgateway is the one MCP door, and a client is a ServiceAccount

**Status:** Accepted
**Date:** 2026-12-15

## Context

agentgateway (one Rust binary, one YAML file, no database) was chosen on
2026-12-14 as the gateway in front of every MCP server the founder and his
agents use: groups (`/studio/mcp`, `/home/mcp`), a client per key admitted by
its sha256, tool rules in CEL. Three questions stayed open: whether ToolHive,
which models each MCP server as a Kubernetes resource, should replace or
complement it; whether clients could carry an identity with an expiry rather
than a static key; and how to reach upstreams that refuse any Host but their
own (OpenKnowledge, Paperclip, mcp-grafana).

The evidence, gathered on 2026-12-14 against throwaway k3s v1.37.1 clusters:

- **ToolHive v0.79.1**, installed in an isolated namespace and uninstalled:
  ServiceAccount tokens and per-client Cedar rules passed; the Host guard of
  OpenKnowledge could only be passed by pinning a Service's IP, since
  ToolHive refuses to set `Host`. Its weight: an operator, 14 CRDs, a vMCP per
  group restarted on every change, 30 releases in 8 weeks.
- **agentgateway v1.8.1** validated real ServiceAccount tokens (wrong audience,
  issuer or expiry: 401; an unlisted ServiceAccount: 403), applied per-client
  and per-tool rules, labelled its metrics with the client, and never passed
  the client's token upstream.
- **OpenKnowledge accepts its own Service name** when that name is its one
  `OK_BIND` entry and `hostAliases` resolves it to `0.0.0.0`; the fully
  qualified name is required. The other guarded upstreams take their Service
  name by configuration. No adapter route and no pinned address are needed.
- The one thing ToolHive does better, hosting a stdio server, has one
  candidate (Paperclip's package), and Paperclip already offers its own MCP
  endpoint to the founder and its API to the agents.

## Decision

Revised 2026-12-18.

- **agentgateway is the only MCP door**, the unit `services/ai/agentgateway`,
  answering at `agentgateway.internal.jterrazz.com`.
  ToolHive is not installed.
- **A client is a Kubernetes ServiceAccount**: `mcp-client-founder` and
  `mcp-client-agents` in `ai-agentgateway`, and the prober's own (`studio-prober`
  in `studio-prober-prod`) for `tools/list` alone, each presenting a
  token for the configured audience. The gateway validates it against the
  cluster's JWKS, committed in its config (a public key). A pod gets a
  projected token renewed by the kubelet; a CLI on the Mac holds a one-year
  token issued by `kubectl create token`.
- **A server declares itself**: an `exposes` entry `kind: mcp` with
  `to: [agentgateway]`. **The gateway declares the rest** in
  `upstream/policy.yaml`: which client reaches which group and which tools.
  The servers of the `studio` group are generated from the catalog into
  `generated/config.yaml` (`make generate`), so declaring a server is what
  lists it, while admitting a client stays a policy decision. A server is
  reached by its fully qualified Service name.
- **No way around the door**: an upstream's MCP path is off every route
  (`except`), and its NetworkPolicy admits the gateway alone.
- Groups use `failureMode: failOpen` and `statefulMode: stateless`, so one dead
  upstream does not take its group down and a `tools/list` is one request.

## Consequences

- No key hash in the repository, an expiry on every client, and one identity
  for pods and the Mac. Revoking a token is removing its ServiceAccount from
  the gateway's `authorization` rule; deleting the ServiceAccount revokes
  nothing, since validation is offline.
- The committed JWKS breaks every client if the cluster is rebuilt without
  its signing key (`/var/lib/rancher/k3s/server/tls/service.key`); the spec
  `specs/specs/cluster/agentgateway/jwks.test.ts` compares it with the live one.
- `failOpen` hides a dead upstream from clients: the MCP check per server is
  what sees it.
- The switch from hashed API keys is one deploy that also mints the two tokens
  and updates both clients (the gateway's README, Clients); between the deploy
  and the mint, both clients get 401.
- A client from outside the cluster is a manifest key, `connections.clients`
  (chart 2.1.0): a ServiceAccount no pod mounts.
- A server whose credential does not exist yet is declared by its unit and
  written, whole, in the gateway's `upstream/inactive.yaml`; a test holds the
  tree, the config and that file together.
- A group with no server answers 500, so `home` is not served until one of its
  servers is active.
- A server that answers no one without a credential has no `mcp` check
  of its own (`smoke: false`): the prober holds no credential, and listing it
  through the gateway waits on a projected token the chart cannot mount yet.

## Revisions

Revised 2026-12-18. The unit is `agentgateway` in `ai-agentgateway`, the host is `agentgateway` and the audience stays independent of DNS, the `studio` group's servers are generated from the catalog, and a spec compares the committed JWKS with the live one.

The owner accepted it on 2026-12-15 ("accept them all").
