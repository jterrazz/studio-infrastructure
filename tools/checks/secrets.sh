#!/bin/bash
# invariant: scan the working bytes at every Git path, even a tracked file under a cache.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/tree"
git ls-files -z --cached --others --exclude-standard --deduplicate >"$work/paths"
while IFS= read -r -d '' path; do
    if [[ -f $path && ! -L $path ]]; then
        printf '%s\0' "$path"
    fi
done <"$work/paths" >"$work/files"
tar -cf - --null -T "$work/files" | tar -xf - -C "$work/tree"
gitleaks dir --no-banner --redact "$work/tree"
