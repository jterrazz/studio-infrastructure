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
app=$(jq -er '.application' <<< "$connection")
APP="$app" yq -e '.applications | has(strenv(APP))' "$TREE/policy/applications.yaml" >/dev/null
namespace=$(yq -r '.application.namespace' "$CHART/files/names.yaml" | sed "s/%s/$app/;s/%s/prod/")
port=$(yq -er '.runtime[].port' "$FIXTURE")
jq -e --argjson port "$port" '.ports | index($port) != null' <<< "$connection" >/dev/null

# invariant: render the shared relay fixture under the registered application's name.
service=$(APP="$app" yq '.identity.name = strenv(APP) | .runtime = {strenv(APP): .runtime[]} | .health.probes = {strenv(APP): .health.probes[]}' "$FIXTURE" \
    | helm template "$namespace" "$CHART" -n "$namespace" -f - \
    --set context.environment=prod \
    --set "context.image=registry.internal.jterrazz.com/$app@sha256:0000000000000000000000000000000000000000000000000000000000000000" \
    | yq -e -o=json 'select(.kind == "Service")')
jq -e --arg app "$app" --arg ns "$namespace" --argjson port "$port" '
    .metadata.name == $app and (.metadata.namespace // $ns) == $ns and
    any(.spec.ports[]; .port == $port and .targetPort == $port)
' <<< "$service" >/dev/null || { echo "No relay Service at $app.$namespace:$port"; exit 1; }

# outside: exercise the operator template with the optional Slack webhook present.
sed '/^{{- /d; s/{{ quote . }}/https:\/\/example.invalid/' "$CONTACT" | yq -o=json '.' | \
    jq -e --arg url "http://$app.$namespace.svc.cluster.local:$port/grafana" --arg ns "$namespace" '
    [.contactPoints[] | select(any(.receivers[]; .type == "webhook"))] as $relays |
    [.contactPoints[] | select(any(.receivers[]; .type == "slack")) | .name] as $direct |
    .policies[0] as $policy |
    if any($relays[]; .name == $policy.receiver) and
       all($relays[].receivers[] | select(.type == "webhook"); .settings.url == $url)
    then true else error("Every relay webhook must dial " + $url) end and
    if any($policy.routes[]; .receiver as $r | ($direct | index($r)) != null and
           .object_matchers == [["namespace", "=", $ns]])
    then true else error("Slack must receive alerts for " + $ns) end
' >/dev/null
echo "Grafana calls $app.$namespace:$port and bypasses it for $namespace"
