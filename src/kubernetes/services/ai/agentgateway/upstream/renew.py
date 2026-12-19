"""One writer for Paperclip OAuth and a rolling Kaneo session."""

import datetime
import fcntl
import http.client
import json
import os
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

STATE = Path("/state/grant")
ACCESS = Path("/run/paperclip/access-token")
BOOTSTRAP = Path("/secrets/PAPERCLIP_MCP_OAUTH_JSON")
KANEO = Path("/secrets/KANEO_MCP_TOKEN")
PAPERCLIP = "paperclip.ai-paperclip.svc.cluster.local:3100"
RESOURCE = "https://paperclip.internal.jterrazz.com/mcp/paperclip"
SCOPES = {"paperclip:read", "paperclip:write", "offline_access"}
expiry = 0


def request(server, path, headers, data=None):
    connection = http.client.HTTPConnection(server, timeout=15)
    try:
        connection.request("POST" if data else "GET", path, data, headers)
        response = connection.getresponse()
        if response.status != 200:
            raise ValueError()
        return json.loads(response.read(65536))
    finally:
        connection.close()


def save(path, value):
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as output:
        try:
            output.write(value.encode())
            output.flush()
            os.fsync(output.fileno())
            os.replace(output.name, path)
            descriptor = os.open(path.parent, os.O_DIRECTORY)
            try:
                os.fsync(descriptor)
            finally:
                os.close(descriptor)
        finally:
            Path(output.name).unlink(missing_ok=True)


def rotate():
    initial = json.loads(BOOTSTRAP.read_bytes())
    client = initial["client_id"]
    grant = json.loads(STATE.read_bytes()) if STATE.exists() else {}
    if grant.get("client_id") != client:
        grant = initial
    if not client or not grant.get("refresh_token"):
        raise ValueError()
    host = {"Host": "paperclip.internal.jterrazz.com"}
    if request(PAPERCLIP, "/api/health", host).get("status") != "ok":
        raise ValueError()
    body = json.dumps(
        {
            "grant_type": "refresh_token",
            "resource": RESOURCE,
            "client_id": client,
            "refresh_token": grant["refresh_token"],
        }
    )
    # hazard: replay revokes the grant. An ambiguous exchange requires new consent.
    save(STATE, json.dumps({"client_id": client}))
    tokens = request(
        PAPERCLIP,
        "/mcp/oauth/token",
        {**host, "Content-Type": "application/json"},
        body,
    )
    refresh = tokens["refresh_token"]
    if (
        not refresh
        or refresh == grant["refresh_token"]
        or set(tokens["scope"].split()) != SCOPES
    ):
        raise ValueError()
    save(STATE, json.dumps({"client_id": client, "refresh_token": refresh}))
    if not tokens["access_token"] or tokens["token_type"].lower() != "bearer":
        raise ValueError()
    delay = max(30, min(600, int(tokens["expires_in"]) - 180))
    save(ACCESS, tokens["access_token"])
    return delay


def renew_session():
    result = request(
        "kaneo.workspace-kaneo.svc.cluster.local:5173",
        "/api/auth/get-session",
        {"Authorization": "Bearer " + KANEO.read_text().strip()},
    )
    return int(
        datetime.datetime.fromisoformat(result["session"]["expiresAt"]).timestamp()
    )


def maintain():
    global expiry
    paperclip_due = kaneo_due = 0
    while True:
        if time.monotonic() >= paperclip_due:
            try:
                delay = rotate()
            except (
                ValueError,
                KeyError,
                TypeError,
                OSError,
                http.client.HTTPException,
            ):
                delay = 60
                print("Paperclip rotation unavailable", flush=True)
            paperclip_due = time.monotonic() + delay
        if time.monotonic() >= kaneo_due:
            try:
                expiry = renew_session()
                delay = 3600
            except (
                ValueError,
                KeyError,
                TypeError,
                OSError,
                http.client.HTTPException,
            ):
                delay = 60
                print("Kaneo session unavailable", flush=True)
            kaneo_due = time.monotonic() + delay
        time.sleep(5)


class Metrics(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        if self.path != "/metrics":
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Type", "text/plain; version=0.0.4")
        self.end_headers()
        self.wfile.write(
            f"kaneo_mcp_session_remaining_seconds {expiry - int(time.time())}\n".encode()
        )


if __name__ == "__main__":
    os.umask(0o077)
    with open("/state/writer", "a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if not ACCESS.exists():
            save(ACCESS, "unavailable")
        threading.Thread(target=maintain, daemon=True).start()
        HTTPServer(("", 9090), Metrics).serve_forever()
