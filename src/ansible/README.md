# The machine

From a bare Mac to a running cluster. One Mac mini runs one Debian virtual machine, which
runs k3s, a small Kubernetes. The machine can be deleted and rebuilt from here while the
data stays on the Mac.

## Why a virtual machine on a Mac

The studio needs one Linux machine and a stable disk. A rented server did the job until May
2026, for a monthly rent and with a public address to defend. A Mac mini the founder already
owned does it too. OrbStack starts a Linux machine in seconds and shares a folder with macOS:
that folder is what lets data outlive the machine
([ADR-004](../../docs/decisions/004-one-orbstack-vm-is-the-only-target.md)).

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

- **The Mac is trusted.** It is root on the machine, and holds the data and the deploy
  credentials.
- **k3s keeps its state in SQLite.** One process, one file, no quorum
  ([ADR-007](../../docs/decisions/007-k3s-runs-single-node-on-sqlite.md)). It brings Traefik
  and CoreDNS, which the platform configures rather than replaces.
- **There is no second target.** The machine's existence is the only state.

## Two playbooks, two owners

`make deploy` creates the machine if it is absent, then runs both.

| Playbook | Covers | Run by |
| --- | --- | --- |
| `host.yml` | packages, sshd, firewall, DNS, tailnet, k3s, backup timers | a person, from the Mac |
| `platform.yml` | CoreDNS, the DNS records no unit owns, the edge rules, then every release | CI on merge, or the Mac |

**CI never runs the host playbook.** It restarts sshd and Tailscale, which would cut the
connection it runs over. Merge a change to a host role, then apply it with `make deploy`.

A role's prefix says where it acts: `machine_` the virtual machine, `node_` the system inside
it, `controller_` the computer that runs Ansible, `platform_` the cluster. Settings are in
`inventories/group_vars/all/`, one file per concern.

The machine never clones this repository. Each deploy sends it an archive of
`src/kubernetes/`, runs the helmfile there and removes it. Every morning, CI runs both
playbooks in check mode: any change they would make fails the run.

## What a rebuild erases

| Kept, on the Mac | Lost, then recreated |
| --- | --- |
| every volume on the share, the registry's images, exports, snapshots | k3s and all its releases |
| | the cluster's signing key, so every token it issued |
| | the machine's SSH key and tailnet identity |
| | Grafana's own database. Its dashboards are files, and return |

The procedure is [Repave the cluster](../../docs/guides/repave-the-cluster.md).

## What this position costs

- **A disk flush is expensive.** Each becomes a full sync on the Mac, so storage is tuned to
  flush less often
  ([ADR-008](../../docs/decisions/008-storage-on-orbstack-spends-fsyncs-not-bytes.md)).
- **The share does not enforce file ownership.** The modes on the Mac's side are the
  protection.
- **DNS has its own configuration.** Quad9, a public resolver, began refusing this network, and
  for three weeks one alert in three never reached Slack. The cluster now has its own resolver
  file ([ADR-040](../../docs/decisions/040-the-cluster-resolves-through-its-own-resolv-conf.md)).
- **Power is a wall socket.** On 15 December 2026, an undervoltage stopped everything for 22
  minutes. There is no UPS yet.
- **Every new OrbStack image needs a review** of `tools/deliver/deploy.sh` and of the roles
  `node_base` and `node_resolved`, which repair its quirks.

A second node or etcd was rejected: a quorum of one adds failure modes and no availability.

## Prove it

`make test VANTAGE=node` questions the live machine. How it answers each control of the CIS
benchmark is beside those tests, in [k3s controls](../../specs/specs/node/k3s/README.md).
