#!/bin/bash
# value: what a change to the tree does to what the cluster runs, without a cluster: renders every
# platform release at a git ref and in the working tree, reduces both to what matters (per volume
# its host path; per workload its image, ports, env, secret keys and the Infisical folder they
# come from, volumes, probes, routes and NetworkPolicy peers; per Service its name and ports; per
# route its host, path, entrypoint and backend), and prints the difference. It reads git and the
# chart repositories, and writes nothing.
#
#   ./src/scripts/render-diff.sh                              # against the tag pre-restructure
#   ./src/scripts/render-diff.sh v1.2.0                       # against another ref
#   ./src/scripts/render-diff.sh REF --applications DIR       # also the applications, see below
#   ./src/scripts/render-diff.sh REF --keep DIR               # keep both reduced forms in DIR
#
# --applications DIR: DIR holds v1 `application.yaml` files, one per application, named
# <app>.yaml, as each repository had it at REF. One that has a manifest under
# charts/manifest/ci/applications is compared with it, environment by environment, REF's app chart
# against the working tree's manifest chart. One that has none became a Service of the tree
# (RENAMES), and joins REF's side of the tree.
#
# invariant: the first section is the one that addresses live data: every PersistentVolume, its
# host path, size and reclaim policy. A line that differs there is a volume that starts empty.
# hazard: an object is matched by namespace and name; NAMESPACES and RENAMES below are the whole
# list of what moved, applied to REF's side so only real differences show.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/common.sh"

REF="pre-restructure"
APPLICATIONS=""
KEEP=""
while [ $# -gt 0 ]; do
    case "$1" in
        --applications) APPLICATIONS="${2:?--applications needs a directory}"; shift 2 ;;
        --keep) KEEP="${2:?--keep needs a directory}"; shift 2 ;;
        -*) error "Usage: $0 [REF] [--applications DIR] [--keep DIR]"; exit 1 ;;
        *) REF="$1"; shift ;;
    esac
done

# value: old workload or Service name -> new, and old namespace -> new.
RENAMES='{"registry": "zot", "agentgateway": "mcp-gateway", "studio-intelligence": "cli-proxy-api"}'
NAMESPACES='{"platform-planning": "platform-workspace", "platform-agents": "platform-ai", "openknowledge": "platform-workspace", "studio-intelligence": "platform-ai"}'
FIXTURES="$PROJECT_DIR/src/kubernetes/charts/manifest/ci/applications"

for tool in helmfile helm yq jq; do
    command -v "$tool" >/dev/null 2>&1 || { error "$tool is not installed"; exit 1; }
done

WORK="$(mktemp -d)"
cleanup() {
    git -C "$PROJECT_DIR" worktree remove --force "$WORK/old-tree" >/dev/null 2>&1 || true
    rm -rf "$WORK"
}
trap cleanup EXIT

export NODE_NAME="${NODE_NAME:-studio-infrastructure}"
# invariant: a render needs no real password.
export GRAFANA_ADMIN_PASSWORD="${GRAFANA_ADMIN_PASSWORD:-render-placeholder}"

# invariant: every object of every release of one tree, one JSON document per line, each carrying the
# namespace its release installs into (a template rarely writes it).
render_tree() {
    local tree="$1" out="$2" release namespace
    helmfile --file "$tree/src/kubernetes/helmfile.yaml.gotmpl" template --skip-tests \
        --output-dir "$out" --output-dir-template '{{ .OutputDir }}/{{ .Release.Namespace }}--{{ .Release.Name }}' \
        >/dev/null 2>"$out.log" || { cat "$out.log" >&2; error "helmfile template failed in $tree"; exit 1; }
    for release in "$out"/*/; do
        namespace="$(basename "$release")"
        namespace="${namespace%%--*}"
        objects "$namespace" "$release"
    done
}

objects() {
    local namespace="$1" dir="$2"
    find "$dir" -name '*.yaml' -print0 | LC_ALL=C sort -z \
        | NAMESPACE="$namespace" xargs -0 yq ea -o=json -I=0 \
            'select(. != null and has("kind")) | .metadata.namespace = (.metadata.namespace // strenv(NAMESPACE))'
}

# invariant: the environments an application file declares: its `environments` keys, or `shared`.
environments() {
    if [ "$(yq '.scope // ""' "$1")" = shared ]; then
        echo shared
    else
        yq '.environments | keys | .[]' "$1"
    fi
}

# invariant: one v1 application.yaml, every environment, with REF's app chart.
render_old_application() {
    local application="$1" out="$2" name environment instance
    name="$(yq '.metadata.name' "$application")"
    helm dependency build "$WORK/old-tree/src/kubernetes/charts/app" >/dev/null 2>&1 || true
    for environment in $(environments "$application"); do
        instance="$name-$environment"
        [ "$environment" = shared ] && instance="$name"
        mkdir -p "$out/$instance"
        helm template "$instance" "$WORK/old-tree/src/kubernetes/charts/app" --namespace "$instance" -f "$application" \
            --set "environment=$environment" --set "meta.repository=jterrazz/$name" \
            --set "spec.image=registry.internal.jterrazz.com/$name@sha256:built-by-its-own-ci" \
            > "$out/$instance/all.yaml"
        objects "$instance" "$out/$instance"
    done
}

# invariant: one v2 manifest.yaml, every environment, with the working tree's manifest chart.
render_new_application() {
    local manifest="$1" out="$2" name environment instance
    name="$(yq '.identity.name' "$manifest")"
    for environment in $(environments "$manifest"); do
        instance="$name-$environment"
        [ "$environment" = shared ] && instance="$name"
        mkdir -p "$out/$instance"
        helm template "$instance" "$PROJECT_DIR/src/kubernetes/charts/manifest" --namespace "$instance" -f "$manifest" \
            --set "context.environment=$environment" --set "context.repository=jterrazz/$name" \
            --set "context.image=registry.internal.jterrazz.com/$name@sha256:built-by-its-own-ci" \
            > "$out/$instance/all.yaml"
        objects "$instance" "$out/$instance"
    done
}

# shellcheck disable=SC2016 # jq's variables, not the shell's
SUMMARY='
def moved: $namespaces[.] // .;
def renamed: $renames[.] // .;
def matches($selector; $labels):
  (($selector.matchLabels // {}) | to_entries | all(.[]; $labels[.key] == .value))
  and (($selector.matchExpressions // []) | all(.[]; .operator == "In" and (.values | index($labels[.key] // "") != null)));
def labels: to_entries | map(.key + "=" + (if .key == "kubernetes.io/metadata.name" then (.value | moved) else .value end)) | join(",");
# invariant: a selector prints its expressions too: one of matchExpressions alone is not "any".
def expressions: map(.key + " " + (.operator | ascii_downcase) + " (" + ((.values // []) | join(",")) + ")") | join(",");
def selector($any; $prefix):
  if ((.matchLabels // {}) == {}) and ((.matchExpressions // []) == []) then $any
  else $prefix + ([(.matchLabels // {} | select(. != {}) | labels), (.matchExpressions // [] | select(. != []) | expressions)] | join(",")) end;
def peer:
  if has("ipBlock") then "ip " + .ipBlock.cidr + (if .ipBlock.except then " except " + (.ipBlock.except | join(",")) else "" end)
  else ([(.namespaceSelector // null | if . == null then "same namespace" else selector("any namespace"; "ns ") end),
         (.podSelector // null | if . == null then empty else selector("any pod"; "pod ") end)] | join(" / "))
  end;
def ports: if (.ports // []) == [] then "all ports" else (.ports | map((.port | tostring) + (if (.protocol // "TCP") != "TCP" then "/" + .protocol else "" end)) | sort | join(",")) end;
def probe: if . == null then "none" elif .httpGet then "http " + (.httpGet.path // "/") + " :" + (.httpGet.port | tostring) elif .tcpSocket then "tcp :" + (.tcpSocket.port | tostring) elif .exec then "exec " + (.exec.command | join(" ")) else "other" end;
def scope: .spec.authentication.universalAuth.secretsScope | .projectSlug + " / " + .envSlug + " / " + .secretsPath;
def managed: (.spec.managedKubeSecretReferences // [.spec.managedSecretReference] | map(select(. != null)));

map(.metadata.namespace |= moved) as $all
| ($all | map(select(.kind == "PersistentVolume"))) as $volumes
| ($all | map(select(.kind == "PersistentVolumeClaim"))) as $claims
| ($all | map(select(.kind == "NetworkPolicy"))) as $policies
| ($all | map(select(.kind == "IngressRoute"))) as $routes
| ($all | map(select(.kind == "Service"))) as $services
| ($all | map(select(.kind == "InfisicalSecret"))) as $synced
| {
    volumes: ($volumes | map({key: .metadata.name, value: [
        "host path  " + (.spec.hostPath.path // "none"),
        "size       " + .spec.capacity.storage,
        "reclaim    " + .spec.persistentVolumeReclaimPolicy,
        "bound by   " + (. as $pv | [$claims[] | select(.spec.volumeName == $pv.metadata.name) | .metadata.namespace + "/" + .metadata.name] | join(", "))
      ]}) | from_entries),
    services: ($services | map({key: (.metadata.namespace + "/" + (.metadata.name | renamed)), value: [
        "ports      " + (.spec.ports | map((.port | tostring) + "->" + (.targetPort | tostring)) | join(","))
      ]}) | from_entries),
    routes: ($routes | map(. as $route | .spec.routes[] | {
        key: ((.match // "") + " on " + ($route.spec.entryPoints | join(","))),
        value: [
          "backend    " + ((.services // []) | map($route.metadata.namespace + "/" + (.name | renamed) + ":" + (.port | tostring)) | join(", ")),
          "middleware " + ((.middlewares // []) | map(.name) | join(", ")),
          "smoke      " + ($route.metadata.annotations // {} | to_entries | map(select(.key | test("smoke"))) | map((.key | split("/")[1]) + "=" + .value) | sort | join(" ")),
          "public dns " + (($route.metadata.annotations // {})["external-dns.alpha.kubernetes.io/target"] // "none")
        ]}) | from_entries),
    certificates: ($all | map(select(.kind == "Certificate")) | map({key: (.metadata.namespace + "/" + .metadata.name), value: ["names      " + (.spec.dnsNames | join(", ")), "secret     " + .spec.secretName]}) | from_entries),
    secrets: ($synced | map(. as $cr | managed[] | {key: ($cr.metadata.namespace + "/" + .secretName), value: [
        "folder     " + ($cr | scope),
        "type       " + (.secretType // "Opaque"),
        "keys       " + ((.template.data // {}) | keys | if . == [] then "(every key of the folder)" else join(",") end)
      ]}) | from_entries),
    workloads: ($all | map(select(.kind == "Deployment" or .kind == "StatefulSet" or .kind == "DaemonSet" or .kind == "CronJob"))
      | map(. as $w
        | (if .kind == "CronJob" then .spec.jobTemplate.spec.template else .spec.template end) as $pod
        | ($pod.metadata.labels // {}) as $labels
        | .metadata.namespace as $ns
        | (($pod.spec.initContainers // []) + $pod.spec.containers) as $containers
        | ([$services[] | select(.metadata.namespace == $ns and (.spec.selector // {}) != {} and matches({matchLabels: .spec.selector}; $labels))]) as $own
        | ([$pod.spec.containers[0].env[]? | .valueFrom.secretKeyRef.name // empty] + [$pod.spec.containers[0].envFrom[]? | .secretRef.name // empty] + [$pod.spec.volumes[]? | .secret.secretName // empty] | unique) as $read
        | {key: ($ns + "/" + (.metadata.name | renamed)), value: (
            ["kind       " + .kind + (if .spec.strategy.type then " (" + .spec.strategy.type + ")" else "" end) + (if .spec.schedule then " (" + .spec.schedule + ")" else "" end),
             "host net   " + ($pod.spec.hostNetwork // false | tostring),
             "run as     " + ([$pod.spec.securityContext.runAsUser, ($pod.spec.containers[0].securityContext.runAsUser)] | map(select(. != null) | tostring) | join(" / "))]
            + ($containers | map("image      " + (.name | renamed) + " = " + .image))
            + ($containers | map(select(.command or .args) | "command    " + (.name | renamed) + " = " + (((.command // []) + (.args // [])) | map(gsub("\n"; "\\n")) | join(" "))))
            + ["ports      " + ([$pod.spec.containers[].ports[]?.containerPort] | map(tostring) | join(","))]
            + ["service    " + ($own | map((.metadata.name | renamed) + " " + (.spec.ports | map((.port | tostring) + "->" + (.targetPort | tostring)) | join(","))) | join("; "))]
            + ($pod.spec.containers[0] | ["probes     ready: " + (.readinessProbe | probe) + "; alive: " + (.livenessProbe | probe) + "; startup: " + (.startupProbe | probe)])
            + ["resources  " + ($pod.spec.containers[0].resources | tojson)]
            + ([$pod.spec.containers[0].env[]? | select(has("valueFrom") | not) | "env        " + .name + "=" + (.value // "" | tostring)] | sort)
            + ([$pod.spec.containers[0].env[]? | select(.valueFrom.secretKeyRef) | "secret env " + .name + " <- key " + .valueFrom.secretKeyRef.key] | sort)
            + ([$pod.spec.containers[0].envFrom[]? | "env from   " + ((.secretRef.name // .configMapRef.name) // "")] | sort)
            + ([$pod.spec.volumes[]? | select(.secret) | . as $volume
                | ([$pod.spec.containers[0].volumeMounts[]? | select(.name == $volume.name) | .mountPath] | join(",")) as $at
                | "secret dir " + $at + " <- keys " + (($volume.secret.items // []) | map(.key) | sort | join(",") | if . == "" then "(every key of the Secret)" else . end)] | sort)
            + ([$read[] | . as $name | ([$synced[] | select(.metadata.namespace == $ns) | select(managed | any(.secretName == $name)) | scope] | first) as $folder
                | "secrets at " + (if $folder then $folder else "a Secret the deploy writes (" + $name + ")" end)] | unique)
            + ([$pod.spec.containers[0].volumeMounts[]? | . as $mount | select([$pod.spec.volumes[]? | select(.name == $mount.name) | has("persistentVolumeClaim") or has("configMap")] | any)
                | "mount      " + .mountPath + (if .subPath then " (one file)" else "" end)] | sort)
            + ([$pod.spec.volumes[]? | select(.persistentVolumeClaim) | . as $volume | .persistentVolumeClaim.claimName as $claim
                | ([$claims[] | select(.metadata.namespace == $ns and .metadata.name == $claim) | .spec.volumeName] | first // "") as $pv
                | ([$pod.spec.containers[0].volumeMounts[]? | select(.name == $volume.name) | .mountPath] | join(",")) as $at
                | "volume     " + $at + " <- claim " + $claim + " <- " + (([$volumes[] | select(.metadata.name == $pv) | .spec.hostPath.path] | first) // "NO VOLUME IN THIS RENDER")] | sort)
            + ([$pod.spec.volumes[]? | select(.hostPath) | "host mount " + .hostPath.path] | sort)
            + ([$routes[] | select(.metadata.namespace == $ns) | . as $route | .spec.routes[] | select([.services[]?.name] | any(. as $name | $own | any(.metadata.name == $name)))
                | "route      " + .match + " on " + ($route.spec.entryPoints | join(","))] | sort)
            + ([$policies[] | select(.metadata.namespace == $ns and matches(.spec.podSelector; $labels)) | . as $policy
                | ((.spec.ingress // [])[] | . as $rule | (.from // [{"any": true}])[] | "ingress    " + (if has("any") then "anyone" else peer end) + " -> " + ($rule | ports)),
                  ((.spec.egress // [])[] | . as $rule | (.to // [{"any": true}])[] | "egress     " + (if has("any") then "anywhere" else peer end) + " : " + ($rule | ports)),
                  "policy     [" + (.spec.policyTypes | join(",")) + "]"] | unique)
          )}) | from_entries)
  }
'

# invariant: the reduced form of a render, as text: one block per volume, Service, route, certificate,
# synced Secret and workload. $1: the renames, $2: the namespaces that moved.
summarize() {
    # shellcheck disable=SC2016 # jq's variables, not the shell's
    jq -s -r --argjson renames "$1" --argjson namespaces "$2" "$SUMMARY"'
      | to_entries[] | .key as $section | .value | to_entries | sort_by(.key)[]
      | "## " + $section + " " + .key, (.value[] | "   " + .), ""'
}

# invariant: one block per object: identical, added, removed, or its own diff. $1 old, $2 new.
compare() {
    local header old new changed=0
    blocks() { awk -v want="$2" '/^## / { on = ($0 == want) } on && !/^## / && NF' "$1"; }
    while IFS= read -r header; do
        old="$(blocks "$1" "$header")"
        new="$(blocks "$2" "$header")"
        if [ "$old" = "$new" ]; then
            echo "= ${header#\#\# }"
        elif [ -z "$old" ]; then
            echo "+ ${header#\#\# } (new)"
            echo "${new//$'\n'/$'\n'    }" | sed '1s/^/    /'
        elif [ -z "$new" ]; then
            echo "- ${header#\#\# } (removed)"
            echo "${old//$'\n'/$'\n'    }" | sed '1s/^/    /'
            changed=1
        else
            echo "~ ${header#\#\# }"
            diff <(echo "$old") <(echo "$new") | grep '^[<>]' | sed -e 's/^< /    - /' -e 's/^> /    + /' || true
            changed=1
        fi
    done < <(grep -h '^## ' "$1" "$2" | LC_ALL=C sort -u)
    return "$changed"
}

section "Rendering $REF"
git -C "$PROJECT_DIR" worktree add --detach "$WORK/old-tree" "$REF" >/dev/null 2>&1 \
    || { error "cannot check out $REF"; exit 1; }
paired=()
{
    render_tree "$WORK/old-tree" "$WORK/old"
    if [ -n "$APPLICATIONS" ]; then
        for application in "$APPLICATIONS"/*.yaml; do
            # invariant: an application with no fixture became a Service of the tree.
            [ -f "$FIXTURES/$(basename "$application")" ] || render_old_application "$application" "$WORK/old-became-services"
        done
    fi
} | summarize "$RENAMES" "$NAMESPACES" > "$WORK/old.txt"

section "Rendering the working tree"
render_tree "$PROJECT_DIR" "$WORK/new" | summarize '{}' '{}' > "$WORK/new.txt"

status=0
section "The platform ($REF -> working tree; namespaces and names that moved are rewritten on $REF's side)"
compare "$WORK/old.txt" "$WORK/new.txt" || status=1

if [ -n "$APPLICATIONS" ]; then
    for application in "$APPLICATIONS"/*.yaml; do
        fixture="$FIXTURES/$(basename "$application")"
        [ -f "$fixture" ] || continue
        name="$(basename "$application" .yaml)"
        paired+=("$name")
        render_old_application "$application" "$WORK/old-app-$name" | summarize '{}' '{}' > "$WORK/old-$name.txt"
        render_new_application "$fixture" "$WORK/new-app-$name" | summarize '{}' '{}' > "$WORK/new-$name.txt"
        section "Application $name (its application.yaml with $REF's app chart -> ci/applications/$name.yaml with the manifest chart)"
        compare "$WORK/old-$name.txt" "$WORK/new-$name.txt" || status=1
    done
fi

if [ -n "$KEEP" ]; then
    mkdir -p "$KEEP"
    cp "$WORK"/old*.txt "$WORK"/new*.txt "$KEEP"/
    info "reduced forms kept in $KEEP"
fi

echo
if [ "$status" = 0 ]; then success "no difference"; else warn "differences above: read every line of the volumes sections first"; fi
