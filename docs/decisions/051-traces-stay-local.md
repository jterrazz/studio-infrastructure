# ADR-051: Traces stay local

**Status:** Proposed
**Date:** 2026-12-19

## Context

A trace of a model call can contain the entire prompt and the entire response. The
production chat pipeline described in
[ADR-005](005-telemetry-runs-on-the-victoriametrics-family.md) sent a copy of its traces
to Langfuse Cloud.

## Decision

Traces never leave the estate. The cloud pipeline, the reference to its credential and
the collector's internet access are removed together. Only VictoriaTraces receives
spans today.

## Consequences

- **Grafana can still open the local traces.**
- **Data already sent to the cloud is not taken back** by this change.
- **Any future Langfuse instance must run inside the estate.**
