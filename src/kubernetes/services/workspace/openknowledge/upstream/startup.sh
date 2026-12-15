#!/bin/sh
# invariant: idempotent, once per pod start, before the server: clone the content repository into
# an empty volume, initialize OpenKnowledge on a clone that has no .ok/, and set this machine's
# sync to pull and push. git asks gh for the credential, gh reads GH_TOKEN (manifest.yaml).
set -eu
[ -d /data/.git ] || git clone https://github.com/jterrazz/studio-knowledge.git /data
cd /data
[ -d .ok ] || node /usr/local/lib/node_modules/@inkeep/open-knowledge/dist/cli.mjs init --no-mcp --no-skills < /dev/null
mkdir -p .ok/local
[ -f .ok/local/config.yml ] || printf 'autoSync:\n  mode: full\n' > .ok/local/config.yml
