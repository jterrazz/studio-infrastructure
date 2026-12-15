#!/bin/bash
# hazard: temporary (src/kubernetes/cutover.yaml): goes with that file.
# invariant: Deploy refuses a tree whose cutover is under way (src/scripts/cutover-gate.sh): the
# tree as committed, the file as the steps leave it after each unit, after the last, and gone.
#
#   ./src/scripts/tests/cutover-gate.test.sh
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
GATE="$ROOT/src/scripts/cutover-gate.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

checks=0
failures=0
check() {
    checks=$((checks + 1))
    if "${@:2}"; then echo "  ✓ $1"; else failures=$((failures + 1)); echo "  ✗ $1"; fi
}
refuses() { ! "$GATE" "$1" > /dev/null; }
passes() { "$GATE" "$1" > /dev/null; }
tree() { mkdir -p "$work/$1/src/kubernetes"; printf '%s' "$2" > "$work/$1/src/kubernetes/cutover.yaml"; echo "$work/$1"; }
# invariant: the steps delete one `    - <unit>` line at a time (cutover/lib.sh, unpend)
without() { awk -v u="$2" '!($0 ~ "^    - " u "[[:space:]]*$")' "$1/src/kubernetes/cutover.yaml" > "$1/c.tmp" && mv "$1/c.tmp" "$1/src/kubernetes/cutover.yaml"; }

echo "cutover gate"
if [ -f "$ROOT/src/kubernetes/cutover.yaml" ]; then
    full="$work/full"; mkdir -p "$full/src/kubernetes"; cp "$ROOT/src/kubernetes/cutover.yaml" "$full/src/kubernetes/"
    check "the tree as committed (every unit pending) is refused" refuses "$full"
    for u in $(yq -r '.cutover.pending[]' "$full/src/kubernetes/cutover.yaml"); do last=$u; without "$full" "$u"; done
    check "every unit deleted (after the last unit step) is accepted" passes "$full"
    one="$work/one"; mkdir -p "$one/src/kubernetes"; cp "$ROOT/src/kubernetes/cutover.yaml" "$one/src/kubernetes/"
    for u in $(yq -r '.cutover.pending[]' "$one/src/kubernetes/cutover.yaml"); do [ "$u" = "${last:-}" ] || without "$one" "$u"; done
    check "one unit left pending (${last:-none}) is refused" refuses "$one"
fi
check "a commented item is not a pending unit" passes "$(tree comment $'cutover:\n  pending:\n    # invariant: x\n  tunnel: true\n')"
check "the flow form [] is accepted" passes "$(tree flow $'cutover:\n  pending: []\n')"
check "an item under a comment is refused" refuses "$(tree under $'cutover:\n  pending:\n    # invariant: x\n    - zot\n')"
mkdir -p "$work/gone/src/kubernetes"
check "no cutover.yaml (after step 25) is accepted" passes "$work/gone"

echo "$checks checks, $failures failed"
[ "$failures" = 0 ]
