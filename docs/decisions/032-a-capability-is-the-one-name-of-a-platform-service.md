# ADR-032: A capability is the one name of a platform service

**Status:** Superseded by [ADR-045](045-names-and-paths-follow-one-grammar.md)
**Date:** 2026-12-15

## Context

The platform had eleven namespaces cut by history rather than by purpose:
`platform-planning` for one tool, `platform-agents` for two, and two more,
`openknowledge` and `studio-intelligence`, for tools deployed as if they were
the founder's applications. A service's folder (`services/<svc>/`), its
namespace, its Infisical folder (`/studio-infrastructure/<svc>`, or a folder at
the root) and the word an application wrote to use it were four names with no
rule between them. Finding a service's code, pods, secrets and consumers took
four searches.

The old split between "foundations" and "products" did not hold either: the
gateway needs the store, the store needs the collector, the agents need the
wiki. Everything depends on everything; what differs is what a thing brings.

## Decision

Revised 2026-12-18.

A **capability** is what the cluster offers, and its word is the one name of
every service that provides it. There are seven: `networking`, `secrets`,
`registry`, `telemetry`, `analytics`, `workspace` and `ai`.

| Where              | A platform service                       |
| ------------------ | ---------------------------------------- |
| Folder             | `src/kubernetes/services/<capability>/<service>/` |
| Namespace          | `services-<capability>`                  |
| Infisical folder   | `/services/<capability>/<service>` ([ADR-036](036-the-infisical-tree-mirrors-the-repository.md)) |
| Release            | `<service>`, the folder's own name       |
| Unit name          | `identity.name`, which must equal the folder's name |

- **`ls src/kubernetes/services/` is the list of what the cluster can do**, and
  nothing else lists it: the helmfile derives each release from the folders
  (the helmfile fails on a manifest whose `identity.name` differs from its
  folder).
- **A service is filed by what it brings, not by who calls it.** The agents,
  the model gateway and the MCP gateway are one capability, `ai`; the project
  tracker and the wiki are `workspace`.
- **The one exception is k3s' own**: Traefik runs in `kube-system`, where k3s
  installs it, and its unit says so (`runtime.bundled.namespace`).
- **An application keeps its own name** ([ADR-023](023-names-follow-the-owner-and-one-name-runs-through-everything.md)):
  `<app>-<environment>` and `/applications/<app>`.
- **What no service owns is the host level**, one unit of kind `Host`:
  `src/kubernetes/host/`, the namespace `host`, Infisical `/host`.

## Consequences

- Kaneo and OpenKnowledge have separate workspace namespaces; Paperclip, the MCP
  gateway (agentgateway) and cli-proxy-api in `services-ai`. A volume's
  directory follows the same words,
  `/srv/studio/volumes/services/<capability>/<service>/<volume>`, and is
  still written in `storage.<volume>.path`.
- Merging the agents and the gateways into `ai` puts the gateway's upstream
  credentials beside Paperclip. Three walls keep them apart: one Infisical
  folder per service, no pod reads another's Secret, and every namespace is
  default-deny inside (a flow is declared by both sides, [ADR-034](034-a-flow-exists-when-both-sides-consent.md)).
- The word an application consumes is the name of an `exposes` entry that
  carries a `capability:` block (`telemetry`, `cli-proxy-api`), not always the
  folder's capability: `cli-proxy-api` is provided by `ai/cli-proxy-api`. The
  folder's word is the capability; the consumed word is a contract, named
  like the host its clients configure.

## Revisions

Revised 2026-12-16: the namespace is `services-<capability>` (it was `platform-<capability>`), no application is shared, the host level is a unit, volumes follow the same words.

The owner accepted it on 2026-12-15 ("accept them all").
