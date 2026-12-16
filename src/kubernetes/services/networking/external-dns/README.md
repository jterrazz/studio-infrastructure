# external-dns

Writes, for every public route, a proxied CNAME in Cloudflare from the route's host to
the tunnel's one alias, `tunnel.jterrazz.com`.

## Why it is here

A public host exists when its IngressRoute does, and stops when it goes: the record
follows the route, so nobody keeps a list of public hostnames
([ADR-026](../../../../../docs/decisions/026-a-public-route-is-published-by-its-ingressroute.md)).

## Boundaries

- It reads IngressRoutes carrying the `external-dns.alpha.kubernetes.io/target`
  annotation, which `charts/manifest` writes on a `to: [internet]` entry alone.
- It owns those records and no other: the zone apex records and the tunnel alias are the
  `cloudflare` role's (`dns_records` in `group_vars/all/dns.yml`); the private zones are
  answered by CoreDNS inside and a wildcard outside.
- It deletes what it created: a route removed takes its record with it.

## Not in code

- From app 0.22 external-dns reads only the `external-dns.kubernetes.io/` annotation prefix;
  the routes still carry `external-dns.alpha.kubernetes.io/target`, so
  `--enable-legacy-annotation-prefix` is on. That was the 2026-10-25 "no endpoint" symptom.
  Move the routes to the new prefix before upstream removes the flag.
- Its token, `CLOUDFLARE_RECORDS_TOKEN`, edits DNS on every public zone and the tunnel;
  the deploy reads the same token for the records of no release.
- A new public zone needs its zone in Cloudflare and in the token's scope first
  ([Develop](../../../../../docs/guides/develop.md#dns-has-exactly-three-owners)).

## Alerts

There is no dedicated service check. For a public name failure, inspect the
authoritative answer, desired route and reconciliation errors. Confirm the
expected record and a fresh public monitor result after propagation.
