# ADR-001: Certificates are issued over DNS-01

**Status:** Accepted
**Date:** 2026-05-10

## Context

A private host needs a certificate browsers trust. cert-manager, the tool that
issues certificates in the cluster, gets them from Let's Encrypt, which first
asks for a proof that we control the name.

The usual proof, HTTP-01, serves a token on port 80 of that name. It cannot work
here: the cluster has no public inbound path. Public traffic arrives through the
Cloudflare tunnel, and a private host resolves to an address of the tailnet, the
private network. Let's Encrypt can never reach it. Passing the challenge through
the tunnel would take one Public Hostname per private host.

## Decision

Certificates are proved over DNS-01, by writing a record in the Cloudflare zone,
and only two exist: the wildcards `*.internal.jterrazz.com` and
`*.staging.jterrazz.com`.

- **One issuer**, the ClusterIssuer `letsencrypt-production`, solves the
  challenge through the Cloudflare API.
- **The `traefik-manifest` release requests both**, from Traefik's `*.zone`
  entries. Traefik's default TLSStore serves them to every private route, by the
  name the client asks for (SNI). A private route therefore writes only
  `tls: {}`.
- **No route gets a certificate of its own.** A public route's TLS ends at
  Cloudflare's edge, and cloudflared reaches Traefik's `tunnel` entrypoint over
  plain HTTP (until 2026-10-25 it used HTTPS with `noTLSVerify`, ADR-026). Nobody
  checked a certificate there. Certificates per host also published every
  hostname in the public certificate logs, and left a gap while each was issued.
- **The private wildcards are not proxied by Cloudflare.** Its Universal SSL
  stops at `*.jterrazz.com`, while a name such as `grafana.internal.jterrazz.com`
  has two labels.
- **cert-manager may call out** to the Cloudflare API, and to public DNS to check
  that its record has propagated. Its NetworkPolicy grants both.

## Consequences

- Private hosts have publicly trusted certificates and stay unreachable from the
  internet.
- The Cloudflare token can write DNS records in the zone. It is an Infisical
  secret, fetched by the deploy.
- cert-manager owns every ACME TXT record. None belongs in `dns_records`.

## Revisions

Revised 2026-12-15: paths and releases follow the unit folders ([ADR-033](033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)).

Revised 2026-10-25: two wildcards and the default TLSStore replace every per-host
certificate; the staging issuer and the zone list went.

Written 2026-10-24 from the comments in
`src/kubernetes/services/networking/cert-manager/upstream/issuers.yaml` and the network policies that
this record replaces. DNS-01 itself dates from the first cert-manager setup
(2025-12-30, 587d6df); it became the only possible answer when public 80/443
closed (6dc3915).
