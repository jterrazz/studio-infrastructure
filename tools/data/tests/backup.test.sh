#!/bin/bash
# invariant: run the very Bash pipeline that OrbStack receives.
set -euo pipefail
export HOME
HOME=$(mktemp -d)
trap 'rm -rf "$HOME"' EXIT
export PATH="$HOME:$PATH"
cat >"$HOME/orb" <<'STUB'
#!/bin/bash
set -eu
shift 4
args=("$@")
last=$(($# - 1))
args[$last]=${args[$last]#/mnt/mac}
exec "${args[@]}"
STUB
chmod +x "$HOME/orb"
out="$HOME/.local/share/studio-infrastructure/backups"
mkdir -p "$out" "$HOME/volumes/test"
touch "$HOME/volumes/test/file"
age-keygen -o "$HOME/key" 2>/dev/null
age-keygen -o "$HOME/other" 2>/dev/null
recipient=$(age-keygen -y "$HOME/key")
archive="$out/snapshot-test.tar.gz.age"
verify() {
    local key
    key=$(grep '^AGE-SECRET' "$HOME/$1")
    BACKUP_AGE_IDENTITY="$key" bash "$(dirname "$0")/../backup.sh" --verify >"$HOME/verdict" 2>&1
}
refuse() {
    set +e
    verify "$1"
    local result=$?
    set -e
    if [[ $result == 0 ]] || grep -q 'snapshot decrypts' "$HOME/verdict"; then exit 1; fi
}
tar -C "$HOME" -czf - volumes | age -r "$recipient" >"$archive"
verify key
grep -q test "$HOME/verdict"
refuse other
dd if="$archive" of="$HOME/short" bs=1 count=100 2>/dev/null
mv "$HOME/short" "$archive"
refuse key
printf 'broken tar' | age -r "$recipient" >"$archive"
refuse key
tar -czf - -T /dev/null | age -r "$recipient" >"$archive"
refuse key
