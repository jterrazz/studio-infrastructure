#!/bin/bash
# invariant: the digest of a packaged chart is what an Application pins beside the version (studio-actions,
# scripts/chart.sh) and what charts/manifest.digests records per version.
#
#   ./src/scripts/chart-digest.sh <chart directory>    packages it (helm package), then digests
#   ./src/scripts/chart-digest.sh <chart .tgz>         the archive as pulled from the registry
#   ./src/scripts/chart-digest.sh --unpacked <dir>     a chart already unpacked (Chart.yaml at its root)
#
# invariant: the algorithm, the one every reader repeats (roles/publish, studio-actions):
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
case "${1:-}" in
    --unpacked) unpacked "${2:?directory}" ;;
    *.tgz)
        work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
        tar -xzf "$1" -C "$work"
        [ "$(find "$work" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' ')" = 1 ] || { echo "✗ $1 does not hold one chart directory" >&2; exit 1; }
        unpacked "$(find "$work" -mindepth 1 -maxdepth 1)" ;;
    "") echo "usage: chart-digest.sh <chart directory | chart .tgz | --unpacked dir>" >&2; exit 2 ;;
    *)
        [ -f "$1/Chart.yaml" ] || { echo "✗ $1 is not a chart directory" >&2; exit 1; }
        work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
        helm package "$1" --destination "$work" >/dev/null
        mkdir "$work/x"; tar -xzf "$work"/*.tgz -C "$work/x"
        unpacked "$(find "$work/x" -mindepth 1 -maxdepth 1)" ;;
esac
