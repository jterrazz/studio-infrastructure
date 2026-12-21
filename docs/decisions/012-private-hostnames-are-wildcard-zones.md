# ADR-012: Private hostnames are wildcard zones, answered in-cluster by CoreDNS

**Status:** Accepted
**Date:** 2026-08-30

## Context

Private services (the registry, Grafana, OpenPanel's dashboard, private routes of
applications) are reached over the tailnet at `<svc>.internal.jterrazz.com`. Each
name used to be a public DNS record of its own, pointing at the node's tailnet
name. It was listed once for DNS and once for CoreDNS, the cluster's own
resolver, with a CI check holding the two lists together.

Pods had a second problem. CoreDNS does not follow an alias from the public zone
into the tailnet's `*.ts.net` zone, so a pod's lookup found nothing. That is how
containerd fails to pull from the registry.

## Decision

Two wildcard records cover every private hostname, and CoreDNS answers both zones
itself inside the cluster.

- **One wildcard per private zone, never a record per service**: `*.internal` and
  `*.staging`. Staging has a zone of its own, on the tailnet only, so it is never
  reachable from the internet.
- **Both are plain aliases to the node's tailnet name**, not proxied by
  Cloudflare. They resolve to a 100.x address. That also lets a name with two
  labels use cert-manager's certificate.
- **The entrypoint, `websecure`, is the enforcement**, not the name.
- **`dns_records` holds those two wildcards alone.** The controller manages the
  tunnel's alias separately, external-dns owns every public host's record, and
  cert-manager every certificate challenge
  ([ADR-026](026-a-public-route-is-published-by-its-ingressroute.md)).
- **Every platform deploy brings the records back in line**, with
  `CLOUDFLARE_RECORDS_TOKEN`. `solo: true` makes a changed target replace the old
  record. Each record's `comment` names its owner for whoever opens Cloudflare,
  since the old ones claimed Pulumi for years. Both targets are derived, so a new
  machine or tunnel needs no edit.
- **CoreDNS answers by pattern.** The `coredns-custom` ConfigMap holds a
  `jterrazz.com` block. Its `template` plugin answers any name one label under
  `internal` or `staging` with the node's tailnet address, and AAAA with no
  record. Everything else goes to public DNS. No hostname is listed anywhere.
- **CoreDNS restarts at once after a change.** It reads that file only at start,
  and everything after it in the deploy needs the answers.
- **The deploy stops if the tailnet address is empty.** An A answer with no
  address takes the cluster's DNS down.

### What was replaced

- **An explicit list of hostnames**, `private_hostnames`, until 2026-10-25. It
  rested on the belief that k3s' CoreDNS had no `template` plugin; its 1.14.7
  build does.
- **`private_hostnames_via_traefik`**, for a pod that fetches its own public URL,
  which it cannot reach through the node's load balancer. It mapped the name to
  Traefik's ClusterIP. It was deleted on 2026-10-25, empty since OpenPanel stopped
  needing it (2026-09-19). Whoever needs it next restores it with the ClusterIP
  looked up during the deploy, and admits its namespace in
  `allow-traefik-ingress`.

## Consequences

- A new private service is an `exposes` entry with `to: [tailnet]` and a host
  under one of the two zones. It needs no DNS record.
- `dns_records` must never become a list of services. That is what put the
  hostnames in two files.
- DNS has exactly three owners, listed in
  [Networking](../../src/kubernetes/services/networking/README.md#who-writes-each-dns-record).

## Revisions

Revised 2026-12-18 to separate the tunnel alias from the wildcards.

Revised 2026-12-16: a private route is an `exposes` entry `to: [tailnet]`, no longer `public: false`.

Revised 2026-10-25: CoreDNS answers the private zones with a `template`, and
the `private_hostnames` list is gone.

Written 2026-10-24 from the comments in `group_vars` and
`src/ansible/roles/platform/tasks/{coredns,dns-records}.yml` that this record
replaces. The records moved from Pulumi to the platform deploy with Pulumi's
deletion (2026-08-30); the `*.staging` zone was added on 2026-10-24
(9d03e09).
