# Emergency access

How to reach and protect the cluster when the normal way to deploy is gone: no tailnet,
no GitHub, no Infisical, or doubtful data. You need physical access to the Mac.

> Next: [Operate](operate.md), [Back up and restore](back-up-and-restore.md).

**First, freeze.** Stop every deployment, preserve the disk as it is, and write down the
time, the last revision known to work and what is affected.

## 1. Reach the node

From the Mac's own console. OrbStack does not use the cluster's network, so this works
without the tailnet.

```bash
orb -m studio-infrastructure -u root k3s kubectl get nodes
orb -m studio-infrastructure -u root systemctl is-active k3s
```

Then compare the machine's SSH key with the one this repository trusts:

```bash
orb -m studio-infrastructure -u root ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
ssh-keygen -lf src/ansible/inventories/known_hosts
```

- **They differ, and nobody rebuilt the machine**: investigate before you connect.
- **They differ after a rebuild**: renew trust, as follows.

### Renew trust after a rebuild

Do this through reviewed commits, before any pipeline runs again.

1. Update `src/ansible/inventories/known_hosts` here.
2. Update the cluster's certificate authority in studio-actions, in
   `actions/connect-cluster/action.yaml`.
3. **Move the studio-actions pin in every caller**: each application, and this repository's own
   workflows. A caller pins a commit, so it keeps the old authority until its pin moves.

Before a planned rebuild, rehearse this chain while the old machine still runs.

## 2. Keep what still works

| Missing | Do | Do not |
| --- | --- | --- |
| **GitHub** | diagnose from a local checkout you trust. A local deploy also needs Infisical, the registry and the pinned tools | deploy without checking that CI is idle |
| **Infisical** | leave everything running. The founder recovers the account | rotate, rebuild or restart: the backups' key is there and nowhere else |
| **The data, or its mount** | stop. Restore on an isolated target and compare the counts | create empty volumes over a disk you do not understand |

## Prove it

1. The [three readings](operate.md#2-take-the-three-readings) are quiet.
2. `https://health.jterrazz.com/healthz` answers 200, and Grafana evaluates its rules.
3. Any access opened for the emergency is revoked.

Only then resume deployments.

## Rehearse it

Once a year, replay each case on a disposable machine, without production credentials or
notifications. Record the date, the revision, how long recovery took, and what was
missing.
