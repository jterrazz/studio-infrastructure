# OpenTelemetry collector

The `telemetry` capability: it receives every application's OTLP (logs, metrics,
traces), tails every pod's log file, and writes the three Victoria stores, plus traces
to Langfuse's cloud.

## Why it is here

An application writes one endpoint and never a store: `consumes: [telemetry]` gives it
`OTEL_EXPORTER_OTLP_ENDPOINT` and the egress. The stores can change behind it
([ADR-005](../../../../../docs/decisions/005-telemetry-runs-on-the-victoriametrics-family.md)).

## Boundaries

- Ingest is open to every application namespace (`to: [applications]`), on the OTLP
  ports alone.
- It writes to the three stores and Langfuse, and reads pod metadata from the API server
  for its attributes.
- It is not the scraper: VictoriaMetrics scrapes `/metrics` endpoints itself.
- Its health endpoint says the process started, never that exports pass: its checks read
  what reached the stores.

## Not in code

- `LANGFUSE_BASIC_AUTH` is base64 of `pk:sk` of the Langfuse project, in
  `/services/telemetry/otel-collector`.
- Its pods read every container's log file on the node, which `host-access` admits.

## Alerts

Compare sent points and log records independently. Inspect queue occupancy, failed
sends and destination capacity. Verify both export rates recover and the backlog
drains.
