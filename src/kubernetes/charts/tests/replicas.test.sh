#!/bin/bash
# invariant: replacing a declared replica count with two used to fail only a full snapshot.
set -euo pipefail
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp -R "$(dirname "$0")/../manifest" "$work/"
template="$work/manifest/templates/workloads.yaml"
# shellcheck disable=SC2016
sed 's/replicas: {{ $w.replicas }}/replicas: 2/' "$template" > "$template.new"
mv "$template.new" "$template"
if helm unittest --strict -f tests/runtime_test.yaml "$work/manifest" > "$work/result" 2>&1; then
    echo "The replica mutation survived" >&2
    exit 1
fi
grep -Fq 'honors the selected workload replica count' "$work/result"
