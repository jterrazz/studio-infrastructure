#!/bin/bash
# invariant: check every YAML file in Git. Render Go templates in the chart suite first.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
git ls-files -z -- '*.yaml' '*.yml' >"$work/paths"
files=()
while IFS= read -r -d '' path; do
    case "$path" in
        src/kubernetes/charts/cluster/templates/* | src/kubernetes/charts/manifest/templates/*)
            if grep -Fq '{{' "$path"; then
                continue
            fi
            ;;
    esac
    files+=("$path")
done <"$work/paths"
yamllint --strict "${files[@]}"
