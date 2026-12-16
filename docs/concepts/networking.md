# Networking

There are two ways into the cluster and neither is an open port. The public
reaches three products through a tunnel the cluster dials out. Everything
else (the consoles, staging, the API server, ssh) is reachable from the
tailnet alone. This page follows both paths and explains who owns each DNS
record and each certificate.

> **For:** anyone exposing a unit or debugging a request that does not
> arrive. **Before:** [Architecture](architecture.md). **Next:**
> [Connections](connections.md) for flows inside the cluster,
> [Security](security.md) for the gates, [Hosts](../reference/hosts.md) for
> the list.

## Why it exists in this form

The node sits behind a home connection, on a Mac. Opening a port on a router
would publish that address and make the Mac an internet-facing server. The
two paths avoid it completely: the node has no public inbound path at all
([ADR-006](../decisions/006-the-host-has-no-public-inbound-path.md)).

## The two paths

```mermaid
flowchart LR
  visitor(["Visitor"]) --> edge["Cloudflare edge<br/>TLS ends here"]
  edge == "tunnel" ==> cfd["cloudflared"]
  cfd --> tun["Traefik :tunnel"]

  peer(["Tailnet peer:<br/>founder, agent, CI"]) --> lb["Traefik LoadBalancer<br/>admits 100.64.0.0/10"]
  lb --> web["Traefik :websecure<br/>wildcard certificate"]

  tun --> pub["public routes"]
  web --> priv["private routes"]
```

**The public path.** `cloudflared` runs in the cluster and keeps an outbound
connection to the Cloudflare edge. A visitor's request ends its TLS at the
edge, travels down the tunnel, and enters Traefik on an entrypoint named
`tunnel` that only cloudflared's pods may reach
([ADR-002](../decisions/002-public-traffic-enters-through-a-cloudflare-tunnel.md)).

**The private path.** A tailnet peer resolves a private hostname to the
node's tailnet address and reaches Traefik's `websecure` entrypoint. Traefik's
Service admits the tailnet's address range and nothing else, and the node's
firewall drops the rest
([ADR-003](../decisions/003-traefiks-service-is-the-tailnet-gate.md)).

**The split is the boundary.** A route is on one entrypoint or the other,
chosen by one word in the unit's manifest: `to: [internet]` or
`to: [tailnet]`. The tunnel cannot reach `websecure`, and the tailnet range
cannot reach `tunnel`. A private route cannot leak by a DNS mistake, because
the entrypoint it sits on is unreachable from the edge.

## Zones

| Zone | Example | Reachable from | Certificate |
| --- | --- | --- | --- |
| public | `sig.news`, `jterrazz.com`, `health.jterrazz.com` | the internet | Cloudflare's, at the edge |
| `internal.jterrazz.com` | `grafana.internal.jterrazz.com` | the tailnet | one wildcard, issued here |
| `staging.jterrazz.com` | `signews.staging.jterrazz.com` | the tailnet | one wildcard, issued here |

The staging wildcard points at the tailnet. The route still needs
`to: [tailnet]`. Inspect its entrypoint before deploying. A DNS suffix
alone cannot enforce privacy.

## DNS has three owners

Each record has exactly one writer, so nobody has to wonder who will
overwrite a manual edit.

```mermaid
flowchart TB
  route["A unit's public route"] --> extdns["external-dns"]
  extdns --> cname["CNAME host -> tunnel.jterrazz.com<br/>proxied"]

  ansible["Ansible, role cloudflare"] --> wild["*.internal, *.staging -> the node's tailnet name"]
  ansible --> alias["tunnel -> the tunnel's own address"]

  cm["cert-manager"] --> acme["_acme-challenge records"]
```

- **external-dns** publishes a public host the moment its route exists, but
  leaves the record behind when the route is removed
  ([ADR-026](../decisions/026-a-public-route-is-published-by-its-ingressroute.md)).
- **Ansible** writes the three records no unit owns: the two private
  wildcards and the tunnel's alias
  ([ADR-012](../decisions/012-private-hostnames-are-wildcard-zones.md)).
- **cert-manager** writes the temporary records that prove ownership of the
  two private zones.

Inside the cluster, pods cannot follow the private wildcard out to the
tailnet's DNS. CoreDNS answers both private zones itself with the node's
tailnet address, by pattern, so no hostname is listed anywhere.

## Certificates

Two wildcard certificates cover the private routes: one wildcard per private zone, issued by Let's
Encrypt over DNS-01 and served by Traefik to every private route
([ADR-001](../decisions/001-certificates-are-issued-over-dns-01.md)). DNS-01
is the only challenge that works for a host the internet cannot reach. Public
routes have none here: their TLS ends at Cloudflare's edge.

## What was rejected

- **A public IP with a firewall.** One mistake in a rule exposes everything;
  with no inbound path there is no rule to get wrong.
- **One certificate per host.** It published every private hostname in the
  certificate transparency logs and left a gap while each one issued.
- **Per-service DNS records for private hosts.** A wildcard per zone means a
  new private host needs no DNS change at all.
- **TLS between the tunnel and Traefik.** The tunnel's own connection is
  already encrypted, and a certificate on that last hop inside the cluster was
  checked by nobody.

## What can go wrong

| Symptom | Likely cause |
| --- | --- |
| A public site answers 530 or 502 | the tunnel is down, or the node is; `cloudflared`'s check is the first to say |
| A new public host does not resolve | its route does not exist yet, or external-dns cannot reach Cloudflare |
| A private host is unreachable from a laptop | the laptop is not on the tailnet, or its tailnet DNS is off |
| A private host shows a certificate error | the wildcard was not renewed; the `host-certificate-expiring` rule fires first |
| Pods fail to resolve public names | an upstream resolver refuses the cluster ([The node](node.md)) |

A renamed hostname is a special case with its own procedure, because clients
outside the cluster hold the old name:
[Rename a host](../guides/rename-a-host.md).

## Where it lives

- The four services: the READMEs under
  `src/kubernetes/services/networking/`.
- The records Ansible owns and the resolvers:
  `src/ansible/inventories/group_vars/all/dns.yml`.
- The proof, from two vantages (a tailnet runner and a plain internet
  runner): `specs/specs/api/`, explained in [Test](../guides/test.md).
