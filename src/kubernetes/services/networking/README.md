# Networking

Visitors reach the products, and only the founder's devices reach the tools. Both happen
on a Mac that has no open port on the internet.

[Architecture](../../../../docs/concepts/architecture.md) follows one visitor from
click to page. Here are the four tools that make it possible.

## Why there is no open port

The Mac sits behind a home connection. Opening a port would publish that address and
turn the Mac into an internet server, one wrong firewall rule away from exposing
everything. So the machine calls out, and nothing calls in
([ADR-006](../../../../docs/decisions/006-the-host-has-no-public-inbound-path.md)).

## Two ways in that never meet

| | Public | Private |
| --- | --- | --- |
| For | visitors | the founder's devices, CI |
| Comes through | a tunnel to Cloudflare | Tailscale, a private network |
| Arrives on | Traefik's `tunnel` door | Traefik's `websecure` door |
| Certificate | Cloudflare's | ours, one per private zone |
| In the manifest | `to: [internet]` | `to: [tailnet]` |

The **tailnet** is that private network. One word in a manifest picks the side. A mistake
in DNS cannot publish a private tool, because the public door does not know its route.

**A name protects nothing.** `something.staging.jterrazz.com` looks private, but written
`to: [internet]` it would be public. The live tests look for exactly that mistake.
To list every host and who can reach it, run `make -s generate VIEW=hosts`.

## Four tools, one job each

| Tool | Job |
| --- | --- |
| [cloudflared](cloudflared/README.md) | keeps the tunnel to Cloudflare open |
| [Traefik](traefik/README.md) | hands each request to the right unit |
| [external-dns](external-dns/README.md) | writes the DNS record of each public site |
| [cert-manager](cert-manager/README.md) | obtains the certificates of the private zones |

Cloudflare also filters what reaches the tunnel. Those rules are
[one file of the policy](../../policy/README.md#the-edge), applied at each deploy.

## Who writes each DNS record

One writer per record, so nobody's change is overwritten by surprise.

| Record | Writer | When |
| --- | --- | --- |
| a public host | external-dns | seconds after its route exists |
| `*.internal`, `*.staging`, the tunnel's alias | the platform deploy | every deploy |
| the proof for a certificate | cert-manager | when it issues or renews |

- **A new private host needs no DNS change.** The wildcard already covers it. Pods get the
  same names from the cluster's own DNS server, CoreDNS
  ([ADR-012](../../../../docs/decisions/012-private-hostnames-are-wildcard-zones.md)).
- **A removed public host leaves its record behind.** Nothing deletes records
  automatically, because one bad render could empty a zone.
  [Remove it by hand](../../../../docs/guides/operate.md#remove-a-public-route).

## What can go wrong

| You see | Look at |
| --- | --- |
| Every public site answers 530 or 502 | the tunnel, or the machine itself |
| A new public host does not resolve | its route, then [external-dns](external-dns/README.md#alerts) |
| A private host does not open on a laptop | is Tailscale on, with its DNS? |
| Pods cannot resolve public names | [DNS on the node](../../../../docs/guides/operate.md#dns-on-the-node) |
