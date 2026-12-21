# ADR-031: Every volume is exported nightly, without stopping anything

**Status:** Accepted
**Date:** 2026-12-14

## Context

The one backup was the weekly snapshot of
[ADR-024](024-the-monthly-snapshot-is-consistent-and-encrypted-to-a-public-key.md):
`k3s-killall`, a tar of `/var/lib/k8s-data`, k3s again. It took every app and
public site down for two to four minutes each Sunday, a loss cost up to a week,
and the copy was crash-consistent files: a PostgreSQL directory that restores
only into the same major. It also held less than it seemed to. Grafana's
database lives at `/var/lib/grafana-node-local`, outside the tree it tars, so a
repave lost Grafana's users and preferences; and on 2026-12-14 the tree held
2.6 GB of hand-made `main.sqlite.bak-*` copies beside signews-api's 510 MB
database, taken before each migration for want of a restorable export.

## Decision

Revised 2026-12-19

Revised 2026-12-18.

- **The node exports every persistent volume each night at 02:30**,
  `roles/node_backup`, `studio-export`: a systemd timer (`Persistent=true`), idle
  I/O priority, nothing stopped. A night is
  `~/.local/share/studio-infrastructure/exports/<UTC stamp>/` on the Mac, beside the volumes: one age file per
  export, `counts.tsv.age` (the row counts read at the source) and `index.tsv`
  (what was exported, skipped or failed; written last, so a night without one
  was cut short).
- **A volume is exported the way its content asks**, read off the cluster, not
  off a list. The image of the pod that mounts it names the engine:
  - `postgres`: `pg_dumpall` through `kubectl exec`, kept only if it ends in
    its trailer line. Plain SQL, so it restores into a newer major.
  - `clickhouse-server`: `BACKUP DATABASE … TO File(…)`, ClickHouse's own
    online copy, which carries the materialized views a per-table dump would
    have to re-order by hand; the node picks the archive up from the volume's
    `backups/` and removes it.
  - anything else: the whole directory as a tar, with each SQLite database at
    most three levels down replaced by a `VACUUM INTO` copy that passed
    `integrity_check`. `VACUUM INTO` and not `.backup`: one read transaction,
    consistent under WAL, blocking no writer, where `.backup` from a second
    process restarts on every write of the app.
- **A database whose pod is not up is waited for, never copied as files.**
  k3s answers before its pods do, after a boot and after the snapshot. The
  export waits up to ten minutes for every PostgreSQL and ClickHouse pod to be
  ready; past that, the volume's export fails. A volume no running pod mounts
  is judged on what it holds: a PostgreSQL data directory (`PG_VERSION`) or a
  ClickHouse one (`store/` beside `metadata/`) is never copied as files, whether
  its pod is terminating, failed or scaled to zero, and its export fails. A
  raw copy of a database that restores to nothing, recorded as a success, is
  the failure this export exists to end.
- **Skipping is the declaration, exporting is the default.** A volume is left
  out only when its manifest says `storage.<volume>.backup: none`, which the
  manifest chart writes on the PersistentVolume as
  `studio.jterrazz.com/backup: none`, or when it is labelled
  `studio.jterrazz.com/environment: staging`: the telemetry stores, the
  registry and OpenPanel's Redis. A volume nobody
  thought about is exported, never forgotten. `backup_export_skip_volumes`
  repeated those decisions for the pre-restructure volumes until the
  restructure was applied; it is empty.
- **A night that failed does not pile up.** The seven newest nights in which
  every export succeeded stay; a night with a failure stays only while it is
  the newest, to be read. Pruning runs after a failed run too.
- **Plaintext is removed at the start of a run as well as at its end**: a
  killed run cannot run its trap, and the next one, alone under the lock,
  clears what it left.
- **Encrypted to the snapshot's public key** (`backup_age_recipient`,
  ADR-024): the node still holds no secret, and one private key restores both.
- **Freshness is one metric**:
  `studio_export_last_success_timestamp_seconds`, written to node-exporter's
  textfile collector only when every export of the night succeeded. The
  `host-export-stale` rule alerts past 30 hours. A failed export keeps the
  others, fails the unit, and prunes nothing.
- **Seven nights are kept**, counted in nights that fully succeeded.
- **The proof is a drill**, `make restore-test`, on the Mac with docker: each
  export of a night is loaded into a throwaway container of the image it came
  from (or opened, for SQLite and file archives) and its row counts are
  compared with the source's. Every count must match. A live write
  between a count and a dump is indistinguishable from a missing row.
  Compare file sets too, since the tar excludes databases copied separately.
- **The cold snapshot stays, monthly**: the first Sunday at 03:30, three kept.
  It is the only copy of the telemetry stores and of whatever sits in a volume
  that an export skips, and the one restore that needs no thought. The export
  and the snapshot share a lock, so the snapshot never stops k3s under an
  export.

## Consequences

- A loss costs a day, not a week, and the weekly outage becomes a monthly one.
- The export leans on three conventions outside this tree: the official
  PostgreSQL image's `POSTGRES_USER`, ClickHouse's default `backups`
  `allowed_path` with its volume mounted at the data path, and a no-password
  ClickHouse default user (ADR-019). A break in any of them fails that export
  loudly, and the alert follows.
- A database scaled to zero fails its export: with no pod nothing reads its
  engine, and its directory is never copied as files.
- Files beside a SQLite database travel in its nightly archive. Keep
  temporary database copies outside the volume.
- The exports sit on the Mac's disk, beside the data, as the snapshots do: the
  offsite copy stays the open half, and these files are what it ships.
- The backup Mac runs the drill weekly with its existing identity. Grafana
  warns on failure or eight days without proof.
- The rule `host-export-stale` reports `NoData` on a missing metric, apart
  from an overdue export: the host role and one export come before the
  release that carries the rule.

## Revisions

Revised 2026-12-16: a night is `~/.local/share/studio-infrastructure/exports/<stamp>/`; a database with no pod fails its export, scaled to zero included; a missing metric reads `NoData`.

Revised 2026-12-18 for the Mac paths in ADR-045.

Revised 2026-12-18 after verifying that the old SQLite copies are gone.

Revised 2026-12-19 for the weekly restore on the backup Mac.

The owner accepted it on 2026-12-15 ("accept them all").
