#!/bin/bash
# invariant: run the rendered issuer's CEL against synthetic claims on a disposable API.
# Neither a client token nor the live issuer participates in this test.
set -euo pipefail
: "${KUBECONFIG:?}" "${1:?k3d name}" "${2:?rendered authentication configuration}"
context=$(kubectl config current-context)
node=$(kubectl get nodes -o name)
[[ $1 == proof-* && $context == "k3d-$1" && $node == "node/k3d-$1-server-0" ]] || exit 2
rules=$(yq -o=json '.jwt[0].claimValidationRules' "$2")
jq -n --argjson rules "$rules" '{
  apiVersion:"admissionregistration.k8s.io/v1",kind:"ValidatingAdmissionPolicy",
  metadata:{name:"issuer-proof"},
  spec:{failurePolicy:"Fail",
    matchConstraints:{resourceRules:[{apiGroups:[""],apiVersions:["v1"],operations:["CREATE"],resources:["configmaps"]}]},
    matchConditions:[{name:"fixture",expression:"object.metadata.name == \"issuer-proof\""}],
    validations:[$rules[]|{expression:(.expression|gsub("\\bclaims\\b"; "object.data")),message:"issuer refused claims"}]}}' | kubectl apply -f -
kubectl apply -f - <<'YAML'
apiVersion: admissionregistration.k8s.io/v1
kind: ValidatingAdmissionPolicyBinding
metadata:
  name: issuer-proof
spec:
  policyName: issuer-proof
  validationActions: [Deny]
YAML
sleep 3
probe() {
    local expected=$1 patch=$2 response
    local fixture
    fixture=$(jq -cn --argjson patch "$patch" '{
      apiVersion:"v1",kind:"ConfigMap",metadata:{name:"issuer-proof"},
      data:({repository:"jterrazz/example",repository_owner:"jterrazz",repository_owner_id:"18480834",
        ref:"refs/heads/main",workflow_ref:"jterrazz/example/.github/workflows/deploy.yaml@refs/heads/main",
        job_workflow_ref:("jterrazz/studio-actions/.github/workflows/deploy.yaml@" + ("a"*40))}
        + $patch | with_entries(select(.value != null)))}')
    if response=$(kubectl create -f - --dry-run=server -o name <<<"$fixture" 2>&1); then
        [[ $expected == admit ]]
    else
        [[ $expected == deny && $response == *'issuer refused claims'* ]]
    fi
}
probe admit '{}'
probe admit '{"ref":"refs/tags/v1.0.0","workflow_ref":"jterrazz/example/.github/workflows/deploy.yaml@refs/tags/v1.0.0"}'
probe admit '{"repository":"jterrazz/studio-infrastructure","job_workflow_ref":null,"workflow_ref":"jterrazz/studio-infrastructure/.github/workflows/watch.yaml@refs/heads/main"}'
probe admit '{"repository":"jterrazz/studio-infrastructure","job_workflow_ref":"jterrazz/studio-infrastructure/.github/workflows/watch.yaml@refs/heads/main"}'
probe deny '{"repository":"jterrazz/studio-infrastructure","workflow_ref":"jterrazz/studio-infrastructure/.github/workflows/watch.yaml@refs/heads/main"}'
probe deny '{"job_workflow_ref":null}'
probe deny '{"job_workflow_ref":"jterrazz/studio-actions/.github/workflows/deploy.yaml@refs/heads/main"}'
probe deny '{"workflow_ref":"jterrazz/example/.github/workflows/fork.yaml@refs/heads/main"}'
probe deny '{"repository_owner_id":"0"}'
probe deny '{"repository_owner":"elsewhere"}'
probe deny '{"ref":"refs/heads/topic"}'
probe deny '{"repository":"jterrazz/studio-infrastructure"}'
echo 'The issuer accepted four claim sets and rejected eight.'
