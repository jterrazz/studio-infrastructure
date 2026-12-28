#!/bin/bash
# hazard: the base play installs Linux packages on localhost. Run it on a disposable runner only.
set -euo pipefail
cd "$(dirname "$0")/../.."
platform=$(uname -sm)
[[ $platform == 'Linux aarch64' && ${RUNNER_ENVIRONMENT:-} == github-hosted ]] || {
    echo 'Use a disposable Linux arm64 runner (DISPOSABLE_RUNNER=yes).' >&2
    [[ $platform == 'Linux aarch64' && ${DISPOSABLE_RUNNER:-} == yes ]] || exit 2
}
base=${DISPATCH_BASE:-${PR_BASE:-${PUSH_BEFORE:-${REF:-origin/main}}}}
if [[ "$base" == 0000000000000000000000000000000000000000 ]]; then base=HEAD^; fi
revision=$(git rev-parse --verify --end-of-options "$base^{commit}")
umask 077
work=$(mktemp -d)
export KUBECONFIG="$work/kubeconfig" CLUSTER_KUBECTL=
name=proof-${work##*.}
name=$(tr '[:upper:]' '[:lower:]' <<<"$name")
cleanup() {
    if [[ -s "$KUBECONFIG" ]]; then
        helm list -A || true
        kubectl get pods -A || true
    fi
    k3d cluster delete "$name" || true
    git worktree remove --force "$work/base" || true
    rm -rf "$work"
}
trap cleanup EXIT
git worktree add --detach "$work/base" "$revision"
version=$(yq -er '.tools.k3s.version' versions.yaml)
k3d cluster create "$name" --image "rancher/k3s:${version//+/-}" \
    --api-port 127.0.0.1:0 --kubeconfig-update-default=false --kubeconfig-switch-context=false \
    --volume "$PWD/ansible/roles/node_k3s/files/10-studio.conf:/var/lib/rancher/k3s/agent/etc/kubelet.conf.d/10-studio.conf:ro@server:0" \
    --k3s-arg "--kube-apiserver-arg=anonymous-auth=false@server:0" \
    --k3s-arg "--kube-apiserver-arg=enable-admission-plugins=NodeRestriction,DenyServiceExternalIPs@server:0" \
    --k3s-arg "--disable=local-storage@server:0" --wait
k3d kubeconfig get "$name" >"$KUBECONFIG"
# outside: k3d records port zero verbatim. Read the actual loopback binding from Docker.
endpoint=$(docker port "k3d-$name-serverlb" 6443/tcp)
[[ $endpoint =~ ^127\.0\.0\.1:[1-9][0-9]*$ ]]
kubectl config set-cluster "k3d-$name" --server="https://$endpoint"
context=$(kubectl config current-context)
[[ "$context" == "k3d-$name" ]]
node=$(kubectl get nodes -o name)
[[ "$node" == "node/k3d-$name-server-0" ]]
kubectl get --raw="/api/v1/nodes/${node#node/}/proxy/configz" |
    jq -e '.kubeletconfig | .seccompDefault and .podPidsLimit == 4096'
kubectl config view --minify --flatten --raw -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' |
    openssl base64 -d -A >"$work/cluster-ca.pem"
status=$(curl -sS --cacert "$work/cluster-ca.pem" -o /dev/null -w '%{http_code}' "https://$endpoint/api")
[[ $status == 401 ]]
sed "s/k3d-ci-server-0/k3d-$name-server-0/" ansible/inventories/k3d.yml >"$work/inventory"
cat >"$work/variables.yml" <<YAML
kubeconfig: $KUBECONFIG
platform_helm_wait: false
tailscale_ip: 127.0.0.1
node_tailnet_ip: 127.0.0.1
tailscale_dns_hostname: k3d.invalid
node_tailnet_dns_hostname: k3d.invalid
cloudflare_dns01_token: ci-dummy
cloudflare_records_token: ci-dummy
registry_push_username: ci
registry_push_password: ci-dummy
registry_pull_username: kubelet
registry_pull_password: ci-dummy
infisical_client_id: ci-dummy
controller_secrets_infisical_client_id: ci-dummy
infisical_client_secret: ci-dummy
controller_secrets_infisical_client_secret: ci-dummy
YAML
deploy() (
    set -e
    # outside: upgrades from a revision before the move use its own Ansible root.
    if [[ $1 == "$work/base" && ! -d $1/ansible ]]; then
        cd "$1/src/ansible"
    else
        cd "$1/ansible"
    fi
    shift
    cp "$work/inventory" inventories/rehearsal.yml
    trap 'rm -f inventories/rehearsal.yml' EXIT
    ansible-playbook playbooks/platform.yml -i inventories/rehearsal.yml -e "@$work/variables.yml" "$@"
)
# hazard: catch disclosure in a private file before any output reaches a runner log.
sentinel="proof-$(openssl rand -hex 18)"
sed -i "s/ci-dummy/$sentinel/g" "$work/variables.yml"
safe_deploy() {
    local rc=0
    set +e
    deploy "$@" >"$work/deploy.log" 2>&1
    rc=$?
    set -e
    if grep -Fq "$sentinel" "$work/deploy.log"; then
        echo 'A synthetic credential reached Ansible output.' >&2
        exit 1
    fi
    if ((rc)); then
        # invariant: list only the failed releases. The runner has no registry config.
        HELM_REGISTRY_CONFIG="$work/registry.json" helm list -A --failed --short >&2 || true
        grep -E '^TASK |^Origin: ' "$work/deploy.log" | tail -6 >&2
        exit "$rc"
    fi
    tail -4 "$work/deploy.log"
}
safe_deploy "$work/base" -e grafana_admin_password=ci-dummy --skip-tags cloudflare
# hazard: sentinels only in the disposable server's filesystem.
inventory="$work/volumes"
kubectl get pv -o json | jq -r '.items[] | [.metadata.name,.metadata.uid,.spec.hostPath.path] | @tsv' >"$inventory"
volume_count=$(wc -l <"$inventory")
test "$volume_count" -gt 0
while IFS=$'\t' read -r pv uid path; do
    docker exec "k3d-$name-server-0" sh -ec 'mkdir -p "$1"; echo "$2" >"$1/.rehearsal"' sh "$path" "$uid"
done <"$inventory"
safe_deploy . -e platform_cluster_values=charts/cluster/tests/fixtures/policy/applications.yaml --skip-tags cloudflare
# invariant: prove admission on the disposable API server before the production reader rolls.
reader=$(yq -er '."checked-units"[0]' src/kubernetes/charts/manifest/files/generated/grants.yaml)
namespace="$reader-prod"
kubectl -n "$namespace" create serviceaccount "$reader"
kubectl -n "$namespace" create --dry-run=server -o json -f - <<YAML >"$work/reader.json"
apiVersion: v1
kind: Pod
metadata: {name: test-reader}
spec:
  serviceAccountName: $reader
  securityContext: {runAsNonRoot: true, seccompProfile: {type: RuntimeDefault}}
  containers:
    - name: $reader
      image: registry.k8s.io/pause:3.10
      securityContext: {allowPrivilegeEscalation: false, capabilities: {drop: ["ALL"]}}
      volumeMounts: [{name: runtime-tmp, mountPath: /tmp}]
  volumes: [{name: runtime-tmp, emptyDir: {}}]
YAML
jq -e '
  .spec.volumes[] | select(.name=="gateway-mcp") |
  .projected.sources[0].serviceAccountToken == {audience:"gateway-mcp",expirationSeconds:3600,path:"token"}' "$work/reader.json" >/dev/null
while IFS=$'\t' read -r pv uid path; do
    kubectl get pv "$pv" -o json | jq -e --arg uid "$uid" --arg path "$path" '
      .metadata.uid==$uid and .spec.hostPath.path==$path and .status.phase=="Bound" and
      .spec.persistentVolumeReclaimPolicy=="Retain" and .spec.hostPath.type=="Directory" and
      .spec.claimRef.namespace==.metadata.annotations["meta.helm.sh/release-namespace"]' >/dev/null
done <"$inventory"
# invariant: rehearse namespace retirement only after proving every old binding.
# hazard: Ansible owns the registry login as root. The runner needs no login to uninstall.
export HELM_REGISTRY_CONFIG="$work/registry.json"
catalog=src/kubernetes/charts/manifest/files/generated/catalog.yaml
yq -o=json '.' "$work/base/$catalog" >"$work/previous.json"
yq -o=json '.' "$catalog" | jq -r --slurpfile previous "$work/previous.json" '
    map(.spec.namespace) as $current | $previous[0][] |
    select(.spec.namespace as $ns | ($current | index($ns)) == null) |
    [.spec.namespace, .spec.capability, .metadata.name] | @tsv' >"$work/retired"
while IFS=$'\t' read -r namespace capability unit; do
    context=$(kubectl config current-context)
    [[ $context == "k3d-$name" && $namespace == "$capability-$unit" ]]
    test -f "$work/base/src/kubernetes/services/$capability/$unit/manifest.yaml"
    test ! -e "src/kubernetes/services/$capability/$unit/manifest.yaml"
    helm uninstall "$unit" -n "$namespace" --wait --timeout 2m
    kubectl delete namespace "$namespace" --timeout=2m
done <"$work/retired"
while IFS=$'\t' read -r _ uid path; do
    marker=$(docker exec "k3d-$name-server-0" cat "$path/.rehearsal")
    test "$marker" = "$uid"
done <"$inventory"
safe_deploy . --skip-tags cluster,cloudflare,helm,releases --check
(cd ansible && ansible-playbook -i localhost, playbooks/issuer.yml -e "output=$work")
(cd specs && STUDIO_REHEARSAL=k3d npx vitest --run --no-file-parallelism specs/policy specs/admission)
tools/checks/isolation.sh "$name"
tools/checks/cold-start.sh "$name"
python3 specs/specs/node/k3s/admission.py
tools/checks/identity.sh "$name" "$work/authentication.yaml"
tools/checks/node.sh
