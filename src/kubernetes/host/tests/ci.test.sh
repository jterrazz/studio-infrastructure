#!/bin/bash
# invariant: usage comes from GitHub. A spending target is a policy, outside the measurements.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 - <<'PY'
import runpy

render = runpy.run_path("hooks/receive.py")["render"]
report = dict(included=2000, repositories={"example": [1, 120]})
for available in (0, 1):
    snapshot = dict(report, available=available, linux_minutes=90, usage_minutes=140)
    lines = render(snapshot, 150).splitlines()
    assert f"studio_ci_billing_available {available}" in lines
    assert "studio_ci_included_minutes 2000" in lines
    assert ("studio_ci_linux_minutes 90" in lines) == bool(available)
    assert ("studio_ci_usage_minutes 140" in lines) == bool(available)
    assert all("budget" not in line for line in lines)
PY
