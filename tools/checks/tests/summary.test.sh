#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 -B - <<'PY'
from contextlib import redirect_stdout
from io import StringIO
from summary import CHECKS, GATES, summarize
env = dict(PLATFORM="true", CHECK="success", DEPLOY="success", GITHUB_SHA="0"*40)
rows = [dict(name=name, conclusion="success", run_attempt=1) for name in [*("check / " + n for n in CHECKS), *GATES]]
with redirect_stdout(StringIO()) as output:
    assert summarize(rows,env)
    assert not summarize(rows[:-1],env)
    assert not summarize(rows+[dict(rows[-1],conclusion="failure",run_attempt=2)],env)
    assert summarize(rows[:len(CHECKS)],dict(env,PLATFORM="false",DEPLOY="skipped"))
assert "missing evidence" in output.getvalue() and "Deploy finished" in output.getvalue()
PY
