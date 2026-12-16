# ADR-023: Names follow the owner, and one name runs through everything

**Status:** Superseded by [ADR-045](045-names-and-paths-follow-one-grammar.md)
**Date:** 2026-10-25

Revised 2026-12-16: namespaces are `services-<capability>`, `host` and `<app>-<env>` for every application; labels are `studio.jterrazz.com/tier: service | application`; paths and folders follow `files/names.yaml`; a private host names a product or a contract (`os`, `gateway-ai`, `gateway-mcp`).

Revised 2026-10-25: the gateway variable is `STUDIO_INTELLIGENCE_BASE_URL`.
Revised 2026-10-26: the substrate brand is `studio` (studio-os ADR-012), so
`jterrazz-intelligence` is `studio-intelligence`, the alert relay is
`studio-alerts`, and `os` is `studio-console`; the variable keeps its name.
Revised 2026-10-27: every label is under `studio.jterrazz.com/`, an app every environment
calls lives in one namespace `<app>` (`scope: shared`), and an app is named after its
repository unless the ownership policy pairs them ([ADR-029](029-an-app-is-declared-strictly-reads-its-own-secrets-and-is-reached-by-consent.md)).

Revised 2026-12-15: a platform service is named after its capability: folder, namespace `platform-<capability>` and Infisical folder ([ADR-032](032-a-capability-is-the-one-name-of-a-platform-service.md)).

## Context

Names had drifted: app namespaces were `<env>-<app>` (`prod-signews-api`)
while the same app's volume and data directory were `<app>-<env>`
(`signews-api-prod-data`, `/var/lib/k8s-data/signews-api-prod`); two apps
carried no brand (`os`, `gateway-intelligence`) when every other one did; the
gateway's name was `<role>-<product>` where the others are `<brand>-<role>`;
and a namespace was told apart from the platform's by parsing its name.

A namespace is also the unit of security here: Pod Security level,
NetworkPolicies, RBAC, and the app-deployer ownership label (ADR-017). Its
name has to say who owns it.

## Decision

- **Two families, by owner.** `services-<capability>` (and `host`) is owned
  by this repository and no app identity may write to it; `<app>-<env>` is
  created and owned by the app's repository, for every application: none
  lives in a bare `<app>` namespace any more. Each namespace says so in a
  label, `studio.jterrazz.com/tier: service | application`; an app namespace
  also carries `studio.jterrazz.com/app`, `studio.jterrazz.com/environment`
  and `studio.jterrazz.com/repository`. Policies and tests select on labels,
  never on a name pattern.
- **An app is `<brand>-<role>`.** Brands: `jterrazz`, `signews`, `spwn`,
  `studio`. Roles: `web`, `api`, and the product word where the role is a
  product (`os`, `alerts`, `prober`). An app is named after its repository,
  unless `policy/applications.yaml` pairs a repository with an app named
  apart from it: the ownership label still names the repository.
- **One name runs through everything**, formed by the grammar of
  `charts/manifest/files/names.yaml`: the namespace is `<app>-<env>`, the
  image `<app>`, a volume `<app>-<env>-<volume>`, its directory
  `/srv/studio/volumes/applications/<app>/<env>/<volume>`, the Infisical
  folder `/applications/<app>`, the Grafana folder `Applications/<app>`.
- **A private hostname is the product, without the brand, or the contract a
  client configures, never the software**: `<word>.internal.jterrazz.com`,
  `<word>.staging.jterrazz.com` (`grafana`, `plan`, `openpanel`, `signews`,
  `os`; `registry`, `gateway-ai`, `gateway-mcp`).
- **Service namespaces are grouped by domain, never by privilege.** A
  namespace named after its Pod Security level was considered for the node
  agents and rejected: it would split the telemetry stack and name a property
  instead of contents; host access is granted per workload instead (ADR-018).
  The service namespaces are not merged either: each is its own blast radius
  (the identity that reads every secret, the registry every deploy needs, the
  public analytics ingest).

## Consequences

- The rename cost one short outage per app on 2026-10-25: the old release
  was uninstalled (its PV object goes, its data directory stays), the
  directory moved where the app was renamed, and the next deploy created the
  new namespace and bound the same data.
- The gateway's variable followed each rename, and is `GATEWAY_AI_BASE_URL`
  since 2026-12-16, injected by the `gateway-ai` contract: the chart injected
  both names for one version while its one reader, signews-api, moved.
- A new app needs no entry here: the rules above decide all its names.
