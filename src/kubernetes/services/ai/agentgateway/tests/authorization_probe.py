"""Play every upstream and every client beside the gateway. Read cases, print what happened."""

import http.client
import json
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

CASES = json.load(sys.stdin)
SEEN = []
CALLS = []
CREDENTIALS = set()


class Upstream(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *_):
        pass

    def answer(self, status, body=None):
        data = json.dumps(body).encode() if body is not None else b""
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(data)

    def tool_server(self, target, message):
        CREDENTIALS.add((target, self.headers["Authorization"]))
        method = message.get("method")
        if "id" not in message:
            return self.answer(202)
        if method == "initialize":
            result = {
                "protocolVersion": message["params"]["protocolVersion"],
                "capabilities": {"tools": {}},
                "serverInfo": {"name": "fixture", "version": "1"},
            }
        elif method == "tools/list":
            schema = {"type": "object"}
            result = {
                "tools": [
                    {"name": n, "inputSchema": schema} for n in CASES["tools"][target]
                ]
            }
        else:
            CALLS.append(f"{target}_{message['params']['name']}")
            result = {"content": [{"type": "text", "text": "done"}]}
        self.answer(200, {"jsonrpc": "2.0", "id": message["id"], "result": result})

    def handle_any(self):
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        if self.path.startswith("/mcp/"):
            if self.command != "POST":
                return self.answer(405)
            return self.tool_server(self.path.split("/")[2], json.loads(body))
        SEEN.append(
            {
                "path": self.path,
                "authorization": self.headers["Authorization"],
                "host": self.headers["Host"],
                "override": self.headers["X-HTTP-Method-Override"],
            }
        )
        self.answer(200, {})

    do_GET = do_POST = do_PUT = do_PATCH = do_DELETE = do_HEAD = do_OPTIONS = handle_any


def call(method, path, token="", body=None):
    headers = {"Accept": "application/json, text/event-stream"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    if body is None:
        headers["X-HTTP-Method-Override"] = "DELETE"
    else:
        headers["Content-Type"] = "application/json"
        body = json.dumps(body)
    connection = http.client.HTTPConnection("127.0.0.1", 8080, timeout=20)
    try:
        connection.request(method, path, body, headers)
        response = connection.getresponse()
        return response.status, response.read().decode()
    finally:
        connection.close()


def rpc(token, method, params):
    message = {"jsonrpc": "2.0", "id": 1, "method": method, "params": params}
    status, body = call("POST", "/studio/mcp", token, message)
    if status != 200:
        return {}
    lines = [line[5:] for line in body.splitlines() if line.startswith("data:")]
    for line in lines or [body]:
        if line.strip() and "id" in (answer := json.loads(line)):
            return answer.get("result", {})
    return {}


def ready():
    for _ in range(100):
        try:
            if call("GET", "/health")[0] == 200:
                return
        except OSError:
            pass
        time.sleep(0.1)
    raise SystemExit("The gateway did not start")


def client(token):
    listed = [tool["name"] for tool in rpc(token, "tools/list", {}).get("tools", [])]
    CALLS.clear()
    called = [
        name
        for target, tools in CASES["tools"].items()
        for name in (f"{target}_{tool}" for tool in tools)
        if rpc(token, "tools/call", {"name": name, "arguments": {}}).get("content")
    ]
    return {
        "listed": sorted(listed),
        "called": sorted(called),
        "reached": sorted(CALLS),
    }


server = ThreadingHTTPServer(("127.0.0.1", CASES["upstream"]), Upstream)
threading.Thread(target=server.serve_forever, daemon=True).start()
ready()
routes = []
for method, path, token, expected in CASES["routes"]:
    SEEN.clear()
    status, _ = call(method, path, token)
    routes.append(
        {
            "method": method,
            "path": path,
            "status": status,
            "expected": expected,
            "seen": list(SEEN),
        }
    )
clients = {name: client(token) for name, token in CASES["clients"].items()}
print(
    json.dumps({"routes": routes, "mcp": clients, "credentials": sorted(CREDENTIALS)})
)
