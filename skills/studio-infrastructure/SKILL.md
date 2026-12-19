---
name: studio-infrastructure
description: "Infrastructure and deployment for jterrazz projects: k3s, Helm, Traefik, CI/CD deploy. Use when deploying apps, configuring Kubernetes, adding domains, or troubleshooting infra."
---

# studio-infrastructure

One k3s cluster on one machine: an OrbStack VM (`studio-infrastructure`,
Debian 13 trixie, arm64) on the dev Mac, in the `studio-infrastructure`
repository. `tools/deliver/deploy.sh` creates it, Ansible configures it, and
Helmfile deploys one release per unit folder. Everything that runs is a unit
with one `manifest.yaml` (`apiVersion: studio.jterrazz.com/v2`): a
third-party tool is a `Service` in
`src/kubernetes/services/<capability>/<service>/` (namespace
`<capability>-<service>`); the founder's code is an `Application` in its own
repository's `.infrastructure/`, which deploys itself, as its GitHub OIDC
identity, through the `manifest` chart published there at a version it pins.

Public traffic enters through a Cloudflare tunnel onto Traefik's `tunnel`
entrypoint, and external-dns writes each public host's record off its
IngressRoute; private hosts sit on `websecure`, which only the tailnet
reaches.

## Where things are documented

| Need                                              | Read                                  |
| ------------------------------------------------- | ------------------------------------- |
| The map of the manual                             | `docs/README.md`                      |
| How it fits together                              | `docs/concepts/architecture.md`       |
| How things are named, and the kept exceptions     | `docs/concepts/names.md`              |
| What keeps a request out, and what proves it      | `docs/concepts/security.md`           |
| Who may talk to whom, health, the AI doors        | `docs/concepts/{connections,health,gateways}.md` |
| Deploying an app: what the contract is            | `docs/reference/deploy-contract.md`   |
| Every `manifest.yaml` key                         | `docs/reference/manifest.md`          |
| Adding a service, an app, a check, an MCP server  | `docs/guides/add-*.md`, `expose-an-mcp.md` |
| Editing a manifest, values file, template or role | `docs/guides/develop.md`              |
| Where a secret lives                              | `docs/reference/secrets.md`           |
| Troubleshooting                                   | `docs/guides/operate.md`              |
| Backup, restore, repave, rotate, database majors  | `docs/guides/{back-up-and-restore,repave-the-cluster,rotate-a-credential,upgrade-a-datastore}.md` |
| What proves a change, and what a deploy proves    | `docs/guides/test.md`                 |
| Why a choice was made                             | `docs/decisions/`                     |
| Dashboards and alert rules                        | the `studio-grafana` skill      |

## Commands

```bash
make deploy           # create the VM if absent, then Ansible site.yml
make deploy LAYER=platform  # Ansible platform.yml only, everything above k3s
make diff             # compare rendered files with origin/main
make diff-live        # compare the platform with the cluster
make test VANTAGE=auto            # the platform contract from the Mac
make -s redeploy-apps # capture the verified fleet
make -s redeploy-apps FLEET=plan.json # preview only, APPLY=yes dispatches
make check            # the checks CI runs

orb -m studio-infrastructure -u root kubectl get pod -A   # cluster access from the Mac
./tools/deliver/helmfile.sh diff -l name=grafana              # one release
```

## Never

- **Never unpin `debian:trixie`** in `tools/deliver/deploy.sh`: a bare `debian`
  is bookworm, and every role is Debian-13-native.
- **Never change `charts/manifest` without bumping `version:`** in its
  `Chart.yaml`: a published version is never overwritten, and the deploy fails
  on a chart that differs from the one published at its version.
- **Never reintroduce a second deployment target** (`target`, `manageDns`,
  `deployment_target`).
- **Never `kubectl create ns`**: a service's namespace is derived from its
  capability folder by the helmfile, and an app's are created by its deploy as
  `<app>-<env>`.
- **Never name an app after anything but its owner**: `<brand>-<role>`
  (`studio-os`, `signews-api`), one name for its release, image,
  volume, data directory and Infisical folder (ADR-045).
- **Never spell a namespace, a secrets folder or a volume root by hand**: they
  derive from `src/kubernetes/charts/manifest/files/names.yaml`.
- **Never commit a secret**: Infisical holds them; `~/.config/studio-infrastructure/.env` holds only the
  `studio-host` credentials.
- **Never change a unit's name, capability, volume name or `storage.<v>.path`
  without moving its data**: they address live data, and `path` is always
  written, never derived.
- **Never let a flow be one-sided**: the provider's `to` and the consumer's
  `consumes` both name it (ADR-034).
- **Never route an MCP server around `ai/agentgateway`**: its path is left off
  every route (`except`), its entry `to: [agentgateway]` (ADR-038).
- **Never add a Public Hostname in the Cloudflare dashboard**: the tunnel has
  one catch-all rule the deploy converges, and a route is public by
  `to: [internet]` on its `exposes` entry (ADR-026).
- **Never add a hostname table to the platform contract**: each route's
  `studio.jterrazz.com/smoke-*` annotations are its check, set by `smoke:` in
  the manifest that owns the route.
