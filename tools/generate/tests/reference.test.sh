#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 -B - <<'PY'
import json
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

import reference

with TemporaryDirectory() as work:
    root = reference.KUBERNETES = Path(work)
    host = root / "host/manifest.yaml"
    first = root / "services/a/one/manifest.yaml"
    last = root / "services/b/two/manifest.yaml"
    for path in (last, first, host):
        path.parent.mkdir(parents=True)
        path.write_text(f"name: {path.parent.name}\n")

    with patch("subprocess.Popen", wraps=subprocess.Popen) as calls:
        assert [unit["name"] for unit in reference.units()] == ["host", "one", "two"]
    assert calls.call_count == 1, calls.call_count

    first.write_text("name: one\n---\nname: misplaced\n")
    last.write_text("")
    try:
        reference.units()
    except json.JSONDecodeError as error:
        assert error.msg == "Extra data"
    else:
        raise AssertionError("A second document must not take the next file's place")
PY
