# cloudflared

The public ingress: an outbound tunnel from the Cloudflare edge to Traefik's
`tunnel` entrypoint, with no port open on the host.

```text
client ─► Cloudflare edge ─► tunnel (QUIC) ─► cloudflared ─► Traefik :tunnel (kube-system) ─► IngressRoute
```

## Why it is here

The node has no public address; an outbound tunnel is how the internet reaches the
public routes without one. Why it runs on pod networking, over QUIC, with a token file is
[ADR-002](../../../../../docs/decisions/002-public-traffic-enters-through-a-cloudflare-tunnel.md).

## Boundaries

- It reaches Traefik's `tunnel` entrypoint and nothing else: Traefik's `tunnel` entry
  admits cloudflared alone, and a private route is never on that entrypoint.
- One catch-all rule, converged by the `cloudflare` role: it knows no hostname. Each
  public host's record is external-dns', pointing at the alias `tunnel.jterrazz.com`
  ([ADR-026](../../../../../docs/decisions/026-a-public-route-is-published-by-its-ingressroute.md)).
- TLS for public hosts ends at Cloudflare's edge.

## Not in code

Setting up a tunnel:

1. In Zero Trust, Networks, Tunnels, create a **Cloudflared** tunnel named
   `studio-infrastructure` and copy its token (`eyJ...`).
2. Store it as `CLOUDFLARE_TUNNEL_TOKEN` in Infisical, project `studio-infrastructure`,
   env `prod`, folder `/services/networking/cloudflared`.
3. Nothing else. Add no Public Hostname in the dashboard: the deploy overwrites the rules.

A tunnel load-balances up to four connectors, so a second cluster with the same token
serves at once; `kubectl scale -n services-networking deploy/cloudflared --replicas=0`
takes one out. Verify:

```bash
kubectl logs -n services-networking deploy/cloudflared --tail=30 | grep -E 'Registered|edge'
```

Rotating the token is [Operate](../../../../../docs/guides/operate.md#rotating-credentials). Its
`/metrics` are not scraped yet, so tunnel connections are not checked.

## Alerts

A disconnected tunnel affects every public journey. Check edge connections,
outbound network reachability and Traefik readiness. Compare the six public
results before acting on individual workloads. Verify a connected tunnel and green
external monitors.
