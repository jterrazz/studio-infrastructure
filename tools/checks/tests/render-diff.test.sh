#!/bin/bash
# invariant: compare both complete releases, disclose only identities and storage details.
set -euo pipefail
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat >"$work/helmfile" <<'STUB'
#!/bin/bash
set -eu
if [[ $3 == list ]]; then
    echo '[{"name":"unit","namespace":"space","enabled":true,"installed":true}]'
    exit
fi
while [[ $1 != --output-dir ]]; do shift; done
out="$2/space--unit"
mkdir -p "$out"
if [[ $2 == */new && $CASE == empty ]]; then exit 0; fi
if [[ $2 == */new && $CASE == partial ]]; then mv "$out" "$2/space--other"; exit 0; fi
if [[ $2 == */new && $CASE == failed ]]; then echo fixture-canary >&2; exit 1; fi
selector=one
if [[ $2 == */new && $CASE == selector ]]; then selector=two; fi
cat >"$out/service.yaml" <<EOF
kind: NetworkPolicy
metadata: {name: unit}
spec: {podSelector: {matchExpressions: [{key: tier, operator: In, values: [$selector]}]}}
---
kind: Secret
metadata: {name: test}
stringData: {opaque: fixture-canary-$selector}
EOF
if [[ $2 == */new && $CASE == add || $2 == */old && $CASE == remove ]]; then
    printf 'kind: PersistentVolume\nmetadata: {name: added}\nspec: {claimRef: {namespace: space, name: db}, hostPath: {path: /data}, capacity: {storage: 1Gi}, persistentVolumeReclaimPolicy: Retain}\n' >"$out/pv.yaml"
fi
# value: name, image, port, volume path; the steady unit shares every other field.
unit() {
    cat <<EOF
---
kind: Deployment
metadata: {name: $1, labels: {app: $1, tier: common}}
spec:
  replicas: 1
  strategy: {type: Recreate}
  selector: {matchLabels: {app: $1}}
  template:
    spec:
      containers:
        - {name: main, image: $2, ports: [{containerPort: $3}], env: [{name: A, value: a$3}, {name: B, value: b$3}, {name: C, value: c$3}, {name: D, value: d$3}, {name: E, value: fixture-canary-$3}]}
---
kind: ConfigMap
metadata: {name: $1, labels: {app: $1, a: common, b: common, c: common, d: common, e: common, f: common}}
data: {text: only $3}
---
kind: PersistentVolume
metadata: {name: $1-data}
spec: {claimRef: {namespace: space, name: $1-data}, hostPath: {path: $4}, capacity: {storage: 1Gi}, persistentVolumeReclaimPolicy: Retain}
---
kind: PersistentVolumeClaim
metadata: {name: $1-data}
spec: {volumeName: $1-data, resources: {requests: {storage: 1Gi}}}
EOF
}
{
    unit steady steady:1 1000 /steady
    case "$CASE-${2##*/}" in
        rename-old | changed-old | moved-old | replaced-old | ambiguous-old) unit before app:1 2000 /kept ;;
        rename-new) unit after app:1 2000 /kept ;;
        changed-new) unit after app:2 2000 /kept ;;
        moved-new) unit after app:1 2000 /elsewhere ;;
        replaced-new) unit after stranger:1 3000 /stranger ;;
        ambiguous-new) unit after app:1 2000 /kept; unit twin app:1 2000 /kept ;;
    esac
} >"$out/units.yaml"
STUB
chmod +x "$work/helmfile"
export PATH="$work:$PATH" CASE
for CASE in add remove selector rename changed moved replaced ambiguous empty partial failed; do
    rc=0
    python3 "$(dirname "$0")/../render-diff.py" HEAD --keep "$work/keep" >"$work/result" 2>&1 || rc=$?
    if grep -rq fixture-canary "$work/result" "$work/keep"; then exit 1; fi
    case "$CASE" in
        empty | partial | failed)
            test "$rc" != 0; continue
            ;;
        add) grep -q '^+ volumes added (new).*path=/data claim=space/db size=1Gi policy=Retain' "$work/result" ;;
        remove) grep -q '^- volumes added (removed)' "$work/result" ;;
        selector) grep -q '^~ NetworkPolicy space/unit' "$work/result" ;;
        rename | changed)
            grep -q '^> Deployment space/before -> space/after (renamed)$' "$work/result"
            grep -q '^> ConfigMap space/before -> space/after (renamed)$' "$work/result"
            grep -q '^> volumes before-data -> after-data (renamed)$' "$work/result"
            grep -q '^> PersistentVolumeClaim space/before-data -> space/after-data (renamed)$' "$work/result"
            grep -q '^    follows the name: metadata.labels, spec.selector$' "$work/result"
            if grep -q '^[-+~]' "$work/result"; then exit 1; fi
            if [[ $CASE == changed ]]; then
                differs=$(grep '^    differs: ' "$work/result")
                test "$differs" = '    differs: spec.template'
            elif grep -q '^    differs: ' "$work/result"; then
                exit 1
            fi
            ;;
        moved)
            grep -q '^> Deployment space/before -> space/after (renamed)$' "$work/result"
            grep -q '^- volumes before-data (removed).*path=/kept' "$work/result"
            grep -q '^+ volumes after-data (new).*path=/elsewhere' "$work/result"
            grep -q '^- PersistentVolumeClaim space/before-data (removed)' "$work/result"
            ;;
        replaced | ambiguous)
            if grep -q '^>' "$work/result"; then exit 1; fi
            grep -q '^- Deployment space/before (removed)' "$work/result"
            grep -q '^+ Deployment space/after (new)' "$work/result"
            grep -q '^- ConfigMap space/before (removed)' "$work/result"
            grep -q '^- volumes before-data (removed)' "$work/result"
            ;;
    esac
    test "$rc" = 0
    grep -q 'differences above' "$work/result"
done
