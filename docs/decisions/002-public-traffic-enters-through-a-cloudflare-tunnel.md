# ADR-002: Public traffic enters through a Cloudflare tunnel, never an open port

**Status:** Accepted
**Date:** 2026-05-10

## Context

The cluster runs in an OrbStack virtual machine on a Mac, behind a home network
translator (NAT), with no public address worth exposing. The rented host it
replaced had ports 80 and 443 open to everyone. The public sites still have to be
served: the zones `jterrazz.com`, `sig.news` and `spwn.sh`, and subdomains such
as `analytics.jterrazz.com`.

OrbStack's network had two traps for anything that dials out. Its NAT dropped
outbound UDP 443. Its pod network also broke outbound TCP 7844 to Cloudflare: the
edge reset cloudflared's handshake (`connect: connection refused`), while `curl`
from the same pod address connected.

## Decision

Public traffic enters through one Cloudflare tunnel and nothing else. cloudflared
dials Cloudflare's edge from inside, and the edge sends requests back down that
connection to Traefik's `traefik-tunnel` ClusterIP. Nothing listens on a public
address. The tunnel is managed remotely and authenticated by a token.

- **The tunnel has one catch-all rule**, to Traefik's `tunnel` entrypoint, which
  holds only the public routes. The hostnames are on the routes themselves:
  external-dns reads each one and writes its DNS record
  ([ADR-026](026-a-public-route-is-published-by-its-ingressroute.md)). Until
  2026-10-25 each hostname was a rule clicked into the Zero Trust console.
- **cloudflared is an ordinary unit** (`services/networking/cloudflared/manifest.yaml`)
  on the pod network, isolated, with egress only to the edge and to Traefik's pod
  port. Until 2026-10-25 it used the host's network to dodge the broken
  handshake. That day a probe from a plain pod completed the HTTP/2 handshake, so
  the host network, the raw manifest and the namespace's `privileged` level all
  went.
- **cloudflared chooses its protocol**: QUIC over UDP 7844, with HTTP/2 as its
  fallback. A `--protocol http2` pin, written against the NAT that dropped
  UDP 443, went once a pod registered four QUIC connections (2026-10-25).
- **One replica, with rolling updates.** A replica holds four redundant
  connections to the edge, and the old and new connectors serve together during a
  rollout. `/ready` answers 200 once one connection is up, and backs both probes.
- **The token is the only secret.** Infisical syncs it into `cloudflared-secrets`
  and the pod mounts it as a file (`--token-file`), so it appears in no
  environment variable and no command line. cloudflared reads it once, at start:
  a rotation needs `kubectl rollout restart`.

## Consequences

- The host has no inbound port, so no firewall rule guards the public path. The
  tunnel's token is the credential to protect.
- cloudflared's own release declares its egress, and `allow-traefik-ingress`
  admits it to the tunnel entrypoint alone.
- For public traffic, Traefik always sees a node or cluster address as its peer.
  That decides its `forwardedHeaders.trustedIPs`
  ([ADR-003](003-traefiks-service-is-the-tailnet-gate.md)).
- The tunnel accepts up to four connectors and balances between them. A second
  cluster with the same token would serve at once.

## Revisions

Revised 2026-12-15: cloudflared is one unit, `services/networking/cloudflared/` ([ADR-033](033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)).

Revised 2026-10-25: cloudflared is an app-chart release on pod networking, its
token a mounted file, and `platform-networking`'s allowances select cert-manager
alone, so cloudflared's egress is its own release's. Later that day the
per-hostname rules gave way to one catch-all rule to Traefik's `tunnel`
entrypoint, each record now written by external-dns
([ADR-026](026-a-public-route-is-published-by-its-ingressroute.md)).

Written 2026-10-24 from the comments in `src/kubernetes/services/cloudflared/`,
`group_vars` and `roles/platform` that this record replaces (the tunnel
landed in 10ac6e2, before public 80/443 were closed in 6dc3915).
