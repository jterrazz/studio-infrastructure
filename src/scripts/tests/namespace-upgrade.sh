#!/usr/bin/env bash
# hazard: this test retires namespaces. Only run it on the single disposable k3d node
# the Upgrade test created. No production kubeconfig or directory is an input.
set -euo pipefail

[ "$(kubectl config current-context)" = k3d-ci ]
node=k3d-ci-server-0
[ "$(kubectl get nodes -o name)" = "node/$node" ]
[ "$(docker inspect "$node" --format '{{index .Config.Labels "k3d.cluster"}}')" = ci ]
files=src/kubernetes/charts/manifest/files
state="${RUNNER_TEMP:?}/move.tsv"

if [ "$1" = verify ]; then
    [ -s "$state" ] || exit 0
    while read -r name path hash; do
        kubectl get pv "$name" -o json | jq -e --arg p "$path" '
          .status.phase == "Bound" and .spec.hostPath == {path:$p,type:"Directory"}
          and (.spec.claimRef.namespace | startswith("services-"))' >/dev/null
        [ "$(docker exec "$node" sha256sum "$path/proof" | cut -d' ' -f1)" = "$hash" ]
    done < "$state"
    exit
fi
[ "$1" = prepare ]
# invariant: a rerun against the new tree has no namespace transition.
old=$(kubectl get ns -l studio.jterrazz.com/tier=service -o json | jq -r '.items[].metadata.name | select(startswith("platform-"))')
[ -n "$old" ] || exit 0
[ "$(wc -w <<< "$old")" -eq 7 ]
while read -r ns; do
    kubectl get deploy,sts -n "$ns" -o name | while read -r resource; do
        kubectl scale "$resource" -n "$ns" --replicas=0
    done
    kubectl get ds -n "$ns" -o name | while read -r resource; do
        kubectl patch "$resource" -n "$ns" -p '{"spec":{"template":{"spec":{"nodeSelector":{"lab":"unavailable"}}}}}'
    done
done <<< "$old"
while read -r ns; do
    kubectl wait --for=delete pod --all -n "$ns" --timeout=150s
done <<< "$old"

# invariant: a sentinel in each directory must survive removal of both binding objects.
catalog=$(yq -o=json '.' "$files/generated/catalog.yaml" | jq '
  [.[] as $r | $r.spec.volumes | to_entries[] |
    {key:($r.metadata.name + "-" + .value),value:$r.spec.volumePaths[.key]}] | from_entries')
kubectl get pv -o json | jq -er --argjson catalog "$catalog" '
  .items[] | select(.spec.persistentVolumeReclaimPolicy == "Retain") |
  [.metadata.name,.spec.claimRef.namespace,.spec.claimRef.name,.spec.hostPath.path,$catalog[.metadata.name]] | @tsv' |
while read -r name ns claim path target; do
    [[ "$ns" = platform-* && "$path" = /var/lib/* && "$path" != *..* ]]
    [[ "$target" =~ ^/(srv|var/lib)/studio/volumes/services/[a-z0-9/-]+$ ]]
    docker exec "$node" sh -ec 'mkdir -p "$1" "$(dirname "$2")"; test ! -e "$2"; head -c 2048 /dev/urandom > "$1/proof"' -- "$path" "$target"
    echo "$name $target $(docker exec "$node" sha256sum "$path/proof" | cut -d' ' -f1)" >> "$state"
    kubectl delete pvc "$claim" -n "$ns" --timeout=45s
    kubectl delete pv "$name" --timeout=45s
    docker exec "$node" mv "$path" "$target"
done
[ "$(wc -l < "$state")" -eq 15 ]

# hazard: uninstalling the old operators would remove live custom resource definitions.
# Hand their cluster objects and cert-manager's leader election to the new releases first.
kubectl get clusterroles,clusterrolebindings,validatingwebhookconfigurations,mutatingwebhookconfigurations,crd,roles,rolebindings -A -o json |
jq -r '.items[] | (.metadata.annotations["meta.helm.sh/release-namespace"] // "") as $owner |
  select(($owner|startswith("platform-")) and $owner != .metadata.namespace) |
  [.kind,.metadata.name,.metadata.namespace//"-",$owner] | @tsv' |
while read -r kind name ns origin; do
    args=()
    if [ "$ns" != - ]; then
        [ "$ns" = kube-system ]
        args+=(-n "$ns")
    fi
    kubectl annotate --overwrite "${args[@]}" "$kind" "$name" "meta.helm.sh/release-namespace=services-${origin#platform-}"
done
while read -r ns; do kubectl delete namespace "$ns" --wait=false; done <<< "$old"
while read -r ns; do
    kubectl wait --for=delete "namespace/$ns" --timeout=120s || [ -z "$(kubectl get ns "$ns" --ignore-not-found -o name)" ]
done <<< "$old"
