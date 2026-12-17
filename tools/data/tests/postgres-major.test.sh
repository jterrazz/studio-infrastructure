#!/bin/bash
# invariant: prepare must stop before scaling a single writer if a foreign key cannot be checked.
set -euo pipefail
script="$(cd "$(dirname "$0")" && pwd)/../postgres-major.sh"
export OUT_DIR
OUT_DIR=$(mktemp -d)
export PG_CONTAINER="fk-check-$$" KUBECTL="$OUT_DIR/kubectl" NODE_SH=false
trap 'docker rm -fv "$PG_CONTAINER" >/dev/null 2>&1 || true; rm -rf "$OUT_DIR"' EXIT
docker run -d --name "$PG_CONTAINER" --network none -e POSTGRES_HOST_AUTH_METHOD=trust postgres:17-alpine >/dev/null
for _ in {1..60}; do
    docker exec "$PG_CONTAINER" sh -c 'test "$(cat /proc/1/comm)" = postgres && pg_isready -U postgres' >/dev/null 2>&1 && break
    sleep 1
done
sql() { docker exec -i "$PG_CONTAINER" psql -X -v ON_ERROR_STOP=1 -U postgres "$@"; }
sql <<'SQL'
create role reader login;
create database sample;
\connect sample
create table parent (id int primary key);
create table child (ref int references parent(id));
SQL

# outside: the pod is a real PostgreSQL server. Only kubectl's transport and volume lookup are fakes.
cat >"$KUBECTL" <<'STUB'
#!/bin/bash
set -eu
case "$1 $2" in
    "get deploy") echo '{"spec":{"template":{"spec":{"containers":[{"env":[{"name":"PGDATA","value":"/data/db"}],"volumeMounts":[{"mountPath":"/data"}]}],"volumes":[{"persistentVolumeClaim":{"claimName":"data"}}]}}}}' ;;
    "get pvc") echo volume ;;
    "get pv") echo /data ;;
    "exec -i") exec docker exec -i -e POSTGRES_USER=reader "$PG_CONTAINER" sh -c "${!#}" ;;
    *) echo "$1" >> "$OUT_DIR/writes"; exit 42 ;;
esac
STUB
chmod +x "$KUBECTL"

prepare() {
    if "$script" prepare example db worker >"$OUT_DIR/output" 2>&1; then
        echo "prepare unexpectedly succeeded"; exit 1
    fi
    grep -Fq "$1" "$OUT_DIR/output" || {
        cat "$OUT_DIR/output"; exit 1
    }
}
prepare 'permission denied for table'
grep -Fq 'the foreign-key check failed' "$OUT_DIR/output"
test ! -e "$OUT_DIR/writes"
sql sample <<'SQL'
grant select on parent, child to reader;
set session_replication_role = replica;
insert into child values (1);
SQL
prepare 'violation child_ref_fkey'
test ! -e "$OUT_DIR/writes"
sql sample -c 'insert into parent values (1)'
prepare 'every foreign key holds'
grep -qx scale "$OUT_DIR/writes"
echo "Foreign key check stopped on SQL error and on an orphan, and reached scale only after repair"
