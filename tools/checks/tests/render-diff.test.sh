#!/bin/bash
# invariant: a lone new PV cannot be reported as no difference.
set -euo pipefail
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat >"$work/helmfile" <<'STUB'
#!/bin/bash
set -eu
while [[ $1 != --output-dir ]]; do shift; done
out="$2/space--unit"
mkdir -p "$out"
printf 'kind: Service\nmetadata: {name: unit}\nspec: {ports: []}\n' >"$out/service.yaml"
if [[ $2 == */new ]]; then
    printf 'kind: PersistentVolume\nmetadata: {name: added}\nspec: {hostPath: {path: /data}, capacity: {storage: 1Gi}, persistentVolumeReclaimPolicy: Retain}\n' >"$out/pv.yaml"
fi
STUB
chmod +x "$work/helmfile"
PATH="$work:$PATH" bash "$(dirname "$0")/../render-diff.sh" HEAD >"$work/result"
grep -q '+ volumes added (new)' "$work/result"
grep -q 'differences above' "$work/result"
