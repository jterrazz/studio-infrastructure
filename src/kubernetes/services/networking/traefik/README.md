# Traefik

The one door of the cluster: every route of every unit, public or private, is served by
it. It is for anyone who wonders how a hostname becomes a pod. k3s installs and runs it in
`kube-system`; this unit declares its connections and owns its values alone
(`runtime.bundled`). It answers on the tailnet for `*.internal.jterrazz.com` and
`*.staging.jterrazz.com`, and behind the Cloudflare tunnel for every public host.

## Why it is here

k3s ships Traefik, and replacing it buys nothing on one node. What matters is how it is
configured, because its LoadBalancer Service is the tailnet gate: it admits
`100.64.0.0/10` alone and allocates no NodePort
([ADR-003](../../../../../docs/decisions/003-traefiks-service-is-the-tailnet-gate.md)).
Keeping it a unit, with a manifest and a Record, means the door is declared, checked and
shown like everything behind it.

## How it works

Two entrypoints, two worlds. A route's `to` in a manifest picks one, so a request that
crossed Cloudflare can never reach a private route, and a tailnet client never uses the
public door.

```mermaid
flowchart LR
  T["Tailnet client"] -->|"443, source 100.64.0.0/10"| LB["klipper-lb"]
  LB --> WS["websecure<br/>private routes"]
  CF["Cloudflare edge"] -->|"outbound tunnel"| CFD["cloudflared"]
  CFD -->|"8090, ClusterIP traefik-tunnel"| TU["tunnel<br/>public routes"]

  WS --> R1["IngressRoute<br/>to: tailnet"]
  TU --> R2["IngressRoute<br/>to: internet"]
  R1 --> S["Service of a unit"]
  R2 --> S
```

- **`websecure`** (443) serves the wildcard certificates cert-manager issues, through the
  default TLSStore. It carries compression and security headers, no rate limit.
- **`tunnel`** (8090, plain HTTP) is a ClusterIP Service of its own, `traefik-tunnel`,
  that cloudflared alone may dial. The Cloudflare edge terminates public TLS. It carries
  the rate limit, keyed on `Cf-Connecting-Ip`.
- **`web`** (80) only redirects to `websecure`.

The access log is one JSON line per request (host, path, status, duration, router) and
the request metrics are per service and per router. Together they are the one RED signal
every routed unit has without instrumenting anything; Host > Ingress reads both.

## Boundaries

- Its shared objects (TLS options, TLSStore, Middlewares) belong to the `cluster` chart.
  `allowCrossNamespace` is false, so a route names Services and Middlewares of its own
  namespace alone, and no unit publishes another. No route is an Ingress.
- Checks dial each unit's Service directly, never through Traefik: an outage of Traefik
  reddens Traefik, not every unit behind it.
- The access log keeps no client address, no header and no query string: a visitor's IP
  or a reset link's token must not sit in the log store
  ([ADR-027](../../../../../docs/decisions/027-a-dashboard-answers-one-audience-and-its-identity-is-derived.md)).
- Public certificates are not its business; private ones are issued by
  [cert-manager](../cert-manager/README.md) and only served here.

## What was rejected

- **Another ingress controller**: one more release to own, for a single node that k3s
  already equips.
- **NodePorts**: a NodePort hit arrives from `10.42.0.1`, which the private allow-list
  admits, so every private route answered the Mac and every other OrbStack machine
  (audit of 2026-10-24). Allocation is off and the nft guard drops the range.
- **A rate limit on the tailnet entrypoint**: tailnet traffic shares one bucket, and a
  page loading hundreds of modules (OpenKnowledge, about 350) answered 429 to itself.
- **Trusting Cloudflare's CIDRs for forwarded headers**: Cloudflare never talks to
  Traefik directly. Both direct peers are pods, so the trusted range is the pod CIDR.

## What can go wrong

- **A silently ignored value opens the host ports.** The chart renders only
  `service.spec` and rejects no unknown key. After any k3s minor, which can move the
  bundled chart across a major, re-read `upstream/helm-chart-config.yaml` against the new
  schema, then check `kubectl -n kube-system get svc traefik -o yaml`: a non-empty source
  range and no `nodePort`. A spec of the platform contract asserts both.
- **A long upload cut with a 499.** `readTimeout` is 10 minutes because an image layer
  pushed over the tailnet outlived the 60 s default (studio-os, twice on 2026-10-24).
- **A moved route leaves its host unrouted for about 2 s** in one deploy. A renamed host
  is served beside its twin first ([Rename a host](../../../../../docs/guides/rename-a-host.md)).
- **The image is pinned here, not by k3s.** v3.7.22 carries security fixes Rancher's
  mirror lacked; drop the override when k3s ships it.

## Not in code

- `upstream/helm-chart-config.yaml` is a HelmChartConfig applied by the `platform_dns`
  role before Traefik's install job is awaited; k3s merges it into its own chart.
- Its version otherwise follows k3s: review both in the same change
  ([ADR-007](../../../../../docs/decisions/007-k3s-runs-single-node-on-sqlite.md)).
- A retired host's route is named `<unit>-retired-<label>` and counted by namespace and host
  during the [cutover check](../../../../../docs/guides/rename-a-host.md#5-switch-and-verify-the-clients).

## Alerts

Traefik is the door of everything and the prober does not walk through it, so these
checks are the only inside view of the door itself. A public outage is confirmed from
outside first ([Alerting](../../../../../docs/concepts/alerting.md)).

### process-up

Why: every route of the estate ends here, and the prober dials Services directly, so a dead Traefik is otherwise seen only from outside. This check says why the external monitors are red.

Respond: `kubectl -n kube-system get pods -l app.kubernetes.io/name=traefik`, then its
events and previous log. Recovered when the scrape answers and a private host loads.

### served-certificates

Why: what Traefik serves is not what cert-manager issued: a renewed certificate that the TLSStore did not pick up still expires on clients. A detail that explains a certificate warning.

Respond: compare the served chain (`openssl s_client`) with the Certificate's expiry. A
restart of Traefik reloads the store. Shown in Studio OS, it notifies nobody.

### server-errors

Why: more than 5% of 5xx across the entrypoints over ten minutes explains a burning journey budget when the cause is the door or a shared dependency rather than one unit. A detail, not a notification.

Respond: open Host > Ingress and sort errors by route. One route points at its unit;
all routes point at Traefik or the node.
