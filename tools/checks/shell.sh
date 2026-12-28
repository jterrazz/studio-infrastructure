#!/bin/bash
# invariant: match tracked shebangs, including entry points without a .sh extension.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
git grep -IlE '^#!.*(ba)?sh$' -- tools src ansible >"$work/paths"
files=()
format=()
while IFS= read -r path; do
    if [[ $path == *.j2 ]]; then
        target="$work/${path##*/}"
        sed -E -e 's/\{\{ backup_snapshot_keep \}\}/4/g' -e 's/\{\{[^}]*\}\}/fixture/g' "$path" >"$target"
        path=$target
    fi
    files+=("$path")
    format+=("$path")
done <"$work/paths"
shfmt -d -i 4 -ci "${format[@]}"
# outside: the installed export configuration comes from this template, outside the checkout.
sed -E 's/\{\{[^}]*\}\}/fixture/g' ansible/roles/node_backup/templates/studio-export.conf.j2 >"$work/studio-export.conf"
shellcheck -a -x -P SCRIPTDIR -P tools/lib -P "$work" --severity=style -o check-set-e-suppressed,check-extra-masked-returns -f gcc "${files[@]}"
