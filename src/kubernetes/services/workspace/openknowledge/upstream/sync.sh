#!/bin/sh
# invariant: one pass. A divergent branch or a failed push keeps the local
# commit for recovery. Never reset, force or resolve a conflict unattended.
set -eu
branch=$(git symbolic-ref --short HEAD)
test "$branch" = main
git fetch -q origin main
git add -A
if ! git diff --cached --quiet; then
    git commit -qm 'Save OpenKnowledge edits' -m 'Co-Authored-By: Codex (GPT-6.3-Astra) <noreply@openai.com>'
fi
git merge -q --ff-only FETCH_HEAD
git push -q origin HEAD:main
