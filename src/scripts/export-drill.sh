#!/bin/bash
# outside: the restore drill for the node's nightly exports (roles/backup, ADR-031), run on the Mac:
# every export of one night is decrypted and loaded into a throwaway container (PostgreSQL,
# ClickHouse) or opened (SQLite, file archives), and its row counts are compared with the ones the
# export recorded at the source. Restoring for real: docs/guides/operate.md.
#
#   ./src/scripts/export-drill.sh                      # the newest night
#   ./src/scripts/export-drill.sh --night 20261215T023000Z
#   ./src/scripts/export-drill.sh --only postgres,sqlite
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/common.sh"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/identity.sh"

MACHINE="${ORB_MACHINE:-studio-infrastructure}"
EXPORTS_DIR="${EXPORTS_DIR:-$HOME/.studio-infrastructure/exports}"
# value: a live source moves between its count and its dump; past ten rows and 2% it is no longer drift.
DRIFT_ROWS=10
DRIFT_PERCENT=2

night=""
only="postgres,clickhouse,sqlite,files"
while [ $# -gt 0 ]; do
    case $1 in
        --night) night=$2; shift 2 ;;
        --only) only=$2; shift 2 ;;
        *) echo "usage: $0 [--night <stamp>] [--only postgres,clickhouse,sqlite,files]"; exit 2 ;;
    esac
done
[ -n "$night" ] || night=$(find "$EXPORTS_DIR" -mindepth 2 -maxdepth 2 -name index.tsv 2> /dev/null | sort | tail -1 | xargs -I{} dirname {} | xargs -I{} basename {})
[ -n "$night" ] && [ -f "$EXPORTS_DIR/$night/index.tsv" ] || { error "No complete export night in $EXPORTS_DIR"; exit 1; }
source_dir="$EXPORTS_DIR/$night"

command -v docker > /dev/null || { error "docker is required"; exit 1; }
command -v sqlite3 > /dev/null || { error "sqlite3 is required"; exit 1; }

container="studio-export-drill-$$"
scratch=$(mktemp -d)
# invariant: the decrypted copies live in one private directory and one container, both removed on exit.
trap 'docker rm -f "$container" > /dev/null 2>&1 || true; rm -rf "$scratch"' EXIT
chmod 700 "$scratch"

IDENTITY=$(identity)
[ -n "$IDENTITY" ] || { error "BACKUP_AGE_IDENTITY is empty"; exit 1; }

# outside: the Mac has no age; the node does, and reads the Mac's disk at /mnt/mac.
decrypt() {
    if command -v age > /dev/null; then
        age -d -i <(printf '%s\n' "$IDENTITY") "$1" 2> /dev/null
    else
        printf '%s\n' "$IDENTITY" | orb -m "$MACHINE" -u root bash -c "age -d -i <(cat) '/mnt/mac$1'"
    fi
}

wait_for() {
    local attempt=0
    until "$@" > /dev/null 2>&1; do
        attempt=$((attempt + 1))
        [ "$attempt" -lt 90 ] || { error "the throwaway container never answered"; return 1; }
        sleep 1
    done
}

# invariant: prints one verdict line and fails on a missing or extra table, on any difference when
# `exact`, and on a difference past the drift allowance otherwise.
compare() {
    local file=$1 mode=$2 actual=$3
    awk -F'\t' -v file="$file" -v mode="$mode" -v rows="$DRIFT_ROWS" -v percent="$DRIFT_PERCENT" '
        NR == FNR { if ($1 == file) { expected[$2] = $3; tables++ } next }
        { seen[$1] = 1
          if (!($1 in expected)) { print "      extra at restore: " $1; bad++; next }
          delta = $2 - expected[$1]; if (delta < 0) delta = -delta
          allowed = expected[$1] * percent / 100; if (allowed < rows) allowed = rows
          if (delta == 0) same++
          else if (mode == "exact" || delta > allowed) { print "      " $1 ": " expected[$1] " at the source, " $2 " restored"; bad++ }
          else { print "      drift " $1 ": " expected[$1] " at the source, " $2 " restored"; drift++ } }
        END { for (table in expected) if (!(table in seen)) { print "      missing at restore: " table; bad++ }
              printf "      %d counted at the source, %d identical, %d drifted, %d wrong\n", tables, same, drift, bad
              exit (bad > 0) }' "$scratch/counts.tsv" "$actual"
}

drill_postgres() {
    local file=$1 image=$2 database errors
    docker run -d --name "$container" -e POSTGRES_PASSWORD=drill -m 512m "$image" > /dev/null
    # outside: the image's init runs a first server on the socket alone; TCP answers only once the real one is up.
    wait_for docker exec "$container" pg_isready -h 127.0.0.1 -U postgres
    decrypt "$source_dir/$file" | gunzip | docker exec -i "$container" psql -X -q -U postgres -d postgres > /dev/null 2> "$scratch/restore.log"
    errors=$(grep -c 'ERROR:' "$scratch/restore.log" || true)
    [ "$errors" -eq 0 ] || { sort "$scratch/restore.log" | uniq -c | head -5; error "$errors errors while loading"; return 1; }
    : > "$scratch/actual.tsv"
    # invariant: the same count as roles/backup/files/studio-export.sh takes at the source.
    for database in $(docker exec "$container" psql -X -U postgres -d postgres -Atc \
        "select datname from pg_database where datallowconn and not datistemplate order by 1"); do
        docker exec "$container" psql -X -U postgres -d "$database" -Atc "
            select format(E'%s/%s.%s\t%s', current_database(), table_schema, table_name,
                (xpath('/row/c/text()', query_to_xml(format('select count(*) as c from %I.%I',
                    table_schema, table_name), false, true, '')))[1]::text)
            from information_schema.tables
            where table_type = 'BASE TABLE' and table_schema not in ('pg_catalog', 'information_schema')
            order by 1" >> "$scratch/actual.tsv"
    done
    compare "$file" drift "$scratch/actual.tsv"
}

drill_clickhouse() {
    local file=$1 image=$2
    docker run -d --name "$container" -e CLICKHOUSE_SKIP_USER_SETUP=1 -m 1536m "$image" > /dev/null
    wait_for docker exec "$container" clickhouse-client --query "SELECT 1"
    decrypt "$source_dir/$file" > "$scratch/restore.tar"
    docker exec -u 0 "$container" mkdir -p /var/lib/clickhouse/backups
    docker cp -q "$scratch/restore.tar" "$container:/var/lib/clickhouse/backups/restore.tar"
    rm -f "$scratch/restore.tar"
    docker exec -u 0 "$container" chown -R clickhouse:clickhouse /var/lib/clickhouse/backups
    # hazard: a merge of a Replacing or Aggregating table changes its row count; none may run before the count.
    docker exec "$container" clickhouse-client --query "SYSTEM STOP MERGES"
    docker exec "$container" clickhouse-client --query "RESTORE ALL FROM File('restore.tar')" > /dev/null
    docker exec "$container" clickhouse-client --query "SELECT concat(database, '.', name), total_rows FROM system.tables
        WHERE database NOT IN ('system', 'INFORMATION_SCHEMA', 'information_schema') AND total_rows IS NOT NULL
        AND name NOT LIKE '.inner%' ORDER BY 1 FORMAT TSV" > "$scratch/actual.tsv"
    compare "$file" drift "$scratch/actual.tsv"
}

drill_sqlite() {
    local file=$1 verdict
    decrypt "$source_dir/$file" | gunzip > "$scratch/restore.sqlite"
    verdict=$(sqlite3 "$scratch/restore.sqlite" 'PRAGMA integrity_check')
    [ "$verdict" = ok ] || { error "integrity_check: $verdict"; return 1; }
    sqlite3 "$scratch/restore.sqlite" "select 'select ' || quote(name) || ', count(*) from \"' || replace(name, '\"', '\"\"') || '\";'
        from sqlite_master where type = 'table' and name not like 'sqlite_%' order by name" \
        | sqlite3 -separator '	' "$scratch/restore.sqlite" > "$scratch/actual.tsv"
    rm -f "$scratch/restore.sqlite"
    compare "$file" exact "$scratch/actual.tsv"
}

drill_files() {
    local file=$1
    printf '(entries)\t%s\n' "$(decrypt "$source_dir/$file" | tar -tzf - | wc -l | tr -d ' ')" > "$scratch/actual.tsv"
    compare "$file" exact "$scratch/actual.tsv"
}

section "Restore drill of $night"
decrypt "$source_dir/counts.tsv.age" > "$scratch/counts.tsv"
[ -s "$scratch/counts.tsv" ] || { error "counts.tsv.age did not decrypt: wrong key, or no export that night"; exit 1; }

passed=0
failed=0
while IFS='	' read -r file kind volume _ image _ status <&3; do
    case ",$only," in *",$kind,"*) ;; *) continue ;; esac
    if [ "$status" != ok ]; then
        error "$volume ($kind): the export itself $status that night"
        failed=$((failed + 1))
        continue
    fi
    info "$volume ($kind): $file"
    set +e
    (set -e; "drill_$kind" "$file" "$image")
    result=$?
    set -e
    docker rm -f "$container" > /dev/null 2>&1 || true
    if [ "$result" -eq 0 ]; then passed=$((passed + 1)); else failed=$((failed + 1)); error "$volume ($kind) does not restore"; fi
done 3< <(grep -v '	skipped$' "$source_dir/index.tsv")

echo
if [ "$failed" -ne 0 ] || [ "$passed" -eq 0 ]; then
    error "$failed of $((passed + failed)) exports failed the drill"
    exit 1
fi
success "$passed exports of $night restore, with the source's row counts"
