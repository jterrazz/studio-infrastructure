#!/bin/sh
# invariant: runs once in the init container. Keep v0 settings and its shadow
# repository for recovery, outside the tree the new brain imports.
set -eu
[ -d /data/.git ] || git clone https://github.com/jterrazz/studio-knowledge.git /data
cd /data
for item in .ok .okignore; do
    if [ -e "$item" ]; then
        [ ! -e ".git/v0-$item" ]
        mv "$item" ".git/v0-$item"
    fi
done
grep -qxF '/.openknowledge/' .git/info/exclude || echo '/.openknowledge/' >>.git/info/exclude
# shellcheck source=profile.sh
. /opt/openknowledge/profile.sh
unset GH_TOKEN
# value: create_local starts a temporary server. The init container's exit
# closes it before the main container takes the folder on a fixed port.
openknowledge brains create_local --op.source existing --op.folder /data >/dev/null
