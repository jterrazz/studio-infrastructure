#!/bin/bash
# hazard: exercise both directions on the server created by rehearse.sh alone.
set -euo pipefail
: "${KUBECONFIG:?}" "${1:?expected k3d name}"
context=$(kubectl config current-context)
node=$(kubectl get nodes -o name)
[[ $1 == proof-* && $context == "k3d-$1" && $node == "node/k3d-$1-server-0" ]] || exit 2
chart=src/kubernetes/charts/manifest
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
inside=policies-inside
outside=policies-outside
image=busybox:1.37.0@sha256:5b0da975d434fb4475a57a353c505122dffbe8b066b7414a3a4391e20bc41028
for ns in "$inside" "$outside"; do
    kubectl create namespace "$ns"
    for pod in client server; do
        kubectl -n "$ns" run "$pod" --image="$image" --restart=Always \
            --overrides='{"spec":{"automountServiceAccountToken":false,"securityContext":{"runAsNonRoot":true,"runAsUser":65534,"seccompProfile":{"type":"RuntimeDefault"}}}}' \
            --dry-run=client -o json --command -- sh -ec 'mkdir -p /tmp/htdocs; echo reachable >/tmp/htdocs/index.html; exec httpd -f -p 3000 -h /tmp/htdocs' |
            jq '.spec.containers[0].securityContext = {allowPrivilegeEscalation:false,capabilities:{drop:["ALL"]}}' |
            kubectl create -f -
    done
    kubectl -n "$ns" wait --for=condition=Ready pod --all --timeout=120s
done
labels=$(yq -er '.labels' "$chart/files/names.yaml")
kubectl -n "$inside" label pod client server "app.kubernetes.io/name=ci-test-app" "$labels/unit=ci-test-app" "$labels/environment=prod"
probe() {
    local target
    target=$(kubectl -n "$2" get pod server -o jsonpath='{.status.podIP}')
    [[ -n $target ]]
    kubectl -n "$1" exec client -- wget -q -T 3 -O - "http://$target:3000"
}
allow() {
    local response
    response=$(
        set -e
        probe "$1" "$2"
    )
    [[ $response == reachable ]]
}
deny() {
    local status
    set +e
    probe "$1" "$2" >"$work/out" 2>"$work/err"
    status=$?
    set -e
    [[ $status == 1 && ! -s "$work/out" ]]
    grep -Eqi '^wget: .*([Tt]imed out|[Rr]efused|[Uu]nreachable)' "$work/err"
}
# invariant: a broken transport, absent peer or failed exec cannot be mistaken for isolation.
allow "$outside" "$inside"
allow "$inside" "$outside"
export HELM_REGISTRY_CONFIG="$work/registry.json"
helm template ci-test "$chart" -f "$chart/ci/test-values.yaml" -s templates/network-policy.yaml |
    kubectl -n "$inside" apply -f -
sleep 10
deny "$inside" "$outside"
deny "$outside" "$inside"
allow "$inside" "$inside"
allow "$outside" "$outside"
echo 'Verified two permitted pairs and two packet refusals.'
