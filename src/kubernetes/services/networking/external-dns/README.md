# external-dns

Writes, for every public route, a proxied CNAME in Cloudflare from the route's host to
the tunnel's one alias, `tunnel.jterrazz.com`. It is for whoever adds a public host and
wonders where its DNS record comes from. It serves nothing and answers nowhere.

## Why it is here

A public host should exist because its route does. Before 2026-10-25 every public
hostname was clicked into Cloudflare by hand, so the list of public names lived outside
git and drifted from what the cluster served. Now a manifest entry with `to: [internet]`
is the whole declaration: the chart renders the IngressRoute, and this operator publishes
its record
([ADR-026](../../../../../docs/decisions/026-a-public-route-is-published-by-its-ingressroute.md)).

## How it works

```mermaid
flowchart LR
  M["manifest.yaml<br/>exposes, to: internet"] --> C["manifest chart"]
  C --> IR["IngressRoute<br/>annotation target = tunnel.jterrazz.com"]
  IR --> ED["external-dns"]
  ED -->|"CNAME, proxied"| CF["Cloudflare DNS"]

  CF --> AL["tunnel.jterrazz.com"]
  AL --> TN["the tunnel"]
```

- It reads IngressRoutes carrying `external-dns.alpha.kubernetes.io/target`, which the
  chart writes on a `to: [internet]` entry alone. A private route is answered by its
  zone's wildcard and never reaches it.
- An IngressRoute event runs its loop at once; the five-minute interval only repairs
  drift made by hand.
- It marks what it owns with a TXT record (`txtOwnerId: studio-infrastructure`).

## Boundaries

DNS has three owners, and this is one of them:

| Records                                             | Owner                                                  |
| --------------------------------------------------- | ------------------------------------------------------ |
| each public host                                    | external-dns, off the IngressRoute                     |
| `*.internal`, `*.staging`, the alias `tunnel`       | `controller_dns` (wildcards in `dns_records`, alias in `tunnel.yml`)          |
| names inside the cluster, and the private zones seen from pods | CoreDNS                                     |

- The hosts an application may route are granted in `src/kubernetes/policy/applications.yaml`;
  the admission policy refuses a route for a host the application was not granted.
- `status.jterrazz.com` has no route here. See the
  [status page history](../../../../../docs/reference/outside.md#slack-and-better-stack).

## What was rejected

- **`policy: sync`**: a source that returns nothing makes sync delete every record it
  owns. Version 0.22 did exactly that on its first start (2026-10-25, every public host
  down for about two minutes). The policy is `upsert-only`.
- **A list of public hostnames** in a values file or in Ansible: a second home for a fact
  the route already states
  ([ADR-016](../../../../../docs/decisions/016-every-fact-has-one-home.md)).

## What can go wrong

- **A removed route leaves its record.** That is the price of `upsert-only`: the CNAME
  keeps pointing at a tunnel that answers 404. Delete it by hand, with its TXT twin
  ([Operate](../../../../../docs/guides/operate.md)).
- **The legacy annotation prefix.** From app 0.22, external-dns reads only the
  `external-dns.kubernetes.io/` prefix. The routes still carry the `alpha` one, so
  `--enable-legacy-annotation-prefix` is on (rehearsal of 2026-12-15: 9 endpoints with
  it, 0 without). Move the routes to the new prefix before upstream removes the flag.
- **A new public zone** needs [edge policy](../../../../../docs/concepts/networking.md#what-the-edge-filters) coverage.
  The DNS token covers all zones in the account.
- **It has no check.** Its unavailability is seen by `host-deployment-unavailable`, and a
  missing record by the external monitor of the host concerned.

## Not in code

- external-dns and Ansible's controller_dns role use `CLOUDFLARE_RECORDS_TOKEN`
  for DNS records. Only `CLOUDFLARE_TUNNEL_ADMIN_TOKEN` edits the tunnel
  configuration. See [Cloudflare account tokens](../../../../../docs/guides/rotate-a-credential.md#cloudflare-account-tokens).
- The zones (`jterrazz.com`, `sig.news`, `spwn.sh`) are created in Cloudflare by the
  founder.

## Alerts

There is no dedicated check or rule: nothing offers a cheap proof that a record exists
short of resolving it from outside, which the external monitors already do. For a public
name that does not resolve, read the authoritative answer, the rendered IngressRoute and
this pod's reconciliation errors, in that order. A stopped pod is
`host-deployment-unavailable` of [host](../../../host/README.md#alerts).
