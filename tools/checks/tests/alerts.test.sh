#!/bin/bash
# invariant: verify every byte before using a cached archive or publishing a download.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 -B - <<'PY'
import hashlib
import tempfile
import tracemalloc
from pathlib import Path
from unittest import TestCase
from unittest.mock import patch

import alerts

payload = b"x" * (2 * 1024 * 1024) + b"!"
digest = hashlib.sha256(payload).hexdigest()
pin = {"version": "fixture", "sha256": {"linux-arm64": digest}}

def download(command, check):
    assert command[0] == "curl" and check
    Path(command[command.index("-o") + 1]).write_bytes(payload)

with tempfile.TemporaryDirectory() as home, patch.object(Path, "home", return_value=Path(home)), \
        patch.object(alerts.platform, "system", return_value="Linux"), \
        patch.object(alerts.platform, "machine", return_value="aarch64"), \
        patch.object(alerts, "read", return_value={"tools": {"vmutils": pin}}), \
        patch.object(alerts.subprocess, "run", side_effect=download) as curl:
    tracemalloc.start()
    tracemalloc.reset_peak()
    baseline = tracemalloc.get_traced_memory()[0]
    cache = alerts.tool()
    assert alerts.tool() == cache
    peak = tracemalloc.get_traced_memory()[1] - baseline
    tracemalloc.stop()
    assert peak < len(payload), f"Buffered the archive ({peak} bytes)"
    assert cache.stat().st_mode & 0o077 == 0
    with cache.open("r+b") as output:
        output.seek(-1, 2)
        output.write(b"?")
    with TestCase().assertRaisesRegex(ValueError, "checksum"):
        alerts.tool()
    curl.assert_called_once()
    cache.unlink()
    payload = b"incomplete"
    with TestCase().assertRaisesRegex(ValueError, "checksum"):
        alerts.tool()
    assert not list(cache.parent.iterdir())
PY
