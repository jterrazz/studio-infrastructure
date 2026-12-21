# ADR-050: Gateway variables follow the client

**Status:** Proposed
**Date:** 2026-12-18

## Context

An application reaches the model gateway through variables the chart injects. Those
variables were named after the gateway. Each client had to map them to the names its
SDK reads before the SDK could connect.

## Decision

The injected variables take the names the client's protocol already uses. The model
gateway supplies `OPENAI_BASE_URL`, which includes `/v1`, and `OPENAI_API_KEY`, in both
environments.

The tool's own name stays for discovery, under
[ADR-045](045-names-and-paths-follow-one-grammar.md).

## Consequences

- **A client changes only the endpoint** when it moves between the cluster and the
  tailnet.
- **Every OpenAI client in the process can read the pair.** Scope it to the process that
  needs it.
- **The values are not secret.** Readers of Records can see the catalog. The key is a
  placeholder, and the network is what controls access to the gateway.
