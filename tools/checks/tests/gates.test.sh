#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
./gates.sh echo proof
if ./gates.sh true; then exit 1; fi
rc=0
./gates.sh bash -c 'echo proof; exit 9' || rc=$?
test "$rc" = 9
# shellcheck disable=SC2016
printf '#!/bin/bash\ncat >"$1"\nexit 8\n' >"$work/tee"
chmod +x "$work/tee"
rc=0
PATH="$work:$PATH" ./gates.sh echo proof || rc=$?
test "$rc" = 8
