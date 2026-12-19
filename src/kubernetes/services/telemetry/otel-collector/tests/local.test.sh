#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
yq -o=json "." manifest.yaml | jq -e '.connections.consumes | sort == ["victoria-logs","victoria-metrics","victoria-traces"]' >/dev/null
yq -o=json "." upstream/values.yaml | jq -e '
  (.config.service.pipelines | keys | sort == ["logs","metrics","traces"]) and
  (.config.service.pipelines.traces.exporters == ["otlp_http/victoria-traces"]) and
  (.config.exporters."otlp_http/victoria-traces".traces_endpoint ==
    "http://victoria-traces.telemetry-victoria-traces.svc:10428/insert/opentelemetry/v1/traces")
' >/dev/null
