# ADR-011: Every namespace is default-deny; a service declares its own flows

**Status:** Accepted
**Date:** 2026-08-30

## Context

k3s enforces NetworkPolicy, and several stores authenticate nothing:
VictoriaMetrics, VictoriaLogs and VictoriaTraces accept writes on always-on
paths, ClickHouse and Redis run without passwords (upstream design), and the
registry is the crown jewel behind htpasswd. Without policies any pod could
write junk into the telemetry stores or read them back. The policies used to
be one hand-written file per namespace naming every workload's flows, which
drifted from the services they described.

## Decision

Two layers. The `cluster` chart renders the baseline of every service
namespace and of `host`, which the helmfile derives from the tree:
default-deny in both directions, and DNS egress for every pod (to
`namespaceSelector: {}`, since a pod resolves before it knows who answers).
Nothing else is granted by namespace: two units of one namespace exchange
nothing until both manifests declare the flow. kube-system's rules, for
workloads no release of ours renders, are a file under
`charts/cluster/templates/network-policies/`. Every rule that names one
workload is declared by that service, in the `connections` block of its manifest, in one peer vocabulary
rendered by `charts/manifest` (`templates/_flows.tpl`).

The rules carry the traps already paid for:

- **Ports are pod ports.** A policy is evaluated after kube-proxy's DNAT, so
  a rule naming a Service port (Traefik's 443, Grafana's 80) applies to
  nothing, and default-deny drops the traffic with nothing logged.
- **hostNetwork clients are not pods.** The apiserver arrives as a node
  address, matched only by an ipBlock; node-exporter, hostNetwork, cannot be
  protected by a policy at all. The kubelet's probes are
  node-sourced and never filtered, so a workload that admits nothing still
  passes them.
- **The apiserver is RFC1918 twice over**: pods dial 10.43.0.1:443, DNATed to
  the node's 6443. Apiserver egress therefore uses `anywhere` with no
  `except` and lists both ports (pre- or post-DNAT is a CNI detail). Tidying
  it into `0.0.0.0/0 except RFC1918` cuts the Infisical operator off from
  writing Secrets while its fetch keeps working, which reads as "auth broke",
  and makes every cert-manager process exit at startup. A running pod keeps
  working through conntrack, so the break shows only at the next recreate.
- **Store-facing flows are named, one by one.** A telemetry store admits the
  units its `exposes ... to:` lists (Grafana, the collector, and on
  VictoriaMetrics' query port the prober and studio-os), and sharing its
  namespace grants nothing. The collector's two OTLP ports are open to
  `applications`, every application namespace, selected by its tier label.
  VictoriaMetrics' scrape egress is deliberately
  unrestricted: targets are discovered at runtime, a scraper only GETs
  `/metrics`, and each target namespace enforces its own ingress.
- **kube-system was the last namespace to get a policy**, because a wrong
  rule there takes the cluster down; it is ingress-only and every allow is a
  real path (DNS from everywhere, metrics-server from the host, the scrape
  ports, Traefik and klipper-lb as in [the Traefik record](003-traefiks-service-is-the-tailnet-gate.md)).
- **The Infisical operator gets no ingress at all**: its privilege flows
  through the apiserver, and it registers no webhook. cert-manager's webhook
  is the one admission hole (apiserver to 10250).

## Consequences

- A new service declares its flows in its manifest, and a typo'd peer fails
  to render rather than producing a policy that admits nothing.
- A flow needs both sides: the provider's `exposes ... to:` and the
  consumer's `consumes`, resolved against the generated catalog
  ([ADR-034](034-a-flow-exists-when-both-sides-consent.md)).
- The registry (Zot, no extensions enabled) makes no outbound call; its
  manifest consumes nothing, so it has no egress but DNS.
- Narrowing the collector's ingest means replacing `applications` in its
  `to:` with the applications it serves.

## Revisions

Revised 2026-12-16: the baseline is default-deny in both directions for every derived namespace, with no same-namespace allowance; every flow is a consented `connections` entry.

Revised 2026-10-25: the baselines are rendered from values by the `cluster` chart.

Revised 2026-12-15: a unit declares its flows in the `connections` block of its manifest, rendered by `charts/manifest`, and an application's namespace gets the same default-deny baseline ([ADR-034](034-a-flow-exists-when-both-sides-consent.md)).

Revised 2026-12-17 for one namespace per service (ADR-045).

Written 2026-10-24 from the comments in `src/kubernetes/cluster/network-policies/`,
the charts' `network:` blocks and the service values that this record
replaces (the per-service split landed in 1814709).
