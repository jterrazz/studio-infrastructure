"""Inside the isolated test network, collect verdicts without storing webhook bodies."""
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
from pathlib import Path
import sys
import time
from urllib.request import Request, urlopen


class Receiver(BaseHTTPRequestHandler):
    def do_POST(self):
        batch = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        for alert in batch["alerts"]:
            labels = alert["labels"]
            if labels["alertname"] == "Alert chain heartbeat" and batch["receiver"] == "studio-alerts-heartbeat":
                if alert["status"] == "firing" and alert["values"]["C"] == 1 and abs(time.time() - alert["values"]["B"]) < 120:
                    Path("fresh").touch()
            if labels["grafana_folder"] == "Tests" and batch["receiver"] == "studio-alerts":
                Path(labels["alertname"] + "-" + alert["status"]).touch()
        self.send_response(200)
        self.end_headers()


def api(path, method="GET"):
    request = Request("http://grafana:3000/api/" + path, method=method)
    # outside: the disposable image's default account, accessible only to the test containers.
    import base64
    request.add_header("Authorization", "Basic " + base64.b64encode(b"admin:admin").decode())
    with urlopen(request, timeout=5) as response:
        return json.load(response)


def wait(condition):
    for _ in range(150):
        try:
            if condition():
                return
        except OSError:
            pass
        time.sleep(1)
    raise RuntimeError(f"Timed out waiting for {condition.__name__}")


def loaded():
    rules = api("v1/provisioning/alert-rules")
    return sorted(rule["uid"] for rule in rules) == json.loads(Path("/test/expected").read_text())


def notified():
    return Path("fresh").exists() and all(Path(name + "-firing").exists() for name in ("DatasourceError", "DatasourceNoData", "alive"))


if len(sys.argv) == 1:
    HTTPServer(("", 8000), Receiver).serve_forever()
else:
    wait(loaded)
    metric = f"studio_prober_last_cycle_timestamp_seconds {int(time.time())}\n".encode()
    with urlopen("http://vm:8428/api/v1/import/prometheus", data=metric, timeout=5) as response:
        assert response.status == 204
    wait(notified)
    api("admin/provisioning/alerting/reload", "POST")
    wait(loaded)
    print("All UIDs before and after reload, threshold, NoData and Error delivered")
