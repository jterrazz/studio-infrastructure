# ADR-023: Names follow the owner, and one name runs through everything

**Status:** Superseded by [ADR-045](045-names-and-paths-follow-one-grammar.md)
**Date:** 2026-10-25

## Context

Names had drifted:

- an application's namespace was `<env>-<app>` (`prod-signews-api`), while its
  volume and directory were `<app>-<env>` (`signews-api-prod-data`,
  `/var/lib/k8s-data/signews-api-prod`);
- two applications carried no brand (`os`, `gateway-intelligence`) when every
  other did;
- the gateway was `<role>-<product>` where the others are `<brand>-<role>`;
- only parsing its name told an application's namespace from the platform's.

A namespace is also the unit of security here. It carries the Pod Security level,
the network policies, the permissions and the ownership label (ADR-017). Its name
has to say who owns it.

## Decision

A name says who owns the thing, and one name runs through every system.

- **Two families of namespaces, by owner.** `services-<capability>` and `host`
  belong to this repository, and no application may write there. `<app>-<env>` is
  created and owned by the application's repository. None lives in a bare `<app>`
  namespace any more.
- **Labels say it, and rules read labels.** Each namespace carries
  `studio.jterrazz.com/tier: service | application`. An application's also carries
  `studio.jterrazz.com/app`, `studio.jterrazz.com/environment` and
  `studio.jterrazz.com/repository`. Policies and tests never select on a name
  pattern.
- **An application is `<brand>-<role>`.** The brands are `jterrazz`, `signews`,
  `spwn` and `studio`. The roles are `web`, `api`, or the product's word where the
  role is a product (`os`, `alerts`, `prober`).
- **An application takes its repository's name**, unless
  `policy/applications.yaml` pairs them. The ownership label still names the
  repository.
- **The grammar in `charts/manifest/files/names.yaml` forms every name**:

  | Thing | Name |
  | --- | --- |
  | Namespace | `<app>-<env>` |
  | Image | `<app>` |
  | Volume | `<app>-<env>-<volume>` |
  | Directory | `/srv/studio/volumes/applications/<app>/<env>/<volume>` |
  | Infisical folder | `/applications/<app>` |
  | Grafana folder | `Applications/<app>` |

- **Private hosts** follow the tool or product, as revised in ADR-045.
- **Service namespaces are grouped by domain, never by privilege.** One named
  after its Pod Security level was considered for the node agents and rejected: it
  would split the telemetry stack, and name a property instead of contents. Host
  access is granted per workload instead (ADR-018).
- **Service namespaces are not merged either.** Each limits its own damage: the
  identity that reads every secret, the registry every deploy needs, the public
  analytics endpoint.

## Consequences

- The rename cost each application one short outage on 2026-10-25. The old release
  was uninstalled, which removes its volume object and keeps the directory. The
  directory moved if the application was renamed. The next deploy created the new
  namespace and bound the same data.
- The model contract supplies the client settings for signews-api.
- A new application needs no entry here. The rules above decide all its names.

## Revisions

Revised 2026-12-16: namespaces are `services-<capability>`, `host` and `<app>-<env>` for every application; labels are `studio.jterrazz.com/tier: service | application`; paths and folders follow `files/names.yaml`; private host rules are now in ADR-045.

Revised 2026-12-18: [ADR-050](050-gateway-variables-follow-the-client.md) owns gateway variables.

Revised 2026-10-26: the substrate brand is `studio` (studio-os ADR-012), so
`jterrazz-intelligence` is `studio-intelligence`, the alert relay is
`studio-alerts`, and `os` is `studio-console`; the variable keeps its name.

Revised 2026-10-27: every label is under `studio.jterrazz.com/`, an app every environment
calls lives in one namespace `<app>` (`scope: shared`), and an app is named after its
repository unless the ownership policy pairs them ([ADR-029](029-an-app-is-declared-strictly-reads-its-own-secrets-and-is-reached-by-consent.md)).

Revised 2026-12-15: a platform service is named after its capability: folder, namespace `platform-<capability>` and Infisical folder ([ADR-032](032-a-capability-is-the-one-name-of-a-platform-service.md)).
