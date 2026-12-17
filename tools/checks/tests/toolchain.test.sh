#!/bin/bash
# invariant: a stale consumer fails even if the previous tool version is still installable.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/tools/checks"
cp tools/checks/toolchain.sh "$work/tools/checks/"
cp versions.yaml "$work/"
cd "$work"
tools/checks/toolchain.sh generate
tools/checks/toolchain.sh --check

for file in src/ansible/generated/requirements.{txt,yml}; do
    echo '# drift' >>"$file"
    if tools/checks/toolchain.sh --check >/dev/null; then
        echo "Accepted drift in $file" >&2
        exit 1
    fi
    tools/checks/toolchain.sh generate
done

yq -i '.tools."ansible-core".version = "0.0.0"' versions.yaml
if tools/checks/toolchain.sh --check >/dev/null; then
    echo "Accepted stale requirements after a version change" >&2
    exit 1
fi
tools/checks/toolchain.sh generate
grep -qx 'ansible-core==0.0.0' src/ansible/generated/requirements.txt
tools/checks/toolchain.sh --check
