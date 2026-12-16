#!/bin/bash
# invariant: every Grafana notification travels to the relay its contact point names; if that URL
# names a port the relay's Service does not serve, every alert is lost and nothing says so (the
# relay logs nothing it never received). The relay is an Application, `scope: shared`, so its
# Service is <app>.<app>.svc.cluster.local. The URL must be served by the Service the published
# `app` chart rendered (port 80) AND by the one this tree's manifest chart renders for any shared
# Application: the synthetic ci/shared-relay-values.yaml, under the name the contact point dials.
# The relay's own manifest is its repository's, rendered against the pinned chart by its own CI.
# hazard: temporary, with `v1-http` (charts/manifest, workloads.yaml): when the contact point names
# the pod's port, this test still holds and the port-80 half of it can go with `v1-http`.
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

# outside: the published `app` chart (7.1.0, tag pre-restructure) served every application's
# Service on port 80 only, to the container's `http` port.
OLD_PORTS="80"

# outside: a template, not YAML yet: the webhook's in-cluster URL is read as text.
url=$(sed -n 's/^ *url: *\(http:\/\/[^ ]*\.svc\.cluster\.local[^ ]*\)$/\1/p' "$CONTACT" | head -1)
authority=${url#http://}; authority=${authority%%/*}
host=${authority%%:*}
app=${host%%.*}
port=80; case "$authority" in *:*) port=${authority##*:};; esac
pod_port=$(yq -r '.runtime[].port' "$FIXTURE")
# invariant: the synthetic relay, renamed to the app the contact point dials, workload included.
service=$(APP="$app" yq '.identity.name = strenv(APP) | .runtime = {strenv(APP): .runtime[]} | .health.probes = {strenv(APP): .health.probes[]}' "$FIXTURE" \
    | helm template "$app" "$CHART" -n "$app" -f - \
    --set context.environment=shared \
    --set "context.image=registry.internal.jterrazz.com/$app@sha256:0000000000000000000000000000000000000000000000000000000000000000" \
    | APP="$app" yq -r 'select(.kind == "Service" and .metadata.name == strenv(APP)) | .spec.ports[] | "\(.port)->\(.targetPort)"')

served_new() { case " $(echo "$service" | tr '\n' ' ') " in *" $port->$pod_port "*) return 0;; esac; echo "      the manifest chart serves: $(echo "$service" | tr '\n' ' '); the contact point dials $port"; return 1; }
served_old() { case " $OLD_PORTS " in *" $port "*) return 0;; esac; echo "      the app chart served $OLD_PORTS; the contact point dials $port"; return 1; }

echo "alert relay port"
check "the contact point dials a shared Application by its Service's full name ($host)" test "$host" = "$app.$app.svc.cluster.local"
check "the Service the manifest chart renders for $app serves port $port, to the pod's $pod_port" served_new
check "the Service the published app chart rendered served port $port too, so the order of the two steps does not matter" served_old

echo
if [ "$failures" -gt 0 ]; then echo "✗ $failures of $checks checks failed"; exit 1; fi
echo "✓ $checks checks passed"
