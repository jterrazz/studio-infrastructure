# ADR-034: A flow exists when both sides consent

**Status:** Accepted
**Date:** 2026-12-15

## Context

Who could talk to whom was written four ways: an app's `ingress`, its `uses`
of a capability, a provider's `serves`, and a platform service's
`network.exposeTo`. A consumer could grant itself access (a pod label the
provider admitted from any namespace), and a consumer the provider did not
admit timed out at runtime instead of failing its deploy. Several stores
authenticate nothing (VictoriaMetrics, ClickHouse, Redis, cli-proxy-api), so
the network is their whole boundary.

## Decision

One block, `connections`, the same for a Service and an Application:

- **`exposes`** lists what the unit offers: `name`, `kind` (`http`, `mcp`,
  `tcp`), and `to`, who may reach it: `internet`, `tailnet`, `applications`
  (every app namespace), `apiserver`, a unit, or a capability's consumers. An
  `http` or `mcp` entry with a `host` is a Traefik route; `internet` puts it on
  the tunnel and publishes its DNS record.
- **`consumes`** lists what the unit uses: a unit, a capability (`telemetry`,
  `cli-proxy-api`), `{ application: <name> }`, `internet`, and for a Service
  alone `apiserver`, `anywhere` or an address.
- **A flow exists only when both sides declare it**: the provider's `to` names
  the consumer and the consumer's `consumes` names the provider. The chart
  renders the ingress half on the provider and the egress half on the
  consumer, and a consumer the provider does not admit fails the render.
- **A capability is consumed by its name** and injects its env (an
  `exposes` entry with `capability.env`).
- **What `consumes` resolves against is a file in the chart**,
  `files/generated/catalog.yaml`, generated from the tree (`make generate`, checked by
  `make check`), never a `lookup`: `helm template`, the unit tests and an
  application's CI see what a deploy sees.
- **Two words are grants, not consents**: `records` and `checked-units`,
  given by name in `policy/applications.yaml` (projected into
  `files/generated/grants.yaml`) to studio-os and the prober
  ([ADR-035](035-a-unit-declares-its-health-one-prober-runs-it-and-records-are-only-listed.md)).
- **A scrape is consent too**: `scrape: /path` on an entry whose `to` names
  `victoria-metrics`.
- **Every namespace is default-deny**, an application's included (the chart
  renders `default-deny` and `allow-dns` there); the workloads of one unit
  reach each other, and nothing else is open unless declared.

## Consequences

- Revises [ADR-011](011-every-namespace-is-default-deny.md) (the vocabulary
  moves into the manifest) and replaces item 10 of ADR-029.
- A port is the pod's port everywhere, for a Service and an Application
  alike: on the Service, the route and the policy. The second port 80 an
  Application's Service carried for the old `app` chart's callers is gone.
- A host an Application routes is granted twice: in its manifest, and in
  `policy/applications.yaml`, which the ownership policy reads. Two
  repositories change for one new host.
- `except: [/prefix]` keeps a path off a route, so a listener behind it (an
  MCP server) is reached only by whom another entry admits.

## Revisions

Revised 2026-12-16: the contract is `cli-proxy-api`, the catalog and grants are under `files/generated/`, the grants' source is `policy/applications.yaml`, and an Application's Service no longer answers on 80.

The owner accepted it on 2026-12-15 ("accept them all").
