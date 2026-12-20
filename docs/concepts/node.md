# The node

The node is the one machine that runs k3s: a Debian virtual machine inside
OrbStack on a Mac mini. A rebuild replaces the signing key, Grafana database and tailnet identity. Its existence is the
only provisioning state, and it can be destroyed and rebuilt around the data
in a few minutes. This page explains the machine, how it is configured, and
what its unusual position (a VM on a desktop Mac) costs.

> **For:** whoever operates or rebuilds the machine. **Before:**
> [Architecture](architecture.md). **Next:** [Networking](networking.md),
> [Data](data.md), [Repave the cluster](../guides/repave-the-cluster.md).

## Why it exists in this form

The estate needs one Linux machine with a stable disk. A rented server did
the job until autumn 2026, at a monthly cost and with a second copy of every
configuration branch. A Mac mini the founder already owned can do the same job. OrbStack gives it a Linux VM that starts in seconds
and shares a folder with macOS, which is exactly what lets the data outlive
the VM ([ADR-004](../decisions/004-one-orbstack-vm-is-the-only-target.md)).

### Deployment and drift

Watch runs `make deploy LAYER=check` daily on main. The job checks
`host.yml` and `platform.yml` separately with Ansible and the pinned
host key. Each must return one recap for the node with work done,
zero changes and no failed, unreachable, rescued or ignored task.
Only counts and task locations reach the log.

Check mode reads live state for DNS, SSH, Tailscale, k3s and tool versions.
Platform staging creates and removes a temporary tree. Check mode skips
unsupported operations such as Helmfile apply. Use `make diff-live` to
inspect releases. The next platform deploy leaves host configuration alone.

The [k3s hardening guide](https://docs.k3s.io/security/hardening-guide)
informs the settings in `node_k3s`. The role checks the four kubelet
kernel settings, uses the pinned server binary, limits idle streams to
five minutes and constrains TLS suites. The API server enables
NodeRestriction, EventRateLimit and metadata auditing. Service account
tokens keep their requested lifetime. The controller removes terminated
pods above 100. Kubernetes encrypts Secrets on disk. A successful
`make rehearse` checks the synthetic issuer claims and the Debian SSH,
storage, updates and backup roles. Check the real node separately with
`make test VANTAGE=node`.

The input guard drops unknown interfaces. The CI SSH key accepts
tailnet IPv4 sources only. Keep the OrbStack console open through the
first host rollout. The Kubernetes issuer assigns Watch to its own
group. Deployment jobs need the repository's Deploy workflow and the
shared Deploy pinned to a full commit. Rotate caller pins before
activating this issuer. Pod Security defaults to restricted. The
agent exception stays explicit in `policy/cluster.yaml`, with host
access limited to the two agent accounts. System load-balancer pods in
`kube-system` require a separate exemption.

## The stack, from the wall socket up

```mermaid
flowchart TB
  subgraph mac["Mac mini (macOS)"]
    data[("~/.local/share/studio-infrastructure<br/>volumes and backups")]
    subgraph orb["OrbStack"]
      subgraph vm["VM studio-infrastructure, Debian 13 arm64"]
        guard["nft guard, sshd, Tailscale"]
        k3s["k3s, single node, SQLite"]
        timers["systemd timers:<br/>snapshot, export, image prune"]
      end
    end
  end

  data -. "shared as /mnt/mac,<br/>volumes linked at /srv/studio/volumes" .- vm
```

- **The Mac** is trusted. It reaches the VM as root, holds the data folder and
  the credentials for `studio-host`.
- **The VM** is named `studio-infrastructure` and joins the tailnet under that
  name, so every private hostname and the API server resolve to it.
- **k3s** runs as a single node on SQLite instead of etcd: one process, one
  file, no quorum to lose
  ([ADR-007](../decisions/007-k3s-runs-single-node-on-sqlite.md)). It bundles
  Traefik and CoreDNS, which the platform configures instead of replacing.
- **The data** is on the Mac's disk, shared into the VM and linked at
  `/srv/studio/volumes`. Destroying the VM does not touch it ([Data](data.md)).

## How it is configured

`make deploy` creates the VM when it does not exist, then runs Ansible. The
playbook has two halves, and CI only ever runs the second.

| Play | Runs from | Roles | Covers |
| --- | --- | --- | --- |
| `host.yml` | the Mac only | `machine_orbstack`, `node_base`, `node_storage`, `node_access`, `node_firewall`, `node_updates`, `node_resolved`, `node_tailnet`, `node_k3s`, `node_backup` | packages, sshd, the firewall, DNS, the tailnet, k3s itself, the backup timers |
| `platform.yml` | CI on platform changes, or the Mac | `platform_staging`, `platform_dns`, `controller_dns`, `platform_tools`, `platform_bootstrap`, `platform_releases` | CoreDNS and Traefik's bundled config, the DNS records nobody else owns, then the helmfile |

After the host bootstrap, `controller_secrets` fetches deploy secrets on the
controller. The platform play reuses them or fetches its own subset
([ADR-015](../decisions/015-deploy-secrets-are-fetched-once-by-ansible.md)).
The node never clones this repository: the platform play packs
`src/kubernetes/` into one archive, unpacks it in a per-run directory on the
node, runs the helmfile there and removes it.

CI stops at the platform play because the host play can restart sshd and the
firewall under the connection that runs it. The node layer changes rarely and
is applied by a person who can see the machine.

## What the position costs

A VM on a desktop Mac behaves like a server in most ways, with four
differences that shaped the tree.

- **A flush is expensive.** Every disk flush in the VM becomes a full sync on
  the Mac. The VM disk is set write-through at boot, and the chattiest stores
  flush less often
  ([ADR-008](../decisions/008-storage-on-orbstack-spends-fsyncs-not-bytes.md)).
- **File ownership is not enforced on the share.** The shared folder shows
  every file as owned by whoever reads it. No workload needs a permissions
  fix, and file modes on the Mac side are what protects the data.
- **DNS is inherited from the laptop world.** The node's links brought the
  tailnet's search domain into every pod, and one public resolver refused the
  cluster's queries from 24 November 2026. For three weeks one alert in three
  never reached Slack. The cluster now resolves through its own file, with
  two declared upstreams and no search domain
  ([ADR-040](../decisions/040-the-cluster-resolves-through-its-own-resolv-conf.md)).
- **Power is a wall socket.** On 15 December 2026 an under-voltage reset took
  the Mac down for 22 minutes in the middle of the cutover. A power supply
  check and a UPS are the founder's to settle.

## What was rejected

- **A rented server as a second target**: one target, no branch
  ([ADR-004](../decisions/004-one-orbstack-vm-is-the-only-target.md)). The
  way back, if ever needed, is
  [ADR-004](../decisions/004-one-orbstack-vm-is-the-only-target.md).
- **etcd or a second node.** A quorum of one is a liability with no benefit.
- **GitOps on the node.** The node holds no repository and no deploy
  credential beyond what the operator syncs.
- **Running the host play from CI.** See above; it becomes true only with the
  future Spwn-managed server.

## What is planned

The proposed replacement is a Debian server provisioned by Spwn from
a Machinefile in Studio Fleet. The 20 November 2026 rehearsal found three
requirements before cutover. The resolver must exist before k3s starts,
stateful workloads need writable volumes on the data disk and the firewall
must follow the actual default route. The [acceptance criteria](../../TODO.md)
keep OrbStack as the supported target until these hold in a full rehearsal.

## What can go wrong

| Symptom | Likely cause | Where to look |
| --- | --- | --- |
| Every site answers 530 | the Mac or the VM is down | the external monitor, then the Mac |
| Pods cannot resolve public names | an upstream resolver refuses | `specs/specs/node/dns/resolvers.test.ts`, [Operate](../guides/operate.md) |
| A deploy from the Mac fights a CI deploy | two helmfile runs at once | never deploy locally while a CI deploy runs ([Release](../guides/release.md)) |
| A stateful pod will not start after a rebuild | its volume directory is missing | [Repave the cluster](../guides/repave-the-cluster.md) |

## Where it lives

- The playbooks and roles: `src/ansible/`.
- The pinned versions of k3s and every tool: `versions.yaml`
  ([Versions](../reference/versions.md)).
- What proves the node: the host contract in `specs/specs/node/`, run by
  `make test VANTAGE=node` and by every deploy.
