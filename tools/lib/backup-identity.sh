#!/bin/bash
set -o pipefail
# invariant: the one way a script reads the backups' private key (ADR-024): BACKUP_AGE_IDENTITY from
# the environment, else from Infisical with the studio-host credentials in ~/.config/studio-infrastructure/.env; it travels on stdin end to end,
# never in argv where `ps` reads it.

identity() {
    if [ -n "${BACKUP_AGE_IDENTITY:-}" ]; then
        printf '%s\n' "$BACKUP_AGE_IDENTITY"
        return
    fi
    local token
    if [[ -z ${INFISICAL_CLIENT_ID:-} || -z ${INFISICAL_CLIENT_SECRET:-} ]]; then
        # shellcheck disable=SC1091
        source "$(dirname "${BASH_SOURCE[0]}")/studio-host.sh" || return 1
        load_studio_host || return 1
    fi
    export INFISICAL_CLIENT_ID INFISICAL_CLIENT_SECRET
    token=$(jq -n \
        '{clientId: env.INFISICAL_CLIENT_ID, clientSecret: env.INFISICAL_CLIENT_SECRET}' |
        curl -sf https://eu.infisical.com/api/v1/auth/universal-auth/login \
            -H 'Content-Type: application/json' -d @- | jq -er .accessToken) || return 1
    curl -sf -G https://eu.infisical.com/api/v3/secrets/raw/BACKUP_AGE_IDENTITY \
        -H @- \
        --data-urlencode workspaceSlug=studio-infrastructure --data-urlencode environment=prod \
        --data-urlencode secretPath=/host <<<"Authorization: Bearer $token" | jq -er .secret.secretValue
}
