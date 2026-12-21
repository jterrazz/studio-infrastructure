#!/bin/sh
# invariant: one pass. A divergent branch or a failed push keeps the local
# commit for recovery. Never reset, force or resolve a conflict unattended.
set -eu
# hazard: git detaches its maintenance by default, and each detached run is
# an orphan the container's main process has to reap. The three commands
# that start it keep it in this pass.
branch=$(git symbolic-ref --short HEAD)
test "$branch" = main
git -c maintenance.autoDetach=false fetch -q origin main
git add -A
if ! git diff --cached --quiet; then
    git -c maintenance.autoDetach=false commit -qm 'Save OpenKnowledge edits' -m 'Co-Authored-By: Codex (GPT-6.3-Astra) <noreply@openai.com>'
fi
git -c maintenance.autoDetach=false merge -q --ff-only FETCH_HEAD
git push -q origin HEAD:main
