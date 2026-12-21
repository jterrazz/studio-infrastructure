# external-dns

Writes the DNS record of every public site. When a manifest opens a route to the
internet, its name starts to resolve with nobody opening Cloudflare's console.

It is an operator ([upstream](https://kubernetes-sigs.github.io/external-dns/)):
it watches the cluster's routes and serves no page.

## Why it is here

A public name should exist because its route does. Until 25 October 2026, each
name was typed into Cloudflare by hand. The list lived outside git and drifted
from what the cluster served.

Now `to: [internet]` in a manifest is the whole declaration. The chart renders the
route, and this operator publishes its record
([ADR-026](../../../../../docs/decisions/026-a-public-route-is-published-by-its-ingressroute.md)).

## How it works

```mermaid
flowchart LR
  M["manifest.yaml<br/>to: internet"] --> C["manifest chart"]
  C --> IR["IngressRoute<br/>target: tunnel.jterrazz.com"]
  IR --> ED["external-dns"]
  ED -->|"CNAME, proxied"| CF["Cloudflare DNS"]

  CF --> AL["tunnel.jterrazz.com"]
  AL --> TN["the tunnel"]
```

- **It reads one annotation**, `external-dns.alpha.kubernetes.io/target`. The
  chart writes it on public routes alone. Private routes are covered by the
  wildcard of their zone.
- **It acts as soon as a route changes.** Every five minutes it also repairs what
  was changed by hand.
- **It signs what it owns** with a TXT record beside each name
  (`txtOwnerId: studio-infrastructure`).

## Boundaries

DNS has three writers, and this is one of them:

| Records | Written by |
| --- | --- |
| each public host | external-dns, from the route |
| `*.internal`, `*.staging` and the alias `tunnel` | the `controller_dns` role |
| names inside the cluster, and the private zones as pods see them | CoreDNS |

- **It does not decide who may use a name.** The hosts of each application are
  granted in `src/kubernetes/policy/applications.yaml`. Admission refuses a route
  for any other host.
- **`status.jterrazz.com` has no route here.** See the
  [status page history](../../../../../docs/reference/outside.md#slack-and-better-stack).

## What was rejected

- **Deleting records automatically** (`policy: sync`). If its source returns
  nothing, it deletes every record it owns. Version 0.22 did that on its first
  start, on 25 October 2026: every public site was down for about two minutes.
  The policy is `upsert-only`, which creates and updates but never deletes.
- **A list of public names in a file.** The route already states the fact, and a
  fact has one home
  ([ADR-016](../../../../../docs/decisions/016-every-fact-has-one-home.md)).

## What can go wrong

- **A removed route leaves its record behind.** This is the price of
  `upsert-only`: the name still points to the tunnel, which answers 404. Delete the
  record and its TXT twin by hand
  ([Remove a public route](../../../../../docs/guides/operate.md#remove-a-public-route)).
- **An upgrade could make it ignore every route.** Since version 0.22 it reads
  annotations under a new prefix. Our routes carry the old one, so the flag
  `--enable-legacy-annotation-prefix` is on. In a rehearsal on 15 December 2026 it
  found 9 names with the flag and none without. Move the routes to the new prefix
  before upstream removes the flag.
- **A new public zone has no protection by default.** The DNS token covers every
  zone of the account, but the zone also needs
  [the edge's filters](../../../../../docs/concepts/networking.md#what-the-edge-filters).

## Not in code

- **The token** is `CLOUDFLARE_RECORDS_TOKEN`, shared with the `controller_dns`
  role. It writes DNS records only. The tunnel's configuration needs another one.
  See [Rotate a credential](../../../../../docs/guides/rotate-a-credential.md#1-rotate-by-kind).
- **The zones** `jterrazz.com`, `sig.news` and `spwn.sh` are created in Cloudflare
  by the founder.

## Alerts

It has no check and no rule of its own. Only a lookup from outside proves that a
record exists, and the external monitors already do that. A stopped pod raises
`host-deployment-unavailable`, a rule of [host](../../../host/README.md#alerts).

When a public name does not resolve, read three things in this order:

1. the answer of Cloudflare's own name servers;
2. the rendered IngressRoute and its annotation;
3. the errors in this pod's log.
