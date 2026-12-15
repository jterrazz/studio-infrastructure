#!/bin/bash
# hazard: temporary (src/kubernetes/cutover.yaml): goes with that file.
# invariant: the cutover has ONE order, written twice: `cutover.pending` (what the helmfile reads)
# and MIGRATION-NOTES.md (what the operator reads). This proves they are the same list, that it
# names every unit of services/ once, and the two positions the order exists for: the trace store
# before the other two (the volume step is proven on what costs least), the registry last.
#
#   ./src/scripts/tests/cutover-order.test.sh
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
FILE="$ROOT/src/kubernetes/cutover.yaml"
NOTES="$ROOT/MIGRATION-NOTES.md"
[ -f "$FILE" ] || { echo "cutover.yaml is gone: the cutover is over, and so is this test (delete it)"; exit 0; }
command -v yq > /dev/null || { echo "✗ yq is required"; exit 1; }

checks=0
failures=0
check() {
    checks=$((checks + 1))
    if "${@:2}"; then echo "  ✓ $1"; else failures=$((failures + 1)); echo "  ✗ $1"; fi
}
equals() { [ "$1" = "$2" ] || { echo "      expected: $2"; echo "      actual:   $1"; return 1; }; }
position() { local i=0 w; for w in $2; do i=$((i + 1)); [ "$w" = "$1" ] && { echo "$i"; return 0; }; done; echo 0; }
before() { [ "$(position "$1" "$3")" -gt 0 ] && [ "$(position "$1" "$3")" -lt "$(position "$2" "$3")" ] || { echo "      $1 does not come before $2 in: $3"; return 1; }; }

pending=$(yq -r '.cutover.pending[]' "$FILE" | tr '\n' ' ' | sed 's/ $//')
# invariant: the notes' sentence, the list item that opens with "Units, in the order of `pending`", from its
# colon to its first full stop
# shellcheck disable=SC2016
marker='Units, in the order of `pending`'
notes=$(awk -v m="$marker" 'index($0, m) { on = 1 } on && /^[0-9]+\. / && !index($0, m) { exit } on { print }' "$NOTES" \
    | tr '\n' ' ' | sed -e 's/^[^:]*: *//' -e 's/\. .*//' -e 's/,/ /g' | tr -s ' ' | sed 's/^ //; s/ $//')
units=$(for m in "$ROOT"/src/kubernetes/services/*/*/manifest.yaml; do basename "$(dirname "$m")"; done | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')
# shellcheck disable=SC2086
sorted=$(printf '%s\n' $pending | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')

echo "cutover order"
check "MIGRATION-NOTES.md gives the units in the order of cutover.pending" equals "$notes" "$pending"
check "cutover.pending names every unit of services/, once" equals "$sorted" "$units"
check "victoria-traces is cut over before victoria-logs" before victoria-traces victoria-logs "$pending"
check "victoria-logs is cut over before victoria-metrics" before victoria-logs victoria-metrics "$pending"
check "zot is the last unit" equals "${pending##* }" zot
check "the cluster's own objects (platform) come first" equals "${pending%% *}" platform

echo "$checks checks, $failures failures"
[ "$failures" = 0 ]
