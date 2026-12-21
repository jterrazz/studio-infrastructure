# ADR-041: Grafana's folders mirror the tree and are derived

**Status:** Accepted
**Date:** 2026-12-15

## Context

Grafana did not follow the tree that everything else follows.

- **Folders had two sources.** The chart put each unit's dashboards in one flat
  folder, while each rule group named its own by hand: `platform`,
  `cli-proxy-api`, `signews-api`, `studio-prober`.
- **An empty database could create twins.** The two sidecars that load dashboards
  and rules raced each other into two folders with one title.
- **A removed rule kept running.** Its file was gone, but the rule still evaluated in
  the database, as `studio-intelligence` did after its rename.

A rehearsal on 2026-12-15, with Grafana 13.2.4 and k8s-sidecar 2.14.1, showed that
nested folders work without writing any folder uid:

- the dashboard provider, with `foldersFromFilesStructure`, creates one folder per
  directory and finds each by title inside its parent;
- the sidecar writes a ConfigMap into the directory its `grafana_folder` annotation
  names, slashes included, and removes the file from the old one when the annotation
  changes;
- a rule group's `folder` is a full path, resolved the same way.

## Decision

A Grafana folder is derived from the unit's identity and nothing else, so Grafana
shows the same tree as the repository.

| Unit | Folder |
| --- | --- |
| Service | `Services/<capability>/<service>` |
| Application | `Applications/<app>`, the prober's `Checks` dashboard included |
| Host | `Host`, at the top level, like Infisical's `/host` and `src/kubernetes/host/` |

The chart (`templates/telemetry.yaml`) sets both the dashboards' `grafana_folder`
annotation and every rule group's `folder`. The host unit was
`Services/telemetry/platform` until chart 2.3.0. Its uids are `host-<kind>` for a
dashboard and `host-<problem>` for a rule, since the 2.6.0 changes on 2026-12-16.

### No name says the unit twice

The folder names the unit, so nothing under it repeats it (chart 2.3.0).

- **A dashboard's title is its kind**: `Service`, `Business`. It was
  `<unit> / Service`.
- **A rules file is one group, named by the file.**
  `telemetry/alerts/runtime.yaml` is the group `runtime`. Three things fail the
  render: a file named after its unit, a second group, a written `name`.
- **A rule's title says the problem**: `Event-loop lag high`. One that starts with
  the unit's name fails, and so do two rules of one title in the unit.

Grafana then reads `Applications > signews-api > runtime > Event-loop lag high`.

### Files of two units never collide

The alerts sidecar writes every unit's rules into one directory, beside the contact
point's file. So a rules document is keyed `<unit>.<file>.yaml` in the unit's
ConfigMap. Keyed by the file's name alone, two units' files, or one named
`contact-point-slack`, would overwrite each other.

### The tree is rebuilt from files

No folder uid is written and no API call creates a folder, so an empty database
rebuilds the same tree. After each deploy, `roles/platform_releases` runs the
Grafana unit's hook (`hooks/folders.py`):

- it deletes the rules no file provides, merges twin folders, and removes every
  emptied folder, deepest first;
- it leaves and names a twin that holds content of its own, and never forces it. A
  provisioned dashboard refuses the API's DELETE. The twin empties when its unit
  renders into the derived path, and a later run removes it;
- it stops the cleanup, and can fail the deploy, when a rule is missing or paused or
  when the sidecar's files differ from the ConfigMaps.

`src/kubernetes/services/telemetry/grafana/tests/grafana-folders.test.sh` covers
this, from production's two `studio-prober` folders of 2026-12-15.

## Consequences

- **An author writes neither a folder nor a uid for one.** The chart refuses every
  written `folder:` and every written group `name`. Moving a unit to another capability moves
  its folder.
- **A change of uid separates a rule's history.** On 2026-12-16 Grafana still showed
  `platform-scrape-target-down` under ID 6 and `platform-certificate-expiring` under
  ID 7, while their `host-*` successors had IDs 28 and 22. Earlier events stay under
  the old IDs. A change of title alone keeps the rule's ID.
- **A rule whose folder or title changes starts new alert instances**, because
  `grafana_folder` and `alertname` are labels. One that fires during the change
  resolves and fires again, once.
- **A silence or a policy that matches `grafana_folder` must name the full path.**
  The platform's alerts carry `Host`.
- **Slack messages read as before.** studio-alerts titles one
  `<last segment of grafana_folder> · <rule title>`, such as
  `signews-api · Event-loop lag high` or `Host · Nightly export overdue`.
- **spwn-web kept a flat folder** while it rendered through the frozen `app` chart, until
  2026-12-15. It is now `Applications/spwn-web`.

## Revisions

Revised 2026-12-21, to drop the applications' chart version.

Revised 2026-12-15 (chart 2.3.0): the host level is the top-level folder `Host`, and no name repeats the unit.

Revised 2026-12-16: the host unit is of kind `Host`, named `host` in the namespace `host` with uids `host-*`; the cleanup is the Grafana unit's hook; a written folder or group name fails the render.

Revised 2026-12-19. The prober now publishes Checks. HTTP-only units link to Ingress.

The owner accepted it on 2026-12-15 ("accept them all").
