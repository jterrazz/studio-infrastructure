#!/bin/bash
# invariant: a published chart version is frozen. charts/manifest.digests records, once per version,
# the digest of the packaged chart (src/scripts/chart-digest.sh); this fails when the tree's
# packaged chart is not the one recorded for the version its Chart.yaml says. So no packaged file
# changes without a bump and a new line, and the pair an Application pins (version, digest) is
# known before anything is published. Run by `make check` and by check.yaml.
#
#   ./src/kubernetes/charts/tests/chart-pin.test.sh
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
CHART="$ROOT/src/kubernetes/charts/manifest"
RECORD="$ROOT/src/kubernetes/charts/manifest.digests"
TABLE="$ROOT/src/kubernetes/secrets-path-overrides.yaml"
command -v yq > /dev/null || { echo "✗ yq is required"; exit 1; }

checks=0
failures=0
check() {
    checks=$((checks + 1))
    if "${@:2}"; then echo "  ✓ $1"; else failures=$((failures + 1)); echo "  ✗ $1"; fi
}
equals() { [ "$1" = "$2" ] || { echo "      expected: $2"; echo "      actual:   $1"; return 1; }; }

version=$(yq -r '.version' "$CHART/Chart.yaml")
recorded=$(awk -v v="$version" '!/^#/ && $1 == v { print $2 }' "$RECORD")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
helm package "$CHART" --destination "$work" > /dev/null
mkdir "$work/x"
tar -xzf "$work/manifest-$version.tgz" -C "$work/x"
digest=$("$ROOT/src/scripts/chart-digest.sh" --unpacked "$work/x/manifest")
# shellcheck disable=SC2016
app_lines_tree=$(yq -o json -I0 'with_entries(select(.key | test("^/applications/")))' "$TABLE")
app_lines_chart=$(yq -o json -I0 '. // {}' "$CHART/files/secrets-path-overrides.yaml")

echo "chart pin (manifest $version)"
check "every version is recorded once" equals "$(awk '!/^#/ && NF { print $1 }' "$RECORD" | LC_ALL=C sort | uniq -d)" ""
check "manifest $version is recorded in charts/manifest.digests" test -n "$recorded"
check "the packaged chart is the one recorded for $version (a changed packaged file is a bump)" equals "$digest" "$recorded"
check "the digest does not depend on the archive (the .tgz reads the same)" equals "$("$ROOT/src/scripts/chart-digest.sh" "$work/manifest-$version.tgz")" "$digest"
check "the README is not packaged (a docs commit never moves the digest)" test ! -e "$work/x/manifest/README.md"
check "the chart's secrets table is the tree table's /applications/* lines" equals "$app_lines_chart" "$app_lines_tree"

echo "$checks checks, $failures failed"
[ "$failures" = 0 ]
