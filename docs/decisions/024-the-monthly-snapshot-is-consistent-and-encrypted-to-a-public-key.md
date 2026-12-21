# ADR-024: The monthly snapshot is consistent and encrypted to a public key

**Status:** Accepted
**Date:** 2026-10-25

## Context

The one backup was a manual `make backup MODE=snapshot` run 36 days earlier: 14.7 GB of
AES-256-CBC with no MAC, keyed by a passphrase the script fetched by putting
the Infisical client secret on curl's command line. Nothing scheduled it, and
most of its bytes were the registry, which git can rebuild.

## Decision

Revised 2026-12-19

- **The node takes the snapshot**, `roles/node_backup`: a systemd timer on the first
  Sunday of the month at 03:30 (`Persistent=true`, so a run the Mac slept
  through happens on wake) stops the workloads with `k3s-killall.sh`, tars
  `/srv/studio/volumes` into `backups/` beside it on the Mac
  (`snapshot-<stamp>.tar.gz.age`), starts k3s again, and keeps the three
  newest. Consistent
  beats live: two to four minutes of downtime a month against databases
  captured mid-write.
- **Encrypted with age to a public key** committed in
  `group_vars/all/backup.yml`; the private half is `BACKUP_AGE_IDENTITY` in
  Infisical `/host`, and nothing on the node or in the
  deploy needs it. age authenticates what it decrypts, which CBC did not.
- **OAuth renewal and access state stay out.** Replaying a rotated
  credential invalidates a live grant. Restore empty directories.
- **The registry is left out.** Application CI, chart publication and
  the platform Images workflow rebuild its contents. It was 4.2 of the 7.2 GB. The first snapshot was 1.9 GB.
- **`make backup MODE=snapshot`** runs a snapshot now; `make backup MODE=verify` decrypts the
  newest and lists what it holds, the key carried on stdin end to end.

## Consequences

- A quarter of history sits on the Mac's disk, beside the data: a lost disk
  loses both. An offsite copy is the open half of this record.
- Restoring needs the private key, so losing `BACKUP_AGE_IDENTITY` loses every
  snapshot; it is a key to keep, not to rotate.
- The last archive the openssl script made was deleted on 2026-10-25, so
  `BACKUP_ENCRYPTION_KEY` decrypts nothing any more.

## Revisions

Revised 2026-12-16: the snapshot reads `/srv/studio/volumes` and writes `snapshot-<stamp>.tar.gz.age` under `backups/` beside the volumes.

Revised 2026-12-14: the snapshot is monthly with three kept, and the nightly
exports of [ADR-031](031-every-volume-is-exported-nightly-without-stopping-anything.md)
carry the day-to-day.
Revised 2026-12-15: renamed from "Backups are weekly, consistent, and encrypted
to a public key" (`024-backups-are-weekly-…`): the record decides the snapshot,
which has been monthly since the 14th, and the exports are ADR-031's. The
private key's home is `/host` ([ADR-036](036-the-infisical-tree-mirrors-the-repository.md)).
