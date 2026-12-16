#!/bin/bash
# invariant: the Record schema kubeconform reads (charts/manifest/ci/kubeconform/record_v1.json) is
# the CRD's (charts/cluster/templates/crds/record.yaml), CEL rules aside. Run by `make check` and by
# check.yaml, so a CRD change that forgets the schema fails on the Mac before it fails in CI.
#
#   ./src/kubernetes/charts/tests/record-schema.test.sh          judge
#   ./src/kubernetes/charts/tests/record-schema.test.sh --write  regenerate the schema from the CRD
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
SCHEMA="$ROOT/src/kubernetes/charts/manifest/ci/kubeconform/record_v1.json"
command -v yq >/dev/null || { echo "✗ yq is required"; exit 1; }
# shellcheck disable=SC2016
render() {
    helm template cluster "$ROOT/src/kubernetes/charts/cluster" -s templates/crds/record.yaml \
        | yq -o json '.spec.versions[0].schema.openAPIV3Schema | (.. | select(type == "!!map")) |= with_entries(select(.key | test("^x-kubernetes-") | not)) | . + {"$schema": "http://json-schema.org/draft-07/schema#"}'
}
if [ "${1:-}" = --write ]; then render > "$SCHEMA"; echo "  ✓ $SCHEMA regenerated from the CRD"; exit 0; fi
echo "record schema"
if d=$(diff <(render) "$SCHEMA"); then
    echo "  ✓ record_v1.json is the CRD's schema"
else
    printf '%s\n' "$d" | head -20
    echo "  ✗ record_v1.json differs from the CRD: ./src/kubernetes/charts/tests/record-schema.test.sh --write"
    exit 1
fi
