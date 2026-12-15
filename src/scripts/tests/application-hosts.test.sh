#!/bin/bash
# invariant: an Application's host is written twice, in two repositories: its manifest declares it
# (`connections.exposes[].host`), and charts/cluster's `applicationHosts` consents to it. The
# ownership policy refuses a route to a host the table does not grant, so a host missing here is a
# first deploy that fails at admission and rolls back. This holds the pair for every Application
# whose manifest this tree keeps a copy of (charts/manifest/ci/applications), rendered in each of
# its environments as its deploy renders it, so environment overrides count too.
# outside: the copy is the repository's manifest as of its last alignment; a host added in the
# repository alone is caught by that deploy's admission, not here.
#
#   ./src/scripts/tests/application-hosts.test.sh
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
CHART="$ROOT/src/kubernetes/charts/manifest"
CLUSTER_VALUES="$ROOT/src/kubernetes/charts/cluster/values.yaml"
for tool in helm yq; do command -v "$tool" > /dev/null || { echo "✗ $tool is required"; exit 1; }; done

checks=0
failures=0
check() {
    checks=$((checks + 1))
    if "${@:2}"; then echo "  ✓ $1"; else failures=$((failures + 1)); echo "  ✗ $1"; fi
}

granted() {
    local app="$1" host="$2"
    if yq -e ".applicationHosts[\"$app\"] // [] | contains([\"$host\"])" "$CLUSTER_VALUES" > /dev/null 2>&1; then return 0; fi
    echo "      applicationHosts.$app in charts/cluster/values.yaml does not list $host"
    return 1
}

digest="sha256:$(printf '0%.0s' {1..64})"
echo "application hosts"
for fixture in "$CHART"/ci/applications/*.yaml; do
    app=$(yq -r '.identity.name' "$fixture")
    if [ "$(yq -r '.scope // ""' "$fixture")" = "shared" ]; then
        environments="shared"
    else
        environments=$(yq -r '.environments // {} | keys | .[]' "$fixture")
    fi
    for environment in $environments; do
        if [ "$environment" = "shared" ]; then release="$app"; else release="$app-$environment"; fi
        hosts=$(helm template "$release" "$CHART" -n "$release" -f "$fixture" \
            --set "context.environment=$environment" \
            --set "context.image=registry.internal.jterrazz.com/$app@$digest" \
            | yq -r 'select(.kind == "IngressRoute") | .spec.routes[].match' \
            | sed -n "s/^Host(\`\([^\`]*\)\`).*/\1/p" | sort -u)
        for host in $hosts; do
            check "$release routes $host, which the platform grants $app" granted "$app" "$host"
        done
    done
done

# invariant: the test reads something: a renamed key or an empty render would pass every check above.
check "at least one Application's route was read" test "$checks" -gt 0

echo
if [ "$failures" -gt 0 ]; then echo "✗ $failures of $checks checks failed"; exit 1; fi
echo "✓ $checks checks passed"
