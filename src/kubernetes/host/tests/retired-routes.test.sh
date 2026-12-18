#!/bin/bash
# invariant: a retired route keeps its namespace so production and staging never share a counter.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 - <<'PY'
import json
import re
from pathlib import Path

panels = json.loads(Path("telemetry/dashboards/ingress.json").read_text())["panels"]
panel, = (p for p in panels if p.get("title") == "Requests on each retired host, last 7 days")
expr = panel["targets"][0]["expr"]
pattern = re.search(r'"route", "\$1", "router", "([^"]+)"', expr)[1]
for route in (
    "ai-model-gateway-model-gateway-retired-old-api",
    "example-prod-example-retired-web",
    "example-staging-example-retired-web",
):
    router = route + "-0123456789abcdef0123@kubernetescrd"
    match = re.fullmatch(pattern, router)
    assert match and match[1] == route, router
assert not re.fullmatch(pattern, "example-prod-example-web-0123456789abcdef0123@kubernetescrd")
PY
