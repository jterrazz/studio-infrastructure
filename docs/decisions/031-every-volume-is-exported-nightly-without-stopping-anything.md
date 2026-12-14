# ADR-031: Every volume is exported nightly, without stopping anything

**Status:** Proposed
**Date:** 2026-12-14

## Context

The one backup was the weekly snapshot of
[ADR-024](024-backups-are-weekly-consistent-and-encrypted-to-a-public-key.md):
`k3s-killall`, a tar of `/var/lib/k8s-data`, k3s again. It took every app and
public site down for two to four minutes each Sunday, a loss cost up to a week,
and the copy was crash-consistent files: a PostgreSQL directory that restores
only into the same major. It also held less than it seemed to. Grafana's
database lives at `/var/lib/grafana-node-local`, outside the tree it tars, so a
repave lost Grafana's users and preferences; and on 2026-12-14 the tree held
2.6 GB of hand-made `main.sqlite.bak-*` copies beside signews-api's 510 MB
database, taken before each migration for want of a restorable export.

## Decision

- **The node exports every persistent volume each night at 02:30**,
  `roles/backup`, `studio-export`: a systemd timer (`Persistent=true`), idle
  I/O priority, nothing stopped. A night is
  `~/.studio-infrastructure/exports/<UTC stamp>/` on the Mac: one age file per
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
  ready; past that, the volume's export fails. Only a database with no pod at
  all, scaled to zero, is exported as the files it is.
- **Skipping is the declaration, exporting is the default.** A volume is left
  out only when its PV carries `studio.jterrazz.com/backup: none`, is labelled
  `studio.jterrazz.com/environment: staging`, or is named in
  `backup_export_skip_volumes`: the telemetry stores, the registry, OpenPanel's
  Redis and Plan's pre-migration dumps. A volume nobody thought about is
  exported, never forgotten.
- **Encrypted to the snapshot's public key** (`backup_age_recipient`,
  ADR-024): the node still holds no secret, and one private key restores both.
- **Freshness is one metric**:
  `studio_export_last_success_timestamp_seconds`, written to node-exporter's
  textfile collector only when every export of the night succeeded. The
  `platform-export-stale` rule alerts past 30 hours. A failed export keeps the
  others, fails the unit, and prunes nothing.
- **Seven nights are kept**, counted in nights that fully succeeded.
- **The proof is a drill**, `make export-drill`, on the Mac with docker: each
  export of a night is loaded into a throwaway container of the image it came
  from (or opened, for SQLite and file archives) and its row counts are
  compared with the source's. SQLite and file archives must match exactly;
  PostgreSQL and ClickHouse, counted just before a dump of a live source, may
  drift by ten rows or 2%.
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
- A database scaled to zero is exported as files: with no pod, nothing reads
  its engine, and nothing writes its directory either.
- What sits beside a SQLite database rides in the nightly tar: signews-api's
  `.bak` copies cost about 2.6 GB a night until they are deleted.
- The exports sit on the Mac's disk, beside the data, as the snapshots do: the
  offsite copy stays the open half, and these files are what it ships.
- The drill is run by hand, since it needs the private key; nothing alerts on
  a drill nobody ran.
- The skip list is this repository's knowledge of other units' volumes. A
  manifest that declares its own storage can declare `backup: none` there, the
  chart writes the annotation, and the list empties.
