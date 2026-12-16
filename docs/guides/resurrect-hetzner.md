# Resurrecting a Hetzner target

How to bring a rented server back as a target, from git history. Today
there is one target and no branch for a second: this page exists so that
the removal stays reversible without keeping dead code alive.

> **For:** the founder, the day the Mac is not enough or not available.
> **Before:** [Node](../concepts/node.md), [ADR-004](../decisions/004-one-orbstack-vm-is-the-only-target.md).
> **Next:** [Repave the cluster](repave-the-cluster.md), [Back up and restore](back-up-and-restore.md).

## When to use this

Only when a second machine is truly needed: the Mac is lost, or the estate
must move before the planned station server exists (`TODO.md`, "The cluster
moves to a station server"). It is not a way to get staging: environments
are namespaces of the one cluster.

## Why it was removed

This repository once drove a Hetzner cax21 VPS beside the OrbStack VM, and
Pulumi created both. Two targets meant a `deployment_target` branch in
every role, a provisioning state to keep, and two owners for the private
DNS wildcards. One machine rebuilt from the tree in one command made all of
it dead weight, so both the second target and Pulumi went
([ADR-004](../decisions/004-one-orbstack-vm-is-the-only-target.md)). A
`target` or `manageDns` switch is never the way back in.

## 1. Find the old tree

- `dfc3c78^` is the last tree with both targets: the `deployment_target`
  branches, the Hetzner inventory, `deploy.sh`'s positional target. Verify
  the commit with
  `git log --diff-filter=D --name-only -- pulumi/src/targets/hetzner.ts`.
- `487f370` is the last tree with `pulumi/`; it has only the OrbStack target.
  Read the earlier provider with `git show dfc3c78^:pulumi/src/targets/hetzner.ts`.

Both predate the restructure of December 2026: read them for the Hetzner
specifics only. Names, paths and charts are today's.

## 2. Choose the smaller move

Drive the `hcloud` CLI from `src/scripts/deploy.sh` the way it drives
`orbctl` (one server, one SSH key, one firewall, `image: debian-13`, never
Hetzner's default, which is the previous stable), or restore `pulumi/`
whole. The first keeps the property that the machine's existence is the
only state.

## 3. Make the tree accept it

- A second inventory beside `orbstack.yml`, group `cluster`, with the
  host's address and key.
- The OrbStack-only steps made conditional again: the `/dev/kmsg` backfill,
  and the `/srv/studio/volumes` symlink, which becomes a plain directory on
  a data disk.
- The host's public address back among the k3s TLS SANs, and the nft
  guard's interface and gateway read from the default route instead of
  OrbStack's.
- The first deploy on a machine with no data passes
  `-e platform_create_volumes=true`, the one case where the play creates
  the volume directories.

The station plan in `TODO.md` lists the same breaks from its rehearsal of
2026-11-20: the pinned resolver file, volume ownership on ext4, the guard's
addresses.

## 4. Move the data

Restore the newest snapshot onto the new node's volume root, then the last
night's exports on top for what changed since
([Back up and restore](back-up-and-restore.md)). The registry is in neither
copy: `make redeploy-apps` rebuilds every image.

## Prove it

`make test` against the new node, every PersistentVolume Bound, and the
public verdict answering 200 once the tunnel connects from it.

## If it goes wrong

**DNS is the hazard.** The private wildcards follow
`tailscale_dns_hostname`, so with two nodes deployed, whichever ran its
platform deploy last owns `*.internal` and `*.staging`: run the other with
`--skip-tags cloudflare`. Never let two nodes run the tunnel connector with
the same token unless you mean to load-balance between them: Cloudflare
sends traffic to both.

After a swap, every image lives in the old node's registry and the MCP
clients' tokens were signed by the old cluster's key: redeploy the
applications and mint the tokens again.
