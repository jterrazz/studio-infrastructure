#!/bin/bash
# invariant: no proof for stale, skipped, duplicate or incomplete data.
set -euo pipefail
python3 - "$(dirname "$0")/../weekly.py" <<'PY'
from pathlib import Path
import runpy
import sys
import tempfile
import unittest

module = runpy.run_path(sys.argv[1])
validate = module["validate"]
volumes = [{"metadata": {"name": "db"}}, {"metadata": {"name": "cache", "annotations": {"studio.jterrazz.com/backup": "none"}}}]
row = "db.age\tfiles\tdb\tns\t-\t1\tok\n"
skip = "-\tskip:declared\tcache\tns\t-\t0\tskipped\n"

class Weekly(unittest.TestCase):
    def test_inventory(self):
        with tempfile.TemporaryDirectory() as work:
            night = Path(work)/"19700101T000000Z"
            night.mkdir()
            (night/"db.age").write_text("x")
            (night/"counts.tsv.age").write_text("x")
            index = night/"index.tsv"
            index.write_text(row+skip)
            validate(night, volumes, 86399)
            extra = [f"file{i}.age\tsqlite\tdb\tns\t-\t1\tok\n" for i in range(3)]
            tables = "db.age\t(entries)\t1\n"
            for i in range(3):
                (night/f"file{i}.age").write_text("x")
                tables += f"file{i}.age\tarticles\t1\n"
            counts = night/"counts.tsv"
            complete = row+skip+"".join(extra)
            index.write_text(complete)
            counts.write_text(tables)
            validate(night, volumes, 1)
            module["inventory"](night, counts)
            for bad in [tables*2, tables.splitlines()[0]+"\n", tables+"bogus\tname\t1\n"]:
                counts.write_text(bad)
                with self.assertRaises(ValueError):
                    module["inventory"](night, counts)
            for missing in extra:
                index.write_text(complete.replace(missing,""))
                with self.assertRaises(ValueError):
                    validate(night, volumes, 1)
            index.write_text(complete)
            (night/"file0.age").unlink()
            with self.assertRaises(FileNotFoundError):
                validate(night, volumes, 1)
            for i in (1,2):
                (night/f"file{i}.age").unlink()
            index.write_text(row+skip)
            for now in (-1,86400):
                with self.assertRaises(ValueError):
                    validate(night, volumes, now)
            for invalid in [row, skip, skip+row+row, skip+skip.replace("cache","db"), skip+row.replace("ok","failed"),skip+row.replace("1","2")]:
                index.write_text(invalid)
                with self.assertRaises(ValueError):
                    validate(night, volumes, 1)

unittest.main(argv=["weekly"])
PY
