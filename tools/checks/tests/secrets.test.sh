#!/bin/bash
# invariant: cache names cannot shelter committed files, and the next edit counts before staging.
set -euo pipefail
cd "$(dirname "$0")/../../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/tools/checks" "$work/bin"
cp tools/checks/secrets.sh "$work/tools/checks/"
cd "$work"
git init -q
printf '.artifacts/\n.ansible/\n' >.gitignore
mkdir -p specs/.artifacts ansible/.ansible
touch specs/.artifacts/proof ansible/.ansible/proof removed
git add -f specs/.artifacts/proof ansible/.ansible/proof removed
rm removed
echo changed >specs/.artifacts/proof
touch 'new file'
cat >bin/gitleaks <<'SHIM'
#!/bin/bash
set -eu
test "$1" = dir
cd "${!#}"
grep -Fx changed specs/.artifacts/proof
test -f ansible/.ansible/proof
test -f 'new file'
test ! -e removed
exit "${RESULT:-0}"
SHIM
chmod +x bin/gitleaks
export PATH="$work/bin:$PATH"
tools/checks/secrets.sh
rc=0
RESULT=19 tools/checks/secrets.sh || rc=$?
test "$rc" = 19
