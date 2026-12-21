# Networking

There are two ways into the cluster, and neither is an open port. The public
arrives through a tunnel the cluster dials out. Everyone else comes over a
private network, the tailnet.

> **Reach** · **Networking** · [Connections](connections.md) ·
> [Gateways](gateways.md)

## Why no open port

The machine sits behind a home connection. Opening a port would publish that
address and make a Mac an internet-facing server. With no inbound path at all,
there is no firewall rule to get wrong
([ADR-006](../decisions/006-the-host-has-no-public-inbound-path.md)).

## The two paths

```mermaid
flowchart LR
  visitor(["Visitor"]) --> edge["Cloudflare edge<br/>filters, ends TLS"]
  edge == "tunnel" ==> cfd["cloudflared"]
  cfd --> tun["Traefik<br/>entrypoint: tunnel"]
  tun --> pub["Public routes"]

  peer(["Founder, agent, CI<br/>on the tailnet"]) --> web["Traefik<br/>entrypoint: websecure"]
  web --> priv["Private routes"]
```

**Public.** `cloudflared`, a pod, keeps a connection open to Cloudflare from the
inside. Requests come down it and enter Traefik on an entrypoint only
`cloudflared` can reach
([ADR-002](../decisions/002-public-traffic-enters-through-a-cloudflare-tunnel.md)).

**Private.** A device on the tailnet resolves a private hostname to the node's
tailnet address and enters Traefik on the other entrypoint, which admits the
tailnet's address range alone
([ADR-003](../decisions/003-traefiks-service-is-the-tailnet-gate.md)).

**The split is the boundary.** One word in a unit's manifest picks the side:
`to: [internet]` or `to: [tailnet]`. Neither path can reach the other's
entrypoint, so a DNS mistake cannot publish a private route.

## Zones

| Zone | Reachable from | Certificate |
| --- | --- | --- |
| `*.internal.jterrazz.com` | the tailnet | one wildcard, issued here |
| `*.staging.jterrazz.com` | the tailnet | one wildcard, issued here |
| any other host | the internet | Cloudflare's, at the edge |

A name alone protects nothing. A staging host exposed `to: [internet]` would sit
on the public entrance, with only the edge's rule left to stop it. The
platform's tests look for exactly that.

## Who writes each DNS record

Each record has one writer, so nobody wonders who will overwrite an edit.

| Record | Writer | When |
| --- | --- | --- |
| a public host | external-dns, from the unit's route | seconds after the route exists |
| the two private wildcards, the tunnel's alias | Ansible | every platform deploy |
| certificate challenges | cert-manager | at each issue or renewal |

A new private host therefore needs no DNS change: the wildcard already covers
it. A removed public host does need one, because external-dns never deletes a
record: a controller that can delete could empty a zone on one bad render
([ADR-026](../decisions/026-a-public-route-is-published-by-its-ingressroute.md)).

Inside the cluster, CoreDNS answers both private zones itself, by pattern
([ADR-012](../decisions/012-private-hostnames-are-wildcard-zones.md)).

## What the edge filters

Cloudflare sees a public request before the cluster does. Three rules apply
there, from one file, `src/kubernetes/policy/cloudflare.yaml`:

- a request for a private hostname sent to a public address is blocked;
- a burst from one address is rate limited, counted per Cloudflare location,
  pages and assets included. Clients behind a shared address
  share the allowance;
- an account-wide allow list may bypass both, so any entry absent from the
  file is removed.

Each platform deploy rewrites these rules. An edit made in the console
disappears at the next one. Cloudflare's default protection is left alone.

## Certificates

The two wildcards are issued by Let's Encrypt over DNS, the only challenge
that works for a host the internet cannot reach
([ADR-001](../decisions/001-certificates-are-issued-over-dns-01.md)).

## What was rejected

- **A public address behind a firewall.** One wrong rule exposes everything.
- **One certificate per host.** It published every private hostname in public
  certificate logs.
- **TLS between the tunnel and Traefik.** That hop is inside the cluster, and
  nothing checked the certificate.

## What can go wrong

| Symptom | Likely cause |
| --- | --- |
| Public sites answer 530 or 502 | the tunnel or the machine is down |
| A new public host does not resolve | its route does not exist yet, or external-dns cannot reach Cloudflare |
| A private host is unreachable from a laptop | the laptop is off the tailnet, or its tailnet DNS is off |
| Pods fail to resolve public names | an upstream resolver refuses the cluster ([Operate](../guides/operate.md#dns-on-the-node)) |

## Where it lives

The four tools are under `src/kubernetes/services/networking/`. The proof is
`specs/specs/api/`, run once from the tailnet and once from the internet.
To change an edge rule: [Check the edge](../guides/check-the-edge.md).
