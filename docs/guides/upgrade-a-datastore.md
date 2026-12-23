# Upgrade a datastore

Move a PostgreSQL to a new major version without losing a row. A script dumps the data, you
start an empty server of the new version, and the script loads it back and compares every
count. The old data stays aside as the way back. The unit is down meanwhile.

This is for a **major** version of PostgreSQL only. A minor version is an ordinary image
change. ClickHouse and Redis upgrade in place, within the limits of
[ADR-019](../decisions/019-openpanel-datastores-run-supported-versions.md).

## Why a dump

- **Changing the image alone fails.** The new server refuses the old files, and restarts
  in a loop on live data.
- **`pg_upgrade` was rejected.** It needs both versions in one image, which nobody
  publishes.
- **The dump is already proven.** It is the format of the nightly export, tested each
  week.

## 1. Check the preconditions

- `make restore-test` passes on last night's export.
- No pipeline is running on `main`, and none will start. A deploy in the middle would
  start the writers on an empty database.
- The pull request changes the image and nothing else.
- The manifest sets `PGDATA` itself, to `/var/lib/postgresql/data/pgdata`. Version 18 changed
  the image's default, and the script reads this value to find the data.

## 2. Prepare

On the cluster's Mac, give the namespace, the PostgreSQL deployment, then every deployment
that writes to it:

```bash
./tools/data/postgres-major.sh prepare workspace-kaneo kaneo-postgres kaneo
```

| Unit | PostgreSQL | Writers |
| --- | --- | --- |
| kaneo | `workspace-kaneo`, `kaneo-postgres` | `kaneo` |
| paperclip | `ai-paperclip`, `paperclip-postgres` | `paperclip` |
| openpanel | `analytics-openpanel`, `openpanel-postgres` | `openpanel-api openpanel-worker openpanel-dashboard` |

It ends with `data directory moved aside`. In order, the script:

1. checks every foreign key, and stops there if a row breaks one. Such a row would dump
   without error and fail to load;
2. stops the writers, dumps, and checks that the dump is complete;
3. counts the rows of every table;
4. stops PostgreSQL and renames its data `pgdata-pg<old major>-<date>`. **That folder is
   the way back.**

The dump and the counts are on the Mac, in
`~/.local/share/studio-infrastructure/backups/postgres-major/`.

## 3. Start only the new database

`prepare` leaves the database at zero replicas. Start it alone, with the exact image of the
pull request. How to reach `kubectl` from the Mac is in
[Operate](operate.md#reach-the-cluster).

```bash
kubectl set image -n workspace-kaneo deploy/kaneo-postgres '*=<image>:<tag>@sha256:<digest>'
kubectl scale -n workspace-kaneo deploy/kaneo-postgres --replicas=1
kubectl rollout status -n workspace-kaneo deploy/kaneo-postgres
```

Check its version, and that no writer is running.

Do not deploy the whole release here. It could start the writers on an empty database,
and `restore` would erase what they wrote.

## 4. Restore

```bash
./tools/data/postgres-major.sh restore workspace-kaneo kaneo-postgres kaneo
```

It loads the dump and compares every count. If one differs, or an unexpected error
appears, the writers stay down. If all are equal, it starts each writer with one replica.

Read `.load.log` too, for a lost connection: the script does not judge the loader's exit
status. Then merge the pull request and follow it to Verify.

## Prove it

- The script ends with `every count identical (<n> tables)` and `writers started`.
- The unit's checks are green, and `make test VANTAGE=auto` passes.
- The next export succeeds, and `make restore-test` loads it in the new version.

On 16 December 2026, Paperclip (355 tables) and OpenPanel (36 tables) moved from 17 to
18.7 with every count identical.

## 5. Clean up

Once a new backup has been restored and nobody needs the way back, remove two things:

- the old data folder, whose name is in the `.moved` file on the Mac;
- the dump, `.sql`, on the Mac. **It is not encrypted.**

## If it goes wrong

**To go back**, before any new write: stop the writers and the database, set the new
folder aside, give the old one its name back, and restore the old image. **After new
writes, do not go back blindly**: they would be lost. Reconcile them first.

| Message | Cause | What to do |
| --- | --- | --- |
| `violation ... rows` | rows break a foreign key | repair them at the source, then `prepare` again. Nothing was stopped |
| `the dump is truncated` | the dump was cut | the database is up, but the writers are stopped. Run `prepare` again, or start them. Never rerun it once the data folder has moved |
| `the load reported errors` | a real error | read the `.errors` file beside the dump. Go back unless the fix is obvious |
| `row counts differ` | a partial load, or a writer was running | read `.counts.diff`. The writers are still down |
| `no prepared dump` | `prepare` ran on another machine, or its files are gone | the old folder still holds the data: go back |

## Next

- [Back up and restore](back-up-and-restore.md): prove that a new backup restores before you clean up.
- [Data](../concepts/data.md): where a volume lives, and why it outlives the machine.
