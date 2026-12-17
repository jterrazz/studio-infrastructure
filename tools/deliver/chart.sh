#!/bin/bash
# invariant: the digest of a packaged chart is what an Application pins beside the version (studio-actions,
# scripts/chart.sh) and what charts/manifest.digests records per version.
#
#   ./tools/deliver/chart.sh digest <chart directory | chart.tgz | --unpacked directory>
#   ./tools/deliver/chart.sh check
#
# invariant: the algorithm, also used by studio-actions:
#   in the unpacked chart's root, every regular file, sorted bytewise by its path `./<path>`;
#   one line per file, `<sha256 of its bytes, hex>  ./<path>` (sha256sum's own format);
#   the digest is `sha256:` + the sha256 of those lines, each ended by a newline.
# Chart.yaml counts as `helm package` writes it (it drops the comments), so a digest is taken of
# a packaged chart, never of the source tree; the archive's timestamps never enter it.
set -euo pipefail
# outside: the Mac still ships Bash 3.2.
if ((BASH_VERSINFO[0] >= 5)); then shopt -s inherit_errexit; fi
# outside: sha256sum on Linux, shasum on macOS: the same output format.
if command -v sha256sum >/dev/null 2>&1; then SHA=(sha256sum); else SHA=(shasum -a 256); fi
unpacked() { (
    cd "$1" && [ -f Chart.yaml ] || {
        echo "✗ $1 holds no Chart.yaml" >&2; exit 1
    }
    find . -type f -print0 | LC_ALL=C sort -z | xargs -0 "${SHA[@]}" | "${SHA[@]}" | cut -d' ' -f1 | sed 's/^/sha256:/'
); }

digest() (
    case "${1:-}" in
        --unpacked)
            unpacked "${2:?directory}"; exit
            ;;
        "")
            echo "expected a chart directory or archive" >&2; exit 2
            ;;
    esac
    work=$(mktemp -d)
    trap 'rm -rf "$work"' EXIT
    mkdir "$work/x"
    case "$1" in
        *.tgz) archive=$1 ;;
        *)
            [ -f "$1/Chart.yaml" ] || {
                echo "No Chart.yaml in $1" >&2; exit 1
            }
            helm package "$1" --destination "$work" >/dev/null
            archive=$(find "$work" -name '*.tgz')
            ;;
    esac
    tar -xzf "$archive" -C "$work/x"
    path=$(find "$work/x" -mindepth 1 -maxdepth 1)
    unpacked "$path"
)

# invariant: verify the immutable OCI artifact before marking its source commit.
publish() (
    local chart version expected registry repo tag work archive
    chart="$(cd "$(dirname "${BASH_SOURCE[0]}")/../kubernetes/charts/manifest" && pwd)"
    version=$(yq -er '.version' "$chart/Chart.yaml")
    expected=$("$0" check "$chart" "$version")
    registry=$(yq -er '.registry.host' "$chart/files/names.yaml")
    repo="oci://$registry/$(yq -er '.registry.charts' "$chart/files/names.yaml")"
    tag="manifest-v$version"
    work=$(mktemp -d)
    trap 'rm -rf "$work"' EXIT
    archive="$work/manifest-$version.tgz"
    # hazard: the runner's registry login is temporary. Keep it inside this job.
    export HELM_REGISTRY_CONFIG="$work/registry.json"
    printf '%s' "$REGISTRY_PUSH_PASSWORD" | helm registry login "$registry" \
        --username "$REGISTRY_PUSH_USERNAME" --password-stdin
    if ! helm pull "$repo/manifest" --version "$version" --destination "$work" 2>"$work/error"; then
        grep -Eqi 'not found|manifest unknown|404' "$work/error" || exit 1
        helm package "$chart" --destination "$work" >/dev/null
        helm push "$archive" "$repo"
        rm "$archive"
        helm pull "$repo/manifest" --version "$version" --destination "$work"
    fi
    actual=$(digest "$archive")
    [ "$actual" = "$expected" ] || {
        echo "Published content differs for $version" >&2; exit 1
    }
    if git ls-remote --exit-code origin "refs/tags/$tag" >/dev/null; then
        git fetch --quiet origin "refs/tags/$tag:refs/tags/$tag"
        mkdir "$work/tag"
        git archive "$tag" src/kubernetes/charts/manifest | tar -xf - -C "$work/tag"
        actual=$(digest "$work/tag/src/kubernetes/charts/manifest")
        [ "$actual" = "$expected" ] || exit 1
    else
        git push origin "HEAD:refs/tags/$tag"
    fi
)

case "${1:-}" in
    publish)
        publish; exit
        ;;
    digest)
        shift
        digest "$@"; exit
        ;;
    check) ;;
    *)
        echo "usage: chart.sh digest <chart> | check [staged chart directory version]" >&2; exit 2
        ;;
esac

# invariant: Ansible stages just the Kubernetes tree on the node. It supplies the version
# from Chart.yaml so the publisher needs only Helm and the digest tools.
if [ "$#" = 3 ]; then
    recorded=$(awk -v v="$3" '!/^#/ && $1 == v { print $2 }' "$2.digests")
    actual=$(digest "$2")
    [ "$actual" = "$recorded" ] || {
        echo "Chart $3 differs from its recorded digest" >&2; exit 1
    }
    echo "$actual"
    exit
fi
[ "$#" = 1 ] || exit 2
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CHART="$ROOT/src/kubernetes/charts/manifest"
RECORD="$ROOT/src/kubernetes/charts/manifest.digests"
command -v yq >/dev/null || {
    echo "✗ yq is required"; exit 1
}

checks=0
failures=0
check() {
    checks=$((checks + 1))
    if "${@:2}"; then echo "  ✓ $1"; else
        failures=$((failures + 1))
        echo "  ✗ $1"
    fi
}
equals() { [ "$1" = "$2" ] || {
    echo "      expected: $2"
    echo "      actual:   $1"; return 1
}; }

version=$(yq -r '.version' "$CHART/Chart.yaml")
recorded=$(awk -v v="$version" '!/^#/ && $1 == v { print $2 }' "$RECORD")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
helm package "$CHART" --destination "$work" >/dev/null
mkdir "$work/x"
tar -xzf "$work/manifest-$version.tgz" -C "$work/x"
actual=$(digest --unpacked "$work/x/manifest")

echo "chart pin (manifest $version)"
duplicates=$(awk '!/^#/ && NF { print $1 }' "$RECORD" | LC_ALL=C sort | uniq -d)
check "every version is recorded once" equals "$duplicates" ""
check "manifest $version is recorded in charts/manifest.digests" test -n "$recorded"
check "the packaged chart is the one recorded for $version (a changed packaged file is a bump)" equals "$actual" "$recorded"
packaged=$(digest "$work/manifest-$version.tgz")
check "the digest does not depend on the archive (the .tgz reads the same)" equals "$packaged" "$actual"
check "the README is not packaged (a docs commit never moves the digest)" test ! -e "$work/x/manifest/README.md"

published=$("$0" check "$CHART" "$version")
check "the publisher checks the same package" equals "$published" "$actual"

echo "$checks checks, $failures failed"
[ "$failures" = 0 ]
