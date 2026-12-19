# ADR-051: Traces stay local

**Status:** Proposed
**Date:** 2026-12-19

## Context

A model span can contain the entire prompt and response. The production
chat pipeline in ADR-005 sent a copy to Langfuse Cloud.

## Decision

Keep every trace destination inside the estate. Remove the cloud pipeline,
its credential reference and the collector's internet grant together.
Only VictoriaTraces receives spans today.

## Consequences

- Grafana can still open the local traces.
- The change cannot retract data already delivered to the cloud.
- Any future Langfuse instance must run inside the estate.
