# The machine

From a bare Mac to a running cluster, with one command. You can delete the machine and
rebuild it from here: the data stays on the Mac.

```text
 Mac mini, macOS
 ┌────────────────────────────────┐
 │  Data folder ◄──────┐          │
 │  volumes, exports   │ shared   │
 │                     │          │
 │  ┌ Virtual machine, Debian ─┐  │
 │  │  firewall, ssh, tailnet  │  │
 │  │  k3s, a small Kubernetes │  │
 │  │  backup timers           │  │
 │  └──────────────────────────┘  │
 └────────────────────────────────┘
```

## Why a virtual machine on a Mac

The studio needs one Linux machine and a stable disk. A rented server did the job until May
2026, for a monthly rent and with a public address to defend. A Mac mini we already owned
does it too.

OrbStack starts a Linux machine in seconds and shares a folder with macOS. That folder is what
lets data outlive the machine
([ADR-004](../docs/decisions/004-one-orbstack-vm-is-the-only-target.md)).

A second node was rejected: it would add ways to fail, and no availability. So k3s keeps its
state in SQLite, one process and one file, rather than etcd, which is made for several nodes
([ADR-007](../docs/decisions/007-k3s-runs-single-node-on-sqlite.md)).

## Two playbooks, two owners

`make deploy` creates the machine if it is absent, then runs both.

| Playbook | Sets up | Applied by |
| --- | --- | --- |
| `host.yml` | packages, ssh, firewall, DNS, tailnet, k3s, backup timers | a person, from the Mac |
| `platform.yml` | the cluster's DNS, the tunnel, the edge rules, the first Secrets, the tools, the CI figures, then every release | CI on merge, or the Mac |

**CI never applies the host playbook.** It restarts ssh and Tailscale, which would cut the
connection it runs over. So merge a change to a host role, then apply it with `make deploy`.

**Every morning, CI runs both in check mode.** Nothing changes, but any difference between
the machine and this repository fails the run.

The machine never clones this repository. Each deploy sends it `src/kubernetes/`, installs
from there and removes it.

## Find a role

| Prefix | Acts on |
| --- | --- |
| `machine_` | the virtual machine |
| `node_` | the system inside it |
| `controller_` | the computer that runs Ansible, and the vendors it calls |
| `platform_` | the cluster |

Ansible discovers settings in `inventories/group_vars/all/`, one file per subject.
Run `make check-names` from the repository root to verify the role prefixes, argument
specifications and directory names.

## What this position costs

- **Writing safely to disk is slow.** Each flush becomes a full sync on the Mac, so storage is
  tuned to flush less often
  ([ADR-008](../docs/decisions/008-storage-on-orbstack-spends-fsyncs-not-bytes.md)).
- **The shared folder ignores Linux file owners.** The permissions on the Mac's side are the
  protection.
- **The cluster needs its own DNS settings.** A public resolver began refusing this network,
  and for three weeks one alert in three never reached Slack
  ([ADR-040](../docs/decisions/040-the-cluster-resolves-through-its-own-resolv-conf.md)).
- **When the Mac stops, everything stops**
  ([Everything is down](../docs/guides/everything-is-down.md)).
- **Every new OrbStack image needs a review** of `tools/deliver/deploy.sh` and of the roles
  `node_base` and `node_resolved`, which repair its quirks.

## Prove it

`make test VANTAGE=node`, run on the Mac, questions the live machine.
[k3s controls](../specs/specs/node/k3s/README.md) shows how it answers a public security
benchmark.

To delete the machine and start again: [Repave the cluster](../docs/guides/repave-the-cluster.md).
