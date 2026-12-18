#!/bin/bash
# invariant: the Tailscale fragment grants the deploy identity only the Kubernetes API.
set -euo pipefail
cd "$(dirname "$0")/../../../src/kubernetes/policy"
jq -e '
  .tagOwners["tag:ci-deploy"] == ["autogroup:admin"] and
  .grants == [{src:["tag:ci-deploy"],dst:["tag:cluster"],ip:["tcp:6443"]}] and
  .tests == [{src:"tag:ci-deploy", accept:["tag:cluster:6443"],
    deny:["tag:cluster:22","tag:cluster:80","tag:cluster:443","tag:cluster:9100"]}]
' tailscale.json >/dev/null
# invariant: ask Git which helper it would choose. No helper runs and no credential is read.
helper=$(yq '.runtime.openknowledge-server.env.GIT_CONFIG_KEY_0' ../services/workspace/openknowledge/manifest.yaml)
config=$(mktemp)
trap 'rm -f "$config"' EXIT
git config --file "$config" "$helper" fixture
git config --file "$config" --get-urlmatch credential.helper https://github.com/jterrazz/studio-knowledge.git | grep -x fixture >/dev/null
if git config --file "$config" --get-urlmatch credential.helper https://github.com/jterrazz/unrelated.git >/dev/null; then exit 1; fi
