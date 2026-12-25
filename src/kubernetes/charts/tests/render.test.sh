#!/bin/bash
# invariant: judge each fixture, every release and every raw object against a schema (ADR-020).
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../../.."

validate() {
    kubeconform -strict -summary \
        -schema-location 'src/kubernetes/charts/manifest/ci/kubeconform/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json' \
        -schema-location default \
        -schema-location 'https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json' "$@"
}

# outside: the upgrade test installs the CRD itself, which no schema catalog describes.
helm template cluster src/kubernetes/charts/cluster | validate -skip CustomResourceDefinition -

# invariant: each scenario without context exercises every environment it declares (ADR-042).
chart=src/kubernetes/charts/manifest
digest=sha256:0000000000000000000000000000000000000000000000000000000000000000
render() {
    echo "== $* =="
    helm lint --strict "$chart" "$@"
    helm template ci-test "$chart" "$@" |
        validate -
}
render -f "$chart/ci/test-values.yaml"
render -f "$chart/ci/test-values.yaml" --set context.environment=staging
render -f "$chart/ci/application-shared-values.yaml"
for fixture in service-workloads service-chart service-bundled; do
    render -f "$chart/ci/$fixture-values.yaml"
done
for application in "$chart"/ci/*-values.yaml; do
    observed=$(yq 'has("context")' "$application")
    [ "${observed}" = false ] || continue
    name="$(yq '.identity.name' "$application")"
    for environment in $(yq '.environments | keys | .[]' "$application"); do
        render -f "$application" --set "context.environment=$environment" \
            --set "context.image=registry.internal.jterrazz.com/$name@$digest"
    done
done

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
NODE_NAME=ci-render \
    helmfile --file src/kubernetes/helmfile.yaml.gotmpl template --skip-tests \
    >"$work/rendered.yaml"
validate -skip CustomResourceDefinition "$work/rendered.yaml"
yq ea -o=json -I=0 'select(.kind == "ResourceQuota" or .kind == "Deployment" or .kind == "DaemonSet" or .kind == "StatefulSet" or .kind == "Record")' "$work/rendered.yaml" |
    python3 src/kubernetes/charts/tests/budgets.py
yq ea -o=json -I=0 'select(.kind == "Deployment" or .kind == "DaemonSet" or .kind == "StatefulSet" or .kind == "NetworkPolicy" or .kind == "Record")' "$work/rendered.yaml" |
    python3 src/kubernetes/charts/tests/scrapes.py
tools/checks/render-security.sh <"$work/rendered.yaml"

find src/kubernetes/services -path '*/upstream/*.yaml' >"$work/paths"
manifests=()
while IFS= read -r file; do
    if grep -q '^apiVersion: ' "$file" && grep -q '^kind: ' "$file"; then
        manifests+=("$file")
    fi
done <"$work/paths"
validate "${manifests[@]}"
