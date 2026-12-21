# ADR-045: Names and paths follow one grammar, and the exceptions are written

**Status:** Accepted
**Date:** 2026-12-16

## Context

[ADR-023](023-names-follow-the-owner-and-one-name-runs-through-everything.md), the
former rule on names, had been revised five times, each time for one more name.
Three things still had no rule.

- **Volume directories** sat under `/var/lib/k8s-data` in four mixed layouts, so a
  path could not be derived from a unit.
- **Hostnames** followed the unit (`<unit>.internal`). Three hosts already
  contradicted that, and it wrote a vendor's name into every client's configuration.
- **The patterns themselves had no home.** The namespace prefix, the volume root and
  the secrets path were spelled again in both charts, the helmfile, the admission
  policy, Ansible and the scripts. One rename touched about thirty files.

Moving paths and namespaces separately would have recreated every volume twice,
since a volume's claim carries its namespace. The founder asked for one final state
with nothing left from before, and accepted downtime for it.

## Decision

Every name and path follows one grammar, kept in one file, and the names that break
it are written down.

### One tree, mirrored by every system

| | Host | Service | Application |
| --- | --- | --- | --- |
| Namespace | `host` | `<capability>-<service>` | `<app>-<environment>` |
| Infisical | `/host` | `/services/<capability>/<service>` | `/applications/<app>` |
| Grafana | `Host` | `Services/<capability>/<service>` | `Applications/<app>` |
| Volumes | none | `volumes/services/<capability>/<service>/<volume>` | `volumes/applications/<app>/<environment>/<volume>` |

**The grammar has one home**, `charts/manifest/files/names.yaml`, shipped in the
published chart. Every reader derives from it. A check compares the tree and the
generated catalog with it. A change to it is a chart version.

### Where files live

- **The Mac separates data, configuration and state.** Volumes, exports and
  snapshots are in `~/.local/share/studio-infrastructure`, credentials in
  `~/.config/studio-infrastructure/.env` (0600), audit logs in
  `~/.local/state/studio-infrastructure`. Each directory is 0700.
- **The VM links `/srv/studio/volumes` to the Mac's volumes.** The snapshots
  (`backups/`) and the nightly exports (`exports/`) sit beside them on the same root.
- **Data that a rebuild may lose** is local to the node, under `/var/lib/studio`.
- **Every volume is a hostPath of type `Directory`.** A missing directory is a wrong
  path, never a new volume.

### How a thing is named

- **A service is named after its software, an application after its repository.** The
  capability already says the role. A workload is prefixed by its unit.
- **An internal hostname names the tool or product.** The model gateway uses
  `cli-proxy-api` for its host and its contract, and injects `OPENAI_BASE_URL` and
  `OPENAI_API_KEY`. Each MCP group is a path on `agentgateway`. Both gateways switch
  with their clients and keep no alias.
- **In a staged migration, the old hostname is served beside the new one** until
  clients switch, then removed. An endpoint that clients POST to is never
  redirected.

### The exceptions

| Name | Why it stays |
| --- | --- |
| `signews.jterrazz.com` | the mobile application's API, on the founder's domain |
| `signews-next.jterrazz.com` | served until the App Store replaces build 4.0.0 |
| `signews.internal` | a product keeps one label across zones |
| `registry` | every image reference holds it, so it is never renamed |
| `analytics.jterrazz.com` | embedded in the sites |
| Traefik in `kube-system` | with its shared middlewares, TLS store and wildcard certificates |
| Infisical project `studio-ci` | the boundary of a federated identity |
| OpenKnowledge | stays as it is |

## Consequences

- **One word finds a unit's code, pods, secrets, dashboards and data**, and a path
  says who owns what it holds.
- **Each service has its own security level, quota and Secret boundary.** An
  application may share a service's prefix. Admission and rendering refuse an exact
  namespace collision.
- **Metrics keep their original namespace label**, so history spans two series at the
  cutover.
- **Replacing a gateway also means updating the clients that hold its URL.**
- **The move cost one rehearsed window**: 350 seconds of outage in production on
  2026-12-16. Every volume's files were compared before and after.
- **A token bound to a namespace dies with that namespace's name.** The MCP clients'
  tokens were renewed in that window.
- **The machines keep their former names** until a deferred rename to `studio-nucleus` and
  `studio-vm-linux`.
- **ADR-023 and [ADR-032](032-a-capability-is-the-one-name-of-a-platform-service.md)
  keep their context.** Where they differ from this record, this one states what
  holds.

## Revisions

Revised 2026-12-18. [ADR-050](050-gateway-variables-follow-the-client.md) defines gateway environment variables.

Revised 2026-12-16 to retire old hostnames at client cutover.

Revised 2026-12-17 for one namespace per service (ADR-045).

Revised 2026-12-18 to follow XDG on the cluster Mac.

Revised 2026-12-18 to name both gateways after their tools for consistency with every other internal host.

Written 2026-12-16 from the founder's decisions of 2026-12-15 and 2026-12-16
and from the tree that implements them (manifest chart 3.0.x). It supersedes
[ADR-023](023-names-follow-the-owner-and-one-name-runs-through-everything.md)
and [ADR-032](032-a-capability-is-the-one-name-of-a-platform-service.md)
and extends their rules to hostnames, paths and the exceptions.
