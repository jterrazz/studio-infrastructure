#!/bin/bash
# invariant: a checkout cannot supply the Mac's deployment or restore credentials.
set -euo pipefail
cd "$(dirname "$0")/../../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HOME="$work/home"
unset INFISICAL_CLIENT_ID INFISICAL_CLIENT_SECRET BACKUP_AGE_IDENTITY
mkdir -p "$HOME/.config/studio-infrastructure" "$work/tools/deliver" "$work/ansible"
cp -R tools/lib "$work/tools/"
cp tools/deliver/deploy.sh "$work/tools/deliver/"
cp -R tools/deliver/tests "$work/tools/deliver/"
cd "$work"
echo 'exit 9' >.env
ansible-galaxy() { :; }
ansible-playbook() { [[ $INFISICAL_CLIENT_ID == fixture && $INFISICAL_CLIENT_SECRET == fixture ]]; }
export -f ansible-galaxy ansible-playbook
if bash tools/deliver/deploy.sh --platform 2>/dev/null; then exit 1; fi
cp tools/deliver/tests/fixtures/studio-host.env "$HOME/.config/studio-infrastructure/.env"
bash tools/deliver/deploy.sh --platform
directory=$(LC_ALL=C ls -ld "$HOME/.config/studio-infrastructure")
credentials=$(LC_ALL=C ls -l "$HOME/.config/studio-infrastructure/.env")
[[ $directory == drwx------* && $credentials == -rw-------* ]]
source tools/lib/backup-identity.sh
cat >"$work/curl" <<'SHIM'
#!/bin/bash
set -euo pipefail
if [[ $1 == -sf && $2 == -G ]]; then
    echo '{"secret":{"secretValue":"fixture"}}'
else
    jq -e '.clientId == "fixture" and .clientSecret == "fixture"' >/dev/null || exit 1
    echo '{"accessToken":"fixture"}'
fi
SHIM
chmod +x "$work/curl"
export PATH="$work:$PATH"
result=$(
    set -e
    identity
)
[[ $result == fixture ]]
