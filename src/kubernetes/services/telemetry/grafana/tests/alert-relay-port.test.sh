#!/bin/bash
# invariant: every Grafana notification travels to the relay its contact point names; if that URL
# names a port the relay's Service does not serve, every alert is lost and nothing says so (the
# relay logs nothing it never received). The relay runs in production, so its
# Service is <app>.<app>-prod.svc.cluster.local.
# invariant: render ci/shared-relay-values.yaml under the name the contact point dials. Its URL
# must explicitly name the port the workload declares.
#
#   ./src/kubernetes/services/telemetry/grafana/tests/alert-relay-port.test.sh
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../../../.." && pwd)"
CHART="$ROOT/src/kubernetes/charts/manifest"
CONTACT="$ROOT/src/kubernetes/services/telemetry/grafana/upstream/contact-point-slack.yaml"
FIXTURE="$CHART/ci/shared-relay-values.yaml"
for tool in helm yq; do command -v "$tool" > /dev/null || { echo "✗ $tool is required"; exit 1; }; done

checks=0
failures=0
check() {
    checks=$((checks + 1))
    if "${@:2}"; then echo "  ✓ $1"; else failures=$((failures + 1)); echo "  ✗ $1"; fi
}

# outside: a template, not YAML yet: the webhook's in-cluster URL is read as text.
url=$(sed -n 's/^ *url: *\(http:\/\/[^ ]*\.svc\.cluster\.local[^ ]*\)$/\1/p' "$CONTACT" | head -1)
authority=${url#http://}; authority=${authority%%/*}
host=${authority%%:*}
app=${host%%.*}
port=80; case "$authority" in *:*) port=${authority##*:};; esac
pod_port=$(yq -r '.runtime[].port' "$FIXTURE")
# invariant: the synthetic relay, renamed to the app the contact point dials, workload included.
service=$(APP="$app" yq '.identity.name = strenv(APP) | .runtime = {strenv(APP): .runtime[]} | .health.probes = {strenv(APP): .health.probes[]}' "$FIXTURE" \
    | helm template "$app-prod" "$CHART" -n "$app-prod" -f - \
    --set context.environment=prod \
    --set "context.image=registry.internal.jterrazz.com/$app@sha256:0000000000000000000000000000000000000000000000000000000000000000" \
    | APP="$app" yq -r 'select(.kind == "Service" and .metadata.name == strenv(APP)) | .spec.ports[] | "\(.port)->\(.targetPort)"')

served() { case " $(echo "$service" | tr '\n' ' ') " in *" $port->$pod_port "*) return 0;; esac; echo "      the manifest chart serves: $(echo "$service" | tr '\n' ' '); the contact point dials $port"; return 1; }

echo "alert relay port"
check "the contact point dials a production Application by its Service's full name ($host)" test "$host" = "$app.$app-prod.svc.cluster.local"
check "the contact point uses the declared pod port" test "$port" = "$pod_port"
check "the Service the manifest chart renders for $app serves port $port, to the pod's $pod_port" served

echo
if [ "$failures" -gt 0 ]; then echo "✗ $failures of $checks checks failed"; exit 1; fi
echo "✓ $checks checks passed"
