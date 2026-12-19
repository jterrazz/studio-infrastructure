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
STUB
chmod +x "$work/helmfile"
export PATH="$work:$PATH" CASE
for CASE in add remove selector empty partial failed; do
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
    esac
    test "$rc" = 0
    grep -q 'differences above' "$work/result"
done
