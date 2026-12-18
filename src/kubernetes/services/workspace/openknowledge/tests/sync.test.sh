#!/bin/bash
set -euo pipefail
sync_script=$(cd "$(dirname "$0")/../upstream" && pwd)/sync.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
export GIT_AUTHOR_NAME=fixture GIT_COMMITTER_NAME=fixture
export GIT_AUTHOR_EMAIL=fixture@example.org GIT_COMMITTER_EMAIL=fixture@example.org
git init -q -b main author
cd author
echo original >page.md
git add .
git commit -qm original
git clone -q --bare . ../remote
git remote add origin ../remote
git clone -q ../remote ../editor
echo incoming >page.md
git commit -qam incoming
git push -q origin main
cd ../editor
sh "$sync_script"
grep -qx incoming page.md
echo outgoing >page.md
sh "$sync_script"
git --git-dir=../remote show main:page.md | grep -x outgoing >/dev/null
git -C ../author pull -q --ff-only origin main
echo remote >../author/page.md
git -C ../author commit -qam remote
git -C ../author push -q origin main
echo local >page.md
if sh "$sync_script" >/dev/null 2>&1; then exit 1; fi
grep -qx local page.md
git show HEAD:page.md | grep -x local >/dev/null
git --git-dir=../remote show main:page.md | grep -x remote >/dev/null
