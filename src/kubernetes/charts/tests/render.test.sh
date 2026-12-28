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

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# invariant: these are YAML only once Helm has rendered them.
validate_chart() {
    cat >"$work/chart.yaml"
    yamllint --strict "$work/chart.yaml"
    sed -n 's/^# Source: //p' "$work/chart.yaml" >>"$work/covered"
    validate "$work/chart.yaml"
}
helm template cluster src/kubernetes/charts/cluster | validate_chart

# invariant: each scenario without context exercises every environment it declares (ADR-042).
chart=src/kubernetes/charts/manifest
digest=sha256:0000000000000000000000000000000000000000000000000000000000000000
render() {
    echo "== $* =="
    helm lint --strict "$chart" "$@"
    helm template ci-test "$chart" "$@" |
        validate_chart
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

NODE_NAME=ci-render \
    helmfile --file src/kubernetes/helmfile.yaml.gotmpl template --skip-tests \
    >"$work/rendered.yaml"
validate "$work/rendered.yaml"
# invariant: run the repository's YAML rules on both local charts, including the
# branches that only the full platform values exercise. All releases use kubeconform.
awk '
    /^---$/ { owned = 0 }
    /^# Source: (cluster|manifest)\// { owned = 1; print "---" }
    owned
' "$work/rendered.yaml" >"$work/local.yaml"
yamllint --strict "$work/local.yaml"
sed -n 's/^# Source: //p' "$work/local.yaml" >>"$work/covered"
git -C src/kubernetes/charts ls-files '*/templates/*.yaml' '*/templates/*.yml' |
    LC_ALL=C sort >"$work/templates"
LC_ALL=C sort -u "$work/covered" >"$work/rendered"
diff -u "$work/templates" "$work/rendered"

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
