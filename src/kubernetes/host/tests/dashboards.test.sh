#!/bin/bash
# invariant: a notification lands on the rule's own population before local filters.
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 - <<'PY'
import json
import subprocess
from pathlib import Path

panels = {}
for path in Path().glob("**/telemetry/dashboards/*.json"):
    uid = f"{path.parents[2].name}-{path.stem}"
    dashboard = json.loads(path.read_text())
    assert uid not in panels and "uid" not in dashboard, uid
    panels[uid] = {}
    pending = dashboard["panels"].copy()
    while pending:
        panel = pending.pop()
        pending.extend(panel.get("panels", []))
        assert panel["id"] not in panels[uid], (uid, panel["id"])
        panels[uid][panel["id"]] = panel
        if panel["type"] != "row":
            assert panel["description"] and panel["fieldConfig"]["defaults"]["unit"], uid

for path in Path().glob("**/telemetry/alerts/*.yaml"):
    content = json.loads(subprocess.check_output(["yq", "-o=json", ".", path]))
    for group in content["groups"]:
        for rule in group["rules"]:
            annotations = rule["annotations"]
            uid, number = annotations["__dashboardUid__"], int(annotations["__panelId__"])
            if rule["uid"] == "grafana-watchdog":
                assert (uid, number) == ("studio-prober-checks", 60)
                continue
            target = panels[uid][number]["targets"][0]
            assert target["expr"] == rule["data"][0]["model"]["expr"], rule["uid"]

# A range projection without _time puts every bucket at the end of the range.
for uid, group in panels.items():
    for panel in group.values():
        for target in panel.get("targets", []):
            if target.get("queryType") == "statsRange":
                for projection in target["expr"].split("| fields ")[1:]:
                    assert "_time" in projection.split("|", 1)[0].replace(" ", "").split(","), (uid, panel["id"])

ingress = panels["host-ingress"]
for number in (50, 53):
    assert "$" not in ingress[number]["targets"][0]["expr"]
assert "sum(" in panels["host-node"][2]["targets"][0]["expr"]
assert "avg(" not in panels["host-node"][2]["targets"][0]["expr"]
for panel in ingress.values():
    for target in panel.get("targets", []):
        expr = target["expr"]
        if "RequestPath" in expr:
            assert 'format "other" as route' in expr
            assert "RequestPath" not in expr.split("| fields", 1)[1]
PY
