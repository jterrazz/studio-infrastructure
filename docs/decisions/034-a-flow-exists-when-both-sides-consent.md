# ADR-034: A flow exists when both sides consent

**Status:** Accepted
**Date:** 2026-12-15

## Context

Who could talk to whom was written in four ways: an application's `ingress`, its
`uses` of a capability, a provider's `serves`, and a platform service's
`network.exposeTo`.

- **A consumer could grant itself access**, with a pod label that the provider
  admitted from any namespace.
- **A refused consumer failed late.** It timed out at runtime instead of failing
  its deploy.
- **For several stores the network is the only boundary.** VictoriaMetrics,
  ClickHouse, Redis and cli-proxy-api authenticate nothing.

## Decision

A flow exists only when both sides declare it: the provider's `to` names the
consumer, and the consumer's `consumes` names the provider. One block,
`connections`, says it for a service and an application alike.

- **`exposes` lists what the unit offers**: a `name`, a `kind` (`http`, `mcp`,
  `tcp`) and `to`, who may reach it. `to` takes `internet`, `tailnet`,
  `applications` (every application namespace), `apiserver`, a unit, or a
  capability's consumers.
- **An `http` or `mcp` entry with a `host` is a route.** `internet` puts it on the
  tunnel and publishes its DNS record.
- **`consumes` lists what the unit uses**: a unit, a capability (`telemetry`,
  `cli-proxy-api`), `{ application: <name> }` or `internet`. A service alone may
  also use `apiserver`, `anywhere` or an address.
- **The chart renders each half where it belongs**: ingress on the provider, egress
  on the consumer. A consumer the provider does not admit fails the render.
- **A capability is consumed by its name** and injects its variables, from an
  `exposes` entry with `capability.env`.
- **`consumes` resolves against a file in the chart**,
  `files/generated/catalog.yaml`, generated from the tree by `make generate` and
  checked by `make check`. It is never a live `lookup`, so `helm template`, the
  unit tests and an application's CI see what a deploy sees.
- **Three words are grants, not consents**: `records`, `checked-units` and
  `gateway-mcp`. The platform gives them by name in `policy/applications.yaml`, projected into
  `files/generated/grants.yaml`, to the prober, and all but
  `checked-units` to studio-os
  ([ADR-035](035-a-unit-declares-its-health-one-prober-runs-it-and-records-are-only-listed.md)).
- **Being scraped is consent too**: `scrape: /path` on an entry whose `to` names
  `victoria-metrics`.
- **Every namespace denies by default**, an application's included, where the chart
  renders `default-deny` and `allow-dns`. The workloads of one unit reach each
  other. Nothing else is open unless declared.

## Consequences

- **This revises [ADR-011](011-every-namespace-is-default-deny.md)**, whose
  vocabulary moves into the manifest, and replaces item 10 of
  [ADR-029](029-an-app-is-declared-strictly-reads-its-own-secrets-and-is-reached-by-consent.md).
- **A port is the pod's port everywhere**: on the Service, the route and the
  policy. The second port 80 that an application's Service carried for old callers
  is gone.
- **A new host changes two repositories.** An application's host is granted twice:
  in its manifest, and in `policy/applications.yaml`, which the ownership policy
  reads.
- **`except: [/prefix]` keeps a path off a route.** What listens there, such as an
  MCP server, is reached only by whom another entry admits.

## Revisions

Revised 2026-12-21, to add the `gateway-mcp` grant.

Revised 2026-12-16: the contract is `cli-proxy-api`, the catalog and grants are under `files/generated/`, the grants' source is `policy/applications.yaml`, and an Application's Service no longer answers on 80.

The owner accepted it on 2026-12-15 ("accept them all").
