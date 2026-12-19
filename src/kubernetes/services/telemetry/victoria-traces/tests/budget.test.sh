#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
cap=$(yq -r '.server.retentionDiskSpaceUsage' upstream/values.yaml)
[[ "$cap" =~ ^[0-9]+GiB$ ]]
period=$(yq -r '.server.retentionPeriod' upstream/values.yaml)
[[ "$period" == 720h ]]
yq -o=json "." manifest.yaml | jq -e --argjson gib "${cap%GiB}" '
  (.storage.data.size | rtrimstr("Gi") | tonumber) > $gib and
  any(.health.checks[];
    .name == "storage-budget" and .level == "service" and .metric.above == 0.8 and
    .metric.query == "sum(vt_data_size_bytes) / (\($gib) * 1024 ^ 3)")
' >/dev/null
