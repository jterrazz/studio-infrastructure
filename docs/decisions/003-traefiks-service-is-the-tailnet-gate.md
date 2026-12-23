# ADR-003: Traefik's Service is the tailnet gate, shaped in its HelmChartConfig

**Status:** Accepted
**Date:** 2026-05-10

## Context

Traefik, the proxy every request goes through, comes with k3s. k3s installs it
from its own chart in `kube-system`, and this repository can shape it only
through one object, a HelmChartConfig.

Traefik's Service is a LoadBalancer. k3s serves those with a small component,
klipper-lb, which binds the node's ports 80 and 443. Clients on the tailnet, the
private network, use them: a laptop, a CI runner, containerd pulling an image.
Public traffic does not; cloudflared sends it to Traefik's ClusterIP.

Two facts make those ports delicate. klipper-lb rewrites a packet's destination
before the host firewall (then UFW) sees it, so `ufw deny 443` did nothing. And
every public and private surface ends at Traefik, so its size and timeouts are
everyone's.

## Decision

Traefik's Service itself refuses any source outside the tailnet. That rule and
every other Traefik setting live in the HelmChartConfig, applied before the
deploy waits for Traefik's installation.

### The gate

- **`loadBalancerSourceRanges: 100.64.0.0/10`** makes klipper-lb reject any
  source outside the tailnet. It must sit under `service.spec`, the only part the
  chart renders. The chart does not refuse unknown keys under `service`: a
  misplaced or renamed key is silently ignored and opens the ports to any source.
- **A k3s minor upgrade owes a review of these values** against the new
  `values.schema.json`, in the same change, since it can move the bundled chart
  across a major (v38 had flat `service.*` keys, v40 and v41 nest them; v40 to
  v41 renamed only `logs.*`). After the deploy, check that
  `{.spec.loadBalancerSourceRanges}` is not empty.
- **`allocateLoadBalancerNodePorts: false`.** By default such a Service also
  opens NodePorts on every node address, which the source range does not filter.
  A request there arrives from the pod network's own gateway, which `private-access` admitted: every
  private route answered the Mac and every other OrbStack machine, among them
  Grafana, OpenPanel and the model gateway that takes no key (audit of
  2026-10-24). klipper-lb never used them.
- **The play removes the NodePorts that already exist.** The setting frees none,
  and k3s creates the Service with them. `roles/platform_dns/tasks/manifests.yml`
  removes any it finds right after Traefik installs. The platform contract
  asserts that none remain, and the host firewall drops the range regardless.

### Two audiences, two entrypoints

klipper-lb hides each tailnet client behind a pod address, and cloudflared is a
pod too. No source range can tell them apart, so the port does.

- **`allow-traefik-ingress` separates them**: klipper-lb's pods reach 8000 and
  8443 (`web`, `websecure`), cloudflared reaches 8090 (`tunnel`), and no other
  pod reaches Traefik. A private route lives on `websecure` alone, so a request
  that crossed Cloudflare never meets it.
- **Before 2026-10-25 both audiences shared `websecure`.** An address allow list,
  `private-access` (10.42.0.0/16, which admitted both), and a clause refusing the
  `Cf-Ray` header on each private route stood in for the split.
- **`allow-svclb-ingress` must allow the node's address explicitly.** Without it,
  public traffic keeps working while every tailnet client, CI included, gets
  `connection refused` on 443.

### The other settings

- **`readTimeout` is 10 minutes**, not Traefik v3's 60 seconds. An image layer
  pushed over the tailnet, often through a relay, takes longer. Traefik cut the
  body and answered 499, and buildx reported a failed push (studio-os, twice on
  2026-10-24). Cloudflare's edge already bounds slow public clients.
- **`advertisedPort` is 443.** Traefik would otherwise advertise its internal
  port, 8443, and send HTTP/3 clients to a UDP port klipper-lb does not publish.
- **Memory is requested and limited; CPU is not limited.** The chart sets
  nothing, which makes Traefik the first pod evicted when memory runs short,
  taking every surface with it. The memory limit is generous because buffers grow
  with connections. A CPU cap would throttle the bursts Traefik exists to absorb.
- **`forwardedHeaders.trustedIPs` is the pod range, 10.42.0.0/16**, on both
  entrypoints, never Cloudflare's ranges: Traefik's direct peers, klipper-lb and
  cloudflared, are pods. A wrong list silently strips the client address from
  `X-Forwarded-For` and, on `tunnel`, the edge's `X-Forwarded-Proto: https`, from
  which applications build their redirects.
- **The rate limiter keys on `Cf-Connecting-Ip`** (100 requests a second,
  burst 200, on the `tunnel` entrypoint alone). The edge sets this header and overwrites a
  client's own, so it cannot be forged. It replaced a walk through
  `X-Forwarded-For` whose exclusion list had to repeat `trustedIPs` entry for
  entry.

### The order

- **The HelmChartConfig is applied first**, before waiting for the install job.
  On a k3s upgrade the job may need the new values to succeed at all; waiting
  first deadlocked for 8 minutes.
- **The wait tolerates a missing job for 30 tries of 10 seconds**, because a
  config change makes k3s delete and recreate it. Six tries failed a deploy while
  Traefik had upgraded fine (2026-10-24).

## Consequences

- One field, under one key, restricts ports 80 and 443 to the tailnet. Every k3s
  minor upgrade is a review of this file.
- A NodePort on any Service would bypass the gate. That is why the host firewall
  drops the range and Traefik's Service allocates none.
- Tailnet clients cannot be rate limited one by one. They are few, and the
  tailnet authenticates them. Since 2026-12-14 `websecure` has no rate limit at
  all: the bucket every tailnet client shared answered 429 to a single OpenKnowledge page that loads
  about 350 modules, and the page rendered blank.
- tailscaled must not hide the source of forwarded traffic
  (`--snat-subnet-routes=false`,
  [ADR-006](006-the-host-has-no-public-inbound-path.md)). Otherwise klipper-lb
  sees the pod network's own gateway instead of a tailnet source and drops every
  connection.

## Revisions

Revised 2026-12-21, to state the rate limit as it runs.

Revised 2026-12-14: `websecure` carries no rate limit.

Revised 2026-12-16: the play that frees the NodePorts is the `platform_dns` role.

Revised 2026-12-15: the HelmChartConfig is the Traefik unit's `upstream/` file ([ADR-033](033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)).

Revised 2026-10-25: `private-access` and the Cf-Ray clause are gone; public
routes moved to a `tunnel` entrypoint cloudflared alone reaches, so `websecure`
is the tailnet's
([ADR-026](026-a-public-route-is-published-by-its-ingressroute.md)).

Revised 2026-10-25: a private route never matches a request carrying `Cf-Ray`.

Written 2026-10-24 from the comments in
`src/kubernetes/services/networking/traefik/upstream/helm-chart-config.yaml`,
`src/kubernetes/cluster/{traefik,network-policies}/`, `group_vars` and
`roles/platform` that this record replaces. The tailnet restriction dates
from the close of public 80/443 (6dc3915); the NodePort and timeout rows from
the 2026-10-24 audit and incidents.
