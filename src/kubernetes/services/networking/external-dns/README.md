# external-dns

Writes the DNS record of every public site. Add `to: [internet]` to a manifest, deploy,
and the name works seconds later. Nobody opens Cloudflare's console
([upstream](https://kubernetes-sigs.github.io/external-dns/)).

## Why it is here

A public name should exist because its route does. Names used to be typed into Cloudflare
by hand, and that list drifted from what the cluster really served
([ADR-026](../../../../../docs/decisions/026-a-public-route-is-published-by-its-ingressroute.md)).

## How it works

1. The manifest says `to: [internet]`.
2. The chart creates the route and marks it as public.
3. external-dns sees the mark and creates a record that points to `tunnel.jterrazz.com`.

It acts as soon as a route changes. Every five minutes it also repairs what someone changed
by hand. Beside each record it writes a second one, of type TXT, that says "this one is
mine".

## Its limits

- **It handles public sites only.** Private names have a wildcard, written by the deploy
  ([who writes each record](../README.md#who-writes-each-dns-record)).
- **It does not decide who may use a name.** That is granted in
  `src/kubernetes/policy/applications.yaml`, and the cluster refuses any other host.
- **It never deletes.** On 25 October 2026 an update found no route at its first start and
  deleted every record it owned. All public sites were down for about two minutes. It may
  now create and update, nothing more (`policy: upsert-only`).

## What can go wrong

- **A removed site still resolves.** The name leads to a 404. Delete the record and its TXT
  twin by hand
  ([Remove a public route](../../../../../docs/guides/operate.md#remove-a-public-route)).
- **An upgrade could make it ignore every route.** Newer versions look for the mark under
  another name. The flag `--enable-legacy-annotation-prefix` keeps the old one working: a
  rehearsal found 9 names with it and none without. Move the routes to the new name before
  the flag disappears.
- **A refused record makes no noise in the pod's status.** It logs the refusal and tries
  again for ever, still ready. The check below exists for that.
- **A new domain has no protection by default.** Add it to
  [the edge's filters](../../../policy/README.md#the-edge) too.

The maintainer creates each domain in Cloudflare. The token that writes records is listed in
[Outside the repository](../../../../../docs/reference/outside.md#cloudflare).

## Alerts

One check, on the date of the last complete pass. Whether a record exists is
proved from outside, by the external monitors. A pod that keeps stopping raises
`host-pod-crashloop` or `host-deployment-unavailable`, two rules of
[host](../../../host/README.md#alerts).

### records-synced

Why: a new or repaired public name may never appear in DNS. external-dns still runs, but none of its passes has finished for half an hour. Names that already exist keep working.

Respond: read the failure reason first. `threshold` means that its passes fail:
read `Failed to do run once` in the pod's log, which names the zone or
Cloudflare's error. `absent` means that nobody measures it: check the pod and
its scrape, not the DNS. Recovered when the log says
`All records are already up to date`.

When a public name does not resolve, read three things in this order:

1. the answer of Cloudflare's own name servers;
2. the rendered IngressRoute and its annotation;
3. the errors in this pod's log.
