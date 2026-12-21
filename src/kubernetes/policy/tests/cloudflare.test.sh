#!/bin/bash
# invariant: a PUT replaces the entire entry point. Empty or additional phases change protection.
set -euo pipefail
cd "$(dirname "$0")/.."
policy=$(yq -o=json cloudflare.yaml)
schema='
      keys == ["access","ipAccess","rulesets","zones"] and
      (.zones | sort == ["jterrazz.com","sig.news","spwn.sh"]) and
      .ipAccess == {allow:[]} and
      .access == {default:"deny",publish:false,require:["identity","mfa"],
                  domains:["*.internal.jterrazz.com","*.staging.jterrazz.com"]} and
      (.rulesets | keys == ["http_ratelimit","http_request_firewall_custom"]) and
      (.rulesets | map_values(map([.ref, .action, .enabled]))) ==
        {http_request_firewall_custom: [["private_hosts","block",true],
                                        ["signews_crawlers","managed_challenge",true]],
         http_ratelimit: [["request_burst","block",true]]} and
      .rulesets.http_request_firewall_custom[1].expression ==
        "(http.host eq \"sig.news\" and ip.src.asnum eq 132203 and not cf.client.bot)" and
      .rulesets.http_request_firewall_custom[0].expression ==
      ("(" + (.access.domains | map("ends_with(http.host, " + (.[1:]|tojson) + ")") | join(" or ")) + ")") and
      (.rulesets.http_ratelimit[0] |
        .expression == "http.request.uri.path contains \"/\"" and
        (.ratelimit | .characteristics == ["cf.colo.id","ip.src"] and
         .period == 10 and .mitigation_timeout == 10 and
         (.requests_per_period | type == "number" and . == floor and . > 0 and . <= 100)))'
jq -e "$schema" <<<"$policy" >/dev/null
for mutation in '.ipAccess.allow += ["192.0.2.1"]' '.access.publish = true' \
    '.rulesets.http_request_firewall_custom[0].expression = "false"' \
    '.rulesets.http_request_firewall_custom[1].action = "block"' \
    '.rulesets.http_request_firewall_custom[1].expression = "(ip.src.asnum eq 132203)"' \
    '.rulesets.http_ratelimit |= . + .' '.rulesets.http_ratelimit[0].ratelimit.period = 60'; do
    changed=$(jq "$mutation" <<<"$policy")
    if jq -e "$schema" <<<"$changed" >/dev/null; then
        echo "Accepted invalid policy: $mutation" >&2
        exit 1
    fi
done
