"""Call the pinned gateway as each client, against fake upstreams in its own network namespace.

The rules are the committed ones. Only the signing key, the upstream addresses and the
credentials are replaced. Nothing leaves the containers.
"""

import base64
import json
import subprocess
import tempfile
import time
import uuid
from pathlib import Path

UNIT = Path(__file__).resolve().parent.parent
UPSTREAM = 9000
TOKENS = {
    "PAPERCLIP": "fixture-paperclip",
    "OPENPANEL": "fixture-openpanel",
    "GITHUB": "fixture-github",
    "GITGUARDIAN": "fixture-gitguardian",
}
# Each route's public prefix, with the host, path prefix and credential its upstream must receive.
ROUTES = {
    "/github": ("api.github.com", "", f"Bearer {TOKENS['GITHUB']}"),
    "/gitguardian": ("api.gitguardian.com", "", f"Token {TOKENS['GITGUARDIAN']}"),
    "/signews": ("signews.jterrazz.com", "/api", None),
}
READS = {
    "paperclip_connection",
    "paperclip_pending_approvals",
    "paperclip_search_tasks",
    "paperclip_read_task",
    "paperclip_list_agents",
    "paperclip_list_projects",
}
WRITES = {
    "paperclip_add_comment",
    "paperclip_create_task",
    "paperclip_update_task",
    "paperclip_call_api",
}
ANALYTICS = {
    "get_analytics_overview",
    "list_projects",
    "get_top_pages",
    "get_funnel",
}
UNREVIEWED = {"get_analytics_overview_v2", "Get_Analytics_Overview", "query_events"}


def run(*args, **options):
    return subprocess.run(args, check=True, capture_output=True, **options).stdout


def docker(*args):
    return run("docker", *args).decode().strip()


def read(path):
    return json.loads(run("yq", "-o=json", "explode(.)", UNIT / path))


def b64(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


class Issuer:
    """A disposable signing key in place of the cluster's."""

    def __init__(self, tmp, name):
        self.key = tmp / name
        run("openssl", "genrsa", "-out", self.key, "2048")
        modulus = run("openssl", "rsa", "-in", self.key, "-noout", "-modulus")
        self.modulus = bytes.fromhex(modulus.decode().strip().split("=")[1])

    def jwks(self):
        key = {"use": "sig", "kty": "RSA", "kid": "fixture", "alg": "RS256"}
        return json.dumps({"keys": [key | {"n": b64(self.modulus), "e": "AQAB"}]})

    def token(self, namespace, account, issuer, audience, lifetime=600):
        now = int(time.time())
        claims = {
            "iss": issuer,
            "aud": [audience],
            "iat": now - 1200,
            "nbf": now - 1200,
            "exp": now + lifetime,
            "sub": f"system:serviceaccount:{namespace}:{account}",
            "kubernetes.io": {
                "namespace": namespace,
                "serviceaccount": {"name": account, "uid": "fixture"},
            },
        }
        head = {"alg": "RS256", "kid": "fixture", "typ": "JWT"}
        body = ".".join(b64(json.dumps(part).encode()) for part in (head, claims))
        signature = run(
            "openssl", "dgst", "-sha256", "-sign", self.key, input=body.encode()
        )
        return f"{body}.{b64(signature)}"


def configuration(issuer):
    """The committed config with the waiting routes activated as inactive.yaml says."""
    config = read("generated/config.yaml")
    door = config["mcp"]["policies"]["jwtAuth"]
    door["jwks"] = issuer.jwks()
    for route in config["routes"]:
        if "jwtAuth" in route["policies"]:
            route["policies"]["jwtAuth"]["jwks"] = issuer.jwks()
    for entry in read("upstream/inactive.yaml")["routes"]:
        entry["route"]["policies"]["jwtAuth"] = door
        config["routes"].append(entry["route"])

    studio = next(e for e in config["mcp"]["endpoints"] if e["path"] == "/studio/mcp")
    studio["targets"] = [
        t for t in studio["targets"] if t["name"] in ("paperclip", "openpanel")
    ]
    for target in studio["targets"]:
        target["mcp"].update(
            host="127.0.0.1", port=UPSTREAM, path=f"/mcp/{target['name']}"
        )

    for route in config["routes"]:
        if "backends" in route:
            route["backends"] = [{"host": f"127.0.0.1:{UPSTREAM}"}]
    return config


def cases(issuer, stranger, door):
    """Every request, with the status it must get."""
    home, audience = door["issuer"], door["audiences"][0]

    def client(namespace, account):
        return issuer.token(namespace, account, home, audience)

    studio_os = client("studio-os-prod", "studio-os")
    others = {
        "founder": client("ai-agentgateway", "mcp-client-founder"),
        "agents": client("ai-agentgateway", "mcp-client-agents"),
        "prober": client("studio-prober-prod", "studio-prober"),
        "namesake": client("studio-os-staging", "studio-os"),
    }
    repository = "/github/repos/jterrazz/example"
    run_path = f"{repository}/actions/runs"
    allowed = [
        run_path,
        f"{run_path}?per_page=20&page=2",
        f"{run_path}/12",
        f"{run_path}/12/jobs?per_page=100",
        f"{repository}/actions/workflows/main.yaml/runs?status=success",
        f"{repository}/actions/jobs/34",
        f"{repository}/deployments?environment=prod",
        f"{repository}/deployments/56",
        f"{repository}/deployments/56/statuses",
        f"{repository}/commits?sha=main",
        f"{repository}/commits/0a1b2c",
        f"{repository}/commits/0a1b2c/pulls",
        f"{repository}/dependabot/alerts?state=open&per_page=100&after=a%2Bb%3D",
        f"{repository}/git/trees/HEAD?recursive=1",
        f"{repository}/contents/bun.lock",
        f"{repository}/contents/apps/web/bun.lock",
        "/github/advisories?ecosystem=npm&type=malware&affects=kit%401.0.0",
    ]
    refused = [
        "/github",
        "/github/",
        "/github/user",
        "/github/user/repos",
        "/github/graphql",
        "/github/repos/jterrazz/example",
        "/github/repos/stranger/example/actions/runs",
        "/github/repos/jterrazz-stranger/example/actions/runs",
        f"{repository}/contents/README.md",
        f"{repository}/contents/bun.lock.txt",
        f"{repository}/contents/bunxlock",
        f"{repository}/contents/.hidden/bun.lock",
        f"{repository}/contents/../actions/bun.lock",
        f"{repository}/dependabot/alerts/1",
        f"{repository}/dependabot/secrets",
        f"{repository}/git/trees/main",
        f"{repository}/advisories",
        "/github/advisories/GHSA-aaaa-bbbb-cccc",
        "/github/repos/stranger/example/contents/bun.lock",
        f"{repository}/actions/secrets",
        f"{repository}/actions/artifacts",
        f"{run_path}/12/logs",
        f"{run_path}/12/rerun",
        f"{repository}/actions/jobs/34/logs",
        f"{repository}/pulls",
        f"{run_path}/",
        f"{run_path}/../../../../../user",
        f"{run_path}/%2e%2e/secrets",
        f"{run_path}%2f..%2fsecrets",
        f"{run_path}%0a",
        "/github/repos/jterrazz/../../user/actions/runs",
        "/github/repos/jterrazz/../actions/runs",
        "/github/repos/jterrazz/%2e%2e/actions/runs",
        "/github/repos//jterrazz/example/actions/runs",
        f"{repository}/commits/../pulls",
        f"/github/user?x={run_path}",
    ]
    rows = [("GET", path, studio_os, 200) for path in allowed]
    rows += [("GET", path, studio_os, 403) for path in refused]
    rows += [
        (method, run_path, studio_os, 403)
        for method in ("POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS")
    ]
    articles = "/signews/articles"
    rows += [
        ("GET", path, studio_os, 200)
        for path in (
            articles,
            f"{articles}?limit=20&country=fr&cursor=a%2Bb%3D",
            f"{articles}?path=/api/ready",
        )
    ]
    rows += [
        ("GET", path, studio_os, 403)
        for path in (
            "/signews",
            "/signews/",
            "/signews/ready",
            "/signews/api/articles",
            f"{articles}/",
            f"{articles}/12",
            f"{articles}-drafts",
            f"{articles}/../ready",
            f"{articles}/%2e%2e/ready",
            f"{articles}%2f..%2fready",
            f"{articles}%0a",
            "/signews//articles",
            "/signews/../github/user",
            f"/signews/ready?x={articles}",
        )
    ]
    rows += [
        (method, articles, studio_os, 403)
        for method in ("POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS")
    ]
    incidents = "/gitguardian/v1/incidents/secrets"
    rows += [
        ("GET", path, studio_os, 200)
        for path in (
            incidents,
            f"{incidents}?status=TRIGGERED&per_page=100&cursor=a%2Bb%3D",
            f"{incidents}/12?with_occurrences=20",
            f"{incidents}/12/notes?per_page=100",
        )
    ]
    scan = "/gitguardian/v1/scan"
    writes = (
        scan,
        f"{incidents}/12/resolve",
        f"{incidents}/12/ignore",
        f"{incidents}/12/reopen",
        f"{incidents}/12/notes",
    )
    rows += [("POST", path, studio_os, 200) for path in writes]
    rows += [
        ("GET", path, studio_os, 403)
        for path in (
            "/gitguardian",
            "/gitguardian/v1/incidents",
            f"{incidents}/",
            f"{incidents}/12/",
            f"{incidents}/twelve",
            f"{incidents}/12/resolve",
            f"{incidents}/12/notes/3",
            f"{incidents}/12/activity-logs",
            f"{incidents}/../../api_tokens/self",
            f"{incidents}%0a",
            scan,
            "/gitguardian/v1/api_tokens",
            "/gitguardian/v1/members",
            "/gitguardian/v1/quotas",
            "/gitguardian/v1/secrets",
            f"/gitguardian/v1/occurrences/secrets?x={incidents}",
        )
    ]
    rows += [
        ("POST", path, studio_os, 403)
        for path in (
            f"{incidents}/12",
            f"{incidents}/12/share",
            f"{incidents}/12/unshare",
            f"{incidents}/12/assign",
            f"{incidents}/12/grant_access",
            f"{incidents}/12/resolve/",
            f"{incidents}/12/resolve%0a",
            f"{incidents}/12/../13/share",
            f"{scan}/create-incidents",
            "/gitguardian/v1/multiscan",
            "/gitguardian/v1/api_tokens",
            "/gitguardian/v1/invitations",
            "/gitguardian/v1/secrets",
            f"/gitguardian/v1/members?x={scan}",
        )
    ]
    rows += [
        (method, path, studio_os, 403)
        for method in ("PUT", "PATCH", "DELETE")
        for path in (f"{incidents}/12", f"{incidents}/12/notes/3", *writes)
    ]
    rows += [("POST", path, token, 403) for path in writes for token in others.values()]
    rows += [("POST", path, "", 401) for path in writes]
    rows += [
        (method, incidents, studio_os, 403)
        for method in ("POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS")
    ]
    reads = (run_path, articles, incidents)
    rows += [("GET", path, token, 403) for path in reads for token in others.values()]
    rows += [
        ("GET", path, token, 401)
        for path in reads
        for token in (
            "",
            "forged",
            stranger.token("studio-os-prod", "studio-os", home, audience),
            issuer.token("studio-os-prod", "studio-os", home, "another-audience"),
            issuer.token("studio-os-prod", "studio-os", home, audience, -600),
        )
    ]
    return {
        "routes": rows,
        "clients": {"studio-os": studio_os, **others},
        "tools": {
            "paperclip": sorted(READS | WRITES),
            "openpanel": sorted(ANALYTICS | UNREVIEWED),
        },
        "upstream": UPSTREAM,
        "tokens": TOKENS,
    }


def verify(result):
    failures = []

    def expect(label, actual, wanted):
        if actual != wanted:
            failures.append(f"{label}: expected {wanted}, got {actual}")

    for row in result["routes"]:
        label = f"{row['method']} {row['path']}"
        expect(label, row["status"], row["expected"])
        reached = row["expected"] == 200
        expect(f"{label} reaches its upstream", bool(row["seen"]), reached)
        if not reached:
            continue
        prefix = next(p for p in ROUTES if row["path"].startswith(f"{p}/"))
        host, root, credential = ROUTES[prefix]
        for seen in row["seen"]:
            path = root + row["path"].removeprefix(prefix)
            expect(f"{label} path", seen["path"], path)
            expect(f"{label} token", seen["authorization"], credential)
            expect(f"{label} host", seen["host"], host)
            expect(f"{label} override", seen["override"], None)

    def tools(target, names):
        return {f"{target}_{name}" for name in names}

    agents = tools(
        "paperclip",
        {
            "paperclip_search_tasks",
            "paperclip_read_task",
            "paperclip_list_agents",
            "paperclip_add_comment",
        },
    ) | tools("openpanel", ANALYTICS)
    everything = tools("paperclip", READS | WRITES) | tools(
        "openpanel", ANALYTICS | UNREVIEWED
    )
    # invariant: no OpenPanel tool, the analytics overview included.
    studio_os = tools("paperclip", READS)
    grants = {
        "studio-os": (studio_os, studio_os),
        "agents": (agents, agents),
        "founder": (everything, everything),
        "prober": (everything, set()),
        "namesake": (set(), set()),
    }
    for name, (listed, callable_) in grants.items():
        got = result["mcp"][name]
        expect(f"{name} lists", got["listed"], sorted(listed))
        expect(f"{name} calls", got["called"], sorted(callable_))
        expect(f"{name} reaches a server with", got["reached"], sorted(callable_))
    expect(
        "each server receives its own credential",
        result["credentials"],
        [
            ["openpanel", f"Bearer {TOKENS['OPENPANEL']}"],
            ["paperclip", f"Bearer {TOKENS['PAPERCLIP']}"],
        ],
    )
    return failures


def main():
    manifest = read("manifest.yaml")["runtime"]
    name = f"agentgateway-proof-{uuid.uuid4().hex[:8]}"
    with tempfile.TemporaryDirectory() as directory:
        tmp = Path(directory)
        issuer, stranger = Issuer(tmp, "issuer.pem"), Issuer(tmp, "stranger.pem")
        config = configuration(issuer)
        door = config["mcp"]["policies"]["jwtAuth"]
        root = tmp / "root"
        for path, value in {
            "app/config.yaml": json.dumps(config),
            "secrets/GITGUARDIAN_TOKEN": TOKENS["GITGUARDIAN"],
            "secrets/GITHUB_READ_TOKEN": TOKENS["GITHUB"],
            "secrets/OPENPANEL_MCP_TOKEN": TOKENS["OPENPANEL"],
            "secrets/UI_HTPASSWD": "fixture:{SHA}fixture",
            "run/paperclip/access-token": TOKENS["PAPERCLIP"],
        }.items():
            (root / path).parent.mkdir(parents=True, exist_ok=True)
            (root / path).write_text(value)
        request = json.dumps(cases(issuer, stranger, door))
        try:
            docker(
                *("create", "--name", name, "--network", "none"),
                *(manifest["agentgateway"]["image"], *manifest["agentgateway"]["args"]),
            )
            # outside: a remote Docker daemon cannot bind the checkout.
            for folder in ("app", "secrets", "run"):
                docker("cp", "-q", f"{root / folder}/.", f"{name}:/{folder}")
            docker("start", name)
            probe = subprocess.run(
                [
                    *("docker", "run", "--rm", "-i", "--network", f"container:{name}"),
                    *(manifest["renew"]["image"], "python3", "-IBc"),
                    (UNIT / "tests/authorization_probe.py").read_text(),
                ],
                input=request,
                check=False,
                capture_output=True,
                text=True,
                timeout=180,
            )
            if probe.returncode:
                logs = subprocess.run(
                    ["docker", "logs", name],
                    check=False,
                    capture_output=True,
                    text=True,
                )
                raise SystemExit(probe.stderr + logs.stdout[-3000:] + logs.stderr)
        finally:
            subprocess.run(
                ["docker", "rm", "--force", name], check=False, capture_output=True
            )
    result = json.loads(probe.stdout)
    failures = verify(result)
    for failure in failures:
        print(f"  ✗ {failure}")
    print(
        f"gateway authorization: {len(result['routes'])} HTTP requests, "
        f"{len(result['mcp'])} MCP clients, {len(failures)} failed"
    )
    raise SystemExit(bool(failures))


if __name__ == "__main__":
    main()
