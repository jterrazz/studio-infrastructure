# ADR-026: A public route is published by its IngressRoute

**Status:** Accepted
**Date:** 2026-10-25

## Context

Until 2026-10-25, a public hostname was three things kept in step by hand: a
rule clicked into the tunnel's Zero Trust console, the CNAME that click
created, and the application's IngressRoute (Traefik's route object).

Traefik also served public and private routes on one entrypoint, `websecure`.
Both the tailnet (the private network) and cloudflared (the tunnel's pod)
reached it. Two guards kept a request from Cloudflare off a private host:

- the `private-access` address allow list, which could not tell the two
  sources apart, since both arrived from pod addresses;
- a `!HeaderRegexp(Cf-Ray)` clause, repeated on every private route.

The console still held rules for hosts long gone (`clawrr.com`,
`clawssify.com`). Nothing in the cluster could say which hostnames were public.

## Decision

A public hostname is declared once, by its route. The route decides which
entrance serves it, and external-dns writes its DNS record.

- **Two entrypoints, one per audience.** A public route sits on `tunnel` alone:
  plain HTTP on pod port 8090, behind the ClusterIP Service `traefik-tunnel`. A
  private route sits on `websecure` alone, with the private zones' wildcard
  certificates.
- **The network enforces the split.** The policy `allow-traefik-ingress` admits
  cloudflared to 8090 only, and the tailnet's load balancer pods to 8000 and
  8443 only. A request from the edge has no private route to match, so both
  former guards are gone.
- **One template chooses.** `charts/manifest/templates/routes.yaml` reads the
  entry's `to:`, `internet` or `tailnet`.
- **The tunnel has one rule**, a catch-all to
  `http://traefik-tunnel.kube-system.svc.cluster.local:80`, kept in place by
  the `controller_dns` role.
- **That hop is plain HTTP.** The edge ends TLS
  ([ADR-001](001-certificates-are-issued-over-dns-01.md)), and the HTTPS it
  replaced used `noTLSVerify`, so it authenticated nothing. Traefik trusts
  cloudflared's forwarded headers, so applications still see
  `X-Forwarded-Proto: https`.
- **Each job has its own account token.** external-dns and `controller_dns`
  share one for DNS, cert-manager has one for its challenges, and a third edits
  the tunnel ([Rotate a credential](../guides/rotate-a-credential.md#1-rotate-by-kind)).

### How a record is written

The manifest chart stamps
`external-dns.alpha.kubernetes.io/target: tunnel.jterrazz.com` on public routes
alone. external-dns watches for it and writes a proxied CNAME from each host to
`tunnel.jterrazz.com`, in whichever of our zones holds the host.

`tunnel.jterrazz.com` is an alias that `controller_dns` writes from
`CLOUDFLARE_TUNNEL_ID`. Cloudflare follows a proxied CNAME across the zones of
one account, so no application needs to know the tunnel's id.

### Why external-dns never deletes

external-dns runs `upsert-only`: it creates and updates, and never deletes.

From version 0.22 it reads only the `external-dns.kubernetes.io/` annotation
prefix, so it saw none of our routes. On its first start under `sync`, version
0.23 therefore deleted every public record it owned. Every public host was down
for about two minutes, until the records were recreated by hand. Under
`upsert-only`, an empty source changes nothing.

It stayed pinned to 0.21 until 2026-12-16. The chart now runs 1.24.0 with
`--enable-legacy-annotation-prefix`, a migration aid that upstream will remove.

## Consequences

- **A new public host is one entry**: `exposes` with its `host` and
  `to: [internet]`, granted to an application in `policy/applications.yaml`. Its
  record appears within seconds of the deploy, proved live with a probe route on
  2026-10-25.
- **A host in a zone the token cannot edit fails quietly**: in external-dns's
  log, not in the application's deploy.
- **A removed route leaves its CNAME behind.** It leads to a tunnel that answers
  404, and is [deleted by hand](../guides/operate.md#remove-a-public-route).
- **The platform's tests check the split** (`policy/traefik/entrypoints.test.ts`):
  every route sits on exactly one entrypoint, no private host is on `tunnel`, no
  tunnel route has TLS, and a route is published exactly when it is on the
  tunnel.
- **An external-dns upgrade needs a `--dry-run` against the live routes first.**
  The rehearsal of 2026-12-15 found the cause of the 0.23 incident, and proved
  that 0.24 with the legacy flag generates the same 9 endpoints as 0.21.
- **Still open**: moving the routes to the new annotation prefix before upstream
  drops the flag.

## Revisions

Revised 2026-12-16: the route template is the manifest chart's, keyed on `to:`; external-dns left its 0.21 pin for chart 1.24.0 with the legacy annotation prefix.

Revised 2026-12-18 to separate tunnel administration from DNS updates.
