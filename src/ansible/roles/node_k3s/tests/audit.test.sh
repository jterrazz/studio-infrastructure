#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../files"
python3 -B - <<'PY'
from audit import collect
import json, tempfile
from pathlib import Path
with tempfile.TemporaryDirectory() as tmp:
    logs = Path(tmp)
    local, archive = logs/"local", logs/"archive"
    event = dict(stage="ResponseComplete", verb="get", objectRef=dict(resource="secrets",name="sentinel"),
                 stageTimestamp="2026-12-17T00:00:00Z", auditID="sentinel",user=dict(username="sentinel"),requestURI="sentinel")
    path = logs/"audit.log"
    path.write_text(json.dumps(event)+"\n")
    collect(logs,local,archive)
    event.update(responseStatus=dict(code=403,message="sentinel denied request"))
    with path.open("a") as out:
        out.write(json.dumps(event)+"\n")
    path.rename(logs/"audit-1.log")
    path.write_text('{"stage":"RequestReceived"}\n')
    collect(logs,local,archive)
    collect(logs,local,archive)
    for folder in (local,archive):
        rows = next(folder.glob("*.log")).read_text()
        assert rows.count("secret-read")==rows.count("admission-denied")==1
        assert "sentinel" not in rows
PY
