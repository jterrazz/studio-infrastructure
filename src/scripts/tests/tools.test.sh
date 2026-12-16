#!/bin/bash
# invariant: a stale consumer fails even if the previous tool version is still installable.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/src/scripts"
cp src/scripts/tools.sh "$work/src/scripts/"
cp versions.yaml "$work/"
cd "$work"
src/scripts/tools.sh generate
src/scripts/tools.sh --check

for file in src/ansible/generated/requirements.{txt,yml}; do
    echo '# drift' >> "$file"
    if src/scripts/tools.sh --check >/dev/null; then
        echo "Accepted drift in $file" >&2
        exit 1
    fi
    src/scripts/tools.sh generate
done

yq -i '.tools."ansible-core".version = "0.0.0"' versions.yaml
if src/scripts/tools.sh --check >/dev/null; then
    echo "Accepted stale requirements after a version change" >&2
    exit 1
fi
src/scripts/tools.sh generate
grep -qx 'ansible-core==0.0.0' src/ansible/generated/requirements.txt
src/scripts/tools.sh --check
