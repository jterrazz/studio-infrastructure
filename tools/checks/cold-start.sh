#!/bin/bash
# hazard: require the exact transient server and its k3d label before cutting power.
set -euo pipefail
: "${KUBECONFIG:?}" "${1:?expected k3d name}"
context=$(kubectl config current-context)
node=$(kubectl get nodes -o name)
server="k3d-$1-server-0"
[[ $1 == proof-* && $context == "k3d-$1" && $node == "node/$server" ]] || exit 2
owner=$(docker inspect -f '{{index .Config.Labels "k3d.cluster"}}' "$server")
[[ $owner == "$1" ]] || exit 2
uid=$(kubectl get ns policies-inside -o jsonpath='{.metadata.uid}')
[[ -n $uid ]]
namespaces=(policies-inside policies-outside policies-peer)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
id='{.status.containerStatuses[0].containerID}'
for namespace in "${namespaces[@]}"; do
    for pod in client server; do
        kubectl -n "$namespace" get pod "$pod" -o jsonpath="$id" >"$work/$namespace-$pod"
        [[ -s "$work/$namespace-$pod" ]]
    done
done
docker kill "$server"
docker start "$server"
for _ in {1..90}; do
    if kubectl --request-timeout=3s get --raw=/readyz >/dev/null 2>&1; then break; fi
    sleep 2
done
after=$(kubectl get ns policies-inside -o jsonpath='{.metadata.uid}')
[[ $after == "$uid" ]]
kubectl wait --for=condition=Ready nodes --all --timeout=120s
kubectl -n kube-system rollout status deployment/coredns --timeout=120s
# hazard: Ready can describe a pre-crash container until the kubelet publishes its next status.
# Every socket test depends on both endpoints. Wait for all six replacements before judging traffic.
for namespace in "${namespaces[@]}"; do
    for pod in client server; do
        before=$(<"$work/$namespace-$pod")
        for _ in {1..60}; do
            current=$(kubectl -n "$namespace" get pod "$pod" -o jsonpath="$id")
            if [[ -n $current && $current != "$before" ]] &&
                kubectl -n "$namespace" exec "$pod" -- wget -q -T 3 -O - http://127.0.0.1:3000 | grep -x reachable >/dev/null; then
                break
            fi
            sleep 2
        done
        [[ -n $current && $current != "$before" ]]
        kubectl -n "$namespace" exec "$pod" -- wget -q -T 3 -O - http://127.0.0.1:9000 | grep -x reachable >/dev/null
    done
done
# invariant: give the policy controller the same convergence interval as a fresh install.
sleep 10
tools/checks/isolation.sh "$1" recovery
echo 'Cold start restored the namespace and its serving workloads.'
