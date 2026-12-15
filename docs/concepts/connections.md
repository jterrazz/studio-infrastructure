# Connections

Who may talk to whom, and why the answer is in two manifests rather than one.
The decision is [ADR-034](../decisions/034-a-flow-exists-when-both-sides-consent.md);
every key is [the manifest reference](../reference/manifest.md#connections).

## Consent from both sides

A unit's `connections` has two halves:

- **`exposes`**: what it offers, each entry a `name`, a `kind` (`http`, `mcp`,
  `tcp`) and `to`, the list of who may reach it;
- **`consumes`**: what it uses, by name.

A flow exists only when the provider's `to` names the consumer **and** the
consumer's `consumes` names the provider. The chart renders the ingress half
of the NetworkPolicy on the provider and the egress half on the consumer, so
neither side can open a flow alone. A consumer the provider does not admit
fails its render, at review time, instead of timing out in production.

```yaml
# openknowledge's manifest: the editor is the tailnet's, the MCP server the gateway's alone
connections:
  exposes:
    - { name: web, kind: http, host: openknowledge.internal.jterrazz.com, except: [/mcp], to: [tailnet] }
    - { name: mcp, kind: mcp, path: /mcp, to: [agentgateway] }
  consumes: [internet]
---
# agentgateway's: the other side of the second flow
connections:
  consumes: [openknowledge]
```

Why both sides: several stores authenticate nothing (VictoriaMetrics,
ClickHouse, Redis, the model gateway), so the network is their boundary, and a
boundary a consumer can open for itself is none. The provider decides who it
serves; the consumer states what it depends on, which is also what the portal
draws.

## The words

| In `to`        | Means                                                                 |
| -------------- | --------------------------------------------------------------------- |
| `internet`     | the tunnel entrypoint and a public DNS record (`http` with a `host`)  |
| `tailnet`      | the `websecure` entrypoint                                            |
| `applications` | every application namespace (the telemetry collector's ingest)        |
| `apiserver`    | the API server, from the node's address (a webhook)                   |
| a unit         | that unit's pods, by its namespace and labels                         |
| a capability   | every consumer of that capability                                      |

| In `consumes`              | Means                                                         | Who may write it |
| -------------------------- | ------------------------------------------------------------- | ---------------- |
| a unit                     | that Service, resolved through the catalog                    | anyone           |
| a capability               | its provider, plus the env it injects                         | anyone           |
| `{ application: <name> }`  | an Application, which no catalog lists                        | anyone           |
| `internet`                 | the public internet, private ranges left out                  | anyone           |
| `records`, `checked-units` | a grant, by name ([Health](health.md))                        | the portal, the prober |
| `apiserver`, `anywhere`, an address | the API server, any address, one address with ports  | a Service only   |

## Capabilities

An `exposes` entry with a `capability.env` block makes its name something
others consume, and inject: `consumes: [telemetry]` gives a workload
`OTEL_EXPORTER_OTLP_ENDPOINT` and egress to the collector; `consumes:
[gateway-ai]` gives `GATEWAY_AI_BASE_URL` and egress to cli-proxy-api. The
application writes a word, never an address. A capability is named by its
contract, the word its host carries, never by the software that provides it
(`gateway-ai`, not `cli-proxy-api`); during a rename the former name stays a
second entry that injects both variables, until no consumer writes it
(`intelligence`, `STUDIO_INTELLIGENCE_BASE_URL`: TODO.md, Retired names).

## The catalog

What `consumes` resolves against is `charts/manifest/files/catalog.yaml`: every
Service's namespace, labels, ports, consumers, capabilities and volume
directories, generated from the tree by `make catalog` and refused by
`make check` when stale. It is a file in the chart, not a `lookup` of the live
cluster, so `helm template`, the unit tests, `make render-diff` and an
application's own CI render exactly what a deploy renders. The price: a change
to what a Service exposes reaches an application only at the chart version it
pins.

## Routes

An `http` or `mcp` entry with a `host` is a Traefik route; its `to` picks the
entrypoint. `path`, `stripPrefix`, `redirectTo` and `preservePath` shape it;
`except: [/prefix]` leaves a prefix off it, so what listens there is reached in
the cluster alone (OpenKnowledge's `/mcp`); `smoke` states what its probe from
outside expects. A `*.zone` host issues that zone's wildcard certificate.
An application's host is also granted to it in `applicationHosts`
(`charts/cluster/values.yaml`), which the ownership policy reads: nothing else
stops one app from answering for another's name.

A host names the contract its client configures (`gateway-ai`, `gateway-mcp`,
`registry`) or the product a person opens (`grafana`, `plan`), never the
software behind it. Renaming one never breaks a client, in two deploys: the
old host first gains a twin entry, `retired-<its first label>`; then the
original entry moves to the new host (in one deploy, the moved route leaves the
host unrouted for about 2 s). The twin is served beside the new host and never
redirected when its clients POST (an API, an MCP door), and probed by
nothing of ours (`smoke: false`). Its route,
`<unit>-retired-<label>`, is counted by Host > Ingress, Retired hosts, and the
entry goes once it has counted no request for 7 days.

## Inside a namespace

Every namespace is default-deny, an application's included. The workloads of
one unit reach each other; two units sharing a capability's namespace do not,
unless one exposes to the other. Ports are pod ports everywhere: a
NetworkPolicy is judged after DNAT, so the Service, the route and the policy
carry the number the container listens on
([ADR-011](../decisions/011-every-namespace-is-default-deny.md)).

A scrape is consent too: `scrape: /metrics` on an entry whose `to` names
`victoria-metrics` annotates the pods VictoriaMetrics discovers.
