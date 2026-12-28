#!/bin/bash
# invariant: kubeconform reads the schemas of the CRDs the platform installs, without Kubernetes extensions.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
charts=src/kubernetes/charts
schemas="$charts/manifest/ci/kubeconform"
operator=src/kubernetes/services/secrets/infisical/manifest.yaml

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

# outside: the standard schema catalog omits CustomResourceDefinition. Use the
# API server's own schema for this k3s release, including its recursive references.
kubernetes=$(yq -er '.tools.k3s.version | split("+")[0]' versions.yaml)
digest=$(yq -er '.tools.k3s.sha256.crd_schema' versions.yaml)
curl -fsSL --retry 3 "https://raw.githubusercontent.com/kubernetes/kubernetes/$kubernetes/api/openapi-spec/v3/apis__apiextensions.k8s.io__v1_openapi.json" -o "$work/api"
echo "$digest  $work/api" | sha256sum -c -
jq -eS '
    .components.schemas as $schemas |
    "io.k8s.apiextensions-apiserver.pkg.apis.apiextensions.v1.CustomResourceDefinition" as $kind |
    select($schemas[$kind].properties.spec) |
    {
        "$schema": "http://json-schema.org/draft-07/schema#",
        "$ref": ("#/components/schemas/" + $kind),
        components: {schemas: ($schemas | walk(
            if type == "object" and .type == "object" and .properties and
               (has("additionalProperties") | not) and ."x-kubernetes-preserve-unknown-fields" != true
            then .additionalProperties = false else . end |
            if type == "object" and (.description | type) == "string" then del(.description) else . end
        ))}
    }' "$work/api" >"$work/customresourcedefinition_v1.json"

for file in "$work"/*.json; do
    case "${1:-}" in
        --check) diff -u "$schemas/${file##*/}" "$file" ;;
        "") cp "$file" "$schemas/" ;;
        *)
            echo "usage: schemas.sh [--check]" >&2; exit 2
            ;;
    esac
done
