#!/bin/bash
# outside: drives the node's backups (roles/node_backup) from the Mac: a snapshot now, an export now, or
# a proof that the newest snapshot decrypts with the private key; why and how to restore:
# docs/guides/back-up-and-restore.md. The exports' own proof is export-drill.sh.
#
#   ./tools/data/backup.sh --snapshot # snapshot now (stops the workloads for two to four minutes)
#   ./tools/data/backup.sh --export   # export every volume now (stops nothing)
#   ./tools/data/backup.sh --verify   # decrypt the newest snapshot and list what it holds
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../lib/log.sh"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../lib/backup-identity.sh"

MACHINE="${ORB_MACHINE:-studio-infrastructure}"
OUT_DIR="$HOME/.local/share/studio-infrastructure/backups"

case "${1:-}" in
    --snapshot)
        section "Snapshot"
        orb -m "$MACHINE" -u root systemctl start studio-snapshot.service
        orb -m "$MACHINE" -u root journalctl -u studio-snapshot -n 1 -o cat
        ;;
    --export)
        section "Export"
        orb -m "$MACHINE" -u root systemctl start studio-export.service ||
            {
                orb -m "$MACHINE" -u root journalctl -u studio-export -n 20 -o cat; exit 1
            }
        orb -m "$MACHINE" -u root journalctl -u studio-export -n 1 -o cat
        ;;
    --verify)
        latest=$(find "$OUT_DIR" -maxdepth 1 -name 'snapshot-*.tar.gz.age' | sort | tail -1)
        [ -n "$latest" ] || {
            error "No snapshot in $OUT_DIR"; exit 1
        }
        section "Verifying $(basename "$latest")"
        inventory=$(
            set -e
            identity | orb -m "$MACHINE" -u root bash -o pipefail -c \
                'age -d -i <(cat) "$1" | tar -tzf - | awk -F/ '\''NF>2 && $2 != "" {print $2}'\'' | sort | uniq -c' \
                verify "/mnt/mac$latest"
        )
        [[ -n $inventory ]] || {
            error "Empty snapshot inventory"; exit 1
        }
        printf '%s\n' "$inventory"
        success "The snapshot decrypts with BACKUP_AGE_IDENTITY"
        ;;
    *)
        echo "usage: $0 --snapshot | --export | --verify"; exit 2
        ;;
esac
