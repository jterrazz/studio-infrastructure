#!/bin/bash
# invariant: the Mac keeps studio-host outside every checkout.
load_studio_host() {
    local file="$HOME/.config/studio-infrastructure/.env"
    if [[ ! -f $file ]]; then
        echo "Missing $file for studio-host." >&2
        return 1
    fi
    chmod 700 "${file%/*}" || return 1
    chmod 600 "$file" || return 1
    # shellcheck source=../deliver/tests/fixtures/studio-host.env
    source "$file" || return 1
    : "${INFISICAL_CLIENT_ID:?}" "${INFISICAL_CLIENT_SECRET:?}"
    export INFISICAL_CLIENT_ID INFISICAL_CLIENT_SECRET
}
