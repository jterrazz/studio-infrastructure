#!/bin/bash
# invariant: the MCP door's three files agree with the tree (ADR-038). A server is declared by the
# unit that serves it (`exposes kind: mcp, to: [agentgateway]`); the gateway holds it in
# generated/config.yaml, or in upstream/inactive.yaml while its credential does not exist. A server
# written twice, or in neither, or at another address than its unit's, is how a group silently
# loses a server: failOpen drops a target that answers nothing, and no client sees an error.
# invariant: the identity rules hold: no key hash, a ServiceAccount token judged strictly, each
# client named by the rules a ServiceAccount the manifest renders, and every credential file the
# config reads mounted by the manifest.
#
#   ./src/kubernetes/services/ai/agentgateway/tests/config.test.sh
set -euo pipefail
# outside: the Mac still ships Bash 3.2.
if ((BASH_VERSINFO[0] >= 5)); then shopt -s inherit_errexit; fi
UNIT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SERVICES="$(cd "$UNIT/../.." && pwd)"
GRANTS="$SERVICES/../charts/manifest/files/generated/grants.yaml"
CONFIG="$UNIT/generated/config.yaml"
INACTIVE="$UNIT/upstream/inactive.yaml"
MANIFEST="$UNIT/manifest.yaml"
command -v yq >/dev/null || {
    echo "✗ yq is required"; exit 1
}

checks=0
failures=0
check() {
    checks=$((checks + 1))
    if "${@:2}"; then echo "  ✓ $1"; else
        failures=$((failures + 1))
        echo "  ✗ $1"
    fi
}
equals() { [ "$1" = "$2" ] || {
    echo "      expected: $2"
    echo "      actual:   $1"; return 1
}; }
sorted() { tr ' ' '\n' | sed '/^$/d' | LC_ALL=C sort -u | tr '\n' ' ' | sed 's/ $//'; }

# invariant: every server the tree declares to the gateway, as `<capability>/<unit> <host>:<port><path>`,
# the address a target must name: the workload's Service by its full name, the pod port.
declared=""
for manifest in "$SERVICES"/*/*/manifest.yaml; do
    dir=$(dirname "$manifest")
    unit=$(basename "$dir")
    capability=$(basename "$(dirname "$dir")")
    exposed=$(yq -r '.connections.exposes[]? | select(.kind == "mcp" and ((.to // []) | contains(["agentgateway"]))) | [(.workload // "-"), (.port // "-"), (.path // "/")] | @tsv' "$manifest")
    while IFS=$'\t' read -r workload port path; do
        [ -n "$workload" ] || continue
        [ "$workload" != "-" ] || workload=$(yq -r '.runtime | keys | .[0]' "$manifest")
        [ "$port" != "-" ] || port=$(yq -r ".runtime[\"$workload\"].port" "$manifest")
        declared+="$capability/$unit $workload.$capability-$unit.svc.cluster.local:$port$path"$'\n'
    done <<<"$exposed"
done
declared=$(printf '%s' "$declared" | sed '/^$/d' | LC_ALL=C sort)

# invariant: every target the gateway dials inside the cluster, as `<host>:<port><path>`, its query
# string left off (the server's own option, not its address).
active=$(yq -r '.mcp.endpoints[].targets[] | select((.mcp.host // "") | test("\.svc\.cluster\.local$")) | "\(.mcp.host):\(.mcp.port)\(.mcp.path)"' "$CONFIG" | sed 's/?.*$//' | LC_ALL=C sort)
inactive_units=$(yq -r '.servers[] | select(.unit != "external") | .unit' "$INACTIVE" | LC_ALL=C sort -u)

missing=""
while read -r unit address; do
    [ -n "$unit" ] || continue
    if ! grep -qxF "$address" <<<"$active" && ! grep -qxF "$unit" <<<"$inactive_units"; then missing+="$unit ($address) "; fi
done <<<"$declared"
stray=""
while read -r address; do
    [ -n "$address" ] || continue
    grep -qF " $address" <<<"$declared" || stray+="$address "
done <<<"$active"
twice=""
while read -r unit address; do
    [ -n "$unit" ] || continue
    if grep -qxF "$address" <<<"$active" && grep -qxF "$unit" <<<"$inactive_units"; then twice+="$unit "; fi
done <<<"$declared"

echo "mcp gateway (ADR-038)"
check "every server a unit declares to the gateway is a target or waits in inactive.yaml" equals "$missing" ""
check "every target inside the cluster is a server some unit declares, at its Service's full name, port and path" equals "$stray" ""
check "no server is both a target and inactive" equals "$twice" ""
additional=$({
    yq -r '.mcp.endpoints[].targets[].name' "$CONFIG"
    yq -r '.servers[].name' "$INACTIVE"
} | LC_ALL=C sort | uniq -d | tr '\n' ' ')
check "every name is one target across the groups and inactive.yaml" equals \
    "${additional}" ""
observed=$(yq -r '.servers[] | select(.target.name != .name) | .name' "$INACTIVE")
groups=$(yq -r '.servers[].group' "$INACTIVE" | sort -u)
additional=$(
    for group in $groups; do
        yq -e ".mcp.endpoints[] | select(.path == \"/$group/mcp\")" "$CONFIG" >/dev/null 2>&1 ||
            yq -e ".groups.$group | select(.path == \"/$group/mcp\")" "$INACTIVE" >/dev/null 2>&1 || echo "$group "
    done
)
check "an inactive server's target is named after it, in a group the config serves or inactive.yaml writes" equals \
    "${observed}${additional}" ""
observed=$(yq -r '.servers[] | select((.credential.key // "") == "" or (.credential.folder // "") == "" or (.credential.create // "") == "" or (.credential.scope // "") == "") | .name' "$INACTIVE")
check "an inactive server names its credential: key, Infisical folder, where to create it, its scope" equals \
    "${observed}" ""

# invariant: the gateway consents to every in-cluster server it dials or will dial.
consumes=$(yq -r '.connections.consumes[] | (.name // .)' "$MANIFEST" | sorted)
wanted=""
while read -r unit address; do
    [ -n "$unit" ] || continue
    grep -qxF "$address" <<<"$active" && wanted+="${unit#*/} "
done <<<"$declared"
lacking=""
for unit in $wanted; do case " $consumes " in *" $unit "*) ;; *) lacking+="$unit " ;; esac; done
check "the gateway consumes every unit whose server it dials" equals "$lacking" ""

check "no client is a key: no apiKey policy is left" equals "$(grep -c 'apiKey' "$CONFIG" || true)" "0"
observed=$(yq -r '.mcp.policies.jwtAuth | [.mode, (.audiences | join(",")), .issuer] | join(" ")' "$CONFIG")
check "a client is a ServiceAccount token, judged strictly, for its single audience and the cluster's issuer" equals \
    "${observed}" \
    "strict gateway-mcp https://kubernetes.default.svc.cluster.local"
check "the JWKS is written in the config, one RSA key at least" test \
    "$(yq -r '.mcp.policies.jwtAuth.jwks' "$CONFIG" | yq -p json -r '[.keys[] | select(.kty == "RSA" and .n != "")] | length' 2>/dev/null || echo 0)" -ge 1
observed=$(yq -r '.mcp | [.failureMode, .statefulMode] | join(" ")' "$CONFIG")
check "one dead server leaves its group (failOpen), and a listing is one request (stateless)" equals \
    "${observed}" "failOpen stateless"
observed=$(yq -r '(.mcp.endpoints[] | select((.targets // []) | length == 0) | .path), (.mcp.endpoints[] | select((.policies.authorization.rules // []) | length == 0 or ((.policies.mcpAuthorization.rules // []) | length == 0)) | .path)' "$CONFIG")
additional=$(
    yq -r '.groups[] | select((.policies.authorization.rules // []) | length == 0 or ((.policies.mcpAuthorization.rules // []) | length == 0)) | .path' "$INACTIVE"
)
check "every group names who may enter it and what each may call, and serves one server at least" equals \
    "${observed}${additional}" ""

clients=$(yq -r '.connections.clients[]' "$MANIFEST" | sorted)
named=$(grep -oE '"mcp-client-[a-z0-9-]+"' "$CONFIG" "$INACTIVE" -h | tr -d '"' | sorted)
check "the clients the rules name are the ServiceAccounts the manifest renders" equals "$named" "$clients"

# invariant: who enters a group is a namespace and a ServiceAccount, both named in every rule: the
# founder's and the agents' accounts in ai-agentgateway, each granted application in its production namespace, no other pair.
# A rule without its namespace clause admits a same-named account of any namespace.
SA='jwt["kubernetes.io"].serviceaccount.name'
NS='jwt["kubernetes.io"].namespace'
IN_LIST='^jwt\["kubernetes\.io"\]\.namespace == "([a-z0-9-]+)" && jwt\["kubernetes\.io"\]\.serviceaccount\.name in \[("[a-z0-9-]+"(, "[a-z0-9-]+")*)\]$'
entry_rules=$({
    yq -r '.mcp.endpoints[].policies.authorization.rules[].allow' "$CONFIG"
    yq -r '.groups[].policies.authorization.rules[].allow' "$INACTIVE"
})
admitted=""
malformed=""
while IFS= read -r rule; do
    [ -n "$rule" ] || continue
    if [[ "$rule" =~ ^"$NS"\ ==\ \"([a-z0-9-]+)\"\ \&\&\ "$SA"\ ==\ \"([a-z0-9-]+)\"$ ]]; then
        admitted+="${BASH_REMATCH[1]}/${BASH_REMATCH[2]} "
    elif [[ "$rule" =~ $IN_LIST ]]; then
        ns="${BASH_REMATCH[1]}"
        for name in $(tr ',' ' ' <<<"${BASH_REMATCH[2]}" | tr -d '"'); do admitted+="$ns/$name "; done
    else
        malformed+="[$rule] "
    fi
done <<<"$entry_rules"
check "every entry rule names one namespace and its ServiceAccounts, nothing else" equals "$malformed" ""
reader=$(yq -er '."checked-units" | select(length == 1) | .[0]' "$GRANTS")
clients=$(yq -er '."gateway-mcp"[]' "$GRANTS" | sorted)
audiences=$(sorted <<<"$reader studio-os")
admissions=$(yq -r '.connections.exposes[] | select(.name == "studio").to[]' "$MANIFEST" | sorted)
check "only the prober and studio-os receive the gateway audience" equals "$clients" "$audiences"
check "the Studio endpoint admits precisely those production applications" equals "$admissions" "$clients"
accounts=$(yq -er '.connections.clients[]' "$MANIFEST" | sorted)
expected_pairs=""
for app in $clients; do expected_pairs+="$app-prod/$app "; done
for client in $accounts; do expected_pairs+="ai-agentgateway/$client "; done
expected=$(sorted <<<"$expected_pairs")
observed=$(sorted <<<"$admitted")
check "the accounts admitted are the manifest's clients in ai-agentgateway and the granted production accounts" equals \
    "${observed}" "${expected}"

# invariant: what a client may call opens with who it is, and the agents' tools are an allow-list:
# a tool a new server version adds, or a variant of a name, is refused until it is written. The
# prober lists alone. No rule is a bare `true`.
call_rules=$({
    yq -r '.mcp.endpoints[].policies.mcpAuthorization.rules[].allow' "$CONFIG"
    yq -r '.groups[].policies.mcpAuthorization.rules[].allow' "$INACTIVE"
    yq -r '.servers[].rules[]?' "$INACTIVE"
})
anonymous=""
denying=""
prober=""
while IFS= read -r rule; do
    [ -n "$rule" ] || continue
    if [[ "$rule" =~ ^"$SA"\ ==\ \"([a-z0-9-]+)\"( \&\& .+)?$ ]]; then
        who="${BASH_REMATCH[1]}"
        case " $accounts $clients " in *" $who "*) ;; *) anonymous+="[$rule] " ;; esac
        [ "$who" != "$reader" ] || [ "$rule" = "$SA == \"$reader\" && mcp.methodName == \"tools/list\"" ] || prober+="[$rule] "
    else
        anonymous+="[$rule] "
    fi
    case "$rule" in *'!('* | *'!='*) denying+="[$rule] " ;; esac
done <<<"$call_rules"
check "every call rule opens with a client the manifest renders or a granted application" equals "$anonymous" ""
check "no call rule is a deny-list (no negation): a new tool is refused until named" equals "$denying" ""
check "the prober's rule is tools/list alone" equals "$prober" ""
expected_os=$(cat <<'RULES'
jwt["kubernetes.io"].serviceaccount.name == "studio-os" && mcp.tool.target == "kaneo" && mcp.tool.name in ["list_workspaces", "list_projects", "list_tasks", "get_task_relations", "list_task_comments", "create_task", "create_task_relation", "update_task_status", "create_task_comment"]
jwt["kubernetes.io"].serviceaccount.name == "studio-os" && mcp.tool.target == "paperclip" && mcp.tool.name in ["paperclip_connection", "paperclip_pending_approvals", "paperclip_search_tasks", "paperclip_read_task", "paperclip_list_agents", "paperclip_list_projects"]
RULES
)
check "studio-os has only the reviewed reads and the three Kaneo writes" equals \
    "$(grep -F '"studio-os"' <<<"$call_rules" || true)" "$expected_os"
# invariant: a plain HTTP route never widens in silence. It waits in inactive.yaml or serves from
# config.yaml, whole, with the one rule reviewed for it here and the clients' own token policy.
served=$(yq -o=json '[.routes[] | select(.name != "health")]' "$CONFIG")
waiting=$(yq -o=json '[.routes[].route]' "$INACTIVE")
proxied=$(jq -s 'add | sort_by(.name)' <<<"$served$waiting")
observed=$(jq -r '[.[].name] | join(" ")' <<<"$proxied")
check "each reviewed route is active or waiting, never both, and no other exists" equals \
    "$observed" "gitguardian-incidents github-rest signews-articles"
route=$(jq '[.[] | select(.name == "github-rest")]' <<<"$proxied")
expected_github=$(cat <<'RULE'
jwt["kubernetes.io"].namespace == "studio-os-prod" && jwt["kubernetes.io"].serviceaccount.name == "studio-os" && request.method == "GET" && request.path.matches("^/github/(advisories|repos/jterrazz/[A-Za-z0-9_-][A-Za-z0-9._-]*/(actions/runs(/[0-9]+(/jobs)?)?|actions/workflows/[A-Za-z0-9_-][A-Za-z0-9._-]*/runs|actions/jobs/[0-9]+|deployments(/[0-9]+(/statuses)?)?|commits(/[A-Za-z0-9_-][A-Za-z0-9._-]*(/pulls)?)?|dependabot/alerts|git/trees/HEAD|contents/([A-Za-z0-9_-][A-Za-z0-9._-]*/)*bun[.]lock))$$")
RULE
)
observed=$(jq -r '.[].policies.authorization.rules[] | to_entries[] | select(.key == "allow").value' <<<"$route")
check "github-rest admits studio-os alone, for the reviewed GET paths" equals \
    "$observed" "$expected_github"
observed=$(jq -r '.[] | [.policies.backendAuth.key.file, (.backends[] | .host, (.policies.backendTLS | tojson))] | join(" ")' <<<"$route")
check "github-rest sends its own read token to GitHub over TLS, nowhere else" equals \
    "$observed" "/secrets/GITHUB_READ_TOKEN api.github.com:443 {}"
route=$(jq -c '.[] | select(.name == "gitguardian-incidents")' <<<"$proxied")
expected_gitguardian='jwt["kubernetes.io"].namespace == "studio-os-prod" && jwt["kubernetes.io"].serviceaccount.name == "studio-os" && ((request.method == "GET" && request.path.matches("^/gitguardian/v1/incidents/secrets(/[0-9]+(/notes)?)?$$")) || (request.method == "POST" && request.path.matches("^/gitguardian/v1/(scan|incidents/secrets/[0-9]+/(resolve|ignore|reopen|notes))$$")))'
observed=$(jq -r '.policies.authorization.rules[] | to_entries[] | select(.key == "allow").value' <<<"$route")
check "gitguardian-incidents admits studio-os alone, for the reviewed reads and writes" equals \
    "$observed" "$expected_gitguardian"
observed=$(jq -r '[(.policies.backendAuth.key | .value.file, (.location | tojson)), .policies.urlRewrite.authority.full, (.backends[] | .host, (.policies.backendTLS | tojson))] | join(" ")' <<<"$route")
check "gitguardian-incidents sends its own token to GitGuardian over TLS, nowhere else" equals \
    "$observed" '/secrets/GITGUARDIAN_TOKEN {"header":{"name":"authorization","prefix":"Token "}} api.gitguardian.com api.gitguardian.com:443 {}'
route=$(jq -c '.[] | select(.name == "signews-articles")' <<<"$proxied")
expected_signews='jwt["kubernetes.io"].namespace == "studio-os-prod" && jwt["kubernetes.io"].serviceaccount.name == "studio-os" && request.method == "GET" && request.path == "/signews/articles"'
observed=$(jq -r '.policies.authorization.rules[] | to_entries[] | select(.key == "allow").value' <<<"$route")
check "signews-articles admits studio-os alone, for GET on one path" equals "$observed" "$expected_signews"
observed=$(jq -r '[(.policies | has("backendAuth")), (.policies.requestHeaderModifier.remove | index("Authorization") != null), .policies.urlRewrite.authority.full, .policies.urlRewrite.path.prefix, (.backends[] | .host, (.policies.backendTLS | tojson))] | join(" ")' <<<"$route")
check "signews-articles sends no credential, over TLS, to the public API alone" equals \
    "$observed" "false true signews.jterrazz.com /api signews.jterrazz.com:443 {}"
door=$(yq -o=json '.mcp.policies.jwtAuth' "$CONFIG")
observed=$(jq -c --argjson door "$door" '[.[] | select(.policies.jwtAuth != $door) | .name]' <<<"$served")
check "an active route judges the same tokens as the MCP door" equals "$observed" "[]"
observed=$(yq -r '.routes[] | select((.credential.key // "") == "" or (.credential.folder // "") == "" or (.credential.create // "") == "" or (.credential.scope // "") == "") | .route.name' "$INACTIVE")
check "a waiting route names its credential: key, Infisical folder, where to create it, its scope" equals \
    "$observed" ""
check "only the Studio group admits the production OS account" equals \
    "$(grep -F '"studio-os"' <<<"$entry_rules" || true)" \
    "$(yq -r '.mcp.endpoints[] | select(.path == "/studio/mcp").policies.authorization.rules[].allow' "$CONFIG" | grep -F '"studio-os"' || true)"
openknowledge_rules=$(yq -r '.mcp.endpoints[].policies.mcpAuthorization.rules[].allow' "$CONFIG" | grep -F 'mcp.tool.target == "openknowledge"' | grep -F 'mcp-client-agents' || true)
check "agents get exactly the five approved OpenKnowledge 1.0.1 tools" equals "$openknowledge_rules" \
    "$SA"' == "mcp-client-agents" && mcp.tool.target == "openknowledge" && mcp.tool.name in ["exec", "properties", "search", "read_asset", "links"]'

kaneo_rules=$(grep -F 'mcp.tool.target == "kaneo"' <<<"$call_rules" | grep -F mcp-client-agents || true)
check "agents get only the approved Kaneo reads and task writes" equals "$kaneo_rules" \
    'jwt["kubernetes.io"].serviceaccount.name == "mcp-client-agents" && mcp.tool.target == "kaneo" && mcp.tool.name in ["list_workspaces", "list_projects", "get_project", "list_project_columns", "list_tasks", "get_task", "get_task_by_ticket_id", "list_task_comments", "get_task_relations", "list_task_activity", "search", "create_task", "update_task", "update_task_status"]'

check "openpanel grants agents exactly the reviewed tools" equals \
    "$(grep -F 'mcp.tool.target == "openpanel"' <<<"$call_rules" || true)" \
    'jwt["kubernetes.io"].serviceaccount.name == "mcp-client-agents" && mcp.tool.target == "openpanel" && mcp.tool.name in ["list_projects", "list_dashboards", "list_reports", "get_report_data", "list_event_names", "get_analytics_overview", "get_rolling_active_users", "get_top_pages", "get_page_performance", "get_page_conversions", "get_entry_exit_pages", "get_top_referrers", "get_country_breakdown", "get_device_breakdown", "get_funnel", "get_retention_cohort", "get_weekly_retention_series", "get_user_last_seen_distribution", "get_user_flow"]'
check "betterstack grants agents exactly the reviewed tools" equals \
    "$(grep -F 'mcp.tool.target == "betterstack"' <<<"$call_rules" | grep -F mcp-client-agents || true)" \
    'jwt["kubernetes.io"].serviceaccount.name == "mcp-client-agents" && mcp.tool.target == "betterstack" && mcp.tool.name in ["incidents", "incident", "incident_timeline", "monitors", "monitor", "heartbeats", "acknowledge_incident", "resolve_incident"]'
check "cloudflare grants agents exactly the reviewed tools" equals \
    "$(grep -F 'mcp.tool.target == "cloudflare"' <<<"$call_rules" | grep -F mcp-client-agents || true)" \
    'jwt["kubernetes.io"].serviceaccount.name == "mcp-client-agents" && mcp.tool.target == "cloudflare" && mcp.tool.name in ["search", "execute"]'
check "paperclip grants agents exactly the reviewed tools" equals \
    "$(grep -F 'mcp.tool.target == "paperclip"' <<<"$call_rules" | grep -F mcp-client-agents || true)" \
    'jwt["kubernetes.io"].serviceaccount.name == "mcp-client-agents" && mcp.tool.target == "paperclip" && mcp.tool.name in ["paperclip_search_tasks", "paperclip_read_task", "paperclip_list_agents", "paperclip_add_comment"]'

# invariant: a probe must identify a permitted tool from its own target.
for server in openpanel betterstack cloudflare paperclip kaneo; do
    entry=$(yq -o=json ".mcp.endpoints[].targets[] | select(.name == \"$server\")" "$CONFIG")
    bearer="/secrets/$(tr '[:lower:]' '[:upper:]' <<<"$server")_MCP_TOKEN"
    if [ "$server" = paperclip ]; then bearer=/run/paperclip/access-token; fi
    actual=$(jq -r '.policies.backendAuth.key.file' <<<"$entry")
    check "$server uses its own gateway bearer" equals "$actual" "$bearer"
    case "$server" in
        kaneo) probe=get_task ;;
        openpanel) probe=get_analytics_overview ;;
        betterstack) probe=monitors ;;
        cloudflare) probe=search ;;
        paperclip) probe=paperclip_read_task ;;
    esac
    expected=$(grep -F "mcp.tool.target == \"$server\"" <<<"$call_rules")
    check "$server has a visible probe tool" grep -qF "\"$probe\"" <<<"$expected"
done

# invariant: no generic discovery, feedback or indirect tool dispatcher on either remote.
for server in betterstack betterstack-comments cloudflare; do
    reads=$(grep -F "mcp.tool.target == \"$server\"" <<<"$call_rules")
    founder=$(grep -F mcp-client-founder <<<"$reads")
    agents=$(grep -F mcp-client-agents <<<"$reads")
    check "$server gives both clients the same remote tools" equals "$founder" "${agents/mcp-client-agents/mcp-client-founder}"
done

observed=$(yq -r '.mcp.endpoints[].targets[] | select(.openapi) | [.name, .openapi.host, .openapi.schema.file, .policies.backendAuth.key.file] | join(" ")' "$CONFIG")
check "only the incident API receives the comment credential" equals "$observed" \
    "betterstack-comments https://incidents.betterstack.com /app/comment.json /secrets/BETTERSTACK_MCP_TOKEN"
observed=$(jq -r '.paths | to_entries[] | .key as $path | .value | to_entries[] | [$path, .key, .value.operationId] | join(" ")' "$UNIT/upstream/comment.json")
check "one fixed comment operation, no other write" equals "$observed" \
    "/api/v2/incidents/{incident_id}/comments post create_incident_comment"
observed=$(yq -r '.mcp.endpoints[].targets[] | select(.name == "paperclip") | .policies.requestHeaderModifier.set | [."X-Forwarded-Host", .Origin] | join(" ")' "$CONFIG")
check "Paperclip receives its own hostname and origin" equals "$observed" \
    "paperclip.internal.jterrazz.com https://paperclip.internal.jterrazz.com"

remote=$(yq -r '.mcp.endpoints[].targets[] | select((.mcp.host // "") | test("^https://")) | .mcp.host' "$CONFIG" | sorted)
check "only the reviewed endpoints receive gateway credentials" equals "$remote" \
    "https://mcp.betterstack.com/ https://mcp.cloudflare.com/mcp"
check "remote servers have internet egress" grep -qw internet <<<"$consumes"

read_files=$(grep -ohE '/secrets/[A-Z0-9_]+' "$CONFIG" | sorted)
mounted=$(yq -r '.runtime["agentgateway"].secretFiles | keys | .[]' "$MANIFEST" | sorted)
check "every file the config reads under /secrets/ is mounted from the unit's secrets" equals "$read_files" "$mounted"

targets=$(yq -r '.mcp.endpoints[].targets[].name' "$CONFIG" | sorted)
probes=$(yq -r '.health.checks[] | select(.name == "studio-tools") | .mcp.requiredTools[]' "$MANIFEST")
observed=$(cut -d_ -f1 <<<"$probes" | sorted)
check "one authenticated listing covers every active server" equals "$observed" "$targets"
observed=$(yq -r '.runtime.agentgateway.strategy' "$MANIFEST")
check "the existing reader keeps its rolling strategy" equals "$observed" "RollingUpdate"
observed=$(yq -r '.runtime.agentgateway.mounts | keys | .[]' "$MANIFEST")
check "the gateway never mounts the refresh state" equals "$observed" "access"
observed=$(yq -r '.runtime | to_entries[] | select(.value.secretFiles[] == "PAPERCLIP_MCP_OAUTH_JSON") | .key' "$MANIFEST")
check "only the renewer receives the grant" equals "$observed" "renew"
python3 "$UNIT/tests/renew_test.py"

echo "$checks checks, $failures failed"
[ "$failures" = 0 ]
