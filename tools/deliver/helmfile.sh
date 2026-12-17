#!/bin/bash
# outside: helmfile against the live cluster from this Mac, the preview before a platform
# deploy; it writes nothing unless the subcommand does. Needs an explicit KUBECONFIG.
#
#   make diff                                   # every release, read-only
#   ./tools/deliver/helmfile.sh diff -l name=grafana  # one release

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"

# shellcheck disable=SC1091
source "$SCRIPT_DIR/../lib/log.sh"

: "${KUBECONFIG:?Supply a client configuration outside the repository}"
export KUBECONFIG
export NODE_NAME="${NODE_NAME:-studio-infrastructure}"

if ! kubectl version >/dev/null 2>&1; then
    error "Cannot reach the cluster with KUBECONFIG=$KUBECONFIG: is the VM up (orb list), this Mac on the tailnet, and the file current?"
    exit 1
fi
command -v helmfile >/dev/null 2>&1 || {
    error "helmfile is not installed (brew install helmfile)"; exit 1
}

if ! helm plugin list 2>/dev/null | awk '$1 == "diff" { found = 1 } END { exit !found }'; then
    version=$(yq -er '.tools."helm-diff".version' "$PROJECT_DIR/versions.yaml")
    error "Install the verified helm-diff $version before running a preview"
    exit 1
fi

exec helmfile --file "$PROJECT_DIR/src/kubernetes/helmfile.yaml.gotmpl" "$@"
