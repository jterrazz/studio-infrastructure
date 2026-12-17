#!/bin/bash
# invariant: annotations identify a source location without repeating a diagnostic or a command.
set -euo pipefail
cd "$(dirname "$0")/../../.."
# shellcheck source=../../lib/gate.sh
source tools/lib/gate.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export GITHUB_ACTIONS=true GITHUB_STEP_SUMMARY="$work/summary"
echo 'Makefile:7:1: fixture-canary' >"$work/tool"
{
    gate_start check-scripts
    gate_finish 9 "$work/tool"
} >"$work/actions"
grep -q '^::group::check-scripts' "$work/actions"
grep -q '^::endgroup::' "$work/actions"
grep -q '^::error file=Makefile,line=7::' "$work/actions"
grep -q 'make check-scripts' "$work/summary"
if grep -q fixture-canary "$work/actions" "$work/summary"; then exit 1; fi
