# Repave the cluster

How to delete the VM and rebuild the whole cluster from this tree, keeping
every byte of data. A repave is the proof of the design: the VM's existence
is the only provisioning state, so nothing has to be imported, reconciled or
remembered ([ADR-004](../decisions/004-one-orbstack-vm-is-the-only-target.md)).

> **For:** the operator of the cluster's Mac.
> **Before:** [Node](../concepts/node.md), [Data](../concepts/data.md), [Back up and restore](back-up-and-restore.md).
> **Next:** [Operate](operate.md).

## When to use this

- The VM is damaged, or an OrbStack image change left it in a state no role
  repairs.
- You want to prove the tree still builds the estate from nothing.

Not for a failed release or a single broken service: those are
[Operate](operate.md). A repave is an outage of everything for the time of a
cold deploy plus every application's rebuild.

## What survives and what does not

```mermaid
flowchart TB
  subgraph MAC["The Mac (survives)"]
    D[("~/studio/volumes<br/>every persistent volume")]
    B[("~/studio/backups, ~/studio/exports")]
    R["zot's blobs<br/>(a volume like the others)"]
  end

  subgraph VM["The VM (rebuilt)"]
    K["k3s, its SQLite state,<br/>every Helm release"]
    G["Grafana's database<br/>(/var/lib/studio)"]
    T["tailscaled's identity"]
  end

  D -. "symlink /srv/studio/volumes" .-> VM
```

- **Survives:** every volume under `~/studio/volumes`, the backups and the
  registry's blobs, all on the Mac.
- **Lost and rebuilt by the deploy:** k3s and every platform release.
- **Lost and rebuilt by each application's CI:** every application release.
  No Helm release survives, which is why step 5 exists.
- **Lost and restored by hand if wanted:** Grafana's own database (logins,
  preferences), from the nightly export. Dashboards and rules are files in
  the tree and come back with the deploy.

## 1. Record the fleet

While the Deployments that name their repositories still exist, write the
list down. After the repave there is nothing left to discover it from.

```bash
make -s redeploy-apps ARGS=--dry-run > ~/fleet-$(date +%F).txt
```

## 2. Stop the workloads

`systemctl stop k3s` leaves the containers writing; only the killall script
stops them.

```bash
orb -m studio-infrastructure -u root /usr/local/bin/k3s-killall.sh
```

## 3. Verify the last snapshot

Never destroy the VM on an unverified backup. The data stays on the Mac, but
this is the moment a mistake costs the most.

```bash
make backup ARGS=--verify
```

## 4. Repave

The VM goes, the data directory on the Mac stays. `make deploy` creates the
VM, runs the host layer, then the platform layer.

```bash
make destroy && make deploy
```

A Service's volume is `hostPath.type: Directory`: it refuses a directory that
does not exist, because on a node that holds data a missing directory is a
wrong path. The directories are still on the Mac after a repave, so nothing
is created. Only a machine's very first deploy, with no data at all, passes
`-e platform_create_volumes=true` to create them from the catalog.

## 5. Rebuild every application

The registry's blobs survive but no release does, so each application's own
pipeline must run again. The dispatches are staggered by 20 s so the builds
do not compete for the node's memory. Each application's deploy recreates
its namespaces and binds its volumes again, labelled with its repository.

```bash
make redeploy-apps ARGS="--from $HOME/fleet-YYYY-MM-DD.txt"
```

## Prove it

```bash
helm list -A --failed          # empty
make test                      # the platform contract, then the node itself
kubectl get pv                 # every volume Bound, Retain
```

Then check the public verdict, `https://health.jterrazz.com/healthz`, and
that both MCP clients list their tools: the gateway validates tokens against
the cluster's signing key, which a rebuilt cluster replaces.

## If it goes wrong

| Symptom | Cause | Gesture |
| --- | --- | --- |
| Every private hostname breaks | the new VM joined as `studio-infrastructure-2` | [the identity collision](operate.md#tailscale-identity-collision) |
| Every MCP client gets 401 | the cluster signs ServiceAccount tokens with a new key | update the gateway's JWKS (`kubectl get --raw /openid/v1/jwks`) and mint the client tokens again, as the agentgateway README says |
| A stateful pod stays Pending | its volume's directory is missing on the Mac | restore it from an export; never create it empty beside lost data |
| `orbctl create` fails or the VM has no DNS | an OrbStack image change | read the hazards in `src/scripts/deploy.sh` and the `base` and `resolved` roles |
| An application stays absent | its dispatch failed | run its Deploy workflow by hand in its repository |
