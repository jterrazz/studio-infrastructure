# cert-manager

Issues the wildcard certificates of the two private zones, `*.internal.jterrazz.com`
and `*.staging.jterrazz.com`, from Let's Encrypt over DNS-01, and renews them.

## Why it is here

A private host is reachable from the tailnet alone, so Let's Encrypt cannot reach it
for an HTTP challenge: the proof goes through Cloudflare's DNS instead
([ADR-001](../../../../../docs/decisions/001-certificates-are-issued-over-dns-01.md)).
One wildcard per zone means a new private host needs no certificate of its own
([ADR-012](../../../../../docs/decisions/012-private-hostnames-are-wildcard-zones.md)).

## Boundaries

- It issues what a `*.zone` entry of a manifest asks for (Traefik's `internal` and
  `staging`), and nothing an application asks: `app-namespace-admin` grants nothing on
  `cert-manager.io`.
- Public hosts are not its business: the Cloudflare edge terminates their TLS.
- It serves nothing itself: Traefik's default TLSStore serves the wildcard
  (`charts/cluster/templates/traefik/tls-store.yaml`).
- Expiry is the rule `platform-certificate-expiring` of `host/` (the unit `platform`), which names
  the certificate; its checks say whether certificates and the issuer are ready.

## Not in code

- Its DNS-01 token (`CLOUDFLARE_DNS01_TOKEN`, Zone DNS Edit on `jterrazz.com`) is read
  by the deploy from `/host` and written as `cloudflare-api-token`, since cert-manager is
  installed before the Infisical operator. Rotating it is
  [Operate](../../../../../docs/guides/operate.md#rotating-credentials).
- `upstream/issuers.yaml` is applied by `roles/releases` once the webhook answers, not
  by Helm.

## Alerts

For an unready certificate, inspect its issuer, challenge and webhook. Check the
named certificate expiry on Host and the actual served chain. Confirm readiness
and the new expiry before closing.
