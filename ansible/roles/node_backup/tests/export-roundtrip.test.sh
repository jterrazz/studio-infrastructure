#!/bin/bash
# invariant: the nightly export and its restore drill, end to end, against real engines: the images
# the cluster runs stand in for its pods, a kubectl shim turns `exec` into `docker exec`, the export
# (roles/node_backup/files/studio-export.sh) runs as on the node, and export-drill.sh must then pass on
# what it wrote and fail once a recorded count is falsified. Needs docker; touches no cluster.
#
#   ./ansible/roles/node_backup/tests/export-roundtrip.test.sh
#
set -euo pipefail
# outside: the Mac still ships Bash 3.2.
if ((BASH_VERSINFO[0] >= 5)); then shopt -s inherit_errexit; fi
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EXPORT="$SCRIPT_DIR/../files/studio-export.sh"
DRILL="$SCRIPT_DIR/../../../../tools/data/restore-test.sh"
# invariant: select by engine so a workload rename leaves the round trip intact.
manifest="$SCRIPT_DIR/../../../../src/kubernetes/services/analytics/openpanel/manifest.yaml"
engine_image() {
    ENGINE=$1 yq -er '[.runtime[].image | select(test("^" + strenv(ENGINE)))] | select(length == 1) | .[0]' "$manifest"
}
POSTGRES_IMAGE=${POSTGRES_IMAGE:-$(engine_image postgres:)}
CLICKHOUSE_IMAGE=${CLICKHOUSE_IMAGE:-$(engine_image clickhouse/clickhouse-server:)}

for tool in docker jq sqlite3 age age-keygen; do
    command -v "$tool" >/dev/null || {
        echo "✗ $tool is required"; exit 1
    }
done

mkdir -p "${ROUNDTRIP_ROOT:-$HOME/.cache/studio-export-roundtrip}"
root=$(mktemp -d "${ROUNDTRIP_ROOT:-$HOME/.cache/studio-export-roundtrip}/run.XXXXXX")
postgres="roundtrip-postgres-$$"
clickhouse="roundtrip-clickhouse-$$"
cleanup() {
    docker rm -fv "$postgres" "$clickhouse" >/dev/null 2>&1 || true
    rm -rf "$root"
}
trap cleanup EXIT

wait_for() {
    local attempt=0
    until "$@" >/dev/null 2>&1; do
        attempt=$((attempt + 1))
        [ "$attempt" -lt 90 ] || {
            echo "✗ a source container never answered"; return 1
        }
        sleep 1
    done
}

echo "▶ Sources"
data="$root/data"
mkdir -p "$root/bin" "$root/textfile" "$root/work" "$data/postgres" "$data/clickhouse" "$data/app/database" "$data/home/secrets"
mkdir "$data/clickhouse/backups"
docker run -d --name "$postgres" -e POSTGRES_USER=app -e POSTGRES_DB=app -e POSTGRES_PASSWORD=source "$POSTGRES_IMAGE" >/dev/null
docker run -d --name "$clickhouse" -e CLICKHOUSE_SKIP_USER_SETUP=1 "$CLICKHOUSE_IMAGE" >/dev/null
wait_for docker exec "$postgres" pg_isready -h 127.0.0.1 -U app
wait_for docker exec "$clickhouse" clickhouse-client --query "SELECT 1"
docker exec "$postgres" psql -X -q -U app -d app -c "
    CREATE TABLE task (id serial PRIMARY KEY, title text);
    INSERT INTO task (title) SELECT 'task ' || n FROM generate_series(1, 1234) n;
    CREATE SCHEMA audit; CREATE TABLE audit.\"Odd Name\" (id int); INSERT INTO audit.\"Odd Name\" VALUES (1), (2);"
docker exec "$postgres" psql -X -q -U app -d app -c "CREATE DATABASE second;"
docker exec "$postgres" psql -X -q -U app -d second -c "CREATE TABLE note (id int); INSERT INTO note VALUES (1);"
docker exec "$clickhouse" clickhouse-client --multiquery --query "
    CREATE DATABASE openpanel;
    CREATE TABLE openpanel.events (id UInt64, name String, ts DateTime) ENGINE = MergeTree ORDER BY id;
    CREATE TABLE openpanel.profiles (id UInt64, version UInt64) ENGINE = ReplacingMergeTree(version) ORDER BY id;
    CREATE MATERIALIZED VIEW openpanel.dau_mv ENGINE = AggregatingMergeTree ORDER BY day
        AS SELECT toDate(ts) AS day, uniqState(id) AS users FROM openpanel.events GROUP BY day;
    INSERT INTO openpanel.events SELECT number, 'screen_view', now() - number FROM numbers(50000);
    SYSTEM STOP MERGES;
    INSERT INTO openpanel.profiles SELECT number, number FROM numbers(1000);
    INSERT INTO openpanel.profiles SELECT number, number + 1000 FROM numbers(1000);
    INSERT INTO openpanel.profiles SELECT number, number + 2000 FROM numbers(1000);
    INSERT INTO openpanel.profiles SELECT number, number + 3000 FROM numbers(1000);
    INSERT INTO openpanel.profiles SELECT number, number + 4000 FROM numbers(1000);"
sqlite3 "$data/app/database/main.sqlite" "PRAGMA journal_mode=WAL; CREATE TABLE \"Article\" (id);
    WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 500) INSERT INTO \"Article\" SELECT i FROM n;" >/dev/null
echo "beside the database" >"$data/app/database/notes.txt"
echo "the key that encrypts the rest" >"$data/home/secrets/master.key"
echo "  ✓ PostgreSQL, ClickHouse, a SQLite volume and a file volume are up"

volume() { # name namespace path
    jq -n --arg name "$1" --arg namespace "$2" --arg path "$3" \
        '{ metadata: { name: $name, labels: {}, annotations: {} }, spec: { hostPath: { path: $path }, claimRef: { namespace: $namespace, name: $name } } }'
}
workload() { # namespace pod claim image
    jq -n --arg namespace "$1" --arg name "$2" --arg claim "$3" --arg image "$4" \
        '{ metadata: { namespace: $namespace, name: $name }, status: { phase: "Running", containerStatuses: [{ name: "main", ready: true }] },
           spec: { volumes: [{ name: "data", persistentVolumeClaim: { claimName: $claim } }],
                   containers: [{ name: "main", image: $image, volumeMounts: [{ name: "data", mountPath: "/data" }] }] } }'
}
{
    volume app-postgres platform-app "$data/postgres"
    volume openpanel-clickhouse analytics-openpanel "$data/clickhouse"
    volume app-data app-prod "$data/app"
    volume app-home platform-app "$data/home"
} | jq -s '{ items: . }' >"$root/pv.json"
{
    workload platform-app "$postgres" app-postgres "$POSTGRES_IMAGE"
    workload analytics-openpanel "$clickhouse" openpanel-clickhouse "$CLICKHOUSE_IMAGE"
    workload app-prod app-0 app-data registry.internal.example/app:1
    workload platform-app home-0 app-home registry.internal.example/home:1
} | jq -s '{ items: . }' >"$root/pods.json"

# invariant: a pod is the container of the same name.
cat >"$root/bin/kubectl" <<'SHIM'
#!/bin/bash
set -euo pipefail
case "$1 $2" in
    "get pods") cat "$SHIM_ROOT/pods.json"; exit ;;
    "get records")
        jq '{items:[{spec:{volumePaths:[.items[].spec.hostPath.path]}}]}' "$SHIM_ROOT/pv.json"
        exit ;;
    "get pv") cat "$SHIM_ROOT/pv.json"; exit ;;
esac
[ "$1" = exec ] || { echo "kubectl shim: unexpected $*" >&2; exit 64; }
pod=$4
while [ "$1" != -- ]; do shift; done
shift
# outside: copy the completed native archive across the Docker VM boundary.
docker exec "$pod" "$@"
if [[ $1 == clickhouse-client && ${3:-} == BACKUP* ]]; then
    docker cp -q "$pod:/var/lib/clickhouse/backups/." "$SHIM_ROOT/data/clickhouse/backups"
fi
SHIM
chmod +x "$root/bin/kubectl"

# outside: age 1.3 and later default to a post-quantum key the node's age 1.2 cannot read.
age-keygen -pq=false -o "$root/key.txt" 2>/dev/null || age-keygen -o "$root/key.txt" 2>/dev/null
recipient=$(age-keygen -y "$root/key.txt")
cat >"$root/export.conf" <<CONF
EXPORT_RECIPIENT=$recipient
EXPORT_KEEP=7
CONF

echo "▶ Export"
SHIM_ROOT="$root" STUDIO_EXPORT_CONF="$root/export.conf" EXPORT_DATA="$data" EXPORT_WORK="$root/work" \
    EXPORT_TEXTFILE="$root/textfile" EXPORT_KUBECTL="$root/bin/kubectl" bash "$EXPORT"
night=$(find "$root/exports" -mindepth 1 -maxdepth 1 -type d | sort | tail -1)
cut -f1,2,6,7 "$night/index.tsv" | sed 's/^/  /'

echo "▶ Drill"
identity=$(grep '^AGE-SECRET-KEY' "$root/key.txt")
BACKUP_AGE_IDENTITY="$identity" EXPORTS_DIR="$root/exports" bash "$DRILL"

echo "▶ The drill fails on a count that is not the source's"
age -d -i "$root/key.txt" "$night/counts.tsv.age" 2>/dev/null | sed 's/public\.task	1234$/public.task	9999/; s/	Article	500$/	Article	501/; s/	openpanel\.profiles	5000$/	openpanel.profiles	4999/' |
    age -r "$recipient" -o "$night/counts.tsv.age.new" 2>/dev/null
mv "$night/counts.tsv.age.new" "$night/counts.tsv.age"
# invariant: this fixture asserts a refusal via the exit status.
if BACKUP_AGE_IDENTITY="$identity" EXPORTS_DIR="$root/exports" bash "$DRILL" --only postgres >"$root/drill.log" 2>&1; then
    echo "  ✗ a falsified PostgreSQL count passed"; exit 1
fi
grep -q 'app/public.task: 9999 at the source, 1234 restored' "$root/drill.log" && echo "  ✓ PostgreSQL: 9999 recorded against 1234 restored is refused"
# invariant: this fixture asserts a refusal via the exit status.
if BACKUP_AGE_IDENTITY="$identity" EXPORTS_DIR="$root/exports" bash "$DRILL" --only sqlite >"$root/drill.log" 2>&1; then
    echo "  ✗ a falsified SQLite count passed"; exit 1
fi
grep -q 'Article: 501 at the source, 500 restored' "$root/drill.log" && echo "  ✓ SQLite: one row of difference is refused"

# invariant: physical rows in the five parts must survive until comparison.
if BACKUP_AGE_IDENTITY="$identity" EXPORTS_DIR="$root/exports" bash "$DRILL" --only clickhouse >"$root/drill.log" 2>&1; then
    echo "  ✗ a falsified ClickHouse count passed"; exit 1
fi
grep -q 'openpanel.profiles: 4999 at the source, 5000 restored' "$root/drill.log"
echo "  ✓ ClickHouse: one row of difference is refused before merges"

echo
echo "✓ export and drill round trip"
