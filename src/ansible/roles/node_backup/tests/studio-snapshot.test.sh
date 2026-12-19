#!/bin/bash
# invariant: no real service or volume is reachable from this fault injection fixture.
set -euo pipefail
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
export FIXTURE="$root"
mkdir -p "$root"/{volumes/{applications,services},bin,textfile}
# invariant: the generated script resolves FIXTURE at runtime.
# shellcheck disable=SC2016
sed -e 's|^data=.*|data="$FIXTURE/volumes"|' \
    -e 's|/mnt/mac/Users/\*/.local/share/studio-infrastructure/volumes|"$FIXTURE/volumes"|' \
    -e 's|/usr/local/bin/k3s-killall.sh|stop|' \
    -e 's|^textfile=.*|textfile="$FIXTURE/textfile"|' \
    -e 's|{{ backup_snapshot_keep }}|3|' \
    "$(dirname "$0")/../templates/studio-snapshot.sh.j2" >"$root/snapshot"
cat >"$root/bin/stub" <<'STUB'
#!/bin/bash
set -eu
case ${0##*/} in
    systemctl)
        if [[ $1 == show ]]; then echo inactive; else touch "$FIXTURE/restarted"; fi ;;
    pgrep) [[ $FAULT == writers ]] ;;
    stop) [[ $FAULT != stop ]] ;;
    mountpoint) true ;;
    k3s) [[ $FAULT != ready ]] ;;
    age) [[ $FAULT != seal ]] && cat > "$4" ;;
    *) exit 70 ;;
esac
STUB
chmod +x "$root/bin/stub"
for cmd in stop systemctl pgrep k3s mountpoint age; do ln -s stub "$root/bin/$cmd"; done
export PATH="$root/bin:$PATH"
for fault in stop writers seal ready; do
    rm -f "$root/restarted"
    if FAULT=$fault bash "$root/snapshot" >/dev/null 2>&1; then exit 1; fi
    test -e "$root/restarted"
    observed=$(find "$root/backups" "$root/textfile" -type f -print -quit)
    test -z "${observed}"
done
gateway="$root/volumes/services/ai/agentgateway"
mkdir -p "$gateway"/{rotation,access} "$root/volumes/services/telemetry/victoria-traces"
touch "$gateway"/{rotation,access}/state "$root/volumes/services/telemetry/victoria-traces/fixture"
FAULT=none bash "$root/snapshot" >/dev/null
test -s "$root/textfile/studio_snapshot.prom"
test -s "$root"/backups/snapshot-*.age
tar -tzf "$root"/backups/snapshot-*.age >"$root/contents"
grep -q 'victoria-traces/fixture$' "$root/contents"
if grep -Eq 'agentgateway/(rotation|access)' "$root/contents"; then exit 1; fi
mkdir "$root/restore"
tar -xzf "$root"/backups/snapshot-*.age -C "$root/restore"
mkdir -p "$root/restore/volumes/services/ai/agentgateway"/{rotation,access}
restored=$(find "$root/restore/volumes/services/ai/agentgateway" -type f)
test -z "$restored"
echo "Snapshot refused failed stop, live writers, sealing failure and failed recovery"
