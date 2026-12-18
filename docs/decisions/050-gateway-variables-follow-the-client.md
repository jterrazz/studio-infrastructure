# ADR-050: Gateway variables follow the client

**Status:** Proposed
**Date:** 2026-12-18

## Context

Naming the variable after the gateway forced each client to map the
connection before its SDK could use it.

## Decision

Keep the tool name for discovery under [ADR-045](045-names-and-paths-follow-one-grammar.md).
Use the client protocol's environment names. The model gateway supplies
`OPENAI_BASE_URL` including `/v1` and `OPENAI_API_KEY` in both environments.

## Consequences

- A client changes only the endpoint when moving between the cluster and the tailnet.
- Scope the pair to the consumer process. Other OpenAI clients in that process
  can also read it.
- The catalog is public to readers of Records. The key is a placeholder and
  the gateway still enforces access through the network.
