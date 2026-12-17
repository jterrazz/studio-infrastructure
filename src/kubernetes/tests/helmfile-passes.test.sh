#!/bin/bash
# invariant: proves the order the helmfile gives the releases of a unit that wraps an upstream
# chart, from the built state alone (no cluster): the unit's own objects (`<name>-manifest`: its
# NetworkPolicy above all) land BEFORE the upstream release, operators included. A namespace
# denies everything until that policy exists, and an operator's install waits on a check that
# must reach the API server: on an empty cluster the other order fails the first deploy
# (rehearsed 2026-12-14: cert-manager's startupapicheck, `helm list --failed`, deploy stopped).
#
#   ./src/kubernetes/tests/helmfile-passes.test.sh
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
for tool in helmfile yq jq; do
    command -v "$tool" >/dev/null || {
        echo "✗ $tool is required"; exit 1
    }
done

checks=0
failures=0
check() {
    checks=$((checks + 1))
    if "${@:2}"; then echo "  ✓ $1"; else
        failures=$((failures + 1))
        echo "  ✗ $1"
    fi
}
empty() { [ -z "$1" ] || {
    echo "      $1"; return 1
}; }

state=$(NODE_NAME="test" \
    helmfile --file "$ROOT/src/kubernetes/helmfile.yaml.gotmpl" build 2>/dev/null | yq -o=json '.releases')
observed=$(jq length <<<"$state")
[ "${observed}" -gt 1 ] || {
    echo "✗ helmfile build gave no release"; exit 1
}

# hazard: the repository map in CEL accepts application lists. Helm repository URLs belong
# to a different table, and a collision between the two invalidates the admission policy.
check "only application names enter the ownership map" jq -e '
  [.[] | select(.name == "cluster") | .values[] | objects | select(has("repositoryApplications"))] |
  length == 1 and (.[0].repositoryApplications | all(.[]; type == "array"))' <<<"$state"

# invariant: an upstream release is one whose chart is not a folder of this tree
upstream_without_its_manifest=$(jq -r '
    .[] | select(.chart | startswith("./") | not)
    | (.namespace + "/" + .name + "-manifest") as $own
    | select((.needs // []) | any(. == $own) | not)
    | .name' <<<"$state" | tr '\n' ' ')
operators=$(jq -c '[.[] | select(.labels.pass == "operators") | select(.chart | startswith("./") | not) | .namespace + "/" + .name]' <<<"$state")
operator_manifest_in_a_later_pass=$(jq -r --argjson operators "$operators" '
    .[] | select(.chart == "./charts/manifest") | select(.name | endswith("-manifest"))
    | (.namespace + "/" + (.name | rtrimstr("-manifest"))) as $unit
    | select($operators | any(. == $unit))
    | select(.labels.pass != "operators") | .name' <<<"$state" | tr '\n' ' ')
operator_manifest_waiting_for_an_operator=$(jq -r --argjson operators "$operators" '
    .[] | select(.labels.pass == "operators") | select(.chart == "./charts/manifest")
    | select((.needs // []) | any(. as $need | $operators | any(. == $need)))
    | .name' <<<"$state" | tr '\n' ' ')
later_without_the_operators=$(jq -r --argjson operators "$operators" '
    .[] | select(.chart == "./charts/manifest") | select(.labels.pass != "operators")
    | (.needs // []) as $needs
    | select($operators | all(. as $operator | $needs | any(. == $operator)) | not) | .name' <<<"$state" | tr '\n' ' ')

echo "helmfile passes"
observed=$(jq length <<<"$operators")
check "there are operators (releases whose CRDs later passes render)" [ "${observed}" -ge 2 ]
check "every upstream release needs its unit's own objects (<name>-manifest)" empty "$upstream_without_its_manifest"
check "an operator's own objects are in the operators pass" empty "$operator_manifest_in_a_later_pass"
check "an operator's own objects wait for no operator" empty "$operator_manifest_waiting_for_an_operator"
check "every other unit of the manifest chart waits for every operator" empty "$later_without_the_operators"

# invariant: the host is the sole unit in its own namespace.
host_units=$(jq -r '.[] | select(.namespace == "host") | .name' <<<"$state")
check "only the host unit lives in the host namespace" test "$host_units" = "host"
observed=$(yq -er '.kind' "$ROOT/src/kubernetes/host/manifest.yaml")
check "the host release has its own kind" test "${observed}" = Host

echo "$checks checks, $failures failures"
[ "$failures" = 0 ]
