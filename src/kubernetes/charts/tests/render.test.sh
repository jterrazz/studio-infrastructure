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
  helm template ci-test "$chart" "$@" \
    | validate -
}
render -f "$chart/ci/test-values.yaml"
render -f "$chart/ci/test-values.yaml" --set context.environment=staging
render -f "$chart/ci/application-shared-values.yaml"
for fixture in service-workloads service-chart service-bundled; do
  render -f "$chart/ci/$fixture-values.yaml"
done
for application in "$chart"/ci/*-values.yaml; do
  [ "$(yq 'has("context")' "$application")" = false ] || continue
  name="$(yq '.identity.name' "$application")"
  if [ "$(yq '.scope // ""' "$application")" = shared ]; then
    render -f "$application" --set context.environment=shared \
      --set "context.image=registry.internal.jterrazz.com/$name@$digest"
    continue
  fi
  for environment in $(yq '.environments | keys | .[]' "$application"); do
    render -f "$application" --set "context.environment=$environment" \
      --set "context.image=registry.internal.jterrazz.com/$name@$digest"
  done
done

NODE_NAME=ci-render GRAFANA_ADMIN_PASSWORD=ci-render \
  helmfile --file src/kubernetes/helmfile.yaml.gotmpl template --skip-tests \
  | validate -skip CustomResourceDefinition -

manifests=()
while IFS= read -r file; do
  if grep -q '^apiVersion: ' "$file" && grep -q '^kind: ' "$file"; then
    manifests+=("$file")
  fi
done < <(find src/kubernetes/services -path '*/upstream/*.yaml')
validate "${manifests[@]}"
