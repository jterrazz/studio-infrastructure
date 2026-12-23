# Back up and restore

Every night, the production data is copied and encrypted. Every week, one of those nights is loaded
back and counted. Here is how to do both by hand, and how to bring data back.

| You need to | Go to |
| --- | --- |
| understand an alert about a backup | [If it goes wrong](#if-it-goes-wrong) |
| take a copy before a risky change | [step 1](#1-take-a-copy-now), then [step 2](#2-prove-a-night-restores) |
| restore one database or volume | [step 3](#3-restore-one-thing-from-an-export) |
| restore everything | [step 4](#4-restore-the-whole-tree-from-a-snapshot) |

Why there are two kinds of copy, and what is left out, is in [Data](../concepts/data.md).

## What exists

Both copies are on the cluster's Mac, under `~/.local/share/studio-infrastructure/`.

| Copy | When (UTC) | Holds | Stops | Kept |
| --- | --- | --- | --- | --- |
| **Export**, in `exports/<date>/` | every night, 02:30 | each production volume, one file per database | nothing | 7 nights |
| **Snapshot**, in `backups/` | first Sunday, 03:30 | one archive of the volumes on the Mac, without the registry and the MCP gateway's login state | everything, 2 to 4 min | 3 |

**They share one disk with the data.** Losing that disk loses all three. There is no
automatic offsite copy yet.

**Their content is encrypted** with [age](https://age-encryption.org). The machine can write
a copy, not read one. The tools below read the private key from Infisical, so without
Infisical no copy can be opened.

### What a night contains

```text
exports/20261215T023000Z/
├── index.tsv
├── counts.tsv.age
├── <volume>.pgdumpall.sql.gz.age
├── <volume>.clickhouse.tar.age
├── <volume>.<path>.sqlite.gz.age
└── <volume>.files.tar.gz.age
```

| File | Holds |
| --- | --- |
| `index.tsv` | one line per copy: ok, skipped or failed |
| `counts.tsv.age` | the row counts read at the source |
| `.pgdumpall.sql.gz.age` | PostgreSQL, as in `kaneo-postgres.pgdumpall.sql.gz.age` |
| `.clickhouse.tar.age` | ClickHouse |
| `.sqlite.gz.age` | one SQLite database. `<path>` is its place in the volume |
| `.files.tar.gz.age` | the volume's other files |

The export finds the volumes by itself. It chooses the method from what mounts
them, and refuses to guess: a database that is not ready, or a file that changes
while it is read, fails that volume.

`index.tsv` is the one file in plain text. It names the volumes, and holds no row of data.

**One limit.** A SQLite file gets a safe copy if its name ends in `.sqlite`, `.sqlite3` or
`.db`, and if it is **at most two folders below the volume's root**: `a/b/main.sqlite`, not
`a/b/c/main.sqlite`. A deeper one is archived like any other file, perhaps in the middle of a
write. For a new application, check that `index.tsv` has a line for each of its databases.

## 1. Take a copy now

From the cluster's Mac:

| Command | Does |
| --- | --- |
| `make backup MODE=export` | an export. Nothing stops |
| `make backup MODE=snapshot` | a snapshot. Everything stops for 2 to 4 minutes |
| `make backup MODE=verify` | decrypts the newest snapshot and lists it |

An export or a snapshot ends with `wrote`, its folder and its size. `MODE=verify` reads the
archive to the end, so a truncated one fails. It does not prove that what it holds can be
loaded.

`export` and `snapshot` need no private key, so you can still take a copy while Infisical is
down.

## 2. Prove a night restores

```bash
make restore-test                                     # the newest night
make restore-test ARGS="--night 20261215T023000Z"
make restore-test ARGS="--only postgres,sqlite"       # skip ClickHouse, which takes 1.5 GB
```

It loads each database into a throwaway container of the same version, on the Mac, and
compares every row count with the source. It touches nothing live. Run it before any
migration: a silent alert proves that a night was written, and only this proves that it
loads.

A count can differ if someone wrote between the count and the dump. Do not wave it
away: export again, and test again.

**It also runs by itself**, every Wednesday at 08:15, the Mac's own time, on a night less
than 24 hours old. An alert fires if it fails, or if the last proof is older than eight
days. `make restore-test` does not renew that date. Only `weekly.py` does, on its schedule or
when you start it as below.

To reinstall that weekly job, run this from its own copy of the repository, in
`~/.local/share/studio-infrastructure/weekly`:

```bash
python3 tools/data/weekly.py --install
python3 tools/data/weekly.py
launchctl print "gui/$(id -u)/com.jterrazz.studio-restore"
```

## 3. Restore one thing from an export

Run `make restore-test` on that night first, or rehearse on an isolated cluster. Then:

1. **Choose a proven night** and open its folder. Find the file in `index.tsv`.
2. **Point `kubectl` at the right cluster** ([how](operate.md#reach-the-cluster)), and check it.
3. **Stop everything that reads or writes the data.**
4. **Move the current data aside. Never delete it.**
5. **Restore**, as shown below for each kind.
6. **Compare the counts**, then start the readers and writers again.

Volumes are under `~/.local/share/studio-infrastructure/volumes/`, in the same tree as the
units.

### Open a shell that holds the key

On the cluster's Mac, never on the node, start `bash` at the root of this repository. This
reads the key from Infisical into a private file, without showing it:

```bash
set -euo pipefail; umask 077
source tools/lib/backup-identity.sh
export IDENTITY_FILE=$(mktemp); trap 'rm -f "$IDENTITY_FILE"' EXIT
identity > "$IDENTITY_FILE"; test -s "$IDENTITY_FILE"
```

Stay in that shell. Any error closes it and erases the key: open it again. To restore from an
export, move to its night:

```bash
cd ~/.local/share/studio-infrastructure/exports/<night>
```

### Stop the unit

To stop a unit, note its replicas, then scale it to zero. Do not deploy meanwhile, since a
deploy starts it again:

```bash
kubectl get deploy -n workspace-kaneo
kubectl scale -n workspace-kaneo deploy --all --replicas=0
```

### PostgreSQL

The dump creates the roles and databases, so it needs an empty server. With the
unit stopped, move its `pgdata/` aside. Start the database alone
(`kubectl scale -n workspace-kaneo deploy/kaneo-postgres --replicas=1`), which creates an
empty one, then load:

```bash
age -d -i "$IDENTITY_FILE" kaneo-postgres.pgdumpall.sql.gz.age | gunzip \
  | kubectl exec -i -n workspace-kaneo deploy/kaneo-postgres -- \
      sh -c 'psql -X -U "$POSTGRES_USER" -d postgres'
```

Two errors are expected: `role "<user>" already exists` and `database "<name>"
already exists`. Any other `ERROR:` is real. The same dump loads into a newer major
version.

### ClickHouse

Start the empty server first: it must not already hold these databases. Then put the archive
in its `backups` folder. Create that folder if it is missing, readable by ClickHouse's user.

```bash
backups=$HOME/.local/share/studio-infrastructure/volumes/services/analytics/openpanel/clickhouse/backups
age -d -i "$IDENTITY_FILE" openpanel-clickhouse.clickhouse.tar.age > "$backups/restore.tar"
test -s "$backups/restore.tar"

kubectl exec -n analytics-openpanel deploy/openpanel-clickhouse -- \
  clickhouse-client --query "RESTORE ALL FROM File('restore.tar')"
rm "$backups/restore.tar"
```

### SQLite

In the file's name, `database_main.sqlite` stands for `database/main.sqlite`.

**The last lines replace the live file. First copy the old database and its side files
(`-wal`, `-shm`, `-journal`) elsewhere.** An empty file passes SQLite's own check, which is
why its size is tested too:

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

**Grafana** is the exception: its database is in the virtual machine, at
`/var/lib/studio/volumes/services/telemetry/grafana/data/grafana.db`, owned by
`472:472`. Its file is `grafana-data.grafana.db.sqlite.gz.age`.

### Files

This archive holds the volume without its SQLite databases. Restore those from their own
files. The target folder must exist, and be empty.

```bash
age -d -i "$IDENTITY_FILE" paperclip-home.files.tar.gz.age \
  | tar -xzf - -C "$HOME/.local/share/studio-infrastructure/volumes/services/ai/paperclip/home"
```

**Paperclip needs both of its files, from the same night**: `paperclip-home` holds the
key that decrypts `paperclip-postgres`.

## 4. Restore the whole tree from a snapshot

Extract into an empty folder, inspect it, and only then put it in place of the volumes
of a [stopped cluster](repave-the-cluster.md#3-stop-the-workloads). Work in
[the shell that holds the key](#open-a-shell-that-holds-the-key), with an archive you have
read to the end:

```bash
set -euo pipefail; umask 077
SNAPSHOT=~/.local/share/studio-infrastructure/backups/snapshot-<date>.tar.gz.age
target=$(mktemp -d "$HOME/.local/share/studio-infrastructure/restore.XXXXXX")
gateway=volumes/services/ai/agentgateway
age -d -i "$IDENTITY_FILE" "$SNAPSHOT" |
  tar --exclude "$gateway/rotation" --exclude "$gateway/access" -xzf - -C "$target"
mkdir -p "$target/$gateway/rotation" "$target/$gateway/access"
```

The snapshot leaves three things to do:

1. **The MCP gateway starts without its logins.** The maintainer
   [signs in again](../../src/kubernetes/services/ai/agentgateway/README.md#studio-targets).
   An old login state could revoke the current one, so it is never restored.
2. **The registry is empty.** On an empty disk, start `zot` first, publish the chart
   versions the applications pin and check their digests, build OpenKnowledge's image,
   deploy the platform, then
   [redeploy the applications](repave-the-cluster.md#5-rebuild-every-application).
3. **Grafana's database** comes from an export.

Snapshots contain traces, which can hold conversations. Treat them as private.

## Prove it

- The unit's checks are green in Studio OS.
- The row counts match that night's `counts.tsv.age`, once decrypted.
- The next night's export succeeds, and `make restore-test` loads it.

## If it goes wrong

| Symptom | Cause | What to do |
| --- | --- | --- |
| An export alert fires | usually one volume failed and the others were saved | `journalctl -u studio-export` on the node names it. So does `index.tsv` |
| The journal says `volume plan differs from Records` or `no persistent volume found` | the export refused to guess | **nothing was saved that night**. Fix the cause, then export again |
| A SQLite or file count differs | the export is wrong | do not trust that night. Export and test again |
| `age: no identity matched` | the wrong key | [open the shell again](#open-a-shell-that-holds-the-key) |
| A file ends in `.partial` | the run was interrupted | ignore it, and use another night |
| PostgreSQL prints other errors | the server was not empty | move `pgdata/` aside and start again |
| Everything stayed down after a snapshot | the script was killed before it restarted k3s | `systemctl start k3s` on the node |

## Next

- [Data](../concepts/data.md): what may be lost, and why the copies are made this way.
- [Emergency access](emergency-access.md): what to do when Infisical, which holds the key, is out of reach.
