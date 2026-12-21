#!/bin/bash
# outside: a PostgreSQL major of one unit's database, as a dump and restore (ADR-019): the image
# swap alone leaves a server that refuses the old data directory. Two halves around the
# start of the new image, by hand and writers down; the unit's PR is merged after the restore:
#
#   ./tools/data/postgres-major.sh prepare <namespace> <postgres deployment> <writer>...
#       stops the writers, dumps every database (pg_dumpall), records each table's exact row
#       count, stops PostgreSQL and moves its data directory aside (the rollback), so the new image
#       starts the new major on an empty directory and initdb runs.
#   ./tools/data/postgres-major.sh restore <namespace> <postgres deployment> <writer>...
#       once the new server is up: stops the writers again (in case something started them on
#       an empty database), drops what they created, loads the dump, compares every count with
#       the recorded one, then starts the writers.
#
# The dump stays on this Mac, 0600, under $OUT_DIR; the moved directory stays on the node beside
# the volume until removed by hand. Rollback: docs/guides/upgrade-a-datastore.md.
# invariant: no secret is read: the dump and the load run inside the pod as POSTGRES_USER, over
# the local socket.
# KUBECTL and NODE_SH aim it elsewhere (the rehearsal: kubectl with its kubeconfig, and
# `docker exec k3d-ci-server-0`).
# shellcheck disable=SC2016 # the \$POSTGRES_USER of these commands is the pod's, expanded there
set -euo pipefail
# outside: the Mac still ships Bash 3.2.
if ((BASH_VERSINFO[0] >= 5)); then shopt -s inherit_errexit; fi
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../lib/log.sh"

MACHINE="${ORB_MACHINE:-studio-infrastructure}"
read -r -a KUBECTL <<<"${KUBECTL:-orb -m $MACHINE -u root k3s kubectl}"
read -r -a NODE_SH <<<"${NODE_SH:-orb -m $MACHINE -u root}"
OUT_DIR="${OUT_DIR:-$HOME/.local/share/studio-infrastructure/backups/postgres-major}"

action="${1:-}"
ns="${2:-}"
pg="${3:-}"
[ -n "$action" ] && [ -n "$ns" ] && [ -n "$pg" ] && [ $# -ge 4 ] ||
    {
        echo "usage: $0 prepare|restore <namespace> <postgres deployment> <writer>..."; exit 2
    }
shift 3
writers=("$@")
k() { "${KUBECTL[@]}" "$@"; }
in_pg() { k exec -i -n "$ns" "deploy/$pg" -- sh -c "$1"; }
stem="$OUT_DIR/$ns-$pg"

counts() { # every table of every database, `db|schema.table|rows`, sorted
    local db
    for db in $(in_pg 'psql -X -U "$POSTGRES_USER" -d postgres -Atc "select datname from pg_database where not datistemplate and datname <> '\''postgres'\''"'); do
        in_pg "psql -X -U \"\$POSTGRES_USER\" -d '$db' -Atc \"select format('select %L || ''|'' || count(*) from %I.%I;', '$db|' || schemaname || '.' || tablename, schemaname, tablename) from pg_tables where schemaname not in ('pg_catalog','information_schema')\" | psql -X -U \"\$POSTGRES_USER\" -d '$db' -At"
    done | sort
}
stop_writers() {
    local w
    for w in "${writers[@]}"; do k scale -n "$ns" "deploy/$w" --replicas=0 >/dev/null; done
    for w in "${writers[@]}"; do k rollout status -n "$ns" "deploy/$w" --timeout=180s >/dev/null; done
    local IFS=,
    wait_stopped "app.kubernetes.io/name in (${writers[*]})"
}
wait_stopped() {
    local remaining
    remaining=$(k get pods -n "$ns" -l "$1" -o name)
    if [[ -n $remaining ]]; then
        k wait -n "$ns" --for=delete pod -l "$1" --timeout=180s
    fi
    remaining=$(k get pods -n "$ns" -l "$1" -o name)
    [[ -z $remaining ]]
}
fk_check() { # every validated foreign key of every database still holds: else the load fails on it
    local db databases out bad=0
    # invariant: the transport returns the status of its only command.
    # shellcheck disable=SC2310
    databases=$(in_pg 'psql -X -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d postgres -Atc "select datname from pg_database where not datistemplate and datname <> current_database()"') ||
        {
            error "cannot list databases"; return 1
        }
    [ -n "$databases" ] || {
        error "no database to check"; return 1
    }
    for db in $databases; do
        # invariant: a failed query rejects this database explicitly.
        # shellcheck disable=SC2310
        out=$(in_pg "psql -X -q -v ON_ERROR_STOP=1 -U \"\$POSTGRES_USER\" -d '$db'" 2>&1 <<'SQL'
begin read only;
do $$
declare r record; cond text; nulls text; n bigint;
begin
  for r in select c.conname, c.conrelid::regclass as child, c.confrelid::regclass as parent, c.conkey, c.confkey
           from pg_constraint c where c.contype = 'f' and c.convalidated loop
    select string_agg(format('p.%I = t.%I', pa.attname, ca.attname), ' and '), string_agg(format('t.%I is null', ca.attname), ' or ')
      into cond, nulls
      from unnest(r.conkey, r.confkey) k(ca_n, pa_n)
      join pg_attribute ca on ca.attrelid = r.child and ca.attnum = k.ca_n
      join pg_attribute pa on pa.attrelid = r.parent and pa.attnum = k.pa_n;
    execute format('select count(*) from %s t where not (%s) and not exists (select 1 from %s p where %s)', r.child, nulls, r.parent, cond) into n;
    if n > 0 then raise notice 'violation % on %: % rows', r.conname, r.child, n; end if;
  end loop;
end $$;
rollback;
SQL
        ) || {
            error "$db: the foreign-key check failed: $out"; return 1
        }
        if grep -q 'violation' <<<"$out"; then
            grep 'violation' <<<"$out" | sed "s/^NOTICE: */  $db: /" >&2
            bad=1
        fi
    done
    return "$bad"
}
major() { in_pg 'postgres --version' | awk '{print $3}' | cut -d. -f1; }
data_dir() { # the node path of the volume PGDATA lives on, and PGDATA's name inside it
    local claim pv
    claim=$(k get deploy -n "$ns" "$pg" -o json | jq -r '.spec.template.spec.volumes[] | select(.persistentVolumeClaim) | .persistentVolumeClaim.claimName' | head -1)
    pv=$(k get pvc -n "$ns" "$claim" -o jsonpath='{.spec.volumeName}')
    k get pv "$pv" -o jsonpath='{.spec.hostPath.path}'
}

case "$action" in
    prepare)
        mkdir -p "$OUT_DIR"
        chmod 700 "$OUT_DIR"
        old=$(major)
        pgdata=$(k get deploy -n "$ns" "$pg" -o json | jq -r '.spec.template.spec.containers[0].env[] | select(.name=="PGDATA") | .value')
        mount=$(k get deploy -n "$ns" "$pg" -o json | jq -r --arg d "$pgdata" '.spec.template.spec.containers[0].volumeMounts[] | select(.mountPath as $m | $d | startswith($m + "/")) | .mountPath')
        host=$(data_dir)
        sub="${pgdata#"$mount"/}"
        [ -n "$host" ] && [ -n "$sub" ] && [ "$sub" != "$pgdata" ] || {
            error "cannot place PGDATA ($pgdata) on the node"; exit 1
        }
        section "$ns/$pg: PostgreSQL $old, data $host/$sub"
        # hazard: a row the server holds against a validated foreign key (rows written with triggers
        # off) dumps fine and fails the load's ADD CONSTRAINT: refused here, before anything stops
        # invariant: fk_check reports failures before the first scale operation.
        # shellcheck disable=SC2310
        fk_check || {
            error "foreign-key verification failed; nothing was stopped"; exit 1
        }
        success "every foreign key holds"
        stop_writers
        success "writers stopped: ${writers[*]}"
        ts=$(date -u +%Y%m%dT%H%M%SZ)
        in_pg 'exec pg_dumpall -U "$POSTGRES_USER" --quote-all-identifiers' >"$stem.sql"
        chmod 600 "$stem.sql"
        tail -5 "$stem.sql" | grep 'PostgreSQL database cluster dump complete' >/dev/null || {
            error "the dump is truncated: $stem.sql"; exit 1
        }
        counts >"$stem.counts"
        chmod 600 "$stem.counts"
        dump_size=$(du -h "$stem.sql" | cut -f1)
        table_count=$(grep -c '^CREATE TABLE' "$stem.sql")
        count=$(wc -l <"$stem.counts")
        success "dump $dump_size, $table_count tables, counts of $count tables recorded"
        k scale -n "$ns" "deploy/$pg" --replicas=0 >/dev/null
        wait_stopped "app.kubernetes.io/name=$pg"
        "${NODE_SH[@]}" mv "$host/$sub" "$host/$sub-pg$old-$ts"
        echo "$host/$sub-pg$old-$ts" >"$stem.moved"
        success "data directory moved aside: $host/$sub-pg$old-$ts (the rollback)"
        echo "Next: start only $pg on the new image, writers down (docs/guides/upgrade-a-datastore.md), then: $0 restore $ns $pg ${writers[*]}"
        ;;
    restore)
        [ -s "$stem.sql" ] && [ -s "$stem.counts" ] || {
            error "no prepared dump for $ns/$pg in $OUT_DIR"; exit 1
        }
        k rollout status -n "$ns" "deploy/$pg" --timeout=300s >/dev/null
        installed=$(major)
        section "$ns/$pg: PostgreSQL $installed, loading $stem.sql"
        stop_writers
        success "writers stopped: ${writers[*]}"
        # hazard: the deploy started the writers on an empty server: what they created goes before the load
        for db in $(grep -E '^CREATE DATABASE ' "$stem.sql" | awk '{print $3}' | tr -d '"'); do
            in_pg "psql -X -q -U \"\$POSTGRES_USER\" -d template1 -c 'DROP DATABASE IF EXISTS \"$db\" WITH (FORCE)'"
        done
        in_pg 'psql -X -q -U "$POSTGRES_USER" -d template1' <"$stem.sql" >"$stem.load.log" 2>&1
        grep 'ERROR' "$stem.load.log" | grep -v -E 'role "[^"]+" already exists|database "[^"]+" already exists|cannot drop the currently open database' >"$stem.errors" || true
        [ ! -s "$stem.errors" ] || {
            error "the load reported errors ($stem.errors); writers left stopped"; exit 1
        }
        counts >"$stem.counts.after"
        diff "$stem.counts" "$stem.counts.after" >"$stem.counts.diff" ||
            {
                error "row counts differ ($stem.counts.diff); writers left stopped"; exit 1
            }
        tables=$(wc -l <"$stem.counts" | tr -d ' ')
        success "every count identical ($tables tables)"
        for w in "${writers[@]}"; do k scale -n "$ns" "deploy/$w" --replicas=1 >/dev/null; done
        for w in "${writers[@]}"; do k rollout status -n "$ns" "deploy/$w" --timeout=300s >/dev/null; done
        success "writers started: ${writers[*]}"
        ;;
    *)
        echo "usage: $0 prepare|restore <namespace> <postgres deployment> <writer>..."; exit 2
        ;;
esac
