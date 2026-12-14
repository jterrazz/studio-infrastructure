#!/bin/bash
# What a change to the tree does to what the cluster runs, without a cluster: renders every
# platform release at a git ref and in the working tree, reduces both to what matters per workload
# (image, ports, env, secret keys, volumes and their host paths, probes, routes, NetworkPolicy
# peers), and prints the difference. It reads git and the chart repositories, and writes nothing.
#
#   ./src/scripts/render-diff.sh                       # against the tag pre-restructure
#   ./src/scripts/render-diff.sh v1.2.0                # against another ref
#   ./src/scripts/render-diff.sh REF old-app.yaml ...  # also a v1 application.yaml, rendered with
#                                                      # REF's app chart (a unit that was an app)
#
# invariant: the first section is the one that addresses live data: every PersistentVolume, its
# host path, size and reclaim policy. A line that differs there is a volume that starts empty.
# hazard: a workload is matched by NAME; RENAMES below is the whole list of units that changed
# theirs, and namespaces that changed are rewritten on the old side so only real differences show.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/common.sh"

REF="${1:-pre-restructure}"
[ $# -gt 0 ] && shift
OLD_APPLICATIONS=("$@")

# value: old workload name -> new, and old namespace -> new.
RENAMES='{"registry": "zot", "agentgateway": "mcp-gateway", "studio-intelligence": "cli-proxy-api"}'
NAMESPACES='{"platform-planning": "platform-workspace", "platform-agents": "platform-ai", "openknowledge": "platform-workspace", "studio-intelligence": "platform-ai"}'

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

# Every object of every release of one tree, one JSON document per line, each carrying the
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

# shellcheck disable=SC2016 # jq's variables, not the shell's
SUMMARY='
def matches($selector; $labels):
  (($selector.matchLabels // {}) | to_entries | all(.[]; $labels[.key] == .value))
  and (($selector.matchExpressions // []) | all(.[]; .operator == "In" and (.values | index($labels[.key] // "") != null)));
def peer:
  if has("ipBlock") then "ip " + .ipBlock.cidr + (if .ipBlock.except then " except " + (.ipBlock.except | join(",")) else "" end)
  else ([(.namespaceSelector // null | if . == null then "same namespace" elif (.matchLabels // {}) == {} then "any namespace" else "ns " + (.matchLabels | to_entries | map(.key + "=" + .value) | join(",")) end),
         (.podSelector // null | if . == null then empty elif (.matchLabels // {}) == {} then "any pod" else "pod " + (.matchLabels | to_entries | map(.key + "=" + .value) | join(",")) end)] | join(" / "))
  end;
def ports: if (.ports // []) == [] then "all ports" else (.ports | map((.port | tostring) + (if (.protocol // "TCP") != "TCP" then "/" + .protocol else "" end)) | sort | join(",")) end;
def probe: if . == null then "none" elif .httpGet then "http " + (.httpGet.path // "/") + " :" + (.httpGet.port | tostring) elif .tcpSocket then "tcp :" + (.tcpSocket.port | tostring) elif .exec then "exec " + (.exec.command | join(" ")) else "other" end;

. as $all
| ($all | map(select(.kind == "PersistentVolume"))) as $volumes
| ($all | map(select(.kind == "PersistentVolumeClaim"))) as $claims
| ($all | map(select(.kind == "NetworkPolicy"))) as $policies
| ($all | map(select(.kind == "IngressRoute"))) as $routes
| ($all | map(select(.kind == "Service"))) as $services
| {
    volumes: ($volumes | map({key: .metadata.name, value: [
        "host path  " + (.spec.hostPath.path // "none"),
        "size       " + .spec.capacity.storage,
        "reclaim    " + .spec.persistentVolumeReclaimPolicy,
        "bound by   " + (. as $pv | [$claims[] | select(.spec.volumeName == $pv.metadata.name) | .metadata.namespace + "/" + .metadata.name] | join(", "))
      ]}) | from_entries),
    routes: ($routes | map(. as $route | .spec.routes[] | {
        key: ((.match // "") + " on " + ($route.spec.entryPoints | join(","))),
        value: [
          "backend    " + ((.services // []) | map($route.metadata.namespace + "/" + .name + ":" + (.port | tostring)) | join(", ")),
          "middleware " + ((.middlewares // []) | map(.name) | join(", ")),
          "smoke      " + ($route.metadata.annotations // {} | to_entries | map(select(.key | test("smoke"))) | map((.key | split("/")[1]) + "=" + .value) | sort | join(" ")),
          "public dns " + (($route.metadata.annotations // {})["external-dns.alpha.kubernetes.io/target"] // "none")
        ]}) | from_entries),
    certificates: ($all | map(select(.kind == "Certificate")) | map({key: (.metadata.namespace + "/" + .metadata.name), value: ["names      " + (.spec.dnsNames | join(", ")), "secret     " + .spec.secretName]}) | from_entries),
    workloads: ($all | map(select(.kind == "Deployment" or .kind == "StatefulSet" or .kind == "DaemonSet" or .kind == "CronJob"))
      | map(. as $w
        | (if .kind == "CronJob" then .spec.jobTemplate.spec.template else .spec.template end) as $pod
        | ($pod.metadata.labels // {}) as $labels
        | .metadata.namespace as $ns
        | (($pod.spec.initContainers // []) + $pod.spec.containers) as $containers
        | ([$services[] | select(.metadata.namespace == $ns and (.spec.selector // {}) != {} and matches({matchLabels: .spec.selector}; $labels))]) as $own
        | {key: .metadata.name, value: (
            ["kind       " + .kind + (if .spec.strategy.type then " (" + .spec.strategy.type + ")" else "" end) + (if .spec.schedule then " (" + .spec.schedule + ")" else "" end),
             "namespace  " + $ns,
             "host net   " + ($pod.spec.hostNetwork // false | tostring),
             "run as     " + ([$pod.spec.securityContext.runAsUser, ($pod.spec.containers[0].securityContext.runAsUser)] | map(select(. != null) | tostring) | join(" / "))]
            + ($containers | map("image      " + .name + " = " + .image))
            + ($containers | map(select(.command or .args) | "command    " + .name + " = " + (((.command // []) + (.args // [])) | map(gsub("\n"; "\\n")) | join(" "))))
            + ["ports      " + ([$pod.spec.containers[].ports[]?.containerPort] | map(tostring) | join(","))]
            + ["service    " + ($own | map(.metadata.name + " " + (.spec.ports | map((.port | tostring) + "->" + (.targetPort | tostring)) | join(","))) | join("; "))]
            + ($pod.spec.containers[0] | ["probes     ready: " + (.readinessProbe | probe) + "; alive: " + (.livenessProbe | probe) + "; startup: " + (.startupProbe | probe)])
            + ["resources  " + ($pod.spec.containers[0].resources | tojson)]
            + ([$pod.spec.containers[0].env[]? | select(has("valueFrom") | not) | "env        " + .name + "=" + (.value // "" | tostring)] | sort)
            + ([$pod.spec.containers[0].env[]? | select(.valueFrom.secretKeyRef) | "secret env " + .name + " <- " + .valueFrom.secretKeyRef.name + "/" + .valueFrom.secretKeyRef.key] | sort)
            + ([$pod.spec.containers[0].envFrom[]? | "env from   " + ((.secretRef.name // .configMapRef.name) // "")] | sort)
            + ([$pod.spec.volumes[]? | select(.secret) | "secret vol " + .secret.secretName + " keys " + ((.secret.items // []) | map(.key) | join(",") | if . == "" then "(all)" else . end)] | sort)
            + ([$pod.spec.containers[0].volumeMounts[]? | "mount      " + .mountPath + " <- " + .name + (if .subPath then " [" + .subPath + "]" else "" end)] | sort)
            + ([$pod.spec.volumes[]? | select(.persistentVolumeClaim) | .persistentVolumeClaim.claimName as $claim
                | ([$claims[] | select(.metadata.namespace == $ns and .metadata.name == $claim) | .spec.volumeName] | first // "") as $pv
                | "volume     " + .name + " <- claim " + $claim + " <- " + (([$volumes[] | select(.metadata.name == $pv) | .spec.hostPath.path] | first) // "NO VOLUME IN THIS TREE")] | sort)
            + ([$pod.spec.volumes[]? | select(.hostPath) | "host mount " + .hostPath.path] | sort)
            + ([$routes[] | select(.metadata.namespace == $ns) | . as $route | .spec.routes[] | select([.services[]?.name] | any(. as $name | $own | any(.metadata.name == $name)))
                | "route      " + .match + " on " + ($route.spec.entryPoints | join(","))] | sort)
            + ([$policies[] | select(.metadata.namespace == $ns and matches(.spec.podSelector; $labels)) | . as $policy
                | ((.spec.ingress // [])[] | . as $rule | (.from // [{"any": true}])[] | "ingress    " + (if has("any") then "anyone" else peer end) + " -> " + ($rule | ports)),
                  ((.spec.egress // [])[] | . as $rule | (.to // [{"any": true}])[] | "egress     " + (if has("any") then "anywhere" else peer end) + " : " + ($rule | ports)),
                  "policy     " + .metadata.name + " [" + (.spec.policyTypes | join(",")) + "]"] | unique)
          )}) | from_entries)
  }
'

# The reduced form of one tree, as text: one block per volume, route, certificate and workload.
summarize() {
    jq -s -r --argjson renames "$1" --argjson namespaces "$2" "$SUMMARY"'
      | to_entries[] | .key as $section | .value | to_entries | sort_by(.key)[]
      | "## " + $section + " " + (if $section == "workloads" then ($renames[.key] // .key) else .key end), (.value[] | "   " + .), ""
    ' | if [ "$2" = "{}" ]; then cat; else
        # invariant: a namespace is rewritten where it is one (the namespace line, a policy's
        # namespace selector, the owner of a claim or a backend), never inside a name or a URL.
        perl -pe "$(jq -r 'to_entries | map("s/(namespace  |metadata\\.name=|bound by   |backend    )\\Q" + .key + "\\E(?![\\w-])/\\1" + .value + "/g;") | join(" ")' <<< "$2")"
    fi
}

section "Rendering $REF"
git -C "$PROJECT_DIR" worktree add --detach "$WORK/old-tree" "$REF" >/dev/null 2>&1 \
    || { error "cannot check out $REF"; exit 1; }
{
    render_tree "$WORK/old-tree" "$WORK/old"
    for application in ${OLD_APPLICATIONS[@]+"${OLD_APPLICATIONS[@]}"}; do
        name="$(yq '.metadata.name' "$application")"
        mkdir -p "$WORK/old-app/$name"
        helm dependency build "$WORK/old-tree/src/kubernetes/charts/app" >/dev/null 2>&1 || true
        helm template "$name" "$WORK/old-tree/src/kubernetes/charts/app" --namespace "$name" -f "$application" \
            --set environment=shared --set "spec.image=registry.internal.jterrazz.com/$name@sha256:built-by-its-own-ci" \
            > "$WORK/old-app/$name/all.yaml"
        objects "$name" "$WORK/old-app/$name"
    done
} | summarize "$RENAMES" "$NAMESPACES" > "$WORK/old.txt"

section "Rendering the working tree"
render_tree "$PROJECT_DIR" "$WORK/new" | summarize '{}' '{}' > "$WORK/new.txt"

# One block per object: identical, added, removed, or its own unified diff.
section "Differences ($REF -> working tree; namespaces and unit names that moved are rewritten on the old side)"
blocks() { awk -v want="$2" '/^## / { on = ($0 == want) } on && !/^## / && NF' "$1"; }
status=0
while IFS= read -r header; do
    old="$(blocks "$WORK/old.txt" "$header")"
    new="$(blocks "$WORK/new.txt" "$header")"
    if [ "$old" = "$new" ]; then
        echo "= ${header#\#\# }"
    elif [ -z "$old" ]; then
        echo "+ ${header#\#\# } (new)"
        echo "${new//$'\n'/$'\n'    }" | sed '1s/^/    /'
    elif [ -z "$new" ]; then
        echo "- ${header#\#\# } (removed)"
        echo "${old//$'\n'/$'\n'    }" | sed '1s/^/    /'
        status=1
    else
        echo "~ ${header#\#\# }"
        diff <(echo "$old") <(echo "$new") | grep '^[<>]' | sed -e 's/^< /    - /' -e 's/^> /    + /' || true
        status=1
    fi
done < <(grep -h '^## ' "$WORK/old.txt" "$WORK/new.txt" | LC_ALL=C sort -u)

echo
if [ "$status" = 0 ]; then success "no difference"; else warn "differences above: read every line of the volumes section first"; fi
