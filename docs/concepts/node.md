# The node

The node is the one machine that runs k3s: a Debian virtual machine, in
OrbStack, on a Mac mini. It can be deleted and rebuilt from this repository
while the data stays on the Mac.

> **Run** · **The node** · [Units](units.md) · [Names](names.md)

## Why a virtual machine on a Mac

The estate needs one Linux machine and a stable disk. A rented server did the
job until May 2026, at a monthly cost and with a public address to defend. A
Mac mini the founder already owned does it too. OrbStack starts a Linux VM in
seconds and shares a folder with macOS, and that shared folder is what lets
data outlive the machine
([ADR-004](../decisions/004-one-orbstack-vm-is-the-only-target.md)).

## From the wall socket up

```mermaid
flowchart TB
  subgraph mac["Mac mini (macOS)"]
    data[("~/.local/share/studio-infrastructure<br/>volumes, exports, backups")]
    subgraph vm["VM studio-infrastructure, Debian 13 arm64"]
      guard["Firewall, sshd, Tailscale"]
      k3s["k3s, single node, SQLite"]
      timers["Timers: export, snapshot, image prune"]
    end
  end

  data -. "linked at /srv/studio/volumes" .- vm
```

- **The Mac is trusted.** It reaches the VM as root, holds the data and keeps
  the deploy credentials.
- **The VM joins the tailnet as `studio-infrastructure`.** Every private
  hostname and the Kubernetes API resolve to that name.
- **k3s keeps its state in SQLite.** One process, one file, no quorum
  ([ADR-007](../decisions/007-k3s-runs-single-node-on-sqlite.md)). It brings
  Traefik and CoreDNS, which the platform configures rather than replaces.

## Two playbooks, two owners

`make deploy` creates the VM if it is absent, then runs both.

| Playbook | Covers | Run by |
| --- | --- | --- |
| `host.yml` | the VM, packages, sshd, firewall, DNS, tailnet, k3s, backup timers | a person, from the Mac |
| `platform.yml` | CoreDNS, the DNS records no unit owns, the edge rules, then every release | CI on merge, or the Mac |

CI never applies the host playbook: it restarts sshd and Tailscale, which would
cut the connection it runs over. A change to a host role is therefore merged,
then applied with `make deploy`.

The node never clones this repository and holds no deploy key. Each deploy
sends it an archive of `src/kubernetes/`, runs the helmfile there and removes
it.

**Drift is checked daily.** Watch runs both playbooks in check mode against
the live node. Any change they would make fails the run.

## What a rebuild erases

| Kept, on the Mac | Lost, then recreated |
| --- | --- |
| every volume on the share, the registry's images, exports, snapshots | k3s and all its releases |
| | the cluster's signing key, so every token it issued |
| | the tailnet identity |
| | Grafana's own database. Dashboards and rules are files and return with the deploy |

[Repave the cluster](../guides/repave-the-cluster.md) is the procedure.

## What this position costs

- **A disk flush is expensive.** Each one becomes a full sync on the Mac, so
  storage is tuned to flush less, never to write less
  ([ADR-008](../decisions/008-storage-on-orbstack-spends-fsyncs-not-bytes.md)).
- **The share does not enforce file ownership.** Every file appears to belong
  to whoever reads it. The modes on the Mac side are the protection.
- **DNS deserves its own configuration.** One of the public resolvers we had
  chosen, Quad9, began refusing this network's queries. For three weeks one
  alert in three never reached Slack. The cluster now has its own resolver file,
  with two named upstreams
  ([ADR-040](../decisions/040-the-cluster-resolves-through-its-own-resolv-conf.md)).
- **Power is a wall socket.** On 15 December 2026 an undervoltage reset took
  everything down for 22 minutes. There is no UPS yet.

## What was rejected

- **etcd, or a second node.** A quorum of one adds failure modes and no
  availability.
- **Running the host playbook from CI**, for the reason above.

A move to a Debian server is being studied. OrbStack stays the only supported
target until a full rehearsal, rollback included, succeeds elsewhere.

## Where it lives

`src/ansible/` holds the playbooks and roles, `versions.yaml` the pinned k3s.
`make test VANTAGE=node` proves the live machine, and
[k3s controls](../reference/k3s-controls.md) maps it to the CIS benchmark.
