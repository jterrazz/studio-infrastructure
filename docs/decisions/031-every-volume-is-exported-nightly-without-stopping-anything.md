# ADR-031: Every volume is exported nightly, without stopping anything

**Status:** Accepted
**Date:** 2026-12-14

## Context

The only backup was the weekly snapshot of
[ADR-024](024-the-monthly-snapshot-is-consistent-and-encrypted-to-a-public-key.md):
stop k3s, archive `/var/lib/k8s-data`, start k3s again. It fell short in three
ways.

- **It cost an outage and still lost a week.** Every application and public site
  went down for two to four minutes each Sunday, and a loss could cost seven days.
- **It copied files, not data.** A PostgreSQL directory restores only into the same
  major version.
- **It held less than it seemed to.** Grafana's database lives at
  `/var/lib/grafana-node-local`, outside the archived tree, so a rebuild lost
  Grafana's users and preferences.

For want of a restorable export, someone made a copy by hand before each
migration. On 2026-12-14 the tree held 2.6 GB of `main.sqlite.bak-*` files beside
the 510 MB database of signews-api.

## Decision

The node exports every persistent volume each night at 02:30, without stopping
anything, and keeps seven nights. The cold snapshot stays, once a month.

`studio-export`, in `roles/node_backup`, is a systemd timer (`Persistent=true`)
at idle I/O priority. A night is a folder on the Mac, beside the volumes:
`~/.local/share/studio-infrastructure/exports/<UTC stamp>/`. It holds:

- one encrypted file per export;
- `counts.tsv.age`, the row counts read at the source;
- `index.tsv`, what was exported, skipped or failed. It is written last, so a night
  without one was cut short.

### Each volume is copied as its content asks

The export reads the cluster, not a list. The image of the pod that mounts a
volume names the engine.

| Engine | Copy | Why |
| --- | --- | --- |
| PostgreSQL | `pg_dumpall` through `kubectl exec`, kept only if it ends with its trailer line | plain SQL restores into a newer major |
| ClickHouse | `BACKUP DATABASE … TO File(…)`, which the node collects from the volume's `backups/` and removes | the engine's own online copy carries the materialized views, which a dump per table would have to reorder by hand |
| Anything else | the whole directory as a tar. Each SQLite database at most three levels down is replaced by a `VACUUM INTO` copy that passed `integrity_check` | `VACUUM INTO` is one read transaction: consistent under WAL, and it blocks no writer. `.backup` from a second process restarts on every write |

### A database is never copied as files

A raw copy that restores to nothing, recorded as a success, is the failure this
export exists to end.

- **The export waits for the database.** k3s answers before its pods do, after a
  boot and after the snapshot. The export waits up to ten minutes for every
  PostgreSQL and ClickHouse pod. Past that, the volume's export fails.
- **A volume with no running pod is judged on what it holds.** A PostgreSQL
  directory (`PG_VERSION`) or a ClickHouse one (`store/` beside `metadata/`) fails
  its export, whether its pod is terminating, failed or scaled to zero.

### Exporting is the default

A volume nobody thought about is exported, never forgotten. One is left out only
in two cases:

- its manifest says `storage.<volume>.backup: none`, which the chart writes on the
  volume as `studio.jterrazz.com/backup: none`: the telemetry stores, the registry
  and OpenPanel's Redis;
- it carries the label `studio.jterrazz.com/environment: staging`.

`backup_export_skip_volumes` repeated those choices for older volumes. It is empty.

### Keeping and encrypting

- **Seven nights are kept**, counted in nights where every export succeeded. A
  night with a failure stays only while it is the newest, to be read. Pruning runs
  after a failed run too, and a failure never deletes a good night.
- **Plaintext is removed at the start of a run as well as at its end.** A killed run
  cannot clean up after itself, so the next one does, alone under the lock.
- **Files are encrypted to the snapshot's public key** (`backup_age_recipient`,
  ADR-024). The node still holds no secret, and one private key restores both.

### Knowing that it worked

- **Freshness is one metric**, `studio_export_last_success_timestamp_seconds`,
  written only when every export of the night succeeded. The rule
  `host-export-stale` alerts past 30 hours. A failed export keeps the others and
  fails the systemd unit.
- **The proof is a drill**, `make restore-test`, on the Mac with Docker. Each
  export is loaded into a throwaway container of the image it came from, or opened
  for SQLite and archives. Every row count must match the source's, because a live
  write between a count and a dump looks exactly like a missing row. File sets are
  compared too, since the tar leaves out the databases copied separately.

### Why the snapshot stays

It runs on the first Sunday of the month at 03:30, and three are kept. It is the
only copy of the telemetry stores and of what an export skips, and the one restore
that needs no thought. A shared lock keeps it from stopping k3s during an export.

## Consequences

- **A loss costs a day, not a week**, and the weekly outage becomes a monthly one.
- **The export depends on three outside conventions**: `POSTGRES_USER` in the
  official PostgreSQL image; ClickHouse's default `backups` `allowed_path`, with
  its volume mounted at the data path; and a ClickHouse default user without a
  password ([ADR-019](019-openpanel-datastores-run-supported-versions.md)). If one
  breaks, that export fails loudly and the alert follows.
- **A database scaled to zero fails its export.** With no pod, nothing reads its
  engine.
- **Files beside a SQLite database travel in its nightly archive.** Keep temporary
  database copies outside the volume.
- **The exports sit on the same disk as the data**, as the snapshots do. The offsite
  copy is still open, and these files are what it will ship.
- **The backup Mac runs the drill every week** with its existing identity. Grafana
  warns on a failure, or after eight days without proof.
- **A missing metric reports `NoData`**, apart from an overdue export. So the host
  role and one export must come before the release that carries the rule.

## Revisions

Revised 2026-12-16: a night is `~/.local/share/studio-infrastructure/exports/<stamp>/`; a database with no pod fails its export, scaled to zero included; a missing metric reads `NoData`.

Revised 2026-12-18 for the Mac paths in ADR-045.

Revised 2026-12-18 after verifying that the old SQLite copies are gone.

Revised 2026-12-19 for the weekly restore on the backup Mac.

The owner accepted it on 2026-12-15 ("accept them all").
