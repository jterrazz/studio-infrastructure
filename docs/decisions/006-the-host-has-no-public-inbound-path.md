# ADR-006: The host has no public inbound path, and OrbStack peers are walled off

**Status:** Accepted
**Date:** 2026-07-26

## Context

Nothing on the host faces the internet. Public traffic arrives through the
Cloudflare tunnel, and everything else over Tailscale or OrbStack's SSH proxy.
The neighbours are the threat.

- **OrbStack puts every machine on one bridge** (192.168.139.0/24) and mounts
  each machine's root filesystem in the others, at `/mnt/machines/<name>/`,
  readable as root. File modes are no boundary: a plain `orb create` machine
  could read the cluster's datastore and its kubeconfig.
- **The firewall was not the gate it looked like.** k3s inserts its rules ahead
  of UFW's. `ufw default deny incoming` did not stop a neighbour from reaching
  node-exporter:9100, cloudflared:2000 or kubelet:10250. All three answered.

## Decision

The node refuses every inbound connection except a short list, enforced by one
firewall that runs before k3s' own rules, and only sshd listens on every address.

### The network

- **One firewall, an nftables guard** (`table inet studio_guard`, input hook at
  priority -10). UFW, which held a weaker copy behind k3s' rules, is gone. The
  guard admits:
  - loopback and established traffic;
  - pods, to the node, over cni0;
  - the tailnet, on 22, 80, 443 and 6443 and nothing else, so neither the kubelet
    nor node-exporter answers it;
  - on the OrbStack bridge, the hypervisor host, which `orb`, Ansible and every
    Mac tool use, and DHCP's replies.
- **The guard drops the NodePort range from every source.** A NodePort answers on
  the node's address and bypasses the tailnet gate (audit of 2026-10-24). For 80
  and 443, the first gate is Traefik's `loadBalancerSourceRanges`.
- **Nothing but sshd listens on a wildcard address.** OrbStack publishes such a
  listener on every interface of the Mac, its LAN and tailnet included, and enters
  the machine over loopback, which the guard admits. A listener bound to one
  address is not published (measured 2026-11-25).
  - k3s takes `bind-address: <node ip>`: the API server listens there and on
    127.0.0.1 and ::1, the kubelet there alone.
  - node-exporter binds the node's address (`listenOnAllInterfaces: false`).
  - The guard's `tailnet_api` chain rewrites the tailnet's 6443 to that address,
    so CI keeps the API.
  - sshd keeps `0.0.0.0:22`, a port the Mac's own sshd already holds.
- **A test, not a firewall, refuses a new wildcard listener**:
  `specs/specs/node/listeners/wildcard.test.ts`.

### What a neighbour could read

- **Secrets are encrypted at rest** (`secrets-encryption: true`). Otherwise each
  sits in plain text in `state.db`, readable through `/mnt/machines`. Turning it
  on encrypts only new writes, so the role runs
  `k3s secrets-encrypt reencrypt --force` once. Verify by value: decode a real
  Secret and search `state.db` for it. Counting `password` proves nothing, since
  resource schemas and ConfigMaps are full of the word.
- **The API audit log records metadata, never bodies**, which would put Secret
  contents in a plain file. It skips the control plane's own reads, leases and
  health calls, which prove nothing and would fill the volume. It rotates at 30
  days, 10 backups and 100MB.
- **The kubeconfig is written 0600**, as a second line of defence. The
  guard is what closes reads from another machine.

### Getting in

- **A drop-in hardens sshd**, with `Include` forced to the top of `sshd_config`:
  the first occurrence of a keyword wins, so an Include at the bottom does
  nothing. The role validates the candidate file, then the effective config with
  `sshd -t`. On failure it removes the drop-in rather than restart into a
  lockout. It also installs the public half of CI's deploy key
  ([Rotate a credential](../guides/rotate-a-credential.md)).
- **One script joins the tailnet**, `tailscale-autoauth.sh`, run at every boot and
  by the play. After a reboot, an expired node key leaves tailscaled "Logged
  out". A logged-out node cannot resolve the registry, so every pod fails to pull
  its image and Cloudflare answers 503.
- **That script is the only place that spells `tailscale up`**, and two flags
  matter. `--accept-dns=true` lets the node resolve `*.ts.net` names.
  `--snat-subnet-routes=false` overrides a default that tailscaled 1.102 began to
  apply to every forwarded packet: klipper-lb then saw the pod network's
  own gateway instead of a tailnet source and dropped every connection (seen
  2026-09-19).
- **fail2ban and auditd are absent on purpose.** fail2ban would guard a public
  SSH port that does not exist. auditd needs `CAP_AUDIT_*`, which the hypervisor
  withholds.

## Consequences

- Create development machines beside the cluster with `--isolated`. Despite the
  documentation, `--isolate-network` does not block neighbours, which is why the
  guard exists. The node itself cannot be `--isolated`: the kubelet's `noswap`
  tmpfs is refused, and k3s restarts in a loop.
- Test the tailnet from another device, never from the node, whose own traffic
  takes another path
  ([Operate](../guides/operate.md#test-the-tailnet-path-from-a-peer)).
- A comment inside a file rendered onto the host (nftables, the k3s config) is
  part of that file. Editing one rewrites the file and fires its handler.

## Revisions

Revised 2026-12-21, for the audit log's retention and the path of the listener test.

Revised 2026-12-18 to use the host alias from the redacted policy.

Revised 2026-12-16: the rotation procedure has its own guide.

Revised 2026-10-25: the guard no longer names port 2000, which nothing on the
host binds since cloudflared left the host network.

Revised 2026-10-25: the guard is the node's one firewall, a default deny on the
tailnet and the bridge; UFW is gone, OpenSSH's own algorithms are kept.

Revised 2026-11-25, a proposal awaiting the owner's word: nothing on the node
listens on a wildcard address but sshd, since OrbStack published the API
server, the kubelet and node-exporter on every interface of the Mac.

Revised 2026-12-13: the node initiates one tailnet connection, ssh to
`agent-mac`, where Paperclip's SSH environment runs the
agents. The tailnet policy grants `tag:cluster` that host on tcp:22 alone, with
tests, and the Paperclip pod's egress names the same address and port
(`ip:` peer); every other pod keeps `internet`, which excludes the tailnet.

Written 2026-10-24 from the comments in `src/ansible/roles/{security,tailscale}`
and the k3s templates (commit 2885ec2, extended by the 2026-10-24 audit) that
this record replaces.
