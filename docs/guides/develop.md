# Developing

How a change to this tree is made: the loop, what a change owes before it is
committed, the rules for editing any config, where a new shared thing goes,
and how the manual itself is kept true.

> **For:** anyone, person or agent, about to edit a manifest, a template, a role, a script or a page.
> **Before:** [Architecture](../concepts/architecture.md), [Units](../concepts/units.md), [Sharing](../concepts/sharing.md).
> **Next:** [Test](test.md), then [Release](release.md).

## When to use this

Before the first edit, and again before the commit. Joining a new thing to
the estate has its own guide: [a service](add-a-service.md),
[an application](add-an-application.md), [a check](add-a-check.md),
[an alert](add-an-alert.md), [an MCP server](expose-an-mcp.md).

## The loop

```mermaid
flowchart LR
  E["Edit the source<br/>(manifest, policy, template, role)"] --> G["make generate<br/>make reference"]
  G --> R["make render-diff<br/>what the cluster would run"]
  R --> C["make check<br/>what CI runs on the tree"]
  C --> P["Pull request<br/>Check + upgrade test on k3d"]
  P --> M["Merge: Main deploys<br/>and verifies"]
```

1. **Edit the source, never a derived file.** Anything under a `generated/`
   folder, any snapshot and any generated reference page is rewritten by its
   generator.
2. **Regenerate**: `make generate` (the catalog, the grants, the gateway's
   server list, both kubeconform schemas), `make reference` and
   `make alerts-reference` (the generated pages of the manual).
3. **Read the render**: `make render-diff` compares what the tree renders
   with a git ref, with no cluster. Read it before any change that touches a
   name, a port or a volume: its first section is the volumes, and a line
   that differs there is a datastore that would start empty.
4. **Check**: `make check`.
5. **Open a pull request**; a merge to `main` deploys
   ([Release](release.md)).

## Before you commit

`make check` (alias `make lint`) runs what CI runs on the tree; what each
target proves is [Test](test.md#1-run-the-tree-side-checks). On top of a
green check, a change owes:

- **A chart version, when the package changes.** A change to
  `charts/manifest` (templates, schema, `values.yaml`, anything under
  `files/`: the names, the catalog, the grants) bumps `version:` in its
  `Chart.yaml`, adds a line to its `CHANGELOG.md` and records the new digest
  in `charts/manifest.digests` (`make chart ARGS="digest src/kubernetes/charts/manifest"`).
  The registry never takes a version twice, so a forgotten bump fails the
  next deploy, loudly ([Release](release.md#2-publish-the-chart)).
- **A regenerated catalog, when a Service's exposure changes.** `make
  generate`, and the chart version moves with it, since the catalog travels
  inside the chart.
- **Its snapshots, read.** A failing snapshot is read first, then
  regenerated with `helm unittest -u`; the diff of the snapshot is part of
  the review.
- **Its documentation.** The page that owns the subject changes in the same
  commit, and a unit's README when the context that is not in code changes.
- **Its decision, when it reverses one.** A choice that contradicts an ADR
  is a new ADR, left `Proposed` by an agent; only the founder writes
  `Accepted`.

## Editing config

The best comment is a deleted line of config. Apply these rules to every
manifest, values file, template, role and workflow.

1. **Check the upstream default before writing a value** (`helm show values
   <chart> --version <pin>`, the binary's `--help`, the Kubernetes API
   defaults). A value equal to the default is deleted with its comment; one
   that differs keeps one line naming the reason.
2. **A knob nothing sets is dead weight.** Grep before adding a key, and
   never default one key in two places: `values.yaml` owns the chart's
   defaults.
3. **Prefer the default when it fails faster, uses less memory or is one
   fewer moving part**, and say the improvement in numbers.
4. **A comment states a live fact the line cannot**, and opens with its
   kind ([the keywords](#comment-keywords)).
5. **Say it once.** The ADR owns the why, the guide the how, the comment the
   line-level hazard, a unit's README what is not in code. When you delete a
   value, grep for what pointed at it
   ([ADR-016](../decisions/016-every-fact-has-one-home.md)).
6. **A file goes where its format's owner says**
   ([ADR-033](../decisions/033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)):
   our vocabulary in `manifest.yaml`, Grafana's in `telemetry/`, a tool's
   own in `upstream/`. A setting the manifest can say is never a raw object.

### Comment keywords

`make check-docs` checks that every comment in a script, a YAML file or a
template opens with one of four words. The word tells a reader what breaks
if the line is touched.

| Keyword | Says | Example |
| --- | --- | --- |
| `invariant:` | this must match that | "ports are pod ports everywhere" |
| `hazard:` | change it and something breaks or data moves | "hostPath.type is immutable" |
| `outside:` | a fact of a system beyond this tree | "OrbStack VMs ship without sshd" |
| `value:` | why this number | "seven nights: a loss costs a day" |

One line where possible. History, measurements and alternatives belong in a
decision record, which the comment names as `(ADR-NNN)`. A temporary hazard
records its removal condition in `TODO.md`. Comments inside a file rendered
onto the node (the k3s templates, the nftables guard, the systemd units) are
file content: editing one re-renders the file and fires its handler, a k3s
restart for the k3s templates.

## Where a new shared thing goes

When two readers need a fact, ask who can change it. The six families and
the placement rule are [Sharing](../concepts/sharing.md)
([ADR-043](../decisions/043-sharing.md)); the short form:

| The new thing | Goes to |
| --- | --- |
| can be computed from a source that exists | a generator with a `--check` mode; its output under `generated/` |
| describes one unit | that unit's folder, `manifest.yaml` first |
| grants someone a right | `src/kubernetes/policy/`, one line per beneficiary |
| must be read alike by two parties | the published chart (`files/names.yaml`, the schema), with a version |
| is code | a template, role or script that names no unit |
| proves something | the `tests/` of what it proves |

A value written by hand in two files is a defect, unless one of the two is
a consent: the provider's `exposes.to` and the consumer's `consumes`, or
the platform's host grant and the application's route. Consent written
twice is the point, not a duplication.

## Conventions the layout implies

- **A unit is a folder.** A platform service is
  `src/kubernetes/services/<capability>/<service>/`, its `identity.name`
  the folder's name; the helmfile finds it and nothing else lists it.
- **Names are derived from one grammar**,
  `src/kubernetes/charts/manifest/files/names.yaml`: namespaces, secrets
  folders, volume roots, Grafana folders. Nothing spells one again
  ([Names](../concepts/names.md)); `make check-names` compares the tree and
  its Records with it.
- **`src/ansible/inventories/group_vars/all/` is the node's config
  surface**, one file per concern (`dns`, `backup`, `deploy-secrets`), and
  it stays beside the inventories, the only place Ansible loads it from.
  Role `defaults/` hold what nobody should touch.
- **Tool pins live in `versions.yaml`**, each with the digest of its
  archives. The plays read it with `vars_files`, CI installs binaries with
  `src/scripts/tools.sh`, and the upgrade test derives its k3s image from
  it. After an edit, `make tools` refreshes the pip and Galaxy inputs and
  `make check-versions` refuses stale ones. Unit images and upstream charts
  stay in their manifests.
- **A role is one responsibility against one system.** The host play is
  `base`, `security`, `resolved`, `tailscale`, `k3s`, `backup`; the
  platform play is `cluster_fixups` (CoreDNS and the objects of no
  release), `cloudflare` (the records nothing else creates), `tools` (the
  node's helm and helmfile) and `releases` (every helmfile pass, with
  `bootstrap` for the Secrets Infisical cannot provide).
- **A volume's directory is written, never derived**:
  `storage.<volume>.path`, absolute for a Service, relative to
  `/srv/studio/volumes/applications/<app>/<environment>` for an
  Application. `charts/manifest/tests/storage_paths_test.yaml` pins every
  Service's; a line there changes only with a migration of the data it
  names. Every volume is `hostPath.type: Directory`: a missing directory
  stops the pod instead of starting a datastore empty.
- **Immutable fields mean delete and recreate**: a Deployment selector, a
  PersistentVolume's `hostPath.type`, a binding's `roleRef`. A changed unit
  name, capability, volume name or path moves or orphans live data.
- **One helmfile, four passes**, all derived: `cluster`, `operators`,
  `claims`, then every release
  ([ADR-009](../decisions/009-one-helmfile-declares-every-platform-release.md)).
  One release is redeployed with
  `./src/scripts/helmfile.sh apply -l name=<release>`.
- **CI never runs the host layer**: those roles restart sshd and tailscaled
  under the runner's own session, and creating the VM is `orbctl` on the
  Mac. A change under a host role ships with `make deploy`.
- **The cluster is discovered, never listed.** The platform contract probes
  what each route's `studio.jterrazz.com/smoke-*` annotations say, the
  prober runs what each Record says, and `make redeploy-apps` reads
  `studio.jterrazz.com/repository` off the application Deployments.

## The node is built one way

The OrbStack image has quirks a stock server does not: `orb create debian`
is bookworm, `orbctl create -u root` is broken, sshd is absent, the DHCP
resolver drops queries. `src/scripts/deploy.sh` and the `base` and
`resolved` roles repair each, and every OrbStack image change is a review of
them ([ADR-004](../decisions/004-one-orbstack-vm-is-the-only-target.md)).
Storage tuning on this node spends fewer fsyncs, never fewer bytes: a guest
fsync is an `F_FULLFSYNC` on the Mac
([ADR-008](../decisions/008-storage-on-orbstack-spends-fsyncs-not-bytes.md)).
The whole picture is [Node](../concepts/node.md).

## Networking rules that bite

- **Ports in a NetworkPolicy are pod ports**, and hostNetwork clients match
  only an ipBlock
  ([ADR-011](../decisions/011-every-namespace-is-default-deny.md)).
- **The kube-system policy must admit klipper-lb**: miss it and public
  traffic works while every tailnet client is refused
  ([ADR-003](../decisions/003-traefiks-service-is-the-tailnet-gate.md)).
- **buildkit runs with `network=host` in application CI** (studio-actions,
  `actions/build-image`), or the registry's name fails to resolve on the
  public CNAME chain.

## DNS has exactly three owners

- **Private**: one wildcard per private zone, `*.internal.jterrazz.com`
  for products and platform services and `*.staging.jterrazz.com` for
  staging environments. A new private host needs no DNS change, only
  `to: [tailnet]` on its `exposes` entry: CoreDNS answers both zones in the
  cluster, the public wildcards outside.
- **Public**: external-dns owns each public host's record. An entry with
  `to: [internet]` sits on Traefik's `tunnel` entrypoint and carries the
  annotation external-dns reads; it writes a proxied CNAME to
  `tunnel.jterrazz.com` within seconds of the deploy
  ([ADR-026](../decisions/026-a-public-route-is-published-by-its-ingressroute.md)).
- **The platform deploy**: `dns_records` in group_vars, the three records
  nothing else creates, converged on every platform deploy (tag
  `cloudflare`). It never grows into a per-service list
  ([ADR-012](../decisions/012-private-hostnames-are-wildcard-zones.md)).

| Name | Type | Content | Proxied |
| --- | --- | --- | --- |
| `*.internal` | CNAME | the node's tailnet name (`tailscale_dns_hostname`) | no |
| `*.staging` | CNAME | the node's tailnet name | no |
| `tunnel` | CNAME | `<tunnel id>.cfargotunnel.com`, the tunnel token's `t` field | yes |

The wildcards only make a name resolve to a `100.x` address; the route's
entrypoint is the enforcement ([Security](../concepts/security.md)). A
private route sits on `websecure`, which cloudflared cannot reach, so a
staging host exposed `to: [internet]` is the mistake to look for, and the
platform contract fails on it. A wildcard matches one label:
`svc.internal`, never `a.b.internal`.

Removing an entry from `dns_records` does not delete its record, and
external-dns never deletes one either
([Operate](operate.md#remove-a-public-route)). A new public zone is two
steps: add it to the zones of `CLOUDFLARE_RECORDS_TOKEN`, and set its SSL
mode to Full (Strict). Nothing here issues it a certificate: its TLS ends at
the Cloudflare edge.

```bash
dig +short grafana.internal.jterrazz.com    # the tailnet name
dig +short analytics.jterrazz.com           # Cloudflare addresses
```

## Maintaining the manual

The manual is checked like code, and part of it is generated.

- **Layout.** `docs/` holds a map and four flat sections (`start/`,
  `guides/`, `concepts/`, `reference/`) beside `decisions/`. Every page is
  linked from `docs/README.md`; a page with no row fails the check.
- **Generated pages.** A reference page whose source is a file is written
  by a program: `make reference` renders the pages read off the names
  grammar, the policy, the manifests and `versions.yaml`, and
  `make alerts-reference` renders the alert catalogue from the rule files,
  the Records and each unit README's `## Alerts` section. `make check`
  fails when a committed page is behind its source. Edit the source, never
  the page; a generated region sits between `GENERATED` markers.
- **Prose gates** (`make check-docs`): no em dash, a paragraph of twelve
  lines at most, a fenced block that breathes within fifteen lines, a
  section over thirty lines broken by a subheading or a list, every
  relative link and backticked repository path resolving.
- **What a page owes.** Who it is for, why the thing exists, how it works,
  what was rejected with its ADR, and what can go wrong. A concept copies
  no value and links the reference; a guide ends on a proof.
- **Decisions.** `docs/decisions/` is numbered without a gap, from
  `_template.md`. The Decision section states what holds today: when the
  tree changes it, edit in place and add a `Revised YYYY-MM-DD` line.

## Prove it

`make check` is green, `make render-diff` shows only what you meant to
change, and the pull request's Check, upgrade test included, passes
([Test](test.md)).

## If it goes wrong

| Symptom | Cause | Gesture |
| --- | --- | --- |
| `make check-generated` fails | a derived file is behind its source | `make generate`, commit the result |
| `make chart` fails on the digest | the package changed without a version bump | bump `Chart.yaml`, record the digest |
| A snapshot fails | the render changed | read the diff; if intended, `helm unittest -u` |
| `make check-docs` names a page | a prose gate or a dead link | the finding carries its line and its rule |
| `render-diff` shows one object removed and one added | a rename: objects are matched by namespace and name | read both halves as one change |
| A render fails with "does not admit" or an unknown name | consent is missing on the provider's side | add the consumer to the provider's `to`, regenerate ([Connections](../concepts/connections.md)) |
