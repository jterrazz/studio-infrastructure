# ADR-027: A dashboard answers one audience, and its identity is derived

**Status:** Accepted
**Date:** 2026-10-25

## Context

Five dashboards existed, written by hand with no shared rule.

- **Their names disagreed.** Titles were `Kubernetes - Cluster Overview` and
  `Signews API - Business Metrics`, uids `infra-k8s-overview` and
  `signews-api-reliability`, tags `signews` on one and `signews-api` on the
  next.
- **Their subjects overlapped.** The `overview` and `reliability` of signews-api
  were both technical, so neither was the one to open. Every application copied
  the same CPU, memory and restart panels.
- **Folders outlived what they held.** A `registry` folder stayed after its only
  alert was gone.
- **The one written rule was far away**, in studio-os
  (`home/_all/context/observability.md`), and nothing enforced it.

The available data shaped the answer too. Only signews-api emitted metrics.
Traefik counted requests per entrypoint only. The model gateway, an upstream Go
binary, writes access lines and nothing else.

## Decision

A dashboard answers one question for one audience, and the chart derives its
identity from its file name and its unit.

### One audience, one question

- **`service`** asks whether it works and where it breaks, for whoever is on
  call, over hours.
- **`business`** asks whether it produces what it should, for whoever owns the
  product, over days.
- **A subsystem gets its own dashboard**, such as `pipeline`, when an
  investigation keeps returning to it. Never because another dashboard grew
  long.
- **A panel nobody reads is deleted**, not moved.

### A derived identity

The file name is the dashboard's kind. The chart (`templates/telemetry.yaml`)
overwrites whatever the file says about its own identity.

| Derived | Value |
| --- | --- |
| uid | `<unit>-<kind>` |
| title | `<Kind>`, since the folder already names the unit |
| tags | `[<unit>, <kind>]` |
| folder | the unit's place in the tree ([ADR-041](041-grafana-folders-mirror-the-tree-and-are-derived.md)) |
| links | every dashboard of the unit; for a unit that runs workloads, `Workload` (uid `host-workload`) on its own namespace |

The owner is the unit: an application, a service, or `host` for what no service
owns. A catch-all kind (`overview`, `misc`, `general`, `main`, `dashboard`)
fails the render.

### What every workload shares lives once

The `host` unit holds the common dashboards. An application keeps only its own
service and business questions.

| Dashboard | Shows |
| --- | --- |
| `Node` | the machine |
| `Cluster` | what is broken, and where capacity goes |
| `Workload` | one container's resources against its requests and limits, its restarts and logs, in any namespace |
| `Ingress` | rate, errors and latency per application, from Traefik's `addServicesLabels`. Every routed application has them without instrumenting anything |
| `Runners` | private CI capacity and Actions billing |

`Ingress` replaces the HTTP dashboards of jterrazz-web, signews-web, spwn-web
and studio-os. Studio OS links each exposed host to it, with the Record's
namespace and host. Only allowlisted path classes reach a panel. The four public
objectives stay global when a host is selected.

### One access line per request

Traefik writes each request as JSON: host, path, status, duration and route. The
collector lifts these fields so that LogsQL can filter on them.

No client field, header or query string reaches the store. Once Traefik trusts
cloudflared's `X-Forwarded-For`, the client address is the visitor's real IP, and
a query string can carry a token.

### How it reads

- A top row of four to six numbers with thresholds, then symptoms before causes.
- A description and a unit on every panel. Datasources by uid.
- Metrics are preferred. Logs are read with LogsQL where nothing else exists.
- An alert rule carries `__dashboardUid__` and `__panelId__`, so a notification
  opens the graph that explains it. It lives in its owner's folder too.

## Consequences

- **An author writes panels and a file name.** Nothing else can drift. The rule
  is enforced in the chart, where every repository's dashboards pass, rather
  than by a linter that only TypeScript repositories run.
- **`Ingress` does not see calls between pods**, which never cross Traefik. The
  gateway's own dashboard reads its access lines.
- **The gateway has no `business` dashboard.** Its lines carry neither the model
  nor the tokens. That waits on its usage API or on the callers' traces.
- **Renaming a file renames the uid.** A link or an alert that named the old one
  breaks, and the platform's tests do not check it yet.
- **The first ten minutes of access lines carried client IPs.** The 96 lines were
  purged from VictoriaLogs the same day.

## Revisions

Revised 2026-12-16: the owner is the unit and the shared dashboards are the `host` unit's (uids `host-<kind>`); a title is the kind alone, since the folder names the unit.

Revised 2026-10-26: what this repository runs is owned by `studio-infrastructure`, the
repository's name, like every app's (studio-os ADR-012); its uids are
`studio-infrastructure-<kind>`.

Revised 2026-12-15: the owner is the unit, a platform service's included, and the files are `telemetry/dashboards/<kind>.json` of each unit; the shared dashboards are the unit `telemetry/platform`, uids `platform-*` ([ADR-033](033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)).

Revised 2026-12-15: the folder is nested and mirrors the tree ([ADR-041](041-grafana-folders-mirror-the-tree-and-are-derived.md)).

Revised 2026-12-19. The founder approved filtered Ingress links in place of HTTP copies.
