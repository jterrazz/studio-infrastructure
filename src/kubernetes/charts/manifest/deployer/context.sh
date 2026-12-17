#!/usr/bin/env bash
# invariant: what the deployer hands the manifest chart beside the manifest, as one values file
# on stdout: the environment, the image by digest, the repository, and the content of every file
# the unit's folder holds for it (telemetry/dashboards/*.json, telemetry/alerts/*.yaml,
# each `files` source), keyed as studio-infrastructure's helmfile keys them for a Service. Check
# and Deploy both call it, so a manifest is judged with exactly what it is installed with.
# usage: context.sh <manifest> <environment> <image> <owner/repository>
set -euo pipefail
manifest="$1" environment="$2" image="$3" repository="$4"
unit="$(dirname "$manifest")"

context=$(jq -n --arg environment "$environment" --arg image "$image" --arg repository "$repository" \
    '{context: {environment: $environment, image: $image, repository: $repository, files: {}, telemetry: {dashboards: {}, alerts: {}}}}')

for file in "$unit"/telemetry/dashboards/*.json; do
    [ -f "$file" ] || continue
    context=$(jq --arg name "$(basename "$file" .json)" --rawfile content "$file" \
        '.context.telemetry.dashboards[$name] = $content' <<<"$context")
done
for file in "$unit"/telemetry/alerts/*.yaml; do
    [ -f "$file" ] || continue
    context=$(jq --arg name "$(basename "$file" .yaml)" --rawfile content "$file" \
        '.context.telemetry.alerts[$name] = $content' <<<"$context")
done

# invariant: a `files` entry is <path in the pod>: <file in the unit's folder>, in the base or in
# an environment's override; the chart reads each by its source path.
sources=$(yq -r '[.runtime, (.environments // {} | .[] | .runtime)] | .[] | select(. != null) | .[] | .files // {} | .[]' "$manifest" | sort -u)
while read -r source; do
    [ -z "$source" ] && continue
    if [ ! -f "$unit/$source" ]; then
        echo "::error file=$manifest::runtime files: $source is not a file of $unit" >&2
        exit 1
    fi
    context=$(jq --arg source "$source" --rawfile content "$unit/$source" '.context.files[$source] = $content' <<<"$context")
done <<<"$sources"

echo "$context"
