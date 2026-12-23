# Emergency access

Reach the cluster when GitHub, Infisical or the private network is gone, and protect what
still works. You need a terminal on the cluster's Mac. If the sites are simply down, start
with [Everything is down](everything-is-down.md).

**First, freeze.** Stop every deployment and leave the disk as it is. Write down the time,
the last revision known to work and what is affected.

## 1. Reach the node

OrbStack does not use the cluster's network, so this works without the tailnet:

```bash
orb -m studio-infrastructure -u root k3s kubectl get nodes
orb -m studio-infrastructure -u root systemctl is-active k3s
```

Expect one node, `Ready`, then `active`.

Now check that it is the machine you think it is. Compare its SSH key with the one this
repository trusts:

```bash
orb -m studio-infrastructure -u root ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
ssh-keygen -lf src/ansible/inventories/known_hosts
```

| The two fingerprints | Do |
| --- | --- |
| are equal | continue |
| differ, and nobody rebuilt the machine | investigate before you connect |
| differ after a rebuild | renew trust, below |

### Renew trust after a rebuild

A new machine has a new SSH key and a new certificate authority. Until everything that
connects to it knows them, no pipeline can deploy. Use reviewed commits, before any
pipeline runs again:

1. Update `src/ansible/inventories/known_hosts` here.
2. Update the cluster's certificate authority in the `studio-actions` repository, in
   `actions/connect-cluster/action.yaml`.
3. **Move the version of studio-actions in every caller**: each application, and this
   repository's own workflows. A caller names one exact commit, so it keeps the old
   authority until you move it.

Before a planned rebuild, rehearse this chain while the old machine still runs.

## 2. Keep what still works

| Missing | Do | Do not |
| --- | --- | --- |
| **GitHub** | diagnose from a local checkout you trust. A local deploy also needs Infisical, the registry and the pinned tools | deploy without checking that CI is idle |
| **Infisical** | leave everything running: the units already have their secrets. The maintainer recovers the account | rotate, rebuild or restart. Opening a backup needs a key from Infisical |
| **The data, or its mount** | stop. Restore on an isolated target and compare the counts | create empty volumes over a disk you do not understand |

## Prove it

1. The [three readings](operate.md#take-the-three-readings) are quiet.
2. `https://health.jterrazz.com/healthz` answers 200, and Grafana evaluates its rules.
3. Any access opened for the emergency is revoked.

Only then resume deployments.

## Rehearse it

Once a year, replay each case on a disposable machine, without production credentials or
notifications. Record the date, the revision, how long recovery took, and what was
missing.

## Next

- [Operate](operate.md): start from a symptom, once you are in.
- [Back up and restore](back-up-and-restore.md): bring back data that is lost or damaged.
