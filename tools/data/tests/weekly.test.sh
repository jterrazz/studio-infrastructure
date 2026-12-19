#!/bin/bash
# invariant: no proof for stale, skipped, duplicate or incomplete data.
set -euo pipefail
python3 - "$(dirname "$0")/../weekly.py" <<'PY'
from pathlib import Path
import runpy
import sys
import tempfile
import unittest

validate = runpy.run_path(sys.argv[1])["validate"]
volumes = [{"metadata": {"name": "db"}}, {"metadata": {"name": "cache", "annotations": {"studio.jterrazz.com/backup": "none"}}}]
row = "db.age\tfiles\tdb\tns\t-\t1\tok\n"
skip = "-\tskip:declared\tcache\tns\t-\t0\tskipped\n"

class Weekly(unittest.TestCase):
    def test_inventory(self):
        with tempfile.TemporaryDirectory() as work:
            night = Path(work)/"19700101T000000Z"
            night.mkdir()
            (night/"db.age").write_text("x")
            index = night/"index.tsv"
            index.write_text(row+skip)
            validate(night, volumes, 86399)
            for now in (-1,86400):
                with self.assertRaises(ValueError):
                    validate(night, volumes, now)
            for invalid in [row, skip, skip+row+row, skip+skip.replace("cache","db"), skip+row.replace("ok","failed"),skip+row.replace("1","2")]:
                index.write_text(invalid)
                with self.assertRaises(ValueError):
                    validate(night, volumes, 1)

unittest.main(argv=["weekly"])
PY
