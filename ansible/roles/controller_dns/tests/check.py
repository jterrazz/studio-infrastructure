import json
import subprocess
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import parse_qs, urlsplit

phases = {}
writes = []
rules = [
    {
        "mode": mode,
        "id": str(index),
        "configuration": {"target": target, "value": f"192.0.2.{index}"},
        "scope": {"type": scope},
    }
    for index, (mode, target, scope) in enumerate(
        [
            ("whitelist", "ip", "user"),
            ("block", "ip", "user"),
            ("whitelist", "ip", "zone"),
            ("whitelist", "asn", "user"),
            ("whitelist", "ip", "account"),
        ]
    )
]


class Cloudflare(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, result, **extra):
        self.send_response(200)
        self.end_headers()
        self.wfile.write(
            json.dumps(dict(success=True, result=result, **extra)).encode()
        )

    def do_GET(self):
        path, query = urlsplit(self.path).path, parse_qs(urlsplit(self.path).query)
        if path == "/zones":
            name = query["name"][0]
            self.reply([{"name": name, "id": name, "account": {"id": "studio"}}])
        elif path == "/accounts/studio/firewall/access_rules/rules":
            page = int(query["page"][0])
            self.reply(
                rules[:2] if page == 1 else rules[2:],
                result_info={"total_pages": 2},
            )
        elif path in phases:
            self.reply(phases[path])
        else:
            self.send_response(404)
            self.end_headers()
            self.wfile.write(b'{"errors":[{"code":10003}]}')

    def do_PUT(self):
        writes.append(self.path)
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        rule = body["rules"][0]
        rule.update(id="generated", last_updated="today", version="1")
        if "ratelimit" in rule:
            rule["ratelimit"]["requests_to_origin"] = False
            rule["ratelimit"]["characteristics"].reverse()
        phases[self.path] = body
        self.reply(body)

    def do_DELETE(self):
        writes.append(self.path)
        rules[:] = [r for r in rules if r["id"] != self.path.split("/")[-1]]
        self.reply({})


def run(*options):
    result = subprocess.run(
        [
            "ansible-playbook",
            "-i",
            "localhost,",
            "roles/controller_dns/tests/edge.yml",
            "-e",
            f"fixture=http://127.0.0.1:{server.server_port}",
            "--tags",
            "controller_edge",
            "--diff",
            *options,
        ],
        check=False,
        stdout=subprocess.PIPE,
        text=True,
    )
    print(result.stdout)
    assert result.returncode == 0
    assert "synthetic-credential" not in result.stdout
    return result.stdout


with HTTPServer(("127.0.0.1", 0), Cloudflare) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    preview = run("--check")
    assert not writes and "changed=1" in preview
    assert all(
        field in preview for field in ("http_ratelimit", "private_hosts", "192.0.2.4")
    )
    assert "changed=1" in run()
    expected = [
        f"/zones/{name}/rulesets/phases/{phase}/entrypoint"
        for name in ("jterrazz.com", "sig.news", "spwn.sh")
        for phase in ("http_request_firewall_custom", "http_ratelimit")
    ]
    assert sorted(writes[:6]) == sorted(expected)
    assert writes[6:] == [
        f"/accounts/studio/firewall/access_rules/rules/{i}" for i in [0, 4]
    ]
    writes.clear()
    assert "changed=0" in run() and not writes
    phases[expected[0]]["rules"][0]["enabled"] = False
    assert "changed=1" in run() and writes == expected[:1]
    server.shutdown()
