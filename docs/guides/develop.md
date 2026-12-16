# Developing

How a change to this tree is made: what it owes before a commit, the rules for
editing any manifest or values file, and the conventions the layout implies but
does not state. What the system is lives in [Architecture](../concepts/architecture.md),
what proves a change in [Test](test.md), what to type when something is down
in [Operate](operate.md).

## Before you commit

`make check` (alias `make lint`) runs what CI runs on the tree: shellcheck,
the script tests, ansible-lint, helm lint and helm-unittest on both charts,
the catalog's freshness, actionlint, the content check (`make check-docs`) and
the specs project's own check (`make check-specs`). What each proves, and what
CI adds, is [Test](test.md).

A change to `charts/manifest` (templates, schema, `values.yaml`, anything under
`files/`: the catalog, the grants) bumps `version:` in its
`Chart.yaml`. The registry never takes a version twice and the publisher fails
a deploy whose chart differs from the one published at its version, so a
forgotten bump fails the next deploy, loudly; an application gets the change
when its repository moves its pin ([Release](release.md#the-manifest-chart)).

A change to what a Service exposes regenerates the catalog: `make generate`,
and the chart's version moves with it.

## Editing config

The best comment is a deleted line of config. Apply these rules to every
manifest, values file, template, role and workflow.

1. **Check the upstream default before writing a value** (`helm show values
   <chart> --version <pin>`, the binary's `--help`, the Kubernetes API
   defaults). A value equal to the default is deleted with its comment; one
   that differs keeps one line naming the reason.
2. **A knob nothing sets is dead weight.** Grep before adding a key, and never
   default one key in two places: `values.yaml` owns the chart's defaults.
3. **Prefer the default when it fails faster, uses less memory or is one fewer
   moving part**, and say the improvement in numbers.
4. **A comment states a live fact the line cannot.** Each opens with its kind,
   which `make check-docs` checks: `invariant:` (this must match that), `hazard:`
   (change it and something breaks or data moves), `outside:` (a fact of a
   system beyond this tree) or `value:` (why this number). One line where
   possible. History, measurements and alternatives belong in a decision record
   under [decisions/](../decisions/), which the comment names as `(ADR-NNN)`.
5. **Say it once.** The ADR owns the why, the guide the how, the comment the
   line-level hazard, a service's README what is not in code. When you delete a
   value, grep for what pointed at it.
6. **A file goes where its format's owner says** ([ADR-033](../decisions/033-one-manifest-per-unit-and-the-format-owner-owns-the-file.md)):
   our vocabulary in `manifest.yaml`, Grafana's in `telemetry/`, a tool's own in
   `upstream/`. A setting the manifest can say is never a raw object.

Comments inside a file rendered onto the node (the k3s templates, the nftables
guard, the systemd units) are file content: editing one re-renders the file and
fires its handler, a k3s restart for the k3s templates.

## Conventions the layout implies

- **A unit is a folder.** A platform service is
  `src/kubernetes/services/<capability>/<service>/`, its `identity.name` the
  folder's name; the helmfile finds it and nothing else lists it
  ([Add a service](add-a-service.md)).
- **`src/ansible/inventories/group_vars/all/` is the config surface**, one
  file per concern (`k3s`, `dns`, `secrets`, `backup`), and it must
  stay beside the inventories, the only place Ansible loads it from. Role
  `defaults/` hold what nobody should touch (`k3s_data_dir`, `infisical_api`);
  the plays read tool versions separately.
- **Edit tool pins in `versions.yaml`**. Update each Linux archive digest
  from the same release. The plays use `vars_files`, CI installs binaries
  with `src/scripts/tools.sh` and the upgrade test derives its k3s image.
  Run `make tools` to refresh pip and Galaxy inputs, then `make check-versions`.
  Unit images and upstream charts stay in manifests. The docs checker
  uses the specs project's exact npm dependency.
- **A role is one responsibility against one system.** The host play is
  `base`, `security`, `resolved`, `tailscale`, `k3s`, `backup`; the platform
  play is `cluster` (the objects of no release, and CoreDNS), `cloudflare` (the
  records nothing else creates), `helm` (the node's tools), `releases` (every
  helmfile pass) and `publish` (the manifest chart). Each role's name is its
  tag.
- **A volume's directory is written, never derived**: `storage.<volume>.path`,
  absolute for a Service, relative to `/var/lib/k8s-data/<instance>` for an
  Application. `charts/manifest/tests/storage_paths_test.yaml` pins every live
  one; a line there changes only with a migration of the data it names.
- **Immutable fields mean delete and recreate**: a Deployment selector, a PV's
  `hostPath.type`, a binding's `roleRef`. A changed unit name, capability,
  volume name or path moves or orphans live data.
- **One helmfile, four passes**, all derived: `cluster`, `operators` (a
  `runtime.chart` with `crds: true`), `claims` (the `<service>-manifest`
  releases an upstream chart mounts), then every release
  ([ADR-009](../decisions/009-one-helmfile-declares-every-platform-release.md)).
  Its `.gotmpl` suffix is what renders its `requiredEnv` calls. One release is
  redeployed with `./src/scripts/helmfile.sh apply -l name=<release>`.
- **CI never runs the host layer**: those roles restart sshd and tailscaled
  under the runner's own session, and creating the VM is `orbctl` on the Mac.
- **The cluster is discovered, never listed.** The platform contract
  (`specs/specs/api`) probes what each IngressRoute's `studio.jterrazz.com/smoke-*`
  annotations say, the prober runs what each Record says, and
  `make redeploy-apps` reads `studio.jterrazz.com/repository` off the app
  Deployments ([ADR-016](../decisions/016-every-fact-has-one-home.md)).
- **`make render-diff`** shows what a change does to what the cluster runs,
  against a git ref, with no cluster: read it before any change that touches a
  name, a port or a volume.

## The VM is built one way

The OrbStack image has quirks a stock server does not: `orb create debian` is
bookworm, `orbctl create -u root` is broken, sshd is absent, the DHCP resolver
drops queries. `deploy.sh` and `roles/{base,resolved}` repair each, and every
OrbStack image change is a review of them
([ADR-004](../decisions/004-one-orbstack-vm-is-the-only-target.md)). Storage
tuning on this host spends fewer fsyncs, never fewer bytes: a guest fsync is a
`F_FULLFSYNC` on the Mac
([ADR-008](../decisions/008-storage-on-orbstack-spends-fsyncs-not-bytes.md)).

## Networking

- **Ports in a NetworkPolicy are pod ports**, and hostNetwork clients match
  only an ipBlock ([ADR-011](../decisions/011-every-namespace-is-default-deny.md)).
- **The kube-system policy must admit klipper-lb**: miss it and public traffic
  works while every tailnet client is refused
  ([ADR-003](../decisions/003-traefiks-service-is-the-tailnet-gate.md)).
- **buildkit runs with `network=host` in app CI**
  (`studio-actions/actions/build-image`), or the registry's name
  NXDOMAINs on the public CNAME chain.

## DNS has exactly three owners

- **Private**: one wildcard per private zone, `*.internal.jterrazz.com` for
  products and platform services (`console.internal`, `grafana.internal`) and
  `*.staging.jterrazz.com` for staging environments. A new private host needs
  no change here, only `to: [tailnet]` on its `exposes` entry: CoreDNS answers
  both zones in-cluster, the public wildcards outside.
- **Public**: external-dns owns each public host's record. An entry with
  `to: [internet]` sits on Traefik's `tunnel` entrypoint and carries the
  annotation external-dns reads, which writes a proxied CNAME to
  `tunnel.jterrazz.com` within seconds of the deploy; nothing lands here
  ([ADR-026](../decisions/026-a-public-route-is-published-by-its-ingressroute.md)).
- **The platform deploy**: `dns_records` in group_vars, the three records
  nothing else creates, converged on every platform deploy (tag `cloudflare`)
  with `CLOUDFLARE_RECORDS_TOKEN`, each name held to exactly that one record,
  so a record edited in the dashboard comes back. It never grows into a
  per-service list
  ([ADR-012](../decisions/012-private-hostnames-are-wildcard-zones.md)).

| Name         | Type  | Content                                                      | Proxied |
| ------------ | ----- | ------------------------------------------------------------ | ------- |
| `*.internal` | CNAME | the node's tailnet name (`tailscale_dns_hostname`)           | no      |
| `*.staging`  | CNAME | the node's tailnet name                                      | no      |
| `tunnel`     | CNAME | `<tunnel id>.cfargotunnel.com`, the tunnel token's `t` field | yes     |

The wildcards only make a name resolve to a `100.x` address; the route's
entrypoint is the enforcement ([Security](../concepts/security.md)): a private
route sits on `websecure`, which cloudflared cannot reach, so a staging host
exposed `to: [internet]` is the mistake to look for, and the platform contract
fails on it. A wildcard matches one label: `svc.internal`, never
`a.b.internal`. Why each record exists is
[ADR-012](../decisions/012-private-hostnames-are-wildcard-zones.md).

Removing an entry from `dns_records` does not delete its record, and
external-dns runs upsert-only, so a public route removed leaves its CNAME:
delete either from the dashboard.

```bash
dig +short grafana.internal.jterrazz.com    # the tailnet name
dig +short example-api.staging.jterrazz.com # the tailnet name
dig +short analytics.jterrazz.com           # Cloudflare addresses
```

A new public zone is two steps: add it to `CLOUDFLARE_RECORDS_TOKEN`'s zones,
and set its SSL mode to Full (Strict). Nothing here issues it a certificate:
its TLS ends at the Cloudflare edge.
