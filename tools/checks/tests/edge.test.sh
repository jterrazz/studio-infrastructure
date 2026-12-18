#!/bin/bash
# invariant: the public mirror keeps private bindings out and pins every machine grant.
set -euo pipefail
cd "$(dirname "$0")/../../../src/kubernetes/policy"
jq -e '
  .groups == {"group:admins":["<admin-login>"]} and
  .hosts == {"agent-mac":"<agent-mac-address>", "cluster-host":"<cluster-host-address>", "macbook":"<macbook-address>"} and
  .tagOwners == {"tag:cluster":["group:admins"], "tag:ci":["group:admins"], "tag:ci-deploy":["group:admins"]} and
  (.grants | sort) == ([
    {src:["group:admins"],dst:["autogroup:self"],ip:["*"]},
    {src:["group:admins"],dst:["tag:cluster"],ip:["*"]},
    {src:["tag:ci"],dst:["tag:cluster"],ip:["tcp:22","tcp:443","tcp:6443"]},
    {src:["tag:ci-deploy"],dst:["tag:cluster"],ip:["tcp:6443"]},
    {src:["tag:cluster"],dst:["agent-mac"],ip:["tcp:22"]}
  ] | sort) and
  .ssh == [{action:"check",src:["group:admins"],dst:["autogroup:self"],users:["autogroup:nonroot","root"]}] and
  (.tests | map(.src) | sort) == (["<admin-login>", "tag:ci", "tag:ci-deploy", "tag:cluster"] | sort) and
  all(.tests[]; . as $test |
    (.src == "<admin-login>" or (.deny | length) > 0) and
    (.accept | length) > 0 and
    all(.accept[]; . as $target | ($test.deny // [] | index($target)) == null)) and
  any(.tests[]; .src == "tag:ci-deploy" and .accept == ["tag:cluster:6443"] and
    (.deny | contains(["tag:cluster:22","tag:cluster:80","tag:cluster:443","cluster-host:22","agent-mac:22"])))
' tailscale.json >/dev/null
# invariant: ask Git which helper it would choose. No helper runs and no credential is read.
helper=$(yq '.runtime.openknowledge-server.env.GIT_CONFIG_KEY_0' ../services/workspace/openknowledge/manifest.yaml)
config=$(mktemp)
trap 'rm -f "$config"' EXIT
git config --file "$config" "$helper" fixture
git config --file "$config" --get-urlmatch credential.helper https://github.com/jterrazz/studio-knowledge.git | grep -x fixture >/dev/null
if git config --file "$config" --get-urlmatch credential.helper https://github.com/jterrazz/unrelated.git >/dev/null; then exit 1; fi
