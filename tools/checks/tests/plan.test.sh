#!/bin/bash
set -euo pipefail
plan="$(cd "$(dirname "$0")/.." && pwd)/plan.py"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
git init -q
git config user.email test@example.com
git config user.name test
export EVENT=pull_request
git commit -qm base --allow-empty
export PR_BASE
PR_BASE=$(git rev-parse HEAD)
unit=src/kubernetes/services/area/unit
mkdir -p "$unit"
touch "$unit/README.md"
commit_change() {
    git add -A
    git commit -qm fixture
    python3 "$plan" | grep -Fx "platform=$1"
    PR_BASE=$(git rev-parse HEAD)
}
commit_change false
mkdir -p ansible specs/specs/node/k3s
touch ansible/README.md src/kubernetes/README.md "$(dirname "$unit")/README.md" specs/specs/node/k3s/README.md
commit_change false
mkdir -p ansible/playbooks
touch ansible/playbooks/platform.yml
commit_change true
echo change >>"$unit/README.md"
touch "$unit/manifest.yaml"
commit_change true
mv "$unit/manifest.yaml" other
commit_change true
mv other "$unit/manifest.yaml"
commit_change true
rm "$unit/manifest.yaml"
commit_change true
PR_BASE=0000000000000000000000000000000000000000 python3 "$plan" | grep -Fx platform=true
