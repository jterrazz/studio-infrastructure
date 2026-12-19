#!/bin/bash
# invariant: installed by roles/node_backup as /usr/local/bin/studio-export: a nightly export of every persistent volume, taken without stopping anything: a
# database through its own engine, anything else as files; encrypted to the snapshot's public
# key, so the node holds no secret (ADR-031).
set -euo pipefail
# outside: the Mac still ships Bash 3.2.
if ((BASH_VERSINFO[0] >= 5)); then shopt -s inherit_errexit; fi
umask 077

# shellcheck disable=SC1091
source "$(dirname "${BASH_SOURCE[0]}")/export-counts.sh"

# shellcheck disable=SC1090
. "${STUDIO_EXPORT_CONF:-/etc/studio-export.conf}"
: "${EXPORT_RECIPIENT:?}" "${EXPORT_KEEP:?}"
: "${EXPORT_SKIP_VOLUMES:=}"
: "${EXPORT_DATA:=/srv/studio/volumes}"
: "${EXPORT_WORK:=/var/lib/studio/export}"
: "${EXPORT_TEXTFILE:=/var/lib/node-exporter/textfile}"
: "${EXPORT_KUBECTL:=k3s kubectl}"
# value: ten minutes for the databases to come up after a boot or the snapshot, which both start k3s.
: "${EXPORT_SETTLE:=600}"

stamp=$(date -u +%Y%m%dT%H%M%SZ)
resolved=$(readlink -f "$EXPORT_DATA")
out="${resolved%/*}/exports"
night="$out/$stamp"
work="$EXPORT_WORK/$stamp"
# invariant: plaintext exists only in the work directory, on the node's own disk, and never outlives the run.
# hazard: a trap does not run on SIGKILL or a power cut, so a run starts by removing what an
# earlier one left: the lock both units share makes this run the only one there is.
trap 'rm -rf "$work"' EXIT
trap 'exit 143' TERM INT HUP
mkdir -p "$night" "$EXPORT_WORK"
find "$EXPORT_WORK" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
mkdir -p "$work"
chmod 700 "$out" "$night" "$EXPORT_WORK" "$work"

kube() {
    # shellcheck disable=SC2086
    $EXPORT_KUBECTL "$@"
}

seal() {
    age -r "$EXPORT_RECIPIENT" -o "$night/$1.partial"
    mv "$night/$1.partial" "$night/$1"
    chmod 600 "$night/$1"
}

record() { printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$@" >>"$work/index.tsv"; }

size() { wc -c <"$night/$1" | tr -d ' '; }

# invariant: the engine is read off the image, and a pod counts from the moment it is scheduled.
PODS='
    def engine: sub("@.*$"; "") | sub(":[^/:]*$"; "") | split("/") | last;
    def database: . == "postgres" or . == "clickhouse-server";
    def live: select(.metadata.deletionTimestamp == null and (.status.phase == "Running" or .status.phase == "Pending"));
    def ready: .status.phase == "Running" and ((.status.containerStatuses // []) | length > 0 and all(.ready));'

# hazard: k3s answers before its pods do, after a boot and after the snapshot it shares a lock
# with: a database read then would be files copied under an engine in recovery. The run waits for
# every database pod, and plan() never demotes one to files: past the wait, its export fails.
settle() {
    local deadline=$(($(date +%s) + EXPORT_SETTLE)) late
    while :; do
        # invariant: a failed pod listing is retried up to the deadline.
        # shellcheck disable=SC2310
        if late=$(kube get pods -A -o json 2>/dev/null | jq -r "$PODS"'
            [ .items[] | live
              | select(any(.spec.volumes[]?; .persistentVolumeClaim))
              | select(any(.spec.containers[]; .image | engine | database))
              | select(ready | not) | "\(.metadata.namespace)/\(.metadata.name)" ] | join(" ")'); then
            [ -n "$late" ] || return 0
        else
            late="the API server"
        fi
        now=$(date +%s)
        if [ "$now" -ge "$deadline" ]; then
            echo "not ready after ${EXPORT_SETTLE}s: $late" >&2
            return 0
        fi
        sleep 10
    done
}

# hazard: a database's directory copied while its engine writes, or after it died mid-write, is
# an archive that restores to a database in recovery, or to none, and it would be recorded `ok`.
# plan() reads the engine off the pod that mounts the volume, and a pod that is terminating,
# failed or unknown is no pod: what the volume holds decides then. Prints the engine whose data
# directory this is (PG_VERSION; ClickHouse's store/ beside metadata/), or nothing.
engine_of() {
    local path=$1 store
    marker=$(find "$path" -maxdepth 3 -type f -name PG_VERSION -print -quit) || return 1
    if [ -n "$marker" ]; then
        echo postgres
        return
    fi
    find "$path" -maxdepth 2 -type d -name store >"$work/stores" || return 1
    while IFS= read -r store; do
        [ -d "$(dirname "$store")/metadata" ] && {
            echo clickhouse; return
        }
    done <"$work/stores"
    return 0
}

# invariant: one pass decides every volume's fate, so a volume nobody thought about is exported,
# never forgotten: `skip` is declared (the PV's studio.jterrazz.com/backup annotation, a staging
# label, EXPORT_SKIP_VOLUMES), and the engine is read off the image of the pod that mounts it.
plan() {
    kube get pods -A -o json | jq '{items: [.items[] | {
        metadata: (.metadata | {name, namespace, deletionTimestamp}),
        status: {phase: .status.phase, containerStatuses: [.status.containerStatuses[]? | {ready}]},
        spec: {volumes: [.spec.volumes[]? | {name, persistentVolumeClaim}],
               containers: [.spec.containers[] | {name, image, volumeMounts}]}
    }]}' >"$work/pods.json"
    kube get pv -o json | jq -r --slurpfile pods "$work/pods.json" --arg skip "$EXPORT_SKIP_VOLUMES" "$PODS"'
        ($skip | split(" ") | map(select(. != ""))) as $listed
        | [$pods[0].items[] | live] as $scheduled
        | .items[]
        | (.spec.hostPath.path // .spec.local.path) as $path
        | if ($path | type) != "string" or ($path | startswith("/") | not) then error("missing volume path") else . end
        | . as $pv
        | [ $scheduled[]
            | select(.metadata.namespace == $pv.spec.claimRef.namespace)
            | . as $pod
            | (.spec.volumes // [])[]
            | select(.persistentVolumeClaim.claimName == $pv.spec.claimRef.name)
            | .name as $volume
            | $pod.spec.containers[]
            | select(any(.volumeMounts[]?; .name == $volume))
            | { pod: $pod.metadata.name, container: .name, image, engine: (.image | engine), ready: ($pod | ready) }
          ] as $mounts
        | [$mounts[] | select(.engine | database)] as $databases
        | if ($databases | length) > 1 then error("ambiguous database writers") else . end
        | $databases[0] as $database
        | (if $pv.metadata.annotations["studio.jterrazz.com/backup"] == "none" then "skip:declared"
           elif $pv.metadata.labels["studio.jterrazz.com/environment"] == "staging" then "skip:staging"
           elif ($listed | index($pv.metadata.name)) then "skip:listed"
           elif $database.engine == "postgres" then "postgres"
           elif $database then "clickhouse"
           else "files" end) as $kind
        | ($database // $mounts[0] // {}) as $mount
        | [ $pv.metadata.name, $kind, $path, ($pv.spec.claimRef.namespace // "-"),
            ($mount.pod // "-"), ($mount.container // "-"), ($mount.image // "-") ]
        | @tsv'
}

# hazard: pg_dumpall exits 0 on a stream cut short by a dying exec; the trailer line is the proof it finished.
export_postgres() {
    local volume=$1 namespace=$3 pod=$4 container=$5 image=$6 file="$1.pgdumpall.sql.gz.age" databases database
    in_pod() { kube exec -n "$namespace" "$pod" -c "$container" -- "$@"; }
    db_query=$(postgres_databases)
    count_query=$(postgres_counts)
    databases=$(in_pod sh -c 'psql -X -U "${POSTGRES_USER:-postgres}" -d postgres -Atc "$1"' sh "$db_query")
    for database in $databases; do
        in_pod sh -c 'psql -X -U "${POSTGRES_USER:-postgres}" -d "$1" -Atc "$2"' sh "$database" "$count_query" | sed "s|^|$file	|" >>"$work/counts.tsv"
    done
    in_pod sh -c 'exec pg_dumpall -U "${POSTGRES_USER:-postgres}"' >"$work/dump.sql"
    tail -n 5 "$work/dump.sql" | grep 'PostgreSQL database cluster dump complete' >/dev/null
    gzip <"$work/dump.sql" | seal "$file"
    rm -f "$work/dump.sql"
    bytes=$(size "$file")
    record "$file" postgres "$volume" "$namespace" "$image" "$bytes" ok
}

# invariant: BACKUP is ClickHouse's own consistent, online copy, materialized views included; it
# writes under the data directory's `backups/` (the image's allowed_path), where the node picks it up.
# hazard: assumes the volume is mounted at ClickHouse's data path; anything else fails on the missing file.
export_clickhouse() {
    local volume=$1 path=$2 namespace=$3 pod=$4 container=$5 image=$6 file="$1.clickhouse.tar.age"
    local databases database archive="studio-export-$stamp.tar" quoted="" targets=""
    query() { kube exec -n "$namespace" "$pod" -c "$container" -- clickhouse-client --query "$1"; }
    condition=$(clickhouse_databases name)
    databases=$(query "SELECT name FROM system.databases
        WHERE $condition ORDER BY name FORMAT TSV")
    [ -n "$databases" ]
    for database in $databases; do
        [[ $database =~ ^[A-Za-z0-9_]+$ ]]
        quoted="$quoted${quoted:+, }'$database'"
        targets="$targets${targets:+, }DATABASE \`$database\`"
    done
    count_query=$(clickhouse_counts "$quoted")
    query "$count_query" |
        sed "s|^|$file	|" >>"$work/counts.tsv"
    rm -f "$path"/backups/studio-export-*.tar
    query "BACKUP $targets TO File('$archive')" >/dev/null
    [ -s "$path/backups/$archive" ]
    seal "$file" <"$path/backups/$archive"
    rm -f "$path/backups/$archive"
    bytes=$(size "$file")
    record "$file" clickhouse "$volume" "$namespace" "$image" "$bytes" ok
}

# invariant: VACUUM INTO copies inside one read transaction: consistent under WAL, blocking no writer,
# and never restarted by a write as `.backup` from a second process is.
export_sqlite() {
    local volume=$1 path=$2 namespace=$3 image=$4 relative=$5 file=$6
    rm -f "$work/copy.sqlite"
    sqlite3 -readonly "$path/$relative" ".timeout 60000" "VACUUM INTO '$work/copy.sqlite'"
    integrity=$(sqlite3 "$work/copy.sqlite" 'PRAGMA integrity_check')
    [ "$integrity" = ok ]
    sqlite_counts "$work/copy.sqlite" | sed "s|^|$file	|" >>"$work/counts.tsv"
    gzip <"$work/copy.sqlite" | seal "$file"
    rm -f "$work/copy.sqlite"
    bytes=$(size "$file")
    record "$file" sqlite "$volume" "$namespace" "$image" "$bytes" ok
}

# invariant: the whole volume, with each SQLite database at most three levels down replaced by its
# consistent copy; a database deeper than that is archived as the file it is.
# outside: GNU tar exits 1 when a file changed while it was read, so its archive is inconsistent.
export_files() {
    local volume=$1 path=$2 namespace=$3 image=$6 file="$1.files.tar.gz.age" candidate relative stages
    local excludes=(--exclude .DS_Store)
    local database
    find "$path" -maxdepth 3 -type f \( -name '*.sqlite' -o -name '*.sqlite3' -o -name '*.db' \) | sort >"$work/candidates.list"
    while IFS= read -r candidate; do
        magic=$(head -c 15 "$candidate")
        [ "$magic" = "SQLite format 3" ] || continue
        relative=${candidate#"$path"/}
        database="$volume.$(printf '%s' "$relative" | tr -c 'A-Za-z0-9._-' '_').sqlite.gz.age"
        printf '%s\t%s\n' "$volume" "$database" >>"$work/databases.tsv"
        export_sqlite "$volume" "$path" "$namespace" "$image" "$relative" "$database"
        excludes+=(--exclude "./$relative" --exclude "./$relative-wal" --exclude "./$relative-shm" --exclude "./$relative-journal")
    done <"$work/candidates.list"
    # hazard: every stage of the pipe is read: a tar that succeeded into an `age` that failed is no export.
    set +e
    tar -czvf - "${excludes[@]}" -C "$path" . 2>"$work/tar.log" | seal "$file"
    stages=("${PIPESTATUS[@]}")
    set -e
    [ "${stages[0]}" -eq 0 ] || {
        echo "inconsistent archive" >&2; return 1
    }
    [ "${stages[1]}" -eq 0 ] || {
        echo "sealing $file failed" >&2; return 1
    }
    entries=$(grep -vc '^tar: ' "$work/tar.log")
    printf '%s\t(entries)\t%s\n' "$file" "$entries" >>"$work/counts.tsv"
    bytes=$(size "$file")
    record "$file" files "$volume" "$namespace" "$image" "$bytes" ok
}

settle
plan >"$work/plan.tsv"
[ -s "$work/plan.tsv" ] || {
    echo "no persistent volume found: refusing to call an empty export a success" >&2; exit 1
}
# invariant: a partial PV listing or duplicate path must never advance retention.
kube get records -A -o json | jq -e '[.items[].spec.volumePaths[]?] | sort' >"$work/expected.json"
cut -f3 "$work/plan.tsv" | jq -R -s -e --slurpfile expected "$work/expected.json" '
    split("\n") | map(select(length > 0)) | sort
    | length > 0 and . == unique and . == $expected[0]' >/dev/null || {
    echo "volume plan differs from Records" >&2
    exit 1
}
: >"$work/databases.tsv"
: >"$work/index.tsv"
: >"$work/counts.tsv"

failed=0
while IFS='	' read -r volume kind path namespace pod container image <&3; do
    case $kind in
        skip:*)
            record - "$kind" "$volume" "$namespace" "$image" 0 skipped
            continue
            ;;
    esac
    # hazard: errexit is off inside a function called from `if` or `||`, so the status is read after the subshell.
    set +e
    held=""
    # invariant: engine_of propagates both find failures explicitly.
    # shellcheck disable=SC2310
    if [[ $kind == files ]]; then held=$(engine_of "$path") || exit 1; fi
    if [ -n "$held" ]; then
        # invariant: failed as the database it is, under that kind, so its metric keeps its age.
        kind=$held
        echo "$volume holds a $held data directory and no running $held mounts it: not copied as files" >&2
        status=1
    else
        (
            set -e
            "export_$kind" "$volume" "$path" "$namespace" "$pod" "$container" "$image"
        )
        status=$?
    fi
    set -e
    if [ "$status" -ne 0 ]; then
        failed=$((failed + 1))
        rm -f "$night/$volume".*.partial
        record - "$kind" "$volume" "$namespace" "$image" 0 failed
        echo "FAILED $volume ($kind)" >&2
    fi
done 3<"$work/plan.tsv"

# invariant: a successful command without its index row is an incomplete export.
if ! awk -F '\t' '
    FILENAME == ARGV[1] {
        if (seen[$1]++) bad = 1
        kind[$1] = $2
        expected[$1] = ($2 ~ /^skip:/ ? "skipped" : "ok")
        next
    }
    {
        if (FILENAME == ARGV[2]) {
            if (databases[$1, $2]++) bad = 1
            next
        }
        if ($2 == "sqlite") {
            if (!(($3, $1) in databases)) bad = 1
            delete databases[$3, $1]
        }
        if (!($3 in expected) || $7 != expected[$3]) bad = 1
        if ($7 == "ok" && files[$1]++) bad = 1
        if (!($2 == "sqlite" && kind[$3] == "files") && ($2 != kind[$3] || done[$3]++)) bad = 1
        if ($7 == "ok" && ($6 !~ /^[0-9]+$/ || $6 < 1)) bad = 1
    }
    END {
        for (db in databases) bad = 1
        for (volume in expected) if (!(volume in done)) bad = 1
        exit bad
    }
' "$work/plan.tsv" "$work/databases.tsv" "$work/index.tsv" && [ "$failed" -eq 0 ]; then
    echo "export index differs from the volume plan" >&2
    failed=1
    record - index reconciliation - - 0 failed
fi

seal counts.tsv.age <"$work/counts.tsv"
# invariant: index.tsv is written last: a night without one was cut short.
cp "$work/index.tsv" "$night/index.tsv"
chmod 600 "$night/index.tsv"

# invariant: node-exporter's textfile collector reads it; the host-export-stale alert fires on
# the age of the last run in which every export succeeded.
now=$(date +%s)
previous="$EXPORT_TEXTFILE/studio_export.prom"
{
    if [ "$failed" -eq 0 ]; then
        echo "studio_export_last_success_timestamp_seconds $now"
    elif [ -f "$previous" ]; then
        grep '^studio_export_last_success_timestamp_seconds ' "$previous" || true
    fi
    echo "studio_export_last_run_timestamp_seconds $now"
    echo "studio_export_last_run_failed $failed"
    awk -F'\t' '{ key = $3 "\t" $2; bytes[key] += $6; if ($7 != "ok" || !(key in status)) status[key] = $7 }
        END { for (key in status) { split(key, part, "\t"); print "-\t" part[2] "\t" part[1] "\t-\t-\t" bytes[key] "\t" status[key] } }' \
        "$work/index.tsv" | sort >"$work/metrics.list"
    while IFS='	' read -r file kind volume _ _ bytes status; do
        [ "$status" = skipped ] && continue
        if [ "$status" = ok ]; then
            echo "studio_export_volume_last_success_timestamp_seconds{volume=\"$volume\",kind=\"$kind\"} $now"
            echo "studio_export_volume_bytes{volume=\"$volume\",kind=\"$kind\"} $bytes"
        elif [ -f "$previous" ]; then
            grep "^studio_export_volume_last_success_timestamp_seconds{volume=\"$volume\"," "$previous" || true
        fi
    done <"$work/metrics.list"
} >"$EXPORT_TEXTFILE/studio_export.prom.tmp"
chmod 644 "$EXPORT_TEXTFILE/studio_export.prom.tmp"
mv "$EXPORT_TEXTFILE/studio_export.prom.tmp" "$EXPORT_TEXTFILE/studio_export.prom"

# value: the EXPORT_KEEP newest nights in which every export succeeded stay. A night with a failure
# stays only while it is the newest one, to be read: an export that fails every night would
# otherwise fill the disk it shares with the data, one partial night at a time. Pruning runs
# after a failed run too, and never removes a good night because of one.
# invariant: a second export on one day must never evict a different day.
[[ $EXPORT_KEEP =~ ^[1-9][0-9]*$ ]]
kept=0
last_day=
newest=1
find "$out" -mindepth 1 -maxdepth 1 -type d -name '2*Z' | sort -r >"$work/nights.list"
while IFS= read -r old; do
    stamp_name=${old##*/}
    [[ $stamp_name =~ ^[0-9]{8}T[0-9]{6}Z$ ]] || continue
    if [ -f "$old/index.tsv" ] && ! grep -q '	failed$' "$old/index.tsv"; then
        day=${stamp_name:0:8}
        if [[ $day != "$last_day" ]]; then
            kept=$((kept + 1))
            last_day=$day
        fi
        [ "$kept" -le "$EXPORT_KEEP" ] || rm -rf "$old"
    elif [ "$newest" -ne 1 ]; then
        rm -rf "$old"
    fi
    newest=0
done <"$work/nights.list"

total=$(du -sh "$night" | cut -f1)
if [ "$failed" -ne 0 ]; then
    echo "wrote $night ($total) with $failed export(s) FAILED" >&2
    exit 1
fi
count=$(grep -c '	ok$' "$work/index.tsv")
echo "wrote $night ($total, $count exports)"
