#!/bin/bash
# outside: creates the VM with orbctl when absent, then runs Ansible; the play fetches its own
# secrets with the studio-host Infisical identity exported from `~/.config/studio-infrastructure/.env`.
#
#   ./tools/deliver/deploy.sh             # create the VM if absent + site.yml
#   ./tools/deliver/deploy.sh --platform  # platform.yml only
#   ./tools/deliver/deploy.sh --destroy   # delete the VM (the Mac-side data stays)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"

# shellcheck disable=SC1091
source "$SCRIPT_DIR/../lib/log.sh"

# hazard: one string, three identities: the OrbStack machine, the inventory host and the
# Tailscale hostname the private wildcards resolve to.
VM_NAME="studio-infrastructure"
VM_DATA_DIR="$HOME/.local/share/studio-infrastructure/volumes"
INVENTORY="$PROJECT_DIR/src/ansible/inventories/orbstack.yml"

# shellcheck disable=SC1091
source "$SCRIPT_DIR/../lib/studio-host.sh"
if [[ -n ${CI_DEPLOY_KEY_FILE:-} ]]; then
    INVENTORY="$PROJECT_DIR/src/ansible/inventories/tailnet.yml"
    export ANSIBLE_PRIVATE_KEY_FILE="$CI_DEPLOY_KEY_FILE"
else
    load_studio_host
fi

# invariant: the VM's existence is the only provisioning state (ADR-004).
vm_up() {
    # hazard: before the VM boots: roles/node_base links /srv/studio/volumes here through /mnt/mac,
    # and a dangling link fails every hostPath mount.
    mkdir -p "$VM_DATA_DIR" "$HOME/.local/state/studio-infrastructure"
    chmod 700 "${VM_DATA_DIR%/*}" "$HOME/.local/state/studio-infrastructure"

    if orbctl info "$VM_NAME" >/dev/null 2>&1; then
        info "OrbStack VM $VM_NAME exists, skipping create"
        return
    fi

    # hazard: `debian:trixie` spelled out (a bare `debian` is bookworm); no `-u root` (broken
    # since OrbStack 2.2.0); no `--isolated` (k3s never serves, and /mnt/mac disappears).
    info "orbctl create debian:trixie $VM_NAME"
    orbctl create -a arm64 debian:trixie "$VM_NAME"
}

run_playbook() {
    # invariant: from src/ansible, whose ansible.cfg has a relative roles_path.
    cd "$PROJECT_DIR/src/ansible"
    if [[ -z ${CI_DEPLOY_KEY_FILE:-} ]]; then ansible-galaxy collection install -r requirements.yml; fi
    if [[ "$1" == --check ]]; then
        python3 "$PROJECT_DIR/tools/checks/drift.py" "$INVENTORY"
        return
    fi
    ansible-playbook "playbooks/$1" -i "$INVENTORY" "${@:2}"
}

case "${1:-}" in
    "")
        vm_up
        run_playbook site.yml
        ;;
    --check)
        run_playbook --check
        ;;
    --platform)
        run_playbook platform.yml
        ;;
    --destroy)
        info "orbctl delete --force $VM_NAME (the Mac-side data directory stays)"
        orbctl delete --force "$VM_NAME"
        ;;
    *)
        error "Usage: $0 [--platform | --destroy]"
        exit 1
        ;;
esac
