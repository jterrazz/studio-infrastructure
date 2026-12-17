#!/bin/bash
# hazard: exercise both directions on the server created by rehearse.sh alone.
set -euo pipefail
: "${KUBECONFIG:?}" "${1:?expected k3d name}"
context=$(kubectl config current-context)
node=$(kubectl get nodes -o name)
[[ $1 == proof-* && $context == "k3d-$1" && $node == "node/k3d-$1-server-0" ]] || exit 2
chart=src/kubernetes/charts/manifest
mode=${2:-install}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
inside=policies-inside
outside=policies-outside
image=busybox:1.37.0@sha256:5b0da975d434fb4475a57a353c505122dffbe8b066b7414a3a4391e20bc41028
peer=policies-peer
if [[ $mode == install ]]; then
    for ns in "$inside" "$outside" "$peer"; do
        kubectl create namespace "$ns"
        for pod in client server; do
            kubectl -n "$ns" run "$pod" --image="$image" --restart=Always \
                --overrides='{"spec":{"automountServiceAccountToken":false,"securityContext":{"runAsNonRoot":true,"runAsUser":65534,"seccompProfile":{"type":"RuntimeDefault"}}}}' \
                --dry-run=client -o json --command -- sh -ec 'mkdir -p /tmp/htdocs; echo reachable >/tmp/htdocs/index.html; httpd -p 9000 -h /tmp/htdocs; exec httpd -f -p 3000 -h /tmp/htdocs' |
                jq '.spec.containers[0].securityContext = {allowPrivilegeEscalation:false,capabilities:{drop:["ALL"]}}' |
                kubectl create -f -
        done
        kubectl -n "$ns" wait --for=condition=Ready pod --all --timeout=120s
    done
    labels=$(yq -er '.labels' "$chart/files/names.yaml")
    kubectl -n "$inside" label pod client server "app.kubernetes.io/name=ci-test-app" "$labels/unit=ci-test-app" "$labels/environment=prod"
    kubectl label namespace "$outside" "$labels/app=ci-test-client"
    kubectl label namespace "$peer" "$labels/app=ci-test-other"
    kubectl -n "$inside" expose pod server --port=3000
elif [[ $mode != recovery ]]; then
    exit 2
fi
probe() {
    local target
    target=$(kubectl -n "$2" get pod server -o jsonpath='{.status.podIP}')
    [[ -n $target ]]
    kubectl -n "$1" exec client -- wget -q -T 3 -O - "http://$target:$3"
}
allow() {
    local response
    response=$(
        set -e
        probe "$@"
    )
    [[ $response == reachable ]]
}
deny() {
    local status
    set +e
    probe "$@" >"$work/out" 2>"$work/err"
    status=$?
    set -e
    [[ $status == 1 && ! -s "$work/out" ]]
    grep -Eqi '^wget: .*([Tt]imed out|[Rr]efused|[Uu]nreachable)' "$work/err"
}
# invariant: every denied socket works before isolation. Vary only the peer or only the port.
if [[ $mode == install ]]; then
    for ns in "$outside" "$peer"; do
        for port in 3000 9000; do
            allow "$ns" "$inside" "$port"
            allow "$inside" "$ns" "$port"
        done
    done
    export HELM_REGISTRY_CONFIG="$work/registry.json"
    helm template ci-test "$chart" -f "$chart/ci/test-values.yaml" -s templates/network-policy.yaml |
        kubectl -n "$inside" apply -f -
    sleep 10
fi
allow "$inside" "$inside" 3000
allow "$outside" "$inside" 9000
allow "$inside" "$peer" 3000
allow "$inside" "$peer" 9000
deny "$inside" "$outside" 3000
deny "$inside" "$outside" 9000
deny "$outside" "$inside" 3000
deny "$peer" "$inside" 9000
deny "$peer" "$inside" 3000
# invariant: DNS, the Service selector and kube-proxy must also deliver traffic.
response=$(kubectl -n "$inside" exec client -- wget -q -T 5 -O - http://server:3000)
[[ $response == reachable ]]
echo "Verified five allowed paths and five packet refusals ($mode)."
