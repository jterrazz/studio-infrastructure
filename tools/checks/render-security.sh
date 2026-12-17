#!/bin/bash
# invariant: review findings by rule and object. An unrelated fix cannot buy a new exception.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/objects"
python3 - "$work/objects" 3<&0 <<'PY'
from pathlib import Path
import json
import re
import subprocess
import sys
import os
for doc in os.fdopen(3).read().split("\n---\n"):
    if not doc.strip():
        continue
    meta = subprocess.check_output(["yq", "-o=json", "[.kind, .metadata.namespace, .metadata.name]", "-"], input=doc.encode())
    kind, namespace, name = json.loads(meta)
    if not kind:
        continue
    tag = f"{kind}.{namespace or 'default'}.{name}".replace(":", "_")
    if not re.fullmatch(r"[a-zA-Z0-9._-]+", tag):
        raise SystemExit("Unsafe object name")
    with (Path(sys.argv[1]) / (tag + ".yaml")).open("x") as f:
        f.write(doc)
PY
trivy config --skip-check-update --quiet --severity HIGH,CRITICAL --format json "$work/objects" |
    jq -er '
        if ([.Results[] | .MisconfSummary.Successes] | add) > 0 then
            .Results[] | .Target as $file | .Misconfigurations[]? |
            [.ID, ($file | split("/") | last | rtrimstr(".yaml"))] | @tsv
        else error("Trivy did not inspect any resources") end
    ' | LC_ALL=C sort >"$work/observed"
diff -u tools/checks/trivy.tsv "$work/observed"
