#!/usr/bin/env bash
# value: what every unit of the tree exposes, as the one file the manifest chart resolves `consumes`
# and `to:` against. Usage: generate.sh [--check]
#
# invariant: generated, never edited: the tree is the source, and `--check` (make check) refuses a
# copy that is behind it. It is a file inside the chart so `helm template`, the unit tests and an
# application's own repository all see what a deploy sees; a `lookup` against the cluster would be
# invisible to every one of them.
# hazard: an application deploys with the published chart: a change here reaches it only once the
# chart's version is bumped and published (charts/manifest/Chart.yaml).
set -euo pipefail
# outside: the Mac still ships Bash 3.2.
if ((BASH_VERSINFO[0] >= 5)); then shopt -s inherit_errexit; fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SERVICES="$ROOT/src/kubernetes/services"
CHART="$ROOT/src/kubernetes/charts/manifest"
CATALOG="$CHART/files/generated/catalog.yaml"

# invariant: the same Record template supplies the package and the API server.
inventory=$(mktemp)
trap 'rm -f "$inventory"' EXIT
find "$SERVICES" -mindepth 3 -maxdepth 3 -name manifest.yaml | LC_ALL=C sort >"$inventory"
render() {
    local manifest capability namespace pattern name
    pattern=$(yq -er '.service.namespace' "$CHART/files/names.yaml")
    while IFS= read -r manifest; do
        capability="$(basename "$(dirname "$(dirname "$manifest")")")"
        namespace="$(yq -r '.runtime.bundled.namespace // ""' "$manifest")"
        if [[ -z $namespace ]]; then
            name=$(basename "$(dirname "$manifest")")
            namespace=${pattern/\%s/$capability}
            namespace=${namespace/\%s/$name}
        fi
        helm template catalog "$CHART" -f "$manifest" --namespace "$namespace" \
            --set "context.capability=$capability" --set context.emit=catalog
    done <"$inventory" |
        yq ea '[select(.kind == "Record")] | sort_by(.metadata.name) | ... comments="" | .. style=""' -
}

HEADER='# invariant: generated from the service manifests by make generate.'
applications="$ROOT/src/kubernetes/policy/applications.yaml"
grants="$CHART/files/generated/grants.yaml"
# invariant: both charts consume the same grants. Refuse an unknown right before rendering.
yq -e '[.applications[].grants[] | select(. != "records" and . != "checked-units" and . != "gateway-mcp")] | length == 0' "$applications" >/dev/null
rights=$(yq '.applications | to_entries | {
  "records": (map(select(.value.grants[] == "records")) | map(.key) | sort | unique),
  "checked-units": (map(select(.value.grants[] == "checked-units")) | map(.key) | sort | unique),
  "gateway-mcp": (map(select(.value.grants[] == "gateway-mcp")) | map(.key) | sort | unique)
}' "$applications")
if [ "${1:-}" = "--check" ]; then
    diff -u "$grants" <(echo "$rights")
else
    mkdir -p "$(dirname "$grants")"
    echo "$rights" >"$grants"
fi

"$ROOT/tools/generate/schemas.sh" "$@"
# hazard: reject an unknown application before changing any generated file.
fresh="$(
    echo "$HEADER"
    render
)"
gateway="$SERVICES/ai/agentgateway"
policy="$gateway/upstream/policy.yaml"
config="$gateway/generated/config.yaml"
inactive=$(yq -o=json '[.servers[].unit]' "$gateway/upstream/inactive.yaml")
apps=$(yq -o=json '.applications | keys' "$applications")
# invariant: Records own local addresses. Policy supplies credentials and complete HTTPS targets.
overrides=$(yq -o=json '.mcp.endpoints[] | select(.path == "/studio/mcp") | .targets' "$policy")
targets=$(printf '%s\n' "$fresh" | yq -o=json '.' | jq -e \
    --argjson overrides "$overrides" \
    --argjson inactive "$inactive" \
    --argjson apps "$apps" '
  (map(.metadata.name) + $apps + ["tailnet","internet","apiserver","applications"]) as $known |
  ([.[].spec.exposes[].to[]] - $known) as $unknown |
  if ($unknown | length) != 0 then error("unknown applications: " + ($unknown | unique | join(", "))) else
  [.[] as $record | $record.spec.exposes[] |
   select(.kind=="mcp" and (.to | index("agentgateway"))) |
   select($inactive | index($record.spec.capability + "/" + $record.metadata.name) | not) |
   {name: $record.metadata.name, mcp: {host: (.address | split(":")[0]), port, path: (.internal | sub("^http://[^/]+";""))}}] |
   if ($overrides | map(.name) | unique | length) != ($overrides | length) then error("duplicate gateway policy") else
   map(. as $unit | . + ([$overrides[] | select(.name == $unit.name) | del(.mcp)][0] // {})) +
   [$overrides[] | select((.mcp.host // .openapi.host) | strings | startswith("https://"))] |
   if ([$overrides[].name] - map(.name) | length) != 0 then error("gateway policy without a target") else . end end |
   if length == 0 or (map(.name) | unique | length) != length then error("empty or duplicate gateway target") else . end end')
generated=$(TARGETS="$targets" yq '(.mcp.endpoints[] | select(.path == "/studio/mcp")).targets = (strenv(TARGETS) | from_json)' "$policy")
# invariant: deployment records and MCP targets use the full render. The package carries
# only the selectors, ports, clients, environment and paths used to resolve connections.
projection=$(printf '%s\n' "$fresh" | yq -o=json '.' | jq -e '
  map({
    metadata: {name: .metadata.name},
    spec: (.spec | {capability, namespace, selector, volumes, volumePaths,
      exposes: [.exposes[] | select(.certificate == null) |
        {name, to, port, selector, env} | with_entries(select(.value != null))]}
      | with_entries(select(.value != null)))
  })' | yq -p=json -o=yaml '.')
fresh="$HEADER
$projection"
if [ "${1:-}" = "--check" ]; then
    diff -u "$CATALOG" <(echo "$fresh")
    diff -u "$config" <(echo "$generated")
    exit 0
fi
mkdir -p "$(dirname "$CATALOG")" "$(dirname "$config")"
echo "$fresh" >"$CATALOG"
echo "$generated" >"$config"
echo "wrote ${CATALOG#"$ROOT"/} and ${config#"$ROOT"/}"
