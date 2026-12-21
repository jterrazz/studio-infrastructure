# ADR-040: The cluster resolves through its own resolv.conf

**Status:** Accepted
**Date:** 2026-12-15

## Context

From 2026-11-25, studio-alerts failed to relay about one Grafana alert in
three to Slack (`fetch failed`, `EAI_AGAIN` on `hooks.slack.com`), while the
node resolved the same name every time. Measured on the live cluster, read
only:

- **Quad9 stopped answering this network on 2026-11-24.** From the pod
  network it answers `REFUSED` to every query, from the node and the Mac it
  drops them. CoreDNS's own counters show it: `REFUSED` from `9.9.9.9:53` on
  every forwarded query since that day, about 29,000 a day, none before;
  `1.1.1.1:53` and `8.8.8.8:53` answer every one.
- **CoreDNS hands a `REFUSED` straight to the pod.** `forward` fails over
  only on a network error, and its health check passes on any reply, so
  Quad9 takes its random share of the queries whenever it answers at all.
  musl ignores a refusal and retries after 2.5 s; a second refusal ends in
  `EAI_AGAIN` at 5 s. systemd-resolved, on the node, switches server
  instead, which is why the node never saw it.
- **The tailnet's search domain doubles the exposure.** kubelet handed
  CoreDNS and every pod `/run/systemd/resolve/resolv.conf`, which carries
  Tailscale's `search tail77a797.ts.net`. With `ndots:5`, every external
  name is first tried as `<name>.tail77a797.ts.net`, A and AAAA, and CoreDNS
  forwards those to the public resolvers, which never know a tailnet name.
  No pod resolves a `*.ts.net` name today (none succeeds, no object names
  one): the private hostnames are answered by CoreDNS itself (ADR-012).

On a throwaway k3d cluster, 40 fresh lookups from a `node:24-alpine` pod:
Quad9 and the tailnet search domain, 23 `EAI_AGAIN`; Quad9 alone, 14; the
search domain alone, none; neither, none.

## Decision

The k3s role renders kubelet's `resolv-conf` itself,
`/etc/rancher/k3s/resolv.conf`: the declared upstreams, no `search` line.

- **One list of upstreams**, `dns_upstreams` in
  `group_vars/all/dns.yml` (1.1.1.1 and 8.8.8.8, two operators): the node's
  systemd-resolved, kubelet's file and the private-zone block of
  `coredns-custom` read it, and nothing else names a resolver.
- **Not the host's file.** The stub, `/etc/resolv.conf`, makes CoreDNS
  forward into itself; the uplink file carries whatever search domain the
  host's links bring, the tailnet's today.
- **Not a CoreDNS override.** k3s owns the `Corefile`, and a second
  `forward` in an `.override` is a duplicate plugin. The file CoreDNS's pod
  inherits is the one layer k3s leaves to us, and it also sets every pod's
  search list.
- **A tailnet name, if a pod ever needs one, is a CoreDNS stanza**
  forwarding `tail77a797.ts.net` to `100.100.100.100` through the node, not
  a search domain every lookup pays for.
- **The host contract proves it** (`specs/specs/host/dns/resolvers.test.ts`):
  kubelet's file holds the declared upstreams and no search domain, and each
  upstream and CoreDNS answer fresh names, A and AAAA, with no refusal and
  no timeout.

## Consequences

- A resolver that refuses this network fails the deploy's host contract the
  day it starts, instead of a third of the alerts.
- The fix ships with the host layer (`make deploy`), which CI never runs; it
  was applied to the node by hand on 2026-12-15, ahead of the next host deploy.
- The k3s role restarts k3s and CoreDNS when the file changes; a pod takes
  the new search list at its next rollout.
- The node itself still resolves `*.ts.net` through MagicDNS, untouched.

## Revisions

Revised 2026-12-16: the fix is applied on the node, and the spec's path is `specs/specs/host/dns/`.

The owner accepted it on 2026-12-15 ("accept them all").
