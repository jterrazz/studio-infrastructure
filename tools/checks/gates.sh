#!/bin/bash
# invariant: CI and local use the same targets, and a missing result fails the job.
set -euo pipefail
cd "$(dirname "$0")/../.."
# shellcheck source=../lib/gate.sh
source tools/lib/gate.sh
(($# > 0)) || exit 2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
for target in "$@"; do
    case "$target" in
        check-* | test | rehearse) command=(make "$target") ;;
        Verify-*) command=(make verify "VANTAGE=${target#Verify-}") ;;
        *) exit 2 ;;
    esac
    gate_start "$target"
    set +e
    "${command[@]}" 2>&1 | tee "$work/output"
    results=("${PIPESTATUS[@]}")
    set -e
    status=${results[0]}
    if ((results[1] != 0)) || [[ ! -s "$work/output" ]]; then status=1; fi
    gate_finish "$status" "$work/output"
    ((status == 0)) || exit "$status"
done
