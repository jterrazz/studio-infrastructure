#!/bin/bash
# value: what .github/workflows/images.yaml does, from this Mac: build the image a unit's
# upstream/Dockerfile describes, scan it with the Trivy version and the gate CI uses, and only
# then, when asked, push it under the tag the unit's manifest pulls. It exists for the one case
# the workflow cannot serve: an image a branch needs before the workflow is on the default
# branch (GitHub dispatches a workflow from there alone).
#
#   ./src/scripts/image.sh openknowledge            # build and scan, push nothing
#   ./src/scripts/image.sh openknowledge --push     # then push the manifest's tag
#
# invariant: the same inputs as the workflow: the unit's upstream/ as context, linux/arm64 (the
# node is Apple silicon, and so is this Mac: no emulation), the tag read from manifest.yaml and
# held to the Dockerfile's `ARG <NAME>_VERSION`, the unit's own .trivyignore.yaml.
# hazard: not the same bytes as a CI build: `apt-get update` and the base tag resolve on the day
# of the build, there as here. The digest that was scanned is the digest that is pushed.
# hazard: a published tag is never rebuilt: --push refuses a tag the registry already holds.
# outside: --push needs the tailnet and `docker login registry.internal.jterrazz.com` with the
# push account, done by the operator; this script reads no credential.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/common.sh"

REGISTRY="registry.internal.jterrazz.com"
# hazard: hand-synced with studio-actions' scan-image action (docs/reference/hand-synced-pairs.md).
TRIVY_VERSION=$(yq -er '.tools.trivy.version | sub("^v", "")' "$PROJECT_DIR/versions.yaml")

UNIT=""
PUSH=false
while [ $# -gt 0 ]; do
    case "$1" in
        --push) PUSH=true; shift ;;
        -*) error "Usage: $0 <unit> [--push]"; exit 1 ;;
        *) UNIT="$1"; shift ;;
    esac
done
[ -n "$UNIT" ] || { error "Usage: $0 <unit> [--push]"; exit 1; }
for tool in docker yq jq; do
    command -v "$tool" >/dev/null 2>&1 || { error "$tool is not installed"; exit 1; }
done

dockerfile="$(find "$PROJECT_DIR/src/kubernetes/services" -mindepth 4 -maxdepth 4 -path "*/$UNIT/upstream/Dockerfile" | head -1)"
[ -n "$dockerfile" ] || { error "no services/<capability>/$UNIT/upstream/Dockerfile: this tree builds no image for $UNIT"; exit 1; }
context="$(dirname "$dockerfile")"
unit_dir="$(dirname "$context")"

# invariant: the workflow's own two refusals, word for word in what they check.
image="$(yq ".runtime[] | select(has(\"image\")) | .image | select(test(\"^$REGISTRY/$UNIT:\"))" "$unit_dir/manifest.yaml" | head -1)"
[ -n "$image" ] || { error "$UNIT holds upstream/Dockerfile but no workload pulls $REGISTRY/$UNIT:<tag>"; exit 1; }
tag="${image##*:}"
version="$(sed -nE 's/^ARG [A-Z_]*VERSION=(.+)$/\1/p' "$dockerfile" | head -1)"
if [ -z "$version" ] || [[ "$tag" != "$version"-* ]]; then
    error "$UNIT pulls tag $tag, but its Dockerfile installs version ${version:-<none>}: the tag is <version>-<revision>"
    exit 1
fi

commit="$(git -C "$PROJECT_DIR" rev-parse HEAD)"
local_image="$UNIT:$tag"
info "Building $local_image for linux/arm64 from ${context#"$PROJECT_DIR"/}"
docker build --platform linux/arm64 --file "$dockerfile" --tag "$local_image" \
    --label "org.opencontainers.image.source=https://github.com/jterrazz/studio-infrastructure" \
    --label "org.opencontainers.image.revision=$commit" \
    --label "org.opencontainers.image.created=$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    "$context"

# invariant: CI's gate: a CRITICAL with a published fix refuses the image; the rest is reported.
info "Scanning $local_image with Trivy $TRIVY_VERSION"
# outside: no bind mount: a Docker VM on a Mac (Colima, OrbStack) shares only part of the disk,
# so the scanner reads the image through the daemon and its files are copied in and out.
work="$(mktemp -d)"
scanner=""
cleanup() {
    [ -z "$scanner" ] || docker rm --force "$scanner" >/dev/null 2>&1 || true
    rm -rf "$work"
}
trap cleanup EXIT
ignore=()
[ ! -f "$context/.trivyignore.yaml" ] || ignore=(--ignorefile /tmp/.trivyignore.yaml)
scanner="$(docker create --volume /var/run/docker.sock:/var/run/docker.sock \
    --volume trivy-cache:/root/.cache/trivy "aquasec/trivy:$TRIVY_VERSION" \
    image --quiet --no-progress --scanners vuln --severity CRITICAL,HIGH \
    --format json --output /tmp/trivy.json "${ignore[@]}" "$local_image")"
[ ${#ignore[@]} -eq 0 ] || docker cp "$context/.trivyignore.yaml" "$scanner:/tmp/.trivyignore.yaml" >/dev/null
docker start --attach "$scanner"
docker cp "$scanner:/tmp/trivy.json" "$work/trivy.json" >/dev/null
findings="$(jq '[.Results[]?.Vulnerabilities[]? | {id: .VulnerabilityID, severity: .Severity, pkg: .PkgName, installed: .InstalledVersion, fixed: (.FixedVersion // "")}] | unique_by([.id, .pkg, .installed])' "$work/trivy.json")"
critical="$(jq '[.[] | select(.severity == "CRITICAL")] | length' <<< "$findings")"
high="$(jq '[.[] | select(.severity == "HIGH")] | length' <<< "$findings")"
fixable="$(jq '[.[] | select(.severity == "CRITICAL" and .fixed != "")] | length' <<< "$findings")"
jq -r '.[] | "\(.severity)\t\(.id)\t\(.pkg) \(.installed) -> \(if .fixed == "" then "no fix" else .fixed end)"' <<< "$findings"
info "$critical critical, $high high, $fixable critical with a published fix"
if [ "$fixable" -gt 0 ]; then
    error "$local_image carries $fixable critical vulnerabilities with a published fix: nothing is pushed"
    exit 1
fi

if [ "$PUSH" != true ]; then
    success "$local_image is built and scanned; nothing was pushed (--push publishes $REGISTRY/$UNIT:$tag)"
    exit 0
fi

if docker buildx imagetools inspect "$REGISTRY/$UNIT:$tag" >/dev/null 2>&1; then
    error "$REGISTRY/$UNIT:$tag is published: a tag is never rebuilt, bump the revision in manifest.yaml"
    exit 1
fi
docker tag "$local_image" "$REGISTRY/$UNIT:$tag"
docker push "$REGISTRY/$UNIT:$tag"
success "Published $REGISTRY/$UNIT:$tag"
