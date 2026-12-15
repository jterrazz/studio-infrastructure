#!/bin/bash
# invariant: the MCP door's three files agree with the tree (ADR-038). A server is declared by the
# unit that serves it (`exposes kind: mcp, to: [mcp-gateway]`); the gateway holds it in
# upstream/config.yaml, or in upstream/inactive.yaml while its credential does not exist. A server
# written twice, or in neither, or at another address than its unit's, is how a group silently
# loses a server: failOpen drops a target that answers nothing, and no client sees an error.
# invariant: the identity rules hold: no key hash, a ServiceAccount token judged strictly, each
# client named by the rules a ServiceAccount the manifest renders, and every credential file the
# config reads mounted by the manifest.
#
#   ./src/scripts/tests/mcp-gateway.test.sh
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
SERVICES="$ROOT/src/kubernetes/services"
UNIT="$SERVICES/ai/mcp-gateway"
CONFIG="$UNIT/upstream/config.yaml"
INACTIVE="$UNIT/upstream/inactive.yaml"
MANIFEST="$UNIT/manifest.yaml"
command -v yq > /dev/null || { echo "✗ yq is required"; exit 1; }

checks=0
failures=0
check() {
    checks=$((checks + 1))
    if "${@:2}"; then echo "  ✓ $1"; else failures=$((failures + 1)); echo "  ✗ $1"; fi
}
equals() { [ "$1" = "$2" ] || { echo "      expected: $2"; echo "      actual:   $1"; return 1; }; }
sorted() { tr ' ' '\n' | sed '/^$/d' | LC_ALL=C sort -u | tr '\n' ' ' | sed 's/ $//'; }

# invariant: every server the tree declares to the gateway, as `<capability>/<unit> <host>:<port><path>`,
# the address a target must name: the workload's Service by its full name, the pod port.
declared=""
for manifest in "$SERVICES"/*/*/manifest.yaml; do
    dir=$(dirname "$manifest"); unit=$(basename "$dir"); capability=$(basename "$(dirname "$dir")")
    while IFS=$'\t' read -r workload port path; do
        [ -n "$workload" ] || continue
        [ "$workload" != "-" ] || workload=$(yq -r '.runtime | keys | .[0]' "$manifest")
        [ "$port" != "-" ] || port=$(yq -r ".runtime[\"$workload\"].port" "$manifest")
        declared+="$capability/$unit $workload.platform-$capability.svc.cluster.local:$port$path"$'\n'
    done < <(yq -r '.connections.exposes[]? | select(.kind == "mcp" and ((.to // []) | contains(["mcp-gateway"]))) | [(.workload // "-"), (.port // "-"), (.path // "/")] | @tsv' "$manifest")
done
declared=$(printf '%s' "$declared" | sed '/^$/d' | LC_ALL=C sort)

# invariant: every target the gateway dials inside the cluster, as `<host>:<port><path>`, its query
# string left off (the server's own option, not its address).
active=$(yq -r '.mcp.endpoints[].targets[] | select(.mcp.host | test("\.svc\.cluster\.local$")) | "\(.mcp.host):\(.mcp.port)\(.mcp.path)"' "$CONFIG" | sed 's/?.*$//' | LC_ALL=C sort)
inactive_units=$(yq -r '.servers[] | select(.unit != "external") | .unit' "$INACTIVE" | LC_ALL=C sort -u)

missing=""
while read -r unit address; do
    [ -n "$unit" ] || continue
    if ! grep -qxF "$address" <<< "$active" && ! grep -qxF "$unit" <<< "$inactive_units"; then missing+="$unit ($address) "; fi
done <<< "$declared"
stray=""
while read -r address; do
    [ -n "$address" ] || continue
    grep -qF " $address" <<< "$declared" || stray+="$address "
done <<< "$active"
twice=""
while read -r unit address; do
    [ -n "$unit" ] || continue
    if grep -qxF "$address" <<< "$active" && grep -qxF "$unit" <<< "$inactive_units"; then twice+="$unit "; fi
done <<< "$declared"

echo "mcp gateway (ADR-038)"
check "every server a unit declares to the gateway is a target or waits in inactive.yaml" equals "$missing" ""
check "every target inside the cluster is a server some unit declares, at its Service's full name, port and path" equals "$stray" ""
check "no server is both a target and inactive" equals "$twice" ""
check "every name is one target across the groups and inactive.yaml" equals \
    "$( { yq -r '.mcp.endpoints[].targets[].name' "$CONFIG"; yq -r '.servers[].name' "$INACTIVE"; } | LC_ALL=C sort | uniq -d | tr '\n' ' ')" ""
check "an inactive server's target is named after it, in a group the config serves or inactive.yaml writes" equals \
    "$(yq -r '.servers[] | select(.target.name != .name) | .name' "$INACTIVE")$(
        for group in $(yq -r '.servers[].group' "$INACTIVE" | sort -u); do
            yq -e ".mcp.endpoints[] | select(.path == \"/$group/mcp\")" "$CONFIG" > /dev/null 2>&1 \
                || yq -e ".groups.$group | select(.path == \"/$group/mcp\")" "$INACTIVE" > /dev/null 2>&1 || echo "$group "
        done)" ""
check "an inactive server names its credential: key, Infisical folder, where to create it, its scope" equals \
    "$(yq -r '.servers[] | select((.credential.key // "") == "" or (.credential.folder // "") == "" or (.credential.create // "") == "" or (.credential.scope // "") == "") | .name' "$INACTIVE")" ""

# invariant: the gateway consents to every in-cluster server it dials or will dial.
consumes=$(yq -r '.connections.consumes[] | (.name // .)' "$MANIFEST" | sorted)
wanted=""
while read -r unit address; do
    [ -n "$unit" ] || continue
    grep -qxF "$address" <<< "$active" && wanted+="${unit#*/} "
done <<< "$declared"
lacking=""
for unit in $wanted; do case " $consumes " in *" $unit "*) ;; *) lacking+="$unit ";; esac; done
check "the gateway consumes every unit whose server it dials" equals "$lacking" ""

check "no client is a key: no apiKey policy is left" equals "$(grep -c 'apiKey' "$CONFIG" || true)" "0"
check "a client is a ServiceAccount token, judged strictly, for this audience and the cluster's issuer" equals \
    "$(yq -r '.mcp.policies.jwtAuth | [.mode, (.audiences | join(",")), .issuer] | join(" ")' "$CONFIG")" \
    "strict mcp-gateway https://kubernetes.default.svc.cluster.local"
check "the JWKS is written in the config, one RSA key at least" test \
    "$(yq -r '.mcp.policies.jwtAuth.jwks' "$CONFIG" | yq -p json -r '[.keys[] | select(.kty == "RSA" and .n != "")] | length' 2> /dev/null || echo 0)" -ge 1
check "one dead server leaves its group (failOpen), and a listing is one request (stateless)" equals \
    "$(yq -r '.mcp | [.failureMode, .statefulMode] | join(" ")' "$CONFIG")" "failOpen stateless"
check "every group names who may enter it and what each may call, and serves one server at least" equals \
    "$(yq -r '(.mcp.endpoints[] | select((.targets // []) | length == 0) | .path), (.mcp.endpoints[] | select((.policies.authorization.rules // []) | length == 0 or ((.policies.mcpAuthorization.rules // []) | length == 0)) | .path)' "$CONFIG")$(
        yq -r '.groups[] | select((.policies.authorization.rules // []) | length == 0 or ((.policies.mcpAuthorization.rules // []) | length == 0)) | .path' "$INACTIVE")" ""

clients=$(yq -r '.connections.clients[]' "$MANIFEST" | sorted)
named=$(grep -oE '"mcp-client-[a-z0-9-]+"' "$CONFIG" "$INACTIVE" -h | tr -d '"' | sorted)
check "the clients the rules name are the ServiceAccounts the manifest renders" equals "$named" "$clients"

read_files=$(grep -ohE '/secrets/[A-Z0-9_]+' "$CONFIG" | sorted)
mounted=$(yq -r '.runtime["mcp-gateway"].secretFiles | keys | .[]' "$MANIFEST" | sorted)
check "every file the config reads under /secrets/ is mounted from the unit's secrets" equals "$read_files" "$mounted"

echo "$checks checks, $failures failed"
[ "$failures" = 0 ]
