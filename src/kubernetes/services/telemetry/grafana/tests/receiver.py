"""Inside the isolated test network, collect verdicts without storing webhook bodies."""

import json
import sys
import time
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from urllib.request import Request, urlopen


class Receiver(BaseHTTPRequestHandler):
    def do_POST(self):
        batch = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        for alert in batch["alerts"]:
            labels = alert["labels"]
            if (
                labels["alertname"] == "Alert chain heartbeat"
                and batch["receiver"] == "studio-alerts-heartbeat"
                and alert["status"] == "firing"
                and alert["values"]["C"] == 1
                and abs(time.time() - alert["values"]["B"]) < 120
            ):
                Path("fresh").touch()
            if (
                labels["grafana_folder"] == "Tests"
                and batch["receiver"] == "studio-alerts"
            ):
                Path(labels["alertname"] + "-" + alert["status"]).touch()
        self.send_response(200)
        self.end_headers()


def api(path, method="GET"):
    request = Request("http://grafana:3000/api/" + path, method=method)
    # outside: the disposable image's default account, accessible only to the test containers.
    import base64

    request.add_header(
        "Authorization", "Basic " + base64.b64encode(b"admin:admin").decode()
    )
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


def log_cases():
    from urllib.parse import urlencode

    queries = {
        rule["uid"]: rule["data"][0]["model"]["expr"]
        for rule in api("v1/provisioning/alert-rules")
        if rule["uid"].startswith("cli-proxy-api-")
    }
    lines = [
        "credential refresh failed",
        "invalid_grant",
        "Token refresh attempt succeeded",
        "gin_logger 503 | POST",
        "gin_logger 500 | POST",
        "gin_logger 502 | GET",
        "gin_logger 200 | POST",
    ]
    samples = [
        {"k8s.container.name": name, "_msg": line}
        for line in lines
        for name in ("cli-proxy-api", "unrelated")
    ]
    payload = "\n".join(map(json.dumps, samples)).encode()
    request = Request(
        "http://vl:9428/insert/jsonline?_stream_fields=k8s.container.name",
        data=payload,
        headers={"Content-Type": "application/stream+json"},
    )
    with urlopen(request, timeout=5) as response:
        assert response.status in (200, 204)
    time.sleep(3)
    assert len(queries) == 2
    for uid, expr in queries.items():
        url = "http://vl:9428/select/logsql/stats_query?" + urlencode(
            {"query": expr, "start": "-1h"}
        )
        with urlopen(url, timeout=5) as response:
            (result,) = json.load(response)["data"]["result"]
            assert float(result["value"][1]) == 2, uid


def loaded():
    rules = api("v1/provisioning/alert-rules")
    return sorted(rule["uid"] for rule in rules) == json.loads(
        Path("/test/expected").read_text()
    )


def notified():
    return Path("fresh").exists() and all(
        Path(name + "-firing").exists()
        for name in ("DatasourceError", "DatasourceNoData", "alive")
    )


if len(sys.argv) == 1:
    HTTPServer(("", 8000), Receiver).serve_forever()
else:
    wait(loaded)
    metric = f"studio_prober_last_cycle_timestamp_seconds {int(time.time())}\n".encode()
    with urlopen(
        "http://vm:8428/api/v1/import/prometheus", data=metric, timeout=5
    ) as response:
        assert response.status == 204
    log_cases()
    wait(notified)
    assert "slack" in {item["uid"] for item in api("v1/provisioning/contact-points")}
    target = Path("/shared/test.yaml")
    initial = target.read_bytes()
    target.write_bytes(Path("/test/next.json").read_bytes())
    try:
        api("admin/provisioning/alerting/reload", "POST")
        assert "slack" not in {
            item["uid"] for item in api("v1/provisioning/contact-points")
        }
        api("admin/provisioning/alerting/reload", "POST")
    finally:
        target.write_bytes(initial)
    wait(loaded)
    print("All UIDs before and after reload, threshold, NoData and Error delivered")
