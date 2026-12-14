#!/bin/bash
# invariant: the one way a script reads the backups' private key (ADR-024): BACKUP_AGE_IDENTITY from
# the environment, else from Infisical with the identity in .env; it travels on stdin end to end,
# never in argv where `ps` reads it.

identity() {
    if [ -n "${BACKUP_AGE_IDENTITY:-}" ]; then
        printf '%s\n' "$BACKUP_AGE_IDENTITY"
        return
    fi
    local root env_file token folder
    root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
    env_file="$root/.env"
    # hazard: temporary, the lookup: the host's folder is /host, read today from wherever the
    # override table says it still is (charts/manifest/files/secrets-path-overrides.yaml).
    folder=$(yq '."/host" // "/host"' "$root/src/kubernetes/charts/manifest/files/secrets-path-overrides.yaml")
    # shellcheck disable=SC1090
    [ -f "$env_file" ] && { set -a; . "$env_file"; set +a; }
    token=$(jq -n --arg id "${INFISICAL_CLIENT_ID:?}" --arg secret "${INFISICAL_CLIENT_SECRET:?}" \
                '{clientId: $id, clientSecret: $secret}' \
            | curl -sf https://eu.infisical.com/api/v1/auth/universal-auth/login \
                -H 'Content-Type: application/json' -d @- | jq -r .accessToken)
    curl -sf -G https://eu.infisical.com/api/v3/secrets/raw/BACKUP_AGE_IDENTITY \
        -H @<(printf 'Authorization: Bearer %s\n' "$token") \
        --data-urlencode workspaceSlug=studio-infrastructure --data-urlencode environment=prod \
        --data-urlencode secretPath="$folder" | jq -r .secret.secretValue
}
