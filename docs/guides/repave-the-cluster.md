# Repave the cluster

How to delete the virtual machine and rebuild the whole cluster from this repository.
The data stays on the Mac. Everything is down for a full deploy, then for the redeploy
of every application.

> Before: [The node](../concepts/node.md),
> [Back up and restore](back-up-and-restore.md). Next: [Operate](operate.md).

Do it when the machine is damaged beyond what a deploy repairs, or to prove that the
repository still rebuilds the estate. For one broken release or service, use
[Operate](operate.md).

## What survives

| | |
| --- | --- |
| **Survives**, on the Mac | every volume there, the registry's images, exports, snapshots |
| **Comes back with the deploy** | k3s and every platform release |
| **Comes back with each application's pipeline** | every application |
| **Comes back by hand** | Grafana's own database, from an export, if you want its history |
| **Is replaced** | the machine's SSH key, the cluster's certificate authority and its signing key |

The last line matters most: everything that trusted the old keys must learn the new
ones (steps 4 and 5).

## 1. Record the fleet

Freeze every change first. Then save which commit and image each application runs,
while GitHub still holds the proof:

```bash
set -eu; umask 077
capture="$HOME/.local/share/studio-infrastructure/replay/$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p "$(dirname "$capture")"; mkdir "$capture"
fleet="$capture/fleet.json"

make -s redeploy-apps APPLY= FLEET= > "$fleet"
make -s redeploy-apps APPLY= FLEET="$fleet" > "$capture/replay.json"
cmp "$fleet" "$capture/replay.json"
```

Both commands only read. Stop if they differ.

- **Keep the plan outside the virtual machine.** It is the only trace left once GitHub's
  artifacts expire. Note the first expiry date beside it.
- **Capture again after any delivery.** The replay refuses a branch or tag that moved,
  even by a commit to the documentation. Never edit a recorded commit to make it pass.

## 2. Verify recovery before the outage

1. Check that last night's export restores: `make restore-test`.
2. Check that the export includes Grafana, if you want its history.
3. Read the snapshot you would fall back on, to the end:

   ```bash
   set -euo pipefail
   age -d -i "$IDENTITY_FILE" "$SNAPSHOT" | tar -tzf - > /dev/null
   ```

Stop on any error or missing volume.

## 3. Stop the workloads

```bash
orb -m studio-infrastructure -u root /usr/local/bin/k3s-killall.sh
```

`systemctl stop k3s` is not enough: it leaves the containers running and writing.

## 4. Repave

1. **Check that every expected volume is on the Mac**, the registry's included. No
   snapshot holds that one.
2. **Destroy, create, deploy.** Grafana's directory is on the machine's own disk, so it
   is the one directory to create by hand:

   ```bash
   make destroy CONFIRM=studio-infrastructure
   orbctl create -a arm64 debian:trixie studio-infrastructure

   grafana=src/kubernetes/services/telemetry/grafana/manifest.yaml
   directory=$(yq -er '.storage.data.path' "$grafana")
   orb -m studio-infrastructure -u root install -d -o 472 -g 472 "$directory"
   make deploy
   ```

3. **Restore Grafana's database** now, if you want its history. The deploy has just started
   Grafana, so stop it first.
4. **Give the MCP gateway the new signing key**, then new tokens to its clients
   ([how](../../src/kubernetes/services/ai/agentgateway/README.md)). Until then it
   accepts the old tokens and refuses the new.

**Never enable `platform_create_volumes` here.** It creates missing directories, and
would hide lost data behind an empty database. It is for a machine that has never held
any.

## 5. Rebuild every application

1. **Renew trust.** Read the new SSH key and certificate authority at the machine's console, and
   update them as in [Emergency access](emergency-access.md#renew-trust-after-a-rebuild).
   Without that, no pipeline can connect.
2. **Replay the fleet:**

   ```bash
   make redeploy-apps FLEET="$fleet" APPLY=yes
   ```

   It checks every application before it starts one, and refuses them all if a single `main` or
   tag has moved since the plan.
3. **Deploy by hand what the plan can no longer replay.** Renewing trust moves the `main` of each
   caller, so expect this:
   - an environment that ships on `push` is redeployed by that reviewed commit;
   - an environment that ships on `release` runs its Deploy workflow from `main`, with
     `restore-release` set to `<tag>@<commit>`, taken from the plan.
4. **Follow each Deploy.** The command stops if a run cannot start, not if a run fails.

A rebuilt image can differ from the old one if its base image moved, so read the new scan. Compare
every data count before you let traffic in. Record the fleet again once everything runs.

## Prove it

```bash
helm list -A --failed          # empty
kubectl get pv                 # every volume Bound, with Retain
make test VANTAGE=auto
make test VANTAGE=node
```

Then compare the data counts with those from before, check that
`https://health.jterrazz.com/healthz` answers 200, and that both MCP clients list their
tools.

## If it goes wrong

| Symptom | Cause | Gesture |
| --- | --- | --- |
| No private host answers | the machine joined the network as `studio-infrastructure-2` | [the identity collision](operate.md#tailscale-identity-collision) |
| Every MCP client gets 401 | the gateway still has the old key, or the clients their old tokens | step 4 |
| A pod with data stays Pending | its directory is missing on the Mac | restore it. Never create it empty |
| `orbctl create` fails, or the machine has no DNS | OrbStack's image changed | read the comments in `tools/deliver/deploy.sh` and in the roles `node_base` and `node_resolved` |
| An application is absent | its deploy failed, or was refused | read its run, then step 5 |
