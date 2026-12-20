# Back up and restore

How the data is saved, how to prove a night restores, and how to bring back
one database, one volume or the whole tree. The rule behind every choice
here is the founder's: an outage is acceptable, a loss of data is not.

> **For:** whoever must restore something, or wants to trust a backup before a risky change.
> **Before:** [Data](../concepts/data.md), [Operate](operate.md).
> **Next:** [Upgrade a datastore](upgrade-a-datastore.md), [Repave the cluster](repave-the-cluster.md).

## When to use this

- A datastore is corrupt, emptied or rolled forward by mistake.
- You are about to migrate, rename or upgrade something stateful and want a
  night you have proved.
- An alert says a backup is stale (`host-export-stale`, `host-export-failed`,
  `host-export-missed`, `host-snapshot-stale`).

## What exists

Two copies, both taken by the node itself (the `backup` role), both encrypted
with [age](https://age-encryption.org) to one public key. The node holds no
secret: The private half, `BACKUP_AGE_IDENTITY`, is in Infisical `/host` and
is needed only to restore
([ADR-024](../decisions/024-the-monthly-snapshot-is-consistent-and-encrypted-to-a-public-key.md)).

```mermaid
flowchart LR
  V[("Mac volumes except registry and OAuth state")]

  V -->|"02:30 every night<br/>nothing stops"| E["Export<br/>eligible volumes"]
  G["Grafana in VM"] --> E
  V -->|"03:30 first Sunday<br/>every workload stops"| S["Snapshot<br/>one tar of the tree"]

  E --> ED["~/.local/share/studio-infrastructure/exports/&lt;stamp&gt;/<br/>seven nights kept"]
  S --> SD["~/.local/share/studio-infrastructure/backups/snapshot-*.tar.gz.age<br/>three kept"]

  ED -->|"make restore-test"| P["Export loaded and compared"]
  SD -->|"make backup MODE=verify"| Q["Snapshot listing"]
  ED -. "TODO: offsite copy" .-> O["Another provider"]
```

| Copy | When | Holds | Stops | Kept |
| --- | --- | --- | --- | --- |
| export | every night at 02:30 | each volume the way its content asks, one folder per night | nothing | seven nights |
| snapshot | the first Sunday of the month at 03:30 | a tar of Mac volumes except registry and OAuth state | every workload, two to four minutes | three |

Both folders sit on the Mac, beside the data, under `~/.local/share/studio-infrastructure/` (mode 0700).
The node reaches them through the same share as the volumes:
`/srv/studio/volumes` is a symlink to `~/.local/share/studio-infrastructure/volumes`, and the scripts
write next to its target. One lock serves both units, so a snapshot never
stops k3s under an export in flight.

### How the export decides

The export reads the cluster each night and holds no list
([ADR-031](../decisions/031-every-volume-is-exported-nightly-without-stopping-anything.md)):

- a volume mounted by a PostgreSQL pod is a `pg_dumpall`;
- by a ClickHouse pod, a `BACKUP`;
- any other eligible volume, a tar plus separate `VACUUM INTO` copies
  for recognised SQLite files (`.sqlite`, `.sqlite3` or `.db` up to three
  levels deep). Check the index for a separate row for every live database.
  A deeper file can end up in the tar without a consistent SQLite copy.

A new volume is therefore exported without anyone registering it. After a
boot or a snapshot the export waits up to ten minutes for the database pods;
one that is still not ready fails its volume's export and is never copied as
raw files, since a file copy of a running database is not a backup.

### What is not backed up, and why

A volume is left out only by a decision written beside it:
`storage.<volume>.backup: none` in its manifest, which the chart writes on
the PersistentVolume as `studio.jterrazz.com/backup: none`. A `staging`
volume is skipped as well. `backup_export_skip_volumes` in
`src/ansible/inventories/group_vars/all/backup.yml` skips a volume by name;
it is empty and should stay so.

| Left out of the nightly export | Why |
| --- | --- |
| VictoriaMetrics, VictoriaLogs, VictoriaTraces | telemetry is disposable: losing history is accepted, and logs carry addresses that should not travel. The monthly snapshot is their only copy |
| The registry (`zot`) | every image is rebuilt from its repository; it is in neither copy |
| Queues and caches (OpenPanel's Redis) | rebuilt by their writers |
| Staging volumes | staging data is reproducible |

Two limits are known and deferred in `TODO.md`. Both copies sit on the same
disk as the data, so a lost disk loses everything: the offsite copy
(Backblaze B2) is not built yet. And Infisical is the only holder of
`BACKUP_AGE_IDENTITY`: losing that account loses the key to every backup
until the secrets are exported with the offsite step.

The encrypted 14 December 2026 copy is in the private `studio-backups`
directory on the agents' Mac. Keep the quarantined raw exports on the
cluster Mac until an independent restore succeeds. Neither location proves
geographic separation. Monthly snapshots include local conversation traces.
On disk loss, recreate the two empty gateway OAuth directories and have
the owner [renew consent](../../src/kubernetes/services/ai/agentgateway/README.md#studio-targets).

### A night on disk

```text
~/.local/share/studio-infrastructure/exports/20261215T023000Z/
├── index.tsv                                     file · kind · volume · namespace · image · bytes · ok|skipped|failed
├── counts.tsv.age                                the row counts read at the source, per export
├── kaneo-postgres.pgdumpall.sql.gz.age            postgres
├── openpanel-clickhouse.clickhouse.tar.age       clickhouse
├── example-api-prod-data.database_main.sqlite.sqlite.gz.age    sqlite, one per database
└── example-api-prod-data.files.tar.gz.age        files: the volume without its live databases
```

Freshness is read by node-exporter's textfile collector from
`/var/lib/node-exporter/textfile/`. `studio_export_last_success_timestamp_seconds`
is written only when every export of a night succeeded;
`studio_snapshot_last_success_timestamp_seconds` after each snapshot. The
`host` unit's rules alert on their age.

## Refusing an ambiguous backup

The export compares volume paths with every Record before opening a dump.
A missing or repeated path, two engines on one volume or a file changing
under tar fails the run. The snapshot requires the Mac mount, a stopped
service and no surviving container runtime. A failure restarts k3s and
discards the partial archive. Only a ready node and API allow publication.

## 1. Take a copy now

| Gesture | Does |
| --- | --- |
| `make backup MODE=export` | an export now, nothing stops |
| `make backup MODE=snapshot` | a snapshot now: every workload stops for two to four minutes |
| `make backup MODE=verify` | decrypts the newest snapshot with `BACKUP_AGE_IDENTITY` and requires a complete tar listing with a nonempty volume inventory |

Treat `--verify` as a listing. The remote shell reports the last command
of a pipeline, so its success alone cannot prove decryption. Check the
archive separately with `pipefail` before depending on it
([Repave](repave-the-cluster.md#2-verify-recovery-before-the-outage)).

The scripts read the private key from the environment, else from Infisical
with `studio-host` credentials in `~/.config/studio-infrastructure/.env`; it travels on stdin and never in an argument,
where `ps` would show it.

## 2. Prove a night restores

`make restore-test` proves a night restores, on the Mac, touching nothing
live. It decrypts each export, loads it into a throwaway docker container of
the image it was exported from (PostgreSQL, ClickHouse) or opens it (SQLite,
file archives), and compares row counts with the ones recorded at the source.

```bash
make restore-test                                  # the newest night
make restore-test ARGS="--night 20261215T023000Z"
make restore-test ARGS="--only postgres,sqlite"    # the ClickHouse container takes 1.5 GB
```

The index must cover the encrypted archives and every counted file.
The ClickHouse drill [restores the schema first](https://clickhouse.com/docs/concepts/features/backup-restore/overview).
It stops background merges on the empty tables before loading their parts.
Replacing and aggregating engines can combine rows as soon as the parts
arrive. Even the inner tables of materialized views must exist when the
drill stops merges. The source server continues to run normally.

Each table must occur once and its row count must match exactly. A live
write between count and dump can cause a discrepancy. Investigate it
and repeat the export before relying on that night.
Run the drill after any change to the export and before trusting a
night for a migration: an alert proves a night was written, only the drill
proves it loads. The Mac LaunchAgent runs on Wednesdays at 08:15 local time.
It requires an export under 24 hours old, reconciles each volume and skip
reason with live PVs and runs the full drill with networking disabled in
the disposable containers. The existing studio-host identity stays on
the Mac. A failure writes zero to the proof metric. Grafana warns on zero,
absence or a proof older than eight days.

The cluster Mac runs `com.jterrazz.studio-restore` from the independent
`weekly/tools/data/weekly.py` copy under the studio-infrastructure data
directory. Keep that tree in place. To reinstall, run these commands
from the root of that persistent copy and verify the loaded job.

```bash
python3 tools/data/weekly.py --install
python3 tools/data/weekly.py
launchctl print "gui/$(id -u)/com.jterrazz.studio-restore"
```

Check the export count and the Restore proof panel on the Node dashboard.
A partial manual drill cannot renew this timestamp.

## 3. Restore one thing from an export

Use an isolated restore target and a verified night. Stop the consumers,
preserve their original data and check the archive names in `index.tsv`.
Run the examples from the night's directory with `IDENTITY_FILE` pointing
at an operator-controlled age identity. Keep it off the node. The examples use the Mac share for file access.
Verify that `kubectl` targets the isolated cluster before loading data. Use Bash with `set -euo pipefail`
and `umask 077`. Start consumers only after verification.

### PostgreSQL

The file is `<volume>.pgdumpall.sql.gz.age`. The dump recreates roles and
databases, so it loads into an empty server: stop the pod, move the volume's
`pgdata/` aside, start the pod (the image runs `initdb`), then load. It
restores into the same or a newer major.

```bash
age -d -i "$IDENTITY_FILE" kaneo-postgres.pgdumpall.sql.gz.age | gunzip \
  | kubectl exec -i -n workspace-kaneo deploy/kaneo-postgres -- \
      sh -c 'psql -X -U "$POSTGRES_USER" -d postgres'
```

Two errors are expected and harmless, `role "<user>" already exists` and
`database "<name>" already exists`: `initdb` created both a moment earlier,
and the dump then sets the role's password and fills the database. Any other
`ERROR:` is a real one.

### ClickHouse

The file is `<volume>.clickhouse.tar.age`. Put the archive back where
ClickHouse reads backups, with read access for its user, and restore into a server that does
not hold the databases. Keep the original volume intact.

```bash
backups=$HOME/.local/share/studio-infrastructure/volumes/services/analytics/openpanel/clickhouse/backups
age -d -i "$IDENTITY_FILE" openpanel-clickhouse.clickhouse.tar.age > "$backups/restore.tar"
test -s "$backups/restore.tar"
kubectl exec -n analytics-openpanel deploy/openpanel-clickhouse -- \
  clickhouse-client --query "RESTORE ALL FROM File('restore.tar')"
rm "$backups/restore.tar"
```

### SQLite

The file is `<volume>.<path>.sqlite.gz.age`, where `database_main.sqlite` is
`database/main.sqlite`. Scale the application to zero, replace the file, and
remove the old database's `-wal` and `-shm`, which belong to the file being
replaced:

```bash
data="$HOME/.local/share/studio-infrastructure/volumes/applications/example-api/prod/data"
dest="$data/database/main.sqlite"
tmp=$(mktemp "$dest.restore.XXXXXX")
age -d -i "$IDENTITY_FILE" example-api-prod-data.database_main.sqlite.sqlite.gz.age | gunzip > "$tmp"
test -s "$tmp"
test "$(sqlite3 -readonly "$tmp" 'PRAGMA integrity_check')" = ok
mv "$tmp" "$dest"
rm -f "$dest-wal" "$dest-shm" "$dest-journal"
```

Grafana's database is `grafana-data.grafana.db.sqlite.gz.age`, restored to
`/var/lib/studio/volumes/services/telemetry/grafana/data/grafana.db` and
owned by `472:472`. That volume lives in the VM, off the Mac share, so a
repave resets it and the export is its only way back.

### Files

The file is `<volume>.files.tar.gz.age`: Paperclip's
home, and what sits beside a SQLite database. It holds the volume's directory
without its live SQLite databases, so restore those from their own export:

```bash
age -d -i "$IDENTITY_FILE" paperclip-home.files.tar.gz.age \
  | tar -xzf - -C "$HOME/.local/share/studio-infrastructure/volumes/services/ai/paperclip/home"
```

Paperclip is two exports of one night, `paperclip-postgres` and
`paperclip-home`: the home holds the key that decrypts what the database
stores, so restore both from the same stamp.

## 4. Restore the whole tree from a snapshot

Extract into an empty staging directory on the Mac. The first path
component in the archive is `volumes/`. Check the listing and the contents
before switching a stopped workload to the restored tree. Restore Grafana
separately from its export. Supply the verified archive path as `SNAPSHOT`.

```bash
set -euo pipefail
umask 077
target=$(mktemp -d "$HOME/.local/share/studio-infrastructure/restore.XXXXXX")
gateway=volumes/services/ai/agentgateway
age -d -i "$IDENTITY_FILE" "$SNAPSHOT" |
  tar --exclude "$gateway/rotation" --exclude "$gateway/access" -xzf - -C "$target"
mkdir -p "$target/$gateway/rotation" "$target/$gateway/access"
```

```text
volumes/
├── services/
│   ├── ai/         cli-proxy-api/data, paperclip/{home,postgres}
│   ├── analytics/  openpanel/{postgres,clickhouse,redis}
│   ├── registry/   zot/data            (not in the snapshot)
│   ├── telemetry/  victoria-{logs,metrics,traces}/data
│   └── workspace/  openknowledge/data, kaneo/postgres
└── applications/<app>/<environment>/<volume>/
```

Start the gateway with empty access and rotation directories. The owner
consents again. An old refresh state can revoke the current grant. Trace
history can include conversation text. Three monthly snapshots can outlive
the trace store's online retention window.

On an empty disk bring up Zot first and verify it answers. Republish the
manifest chart versions locked by the callers against the recorded digests.
Rebuild OpenKnowledge through Images before platform rollout. Only then
replay the application fleet ([Repave the cluster](repave-the-cluster.md)).
A VM repave keeps the Mac disk and cannot prove that sequence.

## Prove it

- A restored database answers its unit's checks: open the unit in os, or
  `make test VANTAGE=auto`.
- Row counts match the night's `counts.tsv.age` (the drill prints them).
- The next night's export succeeds: `studio_export_last_run_failed` is 0 and
  the night's `index.tsv` shows `ok` for eligible exports and `skipped` only for expected exclusions.

## If it goes wrong

| Symptom | Cause | Gesture |
| --- | --- | --- |
| `host-export-stale` or `host-export-failed` fires | one volume failed; the others were still exported | `journalctl -u studio-export` on the node names the volume, and the night's `index.tsv` carries `failed` on its line |
| The drill reports a count difference on SQLite or files | the export is wrong, not drifting | do not trust that night; run `make backup MODE=export` and drill again |
| `age: no identity matched` | the wrong key, or a file not finished (`.partial`) | read the key from `/host` again; a `.partial` file is an interrupted run |
| PostgreSQL load prints other `ERROR:` lines | the server was not empty | move `pgdata/` aside again and reload into a fresh `initdb` |
| The snapshot timer ran but workloads stayed down | the script was killed before its trap | `systemctl start k3s` on the node |
