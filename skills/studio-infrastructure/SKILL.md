---
name: studio-infrastructure
description: "Infrastructure and deployment for jterrazz projects: k3s, Helm, Traefik, CI/CD deploy. Use when deploying apps, configuring Kubernetes, adding domains, or troubleshooting infra."
---

# studio-infrastructure

The studio runs on one k3s cluster, in one virtual machine, on one Mac mini. The
`studio-infrastructure` repository describes all of it, and its pipeline deploys
it.

## What you need to know

- **Everything that runs is a unit**: one folder with one `manifest.yaml`.
  - A third-party tool is a `Service`, in
    `src/kubernetes/services/<capability>/<service>/`. Its namespace is
    `<capability>-<service>`.
  - The founder's code is an `Application`, in `.infrastructure/` of its own
    repository. Its own CI deploys it to `<app>-<environment>`, with the version
    of the `manifest` chart it pins and no stored credential.
- **Three layers deploy in order.** `tools/deliver/deploy.sh` creates the machine
  (OrbStack, Debian 13), Ansible configures it, and Helmfile installs one release
  per unit.
- **Public traffic** enters through a Cloudflare tunnel. **Private traffic** enters
  through the tailnet, the studio's private network. Both reach Traefik, on two
  separate entrypoints.
- **A change ships by a pull request.** Merging to `main` deploys it.

## Where to read

| Need | Read |
| --- | --- |
| The map of the manual | `docs/README.md` |
| How it fits together | `docs/concepts/architecture.md` |
| What a unit is | `docs/concepts/units.md` |
| How things are named | `docs/concepts/names.md` |
| Who may talk to whom | `docs/concepts/connections.md` |
| Models and MCP tools | `docs/concepts/gateways.md` |
| What an application owes | `docs/reference/deploy-contract.md` |
| Every `manifest.yaml` key | `docs/reference/manifest.md` |
| Add a service or an application | `docs/guides/add-a-service.md`, `docs/guides/add-an-application.md` |
| Add a check, an alert or an MCP server | `docs/guides/add-a-check.md`, `docs/guides/add-an-alert.md`, `docs/guides/expose-an-mcp.md` |
| What an edit owes before a commit | `docs/guides/develop.md` |
| What proves a change | `docs/guides/test.md` |
| Something is broken | `docs/guides/respond-to-an-alert.md`, `docs/guides/operate.md` |
| Where a secret lives | `docs/reference/secrets.md` |
| Back up, restore, rotate, upgrade, rebuild | `docs/README.md` lists the guides |
| Why a choice was made | `docs/decisions/` |
| Dashboards and alert rules | the `studio-grafana` skill |

## Commands

These only read, or change your checkout alone:

```bash
make check                    # the checks CI runs on the tree
make diff                     # what your change does to the rendered releases
make generate                 # refresh the generated files after an edit
make diff-live                # compare the platform with the running cluster
make test VANTAGE=auto        # test the live platform from this Mac
make -s redeploy-apps         # save the list of deployed applications
make -s redeploy-apps FLEET=plan.json  # preview a redeploy of that list
```

These change the live platform, and need the authority to deploy:

```bash
make deploy                   # the machine, then everything on it
make deploy LAYER=platform    # only what runs above k3s
make -s redeploy-apps FLEET=plan.json APPLY=yes  # redeploy the applications
```

On the Mac mini that hosts the cluster:

```bash
orb -m studio-infrastructure -u root kubectl get pod -A
./tools/deliver/helmfile.sh diff -l name=grafana   # one release
```

## Never

### Names and data

- **Rename a unit, its capability or a volume without moving its data.** The names
  address live data. `storage.<volume>.path` is always written, never derived.
- **Write a namespace, a secrets folder or a volume root by hand.** They derive
  from `src/kubernetes/charts/manifest/files/names.yaml`.
- **Run `kubectl create ns`.** The platform creates every namespace: a service's
  from its folder, an application's from its `instances` in
  `src/kubernetes/policy/applications.yaml`.
- **Name an application after anything but its owner and role**: `studio-os`,
  `signews-api`. One name serves its release, image, data and secrets.

### Reach

- **Declare one side of a flow.** The provider's `to` and the consumer's
  `consumes` must both name it.
- **Publish a route from the Cloudflare dashboard.** A route is public by
  `to: [internet]` in its manifest.
- **Add a private route without its proof.** Give it a line in
  `src/kubernetes/policy/private-routes.yaml`: a protected request and the
  refusal expected without a login, or `tailnet` if the route trusts the network.
- **Keep a list of hostnames for the tests.** Each route carries its own test, set
  by `smoke:` in its manifest.
- **Reach an MCP server around `agentgateway`.** Its path is left off every web
  route (`except`), and its entry says `to: [agentgateway]`.

### Platform

- **Commit a secret.** Infisical holds them.
  `~/.config/studio-infrastructure/.env` holds only the credentials that open it.
- **Change a packaged file of the `manifest` chart without raising its
  `version:`.** A published version never changes.
- **Unpin `debian:trixie`** in `tools/deliver/deploy.sh`. A bare `debian` is an
  older release, and every role expects Debian 13.
- **Add a second deployment target** (`target`, `manageDns`,
  `deployment_target`). There is one, on purpose.
- **Deploy from a Mac while CI deploys.**
