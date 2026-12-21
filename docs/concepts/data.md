# Data

Data is the one thing this infrastructure may never lose. A release can be
down for minutes and a graph can lose its history. A row of a product's
database cannot disappear.

> **Protect** · [Security](security.md) · [Secrets](secrets.md) · **Data** ·
> next: [Delivery](delivery.md)

## Where the bytes are

```mermaid
flowchart TB
  subgraph mac["The Mac's disk"]
    volumes[("volumes/")]
    copies[("exports/ and backups/")]
  end
  subgraph vm["The virtual machine"]
    link["/srv/studio/volumes<br/>a link to the Mac"]
    local["/var/lib/studio<br/>its own disk"]
  end

  link --- volumes
  volumes -. "copied by" .-> copies
```

The path says what survives. Under `/srv/studio/volumes`, data is on the Mac
and outlives the machine. Under `/var/lib/studio`, it goes with it; Grafana's
working database is there, since its dashboards are files in git.

## Why storage is never implicit

Kubernetes normally creates a directory when something asks for one. That
hides the only fact that matters, and a recreated claim silently gets an empty
one. Here the chart does four things differently.

- **The directory is always written in the manifest**, never derived.
- **A missing directory stops the pod.** On a machine that holds data, it is a
  wrong path, not a new volume.
- **Deleting a release, a claim or a namespace keeps the bytes.**
- **A workload with a volume stops before its successor starts**, unless its
  manifest says otherwise. A few seconds of outage, instead of two writers on
  one file.

## The copies

```mermaid
flowchart LR
  live[("Live volumes")] -- "every night, 02:30<br/>nothing stops" --> exp["Export<br/>7 nights kept"]
  live -- "first Sunday, 03:30<br/>2 to 4 min of outage" --> snap["Snapshot<br/>3 kept"]
  exp -- "every Wednesday" --> drill["Restore proof"]
```

| | What it is | Why |
| --- | --- | --- |
| **Export** | each volume copied the way its content allows: a SQL dump, ClickHouse's own backup, a safe SQLite copy, an archive of files | consistent without stopping anything, and restorable in a newer version ([ADR-031](../decisions/031-every-volume-is-exported-nightly-without-stopping-anything.md)) |
| **Snapshot** | every volume on the Mac except the registry and the MCP gateway's login state, archived with the cluster stopped | one coherent state of all of them ([ADR-024](../decisions/024-the-monthly-snapshot-is-consistent-and-encrypted-to-a-public-key.md)) |
| **Restore proof** | the last night loaded into throwaway databases, every row count compared with the source | a backup nobody has restored is a hypothesis |

The export finds the volumes by itself: a new one is saved without being
registered. All copies are encrypted, and the node cannot read them back
([Secrets](secrets.md#the-one-that-cannot-be-replaced)). A failed night, a
missed one and a proof older than eight days each raise an alert.

## What may be lost

| Data | Why it is accepted |
| --- | --- |
| Metrics (30 days), traces (30 days or 8 GiB), logs (90 days) | useful, owed to nobody. Only the snapshot holds them |
| The registry's images | rebuilt from their repositories. In no copy at all |
| The MCP gateway's OAuth state | in no copy: an old one could revoke the live grant. The founder consents again |
| Grafana's own database | in the nightly export, not in the snapshot |
| Queues and caches | rebuilt by whoever writes them |
| Staging | holds nothing a user owns |

A production volume leaves the export only by a line in its manifest,
`backup: none`.

## What was rejected

- **k3s' volume provisioner**: opaque paths, and an empty directory after a
  recreation.
- **Copying a running database's files.** Such a copy may restore to nothing.
  If a database is not ready, its export fails instead.
- **A key on the node** to encrypt backups. Whoever took the node could read
  them.

## What can go wrong

- **The Mac's disk dies.** The volumes, exports and snapshots are all on it. A
  verified night is copied to the second Mac by hand; an automatic offsite
  copy does not exist yet. **This is the largest open risk.**
- **A database changes major version.** The new server cannot read the old
  files. It takes a dump and a restore:
  [Upgrade a datastore](../guides/upgrade-a-datastore.md).
- **A unit is renamed.** Its release name is the identity of its volume, so
  the new one would not find its data.

To restore anything: [Back up and restore](../guides/back-up-and-restore.md).
