# ADR-041: Grafana's folders mirror the tree and are derived

**Status:** Accepted
**Date:** 2026-12-15

The owner accepted it on 2026-12-15 ("accept them all").

## Context

Dashboards landed in one flat folder per unit, named by the chart, while each
rule group named its own folder by hand: `platform`, `cli-proxy-api`,
`signews-api`, `studio-prober`. Nothing tied the two together, and the tree the
founder accepted for everything else (a third-party tool is a Service under
`services/<capability>/<service>`, the founder's code an Application) did not
reach Grafana. A fresh database also raced the two sidecars into twin folders of
one title, and a removed rule file left its rules evaluating in the database
(`studio-intelligence`, after its rename).

Measured on Grafana 13.2.4 and k8s-sidecar 2.14.1 (rehearsal, 2026-12-15):
the dashboard provider with `foldersFromFilesStructure` creates one folder per
directory, nested, finding each by title inside its parent; the sidecar writes a
ConfigMap into the directory its `grafana_folder` annotation names, slashes
included, and removes the file from the old one when the annotation changes; a
rule group's `folder` is a full path, resolved the same way. Both provisioners
therefore land in the same nested folders, by title, with no folder uid written.

## Decision

- **The folder is derived from the unit's identity and nothing else**:
  `Services/<capability>/<service>` for a Service, `Applications/<app>` for an
  Application (`charts/manifest`, `templates/telemetry.yaml`). The dashboards'
  `grafana_folder` annotation and every rule group's `folder` are set by the
  chart; a group that writes another folder fails the render.
- **The platform's dashboards and rules are the host level**: `Host`, top level,
  as Infisical's `/host` and the tree's `src/kubernetes/host/` (revised
  2026-12-15, chart 2.3.0; it was `Services/telemetry/platform`). The helmfile
  passes `context.level: host` for that folder alone, the chart derives `Host`
  from it, and an Application refuses a level. The unit keeps its name, release
  and namespace (`platform` in `platform-telemetry`), so its dashboard uids, rule
  uids and Record do not change. The prober is an Application:
  `Applications/studio-prober`, its `Studio` dashboard included.
- **No name says the unit twice** (revised 2026-12-15, chart 2.3.0): the folder
  names the unit, so nothing under it repeats it. A dashboard is titled by its
  kind alone (`Service`, `Business`; it was `<unit> / Service`). A rules file is
  one rule group, named by the file (`telemetry/alerts/runtime.yaml` is the
  group `runtime`; a file named after its unit, a second group, or a written
  `name` other than the file's fails the render). A rule's title says the
  problem (`Event-loop lag high`); one that starts with the unit's name fails,
  and so do two rules of one title in the unit. Grafana then reads
  `Applications > signews-api > runtime > Event-loop lag high` and
  `Applications > jterrazz-web > Service`. Dashboard uids, rule uids and rule
  ids do not move, so links and state history are kept.
- **A rules document is keyed by its unit too** (chart 2.3.0): `<unit>.<file>.yaml`
  in the unit's ConfigMap, since the alerts sidecar writes every unit's into one
  directory, beside the contact point's file: keyed by the file's name alone, two
  units' files (or one named `contact-point-slack`) would overwrite each other.
- **The tree is rebuilt from files**: no folder uid, no API call creates it, so
  an empty database rebuilds the same tree. After each deploy,
  `roles/releases` (`files/grafana-folders.py`) deletes rules no file provides,
  merges twin folders and removes every emptied folder, deepest first. A twin
  that holds content of its own (rules, dashboards: a provisioned dashboard
  refuses the API's DELETE) is left and named, never forced: it empties when its
  unit renders into the derived path, and a later run removes it. The task
  never fails on what Grafana holds (`src/kubernetes/services/telemetry/grafana/tests/grafana-folders.test.sh`,
  from production's two `studio-prober` folders of 2026-12-15).

## Consequences

- An author writes neither a folder nor a uid for one. Moving a unit to another
  capability moves its folder with it.
- `grafana_folder`, the label every alert instance carries, becomes the full path.
  A rule that changes folder starts new alert instances: one that fires during
  the move resolves and fires again, once. studio-alerts titles a message with
  the path's last segment, the unit's name, as before.
- A silence or a policy matching `grafana_folder` must name the path. The
  platform's alerts carry `grafana_folder: Host`, and studio-alerts titles them
  `Host · <problem>`.
- 2.3.0 refuses every `folder:`: since signews-api and studio-prober stopped
  writing their flat one, nothing accepts it. Until every application deploys
  with 2.3.0, a group may still write `name: <its file's name>`, which 2.2.0
  requires and 2.3.0 derives anyway (`hazard: temporary`); then any `name` fails.
- Slack keeps naming the unit: studio-alerts titles a message
  `<last segment of grafana_folder> · <rule title>` (`signews-api · Event-loop
  lag high`, `Host · Export older than 30 hours`), the same text as before,
  since it already dropped a title's copy of the unit. A rule whose title
  changes starts new alert instances (`alertname` is a label), so one that
  fires during the change resolves and fires again, once.
- spwn-web rendered through the frozen `app` chart, its dashboard in the
  top-level folder `spwn-web`, until it moved to `charts/manifest`
  (2026-12-15): `Applications/spwn-web`.
