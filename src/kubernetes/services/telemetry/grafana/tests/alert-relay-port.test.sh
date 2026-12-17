#!/bin/bash
# invariant: Grafana's declared connection and the application policy identify the relay.
# Deriving the fixture's name from the webhook would make a nonexistent Service pass.
set -euo pipefail
GRAFANA="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TREE="$(cd "$GRAFANA/../../.." && pwd)"
CHART="$TREE/charts/manifest"
FIXTURE="$CHART/ci/shared-relay-values.yaml"
CONTACT="$GRAFANA/upstream/contact-point-slack.yaml"

connection=$(yq -o=json '.connections.consumes[] | select(has("application"))' "$GRAFANA/manifest.yaml")
app=$(jq -er '.application' <<<"$connection")
APP="$app" yq -e '.applications | has(strenv(APP))' "$TREE/policy/applications.yaml" >/dev/null
namespace=$(yq -r '.application.namespace' "$CHART/files/names.yaml" | sed "s/%s/$app/;s/%s/prod/")
port=$(yq -er '.runtime[].port' "$FIXTURE")
jq -e --argjson port "$port" '.ports | index($port) != null' <<<"$connection" >/dev/null

# invariant: render the shared relay fixture under the registered application's name.
service=$(APP="$app" yq '.identity.name = strenv(APP) | .runtime = {strenv(APP): .runtime[]} | .health.probes = {strenv(APP): .health.probes[]}' "$FIXTURE" |
    helm template "$namespace" "$CHART" -n "$namespace" -f - \
        --set context.environment=prod \
        --set "context.image=registry.internal.jterrazz.com/$app@sha256:0000000000000000000000000000000000000000000000000000000000000000" |
    yq -e -o=json 'select(.kind == "Service")')
jq -e --arg app "$app" --arg ns "$namespace" --argjson port "$port" '
    .metadata.name == $app and (.metadata.namespace // $ns) == $ns and
    any(.spec.ports[]; .port == $port and .targetPort == $port)
' <<<"$service" >/dev/null || {
    echo "No relay Service at $app.$namespace:$port"; exit 1
}

# invariant: the old UID must be removed from existing installations as well.
yq -o=json '.' "$CONTACT" | jq -e --arg url "http://$app.$namespace.svc.cluster.local:$port/grafana" '
    any(.deleteContactPoints[]; .orgId == 1 and .uid == "slack") and
    ([.contactPoints[].name] | sort == ["studio-alerts", "studio-alerts-heartbeat"]) and
    all(.contactPoints[]; (.receivers | length) == 1 and
        .receivers[0].type == "webhook" and .receivers[0].settings.url == $url) and
    (.policies | length) == 1 and .policies[0].receiver == "studio-alerts" and
    all(.policies[0] | .. | objects | select(has("receiver"));
        .receiver == "studio-alerts" or .receiver == "studio-alerts-heartbeat")
' >/dev/null
echo "Only the relay at $app.$namespace:$port receives Grafana notifications"
