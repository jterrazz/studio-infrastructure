# Emergency access

Use this guide when the normal deployment path is down. The operator needs
physical access to the Mac and a known good revision. Record the time,
the last verified revision and the systems affected. Freeze deployments
and preserve the existing disk before attempting recovery.

## Reach the node

Use the Mac console if the tailnet is unavailable. The OrbStack transport
does not depend on the cluster network.

```bash
orb -m studio-infrastructure -u root k3s kubectl get nodes
orb -m studio-infrastructure -u root systemctl is-active k3s
orb -m studio-infrastructure -u root ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
ssh-keygen -lf src/ansible/inventories/known_hosts
```

If fingerprints differ, investigate before connecting. After a deliberate
rebuild verify the new public SSH key and server CA at the console. Update
the inventory and the studio-actions public CA in reviewed commits. Update
consumers together before restoring their delivery jobs.

## Keep the last working state

- Without GitHub, use a previously verified local checkout for diagnosis.
  A local deploy requires all pinned dependencies, Infisical and a working
  registry. Confirm CI is idle before any local change.
- Without Infisical, preserve running workloads, disks and existing access.
  Suspend rotation and rebuilds until the founder recovers access. An encrypted
  export alone cannot recover the key. Independent key custody and immutable
  offsite storage remain [outside the current recovery
  plan](back-up-and-restore.md#what-exists).
- With a missing mount or uncertain data, stop. Follow
  [Back up and restore](back-up-and-restore.md) on an isolated target.
  Compare counts before restoring traffic. Never initialize replacement
  volumes over an unknown disk.

## Prove recovery

Run the [operator checks](operate.md), confirm public health and Grafana
evaluation, and revoke emergency access before resuming delivery. Once a
year rehearse each failure on a disposable machine. Record the date,
elapsed recovery time, revision and any missing dependency. Keep the
exercise free of production credentials and notifications.
