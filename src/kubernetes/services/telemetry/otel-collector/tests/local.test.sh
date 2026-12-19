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
yq -o=json "." upstream/values.yaml | jq -e '
  (.config.service.pipelines.traces.processors ==
    ["memory_limiter","filter/events","transform/traces","transform/pricing","batch"]) and
  (.config.processors."transform/traces".error_mode == "propagate") and
  (.config.processors."transform/traces".trace_statements[1].statements[1] |
    contains("gen_ai.input.messages") and contains("gen_ai.output.messages") and
    (test("url[.]|http[.].*header|db[.]statement|user[.]id") | not))
' >/dev/null
