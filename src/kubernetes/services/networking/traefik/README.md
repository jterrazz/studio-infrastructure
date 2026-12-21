# Traefik

The door of the cluster: it receives every web request, public or private, and
hands it to the right service. Each unit gets a hostname from it by declaring a
route, with no web server of its own to expose.

k3s installs and runs it, in `kube-system`. This unit only declares its
connections and its settings (`runtime.bundled`).

## Why it is here

k3s ships Traefik ([upstream](https://traefik.io/traefik/)), and replacing it buys
nothing on one node. What matters is its settings, because its Service is also the
gate of the private network: it admits the tailnet's addresses, `100.64.0.0/10`,
and no others
([ADR-003](../../../../../docs/decisions/003-traefiks-service-is-the-tailnet-gate.md)).

As a unit, the door is declared, checked and shown like everything behind it.

## How it works

There are two doors for two kinds of visitor. The `to` of a route picks one. A
request from the internet can therefore never reach a private route.

```mermaid
flowchart LR
  T["Tailnet client"] -->|"443"| LB["k3s load balancer<br/>tailnet addresses only"]
  LB --> WS["websecure<br/>private routes"]
  CF["Cloudflare edge"] -->|"outbound tunnel"| CFD["cloudflared"]
  CFD -->|"8090"| TU["tunnel<br/>public routes"]

  WS --> R1["Route<br/>to: tailnet"]
  TU --> R2["Route<br/>to: internet"]
  R1 --> S["Service of a unit"]
  R2 --> S
```

| Entrypoint | For | TLS | Rate limit |
| --- | --- | --- | --- |
| `websecure`, 443 | the tailnet | here, with the wildcards of [cert-manager](../cert-manager/README.md) | none |
| `tunnel`, 8090 | the internet, through cloudflared alone | at Cloudflare | per visitor address |
| `web`, 80 | nobody: it redirects to `websecure` | | |

Both real doors compress answers and add security headers. The `tunnel` door has a
Service of its own, `traefik-tunnel`, which the private network cannot reach.

**Every routed unit is measured for free.** Traefik counts requests, errors and
durations per service and per route. It also writes one JSON line per request. The
dashboard Host > Ingress reads both.

## Boundaries

- **A route stays in its namespace.** It can name only Services and Middlewares of
  its own namespace, so no unit can publish another. The shared objects belong to
  the `cluster` chart. Kubernetes Ingress objects are ignored.
- **Checks do not pass through it.** They call each unit directly, so an outage of
  Traefik does not make every unit look broken.
- **The access log is anonymous.** It keeps no client address, no header and no
  query string. A visitor's address or the token of a reset link must not sit in
  the logs
  ([ADR-027](../../../../../docs/decisions/027-a-dashboard-answers-one-audience-and-its-identity-is-derived.md)).

## What was rejected

- **Another ingress controller.** One more release to own, on a node k3s already
  equips.
- **NodePorts.** Their traffic arrives from an address inside the cluster, which
  the private filter let through. Every private route answered the Mac and the
  other OrbStack machines (audit of 24 October 2026). They are off, and the node's
  firewall drops their range.
- **A rate limit on the private door.** The whole tailnet would share one
  allowance. OpenKnowledge loads about 350 modules, and was refused by its own page.
- **Trusting Cloudflare's addresses for the visitor's real one.** Cloudflare never
  talks to Traefik directly. Its two callers are pods, so the trusted range is the
  pods' range.

## What can go wrong

- **A setting that is ignored can open the ports.** The chart reads only
  `service.spec`, and accepts unknown keys without a word. A k3s upgrade can bring
  a new major version of the chart. Compare `upstream/helm-chart-config.yaml` with
  its schema, then read `kubectl -n kube-system get svc traefik -o yaml`. It must
  show a source range and no `nodePort`. A platform spec asserts both.
- **A long upload is cut with a 499.** Pushing an image layer took longer than the
  default 60 seconds, twice on 24 October 2026. `readTimeout` is now 10 minutes.
- **A moved route leaves its host unanswered for about two seconds.** When you
  rename a host, serve both names first
  ([Rename a host](../../../../../docs/guides/rename-a-host.md)).
- **The image is pinned here, not by k3s.** v3.7.22 carries security fixes that
  Rancher's mirror lacked. Drop the override when k3s ships that version.

## Not in code

- **How the settings arrive.** The `platform_dns` role applies
  `upstream/helm-chart-config.yaml`, then waits for Traefik's install Job. k3s
  merges the file into its own chart.
- **The chart follows k3s.** Review both in the same change
  ([ADR-007](../../../../../docs/decisions/007-k3s-runs-single-node-on-sqlite.md)).
- **A retired host keeps a route for a while**, named `<unit>-retired-<label>`. Its
  requests are counted during the
  [cutover check](../../../../../docs/guides/rename-a-host.md#5-move-the-clients-then-look-for-others).

## Alerts

The prober does not pass through Traefik, so these checks are the only view of the
door from the inside. Confirm a public outage from outside first
([Alerting](../../../../../docs/concepts/alerting.md)).

### process-up

Why: every site, public and private, goes through Traefik. If it is dead, all of them are down, while the checks of the units stay green because they do not use the door.

Respond: run
`kubectl -n kube-system get pods -l app.kubernetes.io/name=traefik`, then read the
pod's events and its previous log. Recovered when the scrape answers and a private
site loads.

### served-certificates

Why: Traefik still serves a certificate with under 14 days left. cert-manager may have renewed it, but clients see the old one and will be refused when it expires.

Respond: compare what is served (`openssl s_client`) with the expiry of the
Certificate object. If only the served one is old, restart Traefik to reload it.
If both are old, follow `host-certificate-expiring` of
[host](../../../host/README.md#host-certificate-expiring). Recovered when clients
receive the new expiry.

### server-errors

Why: over 5% of all requests have failed with a server error for ten minutes. When several sites fail together, the cause is the door or something they share.

Respond: open Host > Ingress and sort the errors by route. One route points to its
unit. All routes point to Traefik or the node. Recovered when the share is under
5%.
