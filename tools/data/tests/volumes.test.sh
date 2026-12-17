#!/bin/bash
# invariant: real chart, isolated Mac share, only the VM transport and policy are fixtures.
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$(dirname "$0")/../../../src/kubernetes"
mkdir -p "$tmp"/{tools/data,src/kubernetes/policy,.local/share/studio-infrastructure/volumes}
ln -s "$PWD/charts" "$tmp/src/kubernetes/charts"
cp ../../tools/data/volumes.py "$tmp/tools/data/"
cp policy/cluster.yaml "$tmp/src/kubernetes/policy/"
echo 'applications: {sample: {}}' >"$tmp/src/kubernetes/policy/applications.yaml"
export APP=sample ENVIRONMENT=staging MANIFEST="$tmp/manifest.yaml"
cat >"$MANIFEST" <<'YAML'
apiVersion: studio.jterrazz.com/v2
kind: Application
identity: {name: sample, title: Sample, description: Volume owner}
runtime:
  sample: {port: 3000, mounts: {db: /data}}
storage:
  db: {path: ., size: 1Gi}
environments:
  prod: {deploy: release}
  staging:
    deploy: push
    storage:
      files: {path: uploads/raw, size: 1Gi}
YAML
cat >"$tmp/orb" <<'SHIM'
#!/bin/bash
set -eu
shift 4
case "$1" in
    readlink) echo "/mnt/mac$HOME/.local/share/studio-infrastructure/volumes" ;;
    kubectl)
        test "$2" = get
        case "$3" in
            namespaces) echo "{\"items\":[${NS:-}]}" ;;
            pv) echo "{\"items\":[${PV:-}]}" ;;
            *) exit 1 ;;
        esac ;;
    *) exit 1 ;;
esac
SHIM
chmod +x "$tmp/orb"
export HOME="$tmp" PATH="$tmp:$PATH"
init() { python3 "$tmp/tools/data/volumes.py"; }
reject() {
    # invariant: this fixture asserts a refusal via the exit status.
    # shellcheck disable=SC2310
    if init >"$tmp/error" 2>&1; then
        echo "Unexpected success: $1"; exit 1
    fi
    grep -Fq "$1" "$tmp/error" || {
        cat "$tmp/error"; exit 1
    }
}
root="$HOME/.local/share/studio-infrastructure/volumes/applications/sample"
APP=other reject 'Unknown application'
ENVIRONMENT=other reject 'Unknown environment'
NS='{"metadata":{"name":"sample-staging"}}' reject 'No such file'
PV='{"spec":{"hostPath":{"path":"/srv/studio/volumes/applications/sample/staging/db"}}}' reject 'No such file'
test ! -e "$root"
init
test -d "$root/staging/uploads/raw"
test ! -e "$root/prod"
echo retained >"$root/staging/db/file"
chmod 750 "$root/staging/db"
init
observed=$(cat "$root/staging/db/file")
test "${observed}" = retained
python3 -c 'import os,sys; assert [os.stat(p).st_mode & 0o777 for p in sys.argv[1:]] == [0o750,0o700]' "$root/staging/"{db,uploads/raw}
rmdir "$root/staging/uploads/raw"
reject 'No such file'
test ! -e "$root/staging/uploads/raw"
mkdir "$tmp/db"
ln -s "$tmp" "$root/prod"
ENVIRONMENT=prod reject 'Stop and inspect'
test -d "$tmp/db"
rm "$root/prod"
ENVIRONMENT=prod init
test -d "$root/prod/db"
test ! -e "$root/prod/uploads"
yq -i '.storage.db.path = "../escape"' "$MANIFEST"
reject 'Stop and inspect'
yq -i '.storage.db.path = "UPLOADS"' "$MANIFEST"
reject 'Overlapping volumes'
yq -i '.identity.name = "another"' "$MANIFEST"
reject 'Record does not match'
echo "First install, overlays, isolation and missing data checked"
