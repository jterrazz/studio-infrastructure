"""Translate only the Grafana pipeline we can exercise faithfully in vmalert-tool."""

import hashlib
import json
import platform
import re
import subprocess
import tarfile
import tempfile
from pathlib import Path

ROOT = Path("src/kubernetes")


def checked_archive(name, url, expected):
    cache = Path.home() / ".cache/studio" / name

    def verify(path):
        digest = hashlib.sha256()
        with path.open("rb", buffering=0) as source:
            while block := source.read(128 * 1024):
                digest.update(block)
        if digest.hexdigest() != expected:
            raise ValueError(f"Bad checksum for {cache}")

    if cache.exists():
        verify(cache)
        return cache

    cache.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=cache.parent) as work:
        download = Path(work) / name
        download.touch(mode=0o600)
        subprocess.run(
            ["curl", "-fsSL", "--retry", "3", "-o", download, url], check=True
        )
        verify(download)
        download.replace(cache)
    return cache


def tool():
    pin = read("versions.yaml")["tools"]["vmutils"]
    version = pin["version"]
    arch = {"aarch64": "arm64", "x86_64": "amd64"}.get(
        platform.machine(), platform.machine()
    )
    target = f"{platform.system().lower()}-{arch}"
    name = f"vmutils-{target}-{version}.tar.gz"
    url = f"https://github.com/VictoriaMetrics/VictoriaMetrics/releases/download/{version}/{name}"
    return checked_archive(name, url, pin["sha256"][target])


def read(path):
    return json.loads(
        subprocess.check_output(
            ["yq", "--yaml-fix-merge-anchor-to-spec=true", "-o=json", ".", path]
        )
    )


def translate(rule):
    a, b, c = rule["data"]
    if [q["refId"] for q in (a, b, c)] != ["A", "B", "C"] or rule["condition"] != "C":
        raise ValueError(rule["uid"])
    if b["datasourceUid"] != "__expr__" or c["datasourceUid"] != "__expr__":
        raise ValueError(rule["uid"])
    if b["model"] != {
        "refId": "B",
        "type": "reduce",
        "expression": "A",
        "reducer": "last",
    }:
        raise ValueError(rule["uid"])
    threshold = c["model"]
    if threshold["type"] != "threshold" or threshold["expression"] != "B":
        raise ValueError(rule["uid"])
    (condition,) = threshold["conditions"]
    evaluator = condition["evaluator"]
    op = {"gt": ">", "lt": "<"}[evaluator["type"]]
    (number,) = evaluator["params"]
    if a["datasourceUid"] == "victoria-logs":
        return None
    if a["datasourceUid"] != "victoria-metrics" or a["model"]["instant"] is not True:
        raise ValueError(rule["uid"])
    return {
        "alert": rule["uid"],
        "expr": f"({a['model']['expr']}) {op} {number}",
        "for": rule["for"],
    }


def groups():
    seen = set()
    for path in sorted(ROOT.glob("**/telemetry/alerts/*.yaml")):
        (group,) = read(path)["groups"]
        for rule in group["rules"]:
            uid = rule["uid"]
            if (
                not re.fullmatch("[a-z0-9-]{1,40}", uid)
                or uid in seen
                or rule.get("isPaused")
            ):
                raise ValueError(uid)
            seen.add(uid)
        yield path, group


def cases(test, uid):
    inputs = [{"series": key, "values": value} for key, value in test["series"].items()]
    checks = []
    for at, labels in test["expect"].items():
        checks.append(
            {
                "eval_time": at,
                "alertname": uid,
                "exp_alerts": [{"exp_labels": row} for row in labels],
            }
        )
    if not any(row["exp_alerts"] for row in checks) or not any(
        not row["exp_alerts"] for row in checks
    ):
        raise ValueError(f"{uid} needs a firing and a quiet case")
    return {"interval": "1m", "input_series": inputs, "alert_rule_test": checks}


def run(tmp):
    rules, tests = [], []
    for path, group in groups():
        metrics = [item for rule in group["rules"] if (item := translate(rule))]
        if not metrics:
            continue
        fixtures = read(path.parents[2] / "tests" / f"{path.stem}.cases.yaml")
        for rule in metrics:
            uid = rule["alert"]
            tests.append(cases(fixtures.pop(uid), uid))
        if fixtures or group["interval"] != "1m":
            raise ValueError(path)
        rules.append({"name": str(path), "interval": "1m", "rules": metrics})
    (tmp / "rules.yaml").write_text(json.dumps({"groups": rules}))
    (tmp / "cases.yaml").write_text(
        json.dumps({"rule_files": ["rules.yaml"], "tests": tests})
    )
    with tarfile.open(tool()) as archive:
        archive.extract("vmalert-tool-prod", tmp, filter="data")
    subprocess.run(
        [
            "./vmalert-tool-prod",
            "unittest",
            "--disableAlertgroupLabel",
            "--files=cases.yaml",
        ],
        cwd=tmp,
        check=True,
    )


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as work:
        run(Path(work))
