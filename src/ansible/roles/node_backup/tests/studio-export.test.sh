#!/bin/bash
# invariant: proves the node's nightly export (roles/node_backup/files/studio-export.sh) against a fake
# cluster: a stub kubectl, real jq, sqlite3, tar and age, a throwaway key. No cluster, no docker.
#
#   ./src/ansible/roles/node_backup/tests/studio-export.test.sh
set -euo pipefail
# outside: the Mac still ships Bash 3.2.
if ((BASH_VERSINFO[0] >= 5)); then shopt -s inherit_errexit; fi
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EXPORT="$SCRIPT_DIR/../files/studio-export.sh"

for tool in jq sqlite3 age age-keygen tar gzip; do
    command -v "$tool" >/dev/null || {
        echo "✗ $tool is required"; exit 1
    }
done

root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
root=$(cd "$root" && pwd -P)
checks=0
failures=0

check() {
    checks=$((checks + 1))
    if "${@:2}"; then echo "  ✓ $1"; else
        failures=$((failures + 1))
        echo "  ✗ $1"
    fi
}
equals() { [ "$1" = "$2" ] || {
    echo "      expected: $2"
    echo "      actual:   $1"; return 1
}; }
contains() { grep -qF -- "$2" "$1" || {
    echo "      missing in $1: $2"; return 1
}; }
absent() { ! grep -qF -- "$2" "$1" || {
    echo "      unexpected in $1: $2"; return 1
}; }

# outside: age 1.3 and later default to a post-quantum key the node's age 1.2 cannot read.
age-keygen -pq=false -o "$root/key.txt" 2>/dev/null || age-keygen -o "$root/key.txt" 2>/dev/null
open() { age -d -i "$root/key.txt" "$1" 2>/dev/null; }

data="$root/data"
mkdir -p "$root/bin" "$root/textfile" "$root/work" \
    "$data/pg" "$data/ch" "$data/app-prod/database" "$data/app-prod/locks/a/b/c" "$data/app-staging" \
    "$data/metrics" "$data/declared" "$data/orphan" "$root/grafana" \
    "$data/dead-pg/pgdata" "$data/dead-ch/store" "$data/dead-ch/metadata"
echo 17 >"$data/dead-pg/pgdata/PG_VERSION"
echo "heap" >"$data/dead-pg/pgdata/base"
echo "part" >"$data/dead-ch/store/part"

sqlite3 "$data/app-prod/database/main.sqlite" "PRAGMA journal_mode=WAL; CREATE TABLE \"Article\" (id); CREATE TABLE \"odd name\" (id);
    INSERT INTO \"Article\" VALUES (1), (2), (3); INSERT INTO \"odd name\" VALUES (1);" >/dev/null
echo "not a database" >"$data/app-prod/database/notes.db"
echo "beside the database" >"$data/app-prod/database/repair.mjs"
sqlite3 "$data/app-prod/locks/a/b/c/deep.lock.sqlite" "CREATE TABLE l (id);"
sqlite3 "$root/grafana/grafana.db" "CREATE TABLE dashboard (id); INSERT INTO dashboard VALUES (1), (2);"
echo "plugin" >"$root/grafana/plugin.txt"
echo "secret" >"$data/orphan/master.key"
echo "staging" >"$data/app-staging/file"
echo "tsdb" >"$data/metrics/file"
echo "declared" >"$data/declared/file"

pv() { # name namespace claim path [environment] [backup annotation]
    jq -n --arg name "$1" --arg namespace "$2" --arg claim "$3" --arg path "$4" --arg environment "${5:-}" --arg backup "${6:-}" '
        { metadata: { name: $name,
              labels: (if $environment == "" then {} else { "studio.jterrazz.com/environment": $environment } end),
              annotations: (if $backup == "" then {} else { "studio.jterrazz.com/backup": $backup } end) },
          spec: { hostPath: { path: $path }, claimRef: { namespace: $namespace, name: $claim } } }'
}
pod() { # namespace name claim image [phase]
    jq -n --arg namespace "$1" --arg name "$2" --arg claim "$3" --arg image "$4" --arg phase "${5:-Running}" '
        { metadata: { namespace: $namespace, name: $name },
          status: { phase: $phase, containerStatuses: [{ name: "sidecar", ready: true }, { name: "main", ready: ($phase == "Running") }] },
          spec: { volumes: [{ name: "data", persistentVolumeClaim: { claimName: $claim } }, { name: "tmp", emptyDir: {} }],
                  containers: [{ name: "sidecar", image: "quay.io/kiwigrid/k8s-sidecar:2.14.1", volumeMounts: [{ name: "tmp", mountPath: "/tmp" }] },
                               { name: "main", image: $image, volumeMounts: [{ name: "data", mountPath: "/data" }] }] } }'
}
{
    pv kaneo-postgres workspace-kaneo kaneo-postgres "$data/pg"
    pv openpanel-clickhouse analytics-openpanel openpanel-clickhouse "$data/ch"
    pv app-prod-data app-prod app-data "$data/app-prod" prod
    pv app-staging-data app-staging app-data "$data/app-staging" staging
    pv grafana-data telemetry-grafana grafana-data "$root/grafana"
    pv victoria-metrics-data telemetry-victoria-metrics victoria-metrics-data "$data/metrics"
    pv declared-data platform-x declared-data "$data/declared" "" none
    pv orphan-data ai-orphan orphan-data "$data/orphan"
} | jq -s '{ items: . }' >"$root/pv.json"
# invariant: two databases whose pods are no pods: one terminating, one failed. Added to the
# cluster for the case that needs them, so the first run stays a run in which everything succeeds.
{
    pv dead-postgres platform-x dead-postgres "$data/dead-pg"
    pv dead-clickhouse platform-x dead-clickhouse "$data/dead-ch"
} | jq -s --slurpfile base "$root/pv.json" '{ items: ($base[0].items + .) }' >"$root/pv-dead.json"
{
    pod workspace-kaneo kaneo-postgres-0 kaneo-postgres postgres:17-alpine
    pod analytics-openpanel openpanel-clickhouse-0 openpanel-clickhouse clickhouse/clickhouse-server:26.3.60.2
    pod app-prod app-0 app-data registry.internal.example/app@sha256:abc
    pod app-staging app-0 app-data registry.internal.example/app@sha256:abc
    pod telemetry-grafana grafana-0 grafana-data docker.io/grafana/grafana:13.2.4-distroless
    pod telemetry-victoria-metrics victoria-metrics-0 victoria-metrics-data victoriametrics/victoria-metrics:v1.153.0
    pod ai-orphan orphan-0 orphan-data ghcr.io/example/orphan:1 Pending
} | jq -s '{ items: . }' >"$root/pods.json"
{
    pod platform-x dead-postgres-0 dead-postgres postgres:17-alpine | jq '.metadata.deletionTimestamp = "2026-12-14T00:00:00Z"'
    pod platform-x dead-clickhouse-0 dead-clickhouse clickhouse/clickhouse-server:26.3.60.2 Failed
} | jq -s --slurpfile base "$root/pods.json" '{ items: ($base[0].items + .) }' >"$root/pods-dead.json"

# invariant: the stub answers exactly the calls the export makes; an unknown call fails the test.
cat >"$root/bin/kubectl" <<'STUB'
#!/bin/bash
set -euo pipefail
case "$1 $2" in
    "get pods")
        # invariant: STUB_LATE names a pod that is scheduled and not ready; STUB_LATE_UNTIL, the call from which it is.
        calls=$(($(cat "$STUB_ROOT/pod-calls" 2> /dev/null || echo 0) + 1))
        echo "$calls" > "$STUB_ROOT/pod-calls"
        if [ -n "${STUB_LATE:-}" ] && [ "$calls" -lt "${STUB_LATE_UNTIL:-999}" ]; then
            jq --arg pod "$STUB_LATE" '(.items[] | select(.metadata.name == $pod) | .status) |= { phase: "Pending" }' "$STUB_ROOT/pods.json"
        else
            cat "$STUB_ROOT/pods${STUB_DEAD:+-dead}.json"
        fi
        exit ;;
    "get records")
        jq '{items:[{spec:{volumePaths:[.items[].spec.hostPath.path]}}]}' "$STUB_ROOT/pv${STUB_DEAD:+-dead}.json"
        exit ;;
    "get pv")
        if [ -n "${STUB_MISSING:-}" ]; then jq 'del(.items[0])' "$STUB_ROOT/pv.json"; exit; fi
        [ -z "${STUB_NO_VOLUMES:-}" ] || { echo '{"items":[]}'; exit; }; cat "$STUB_ROOT/pv${STUB_DEAD:+-dead}.json"; exit ;;
esac
[ "$1" = exec ] || { echo "stub kubectl: unexpected $*" >&2; exit 64; }
pod=$4
while [ "$1" != -- ]; do shift; done
shift
[ "$pod" != "${STUB_LATE:-}" ] || [ "$(cat "$STUB_ROOT/pod-calls")" -ge "${STUB_LATE_UNTIL:-999}" ] \
    || { echo "error: unable to upgrade connection: container not found" >&2; exit 1; }
case "$pod:$*" in
    kaneo-postgres-0:*"select datname"*) printf 'kaneo\npostgres\n' ;;
    kaneo-postgres-0:*"count(*)"*) [ "$5" = kaneo ] && printf 'kaneo/public.task\t42\n' || true ;;
    kaneo-postgres-0:*pg_dumpall*)
        echo "CREATE ROLE kaneo;"
        [ -n "${STUB_CUT_DUMP:-}" ] || printf '%s\n' "--" "-- PostgreSQL database cluster dump complete" "--"
        ;;
    openpanel-clickhouse-0:*"FROM system.databases"*) printf 'default\nopenpanel\n' ;;
    openpanel-clickhouse-0:*"FROM system.tables"*) printf 'openpanel.events\t120046\n' ;;
    openpanel-clickhouse-0:*BACKUP*)
        [ "$3" = "BACKUP DATABASE \`default\`, DATABASE \`openpanel\` TO File('${3##*File(\'}" ] || exit 65
        archive=${3##*File(\'}
        mkdir -p "$STUB_ROOT/data/ch/backups"
        echo "clickhouse backup" > "$STUB_ROOT/data/ch/backups/${archive%\')}"
        ;;
    *) echo "stub kubectl: unexpected exec in $pod: $*" >&2; exit 64 ;;
esac
STUB
chmod +x "$root/bin/kubectl"

recipient=$(age-keygen -y "$root/key.txt")
cat >"$root/export.conf" <<CONF
EXPORT_RECIPIENT=$recipient
EXPORT_KEEP=3
EXPORT_SKIP_VOLUMES="victoria-metrics-data registry-zot"
CONF

run() {
    STUB_ROOT="$root" STUDIO_EXPORT_CONF="$root/export.conf" EXPORT_DATA="$data" EXPORT_WORK="$root/work" \
        EXPORT_TEXTFILE="$root/textfile" EXPORT_KUBECTL="$root/bin/kubectl" bash "$EXPORT" >"$root/stdout" 2>"$root/stderr"
}
newest() { find "$root/exports" -mindepth 1 -maxdepth 1 -type d | sort | tail -1; }

status_of() { awk -F'\t' -v volume="$1" -v kind="$2" '$3 == volume && $2 == kind { print $7 }' "$night/index.tsv"; }

echo "▶ Every volume exported the way its content asks"
for old in 20200101T000000Z 20200102T000000Z 20200103T000000Z 20200104T000000Z 20200105T000000Z 20200105T220000Z; do
    mkdir -p "$root/exports/$old"
    printf 'file\tfiles\tvolume\t-\t-\t1\tok\n' >"$root/exports/$old/index.tsv"
done
printf -- '-\tfiles\tvolume\t-\t-\t0\tfailed\n' >"$root/exports/20200104T000000Z/index.tsv"
mkdir -p "$root/work/20190101T000000Z"
echo "CREATE ROLE leaked;" >"$root/work/20190101T000000Z/leftover.sql"
check "the run succeeds" run
night=$(newest)
open "$night/counts.tsv.age" >"$root/counts.tsv"

observed=$(open "$night/kaneo-postgres.pgdumpall.sql.gz.age" | gunzip | head -1)
check "postgres: pg_dumpall, sealed" equals "${observed}" "CREATE ROLE kaneo;"
check "postgres: row counts recorded per database" contains "$root/counts.tsv" "kaneo-postgres.pgdumpall.sql.gz.age	kaneo/public.task	42"
observed=$(open "$night/openpanel-clickhouse.clickhouse.tar.age")
check "clickhouse: BACKUP picked up from the volume" equals "${observed}" "clickhouse backup"
observed=$(find "$data/ch/backups" -type f | wc -l | tr -d ' ')
check "clickhouse: the archive leaves the volume" equals "${observed}" 0
check "clickhouse: row counts recorded" contains "$root/counts.tsv" "openpanel-clickhouse.clickhouse.tar.age	openpanel.events	120046"

open "$night/app-prod-data.database_main.sqlite.sqlite.gz.age" | gunzip >"$root/restored.sqlite"
observed=$(sqlite3 "$root/restored.sqlite" 'select count(*) from "Article"')
check "sqlite: a consistent copy that opens" equals "${observed}" 3
check "sqlite: row counts recorded, odd names included" contains "$root/counts.tsv" "app-prod-data.database_main.sqlite.sqlite.gz.age	odd name	1"
open "$night/app-prod-data.files.tar.gz.age" | tar -tzf - >"$root/listing"
check "files: what sits beside the database is archived" contains "$root/listing" "./database/repair.mjs"
check "files: a .db that is no database is archived as a file" contains "$root/listing" "./database/notes.db"
check "files: the live database and its WAL are left to the copy" absent "$root/listing" "main.sqlite"
check "files: a database more than three levels down is archived as a file" contains "$root/listing" "./locks/a/b/c/deep.lock.sqlite"
observed=$(wc -l <"$root/listing" | tr -d ' ')
check "files: entries recorded" contains "$root/counts.tsv" "app-prod-data.files.tar.gz.age	(entries)	${observed}"
observed=$(status_of grafana-data sqlite)
check "a volume outside the data tree (Grafana) is exported" equals "${observed}" ok
observed=$(status_of orphan-data files)
check "a volume no running pod mounts is exported as files" equals "${observed}" ok
observed=$(open "$night/orphan-data.files.tar.gz.age" | tar -xzOf - ./master.key)
check "its content is in the archive" equals "${observed}" secret

observed=$(status_of victoria-metrics-data skip:listed)
check "skipped: listed in EXPORT_SKIP_VOLUMES" equals "${observed}" skipped
observed=$(status_of app-staging-data skip:staging)
check "skipped: a staging volume" equals "${observed}" skipped
observed=$(status_of declared-data skip:declared)
check "skipped: declared by the PV annotation" equals "${observed}" skipped
observed=$(find "$night" -name 'app-staging*' -o -name 'victoria*' -o -name 'declared*' | wc -l | tr -d ' ')
check "nothing is written for a skipped volume" equals "${observed}" 0

observed=$(find "$root/work" -name 'leftover.sql' | wc -l | tr -d ' ')
check "plaintext a killed run left behind is removed by the next" equals "${observed}" 0
observed=$(find "$root/work" -type f | wc -l | tr -d ' ')
check "no plaintext outlives the run" equals "${observed}" 0
observed=$(find "$night" -type f ! -perm 600 | wc -l | tr -d ' ')
check "every export is readable by root alone" equals "${observed}" 0
check "metric: the last success" contains "$root/textfile/studio_export.prom" "studio_export_last_success_timestamp_seconds "
check "metric: nothing failed" contains "$root/textfile/studio_export.prom" "studio_export_last_run_failed 0"
check "metric: one series per volume and kind" contains "$root/textfile/studio_export.prom" 'studio_export_volume_last_success_timestamp_seconds{volume="kaneo-postgres",kind="postgres"} '
check "metric: no series for a skipped volume" absent "$root/textfile/studio_export.prom" "victoria-metrics-data"
observed=$(find "$root/exports" -mindepth 1 -maxdepth 1 -type d | sort | xargs -n1 basename | tr '\n' ' ')
check "retention: the EXPORT_KEEP newest good nights stay, and an older failed night goes" equals \
    "${observed}" \
    "20200103T000000Z 20200105T000000Z 20200105T220000Z $(basename "$night") "

echo "▶ A failed export is loud and costs nothing already saved"
success_before=$(grep '^studio_export_last_success_timestamp_seconds ' "$root/textfile/studio_export.prom")
volume_before=$(grep '^studio_export_volume_last_success_timestamp_seconds{volume="kaneo-postgres"' "$root/textfile/studio_export.prom")
# invariant: stamps are to the second, so the failing run is given a later one.
cat >"$root/bin/date" <<'STUB'
#!/bin/bash
if [ "$*" = "-u +%Y%m%dT%H%M%SZ" ]; then echo "${STUB_STAMP:-29990101T000000Z}"; elif [ "$*" = "+%s" ]; then echo 32472144000; else exec /bin/date "$@"; fi
STUB
chmod +x "$root/bin/date"
good=$night
# invariant: this fixture asserts a refusal via the exit status.
# shellcheck disable=SC2310
failing() { ! PATH="$root/bin:$PATH" STUB_CUT_DUMP=1 run; }
check "a dump cut short fails the run" failing
night=$(newest)
check "the failure names the volume" contains "$root/stderr" "FAILED kaneo-postgres (postgres)"
observed=$(status_of kaneo-postgres postgres)
check "the index records it" equals "${observed}" failed
observed=$(find "$night" -name '*.partial' | wc -l | tr -d ' ')
check "no half-written export is left" equals "${observed}" 0
observed=$(status_of openpanel-clickhouse clickhouse)
check "the other volumes are still exported" equals "${observed}" ok
check "metric: the last success keeps its age" contains "$root/textfile/studio_export.prom" "$success_before"
check "metric: the failed volume keeps its age" contains "$root/textfile/studio_export.prom" "$volume_before"
check "metric: the failure is counted" contains "$root/textfile/studio_export.prom" "studio_export_last_run_failed 1"
observed=$(find "$root/exports" -mindepth 1 -maxdepth 1 -type d | sort | xargs -n1 basename | tr '\n' ' ')
check "retention: a failed night removes no good one, and stays to be read" equals \
    "${observed}" \
    "20200103T000000Z 20200105T000000Z 20200105T220000Z $(basename "$good") 29990101T000000Z "
# invariant: this fixture asserts a refusal via the exit status.
# shellcheck disable=SC2310
failing_again() { ! PATH="$root/bin:$PATH" STUB_STAMP=29990101T010000Z STUB_CUT_DUMP=1 run; }
check "a second failed run fails too" failing_again
observed=$(find "$root/exports" -mindepth 1 -maxdepth 1 -type d | sort | xargs -n1 basename | tr '\n' ' ')
check "retention: failed nights do not pile up: the newest alone stays" equals \
    "${observed}" \
    "20200103T000000Z 20200105T000000Z 20200105T220000Z $(basename "$good") 29990101T010000Z "

echo "▶ A database with no engine to read it through is never copied as files"
# invariant: this fixture asserts a refusal via the exit status.
# shellcheck disable=SC2310
dead() { ! PATH="$root/bin:$PATH" STUB_STAMP=29990101T020000Z STUB_DEAD=1 run; }
check "the run fails" dead
night=$(newest)
observed=$(status_of dead-postgres postgres)
check "postgres: a terminating pod's volume is failed, as the database it holds" equals "${observed}" failed
observed=$(status_of dead-clickhouse clickhouse)
check "clickhouse: a failed pod's volume is failed, as the database it holds" equals "${observed}" failed
check "it says why" contains "$root/stderr" "dead-postgres holds a postgres data directory and no running postgres mounts it"
observed=$(find "$night" -name 'dead-*' | wc -l | tr -d ' ')
check "neither directory is archived" equals "${observed}" 0
observed=$(status_of kaneo-postgres postgres)
check "the healthy volumes are still exported" equals "${observed}" ok

echo "▶ An export that cannot be sealed is no export"
# hazard: read before the stub exists, or the stub would find itself.
real_age=$(command -v age)
cat >"$root/bin/age" <<'STUB'
#!/bin/bash
# invariant: fails on the one file the case names, after reading its input as age would.
case "$*" in *"$STUB_UNSEALED"*) cat > /dev/null; exit 1 ;; esac
exec "$STUB_AGE" "$@"
STUB
chmod +x "$root/bin/age"
# invariant: this fixture asserts a refusal via the exit status.
# shellcheck disable=SC2310
unsealed() { ! PATH="$root/bin:$PATH" STUB_AGE="$real_age" STUB_UNSEALED=orphan-data.files STUB_STAMP=29990101T030000Z run; }
check "the run fails" unsealed
night=$(newest)
observed=$(status_of orphan-data files)
check "the volume is recorded failed, though tar succeeded" equals "${observed}" failed
observed=$(find "$night" -name 'orphan-data.*' | wc -l | tr -d ' ')
check "nothing half-written is left under its name" equals "${observed}" 0
rm -f "$root/bin/age"

echo "▶ A database that is not up is waited for, never copied as files"
# invariant: the wait is a stubbed sleep, and the clock stands still, so only EXPORT_SETTLE=0 ends it.
cat >"$root/bin/sleep" <<'STUB'
#!/bin/bash
echo slept >> "$STUB_ROOT/sleeps"
STUB
chmod +x "$root/bin/sleep"
rm -f "$root/pod-calls" "$root/sleeps"
waited() { PATH="$root/bin:$PATH" STUB_STAMP=29990102T000000Z STUB_LATE=kaneo-postgres-0 STUB_LATE_UNTIL=3 run; }
check "the run succeeds once the pod is ready" waited
night=$(newest)
observed=$(wc -l <"$root/sleeps" | tr -d ' ')
check "it waited for it" equals "${observed}" 2
observed=$(status_of kaneo-postgres postgres)
check "and exported it through its engine" equals "${observed}" ok
rm -f "$root/pod-calls"
# invariant: this fixture asserts a refusal via the exit status.
# shellcheck disable=SC2310
never() { ! PATH="$root/bin:$PATH" STUB_STAMP=29990103T000000Z STUB_LATE=kaneo-postgres-0 EXPORT_SETTLE=0 run; }
check "a pod that never comes up fails the run" never
night=$(newest)
check "the wait names it" contains "$root/stderr" "not ready after 0s: workspace-kaneo/kaneo-postgres-0"
observed=$(status_of kaneo-postgres postgres)
check "the volume is failed as a database" equals "${observed}" failed
observed=$(find "$night" -name 'kaneo-postgres.*' | wc -l | tr -d ' ')
check "its directory is not archived in its place" equals "${observed}" 0

echo "▶ An empty cluster is not a success"
rm -f "$root/bin/date" "$root/bin/sleep" "$root/pod-calls"
# invariant: this fixture asserts a refusal via the exit status.
# shellcheck disable=SC2310
missing() { ! STUB_MISSING=1 run; }
check "a PV missing from the observed plan fails the export" missing
check "the mismatch is explicit" contains "$root/stderr" "volume plan differs from Records"
# invariant: this fixture asserts a refusal via the exit status.
# shellcheck disable=SC2310
empty() { ! STUB_NO_VOLUMES=1 run; }
check "no volume found fails the run" empty
check "and says why" contains "$root/stderr" "no persistent volume found"

echo
# hazard: simulate a writer that returned success but omitted an eligible row.
cp "$(dirname "$EXPORT")/export-counts.sh" "$root/"
sed '/record .* sqlite .* ok$/d' "$EXPORT" >"$root/no-db.sh"
# invariant: refuse a missing database even though the tar is still present.
# shellcheck disable=SC2310
missing_db() { ! EXPORT="$root/no-db.sh" STUB_STAMP=29990103T010000Z run; }
check "a missing SQLite row fails the run" missing_db
check "the missing database is explicit" contains "$root/stderr" "export index differs"
sed '/record .* postgres .* ok$/d' "$EXPORT" >"$root/missing-row.sh"
EXPORT="$root/missing-row.sh"
# invariant: this fixture asserts a refusal via the exit status.
# shellcheck disable=SC2310
incomplete() { ! PATH="$root/bin:$PATH" STUB_STAMP=29990104T000000Z run; }
check "a missing success row fails the run" incomplete
check "the index mismatch is explicit" contains "$root/stderr" "export index differs"
check "a partial index cannot advance global success" contains "$root/textfile/studio_export.prom" "studio_export_last_run_failed 1"

if [ "$failures" -ne 0 ]; then
    echo "✗ $failures of $checks checks failed"
    exit 1
fi
echo "✓ $checks checks passed"
