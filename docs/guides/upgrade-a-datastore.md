# Upgrade a datastore

How to move a PostgreSQL to a new major without losing a row: a dump and a
restore around the deploy that changes the image, with the old data
directory kept as the rollback. The three PostgreSQL servers of the estate
moved from 17 to 18.7 this way on 2026-12-16, and that run is the worked
example below.

> **For:** whoever merges a pull request that moves a datastore's major version.
> **Before:** [Data](../concepts/data.md), [Back up and restore](back-up-and-restore.md).
> **Next:** [Release](release.md).

## When to use this

A pull request (often Renovate's) moves a PostgreSQL image to a new major. A
minor or a patch needs none of this: the image swap is the whole upgrade.

Other engines follow their own rule, in their unit's README: ClickHouse and
Redis upgrade in place within the versions their decision covers
([ADR-019](../decisions/019-openpanel-datastores-run-supported-versions.md)),
and a SQLite file has no server to upgrade.

## Why a dump and restore

- **An image swap alone fails.** A PostgreSQL 18 server refuses a data
  directory written by 17, and the pod crash-loops on live data.
- **`pg_upgrade` was rejected.** It needs the binaries of both majors in one
  image, which the official image does not ship, and a custom image for one
  afternoon is a moving part nobody maintains.
- **The dump is already proved.** It is the format of the nightly export,
  loaded by the restore drill, so the upgrade exercises the same path a real
  restore would take.

The procedure is two halves of `src/scripts/postgres-major.sh` around one
merge. The script reads no secret: it dumps and loads inside the pod, as
`POSTGRES_USER`, over the local socket.

```mermaid
sequenceDiagram
  participant O as Operator
  participant S as postgres-major.sh
  participant K as Cluster
  participant CI as CI (Main)

  O->>S: prepare
  S->>K: check every foreign key (read only)
  S->>K: stop writers, pg_dumpall, count every table
  S->>K: stop PostgreSQL, move PGDATA aside

  O->>K: start only the reviewed database image with writers down

  O->>S: restore
  S->>K: verify writers stopped, restore on the fresh server
  S->>K: load the dump, count again, compare
  S->>K: start writers only if every count is identical
  O->>CI: merge the same image and verify
```

## 1. Check the preconditions

- Last night's export is proved: `make export-drill`
  ([Back up and restore](back-up-and-restore.md#2-prove-a-night-restores)).
- No Main run is in progress: a deploy between the two halves would start
  the writers on an empty database at the wrong moment.
- The pull request changes the image and nothing else. `PGDATA` stays
  explicit in the manifest (`/var/lib/postgresql/data/pgdata`), so the new
  default layout of the 18 image does not apply.

## 2. Prepare

Name the namespace, the PostgreSQL deployment, then every deployment that
writes to it.

```bash
./src/scripts/postgres-major.sh prepare services-workspace plan-postgres plan-api plan-worker plan-web
```

| Unit | PostgreSQL deployment | Writers |
| --- | --- | --- |
| plan | `services-workspace/plan-postgres` | `plan-api plan-worker plan-web` |
| paperclip | `services-ai/paperclip-postgres` | `paperclip` |
| openpanel | `services-analytics/openpanel-postgres` | `openpanel-api openpanel-worker openpanel-dashboard` |

In order, `prepare`:

1. Checks every validated foreign key of every database, read only. A row
   that violates one dumps without error and fails the load's
   `ADD CONSTRAINT`, after the old directory has already moved: so it is
   refused here, before anything stops. The rehearsal of Paperclip hit
   exactly this and gave the script its guard.
2. Stops the writers, runs `pg_dumpall`, and checks the dump's closing line.
3. Records the exact row count of every table.
4. Stops PostgreSQL and moves `PGDATA` aside on the node, as
   `pgdata-pg<old major>-<stamp>`. That directory is the rollback.

The dump and the counts stay on the Mac, mode 0600, under
`~/studio/backups/postgres-major/`.

## 3. Start only the new database

Keep traffic, scheduled jobs and all writers stopped. Have the operator
start only the database Deployment with the exact image digest in the
reviewed change. Check the new server's version and readiness. Verify
there are no writer pods before restoring. This was the sequence for
Paperclip on 2026-12-16.

Do not deploy the full release onto an empty database. It can start
writers, and `restore` drops databases created in the gap. A migration or
real write then risks being discarded.

## 4. Restore

```bash
./src/scripts/postgres-major.sh restore services-workspace plan-postgres plan-api plan-worker plan-web
```

`restore` stops the listed writers again and drops databases named in the
dump before loading it. It compares row counts in the application
databases, excluding `postgres` and templates. A difference or an
unexpected `ERROR` line leaves the writers down. Review `.load.log`
privately for connection failures and incomplete loads too. The script
ignores the loader's exit status and filters expected errors.

The helper brings each listed writer back at one replica. Verify the
expected counts, then have the lead merge the reviewed image change and
follow Main through Verify before reopening traffic.

## Prove it

- The script ends on `every count identical (<n> tables)` and `writers
  started`.
- The unit's checks pass in Studio OS, and `make smoke` is green.
- The next night's export succeeds, and `make export-drill` loads it: the
  drill container now uses the new major's image.

The run of 2026-12-16, one unit at a time:

| Unit | Tables | Result |
| --- | --- | --- |
| plan | 125 | every count identical, PostgreSQL 18.7, API and login answer 200 |
| paperclip | 355 | every count identical |
| openpanel | 36 | every count identical |

Each unit was down for the minutes between its `prepare` and its `restore`,
an outage the founder accepts for a change that cannot lose data.

## 5. Clean up after verification

Keep the moved directory and dump until the checks, restored counts and
rollback decision are recorded. The `.moved` file on the Mac names the old
directory on the node. Confirm a new backup restores before removing it.

## If it goes wrong

Before accepting writes, stop the writers and database, move the new
directory aside, restore the saved directory to its original path and
restore the old image before startup. After writes resume, reconcile those
writes first. A blind rollback would discard them.

| Symptom | Cause | Gesture |
| --- | --- | --- |
| `prepare` reports `violation ... rows` | rows written against a validated foreign key | investigate and repair the source data, then run `prepare` again; nothing was stopped |
| `the dump is truncated` | `pg_dumpall` was cut | run `prepare` again; the server is still up |
| `the load reported errors` | a real `ERROR:` outside the helper’s exclusions | read the `.errors` file beside the dump; roll back if it is not a one-line fix |
| `row counts differ` | a table loaded partially, or a writer ran in between | read the `.counts.diff` file; the writers are still stopped, so nothing diverges further |
| `no prepared dump` on `restore` | `prepare` ran on another machine or was cleaned | the moved directory on the node still holds the data: roll back |
