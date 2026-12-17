"""Run both Grafana releases with only a local webhook, VM and VL on an internal network."""

import copy
import hashlib
import json
import runpy
import subprocess
import tempfile
import uuid
from pathlib import Path

proof = runpy.run_path("tools/checks/alerts.py")


def docker(*args):
    return subprocess.check_output(["docker", *args], text=True).strip()


def plugin(tmp):
    archive = Path.home() / ".cache/studio/logs-0.36.1.zip"
    archive.parent.mkdir(parents=True, exist_ok=True)
    if not archive.exists():
        subprocess.run(
            [
                "curl",
                "-fsSL",
                "--retry",
                "3",
                "-o",
                archive,
                "https://grafana.com/api/plugins/victoriametrics-logs-datasource/versions/0.36.1/download?os=linux&arch=arm64",
            ],
            check=True,
        )
    if (
        hashlib.sha256(archive.read_bytes()).hexdigest()
        != "f2eb7cc22d034009448ea6a97e715391dabcbd54b146ebf110d3ba2322396bfa"
    ):
        raise ValueError("Unexpected VictoriaLogs plugin")
    subprocess.run(["unzip", "-q", archive, "-d", tmp / "plugins"], check=True)


def provision(tmp):
    for directory in ("alerting", "datasources"):
        (tmp / directory).mkdir()
    sources = [
        {"name": uid, "uid": uid, "type": kind, "url": url, "access": "proxy"}
        for uid, kind, url in [
            ("victoria-metrics", "prometheus", "http://vm:8428"),
            ("victoria-logs", "victoriametrics-logs-datasource", "http://vl:9428"),
        ]
    ]
    (tmp / "datasources/test.yaml").write_text(
        json.dumps({"apiVersion": 1, "datasources": sources})
    )
    groups = []
    for path, group in proof["groups"]():
        unit = path.parents[2]
        folder = (
            "Host"
            if unit.name == "host"
            else f"Services/{unit.parent.name}/{unit.name}"
        )
        groups.append(dict(group, folder=folder, name=path.stem, interval="10s"))
    # invariant: exercise the watchdog in isolation without sending an unconfigured production ping.
    (watchdog,) = proof["read"](Path(__file__).with_name("watchdog.yaml"))["groups"]
    groups.append(
        dict(
            watchdog,
            folder="Services/telemetry/grafana",
            name="alerting",
            interval="10s",
        )
    )
    sample = next(
        rule
        for group in groups
        for rule in group["rules"]
        if rule["data"][0]["datasourceUid"] == "victoria-metrics"
    )
    probes = []
    for name, expr in [
        ("empty", "missing_fixture"),
        ("broken", "bad("),
        ("alive", "vector(1)"),
    ]:
        rule = dict(
            copy.deepcopy(sample),
            uid=name,
            title=name,
            annotations={},
            noDataState="NoData",
            execErrState="Error",
            **{"for": "0s"},
        )
        rule["data"][0]["model"]["expr"] = expr
        rule["data"][2]["model"]["conditions"][0]["evaluator"] = {
            "type": "gt",
            "params": [0],
        }
        probes.append(rule)
    groups.append(
        {
            "orgId": 1,
            "name": "proof",
            "folder": "Tests",
            "interval": "10s",
            "rules": probes,
        }
    )
    template = Path(__file__).parents[1] / "upstream/contact-point-slack.yaml"
    local = template.read_text()
    policy = tmp / "policy.yaml"
    policy.write_text(
        local.replace(
            "studio-alerts.studio-alerts-prod.svc.cluster.local:8080", "receiver:8000"
        )
    )
    config = proof["read"](policy)
    (root,) = config["policies"]
    error, missing, beat, warning = root["routes"]
    assert error["group_by"] == ["alertname", "datasource_uid"]
    assert missing["object_matchers"] == [["alertname", "=", "DatasourceNoData"]]
    assert beat["repeat_interval"] == "5m" and warning["repeat_interval"] == "24h"
    assert root["group_wait"] == "0s" and root["group_interval"] == "1m"
    config["groups"] = groups
    (tmp / "next.json").write_text(json.dumps(config))
    # invariant: rehearse the upgrade from an active namespace route with a local stand-in.
    del config["deleteContactPoints"]
    config["contactPoints"].append(
        {
            "orgId": 1,
            "name": "slack",
            "receivers": [
                {
                    "uid": "slack",
                    "type": "webhook",
                    "settings": {"url": "http://receiver:8000"},
                }
            ],
        }
    )
    root["routes"].append(
        {
            "receiver": "slack",
            "object_matchers": [["namespace", "=", "studio-alerts-prod"]],
        }
    )
    (tmp / "alerting/test.yaml").write_text(json.dumps(config))
    (tmp / "expected").write_text(
        json.dumps(sorted(rule["uid"] for g in groups for rule in g["rules"]))
    )


def run(tmp, version, vm):
    network = "alerts-" + uuid.uuid4().hex
    docker("network", "create", "--internal", network)
    names = []
    docker("volume", "create", network)

    def start(alias, *args, files=()):
        names.append(network + alias)
        docker(
            "create",
            "--name",
            names[-1],
            "--network",
            network,
            "--network-alias",
            alias,
            *args,
        )
        for source, target in files:
            docker("cp", str(source), names[-1] + ":" + target)
        docker("start", names[-1])
        if alias == "receiver":
            docker("exec", names[-1], "cp", "-r", "/test/alerting/.", "/shared")

    try:
        start("vm", "victoriametrics/victoria-metrics:v" + vm)
        start("vl", "victoriametrics/victoria-logs:v1.56.0")
        start(
            "receiver",
            "-v",
            network + ":/shared",
            "python:3.13-alpine",
            "python",
            "/receiver.py",
            files=[
                (tmp, "/test"),
                (Path(__file__).with_name("receiver.py").resolve(), "/receiver.py"),
            ],
        )
        start(
            "grafana",
            "-v",
            network + ":/etc/grafana/provisioning/alerting:ro",
            "-e",
            "GF_PATHS_PLUGINS=/plugins",
            "-e",
            "GF_PLUGINS_PREINSTALL_DISABLED=true",
            "grafana/grafana:" + version,
            files=[
                (f"{tmp}/datasources/.", "/etc/grafana/provisioning/datasources"),
                (tmp / "plugins", "/plugins"),
            ],
        )
        print(
            version,
            docker("exec", network + "receiver", "python", "/receiver.py", "verify"),
        )
    finally:
        subprocess.run(
            ["docker", "rm", "-f", *names], stdout=subprocess.DEVNULL, check=False
        )
        docker("network", "rm", network)
        docker("volume", "rm", network)


(Path.home() / ".cache/studio").mkdir(parents=True, exist_ok=True)
with tempfile.TemporaryDirectory(dir=Path.home() / ".cache/studio") as work:
    root = Path(work)
    provision(root)
    plugin(root)
    for grafana, store in [("13.2.4", "1.153.0"), ("13.4.0", "1.158.0")]:
        run(root, grafana, store)
