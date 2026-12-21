# ADR-007: k3s runs single-node on SQLite, upgraded in place one minor at a time

**Status:** Accepted
**Date:** 2026-07-26

## Context

The cluster is one node, rebuilt from `deploy.sh` and Ansible, with every byte of
application data on host directories. Kubernetes distributions choose defaults for
real clusters: a replicated etcd, storage provisioned on demand, an audit log with
no limit. On a virtual machine short of memory, each costs something and buys
nothing, and some are traps.

## Decision

k3s runs as a single node with its state in SQLite, and moves to a new version in
place, one minor at a time.

- **SQLite, through Kine, with no `cluster-init`.** The embedded etcd keeps its
  keys in memory and runs its own compaction and snapshots: 150 to 300Mi more
  memory for no benefit on one node. Add it back only for several nodes.
- **k3s' `local-storage` is disabled.** Every claim uses the `manual` class
  against a volume declared in advance, so the provisioner has nothing to do. It
  is also the default class, with `reclaimPolicy: Delete`: a claim that forgot
  its `storageClassName` would land on ephemeral storage and be deleted with it.
  With no default class, such a claim stays Pending, which is loud and harmless.
- **The kubelet's `resolv-conf` is pinned** to `/etc/rancher/k3s/resolv.conf`,
  which the role renders with the declared upstreams and no search domain
  ([ADR-040](040-the-cluster-resolves-through-its-own-resolv-conf.md)). With the
  system's 127.0.0.53, CoreDNS would forward to itself and stop at startup.
- **The API certificate names the tailnet address and name**, which the laptop
  and CI use. Never `orb`, the `ansible_host`: no client can present it.
- **k3s silently ignores some flags.** Pod Security uses the plain API server
  flag, `admission-control-config-file`. `pod-security-admission-config-file`
  belongs to RKE2; k3s accepts it and does nothing.
- **The version comes from `versions.yaml`** (`node_k3s_version`). A default in
  the role would hide a missing pin.
- **An upgrade is done in place.** The role runs get.k3s.io again with
  `INSTALL_K3S_VERSION` and restarts the unit. The control plane is down for tens
  of seconds while containers keep running. Never skip a minor, which the
  version-skew policy forbids, and read the bundled Traefik's values again in the
  same change ([ADR-003](003-traefiks-service-is-the-tailnet-gate.md)).

## Consequences

- There is no second node to take over, and no etcd snapshot. Recovery is a
  rebuild and a data restore, which host directories make possible.
- Editing a comment in a k3s template restarts k3s at the next `make deploy`.
  That is why those comments stay where they are.
- Secret encryption, the audit log, OIDC and Pod Security each have their own
  record.

## Revisions

Revised 2026-12-16: the tool pins now live in `versions.yaml`.

Revised 2026-12-15: kubelet's `resolv-conf` is the role's own file ([ADR-040](040-the-cluster-resolves-through-its-own-resolv-conf.md)).

Written 2026-10-24 from the comments in `src/ansible/roles/node_k3s/` and
`group_vars` (the single-target restructure, dfc3c78, and 1d3e207, which
disabled local-path) that this record summarises. The k3s templates keep
their own comments: they are rendered onto the node, and editing them
restarts k3s.
