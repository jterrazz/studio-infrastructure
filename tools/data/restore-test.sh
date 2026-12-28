#!/bin/bash
# outside: the restore drill for the node's nightly exports (roles/node_backup, ADR-031), run on the Mac:
# every export of one night is decrypted and loaded into a throwaway container (PostgreSQL,
# ClickHouse) or opened (SQLite, file archives), and its row counts are compared with the ones the
# export recorded at the source. Restoring for real: docs/guides/back-up-and-restore.md.
#
#   ./tools/data/restore-test.sh                      # the newest night
#   ./tools/data/restore-test.sh --night 20261215T023000Z
#   ./tools/data/restore-test.sh --only postgres,sqlite
set -euo pipefail
# outside: the Mac still ships Bash 3.2.
if ((BASH_VERSINFO[0] >= 5)); then shopt -s inherit_errexit; fi
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/log.sh"
source "$SCRIPT_DIR/../lib/backup-identity.sh"
source "$SCRIPT_DIR/../../ansible/roles/node_backup/files/export-counts.sh"

MACHINE="${ORB_MACHINE:-studio-infrastructure}"
EXPORTS_DIR="${EXPORTS_DIR:-$HOME/.local/share/studio-infrastructure/exports}"
night=""
only="postgres,clickhouse,sqlite,files"
while [ $# -gt 0 ]; do
    case $1 in
        --night)
            night=$2; shift 2
            ;;
        --only)
            only=$2; shift 2
            ;;
        *)
            echo "usage: $0 [--night <stamp>] [--only postgres,clickhouse,sqlite,files]"; exit 2
            ;;
    esac
done
[ -n "$night" ] || night=$(find "$EXPORTS_DIR" -mindepth 2 -maxdepth 2 -name index.tsv 2>/dev/null | sort | tail -1 | xargs -I{} dirname {} | xargs -I{} basename {})
[ -n "$night" ] && [ -f "$EXPORTS_DIR/$night/index.tsv" ] || {
    error "No complete export night in $EXPORTS_DIR"; exit 1
}
source_dir="$EXPORTS_DIR/$night"

command -v docker >/dev/null || {
    error "docker is required"; exit 1
}
command -v sqlite3 >/dev/null || {
    error "sqlite3 is required"; exit 1
}

container="studio-export-drill-$$"
scratch=$(mktemp -d)
# invariant: the decrypted copies live in one private directory and one container, both removed on exit.
trap 'docker rm -fv "$container" > /dev/null 2>&1 || true; rm -rf "$scratch"' EXIT
chmod 700 "$scratch"

IDENTITY=$(identity)
[ -n "$IDENTITY" ] || {
    error "BACKUP_AGE_IDENTITY is empty"; exit 1
}

# outside: the Mac has no age; the node does, and reads the Mac's disk at /mnt/mac.
decrypt() {
    if command -v age >/dev/null; then
        age -d -i <(printf '%s\n' "$IDENTITY") "$1" 2>/dev/null
    else
        printf '%s\n' "$IDENTITY" | orb -m "$MACHINE" -u root bash -c "age -d -i <(cat) '/mnt/mac$1'"
    fi
}

wait_for() {
    local attempt=0
    until "$@" >/dev/null 2>&1; do
        attempt=$((attempt + 1))
        [ "$attempt" -lt 90 ] || {
            error "the throwaway container never answered"; return 1
        }
        sleep 1
    done
}

# invariant: a concurrent write can explain a discrepancy but cannot prove a restore.
compare() {
    local file=$1 actual=$2
    awk -F'\t' -v file="$file" '
        NR == FNR { if ($1 == file) { expected[$2] = $3; tables++ } next }
        NF != 2 || $2 !~ /^[0-9]+$/ || seen[$1]++ || !($1 in expected) { bad++; next }
        ("n" $2) != ("n" expected[$1]) {
            print "      " $1 ": " expected[$1] " at the source, " $2 " restored"; bad++
        }
        END { for (table in expected) if (!(table in seen)) bad++
              printf "      %d counted at the source, %d wrong\n", tables, bad
              exit (bad > 0 || tables == 0) }' "$scratch/counts.tsv" "$actual"
}

drill_postgres() {
    local file=$1 image=$2 database errors
    docker run -d --network none --name "$container" -e POSTGRES_PASSWORD=drill -m 512m "$image" >/dev/null
    # outside: the image's init runs a first server on the socket alone; TCP answers only once the real one is up.
    wait_for docker exec "$container" pg_isready -h 127.0.0.1 -U postgres
    decrypt "$source_dir/$file" | gunzip | docker exec -i "$container" psql -X -q -U postgres -d postgres >/dev/null 2>"$scratch/restore.log"
    errors=$(grep -c 'ERROR:' "$scratch/restore.log" || true)
    [ "$errors" -eq 0 ] || {
        error "$errors errors while loading"; return 1
    }
    : >"$scratch/actual.tsv"
    local databases
    query=$(postgres_databases)
    databases=$(docker exec "$container" psql -X -U postgres -d postgres -Atc "$query")
    for database in $databases; do
        query=$(postgres_counts)
        docker exec "$container" psql -X -U postgres -d "$database" -Atc "$query" >>"$scratch/actual.tsv"
    done
    compare "$file" "$scratch/actual.tsv"
}

drill_clickhouse() {
    local file=$1 image=$2
    # outside: ClickHouse resolves its own hostname. Only loopback exists in this drill.
    docker run -d --network none --hostname localhost --name "$container" -e CLICKHOUSE_SKIP_USER_SETUP=1 -m 1536m "$image" >/dev/null
    wait_for docker exec "$container" clickhouse-client --query "SELECT 1"
    decrypt "$source_dir/$file" >"$scratch/restore.tar"
    docker exec -u 0 "$container" mkdir -p /var/lib/clickhouse/backups
    docker cp -q "$scratch/restore.tar" "$container:/var/lib/clickhouse/backups/restore.tar"
    rm -f "$scratch/restore.tar"
    docker exec -u 0 "$container" chown -R clickhouse:clickhouse /var/lib/clickhouse/backups
    # hazard: a merge of a Replacing or Aggregating table changes its row count; none may run before the count.
    # invariant: STOP MERGES applies to existing tables. Create the empty inner
    # tables of materialized views before freezing them, then load the parts.
    docker exec "$container" clickhouse-client --query "RESTORE ALL FROM File('restore.tar') SETTINGS structure_only=1" >/dev/null
    docker exec "$container" clickhouse-client --query "SYSTEM STOP MERGES"
    docker exec "$container" clickhouse-client --query "RESTORE ALL FROM File('restore.tar')" >/dev/null
    query=$(clickhouse_counts "")
    docker exec "$container" clickhouse-client --query "$query" >"$scratch/actual.tsv"
    compare "$file" "$scratch/actual.tsv"
}

drill_sqlite() {
    local file=$1 verdict
    decrypt "$source_dir/$file" | gunzip >"$scratch/restore.sqlite"
    verdict=$(sqlite3 "$scratch/restore.sqlite" 'PRAGMA integrity_check')
    [ "$verdict" = ok ] || {
        error "integrity_check: $verdict"; return 1
    }
    sqlite_counts "$scratch/restore.sqlite" >"$scratch/actual.tsv"
    rm -f "$scratch/restore.sqlite"
    compare "$file" "$scratch/actual.tsv"
}

drill_files() {
    local file=$1
    entries=$(decrypt "$source_dir/$file" | tar -tzf - | wc -l | tr -d ' ')
    printf '(entries)\t%s\n' "$entries" >"$scratch/actual.tsv"
    compare "$file" "$scratch/actual.tsv"
}

section "Restore drill of $night"
decrypt "$source_dir/counts.tsv.age" >"$scratch/counts.tsv"
[ -s "$scratch/counts.tsv" ] || {
    error "counts.tsv.age did not decrypt: wrong key, or no export that night"; exit 1
}

python3 "$SCRIPT_DIR/weekly.py" --inventory "$source_dir" "$scratch/counts.tsv"
passed=0
failed=0
grep -v '	skipped$' "$source_dir/index.tsv" >"$scratch/entries.list"
while IFS='	' read -r file kind volume _ image _ status <&3; do
    case ",$only," in *",$kind,"*) ;; *) continue ;; esac
    if [ "$status" != ok ]; then
        error "$volume ($kind): the export itself $status that night"
        failed=$((failed + 1))
        continue
    fi
    info "$volume ($kind): $file"
    set +e
    (
        set -e
        "drill_$kind" "$file" "$image"
    )
    result=$?
    set -e
    docker rm -fv "$container" >/dev/null 2>&1 || true
    if [ "$result" -eq 0 ]; then passed=$((passed + 1)); else
        failed=$((failed + 1))
        error "$volume ($kind) does not restore"
    fi
done 3<"$scratch/entries.list"

echo
if [ "$failed" -ne 0 ] || [ "$passed" -eq 0 ]; then
    error "$failed of $((passed + failed)) exports failed the drill"
    exit 1
fi
success "$passed exports of $night restore, with the source's row counts"
