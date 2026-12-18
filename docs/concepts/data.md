# Data

Data is the one thing the estate may never lose. The cluster can be destroyed
and rebuilt, a release can be down for minutes, a dashboard's history can
vanish: all acceptable. A lost row of a product's database is not. This page
explains where data lives, how it outlives the cluster, how it is copied, and
what is deliberately treated as disposable.

> **For:** anyone adding a volume, planning a risky change, or facing a
> restore. **Before:** [Units](units.md), [The node](node.md). **Next:**
> [Back up and restore](../guides/back-up-and-restore.md),
> [Upgrade a datastore](../guides/upgrade-a-datastore.md).

## Why it exists in this form

Kubernetes' default answer to storage is a provisioner that creates a volume
when a claim asks. On one node that hides the only fact that matters: where
the bytes are. A recreated claim silently gets an empty directory, and the
path is an opaque identifier. Here every volume is declared, sits at a path
that says who owns it, and survives the deletion of everything above it
([ADR-008](../decisions/008-storage-on-orbstack-spends-fsyncs-not-bytes.md)).

## Where the bytes are

```mermaid
flowchart TB
  subgraph mac["The Mac's disk: ~/.local/share/studio-infrastructure (0700)"]
    volumes["volumes/<br/>services/<capability>/<service>/<volume><br/>applications/<app>/<environment>/<volume>"]
    backups["backups/ monthly snapshots<br/>exports/ one folder per night"]
  end

  subgraph vm["The node"]
    link["/srv/studio/volumes (link to Mac)"]
    local["/var/lib/studio (local to the VM)"]
  end

  link --- volumes
  jobs["Backup jobs"] -->|write beside resolved volumes| backups
```

Two roots, and the root says what survives:

| Root on the node | Lives on | Survives a rebuild of the VM | Holds |
| --- | --- | --- | --- |
| `/srv/studio/volumes` | the Mac share | yes | persistent data. Snapshots and exports sit beside the resolved directory on the Mac |
| `/var/lib/studio` | the VM's own disk | no | Grafana's working database, the collector's read offsets, the export's scratch space |

A [repave](../guides/repave-the-cluster.md) preserves the share. The
VM-local Grafana volume needs separate preparation before the platform play.

## How a volume is declared

A unit's `storage` section is the only place in a manifest where a mistake
can lose data, so it is the only place where nothing is implicit.

- The directory is **always written** (`storage.<volume>.path`). Its form
  follows the grammar, and a check compares each service's paths with it, but
  the chart never invents one: a derived path that differed from where the
  data really is would start a database empty beside its data.
- The volume is a hostPath of type **`Directory`**. If the directory is
  missing, the pod does not start. On a node that holds data, a missing
  directory is a wrong path, never a new volume.
- The reclaim policy is **`Retain`**, and the volume names the one claim that
  may bind it. Deleting a release, a claim or a namespace keeps the bytes.
- A workload that mounts a volume is replaced with **`Recreate`**: a short
  outage instead of two writers on one database file.

## Three copies in time

```mermaid
flowchart LR
  live[("Live volumes")] -- "every night 02:30,<br/>nothing stopped" --> exp["Nightly export<br/>7 good nights kept"]
  live -- "first Sunday 03:30,<br/>cluster stopped 2 to 4 min" --> snap["Monthly snapshot<br/>3 kept"]
  exp -- "make restore-test" --> drill["Restore drill:<br/>row counts compared"]
  exp -. "planned" .-> off["Offsite copy"]
```

| Copy | How | Why this way |
| --- | --- | --- |
| **Nightly export** | each eligible volume exported according to its content: a logical dump for PostgreSQL, ClickHouse's own online backup, a safe copy for SQLite, a tar for files | a logical dump restores into a newer major version and is consistent without stopping anything ([ADR-031](../decisions/031-every-volume-is-exported-nightly-without-stopping-anything.md)) |
| **Monthly snapshot** | the cluster is stopped and the Mac volumes tree except the registry is archived | a consistent tree, including caches and telemetry on the share ([ADR-024](../decisions/024-the-monthly-snapshot-is-consistent-and-encrypted-to-a-public-key.md)) |
| **Restore drill** | a night's exports are loaded into throwaway containers and their row counts compared with the source | a backup nobody has restored is a hypothesis |

The exporter skips staging, volumes marked `backup: none` and any
explicit exclusions in the backup role's inputs. The job reports the
reason in its index. Everything is encrypted with `age` to a
public key, so the node holds nothing that can read its own backups
([Secrets](secrets.md#the-one-secret-that-cannot-be-regenerated)).

## What is disposable, on purpose

| Data | Treatment | Why |
| --- | --- | --- |
| Metrics, logs, traces | not exported; in the monthly snapshot only | history is useful, not owed to anyone; losing it is accepted, being blind without knowing is not |
| Grafana's database | on the VM's disk, lost at a rebuild | dashboards and rules are files in git; the nightly export also captures the database |
| The registry | never backed up | every image is rebuilt from its repository by `make redeploy-apps` |
| OpenPanel's Redis, Plan's pre-migration dumps | not exported | a queue and a copy of what the export already takes |
| Staging volumes | not exported | staging holds nothing a user owns |

Logs are kept 90 days and traces 30. A product that needs a durable audit
trail should keep it with the product data. These technical retention
settings do not establish legal obligations.

## What was rejected

- **k3s' local-path provisioner**, for the opaque paths and the empty
  directory after a recreate
  ([ADR-007](../decisions/007-k3s-runs-single-node-on-sqlite.md)).
- **Copying live database files.** A raw copy of a database being written
  restores to nothing. A database whose pod is not ready is waited for, and
  its export fails rather than being copied as files.
- **Only the cold snapshot.** Stopping the cluster every night is too much
  downtime; once a month is the price of one consistent whole.
- **Symmetric encryption with a key on the node.** A stolen node would read
  its backups.
- **A weekly automatic drill.** The drill needs the private key, and nothing
  on the estate is allowed to hold it yet. It runs by hand.

## What can go wrong

- **The disk dies.** Volumes and their backups share the Mac's disk. A copy
  of a verified night is kept on the second Mac by hand; the automated
  offsite copy is the largest item of [TODO.md](../../TODO.md).
- **A night fails silently.** It cannot: freshness is a metric written only
  when every export of the night succeeded, and three rules watch it
  (`host-export-stale`, `host-export-failed`, `host-export-missed`).
- **A major version upgrade of a database.** The data directory of one major
  does not open in the next. The procedure is dump, verify, restore, compare:
  [Upgrade a datastore](../guides/upgrade-a-datastore.md). All three
  PostgreSQL instances moved to 18 this way on 16 December 2026, with every
  table's row count compared.
- **A rename.** A release's name and namespace are the identity of its
  volume. A missing directory blocks the mount. A wrong existing directory may
  start the unit empty.

## Where it lives

- The volume template and its refusals:
  `src/kubernetes/charts/manifest/templates/storage.yaml`, pinned path by
  path in the chart's `storage_test.yaml` suite.
- The export, the snapshot and their timers: `src/ansible/roles/node_backup/`.
- The gestures: `make backup MODE=snapshot`, `make restore-test`, `make test`.
- The proof on the live cluster: `specs/specs/health/volumes/bound.test.ts`
  and `specs/specs/node/storage/modes.test.ts`.
