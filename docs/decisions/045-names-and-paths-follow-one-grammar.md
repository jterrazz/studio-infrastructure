# ADR-045: Names and paths follow one grammar, and the exceptions are written

**Status:** Accepted
**Date:** 2026-12-16

Revised 2026-12-18. [ADR-050](050-gateway-variables-follow-the-client.md) defines gateway environment variables.

Written 2026-12-16 from the founder's decisions of 2026-12-15 and 2026-12-16
and from the tree that implements them (manifest chart 3.0.x). It supersedes
[ADR-023](023-names-follow-the-owner-and-one-name-runs-through-everything.md)
and [ADR-032](032-a-capability-is-the-one-name-of-a-platform-service.md)
and extends their rules to hostnames, paths and the exceptions.

Revised 2026-12-16 to retire old hostnames at client cutover.

Revised 2026-12-17 for one namespace per service (ADR-045).

Revised 2026-12-18 to follow XDG on the cluster Mac.

Revised 2026-12-18 to name both gateways after their tools for consistency with every other internal host.

## Context

ADR-023 had been revised five times, each revision one more name. Three
things still had no rule. Volume directories sat under `/var/lib/k8s-data` in
four mixed layouts, so a path could not be derived from a unit. Hostnames
followed the unit (`<unit>.internal`), which three hosts already contradicted
and which wrote a vendor's name into every client's configuration. And the
patterns themselves had no home: the namespace prefix, the volume root and
the secrets path were spelled again in both charts, the helmfile, the
admission policy, Ansible and the scripts, so one rename touched about thirty
files.

Moving paths and namespaces separately would have recreated every volume
twice, since a volume's claim reference carries its namespace. The founder
asked for one final state with nothing left from before, and accepted
downtime for it.

## Decision

- **One tree, mirrored by every system.** The host level, then
  `services/<capability>/<service>`, then `applications/<app>`. Namespaces are
  `host`, `<capability>-<service>` and `<app>-<environment>`; Infisical folders
  `/host`, `/services/<capability>/<service>` and `/applications/<app>`;
  Grafana folders `Host`, `Services/<capability>/<service>` and
  `Applications/<app>`.
- **The Mac separates data, configuration and state.** The account keeps
  volumes, exports and snapshots in `~/.local/share/studio-infrastructure`,
  credentials in `~/.config/studio-infrastructure/.env` (0600) and audit
  logs in `~/.local/state/studio-infrastructure`. Each directory is 0700.
- **The VM links `/srv/studio/volumes` to the Mac volumes**, in
  `volumes/services/<capability>/<service>/<volume>` and
  `volumes/applications/<app>/<environment>/<volume>`, with the snapshots
  (`backups/`) and the nightly exports (`exports/`) beside them on the same
  root. Data local to the node and
  lost at a rebuild lives under `/var/lib/studio`. Every volume is a hostPath
  of type `Directory`: a missing directory is a wrong path, never a new
  volume.
- **The grammar has one home**, `charts/manifest/files/names.yaml`, shipped in
  the published chart. Every reader derives from it; a check compares the tree
  and the generated catalog with it. A change to it is a chart version.
- **A service is named after its software, an application after its
  repository.** The capability already says the role. A workload is prefixed
  by its unit.
- **An internal hostname names the tool or product.** The model gateway
  uses `cli-proxy-api` for its host label and its contract. It injects
  `OPENAI_BASE_URL` and `OPENAI_API_KEY`. Each MCP group has a path on `agentgateway`.
  Both gateways switch with their clients and keep no alias.
- **A hostname in a staged migration is served beside its successor** until clients
  switch, then removed. No redirect for an endpoint clients
  POST to.
- **The exceptions are kept and written**: `signews.jterrazz.com` (the mobile
  application's API on the founder's domain), `signews-next.jterrazz.com`
  (served until the App Store replaces build 4.0.0), `signews.internal` (a product keeps one label
  across zones), `plan` with `plan-api` (its authentication library needs a
  host, not a path), `registry` (never renamed: every image reference holds
  it), `analytics.jterrazz.com` (embedded in the sites), Traefik in
  `kube-system` (including its shared middlewares, TLS store and wildcard certificates), the Infisical project `studio-ci` (a
  federated identity's own boundary), and OpenKnowledge, which stays.

## Consequences

- A service has its own security level, quota and Secret boundary. An application
  may share its prefix. Admission and rendering refuse an exact namespace collision.
- Metrics retain their original namespace label. History spans two series at cutover.

- One word finds a unit's code, pods, secrets, dashboards and data, and a
  path says who owns what it holds.
- Replacing a gateway also means updating the clients that hold its URL.
- The move cost one rehearsed window: 350 seconds of outage in production on
  2026-12-16, with every volume's files compared before and after.
- A token bound to a namespace dies with the namespace's name: the MCP
  clients' tokens were renewed in that window.
- The machines keep their former names until the deferred rename
  (`studio-nucleus`, `studio-vm-linux`), listed in `TODO.md`.
- ADR-023 and ADR-032 keep their context; where they differ from this record,
  this one states what holds.
