# ADR-024: The monthly snapshot is consistent and encrypted to a public key

**Status:** Accepted
**Date:** 2026-10-25

## Context

The only backup was a `make backup MODE=snapshot` run by hand, 36 days old:
14.7 GB encrypted with AES-256-CBC, which cannot detect tampering. The script put
the Infisical client secret on curl's command line to fetch the passphrase.
Nothing scheduled it, and most of its bytes were the registry, which git can
rebuild.

## Decision

Once a month the node archives every volume with the workloads stopped, and
encrypts the archive to a public key whose private half it never holds.

- **When.** `roles/node_backup` installs a systemd timer for the first Sunday of
  the month at 03:30. With `Persistent=true`, a run missed while the Mac slept
  happens when it wakes.
- **How.** It stops the workloads with `k3s-killall.sh`, archives
  `/srv/studio/volumes` into `backups/` beside it on the Mac
  (`snapshot-<stamp>.tar.gz.age`), and starts k3s again. It keeps the three newest.
- **Consistent beats live.** Two to four minutes of downtime a month is better than
  databases captured in the middle of a write.
- **age encrypts it** to a public key committed in `group_vars/all/backup.yml`. The
  private half, `BACKUP_AGE_IDENTITY`, is in Infisical `/host`. Neither the node
  nor the deploy needs it. Unlike CBC, age authenticates what it decrypts.
- **The gateway's OAuth state is left out.** Replaying a credential that has since
  been renewed invalidates the live grant. Restore empty directories instead.
- **The registry is left out.** Application CI, the chart's publication and the
  platform's Images workflow rebuild it. It was 4.2 of 7.2 GB. The first snapshot
  weighed 1.9 GB.
- **By hand**, `make backup MODE=snapshot` takes one now. `make backup MODE=verify`
  decrypts the newest and lists its contents, and passes the key on standard input
  from end to end.

## Consequences

- A quarter of history sits on the Mac's disk, beside the data. A lost disk loses
  both. The offsite copy is the open half of this record.
- Restoring needs the private key: losing `BACKUP_AGE_IDENTITY` loses every
  snapshot. It is a key to keep, not to rotate.
- The former script's last archive was deleted on 2026-10-25, so
  `BACKUP_ENCRYPTION_KEY` decrypts nothing any more.

## Revisions

Revised 2026-12-19: the OAuth state is left out, and the registry is rebuilt by
application CI, the chart's publication and the Images workflow.

Revised 2026-12-16: the snapshot reads `/srv/studio/volumes` and writes `snapshot-<stamp>.tar.gz.age` under `backups/` beside the volumes.

Revised 2026-12-14: the snapshot is monthly with three kept, and the nightly
exports of [ADR-031](031-every-volume-is-exported-nightly-without-stopping-anything.md)
carry the day-to-day.

Revised 2026-12-15: renamed from "Backups are weekly, consistent, and encrypted
to a public key" (`024-backups-are-weekly-…`): the record decides the snapshot,
which has been monthly since the 14th, and the exports are ADR-031's. The
private key's home is `/host` ([ADR-036](036-the-infisical-tree-mirrors-the-repository.md)).
