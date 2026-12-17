#!/bin/bash
# invariant: match tracked shebangs, including entry points without a .sh extension.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
git grep -IlE '^#!.*(ba)?sh$' -- tools src >"$work/paths"
files=()
format=()
while IFS= read -r path; do
    if [[ $path == *.j2 ]]; then
        target="$work/${path##*/}"
        sed -E -e 's/\{\{ backup_snapshot_keep [+] 1 \}\}/4/g' -e 's/\{\{[^}]*\}\}/fixture/g' "$path" >"$target"
        path=$target
    fi
    files+=("$path")
    # invariant: the published 3.x helper is pinned byte for byte until the next chart release.
    if [[ $path == src/kubernetes/charts/manifest/deployer/context.sh ]]; then
        shfmt -d -i 2 -sr -ci "$path"
    else
        format+=("$path")
    fi
done <"$work/paths"
shfmt -d -i 4 -ci "${format[@]}"
shellcheck -x -P SCRIPTDIR --severity=style -o check-set-e-suppressed,check-extra-masked-returns -f gcc "${files[@]}"
