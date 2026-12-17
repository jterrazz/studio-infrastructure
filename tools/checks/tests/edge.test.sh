#!/bin/bash
# invariant: these are proposed console settings. Live reachability runs from both Watch jobs.
set -euo pipefail
cd "$(dirname "$0")/../../../src/kubernetes/policy"
jq -e '
  .tagOwners["tag:ci-deploy"] == ["autogroup:admin"] and
  .grants == [{src:["tag:ci-deploy"],dst:["tag:cluster"],ip:["tcp:6443"]}] and
  .tests == [{src:"tag:ci-deploy", accept:["tag:cluster:6443"],
    deny:["tag:cluster:22","tag:cluster:80","tag:cluster:443","tag:cluster:9100"]}]
' tailscale.json >/dev/null
yq -o=json cloudflare.yaml | jq -e '
  .waf.managedRules == "enabled" and
  .access.default == "deny" and .access.publish == false and
  .access.require == ["identity","mfa"] and
  .access.domains == ["*.internal.jterrazz.com","*.staging.jterrazz.com"] and
  (. as $policy | all(.access.domains[]; .[1:] as $suffix | $policy.waf.block | contains($suffix))) and
  (.rateLimit | .action == "block" and .period == 10 and .requests_per_period > 0 and
    .requests_per_period <= 100 and .characteristics == ["cf.colo.id","ip.src"])' >/dev/null
# invariant: ask Git which helper it would choose. No helper runs and no credential is read.
helper=$(yq '.runtime.openknowledge-server.env.GIT_CONFIG_KEY_0' ../services/workspace/openknowledge/manifest.yaml)
config=$(mktemp)
trap 'rm -f "$config"' EXIT
git config --file "$config" "$helper" fixture
git config --file "$config" --get-urlmatch credential.helper https://github.com/jterrazz/studio-knowledge.git | grep -x fixture >/dev/null
if git config --file "$config" --get-urlmatch credential.helper https://github.com/jterrazz/unrelated.git >/dev/null; then exit 1; fi
