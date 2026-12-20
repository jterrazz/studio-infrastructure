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
    D[("~/.local/share/studio-infrastructure/volumes<br/>volumes on the share")]
    B[("~/.local/share/studio-infrastructure/backups, ~/.local/share/studio-infrastructure/exports")]
    R["zot's blobs<br/>(a volume like the others)"]
  end

  subgraph VM["The VM (rebuilt)"]
    K["k3s, its SQLite state,<br/>every Helm release"]
    G["Grafana's database<br/>(/var/lib/studio)"]
    T["tailscaled's identity"]
  end

  D -. "symlink /srv/studio/volumes" .-> VM
```

- **Survives:** every volume under `~/.local/share/studio-infrastructure/volumes`, the backups and the
  registry's blobs, all on the Mac.
- **Lost and rebuilt by the deploy:** k3s and every platform release.
- **Lost and rebuilt by each application's CI:** every application release.
  No Helm release survives, which is why step 5 exists.
- **Lost and restored by hand if wanted:** Grafana's own database (logins,
  preferences), from the nightly export. Dashboards and rules are files in
  the tree and come back with the deploy.

## 1. Record the fleet

Freeze changes first. Save the Record of each instance with its verified
GitHub deployment, build digest and source revision while the receipts
are available. Capture needs live receipts. The successful deployment job
selects its receipt within its own execution window. A partial rerun can
reuse the previous successful Build and its Plan. The Plan row for the
environment selects the source. A weekly run can build one commit once
for both main and a tag. A manual release promotion uses the same
`restore-release` input as recovery. Two matching receipts block capture.

Store the reviewed plan outside the VM in protected storage. It includes
the job, attempt, artifact ID and report for each step. After artifact
expiry both preview and replay trust that copy and still check the
current deployment, successful jobs, image and source ref. A moved ref or a newer version tag
blocks the whole batch. Even a documentation push can move main. A
server CA change requires updating the pinned Actions revision in the
callers. Treat that as a new reviewed delivery. Rehearse the new trust
chain in isolation before stopping the old node, verify the intended
sources and recapture after delivery. Never edit a stored SHA to match.

```bash
set -eu
umask 077
capture="$HOME/.local/share/studio-infrastructure/replay/$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p "$(dirname "$capture")"
mkdir "$capture"
fleet="$capture/fleet.json"
make -s redeploy-apps APPLY= FLEET= > "$fleet"
make -s redeploy-apps APPLY= FLEET="$fleet" > "$capture/replay.json"
cmp "$fleet" "$capture/replay.json"
```

Both commands are previews with dispatch disabled. Stop on any difference.
Record the first artifact expiry in UTC alongside the plan, indexed by
environment, run, attempt, job, artifact, SHA and digest. Keep previous
captures on the agents' Mac. Repeat after each delivery and each Sunday
rebuild while the new receipts are available.

## 2. Verify recovery before the outage

Use [Back up and restore](back-up-and-restore.md) to check the latest
export, including Grafana. Inspect the snapshot listing with
`make backup MODE=verify`. Independently check the entire archive on the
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
one. Create the VM as in `tools/deliver/deploy.sh` and prepare that one
disposable path before the platform play.

```bash
make destroy CONFIRM=studio-infrastructure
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

After a rebuild, renew the SSH and API trust pins from the console as in
[Emergency access](emergency-access.md). Confirm the saved revisions
still use a trusted pipeline before restoring traffic. A release instance
uses the current workflow on main with the recorded version tag and commit.
The workflow rejects a moved tag or a newer release. A push instance requires the recorded
commit to remain the head of main. Rebuilding can change the image digest
when a base image moves. Check the new scan before accepting that change.

```bash
make redeploy-apps FLEET="$fleet" APPLY=yes
```

The first failed dispatch stops the sequence. Verify each Deploy and
compare all data counts before admitting traffic.

## Prove it

```bash
helm list -A --failed          # empty
make test VANTAGE=auto
make test VANTAGE=node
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
| `orbctl create` fails or the VM has no DNS | an OrbStack image change | read the hazards in `tools/deliver/deploy.sh` and the `base` and `resolved` roles |
| An application stays absent | its dispatch failed | run its Deploy workflow by hand in its repository |
