#!/bin/bash
# hazard: temporary (src/kubernetes/cutover.yaml): goes with that file.
# invariant: CI deploys a tree only when its cutover is not under way: cutover.yaml absent, or its
# `cutover.pending` empty. While a unit is pending, the only deployer is the operator's cutover
# step (~/studio-migration/cutover, MIGRATION-NOTES.md, The cutover): a push or a dispatch on
# `main` must never apply the `cluster` release or publish the chart out of its sequence, merged
# before step 00 or not. Deploy's first job runs this; `cutover.pending` is the truth.
#
#   ./src/scripts/cutover-gate.sh [tree root, default this repository]
set -euo pipefail
ROOT="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
FILE="$ROOT/src/kubernetes/cutover.yaml"
[ -f "$FILE" ] || { echo "✓ no cutover.yaml: the cutover is over, CI deploys"; exit 0; }
# outside: awk, not yq: the runner of Deploy's first job installs nothing. The list is block style
# under `  pending:` (cutover-order.test.sh reads the same file with yq), or the flow `[]`.
pending=$(awk '/^  pending:[[:space:]]*\[\][[:space:]]*$/ { exit } /^  pending:/ { on = 1; next } on && /^    - / { sub(/^    - /, ""); sub(/[[:space:]]*(#.*)?$/, ""); print; next } on && /^    #/ { next } on { exit }' "$FILE")
if [ -n "$pending" ]; then
    echo "✗ the cutover is under way: $(printf '%s\n' "$pending" | wc -l | tr -d ' ') unit(s) pending in src/kubernetes/cutover.yaml ($(printf '%s' "$pending" | tr '\n' ' '))."
    echo "  CI deploys nothing until \`cutover.pending\` is empty on this commit: the cutover's own steps deploy (MIGRATION-NOTES.md, The cutover)."
    exit 1
fi
echo "✓ cutover.yaml holds no pending unit: CI deploys"
