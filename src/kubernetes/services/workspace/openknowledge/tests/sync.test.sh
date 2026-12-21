#!/bin/bash
set -euo pipefail
unit=$(cd "$(dirname "$0")/.." && pwd)
sync_script=$unit/upstream/sync.sh
# invariant: the image's main process is an init that reaps; Node never does.
grep -q '^ENTRYPOINT \["/usr/bin/tini", "--", ' "$unit/image/Dockerfile" || {
    echo 'the image starts without an init: orphans stay zombies' >&2
    exit 1
}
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
# outside: GitHub runs its own maintenance; a local remote would run it here.
git --git-dir=../remote config receive.autogc false
git remote add origin ../remote
git clone -q ../remote ../editor
echo incoming >page.md
git commit -qam incoming
git push -q origin main
cd ../editor
GIT_TRACE="$work/trace" sh "$sync_script"
grep -qx incoming page.md
echo outgoing >page.md
GIT_TRACE="$work/trace" sh "$sync_script"
# hazard: detached maintenance outlives the sync, and its parent becomes the
# container's main process.
grep -q 'maintenance run --auto' "$work/trace"
if grep 'maintenance run .*--detach' "$work/trace" >&2; then
    echo 'the sync leaves detached git maintenance behind' >&2
    exit 1
fi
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
