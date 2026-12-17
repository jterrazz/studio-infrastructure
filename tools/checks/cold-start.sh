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
before=$(kubectl -n policies-inside get pod server -o jsonpath='{.status.containerStatuses[0].containerID}')
[[ -n $before ]]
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
for namespace in policies-inside policies-outside policies-peer; do
    kubectl -n "$namespace" wait --for=condition=Ready pod --all --timeout=120s
done
# invariant: a stale Ready condition cannot stand in for a live workload.
for _ in {1..30}; do
    current=$(kubectl -n policies-inside get pod server -o jsonpath='{.status.containerStatuses[0].containerID}')
    ip=$(kubectl -n policies-inside get pod server -o jsonpath='{.status.podIP}')
    if [[ -n $ip && -n $current && $current != "$before" ]] && response=$(kubectl -n policies-inside exec client -- wget -q -T 5 -O - "http://$ip:3000") && [[ $response == reachable ]]; then
        tools/checks/isolation.sh "$1" recovery
        echo 'Cold start restored the namespace and its serving workload.'
        exit 0
    fi
    sleep 2
done
exit 1
