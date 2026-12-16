#!/bin/bash
# invariant: the digest of a packaged chart is what an Application pins beside the version (studio-actions,
# scripts/chart.sh) and what charts/manifest.digests records per version.
#
#   ./src/scripts/chart.sh digest <chart directory | chart.tgz | --unpacked directory>
#   ./src/scripts/chart.sh check
#
# invariant: the algorithm, also used by studio-actions:
#   in the unpacked chart's root, every regular file, sorted bytewise by its path `./<path>`;
#   one line per file, `<sha256 of its bytes, hex>  ./<path>` (sha256sum's own format);
#   the digest is `sha256:` + the sha256 of those lines, each ended by a newline.
# Chart.yaml counts as `helm package` writes it (it drops the comments), so a digest is taken of
# a packaged chart, never of the source tree; the archive's timestamps never enter it.
set -euo pipefail
# outside: sha256sum on Linux, shasum on macOS: the same output format.
if command -v sha256sum >/dev/null 2>&1; then SHA=(sha256sum); else SHA=(shasum -a 256); fi
unpacked() { ( cd "$1" && [ -f Chart.yaml ] || { echo "✗ $1 holds no Chart.yaml" >&2; exit 1; }
    find . -type f -print0 | LC_ALL=C sort -z | xargs -0 "${SHA[@]}" | "${SHA[@]}" | cut -d' ' -f1 | sed 's/^/sha256:/' ); }

digest() (
    case "${1:-}" in
        --unpacked) unpacked "${2:?directory}"; exit ;;
        "") echo "expected a chart directory or archive" >&2; exit 2 ;;
    esac
    work=$(mktemp -d)
    trap 'rm -rf "$work"' EXIT
    mkdir "$work/x"
    case "$1" in
        *.tgz) archive=$1 ;;
        *)
            [ -f "$1/Chart.yaml" ] || { echo "No Chart.yaml in $1" >&2; exit 1; }
            helm package "$1" --destination "$work" >/dev/null
            archive=$(find "$work" -name '*.tgz')
            ;;
    esac
    tar -xzf "$archive" -C "$work/x"
    unpacked "$(find "$work/x" -mindepth 1 -maxdepth 1)"
)

case "${1:-}" in
    digest) shift; digest "$@"; exit ;;
    check) ;;
    *) echo "usage: chart.sh digest <chart> | check [staged chart directory version]" >&2; exit 2 ;;
esac

# invariant: Ansible stages just the Kubernetes tree on the node. It supplies the version
# from Chart.yaml so the publisher needs only Helm and the digest tools.
if [ "$#" = 3 ]; then
    recorded=$(awk -v v="$3" '!/^#/ && $1 == v { print $2 }' "$2.digests")
    actual=$(digest "$2")
    [ "$actual" = "$recorded" ] || { echo "Chart $3 differs from its recorded digest" >&2; exit 1; }
    echo "$actual"
    exit
fi
[ "$#" = 1 ] || exit 2
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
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
actual=$(digest --unpacked "$work/x/manifest")
# shellcheck disable=SC2016
app_lines_tree=$(yq -o json -I0 'with_entries(select(.key | test("^/applications/")))' "$TABLE")
app_lines_chart=$(yq -o json -I0 '. // {}' "$CHART/files/secrets-path-overrides.yaml")

echo "chart pin (manifest $version)"
check "every version is recorded once" equals "$(awk '!/^#/ && NF { print $1 }' "$RECORD" | LC_ALL=C sort | uniq -d)" ""
check "manifest $version is recorded in charts/manifest.digests" test -n "$recorded"
check "the packaged chart is the one recorded for $version (a changed packaged file is a bump)" equals "$actual" "$recorded"
check "the digest does not depend on the archive (the .tgz reads the same)" equals "$(digest "$work/manifest-$version.tgz")" "$actual"
check "the README is not packaged (a docs commit never moves the digest)" test ! -e "$work/x/manifest/README.md"
check "the chart's secrets table is the tree table's /applications/* lines" equals "$app_lines_chart" "$app_lines_tree"

check "the publisher checks the same package" equals "$("$0" check "$CHART" "$version")" "$actual"

echo "$checks checks, $failures failed"
[ "$failures" = 0 ]
