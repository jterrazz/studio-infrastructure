# ADR-011: Every namespace is default-deny; a service declares its own flows

**Status:** Accepted
**Date:** 2026-08-30

## Context

Several stores here authenticate nobody. VictoriaMetrics, VictoriaLogs and
VictoriaTraces accept writes on paths that are always open. ClickHouse and Redis
run without a password, by upstream's design. The registry has one, and is the
most valuable target. Without network rules, any pod could write junk into the
telemetry stores or read them.

k3s enforces NetworkPolicy, Kubernetes' rules on which pods may talk. They used
to be one file per namespace, written by hand and naming every workload's flows.
Those files drifted from the services they described.

## Decision

Every namespace refuses all traffic by default, in both directions, and each unit
declares its own flows in its manifest.

- **The baseline comes from the `cluster` chart**, for each service namespace and
  for `host`, which the helmfile derives from the tree. It denies everything
  except DNS, open to every pod toward any namespace, since a pod resolves a name
  before it knows who answers.
- **Sharing a namespace grants nothing.** Two units exchange nothing until both
  manifests declare the flow.
- **A unit writes its flows in `connections`**, and `charts/manifest` renders them
  (`templates/_flows.tpl`) with one vocabulary for peers.
- **`kube-system` is the exception**: no release of ours renders its workloads, so
  its rules are a file under `charts/cluster/templates/network-policies/`.

### Traps already paid for

- **Ports are the pod's ports.** A policy is judged after the Service's address
  is translated. A rule naming a Service port (Traefik's 443, Grafana's 80) matches
  nothing, and the traffic is dropped with nothing logged.
- **A client on the host's network is not a pod.** The API server arrives as a
  node address, which only an address range matches. node-exporter, on the host's
  network, cannot be protected by a policy at all. The kubelet's probes also come
  from the node and are never filtered, so a workload that admits nothing still
  passes them.
- **The API server has two private addresses.** Pods dial the API's address
  inside the cluster, on port 443, which becomes the node's 6443. Egress to it uses `anywhere` with no exception and
  lists both ports, since which one is judged depends on the network plugin.
- **Do not tidy that into "everything except private ranges".** The Infisical
  operator could no longer write Secrets while still fetching them, which looks
  like broken authentication, and every cert-manager process would exit at
  startup. A running pod keeps its open connections, so the break shows only when
  it is recreated.
- **Flows to a store are named one by one.** A telemetry store admits the units
  its `exposes ... to:` lists: Grafana, the collector and, on VictoriaMetrics'
  query port, the prober and studio-os.
- **The collector's two OTLP ports are open to `applications`**, every application
  namespace, selected by its tier label.
- **VictoriaMetrics may dial anything to scrape.** It finds its targets while
  running, only reads `/metrics`, and each target's namespace judges its side.
- **`kube-system` got its policy last**, because a wrong rule there takes the
  cluster down. It restricts incoming traffic only, and every allowance is a real
  path: DNS from everywhere, metrics-server from the host, the scrape ports,
  Traefik and klipper-lb ([ADR-003](003-traefiks-service-is-the-tailnet-gate.md)).
- **The Infisical operator accepts no connection.** It acts through the API server
  and registers no webhook. cert-manager's webhook is the one opening for
  admission (API server to 10250).

## Consequences

- A new service declares its flows in its manifest. A misspelled peer fails to
  render, instead of producing a rule that admits nothing.
- A flow needs both sides, the provider's `exposes ... to:` and the consumer's
  `consumes`, checked against the generated catalog
  ([ADR-034](034-a-flow-exists-when-both-sides-consent.md)).
- The registry (Zot, with no extension enabled) dials nobody. Its manifest
  consumes nothing, so its only egress is DNS.
- To narrow who may send telemetry, replace `applications` in the collector's
  `to:` with the applications it serves.

## Revisions

Revised 2026-12-16: the baseline is default-deny in both directions for every derived namespace, with no same-namespace allowance; every flow is a consented `connections` entry.

Revised 2026-10-25: the baselines are rendered from values by the `cluster` chart.

Revised 2026-12-15: a unit declares its flows in the `connections` block of its manifest, rendered by `charts/manifest`, and an application's namespace gets the same default-deny baseline ([ADR-034](034-a-flow-exists-when-both-sides-consent.md)).

Revised 2026-12-17 for one namespace per service (ADR-045).

Written 2026-10-24 from the comments in `src/kubernetes/cluster/network-policies/`,
the charts' `network:` blocks and the service values that this record
replaces (the per-service split landed in 1814709).
