# ADR-004: One OrbStack VM is the only target, and its existence is the state

**Status:** Accepted
**Date:** 2026-05-11

## Context

The cluster once ran on a rented Hetzner host, provisioned by Terraform and then
by Pulumi. A `target` switch let the same code drive a local OrbStack virtual
machine. When Hetzner went, the switch and the tool guarded a target that no
longer existed: Pulumi kept a state file about a single `orbctl create`, and its
DNS records still claimed Pulumi in the Cloudflare dashboard long after.

OrbStack's Debian image also has quirks a stock server does not:

- `orb create debian` gives bookworm, the previous release;
- `orbctl create -u root` fails since OrbStack 2.2.0;
- sshd is absent, and waits for a socket once installed;
- `/dev/kmsg` may be missing;
- systemd-resolved is masked;
- DHCP hands out a resolver (0.250.250.200) that silently drops queries.

## Decision

There is one target: an OrbStack virtual machine on the Mac.
`tools/deliver/deploy.sh` creates it when it is absent, and Ansible configures it.
No provisioning state exists, and no `target` branch, anywhere.

### The machine

- **The image is pinned**: `debian:trixie`, spelled out. Every role is written
  for Debian 13 (deb822 package sources, since apt-key is gone; they need
  python3-debian).
- **The base role repairs it.** It installs sshd as an always-listening daemon,
  since under socket activation `Port` is ignored and a restart does not bind
  again. It recreates `/dev/kmsg` when missing, without which the kubelet crashes
  in a loop. A play over raw SSH installs Python before facts are gathered.
- **Data lives on the Mac.** `/srv/studio/volumes`, the root of every persistent
  volume, links to `~/.local/share/studio-infrastructure/volumes` in the Mac's
  home. `deploy.sh` creates that directory before the machine, so the data
  survives `make destroy CONFIRM=studio-infrastructure`.

### Its resolver

A role of its own repairs DNS, before Tailscale and k3s need it.

- **systemd-resolved uses fixed upstreams** (`dns_upstreams`: 1.1.1.1, 8.8.8.8;
  fallbacks 1.0.0.1, 8.8.8.8). LLMNR and mDNS are off, since each opens a
  listener any machine on the bridge can answer.
- **The DHCP resolver is removed at its source.** Setting `DNS=` is not enough:
  resolved keeps the one DHCP gave and writes it into the file the kubelet hands
  to CoreDNS. A third of the cluster's lookups went to a resolver that drops
  them. A networkd drop-in sets `UseDNS=false` instead.
- **The drop-in is checked and applied gently.** The role asserts that the
  `.network` file it extends exists, since a drop-in for a renamed file does
  nothing. It uses `networkctl reload` and `reconfigure`, never a networkd
  restart, which could cut the link the play runs over.
- **The stub resolver must stay.** Without it, Tailscale writes
  `nameserver 100.100.100.100` itself, and the deploy dies at
  `helm registry login`. To diagnose a live machine, see
  [Operate](../guides/operate.md#dns-on-the-node).

### Reaching it

- **Three inventories, one group.** `orbstack.yml` goes through OrbStack's SSH
  proxy (`root@<vm>@orb`). `tailnet.yml` goes over Tailscale with CI's deploy
  key. `k3d.yml` targets the upgrade test's throwaway cluster.
- **All three name the group `cluster`**, so variables and selectors stay
  portable. The former name, `production`, collided with the environment.
- **`orb` is an SSH alias, not an address.** Anything that needs an address uses
  the tailnet name.
- **The platform deploy maintains the DNS records Pulumi had made**
  (`dns_records`, [ADR-012](012-private-hostnames-are-wildcard-zones.md)).

## Consequences

- Only `make deploy`, from the Mac, can create or rebuild the machine. No runner
  can, so CI applies the platform layer alone.
- A `target`, `manageDns` or `deployment_target` branch is never the answer.
- A rented machine would need a new decision and a tested recovery plan. The old
  provider code is in git history at `dfc3c78^`, but it assumed public DNS and
  local disks. Validate the private entrypoints, storage roots, ownership and
  backups on an isolated target first. Create fresh keys, and verify both trust
  anchors from the console.
- Every OrbStack image change is a review of the base and resolved roles. Their
  assertions fail loudly rather than leave a repair without effect.

## Revisions

Revised 2026-12-17: a return to a rented host needs its own decision.

Revised 2026-12-16: the tailnet inventory is `tailnet.yml`, and the data root is `/srv/studio/volumes`, linked to `~/.local/share/studio-infrastructure/volumes` on the Mac.

Revised 2026-12-15: the upstreams are `dns_upstreams` (1.1.1.1, 8.8.8.8); Quad9 refuses this network ([ADR-040](040-the-cluster-resolves-through-its-own-resolv-conf.md)).

Revised 2026-12-18 for the Mac paths in ADR-045.

Written 2026-10-24 from the comments in `src/ansible/` (inventories, `site.yml`,
roles base, resolved and tailscale) that this record replaces. The Hetzner
target was destroyed on 2026-05-11 (a23066f, b29f250); Pulumi, which had
created the VM since, was deleted on 2026-08-30 (ab4917d).
