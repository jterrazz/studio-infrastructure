# Data

A release can be down for minutes, and a graph can lose its history. A row in a product's
database cannot disappear. So data lives outside the machine that uses it, and every copy
is tested by restoring it.

## The disk outlives the machine

```text
 the Mac's disk
 ├── volumes/   the live data
 │      │ copied by the machine
 ├── exports/   7 nights
 └── backups/   3 snapshots
        ▲
        │ shared folder
 the virtual machine
 └── its own disk: Grafana's database
```

The virtual machine can be deleted and rebuilt. The files stay on the Mac, and the path in a
manifest says which is which:

| Path | If the machine is deleted |
| --- | --- |
| `/srv/studio/volumes` | the data stays. This is a link to the Mac's disk |
| `/var/lib/studio` | the data goes too. Only Grafana's own database lives there, since its dashboards are files in git |

## A missing folder is an error

Kubernetes can create a folder when something asks for one. That is dangerous here: with a
typo in a path, a database would start empty beside its real data, and look healthy. So:

- **The manifest always writes the folder's path.** It is never derived.
- **A missing folder stops the pod.** On a machine that holds data, it means a wrong path.
- **Deleting a release, a claim or a namespace keeps the files.**
- **The old version stops before the new one starts**, unless the manifest says otherwise.
  A few seconds of outage are better than two writers on one file.

## Two kinds of copy, and one proof

| | When (UTC) | What it gives |
| --- | --- | --- |
| **Export** | every night, 02:30 | each production volume, except those that say `backup: none`, copied the way its content allows: a SQL dump, ClickHouse's own backup, a safe SQLite copy, an archive of files. Nothing stops, and a newer version can load it ([ADR-031](../decisions/031-every-volume-is-exported-nightly-without-stopping-anything.md)) |
| **Snapshot** | first Sunday of the month, 03:30 | the volumes at one same instant, in one archive, with the cluster stopped for 2 to 4 minutes. The registry and the MCP gateway's login state are left out ([ADR-024](../decisions/024-the-monthly-snapshot-is-consistent-and-encrypted-to-a-public-key.md)) |
| **Restore proof** | every Wednesday | a recent night, loaded into throwaway databases, with every row count compared to the source |

The proof matters most: a backup nobody has restored is a hope.

**A new volume is saved without being registered.** The export finds the volumes by itself. A
production volume leaves it only by a line in its manifest, `backup: none`.

**The copies are encrypted**, and the machine that writes them cannot read them back. Two
files are not: each night's index, which lists volume names and sizes, and the temporary
dump of a [manual PostgreSQL upgrade](../guides/upgrade-a-datastore.md#5-clean-up), to delete
afterwards.

A failed night, a missed one and a proof older than eight days each raise an alert.

## What may be lost

| Data | Why it is accepted |
| --- | --- |
| Metrics (30 days), traces (30 days or 8 GiB), logs (90 days) | useful, owed to nobody. Only the snapshot holds them |
| The registry's images | rebuilt from their repositories. In no copy at all |
| The MCP gateway's login state | in no copy: an old one could revoke the live one. The maintainer signs in again |
| Grafana's own database | in the nightly export, not in the snapshot |
| Queues and caches | rebuilt by whoever writes them |
| Staging | holds nothing a user owns |

## What was rejected

- **Kubernetes' own volume provisioner** (k3s ships one): unreadable paths, and an empty
  folder after a recreation.
- **Copying a running database's files.** Such a copy may restore to nothing. If a database
  is not ready, its export fails instead.
- **A key on the machine** to encrypt backups. Whoever took the machine could read them.

## What can go wrong

- **The Mac's disk dies.** Every live volume and every automatic copy is on it, so all of them are lost.
  There is no automatic offsite copy yet: this is the largest limit of the design.
- **A database changes major version.** The new server cannot read the old files. It takes a
  dump and a restore: [Upgrade a datastore](../guides/upgrade-a-datastore.md).
- **A unit is renamed.** Its release name is the identity of its volume, so the new one would
  not find its data.

## Next

- [Back up and restore](../guides/back-up-and-restore.md): take a copy, prove it, and bring one thing back.
- [Upgrade a datastore](../guides/upgrade-a-datastore.md): the dump and restore a new major version takes.
