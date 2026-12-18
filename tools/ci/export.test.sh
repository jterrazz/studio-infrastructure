#!/usr/bin/env bash
# invariant: run the Mac collector and the node validator against the same snapshot.
set -euo pipefail
python3 -B tools/ci/test_export.py
