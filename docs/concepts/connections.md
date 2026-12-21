# Connections

A flow between two units exists only when both declare it. The provider says
whom it serves, the consumer says what it uses, and everything else is closed.

> **Reach** · [Networking](networking.md) · **Connections** ·
> [Gateways](gateways.md)

## Why two signatures

Several stores here check no password by design: VictoriaMetrics,
VictoriaLogs, ClickHouse, Redis. The model gateway takes no key either. For
them the network is the only boundary, and a boundary the caller can open for
itself is not one. So every namespace refuses everything by default, and a
flow needs both ends
([ADR-034](../decisions/034-a-flow-exists-when-both-sides-consent.md)).

It also gives documentation that cannot lie: Studio OS draws the map of the
estate from these declarations.

## How it reads

```yaml
# openknowledge: the site is for the tailnet, its MCP server for the gateway alone
connections:
  exposes:
    - { name: web, kind: http, host: openknowledge.internal.jterrazz.com, to: [tailnet] }
    - { name: mcp, kind: mcp, path: /mcp, to: [agentgateway] }
---
# agentgateway: the second signature
connections:
  consumes: [openknowledge]
```

```mermaid
flowchart LR
  P["Provider<br/>exposes, to: consumer"] --> I["opens its own<br/>incoming side"]
  C["Consumer<br/>consumes: provider"] --> E["opens its own<br/>outgoing side"]
  I --> F{{"Both: the flow exists"}}
  E --> F
```

A consumer that a service does not admit fails at review, when its manifest is
rendered, rather than timing out in production.

## The words

| In `to`, who may reach me | Means |
| --- | --- |
| `internet` | the public, through the tunnel |
| `tailnet` | devices on the private network |
| `applications` | every application |
| `apiserver` | the Kubernetes API, for a webhook |
| a unit's name | that unit |

| In `consumes`, what I use | Means |
| --- | --- |
| a service's name | that service |
| a contract: `telemetry`, `cli-proxy-api` | its provider, and the variables it injects |
| `{ application: <name> }` | an application |
| `internet` | any public address, private ranges excluded |
| `records`, `checked-units` | a right the platform grants by name ([The boundary](boundary.md)) |
| `apiserver`, `anywhere`, an address | for services only |

**A contract injects its own address.** `consumes: [telemetry]` opens the flow
to the collector and sets `OTEL_EXPORTER_OTLP_ENDPOINT`. An application never
writes a cluster hostname, so a renamed service does not break it.

**A route needs a third signature.** An application asks for a hostname in its
manifest, and the platform grants it in `policy/applications.yaml`. Without
that grant, one application could answer for another's name.

## The catalog

Rendering `consumes: [openknowledge]` requires that service's namespace, labels
and port. A test, `make diff` or an application's CI cannot ask the cluster.
So `make generate` writes the Record of every service into the chart: the
catalog. Every render, anywhere, sees the same thing.

| | Catalog | Records |
| --- | --- | --- |
| Holds | every service | every unit, applications included |
| Lives | in a chart version, frozen | in the cluster, live |
| Read by | whoever renders a manifest | the prober, Studio OS |

The cost is delay: an application sees a changed service only when it moves to
a newer chart.

## Good to know

- Workloads of one unit reach each other. Two units never do without consent,
  even in the same capability.
- Ports are always the port the container listens on: the network plugin
  judges a packet after address translation.
- A policy filters ports, not paths. Two paths on one port need their own
  control in HTTP.
- Being scraped for metrics is consent too: `scrape: /metrics` on an entry
  whose `to` names `victoria-metrics`.

## What was rejected

- **Policies written by one side**: the caller could admit itself.
- **One central list of flows**: a mechanism that names every unit.

## What can go wrong

- **The two ends move apart.** On 15 December 2026 an application called a
  renamed service for three hours. Both ends of a flow change in one window.
- **`internet` is broad.** A unit that consumes it can call any public
  address.

## Where it lives

The chart renders the policies from
`src/kubernetes/charts/manifest/templates/_flows.tpl`. Every option of an
entry is in [the manifest reference](../reference/manifest.md#connections).
