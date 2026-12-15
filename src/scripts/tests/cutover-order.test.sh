#!/bin/bash
# hazard: temporary (src/kubernetes/cutover.yaml): goes with that file.
# invariant: the cutover has ONE order, written twice: MIGRATION-NOTES.md (what the operator reads)
# and `cutover.pending` (what the helmfile reads), which the steps shorten from its head as each
# unit is cut over and which `main` carries as the operator left it (cutover/README.md, The order
# of merges). This proves the notes name every unit of services/ once, that `pending` is the end
# of that order (all of it before step 03, empty after the last unit), and the positions the order
# exists for: the trace store before the other two (the volume step is proven on what costs
# least), the registry last.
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
sorted_notes=$(printf '%s\n' $notes | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')

suffix() { case " $2" in *" $1") return 0;; esac; [ -z "$1" ] && return 0; echo "      not the end of the order: $1"; return 1; }

echo "cutover order"
check "MIGRATION-NOTES.md names every unit of services/, once" equals "$sorted_notes" "$units"
check "cutover.pending is the end of the notes' order (the units not cut over yet)" suffix "$pending" "$notes"
check "victoria-traces is cut over before victoria-logs" before victoria-traces victoria-logs "$notes"
check "victoria-logs is cut over before victoria-metrics" before victoria-logs victoria-metrics "$notes"
check "zot is the last unit" equals "${notes##* }" zot
check "the cluster's own objects (platform) come first" equals "${notes%% *}" platform

echo "$checks checks, $failures failures"
[ "$failures" = 0 ]
