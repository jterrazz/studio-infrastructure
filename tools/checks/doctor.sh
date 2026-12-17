#!/bin/bash
# invariant: report all missing and mismatched dependencies in one pass.
set -euo pipefail
failed=0
for tool in jq yq git gh orbctl orb age sqlite3 kubectl docker ansible-playbook ansible-galaxy; do
    if ! command -v "$tool" >/dev/null; then
        echo "Missing $tool" >&2
        failed=1
    fi
done
command -v yq >/dev/null || exit 1
for tool in helm helmfile helm-diff helm-unittest k3d kubeconform shellcheck gitleaks actionlint node python ansible-core ansible-lint yamllint ruff shfmt zizmor hadolint trivy; do
    wanted=$(TOOL=$tool yq -er '.tools[strenv(TOOL)].version' versions.yaml)
    case "$tool" in
        helm-diff | helm-unittest) cmd=(helm plugin list) ;;
        helm | helmfile | k3d) cmd=("$tool" version) ;;
        actionlint) cmd=("$tool" -version) ;;
        kubeconform) cmd=("$tool" -v) ;;
        ansible-core) cmd=(ansible --version) ;;
        python) cmd=(python3 --version) ;;
        *) cmd=("$tool" --version) ;;
    esac
    if ! result=$("${cmd[@]}" 2>/dev/null); then result=""; fi
    if [[ $tool == helm-* ]]; then
        result=$(awk -v plugin="${tool#helm-}" '$1 == plugin {print $2}' <<<"$result")
    fi
    version=${wanted#v}
    if [[ $result =~ (^|[^0-9])${version//./\\.}([^0-9]|$) ]]; then
        echo "$tool $wanted"
    else
        echo "Missing $tool at $wanted" >&2
        failed=1
    fi
done
exit "$failed"
