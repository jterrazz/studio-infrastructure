#!/usr/bin/python

import json
from urllib.error import HTTPError

from ansible.module_utils.basic import AnsibleModule
from ansible.module_utils.urls import open_url


def request(module, path, method="GET", body=None):
    try:
        with open_url(
            module.params["api"] + path,
            method=method,
            headers={
                "Authorization": "Bearer " + module.params["token"],
                "Content-Type": "application/json",
            },
            data=json.dumps(body).encode() if body is not None else None,
            follow_redirects="none",
            use_netrc=False,
            timeout=30,
        ) as response:
            payload = json.load(response)
    except HTTPError as error:
        codes = []
        try:
            codes = [item["code"] for item in json.load(error)["errors"]]
        except (ValueError, KeyError, TypeError):
            pass
        if (
            method == "GET"
            and path.endswith("/entrypoint")
            and error.code == 404
            and codes == [10003]
        ):
            return {"result": {"rules": []}}
        module.fail_json(msg=f"Cloudflare {method} HTTP {error.code}, codes {codes}")
    except (OSError, ValueError):
        module.fail_json(msg=f"Cloudflare {method} failed or returned invalid JSON")
    if not payload.get("success") or "result" not in payload:
        module.fail_json(msg=f"Cloudflare {method} failed")
    return payload


def comparable(rule):
    result = {
        key: value
        for key, value in rule.items()
        if key not in ("id", "version", "last_updated")
    }
    if "ratelimit" in result:
        limit = result["ratelimit"].copy()
        if limit.get("requests_to_origin") is False:
            del limit["requests_to_origin"]
        limit["characteristics"] = sorted(limit["characteristics"])
        result["ratelimit"] = limit
    return result


def exemptions(module, path):
    page = 1
    while True:
        response = request(module, f"{path}?mode=whitelist&page={page}&per_page=50")
        for rule in response["result"]:
            if (
                rule["mode"] == "whitelist"
                and rule["scope"]["type"] in ("user", "account")
                and rule["configuration"]["target"] in ("ip", "ip6")
            ):
                yield rule
        if page >= response["result_info"]["total_pages"]:
            return
        page += 1


def main():
    module = AnsibleModule(
        argument_spec={
            "token": {"type": "str", "required": True, "no_log": True},
            "policy": {"type": "dict", "required": True},
            "api": {"type": "str", "default": "https://api.cloudflare.com/client/v4"},
        },
        supports_check_mode=True,
    )
    policy = module.params["policy"]
    account = None
    changes = []
    diff = []
    for name in policy["zones"]:
        zones = request(module, f"/zones?name={name}")["result"]
        if len(zones) != 1 or zones[0]["name"] != name:
            module.fail_json(msg=f"Expected exactly one zone for {name}")
        zone = zones[0]
        if account and account != zone["account"]["id"]:
            module.fail_json(msg="All zones must belong to one account")
        account = zone["account"]["id"]
        for phase, rules in policy["rulesets"].items():
            path = f"/zones/{zone['id']}/rulesets/phases/{phase}/entrypoint"
            current = request(module, path)["result"]["rules"]
            before = [comparable(rule) for rule in current]
            after = [comparable(rule) for rule in rules]
            if before != after:
                label = f"{name} {phase}"
                diff.append({"before": {label: before}, "after": {label: after}})
                changes.append((path, "PUT", {"rules": rules}))

    path = f"/accounts/{account}/firewall/access_rules/rules"
    for rule in exemptions(module, path):
        address = rule["configuration"]["value"]
        if address not in policy["ipAccess"]["allow"]:
            diff.append({"before": {"account allow": address}, "after": {}})
            changes.append((f"{path}/{rule['id']}", "DELETE", None))

    if not module.check_mode:
        for path, method, body in changes:
            request(module, path, method, body)
    module.exit_json(changed=bool(changes), diff=diff)


if __name__ == "__main__":
    main()
