# Repave the cluster

How to delete the VM and rebuild the whole cluster from this tree, keeping
the volumes on the Mac. A repave is the proof of the design: the VM's existence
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
    D[("~/studio/volumes<br/>volumes on the share")]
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
fleet="$HOME/fleet-$(date +%F).txt"
make -s redeploy-apps ARGS=--dry-run > "$fleet"
cat "$fleet"
```

## 2. Verify recovery before the outage

Use [Back up and restore](back-up-and-restore.md) to check the latest
export, including Grafana. Inspect the snapshot listing with
`make backup ARGS=--verify`. Independently check the entire archive on the
Mac. Set `IDENTITY_FILE` to the protected age identity file and `SNAPSHOT`
to the archive you intend to use. Stop on any error or missing volume.

```bash
set -euo pipefail
age -d -i "$IDENTITY_FILE" "$SNAPSHOT" | tar -tzf - > /dev/null
```

## 3. Stop the workloads

`systemctl stop k3s` leaves containers writing. Stop them too.

```bash
orb -m studio-infrastructure -u root /usr/local/bin/k3s-killall.sh
```

## 4. Repave

First verify that the Mac share still holds every expected volume.
The registry must be there too. The snapshot excludes it. A new VM has
no local Grafana database directory, and a `Directory` PV cannot create
one. Create the VM as in `src/scripts/deploy.sh` and prepare that one
disposable path before the platform play.

```bash
make destroy
orbctl create -a arm64 debian:trixie studio-infrastructure
grafana=src/kubernetes/services/telemetry/grafana/manifest.yaml
directory=$(yq -er '.storage.data.path' "$grafana")
orb -m studio-infrastructure -u root install -d -o 472 -g 472 "$directory"
make deploy
```

Restore Grafana's export before first use if its history matters. Never
enable `platform_create_volumes` on a repave. It creates missing Service
directories and can hide a missing datastore. Reserve it for the first
installation on a machine that has never held data.

The new cluster also has a new signing key. Update the public JWKS in
the [gateway policy](../../src/kubernetes/services/ai/agentgateway/README.md),
regenerate and release it, then replace both client tokens before testing
the gateway. Old tokens can still pass offline checks against an old key.

## 5. Rebuild every application

The registry's blobs survive but no release does, so each application's own
pipeline must run again. The dispatches are staggered by 20 s so the builds
do not compete for the node's memory. Each application's deploy recreates
its namespaces and binds its volumes again, labelled with its repository.

```bash
make redeploy-apps ARGS="--from $fleet"
```

Review the saved list and dispatch only repositories within the authorised
scope. Confirm a successful Deploy in each. The script warns and continues
if a dispatch fails.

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
