# Connections

Who may talk to whom is declared in two manifests, never one. The provider
says who it serves, the consumer says what it depends on, and a flow exists
only when both agree. This page explains that rule, the words it uses, and
how a manifest rendered on a laptop knows what the cluster offers.

> **For:** anyone opening a flow between two units or exposing a route.
> **Before:** [Units](units.md), [Networking](networking.md). **Next:**
> [the manifest reference](../reference/manifest.md#connections),
> [Security](security.md).

## Why it exists

Several stores here authenticate nothing by design: VictoriaMetrics,
VictoriaLogs, ClickHouse, Redis. The model gateway takes no client key. For
them the network is the only boundary, and a boundary the caller can open for
itself is none. So every namespace denies everything by default
([ADR-011](../decisions/011-every-namespace-is-default-deny.md)), and a flow
needs two signatures
([ADR-034](../decisions/034-a-flow-exists-when-both-sides-consent.md)).

The second benefit is documentation that cannot lie. The `consumes` list describes declared dependencies. DNS, traffic
inside a unit and probes also have rules. A policy filters ports, so two
paths sharing a listener need their own HTTP controls. studio-os draws the estate from it.

## How consent works

A unit's `connections` has two halves.

- **`exposes`**: what it offers. Each entry has a `name`, a `kind` (`http`,
  `mcp`, `tcp`) and `to`, the list of who may reach it.
- **`consumes`**: what it uses, by name.

```mermaid
sequenceDiagram
  participant P as Provider manifest
  participant C as Chart
  participant K as Consumer manifest

  P->>C: exposes mcp, to agentgateway
  K->>C: consumes openknowledge
  Note over C: both name each other

  C-->>P: ingress policy half on the provider's pods
  C-->>K: egress policy half on the consumer's pods
```

The chart renders the ingress half of the network policy on the provider and
the egress half on the consumer. Neither side can open a flow alone. For a
catalogued Service, an unapproved consumer fails its render at review time
instead of timing out in production.

```yaml
# openknowledge: the editor is the tailnet's, the MCP server the gateway's alone
connections:
  exposes:
    - { name: web, kind: http, host: openknowledge.internal.jterrazz.com, to: [tailnet] }
    - { name: mcp, kind: mcp, path: /mcp, to: [agentgateway] }
---
# agentgateway: the other signature of the second flow
connections:
  consumes: [openknowledge]
```

## The words

What a provider may write in `to`:

| Word | Means |
| --- | --- |
| `internet` | the tunnel entrypoint, and a public DNS record |
| `tailnet` | the private entrypoint |
| `applications` | every application namespace (the telemetry collector's intake) |
| `apiserver` | the Kubernetes API server (a webhook) |
| a unit's name | that unit's pods |

What a consumer may write in `consumes`:

| Word | Means | Who may write it |
| --- | --- | --- |
| a service's name | that service, resolved through the catalog | anyone |
| a contract, such as `telemetry` or `gateway-ai` | its provider, plus the variables it injects | anyone |
| `{ application: <name> }` | an application, which no catalog lists | anyone |
| `internet` | the public internet, private ranges excluded | anyone |
| `records`, `checked-units` | a grant of the platform ([The boundary](boundary.md)) | the applications the policy names |
| `apiserver`, `anywhere`, an address | the API server, any address, one address and its ports | a service only |

## Contracts inject their own address

An `exposes` entry that carries a `capability` block becomes a named contract
others consume. Writing `consumes: [telemetry]` gives a workload
`OTEL_EXPORTER_OTLP_ENDPOINT` and egress to the collector. Writing
`consumes: [gateway-ai]` gives `GATEWAY_AI_BASE_URL` and egress to the model
gateway. An application writes a word, never an address, and the word names
the contract, not the software that provides it ([Names](names.md)).

## The catalog

A manifest is rendered in many places that cannot see the cluster: a unit
test, `make render-diff`, an application's own CI. Yet resolving
`consumes: [openknowledge]` needs that service's namespace, labels and ports.

The answer is the catalog: the Record of every service, generated from the
tree into the chart (`files/generated/catalog.yaml`) by `make generate`, and
refused by `make check` when stale. Every renderer sees exactly what a deploy
sees. The price is latency: a change to what a service exposes reaches an
application only at the chart version it pins.

```mermaid
flowchart LR
  tree["service manifests"] -- "make generate" --> catalog["catalog.yaml<br/>in the chart"]
  catalog --> render["any render:<br/>tests, render-diff, app CI, deploy"]
  tree -- "deploy" --> records["Records in the cluster"]
  records --> readers["prober, studio-os"]
```

The catalog and the Records have the same shape and different readers: the
catalog is frozen with a chart version for offline renders, the Records are
live for what runs.

## Routes

An `http` or `mcp` entry with a `host` is a Traefik route, and its `to` picks
the entrypoint. Options shape it: `path`, `stripPrefix`, `redirectTo`,
`except` (a prefix left off the route, so what listens there is reachable in
the cluster alone). A host under a private zone uses that zone's wildcard
certificate; a public host gets its DNS record from the route itself.

An application's host must also be granted to it by the platform, in
`src/kubernetes/policy/applications.yaml`. Consent again: the application
asks for a route, the platform grants the name, and nothing else stops one
application from answering for another's hostname.

## Inside a namespace

Two units that share a capability's namespace do not reach each other unless
one exposes to the other. The workloads of one unit do. Ports are pod ports
everywhere: the cluster's network plugin judges a policy after address
translation, so the Service, the route and the policy all carry the number
the container listens on.

A scrape is consent too. `scrape: /metrics` on an entry whose `to` names
`victoria-metrics` annotates the pods that VictoriaMetrics then discovers.

## What was rejected

- **One-sided policies**, written by the consumer or by a central file. The
  first lets a caller grant itself access; the second is a list of units in a
  mechanism, which rule 7 of [Principles](principles.md) forbids.
- **Resolving against the live cluster** with Helm's `lookup`: invisible to
  every offline render.
- **Addresses in application manifests.** A hostname in a manifest breaks at
  the first rename; a contract word does not.

## What can go wrong

- **A provider and its consumer switch apart.** During the cutover an
  application kept calling a service under its former name for three hours.
  Both ends of a flow move in the same window.
- **Egress is narrowed, not closed.** A unit that consumes `internet` can
  dial any public address.
- **A stale chart pin.** An application on an older chart renders against an
  older catalog and may miss a new consumer entry until it moves its pin.

## Where it lives

- The templates: `src/kubernetes/charts/manifest/templates/_flows.tpl` and
  `network-policy.yaml`, proved by the chart's `network_test.yaml` and
  `grants_test.yaml` suites.
- The baselines of every platform namespace: `src/kubernetes/charts/cluster/`.
- The live proof that selectors match real pods:
  `specs/specs/cluster/network-policies/selectors.test.ts`.
