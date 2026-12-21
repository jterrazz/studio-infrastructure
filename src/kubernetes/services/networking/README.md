# Networking

There are two ways into the cluster, and neither is an open port. The public arrives through a tunnel
the cluster dials out. Everyone else comes over the tailnet, a private network.

The machine sits behind a home connection. Opening a port would publish that address and make a Mac an
internet-facing server. With no inbound path, there is no firewall rule to get wrong
([ADR-006](../../../../docs/decisions/006-the-host-has-no-public-inbound-path.md)).

## The two ways in

```mermaid
flowchart LR
  visitor(["Visitor"]) --> edge["Cloudflare edge<br/>filters, ends TLS"]
  edge == "tunnel" ==> cfd["cloudflared"]
  cfd --> tun["Traefik<br/>entrypoint: tunnel"]
  tun --> pub["Public routes"]

  peer(["Founder, agent, CI<br/>on the tailnet"]) --> web["Traefik<br/>entrypoint: websecure"]
  web --> priv["Private routes"]
```

- **Public.** [cloudflared](cloudflared/README.md) keeps a connection open to Cloudflare from the inside.
  Requests come down it, to an entrypoint nobody else can reach.
- **Private.** A device on the tailnet resolves a private host to the node's tailnet address, and enters
  [Traefik](traefik/README.md) by the other entrypoint, which admits the tailnet alone.

**One word in a manifest picks the side**: `to: [internet]` or `to: [tailnet]`. Neither path reaches the
other's entrypoint, so a DNS mistake cannot publish a private route.

| Zone | Reached from | Certificate |
| --- | --- | --- |
| `*.internal.jterrazz.com`, `*.staging.jterrazz.com` | the tailnet | one wildcard each, issued here by [cert-manager](cert-manager/README.md) |
| any other host | the internet | Cloudflare's, at the edge |

**A name protects nothing.** A staging host exposed `to: [internet]` would be on the public entrance. The
live tests look for exactly that. For every host and its audience, run `make -s generate VIEW=hosts`.

## Who writes each DNS record

One writer each, so nobody wonders who will overwrite an edit.

| Record | Writer | When |
| --- | --- | --- |
| a public host | [external-dns](external-dns/README.md), from the unit's route | seconds after the route exists |
| the two private wildcards, the tunnel's alias | Ansible | every platform deploy |
| certificate challenges | cert-manager | at each issue or renewal |

A new private host needs no DNS change: the wildcard covers it. **A removed public host needs one by
hand**, because external-dns never deletes a record. A controller that can delete could empty a zone on
one bad render ([how](../../../../docs/guides/operate.md#remove-a-public-route)).

Inside the cluster, CoreDNS answers both private zones itself
([ADR-012](../../../../docs/decisions/012-private-hostnames-are-wildcard-zones.md)).

## What the edge filters

Cloudflare blocks a request for a private name sent to a public address, and limits bursts from one
address. The rules are [one file of the policy](../../policy/README.md#the-edge), rewritten at each deploy.

## What was rejected

- **A public address behind a firewall.** One wrong rule exposes everything.
- **One certificate per host.** It published every private hostname in public certificate logs.
- **TLS between the tunnel and Traefik.** That hop is inside the cluster, and nothing checked the
  certificate.

## What can go wrong

| Symptom | Likely cause |
| --- | --- |
| Public sites answer 530 or 502 | the tunnel or the machine is down |
| A new public host does not resolve | its route does not exist yet, or external-dns cannot reach Cloudflare |
| A private host is unreachable from a laptop | the laptop is off the tailnet, or its tailnet DNS is off |
| Pods fail to resolve public names | an upstream resolver refuses the cluster ([DNS](../../../../docs/guides/operate.md#dns-on-the-node)) |
