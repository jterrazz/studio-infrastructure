# ADR-040: The cluster resolves through its own resolv.conf

**Status:** Accepted
**Date:** 2026-12-15

## Context

From 2026-11-25, studio-alerts failed to relay about one Grafana alert in three to
Slack (`fetch failed`, `EAI_AGAIN` on `hooks.slack.com`). The node itself resolved
the same name every time. Read-only measurements on the live cluster found one
cause, and a setting that made it worse.

**Quad9 stopped answering this network on 2026-11-24.** It answers `REFUSED` to
every query from the pod network, and drops those from the node and the Mac.
CoreDNS's counters show about 29,000 refusals a day from `9.9.9.9:53` since that
day, and none before. `1.1.1.1:53` and `8.8.8.8:53` answer every query.

CoreDNS passes a `REFUSED` straight to the pod. Its `forward` plugin changes server
only on a network error, and its health check accepts any reply, so Quad9 kept its
random share of the queries. The pod's C library, musl, ignores a refusal and
retries after 2.5 s; a second refusal ends in `EAI_AGAIN` at 5 s. On the node,
systemd-resolved switches server instead, which is why the node never saw it.

**The tailnet's search domain doubled the exposure.** The kubelet handed CoreDNS
and every pod `/run/systemd/resolve/resolv.conf`, which carries Tailscale's
`search tail77a797.ts.net`. With `ndots:5`, every external name was first tried as
`<name>.tail77a797.ts.net`, for A and AAAA. CoreDNS sent those to public resolvers,
which never know a tailnet name. No pod resolves a `*.ts.net` name: none
succeeded, and no object names one. CoreDNS answers the private
hostnames itself ([ADR-012](012-private-hostnames-are-wildcard-zones.md)).

A throwaway k3d cluster confirmed it, with 40 fresh lookups from a
`node:24-alpine` pod:

| Quad9 | Tailnet search domain | `EAI_AGAIN` |
| --- | --- | --- |
| yes | yes | 23 |
| yes | no | 14 |
| no | yes | none |
| no | no | none |

## Decision

The cluster has its own resolver file, `/etc/rancher/k3s/resolv.conf`. The k3s role
writes it for the kubelet, with the declared upstreams and no `search` line.

- **One list of upstreams**, `dns_upstreams` in `group_vars/all/dns.yml`: 1.1.1.1
  and 8.8.8.8, two operators. The node's systemd-resolved, the kubelet's file and
  the private-zone block of `coredns-custom` read it. Nothing else names a resolver.
- **A tailnet name, if a pod ever needs one, is a CoreDNS stanza** that forwards
  `tail77a797.ts.net` to `100.100.100.100` through the node. A search domain would
  make every lookup pay for it.
- **The machine's tests prove it** (`specs/specs/node/dns/resolvers.test.ts`). The
  kubelet's file holds the declared upstreams and no search domain. Each upstream
  and CoreDNS answer fresh names, A and AAAA, with no refusal and no timeout.

Two other layers were rejected:

- **The host's own file.** The stub, `/etc/resolv.conf`, makes CoreDNS forward into
  itself. The uplink file carries whatever search domain the host's links bring.
- **A CoreDNS override.** k3s owns the `Corefile`, and a second `forward` in an
  `.override` is a duplicate plugin. The file CoreDNS's pod inherits is the one layer
  k3s leaves to us, and it also sets every pod's search list.

## Consequences

- **A resolver that refuses this network fails the deploy's machine tests**, instead
  of a third of the alerts.
- **The fix ships with the host layer** (`make deploy`), which CI never applies. It
  was applied by hand on 2026-12-15, ahead of the next host deploy.
- **The role restarts k3s and CoreDNS when the file changes.** A pod takes the new
  search list at its next rollout.
- **The node itself still resolves `*.ts.net`** through MagicDNS.

## Revisions

Revised 2026-12-16: the fix is applied on the node, and the spec's path is `specs/specs/host/dns/`.

The owner accepted it on 2026-12-15 ("accept them all").
