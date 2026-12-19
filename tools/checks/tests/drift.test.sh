#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 -B - <<'PY'
from contextlib import redirect_stdout
from io import StringIO
import json
from drift import HOST, FIELDS, clean

counts = dict.fromkeys(FIELDS, 0)
counts["ok"] = 1
def report(host=HOST, **changes):
    return json.dumps(dict(stats={host: {**counts, **changes}}, tasks=["fixture-canary"]))

with redirect_stdout(StringIO()) as output:
    good = report()
    assert clean(good, 0) and clean(good, 0)
    assert not clean(good, 1)
    for field in ("changed", "failures", "ignored", "rescued", "unreachable"):
        assert not clean(report(**{field: 1}), 0)
    for bad in ("", "{}", "{", good+good, good.replace('"ok": 1','"ok": 0, "ok": 1'),
                report("other"),report(ok=0),report(ok=True),report(changed=None)):
        assert not clean(bad, 0)
    assert "fixture-canary" not in output.getvalue()
PY
