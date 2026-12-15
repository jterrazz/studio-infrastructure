# ADR-024: Backups are weekly, consistent, and encrypted to a public key

**Status:** Accepted
**Date:** 2026-10-25

Revised 2026-12-14: the snapshot is monthly with three kept, and the nightly
exports of [ADR-031](031-every-volume-is-exported-nightly-without-stopping-anything.md)
(Proposed) carry the day-to-day; the title and file name keep the old cadence.

## Context

The one backup was a manual `make backup` run 36 days earlier: 14.7 GB of
AES-256-CBC with no MAC, keyed by a passphrase the script fetched by putting
the Infisical client secret on curl's command line. Nothing scheduled it, and
most of its bytes were the registry, which git can rebuild.

## Decision

- **The node takes the snapshot**, `roles/backup`: a systemd timer on the first
  Sunday of the month at 03:30 (`Persistent=true`, so a run the Mac slept
  through happens on wake) stops the workloads with `k3s-killall.sh`, tars
  `/var/lib/k8s-data`, starts k3s again, and keeps the three newest. Consistent
  beats live: two to four minutes of downtime a month against databases
  captured mid-write.
- **Encrypted with age to a public key** committed in
  `group_vars/all/backup.yml`; the private half is `BACKUP_AGE_IDENTITY` in
  Infisical `/studio-infrastructure`, and nothing on the node or in the
  deploy needs it. age authenticates what it decrypts, which CBC did not.
- **The registry is left out**: `make redeploy-apps` rebuilds every image from
  its repository, and it was 4.2 of the 7.2 GB. The first snapshot was 1.9 GB.
- **`make backup`** runs a snapshot now; `make backup ARGS=--verify` decrypts the
  newest and lists what it holds, the key carried on stdin end to end.

## Consequences

- A quarter of history sits on the Mac's disk, beside the data: a lost disk
  loses both. An offsite copy is the open half of this record.
- Restoring needs the private key, so losing `BACKUP_AGE_IDENTITY` loses every
  snapshot; it is a key to keep, not to rotate.
- The last archive the openssl script made was deleted on 2026-10-25, so
  `BACKUP_ENCRYPTION_KEY` decrypts nothing any more.
