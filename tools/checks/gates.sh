#!/bin/bash
# invariant: a failed command, broken output stream or missing evidence fails its step.
set -euo pipefail
(($# > 0)) || exit 2
log=$(mktemp)
trap 'rm -f "$log"' EXIT
"$@" 2>&1 | tee "$log"
test -s "$log"
