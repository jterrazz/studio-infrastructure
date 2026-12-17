#!/bin/bash
# invariant: kubeconform reads the schemas of the CRDs the platform installs, without Kubernetes extensions.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
charts=src/kubernetes/charts
schemas="$charts/manifest/ci/kubeconform"
operator=src/kubernetes/services/secrets/infisical/manifest.yaml

# shellcheck disable=SC2016
schema() {
    KIND=$1 VERSION=$2 yq -e -o=json '
        select(.kind == "CustomResourceDefinition" and .spec.names.kind == strenv(KIND)) |
        .spec.versions[] | select(.name == strenv(VERSION)) | .schema.openAPIV3Schema |
        (.. | select(type == "!!map")) |= with_entries(select(.key | test("^x-kubernetes-") | not)) |
        . + {"$schema": "http://json-schema.org/draft-07/schema#"}'
}

helm template cluster "$charts/cluster" -s templates/crds/record.yaml |
    schema Record v1 >"$work/record_v1.json"
# outside: the operator templates its CRDs. Keep the published schema's sorted key order.
name=$(yq -er .runtime.chart.name "$operator")
repository=$(yq -er .runtime.chart.repository "$operator")
version=$(yq -er .runtime.chart.version "$operator")
helm template operator "$name" \
    --repo "$repository" \
    --version "$version" --include-crds |
    schema InfisicalSecret v1alpha1 | jq -eS . >"$work/infisicalsecret_v1alpha1.json"

for file in "$work"/*.json; do
    case "${1:-}" in
        --check) diff -u "$schemas/${file##*/}" "$file" ;;
        "") cp "$file" "$schemas/" ;;
        *)
            echo "usage: schemas.sh [--check]" >&2; exit 2
            ;;
    esac
done
